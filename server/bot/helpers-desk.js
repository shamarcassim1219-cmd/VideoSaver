// The helpers of Zonara Support: their accounts (made in Shamar), the login (password + a code to their email), who gets which chat,
// and what the helper app may ask. A helper sees the Help chats that are theirs, and the plan and payments of that one customer.
// Nothing here opens WhatsApp or Telegram chats, and nothing here changes money or plans.
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const MAX_CHATS = 3                        // one helper talks with at most this many at once
const SESSION = 7 * 86400_000, OTP_TIME = 5 * 60_000
const AWAY_GIVE_BACK = 5 * 60_000          // the customer wrote, the helper has not looked for this long: the chat goes to another one

const LATE = 5 * 60_000                    // a customer who waits longer than this is late: the helper's phone rings once more
export const LABELS = ['Payment', 'Linking', 'Bug', 'Account', 'Music', 'Question', 'Other']

let C, H, file = '', db = { list: [], rate: {}, notes: {}, days: {} }
const tickets = new Map(), fails = new Map(), codes = new Map()
const now = () => Date.now()
const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex')
const rnd = (n = 24) => crypto.randomBytes(n).toString('hex')
const cleanEmail = (e) => String(e || '').trim().toLowerCase().slice(0, 120)
const oneLine = (s, n) => String(s || '').replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, n)

const hashPass = (pw, salt = rnd(16)) => `${salt}:${crypto.scryptSync(String(pw), salt, 64).toString('hex')}`
const okPass = (pw, stored) => {
  const [salt, hash] = String(stored || '').split(':')
  if (!salt || !hash) return false
  const got = crypto.scryptSync(String(pw), salt, 64), want = Buffer.from(hash, 'hex')
  return got.length === want.length && crypto.timingSafeEqual(got, want)
}
const NOBODY = hashPass(rnd())             // an unknown email takes as long as a known one

export function initDesk(ctx, hooks) {
  C = ctx; H = hooks
  file = path.join(ctx.dataDir, 'helpers.json')
  try { db = { list: [], rate: {}, notes: {}, days: {}, ...JSON.parse(fs.readFileSync(file, 'utf8')) } } catch {}
}
const save = () => {
  try { fs.writeFileSync(file + '.tmp', JSON.stringify(db), { mode: 0o600 }); fs.renameSync(file + '.tmp', file) }
  catch (e) { console.log('[helpers] not saved: ' + (e?.code || 'error')) }
}
export const helperById = (id) => db.list.find((a) => a.id === id)
const working = () => db.list.filter((a) => !a.blocked)
const onNow = () => working().filter((a) => a.on && a.token && a.token.exp > now())
/** On, and not on a break: the ones who take new chats. */
const taking = () => onNow().filter((a) => !a.rest)
export const haveHelpers = () => working().length > 0
export const helperFace = (a) => ({ id: a.id, name: a.name, photo: a.photo || '', verified: true })

// ---------------- who gets the chat ----------------
/** The helper with the fewest chats; equal = the one who got one longest ago. Null = nobody has room. */
export function pickHelper(not = '') {
  const room = taking().filter((a) => a.id !== not).map((a) => ({ a, n: H.chatsOf(a.id).length })).filter((x) => x.n < MAX_CHATS)
  room.sort((x, y) => x.n - y.n || (x.a.got || 0) - (y.a.got || 0))
  return room[0]?.a || null
}
export const deskState = () => (pickHelper() ? 'free' : taking().length ? 'busy' : 'away')
/** Tells the helper's phone. No name and no text of the customer: only that there is something to look at. */
export function pingHelper(id, title) {
  const a = helperById(id)
  if (a?.topic) Promise.resolve(C.sendFcmTopic?.(a.topic, { type: 'notice', title: 'Zonara Support', body: title, open: 'chats', at: String(now()) })).catch(() => {})
}
export function given(a) { a.got = now(); save(); pingHelper(a.id, 'A new chat is yours') }
/** Waiting chats go to whoever has room; chats of a helper who went away go back. Also after every change. */
export function share() {
  if (!db.list.length) return
  for (const a of db.list) {
    const gone = a.blocked || !a.on || !a.token || a.token.exp <= now()
    for (const t of H.chatsOf(a.id)) {
      const waits = t.messages.at(-1)?.from === 'user' && now() - t.messages.at(-1).at > AWAY_GIVE_BACK && now() - (a.seen || 0) > AWAY_GIVE_BACK
      if (gone || waits) { H.giveBack(t); continue }
      const since = H.waitsSince(t)
      if (since && now() - since > LATE && t.rung !== since) { t.rung = since; pingHelper(a.id, 'A customer is waiting for you') }
    }
  }
  for (const t of H.waiting()) {
    const a = pickHelper()
    if (!a) break
    H.connect(t, a)
    given(a)
  }
}

// ---------------- login ----------------
function tooMany(key, max, ms) {
  const t = now(), l = (fails.get(key) || []).filter((x) => t - x < ms)
  if (fails.size > 5000) fails.clear()
  if (l.length >= max) { fails.set(key, l); return true }
  l.push(t); fails.set(key, l)
  return false
}
const BAD_LOGIN = { error: 'bad_login', message: 'Wrong email or password.' }
const SLOW = { error: 'too_many', message: 'Too many tries. Wait 15 minutes.' }
// ready answers: one tap puts them in the box. Every helper can have their own.
const QUICK = ['ඔයාගේ messages ඔක්කොම බලලා කියන්නම්, පොඩ්ඩක් ඉන්න.', 'Payment එක check කරලා කියන්නම්.', 'Screenshot එකක් එවන්න පුළුවන්ද?', 'App එක close කරලා ආයෙ open කරලා බලන්න.', 'දැන් හරිද කියලා බලන්න.', 'Thank you! තව උදව් ඕන නම් ලියන්න.']
const me = (a) => ({ id: a.id, name: a.name, email: a.email, photo: a.photo || '', on: !!a.on, rest: !!a.rest, rating: ratingOf(a.id), quick: a.quick || QUICK, labels: LABELS, late: LATE })

async function login(b, ip) {
  const email = cleanEmail(b.email), pw = String(b.password || '').slice(0, 200)
  if (tooMany('ip|' + ip, 20, 15 * 60_000)) return [429, SLOW]
  const locked = (fails.get('pw|' + email) || []).filter((x) => now() - x < 15 * 60_000).length >= 5
  const a = working().find((x) => x.email === email)
  const good = okPass(pw, a?.pass || NOBODY) && !!a
  if (locked) return [429, SLOW]
  if (!good) { tooMany('pw|' + email, 5, 15 * 60_000); return [401, BAD_LOGIN] }
  if (tooMany('mail|' + email, 8, 3600_000)) return [429, SLOW]
  const code = String(crypto.randomInt(100000, 1000000)), ticket = rnd()
  if (!(await C.helperCode(a.email, code))) return [503, { error: 'mail_failed', message: 'The code could not be sent. Try again.' }]
  for (const [k, v] of codes) if (v.id === a.id || v.exp < now()) codes.delete(k)
  codes.set(sha(ticket), { id: a.id, code: sha(code), exp: now() + OTP_TIME, tries: 0, dev: oneLine(b.device, 60) })
  return [200, { ok: true, ticket }]
}
function verify(b) {
  const k = sha(b.ticket), c = codes.get(k)
  if (!c || c.exp < now()) return [401, { error: 'code_expired', message: 'The code is too old. Log in again.' }]
  const a = working().find((x) => x.id === c.id)
  if (!a) { codes.delete(k); return [401, BAD_LOGIN] }
  if (sha(String(b.code || '').trim()) !== c.code) {
    if (++c.tries >= 5) codes.delete(k)
    return [401, { error: 'bad_code', message: 'Wrong code.' }]
  }
  codes.delete(k)
  const token = rnd(32)
  a.token = { hash: sha(token), exp: now() + SESSION, dev: c.dev }   // one phone at a time
  a.topic = a.topic || 'helper_' + rnd(16)
  a.seen = now(); a.on = true; a.rest = false
  save(); share()
  return [200, { ok: true, token, topic: a.topic, me: me(a) }]
}
export function helperOfToken(token) {
  if (typeof token !== 'string' || token.length !== 64) return null
  const h = sha(token)
  return working().find((a) => a.token && a.token.exp > now() && a.token.hash === h) || null
}
const logout = (a) => { a.token = null; a.on = false; a.topic = ''; save(); share() }

// ---------------- rating ----------------
export function rate(id, stars) {
  const r = (db.rate[id] ||= { n: 0, sum: 0 })
  r.n++; r.sum += stars
  save()
}
const ratingOf = (id) => { const r = db.rate[id]; return r?.n ? { stars: Math.round((r.sum / r.n) * 10) / 10, n: r.n } : { stars: 0, n: 0 } }

// ---------------- what a helper did: chats, how fast the answers came, what they were about ----------------
const dayOf = (at) => new Date(at + 5.5 * 3600_000).toISOString().slice(0, 10)   // days of Sri Lanka
const dayRow = (id) => {
  const d = (db.days[dayOf(now())] ||= {})
  for (const k of Object.keys(db.days).sort().slice(0, -31)) delete db.days[k]
  return (d[id] ||= { chats: 0, ms: 0, answers: 0, labels: {} })
}
/** An answer went out; [since] = since when the customer had waited for it (0 = nobody waited). */
export function answered(id, since) { if (!since) return; const r = dayRow(id); r.ms += Math.min(now() - since, 3600_000); r.answers++; save() }
/** A chat ended with this helper in it. */
export function ended(id, label) { const r = dayRow(id); r.chats++; if (LABELS.includes(label)) r.labels[label] = (r.labels[label] || 0) + 1; save() }
const workOf = (id, days) => {
  const from = dayOf(now() - (days - 1) * 86400_000), out = { chats: 0, answers: 0, ms: 0 }
  for (const [d, all] of Object.entries(db.days)) if (d >= from && all[id]) for (const k of ['chats', 'answers', 'ms']) out[k] += all[id][k]
  return { chats: out.chats, reply: out.answers ? Math.round(out.ms / out.answers / 1000) : 0 }   // reply = seconds
}
const labelsOf = (days) => {
  const from = dayOf(now() - (days - 1) * 86400_000), n = {}
  for (const [d, all] of Object.entries(db.days)) if (d >= from) for (const r of Object.values(all)) for (const [k, v] of Object.entries(r.labels || {})) n[k] = (n[k] || 0) + v
  return Object.entries(n).map(([name, count]) => ({ name, n: count })).sort((a, b) => b.n - a.n)
}

// ---------------- notes: what helpers write down about a customer. Only helpers and Shamar see them; they go after 90 days ----------------
const notesOf = (who) => (db.notes[who] || []).filter((x) => now() - x.at < 90 * 86400_000)
function note(who, a, text) {
  const l = [...notesOf(who), { id: rnd(4), by: a.name, own: a.id, text, at: now() }].slice(-15)
  db.notes[who] = l
  for (const k of Object.keys(db.notes)) if (!notesOf(k).length) delete db.notes[k]
  save()
}
const showNotes = (who, a) => notesOf(who).map((x) => ({ id: x.id, by: x.by, text: x.text, at: x.at, mine: x.own === a.id }))
const withNotes = (t, a) => ({ ...H.full(t), notes: showNotes(H.who(t), a) })

// ---------------- the helper app ----------------
/** /api/agent/*. Has its own login, so it stands before the app's signature and login checks. */
export async function deskRoute(req, res, url, ip, send) {
  const p = url.pathname.slice('/api/agent/'.length)
  res.setHeader('Cache-Control', 'no-store')
  const out = (code, o) => { req.resume(); send(res, code, o) }
  const token = String(req.headers['x-agent'] || ''), a = helperOfToken(token)
  if (p === 'login' || p === 'verify') {
    if (req.method !== 'POST') return out(405, { error: 'method' })
    const b = await C.readBody(req, 4000)
    const [code, o] = p === 'login' ? await login(b, ip) : verify(b)
    return send(res, code, o)
  }
  if (!a) return out(401, { error: 'bad_token', message: 'Log in again.' })
  if (tooMany('api|' + a.id, 300, 60_000)) return out(429, SLOW)
  const q = Object.fromEntries(url.searchParams)
  const body = req.method === 'POST' ? await C.readBody(req, p === 'send' ? 4_300_000 : p === 'quick' ? 40_000 : 10_000) : q
  a.seen = now()
  if (p === 'logout' && req.method === 'POST') { logout(a); return send(res, 200, { ok: true }) }
  if (p === 'online' && req.method === 'POST') {
    a.on = body.on === true
    a.rest = a.on && body.rest === true   // a break: the own chats stay, no new ones come
    save(); share()
    return send(res, 200, { ok: true, me: me(a) })
  }
  if (p === 'home') {
    share()
    return send(res, 200, { ok: true, me: me(a), chats: H.chatsOf(a.id).map(H.row), waiting: H.waiting().length })
  }
  if (p === 'videos') return send(res, 200, { ok: true, videos: H.videos() })
  if (p === 'helpers') return send(res, 200, { ok: true, helpers: taking().filter((x) => x.id !== a.id).map((x) => ({ id: x.id, name: x.name, photo: x.photo || '', full: H.chatsOf(x.id).length >= MAX_CHATS })) })
  if (p === 'slip' && q.pay && !q.id) return H.slipById(res, String(q.pay))
  if (['find', 'user', 'password', 'quick'].includes(p) && req.method !== 'POST') return send(res, 405, { error: 'method' })
  if (p === 'find' || p === 'user') {
    // looking for a customer, not going through all of them
    if (tooMany('find|' + a.id, 60, 5 * 60_000)) return send(res, 429, { error: 'too_many', message: 'Too many searches. Wait a few minutes.' })
    if (p === 'find') return send(res, 200, { ok: true, users: H.find(oneLine(body.q, 80)) })
    const email = cleanEmail(body.email), c = H.account(email)
    if (!c) return send(res, 404, { error: 'not_found', message: 'No account with this email.' })
    db.looks = [...(db.looks || []), { at: now(), by: a.id, email }].slice(-500)   // who looked at whom
    save()
    return send(res, 200, { ok: true, customer: { ...c, notes: showNotes(H.whoIs(email), a) } })
  }
  if (p === 'password') {
    if (tooMany('newpw|' + a.id, 5, 15 * 60_000)) return send(res, 429, SLOW)
    if (!okPass(String(body.old || '').slice(0, 200), a.pass)) return send(res, 400, { error: 'bad_password', message: 'The old password is wrong.' })
    const pw = String(body.password || '')
    if (pw.length < 10 || pw.length > 100) return send(res, 400, { error: 'bad_password', message: 'The password needs 10 letters or more.' })
    a.pass = hashPass(pw)
    save()
    return send(res, 200, { ok: true })
  }
  if (p === 'quick') {
    if (!Array.isArray(body.list)) return send(res, 400, { error: 'bad_list' })
    a.quick = body.list.map((x) => String(x || '').replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, '').trim().slice(0, 300)).filter(Boolean).slice(0, 20)
    save()
    return send(res, 200, { ok: true, me: me(a) })
  }
  // everything below is about one chat, and only one that is this helper's own right now
  const t = H.chatsOf(a.id).find((x) => x.id === String(body.id || ''))
  if (!t) return send(res, 404, { error: 'not_yours', message: 'This chat is not with you any more.' })
  if (p === 'thread') return send(res, 200, { ok: true, thread: withNotes(t, a) })
  if (p === 'customer') return send(res, 200, { ok: true, customer: { ...H.customer(t), notes: showNotes(H.who(t), a) } })
  if (p === 'voice') return H.voice(res, t, String(q.name || ''))
  if (p === 'img') return H.picture(res, t, String(q.name || ''))
  if (p === 'slip') return H.slip(res, t, String(q.pay || ''))
  if (req.method !== 'POST') return send(res, 405, { error: 'method' })
  if (p === 'typing') { H.typing(t); return send(res, 200, { ok: true }) }
  if (p === 'send') {
    const r = H.say(t, a, { text: String(body.text || '').trim(), image: body.image, audio: body.audio, secs: body.secs, video: body.video })
    return send(res, r.error ? 400 : 200, r.error ? r : { ok: true, thread: withNotes(t, a) })
  }
  if (p === 'note') {
    const who = H.who(t)
    if (body.remove) { db.notes[who] = notesOf(who).filter((x) => x.id !== String(body.remove) || x.own !== a.id); save() } else {
      const text = String(body.text || '').replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, ' ').trim().slice(0, 400)
      if (!text) return send(res, 400, { error: 'empty', message: 'Write a note.' })
      note(who, a, text)
    }
    return send(res, 200, { ok: true, thread: withNotes(t, a) })
  }
  if (p === 'label') {
    const l = String(body.label || '')
    if (l && !LABELS.includes(l)) return send(res, 400, { error: 'bad_label' })
    H.label(t, l)
    return send(res, 200, { ok: true, thread: withNotes(t, a) })
  }
  if (p === 'translate') {
    if (tooMany('tr|' + a.id, 60, 5 * 60_000)) return send(res, 429, { error: 'too_many', message: 'Too many. Wait a few minutes.' })
    const text = await H.translate(t, +body.at, body.to === 'en' ? 'en' : 'si')
    return text ? send(res, 200, { ok: true, text }) : send(res, 502, { error: 'failed', message: 'Could not translate this. Try again.' })
  }
  if (p === 'suggest') {
    if (tooMany('ai|' + a.id, 30, 10 * 60_000)) return send(res, 429, { error: 'too_many', message: 'Too many. Wait a few minutes.' })
    const r = await H.suggest(t, a)
    return r.text ? send(res, 200, { ok: true, text: r.text }) : send(res, 409, { error: 'no_answer', message: r.message })
  }
  if (p === 'transfer') {
    const why = oneLine(body.reason, 200)
    if (why.length < 3) return send(res, 400, { error: 'no_reason', message: 'Write why you transfer it.' })
    if (body.to) {   // to another helper; without it, to the admin
      const to = taking().find((x) => x.id === String(body.to) && x.id !== a.id)
      if (!to || H.chatsOf(to.id).length >= MAX_CHATS) return send(res, 409, { error: 'no_room', message: 'This helper cannot take it now.' })
      note(H.who(t), a, `To ${to.name}: ${why}`)
      H.connect(t, to); given(to); share()
      return send(res, 200, { ok: true })
    }
    H.transfer(t, a, why); share()
    return send(res, 200, { ok: true })
  }
  if (p === 'close') { H.close(t, a); share(); return send(res, 200, { ok: true }) }
  return send(res, 404, { error: 'not_found' })
}

// ---------------- Shamar: add, change, block and remove helpers ----------------
/** /admin/support/helpers (the admin key is already checked). */
export function deskAdmin(req, body) {
  if (req.method === 'POST') {
    const id = String(body.id || ''), a = id ? helperById(id) : null
    if (id && !a) return [404, { error: 'not_found', message: 'This helper is not here any more.' }]
    if (body.remove === true && a) {
      a.blocked = true; a.token = null; share()
      db.list = db.list.filter((x) => x !== a)
      delete db.rate[a.id]
      save()
    } else {
      const name = body.name == null ? a?.name : oneLine(body.name, 30)
      const email = body.email == null ? a?.email : cleanEmail(body.email)
      const pw = String(body.password || '')
      if (!name || name.length < 2) return [400, { error: 'bad_name', message: 'Write the name.' }]
      if (/zonara|shamzzz|admin|official/i.test(name)) return [400, { error: 'bad_name', message: 'Use the person\'s own name.' }]
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email || '')) return [400, { error: 'bad_email', message: 'Write a real email.' }]
      if (db.list.some((x) => x !== a && x.email === email)) return [409, { error: 'taken', message: 'A helper with this email exists.' }]
      if ((!a || pw) && (pw.length < 10 || pw.length > 100)) return [400, { error: 'bad_password', message: 'The password needs 10 letters or more.' }]
      if (!a && db.list.length >= 20) return [400, { error: 'too_many', message: 'At most 20 helpers.' }]
      const x = a || { id: 'h' + rnd(5), created: now(), on: false }
      Object.assign(x, { name, email })
      if (body.photo) {
        const pic = H.photo(body.photo)
        if (pic.error) return [400, { error: 'bad_picture', message: 'That photo cannot be used.' }]
        x.photo = pic.name
      }
      if (pw) { x.pass = hashPass(pw); x.token = null }       // a new password logs the phone out
      if (body.blocked != null) { x.blocked = body.blocked === true; if (x.blocked) x.token = null }
      if (!a) db.list.push(x)
      save(); share()
    }
  }
  const list = db.list.map((a) => ({ id: a.id, name: a.name, email: a.email, photo: a.photo || '', blocked: !!a.blocked, online: !!(a.on && a.token && a.token.exp > now()), rest: !!a.rest, today: workOf(a.id, 1), week: workOf(a.id, 7), seen: a.seen || 0, chats: H.chatsOf(a.id).length, rating: ratingOf(a.id) }))
  return [200, { ok: true, helpers: list, labels: labelsOf(7) }]
}
