// =====================================================================
//  Emails the team writes in Shamar (news, offers, a message to one person), sent through Resend. The codes and login links of the app
//  do NOT come from here: they stay with Brevo (accounts.js), so a big send never uses up what the codes need.
//  Key: RESEND_API_KEY in the server's settings (tools/vps.sh mailkey). Data: <data dir>/mail.json, pictures in <data dir>/mail/.
//  Everybody can leave with one tap; who left gets nothing from here any more.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const API = process.env.RESEND_URL || 'https://api.resend.com'
const KEY = () => process.env.RESEND_API_KEY || ''
const FROM = process.env.MAIL_FROM || 'Zanebot <hello@news.zanebot.online>'
const SITE = (process.env.PUBLIC_URL || 'https://bot.zanebot.online').replace(/\/+$/, '')
const GROUPS = { all: 'Zanebot: everybody', pro: 'Zanebot: Pro', ended: 'Zanebot: Pro ended' }
const isEmail = (e) => /^[^\s@<>",;]{1,64}@[^\s@<>",;]+\.[^\s@<>",;]{2,}$/.test(e)
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const id8 = () => crypto.randomBytes(8).toString('hex')

let C = null, db = { secret: '', left: {}, seg: {}, log: [], testTo: '' }, busy = false
const file = () => path.join(C.dataDir, 'mail.json'), picDir = () => path.join(C.dataDir, 'mail')
function save() { fs.writeFileSync(file() + '.tmp', JSON.stringify(db), { mode: 0o600 }); fs.renameSync(file() + '.tmp', file()) }
/** ctx: dataDir, send, people(group) -> emails */
export function initMailer(ctx) {
  C = ctx
  try { db = { ...db, ...JSON.parse(fs.readFileSync(file(), 'utf8')) } } catch {}
  db.secret ||= crypto.randomBytes(32).toString('hex')
  for (const x of db.log) if (x.status === 'preparing') { x.status = 'failed'; x.error = 'The server was restarted before it was sent.' } else if (x.status === 'sending') { x.status = 'unknown'; x.error = 'The server was restarted while it was sent. Look at Broadcasts in Resend before you send it again.' }
}

// ---------------- Resend ----------------
let last = 0
/** One question at a time, about 7 a second (10 is the most). Only what is safe to ask twice is repeated. */
async function ask(method, p, body, again = false) {
  for (let i = 0; ; i++) {
    const wait = last + 140 - Date.now()
    last = Math.max(Date.now(), last + 140)
    if (wait > 0) await sleep(wait)
    let r, j = null
    try {
      r = await fetch(API + p, { method, signal: AbortSignal.timeout(20_000), headers: { Authorization: `Bearer ${KEY()}`, 'Content-Type': 'application/json', 'User-Agent': 'ZanebotServer/1.0' }, ...(body ? { body: JSON.stringify(body) } : {}) })
      j = await r.json().catch(() => null)
    } catch (e) {
      if (again && i < 2) { await sleep(1500); continue }
      throw Object.assign(new Error('no answer'), { status: 0 })
    }
    if (r.ok) return j || {}
    const name = String(j?.name || ''), quota = /quota/.test(name)
    if (again && i < 4 && !quota && (r.status === 429 || r.status >= 500)) { await sleep(1000 * (Math.min(10, +r.headers.get('retry-after') || 1) + i)); continue }
    throw Object.assign(new Error(String(j?.message || 'http ' + r.status).slice(0, 200)), { status: r.status, code: name })
  }
}
/** What went wrong, in words for Shamar. Never holds the key. */
function reason(e) {
  if (e.status === 0) return 'Resend did not answer. Try again in a minute.'
  if (e.status === 401 || /api_key/.test(e.code || '')) return 'Resend does not accept the key on the server. Put it there again (vps.sh mailkey).'
  if (/daily_quota/.test(e.code || '')) return 'The 100 single emails of today are used up. Try again tomorrow.'
  if (/monthly_quota/.test(e.code || '')) return 'The single emails of this month are used up.'
  if (/contacts quota/i.test(e.message)) return 'There are more people than the free plan of Resend takes (1,000).'
  if (/not verified|verify a domain/i.test(e.message)) return 'Resend is still checking the domain. Try again later.'
  return `Resend: ${e.message}`
}
async function list(p) {
  const out = []
  for (let after = '', i = 0; i < 200; i++) {
    const j = await ask('GET', `${p}?limit=100${after ? '&after=' + encodeURIComponent(after) : ''}`, null, true), l = Array.isArray(j.data) ? j.data : []
    out.push(...l)
    if (!j.has_more || !l.length) return out
    after = l.at(-1).id
  }
  return out
}

// ---------------- leaving ----------------
const sign = (e) => crypto.createHmac('sha256', db.secret).update('leave|' + e).digest('hex').slice(0, 40)
const leaveUrl = (e) => `${SITE}/mail/leave?e=${encodeURIComponent(e)}&k=${sign(e)}`
const knows = (e, k) => { const a = Buffer.from(sign(e)), b = Buffer.from(String(k || '')); return a.length === b.length && crypto.timingSafeEqual(a, b) }
async function leave(e) {
  if (!db.left[e]) { db.left[e] = Date.now(); save() }
  if (KEY()) await ask('PATCH', `/contacts/${encodeURIComponent(e)}`, { unsubscribed: true }, true).catch(() => {})   // not a contact there: our own list is enough
}
/** The account is deleted: Resend forgets the address too. */
export function mailForget(email) { if (KEY()) ask('DELETE', `/contacts/${encodeURIComponent(email)}`, null, true).catch(() => {}) }

// ---------------- the email ----------------
const esc = (t) => String(t).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/\{/g, '&#123;').replace(/\}/g, '&#125;')
const line = (v, n) => String(v ?? '').replace(/[\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]+/g, ' ').trim().slice(0, n)
function read(body) {
  const m = {
    subject: line(body.subject, 120).replace(/[{}]/g, ''), text: String(body.text ?? '').replace(/\r/g, '').replace(/[\u0000-\u0009\u000b-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, '').trim().slice(0, 5000),
    code: line(body.code, 30).replace(/[^\w-]/g, ''), link: line(body.link, 500), button: line(body.button, 40), img: /^[a-f0-9]{16}\.(jpg|png|webp)$/.test(body.img || '') ? body.img : ''
  }
  if (!m.subject) return { error: 'Write a subject.' }
  if (!m.text) return { error: 'Write a message.' }
  if (m.link) {
    let u = null
    try { u = new URL(/^[a-z]+:/i.test(m.link) ? m.link : 'https://' + m.link) } catch {}
    if (!u || u.protocol !== 'https:' || !u.hostname.includes('.')) return { error: 'The link must start with https://' }
    m.link = u.href
  }
  if (m.img && !fs.existsSync(path.join(picDir(), m.img))) return { error: 'The photo is not there any more. Choose it again.' }
  return m
}
function html(m, bye) {
  const box = 'max-width:480px;margin:0 auto;'
  return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><meta name="color-scheme" content="light"></head><body style="margin:0;background:#f4f1ea;font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;color:#18231f">
<div style="${box}padding:28px 16px">
<div style="background:#0e6b52;border-radius:22px 22px 0 0;padding:22px 24px;color:#ffffff;font-size:20px;font-weight:800">Zanebot</div>
<div style="background:#ffffff;border-radius:0 0 22px 22px;padding:24px">
${m.img ? `<img src="${SITE}/mail/img/${m.img}" alt="" width="432" style="display:block;width:100%;height:auto;border-radius:16px;margin:0 0 20px">` : ''}
<div style="font-size:21px;font-weight:800;line-height:1.35;margin:0 0 14px">${esc(m.subject)}</div>
<div style="font-size:15.5px;line-height:1.65">${esc(m.text).replace(/\n/g, '<br>')}</div>
${m.code ? `<div style="margin:22px 0 0;padding:16px;border:2px dashed #1b7f5a;border-radius:16px;text-align:center"><div style="font-size:12.5px;color:#6d736f">Promo code</div><div style="font-size:26px;font-weight:800;letter-spacing:3px;color:#1b7f5a">${esc(m.code)}</div></div>` : ''}
${m.link ? `<div style="margin:24px 0 4px;text-align:center"><a href="${esc(m.link)}" style="display:inline-block;background:#1b7f5a;color:#ffffff;text-decoration:none;font-weight:700;font-size:16px;padding:14px 30px;border-radius:28px">${esc(m.button || 'Open')}</a></div>` : ''}
</div>
<div style="text-align:center;font-size:12px;color:#8a908c;padding:18px 8px">You get this because you have a Zanebot account.<br><a href="${bye}" style="color:#8a908c">Unsubscribe</a></div>
</div></body></html>`
}
// {{{ }}} means something to Resend: what the admin typed never does
const plain = (m, bye) => `${m.subject}\n\n${m.text}${m.code ? '\n\nPromo code: ' + m.code : ''}${m.link ? `\n\n${m.button || 'Open'}: ${m.link}` : ''}`.replace(/\{{2,}/g, '{').replace(/\}{2,}/g, '}') + `\n\nUnsubscribe: ${bye}`
/** To one address. */
const sendOne = (m, to) => ask('POST', '/emails', { from: FROM, to: [to], subject: m.subject, html: html(m, esc(leaveUrl(to))), text: plain(m, leaveUrl(to)), headers: { 'List-Unsubscribe': `<${leaveUrl(to)}>`, 'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click' } })

// ---------------- to many ----------------
const peopleOf = (group) => [...new Set(C.people(group))].filter((e) => isEmail(e) && !db.left[e])
/** The list of the group at Resend is made the same as ours, then one broadcast goes to it. */
async function sendMany(x, m, group) {
  const want = new Set(peopleOf(group)), step = (n) => { x.done = n }
  let seg = db.seg[group]
  const have = await list('/segments')
  if (!seg || !have.some((s) => s.id === seg)) { seg = have.find((s) => s.name === GROUPS[group])?.id || (await ask('POST', '/segments', { name: GROUPS[group] })).id; db.seg[group] = seg; save() }
  if (!seg) throw new Error('no segment')
  const there = await list(`/segments/${seg}/contacts`), in_ = new Set()
  for (const c of there) {
    const e = String(c.email || '').toLowerCase()
    if (c.unsubscribed && !db.left[e]) { db.left[e] = Date.now(); want.delete(e) }   // left with the link of an earlier broadcast
    // somebody who does not belong here any more: when he cannot be taken out, nothing is sent
    if (!want.has(e)) await ask('DELETE', `/contacts/${encodeURIComponent(c.id)}/segments/${seg}`, null, true)
    else in_.add(e)
  }
  let n = 0
  for (const e of want) {
    if (!in_.has(e)) {
      try { await ask('POST', `/contacts/${encodeURIComponent(e)}/segments/${seg}`, null, true) } catch (err) {
        if (![400, 404, 422].includes(err.status)) throw err   // not known there yet
        await ask('POST', '/contacts', { email: e, segments: [{ id: seg }] }, true)
      }
    }
    if (++n % 20 === 0) step(n)
  }
  if (!want.size) throw Object.assign(new Error('Nobody is in this group.'), { mine: true })
  x.count = want.size; x.done = want.size; x.status = 'sending'; save()
  try {
    // never repeated by itself: a second broadcast would be a second email for everybody
    x.broadcast = (await ask('POST', '/broadcasts', { segment_id: seg, from: FROM, subject: m.subject, name: `Shamar ${x.id}`, html: html(m, '{{{RESEND_UNSUBSCRIBE_URL}}}'), text: plain(m, '{{{RESEND_UNSUBSCRIBE_URL}}}'), send: true })).id
    x.status = 'sent'
  } catch (e) {
    if (e.status) throw e
    x.status = 'unknown'; x.error = 'Resend did not answer while it was sent. Look at Broadcasts in Resend before you send it again.'
  }
}

const state = () => ({ ok: true, ready: !!KEY(), from: FROM, testTo: db.testTo, left: Object.keys(db.left).length, busy, counts: Object.fromEntries(Object.keys(GROUPS).map((g) => [g, peopleOf(g).length])), log: db.log.slice(-20).reverse().map(({ hash, ...x }) => x) })

/** /admin/mail*: the admin key was checked already. True = handled. */
export async function mailAdmin(req, res, url, body) {
  const p = url.pathname, send = C.send
  if (p !== '/admin/mail' && !p.startsWith('/admin/mail/')) return false
  if (p === '/admin/mail') return send(res, 200, state()), true
  if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
  if (p === '/admin/mail/image') {
    const b = Buffer.from(String(body.image || '').replace(/^data:image\/\w+;base64,/, ''), 'base64')
    const t = b[0] === 0xff && b[1] === 0xd8 ? 'jpg' : b[0] === 0x89 && b[1] === 0x50 ? 'png' : b.toString('latin1', 0, 4) === 'RIFF' && b.toString('latin1', 8, 12) === 'WEBP' ? 'webp' : ''
    if (!t || b.length < 100 || b.length > 1_500_000) return send(res, 400, { error: 'bad_picture', message: 'Use a JPG, PNG or WebP photo up to 1.5 MB.' }), true
    fs.mkdirSync(picDir(), { recursive: true })
    const name = `${id8()}.${t}`
    fs.writeFileSync(path.join(picDir(), name), b)
    return send(res, 200, { ok: true, img: name }), true
  }
  const m = read(body)
  if (m.error) return send(res, 400, { error: 'bad_mail', message: m.error }), true
  if (p === '/admin/mail/preview') return send(res, 200, { ok: true, html: html(m, '#') }), true
  if (!KEY()) return send(res, 409, { error: 'no_key', message: 'The Resend key is not on the server yet (vps.sh mailkey).' }), true
  const to = String(body.to || ''), email = String(body.email || '').trim().toLowerCase()
  if (p === '/admin/mail/test') {
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Write your own email address.' }), true
    db.testTo = email; save()
    try { await sendOne({ ...m, subject: '[Test] ' + m.subject }, email) } catch (e) { return send(res, 502, { error: 'mail', message: reason(e) }), true }
    return send(res, 200, { ok: true }), true
  }
  if (p !== '/admin/mail/send') return send(res, 404, { error: 'not_found' }), true
  if (to !== 'one' && !Object.hasOwn(GROUPS, to)) return send(res, 400, { error: 'bad_to', message: 'Choose who gets it.' }), true
  const hash = crypto.createHash('sha256').update(JSON.stringify([to, email, m])).digest('hex').slice(0, 24)
  if (busy) return send(res, 409, { error: 'busy', message: 'Another email is being sent. Wait until it is done.' }), true
  if (db.log.some((x) => x.hash === hash && x.status !== 'failed' && Date.now() - x.at < 15 * 60_000)) return send(res, 409, { error: 'twice', message: 'This email was sent a few minutes ago.' }), true
  const x = { id: id8(), at: Date.now(), to, subject: m.subject, count: 1, done: 0, status: 'preparing', hash }
  if (to === 'one') {
    if (!isEmail(email)) return send(res, 400, { error: 'bad_email', message: 'Choose a person.' }), true
    if (db.left[email]) return send(res, 409, { error: 'left', message: 'This person unsubscribed.' }), true
    busy = true
    try {
      // left with the link of a broadcast: only Resend knows that
      if ((await ask('GET', `/contacts/${encodeURIComponent(email)}`, null, true).catch(() => null))?.unsubscribed) { db.left[email] = Date.now(); save(); return send(res, 409, { error: 'left', message: 'This person unsubscribed.' }), true }
      await sendOne(m, email); x.status = 'sent'; x.done = 1 } catch (e) { x.status = e.status ? 'failed' : 'unknown'; x.error = reason(e) } finally { busy = false }
    x.email = email
    db.log.push(x); db.log = db.log.slice(-100); save()
    return x.status === 'sent' ? (send(res, 200, state()), true) : (send(res, 502, { error: 'mail', message: x.error }), true)
  }
  const n = peopleOf(to).length
  if (!n) return send(res, 400, { error: 'nobody', message: 'Nobody is in this group.' }), true
  if (+body.expect !== n) return send(res, 409, { error: 'count', message: `Now ${n} people are in this group. Send it again.` }), true   // what was confirmed is what happens
  x.count = n
  db.log.push(x); db.log = db.log.slice(-100); busy = true; save()
  sendMany(x, m, to).catch((e) => { x.status = 'failed'; x.error = e.mine ? e.message : reason(e) }).finally(() => { busy = false; save(); console.log(`[mail] ${to}: ${x.status}, ${x.count}`) })
  return send(res, 200, state()), true
}

/** Public: the photos of the emails, and leaving. True = handled. */
export async function mailPublic(req, res, url, tooMany = () => false) {
  const p = url.pathname
  if (!p.startsWith('/mail/')) return false
  if (p.startsWith('/mail/img/')) {
    const n = p.slice(10), f = /^[a-f0-9]{16}\.(jpg|png|webp)$/.test(n) ? path.join(picDir(), n) : ''
    if (!f || !fs.existsSync(f)) return C.send(res, 404, { error: 'not_found' }), true
    res.writeHead(200, { 'Content-Type': n.endsWith('png') ? 'image/png' : n.endsWith('webp') ? 'image/webp' : 'image/jpeg', 'Cache-Control': 'public, max-age=31536000, immutable', 'X-Content-Type-Options': 'nosniff' })
    fs.createReadStream(f).pipe(res)
    return true
  }
  if (p !== '/mail/leave') return C.send(res, 404, { error: 'not_found' }), true
  if (tooMany()) return C.send(res, 429, { error: 'too_many' }), true
  const e = String(url.searchParams.get('e') || '').toLowerCase(), ok = isEmail(e) && knows(e, url.searchParams.get('k'))
  req.resume?.()
  if (ok && req.method === 'POST') await leave(e)   // a link checker of a mail service only opens the page: that alone changes nothing
  const say = !ok ? 'This link is not complete.' : req.method === 'POST' ? 'Done. You get no more news from Zanebot.' : 'Stop the news and offers of Zanebot?'
  res.writeHead(ok ? 200 : 400, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer', 'X-Content-Type-Options': 'nosniff', 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'" })
  res.end(`<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Zanebot</title><body style="margin:0;background:#f4f1ea;font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;color:#18231f"><div style="max-width:360px;margin:18vh auto 0;padding:32px 24px;background:#fff;border-radius:24px;text-align:center"><div style="font-size:20px;font-weight:800;color:#0e6b52;margin-bottom:14px">Zanebot</div><p style="font-size:17px;line-height:1.5">${say}</p>${ok && req.method !== 'POST' ? '<form method="post"><button style="background:#1b7f5a;color:#fff;border:0;border-radius:26px;padding:14px 32px;font-size:16px;font-weight:700">Unsubscribe</button></form>' : ''}</div>`)
  return true
}
