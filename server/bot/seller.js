// =====================================================================
//  Zonara Seller: a shop on its own WhatsApp number (never the number of the WhatsApp bot). A bot shows the products, takes the
//  order step by step and hands over to a person when it does not know. How it understands people is in seller-brain.js.
//  A shop belongs to one account; staff are other accounts that were invited and said yes. Everything is saved locked (vault.js).
//  Data: <data dir>/seller/cfg, <data dir>/seller/<shop>/{shop,orders,talks}, files/, wa/ (the WhatsApp login).
//  The messages of customers are for the shop only: Shamar sees names, numbers of orders and the switches, never a chat.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { readSecure, writeSecure } from './vault.js'
import { think, say, money, left, keyOf, KINDS, MAX_OPTS, plain } from './seller-brain.js'

const HERE = path.dirname(fileURLToPath(import.meta.url))
const MIN = 60_000, HOUR = 3600_000, DAY = 86400_000, LK = 5.5 * HOUR
const MAX = { products: 300, photos: 4, opts: 3, values: 20, kinds: 200, staff: 10, talks: 3000, msgs: 80, orders: 5000, offers: 20 }
const PERMS = ['messages', 'orders', 'products', 'profit']
const now = () => Date.now()
const id = (n = 8) => crypto.randomBytes(n).toString('hex')
const line = (v, n) => String(typeof v === 'string' || typeof v === 'number' ? v : '').replace(/[\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, n)
const lines = (v, n) => String(typeof v === 'string' ? v : '').replace(/[\u0000-\u0009\u000b-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, ' ').trim().slice(0, n)
const int = (v, a, b, d = a) => { const n = Math.round(Number(v)); return Number.isFinite(n) ? Math.min(b, Math.max(a, n)) : d }
const month = (t = now()) => new Date(t + LK).toISOString().slice(0, 7)
const dayOf = (t = now()) => new Date(t + LK).toISOString().slice(0, 10)
class Bad extends Error { constructor(code, message, status = 400) { super(message); this.code = code; this.status = status } }

let C = {}, dir = ''
const CFG = { on: true, paid: false, free: 20, stop: true, pro: false, premium: true }
let db = { cfg: { ...CFG }, used: {}, off: [] }
const shops = new Map()   // id -> { d: shop, orders, talks, save.., s: session }
const cfgFile = () => path.join(dir, 'cfg')
const saveCfg = () => writeSecure(cfgFile(), db)

function later(f, ms = 2000) {   // writes once, a moment after the last change
  let t = null
  const run = () => { clearTimeout(t); t = null; try { f() } catch (e) { console.log('[seller] save: ' + (e?.code || e?.name)) } }
  const g = () => { t ??= setTimeout(run, ms) }
  g.now = () => { if (t) run() }
  return g
}
function load(sid) {
  const home = path.join(dir, sid)
  const d = readSecure(path.join(home, 'shop'), null)
  if (!d) return null
  return hold(d, readSecure(path.join(home, 'orders'), { seq: 1000, list: [] }), readSecure(path.join(home, 'talks'), { by: {} }))
}
function hold(d, orders, talks) {
  const home = path.join(dir, d.id)
  fs.mkdirSync(path.join(home, 'files'), { recursive: true, mode: 0o700 })
  const x = { d, orders, talks, home, s: null, told: 0 }
  x.save = later(() => writeSecure(path.join(home, 'shop'), x.d), 300)
  x.saveOrders = later(() => writeSecure(path.join(home, 'orders'), x.orders), 300)
  x.saveTalks = later(() => writeSecure(path.join(home, 'talks'), x.talks), 3000)
  shops.set(d.id, x)
  return x
}
const flush = (x) => { x.save.now(); x.saveOrders.now(); x.saveTalks.now() }

export function initSeller(dataDir, ctx) {
  C = ctx
  dir = path.join(dataDir, 'seller')
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  const saved = readSecure(cfgFile(), {})
  db = { cfg: { ...CFG, ...saved.cfg }, used: saved.used || {}, off: saved.off || [] }
  let wait = 0
  for (const f of fs.readdirSync(dir)) {
    if (!/^[a-f0-9]{16}$/.test(f)) continue
    const x = load(f)
    if (x?.d.wa?.linked && x.d.botOn !== false) setTimeout(() => startShop(x), 3000 + wait++ * 700).unref()
  }
  setInterval(tick, 5 * MIN).unref()
  process.once('exit', () => { for (const x of shops.values()) flush(x) })
}

// ---------------- who may do what ----------------
const mineOf = (acc) => [...shops.values()].find((x) => x.d.owner === acc)
const staffOf = (acc) => [...shops.values()].filter((x) => x.d.staff.some((s) => s.acc === acc && s.ok))
const asksOf = (acc) => [...shops.values()].filter((x) => x.d.staff.some((s) => s.acc === acc && !s.ok))
const canDo = (x, acc, what) => x.d.owner === acc || x.d.staff.some((s) => s.acc === acc && s.ok && s.can.includes(what))
function shopFor(acc, sid, what = '') {
  const x = sid ? shops.get(String(sid)) : mineOf(acc) || staffOf(acc)[0]
  if (!x || !(x.d.owner === acc || x.d.staff.some((s) => s.acc === acc && s.ok))) throw new Bad('no_shop', 'This shop is not here any more.', 404)
  if (what === 'owner' ? x.d.owner !== acc : what && !canDo(x, acc, what)) throw new Bad('not_allowed', 'The owner of the shop did not open this for you.', 403)
  return x
}
/** What the owner's account gets now: without a limit, or some orders each month. */
export function sellerPlan(acc) {
  const c = db.cfg, u = db.used[acc], used = u?.m === month() ? u.n : 0
  const tier = C.tierOf?.(acc) || ''
  const open = !c.paid || !!C.hasPack?.(acc) || (tier === 'premium' && c.premium) || (tier === 'pro' && c.pro)
  return { paid: c.paid, open, free: c.free, used, ended: !open && used >= c.free }
}
const countOrder = (acc) => { const u = db.used[acc]; if (u?.m === month()) u.n++; else db.used[acc] = { m: month(), n: 1 }; saveCfg() }
const isOff = (x) => !db.cfg.on || db.off.includes(x.d.id) || C.stopped?.()
const people = (x, what) => [x.d.owner, ...x.d.staff.filter((s) => s.ok && s.can.includes(what)).map((s) => s.acc)]
const tell = (x, what, title, text) => { for (const a of people(x, what)) C.notify?.(a, title, text) }
/** Is this number the number of a shop? Then the WhatsApp bot does not take it (and the other way round). */
export const sellerOn = () => db.cfg.on
export const sellerHas = (n) => [...shops.values()].some((x) => x.d.wa?.linked && x.d.wa.number === n)
export function sellerForget(acc) {
  const x = mineOf(acc)
  if (x) dropShop(x)
  for (const y of shops.values()) if (y.d.staff.some((s) => s.acc === acc)) { y.d.staff = y.d.staff.filter((s) => s.acc !== acc); y.save() }
}
function dropShop(x) { x.s?.logout().catch(() => {}); shops.delete(x.d.id); fs.rmSync(x.home, { recursive: true, force: true }) }

// ---------------- files ----------------
const fileOf = (x, f) => (/^[a-f0-9]{16,40}$/.test(String(f)) ? path.join(x.home, 'files', String(f)) : null)
function putFile(x, buf) { const f = id(12); writeSecure(fileOf(x, f), { b: buf.toString('base64') }); return f }
function getFile(x, f) { const p = fileOf(x, f), r = p && readSecure(p, null); return r?.b ? Buffer.from(r.b, 'base64') : null }
const dropFile = (x, f) => { const p = fileOf(x, f); if (p) fs.rmSync(p, { force: true }) }
let _sharp = null
const sharp = async () => (_sharp ??= (await import('sharp')).default)
async function picture(buf, max = 1280) {
  try { return await (await sharp())(buf, { limitInputPixels: 60_000_000 }).rotate().resize(max, max, { fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 84 }).toBuffer() } catch { throw new Bad('bad_photo', 'This picture could not be read. Choose another one.') }
}
/** Two pictures of the same slip have nearly the same mark, also after WhatsApp made them smaller. */
async function markOf(buf) {
  const p = await (await sharp())(buf).greyscale().resize(17, 16, { fit: 'fill' }).raw().toBuffer()
  let h = ''
  for (let y = 0; y < 16; y++) { let v = 0; for (let k = 0; k < 16; k++) v = v * 2 + (p[y * 17 + k] > p[y * 17 + k + 1] ? 1 : 0); h += v.toString(16).padStart(4, '0') }
  return h
}
const apart = (a, b) => { if (!a || !b || a.length !== b.length) return 999; let n = 0; for (let i = 0; i < a.length; i++) { let v = parseInt(a[i], 16) ^ parseInt(b[i], 16); while (v) { n += v & 1; v >>= 1 } } return n }

let fontConf = ''
function drawSlip(data) {
  if (!fontConf) {
    fontConf = path.join(dir, 'fonts.conf')
    const cache = path.join(dir, 'font-cache')
    fs.mkdirSync(cache, { recursive: true, mode: 0o700 })
    fs.writeFileSync(fontConf, `<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig><dir>${path.join(HERE, 'fonts')}</dir><cachedir>${cache}</cachedir></fontconfig>`)
  }
  return new Promise((resolve) => {
    const p = spawn(process.execPath, [path.join(HERE, 'slip-draw.js')], { cwd: HERE, env: { PATH: process.env.PATH, HOME: process.env.HOME, FONTCONFIG_FILE: fontConf } }), out = []
    const t = setTimeout(() => p.kill('SIGKILL'), 20_000)
    p.stdout.on('data', (b) => out.push(b)); p.stderr.on('data', () => {}); p.stdin.on('error', () => {})
    p.on('error', () => { clearTimeout(t); resolve(null) })
    p.on('close', (code) => { clearTimeout(t); const b = Buffer.concat(out); resolve(code === 0 && b.length > 500 ? b : null) })
    p.stdin.end(JSON.stringify(data))
  })
}
const WORDS = {
  si: { name: 'නම', address: 'Address', phone: 'Phone', delivery: 'Delivery', free: 'Free', off: 'අඩුව', total: 'එකතුව', ok: 'Confirm කළා', order: 'Order' },
  sl: { name: 'Nama', address: 'Address', phone: 'Phone', delivery: 'Delivery', free: 'Free', off: 'Offer', total: 'Total', ok: 'Confirmed', order: 'Order' },
  en: { name: 'Name', address: 'Address', phone: 'Phone', delivery: 'Delivery', free: 'Free', off: 'Offer', total: 'Total', ok: 'Confirmed', order: 'Order' },
}
function slipRows(o, w) {
  return [null, [o.item, 'x ' + o.qty], ...o.v.map(([a, b]) => [a, b]), null, [w.name, o.name], [w.address, o.address], [w.phone, o.phone], null,
    ...(o.off ? [[`${w.off}${o.code ? ' ' + o.code : ''}`, '- ' + money(o.off)]] : []), [w.delivery, o.delivery ? money(o.delivery) : w.free]]
}
const slipText = (shop, o, w, ok) => `*${shop}*${ok ? `\n✅ *${w.ok}: ${w.order} ${o.no}*` : ''}\n` + slipRows(o, w).map((r) => (r ? `${r[0]}: ${r[1]}` : '──────────')).join('\n') + `\n──────────\n*${w.total}: ${money(o.total)}*`

// ---------------- the WhatsApp of a shop ----------------
let wa = null
const quiet = { level: 'silent', child: () => quiet, trace() {}, debug() {}, info() {}, warn() {}, error() {}, fatal() {} }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const userOf = (jid) => String(jid || '').split('@')[0].split(':')[0]

/** For the tests another "library" can be put here. */
export const setWa = (x) => { wa = x }
async function waLib() {
  if (wa) return wa
  const b = await import('@whiskeysockets/baileys'), { useEncryptedMultiFileAuthState } = await import('./wa-authstate.js')
  return (wa = { make: b.default, Browsers: b.Browsers, version: b.fetchLatestBaileysVersion, auth: useEncryptedMultiFileAuthState, normal: b.normalizeMessageContent, download: b.downloadMediaMessage, proto: b.proto })
}

function startShop(x) {
  if (x.s) return x.s
  const s = x.s = { status: 'starting', code: null, sock: null, stop: false, sent: new Map(), pairEnds: 0, fails: 0 }
  const login = path.join(x.home, 'wa')
  const chain = new Map()
  s.end = () => { s.stop = true; clearTimeout(s.pairT); clearTimeout(s.againT); try { s.sock?.end(undefined) } catch {} if (x.s === s) x.s = null }
  s.logout = async () => {
    const k = s.sock
    s.stop = true; clearTimeout(s.pairT); clearTimeout(s.againT)
    try { if (s.status === 'connected') await Promise.race([k.logout(), sleep(8000)]) } catch {}
    try { k?.end(undefined) } catch {}
    if (x.s === s) x.s = null
    fs.rmSync(login, { recursive: true, force: true })
  }
  const unlinked = (why) => { s.end(); fs.rmSync(login, { recursive: true, force: true }); x.d.wa = null; x.save(); if (why) tell(x, 'messages', x.d.name, 'The shop number was unlinked in WhatsApp. Link it again in Zonara.') }

  async function open() {
    if (s.stop) return
    const lib = await waLib(), { state, saveCreds } = await lib.auth(login)
    const { version } = await lib.version().catch(() => ({}))
    if (s.stop) return
    const sock = s.sock = lib.make({
      version, auth: state, logger: quiet, browser: lib.Browsers.ubuntu('Chrome'), markOnlineOnConnect: false, syncFullHistory: false, shouldSyncHistoryMessage: () => false,
      // for votes (the question must be known to read them) and for a phone that asks for a message again
      getMessage: async (key) => { const p = x.talks.polls?.[key.id]?.m; return p ? lib.proto.Message.decode(Buffer.from(p, 'base64')) : s.sent.get(key.id) },
    })
    const mineNow = () => s.sock === sock && !s.stop
    sock.ev.on('creds.update', () => { if (!s.stop) saveCreds() })
    let asking = false
    const askCode = async () => {
      if (asking || s.code || s.status === 'connected' || !mineNow() || sock.authState.creds.registered) return
      asking = true
      try { const c = await sock.requestPairingCode(x.d.wa.number); s.code = c?.match(/.{1,4}/g)?.join('-') || c; s.status = 'pairing' } catch (e) { console.log(`[seller ${x.d.id.slice(0, 6)}] code: ${e?.name || 'Error'}`); if (++s.fails < 4) setTimeout(() => { asking = false; askCode() }, 3000); return }
      asking = false
    }
    if (!sock.authState.creds.registered && !sock.authState.creds.me) {
      s.code = null; s.status = 'pairing'
      setTimeout(askCode, 8000)
      if (!s.pairT) { s.pairEnds = now() + 3 * MIN; s.pairT = setTimeout(() => { if (s.status !== 'connected') unlinked() }, 3 * MIN) }
    }
    sock.ev.on('connection.update', ({ connection, lastDisconnect, qr }) => {
      if (!mineNow()) return
      if (qr) askCode()
      if (connection === 'open') {
        clearTimeout(s.pairT); s.pairT = null; s.code = null; s.status = 'connected'; s.fails = 0
        if (!x.d.wa.linked) { x.d.wa.linked = now(); x.save() }
      } else if (connection === 'close') {
        const code = lastDisconnect?.error?.output?.statusCode
        if (code === 401) return unlinked(true)
        if (s.status === 'connected') s.status = 'reconnecting'
        s.againT = setTimeout(() => open().catch(() => { s.againT = setTimeout(open, 20_000) }), Math.min(60_000, 3000 * 2 ** Math.min(4, s.fails++)))
      }
    })
    const one = (key, f) => { const p = (chain.get(key) || Promise.resolve()).then(f).catch((e) => console.log(`[seller ${x.d.id.slice(0, 6)}] ${e?.name || 'Error'}`)); chain.set(key, p); p.finally(() => { if (chain.get(key) === p) chain.delete(key) }) }
    sock.ev.on('messages.upsert', ({ messages, type }) => {
      if (!mineNow()) return
      for (const m of messages || []) {
        const k = m.key || {}, to = k.remoteJid
        if (!m.message || !/@(s\.whatsapp\.net|lid)$/.test(String(to))) continue
        const at = (Number(m.messageTimestamp?.low ?? m.messageTimestamp) || now() / 1000) * 1000
        const jid = to.endsWith('@lid') && k.remoteJidAlt ? userOf(k.remoteJidAlt) + '@s.whatsapp.net' : userOf(to) + '@' + to.split('@')[1]
        if (!k.fromMe && type !== 'notify') continue
        one(jid, () => heard(x, s, lib, { jid, to, m, at, me: !!k.fromMe }))
      }
    })
    sock.ev.on('messages.update', (ups) => {
      if (!mineNow()) return
      for (const { key, update } of ups || []) {
        for (const v of update?.pollUpdates || []) {
          const q = x.talks.polls?.[key?.id]
          if (!q || v.pollUpdateMessageKey?.fromMe) continue
          const picked = (v.vote?.selectedOptions || []).map((h) => Buffer.from(h).toString('hex'))
          const o = picked.length && q.opts.find((z) => picked.includes(crypto.createHash('sha256').update(z.t).digest('hex')))
          if (o) one(q.jid, () => tapped(x, s, q, key.id, o))
        }
      }
    })
  }
  open().catch((e) => { console.log(`[seller ${x.d.id.slice(0, 6)}] start: ${e?.name || 'Error'}`); s.againT = setTimeout(() => open().catch(() => {}), 15_000) })
  return s
}

// ---------------- talks ----------------
function talkOf(x, jid, to) {
  const by = x.talks.by
  if (!by[jid]) {
    const all = Object.entries(by)
    if (all.length >= MAX.talks) for (const [k] of all.sort((a, b) => a[1].at - b[1].at).slice(0, 100)) delete by[k]
    by[jid] = { to, at: 0, msgs: [], c: {}, mode: 'bot', unread: 0 }
  }
  if (to) by[jid].to = to
  return by[jid]
}
function note(x, t, m) {
  t.msgs.push({ i: id(5), at: now(), ...m })
  while (t.msgs.length > MAX.msgs) { const o = t.msgs.shift(); if (o.f && !x.orders.list.some((r) => r.slip === o.f) && !x.d.products.some((p) => p.photos.includes(o.f))) dropFile(x, o.f) }
  t.at = now()
  x.saveTalks()
}
const lastOrder = (x, jid) => { const o = x.orders.list.findLast((r) => r.jid === jid); return o && now() - o.at < 60 * DAY ? o : null }

/** A message came in, or the shop answered from its own phone. */
async function heard(x, s, lib, { jid, to, m, at, me }) {
  if (me && (s.sent.has(m.key.id) || x.talks.polls?.[m.key.id])) return   // our own
  const c = lib.normal(m.message) || {}
  if (c.protocolMessage || c.reactionMessage || c.pollUpdateMessage || c.senderKeyDistributionMessage && !c.conversation) return
  const img = c.imageMessage, text = lines(c.conversation || c.extendedTextMessage?.text || img?.caption || c.videoMessage?.caption || c.documentMessage?.caption || '', 2000)
  const pdf = /pdf|image/.test(c.documentMessage?.mimetype || c.documentWithCaptionMessage?.message?.documentMessage?.mimetype || '')
  const kind = img ? 'photo' : c.audioMessage ? 'voice' : c.videoMessage ? 'video' : c.documentMessage || c.documentWithCaptionMessage ? 'file' : c.stickerMessage ? 'sticker' : c.locationMessage ? 'place' : c.contactMessage ? 'contact' : 'text'
  if (kind === 'text' && !text) return
  if (!me && s.seen?.has(m.key.id)) return
  ;(s.seen ??= new Set()).add(m.key.id); if (s.seen.size > 2000) s.seen = new Set([...s.seen].slice(-1000))
  const t = talkOf(x, jid, to)
  if (me) {   // the owner writes on the phone: the bot keeps quiet in this chat for a while
    if (at < now() - 10 * MIN) return
    note(x, t, { me: 1, by: 'WhatsApp', t: text || `[${kind}]` })
    t.mode = 'person'; t.quietTill = now() + HOUR; t.unread = 0
    return
  }
  if (m.pushName) t.name ||= line(m.pushName, 60)
  let f = '', buf = null
  if (img && Number(img.fileLength?.low ?? img.fileLength ?? 0) < 12 * 1048576) {
    try { buf = await picture(await lib.download(m, 'buffer', {}, { logger: quiet, reuploadRequest: s.sock.updateMediaMessage }), 1600); f = putFile(x, buf) } catch {}
  }
  note(x, t, { t: text || (kind === 'photo' ? '' : `[${kind}]`), ...(f ? { f } : {}) })
  t.unread++
  if (at < now() - 15 * MIN || t.c.spam > now()) return   // old messages after a time without a connection are only shown
  const input = kind === 'text' ? { text } : kind === 'photo' || (kind === 'file' && pdf) ? { photo: true, text } : { other: true }
  if (kind !== 'sticker') await answer(x, s, t, jid, input, buf, f)
}
/** A choice was tapped. A tap on an older question counts when it still makes sense. */
async function tapped(x, s, q, pid, o) {
  const t = x.talks.by[q.jid]
  if (!t) return
  note(x, t, { t: o.t, tap: 1 })
  const c = t.c
  if (t.c.poll !== pid) {
    const same = q.pid && c.d?.pid === q.pid && !['yes', 'sure', 'pay'].includes(c.d.step)
    if (/^(menu|person|mine)$/.test(o.k)) c.d = {}
    else if (/^(p:|photos|order|more)/.test(o.k)) c.d = { step: q.step, pid: q.pid, page: q.page }
    else if (same && /^[vq]:/.test(o.k)) { c.d.step = q.step; c.d.opt = q.opt }
    else return
  }
  await answer(x, s, t, q.jid, { tap: o.k })
}

async function answer(x, s, t, jid, input, buf = null, f = '') {
  const c = t.c
  if (t.mode === 'person') {
    if (t.quietTill && t.quietTill < now()) { t.mode = 'bot'; delete t.quietTill; delete t.who } else {
      if (t.quietTill) t.quietTill = Math.max(t.quietTill, now() + 30 * MIN)
      if (now() - (t.told || 0) > 3 * MIN) { t.told = now(); tell(x, 'messages', `${nameOf(t, jid)} · ${x.d.name}`, input.text || 'New message') }
      // a slip is kept with its order also while a person answers
      const o = input.photo && lastOrder(x, jid)
      if (o && f && o.pay !== 'cod' && ['wait', 'no'].includes(o.paid)) await slipIn(x, o, f, buf)
      x.saveTalks()
      return
    }
  }
  if (x.d.botOn === false || isOff(x)) return x.saveTalks()
  const plan = sellerPlan(x.d.owner)
  if (plan.ended) {
    if (now() - (db.used[x.d.owner]?.told || 0) > 7 * DAY || db.used[x.d.owner]?.toldM !== month()) {
      const u = db.used[x.d.owner] ||= { m: month(), n: plan.used }; u.told = now(); u.toldM = month(); saveCfg()
      C.notify?.(x.d.owner, x.d.name, `Your ${plan.free} free orders of this month are used. ${db.cfg.stop ? 'The bot stopped.' : 'The bot takes no more orders.'} Get Seller Pro to go on.`)
    }
    if (db.cfg.stop) return x.saveTalks()
  }
  // somebody (or another bot) that never stops writing
  const hits = c.hits = (c.hits || []).filter((z) => now() - z < 10 * MIN)
  hits.push(now())
  if (hits.length > 40) { c.spam = now() + HOUR; t.mode = 'person'; return x.saveTalks() }
  if (input.other) input = { photo: true, other: true }
  const mine = lastOrder(x, jid), bad = !!t.bad
  const r = think(x.d, c, input, { mine: input.other ? null : mine, canOrder: !plan.ended && !bad })
  c.met = true
  let order = null
  if (r.order) {
    order = makeOrder(x, jid, t, r.order)
    if (!order) { const again = think(x.d, c, { tap: 'order' }, { mine }); r.out.push(...again.out) } else r.ordered(order)
  }
  if (r.pay && (order || mine)) { const o = order || x.orders.list.find((z) => z.no === r.pay.no) || mine; o.pay = r.pay.how; o.paid = r.pay.how === 'cod' ? 'cod' : 'wait'; o.payAt = now(); x.saveOrders() }
  if (r.slip && f) { const o = x.orders.list.find((z) => z.no === r.slip); if (o) await slipIn(x, o, f, buf) }
  if (r.person) { t.mode = 'person'; t.told = now(); t.quietTill = now() + 6 * HOUR; tell(x, 'messages', `${nameOf(t, jid)} · ${x.d.name}`, 'Needs a person' + (input.text ? ': ' + input.text.slice(0, 80) : '')) }
  x.saveTalks()
  await speak(x, s, t, jid, r.out)
}
const nameOf = (t, jid) => t.name || '+' + userOf(jid)

async function slipIn(x, o, f, buf) {
  let mark = ''
  try { mark = await markOf(buf) } catch {}
  const same = mark && x.orders.list.find((z) => z.no !== o.no && z.mark && apart(z.mark, mark) <= 10)
  Object.assign(o, { slip: f, mark, paid: 'slip', slipAt: now(), dup: same ? { no: same.no, at: same.slipAt || same.at, slip: same.slip } : null })
  x.saveOrders()
  tell(x, 'orders', same ? `⚠️ Slip used before · ${o.no}` : `Slip for order ${o.no}`, `${o.name} · ${money(o.total)}`)
}

/** null = somebody else took the last one. */
function makeOrder(x, jid, t, d) {
  const p = x.d.products.find((z) => z.id === d.pid), vals = d.v.map((z) => z[1]), k = keyOf(vals), n = p ? left(p, vals) : 0
  if (!p || (n !== null && n < d.qty)) return null
  if (n !== null) { p.stock[k] = n - d.qty; x.save() }
  const o = { no: ++x.orders.seq, at: now(), jid, state: 'new', pay: '', paid: '', cost: (p.cost || 0) * d.qty, k, ...d }
  x.orders.list.push(o)
  if (x.orders.list.length > MAX.orders) x.orders.list.splice(0, x.orders.list.length - MAX.orders)
  if (d.code) { const c = x.d.offers.find((z) => z.code === d.code); if (c) { c.used = (c.used || 0) + 1; x.save() } }
  t.name = d.name || t.name
  countOrder(x.d.owner)
  x.saveOrders()
  tell(x, 'orders', `New order ${o.no}`, `${d.name} · ${d.item} x${d.qty} · ${money(d.total)}`)
  return o
}
function giveBack(x, o) {
  const p = x.d.products.find((z) => z.id === o.pid)
  if (p && !o.back && Object.hasOwn(p.stock || {}, o.k)) { p.stock[o.k] += o.qty; x.save() }
  o.back = true
}

/** Sends what the bot says, at the speed of a person who types. */
async function speak(x, s, t, jid, out) {
  const L = x.d.lang !== 'auto' ? x.d.lang : t.c.lang || 'si', w = WORDS[L]
  for (const o of out) {
    if (s.stop || s.status !== 'connected') return
    const long = (o.text || o.ask?.q || '').length
    try { await s.sock.sendPresenceUpdate('composing', t.to) } catch {}
    await sleep(x.fast ? 0 : 700 + Math.min(1800, long * 18) + Math.random() * 500)
    if (o.photos) {
      const p = x.d.products.find((z) => z.id === o.photos)
      for (const [i, f] of (p?.photos || []).entries()) {
        const b = getFile(x, f)
        if (b) await post(x, s, t, { image: b, ...(i ? {} : { caption: `*${p.name}*\n${money(p.price)}${p.about ? '\n' + p.about : ''}` }) }, { t: i ? '' : `${p.name} · ${money(p.price)}`, f })
      }
    } else if (o.slip || o.done) {
      const d = o.slip || o.done, ok = !!o.done
      const b = await drawSlip({ shop: x.d.name, no: d.no ? `${w.order} ${d.no}` : '', rows: slipRows(d, w), total: money(d.total), labels: { total: w.total }, ok: ok ? w.ok : '' })
      const words = slipText(x.d.name, d, w, ok)
      if (b) await post(x, s, t, { image: b, caption: ok ? o.text : words.split('\n').at(-1) }, { t: words, slip: 1 }); else await post(x, s, t, { text: words + (ok ? '\n\n' + o.text : '') }, { t: words, slip: 1 })
    } else if (o.ask) {
      const opts = [], used = new Set()
      for (const z of o.ask.opts.slice(0, MAX_OPTS)) { let n = z.t.slice(0, 95); while (used.has(n)) n += '.'; used.add(n); opts.push({ k: z.k, t: n }) }
      let q = o.ask.q
      if (q.length > 240) { await post(x, s, t, { text: q.slice(0, q.lastIndexOf('\n\n')) }, { t: q.slice(0, q.lastIndexOf('\n\n')) }); q = q.slice(q.lastIndexOf('\n\n') + 2).slice(0, 240) }
      const m = await post(x, s, t, { poll: { name: q, values: opts.map((z) => z.t), selectableCount: 1 } }, { t: q, ask: opts.map((z) => z.t) })
      if (m?.key?.id) {
        const all = x.talks.polls ||= {}, d = t.c.d || {}
        all[m.key.id] = { jid, at: now(), opts, step: d.step, opt: d.opt, pid: d.pid, page: d.page, m: Buffer.from(wa.proto.Message.encode(m.message).finish()).toString('base64') }
        t.c.poll = m.key.id
        const own = Object.entries(all).filter(([, v]) => v.jid === jid)
        for (const [k] of own.slice(0, -8)) delete all[k]
        x.saveTalks()
      }
    } else if (o.text) await post(x, s, t, { text: o.text }, { t: o.text })
  }
  try { await s.sock.sendPresenceUpdate('paused', t.to) } catch {}
}
async function post(x, s, t, content, own) {
  if (!s || s.status !== 'connected') throw new Bad('offline', 'The shop number is not connected now.', 503)
  const m = await s.sock.sendMessage(t.to, content)
  if (m?.key?.id) { s.sent.set(m.key.id, m.message); if (s.sent.size > 300) s.sent.delete(s.sent.keys().next().value) }
  note(x, t, { me: 1, ...own })
  return m
}
/** A line from the shop about an order (paid, sent, ...). It goes out when the number is connected. */
async function tellCustomer(x, o, key, more = '') {
  const t = x.talks.by[o.jid], s = x.s
  if (!t || s?.status !== 'connected') return false
  const L = x.d.lang !== 'auto' ? x.d.lang : t.c.lang || 'si'
  try { await post(x, s, t, { text: `${/^st_/.test(key) ? `Order ${o.no}: ` : ''}${say(L, key, { n: o.no, t: money(o.total) })}${more}` }, { t: say(L, key, { n: o.no, t: money(o.total) }) + more }); return true } catch { return false }
}

function tick() {
  const h = new Date(now() + LK).getUTCHours()
  for (const x of shops.values()) {
    // a question to pay: one time only, in the day, while the bot is on
    if (x.d.remind && x.d.botOn !== false && !isOff(x) && h >= 8 && h < 21 && x.s?.status === 'connected' && !sellerPlan(x.d.owner).ended) {
      for (const o of x.orders.list.slice(-200)) if (o.pay === 'bank' && o.paid === 'wait' && !o.asked && o.state === 'new' && now() - o.at > 5 * HOUR && now() - o.at < 2 * DAY) { o.asked = now(); x.saveOrders(); tellCustomer(x, o, 'remind'); break }
    }
    for (const [k, v] of Object.entries(x.talks.polls || {})) if (now() - v.at > 14 * DAY) delete x.talks.polls[k]
    // chats nobody wrote in for three months go away, with their pictures
    for (const [j, t] of Object.entries(x.talks.by)) if (now() - t.at > 90 * DAY && !t.bad) { for (const m of t.msgs) if (m.f && !x.orders.list.some((r) => r.slip === m.f) && !x.d.products.some((p) => p.photos.includes(m.f))) dropFile(x, m.f); delete x.talks.by[j]; x.saveTalks() }
  }
}

// ---------------- what the app sees ----------------
const waOut = (x) => ({ number: x.d.wa?.number || '', linked: !!x.d.wa?.linked, status: x.s?.status || 'off', code: x.s?.code || null, left: x.s?.status === 'pairing' ? Math.max(0, x.s.pairEnds - now()) : 0 })
function shopOut(x, acc) {
  const own = x.d.owner === acc, me = x.d.staff.find((s) => s.acc === acc)
  const can = own ? PERMS : me?.can || []
  const talks = Object.values(x.talks.by)
  const today = x.orders.list.filter((o) => dayOf(o.at) === dayOf() && o.state !== 'cancelled')
  const week = can.includes('profit') ? Array.from({ length: 7 }, (_, i) => { const d = dayOf(now() - (6 - i) * DAY); return x.orders.list.filter((o) => o.state !== 'cancelled' && dayOf(o.at) === d).reduce((a, o) => a + o.total, 0) }) : null
  return {
    id: x.d.id, name: x.d.name, kind: x.d.kind, hello: x.d.hello, lang: x.d.lang, delivery: x.d.delivery, bank: own ? x.d.bank : '', cod: x.d.cod, remind: x.d.remind, botOn: x.d.botOn !== false,
    own, can, off: isOff(x), wa: own ? waOut(x) : { linked: !!x.d.wa?.linked, status: x.s?.status || 'off' }, plan: own ? sellerPlan(x.d.owner) : null,
    today: { orders: today.length, ...(can.includes('profit') ? { sales: today.reduce((a, o) => a + o.total, 0), profit: today.reduce((a, o) => a + (o.cost ? o.total - o.delivery - o.cost : 0), 0), week } : {}) },
    slips: can.includes('orders') ? x.orders.list.filter((o) => o.paid === 'slip' && o.state !== 'cancelled').length : 0,
    fresh: can.includes('orders') ? x.orders.list.filter((o) => o.state === 'new').length : 0,
    needs: can.includes('messages') ? talks.filter((t) => t.mode === 'person' && t.unread).length : 0,
    products: x.d.products.length, offers: x.d.offers.length, staff: x.d.staff.length,
  }
}
const orderOut = (x, o, full = false) => ({ no: o.no, at: o.at, name: o.name, item: o.item, v: o.v, qty: o.qty, total: o.total, state: o.state, pay: o.pay, paid: o.paid, dup: o.dup ? { no: o.dup.no, at: o.dup.at } : null, ...(full ? { address: o.address, phone: o.phone, each: o.each, off: o.off, code: o.code, delivery: o.delivery, track: o.track || '', ref: o.ref || '', slip: o.slip || '', dupSlip: o.dup?.slip || '', jid: o.jid, shop: x.d.name } : {}) })
const productOut = (p, profit) => ({ id: p.id, name: p.name, about: p.about || '', also: p.also || [], price: p.price, ...(profit ? { cost: p.cost || 0 } : {}), photos: p.photos, opts: p.opts, stock: Object.entries(p.stock || {}).map(([k, n]) => [k ? k.split('\u001f') : [], n]), prices: Object.entries(p.prices || {}).map(([k, n]) => [k ? k.split('\u001f') : [], n]), off: !!p.off, left: Object.values(p.stock || {}).reduce((a, n) => a + n, 0), counted: Object.keys(p.stock || {}).length > 0 })
const talkRow = (x, j, t) => ({ id: j, name: nameOf(t, j), phone: /@s\./.test(j) ? '+' + userOf(j) : '', at: t.at, unread: t.unread, mode: t.mode, who: t.who?.name || '', last: t.msgs.at(-1) ? { me: !!t.msgs.at(-1).me, t: t.msgs.at(-1).t.split('\n')[0].slice(0, 80), photo: !!t.msgs.at(-1).f } : null, bad: !!t.bad })

function cleanProduct(x, b, old) {
  const name = line(b.name, 80)
  if (!name) throw new Bad('name', 'Type the name of the product.')
  const price = int(b.price, 0, 100_000_000, -1)
  if (!(price > 0)) throw new Bad('price', 'Type the price.')
  const opts = [], names = new Set()
  for (const o of (Array.isArray(b.opts) ? b.opts : []).slice(0, MAX.opts)) {
    const n = line(o?.name, 30), seen = new Set(), values = (Array.isArray(o?.values) ? o.values : []).map((v) => line(v, 40)).filter((v) => plain(v) && !seen.has(plain(v)) && seen.add(plain(v))).slice(0, MAX.values)
    if (!n || !values.length) continue
    if (names.has(plain(n))) throw new Bad('opts', `"${n}" is there twice.`)
    names.add(plain(n)); opts.push({ name: n, values })
  }
  const kinds = opts.reduce((l, o) => l.flatMap((a) => o.values.map((v) => [...a, v])), [[]])
  if (kinds.length > MAX.kinds) throw new Bad('opts', 'That is too many kinds. Take some choices away.')
  const read = (l, min) => new Map((Array.isArray(l) ? l : []).filter((r) => Array.isArray(r) && Array.isArray(r[0])).map(([v, n]) => [keyOf(v.map((z) => line(z, 40))), int(n, min, 100_000_000)]))
  const st = read(b.stock, 0), pr = read(b.prices, 1), stock = {}, prices = {}
  for (const k of kinds) { const key = keyOf(k); if (opts.length || st.has(key)) stock[key] = Math.min(100_000, st.get(key) ?? 0); if (pr.has(key) && pr.get(key) !== price) prices[key] = pr.get(key) }
  const photos = (Array.isArray(b.photos) ? b.photos : []).map(String).filter((f) => fileOf(x, f) && fs.existsSync(fileOf(x, f))).slice(0, MAX.photos)
  for (const f of old?.photos || []) if (!photos.includes(f)) dropFile(x, f)
  return { id: old?.id || id(5), name, about: lines(b.about, 300), also: (Array.isArray(b.also) ? b.also : []).map((v) => line(v, 40)).filter(Boolean).slice(0, 10), price, cost: b.cost === undefined ? old?.cost || 0 : int(b.cost, 0, 100_000_000, 0), photos, opts, stock, prices, off: b.off === true }
}

const hits = new Map()
function limit(k, max, ms) { const l = (hits.get(k) || []).filter((t) => now() - t < ms); if (l.length >= max) throw new Bad('too_many', 'Too many tries. Wait a few minutes and try again.', 429); l.push(now()); hits.set(k, l); if (hits.size > 5000) for (const [a, b] of hits) if (now() - b.at(-1) > HOUR) hits.delete(a) }

const DO = {
  state(acc, b) {
    const mine = mineOf(acc), others = staffOf(acc), x = b.shop ? shops.get(String(b.shop)) : mine || others[0], ok = x && (x.d.owner === acc || others.includes(x))
    return { on: db.cfg.on, kinds: KINDS, shop: ok ? shopOut(x, acc) : null, shops: [mine, ...others].filter(Boolean).map((y) => ({ id: y.d.id, name: y.d.name, own: y.d.owner === acc })), asks: asksOf(acc).map((y) => ({ id: y.d.id, name: y.d.name })) }
  },
  shop(acc, b) {
    if (!db.cfg.on) throw new Bad('off', 'Not available right now. Please try again later.', 503)
    let x = mineOf(acc)
    const name = line(b.name ?? x?.d.name, 40)
    if (!name) throw new Bad('name', 'Type the name of your shop.')
    if (!x) x = hold({ id: id(8), owner: acc, name, kind: 'other', hello: '', lang: 'auto', delivery: 0, bank: '', cod: true, remind: true, botOn: true, products: [], offers: [], staff: [], wa: null, made: now() }, { seq: 1000, list: [] }, { by: {} })
    const d = x.d
    d.name = name
    if (b.kind !== undefined) d.kind = KINDS.includes(b.kind) ? b.kind : 'other'
    if (b.hello !== undefined) d.hello = lines(b.hello, 200)
    if (['auto', 'si', 'sl', 'en'].includes(b.lang)) d.lang = b.lang
    if (b.delivery !== undefined) d.delivery = int(b.delivery, 0, 1_000_000, 0)
    if (b.bank !== undefined) d.bank = lines(b.bank, 400)
    if (b.cod !== undefined) d.cod = b.cod === true
    if (b.remind !== undefined) d.remind = b.remind === true
    if (b.botOn !== undefined) d.botOn = b.botOn === true
    if (d.wa?.linked && !x.s) startShop(x)
    x.save(); x.save.now()
    return { shop: shopOut(x, acc) }
  },
  async link(acc, b) {
    const x = shopFor(acc, b.shop, 'owner'), n = C.cleanNumber(b.number)
    if (isOff(x) || C.botsOff) throw new Bad('off', 'Not available right now. Please try again later.', 503)
    if (!/^\d{9,15}$/.test(n)) throw new Bad('number', 'Enter the number with its country code, like 94711234567.')
    if (x.d.wa?.linked) throw new Bad('linked', 'A number is linked already. Unlink it first.', 409)
    if (C.isBotNumber(n)) throw new Bad('bot_number', 'This number is used by the WhatsApp bot. The shop needs its own number.', 409)
    if (sellerHas(n)) throw new Bad('used', 'This number is linked to another shop.', 409)
    limit('link|' + acc, 6, 10 * MIN); limit('linkn|' + n, 6, 10 * MIN)
    x.s?.end()
    fs.rmSync(path.join(x.home, 'wa'), { recursive: true, force: true })
    x.d.wa = { number: n, linked: 0 }; x.save()
    const s = startShop(x)
    for (let i = 0; i < 100 && !s.code && !s.stop && s.status !== 'connected'; i++) await sleep(250)
    if (!s.code && s.status !== 'connected') { s.end(); x.d.wa = null; x.save(); throw new Bad('no_code', 'WhatsApp did not give a code. Check the number and try again in a minute.', 503) }
    return { wa: waOut(x) }
  },
  async unlink(acc, b) {
    const x = shopFor(acc, b.shop, 'owner')
    if (x.s) await x.s.logout(); else fs.rmSync(path.join(x.home, 'wa'), { recursive: true, force: true })
    x.d.wa = null; x.save()
    return { wa: waOut(x) }
  },
  remove(acc, b) { const x = shopFor(acc, b.shop, 'owner'); if (b.sure !== x.d.name) throw new Bad('sure', 'Type the name of the shop.'); dropShop(x); return {} },

  products(acc, b) { const x = shopFor(acc, b.shop); return { products: x.d.products.map((p) => productOut(p, canDo(x, acc, 'profit'))), can: canDo(x, acc, 'products') } },
  async photo(acc, b) {
    const x = shopFor(acc, b.shop, 'products')
    limit('photo|' + acc, 120, HOUR)
    return { photo: putFile(x, await picture(Buffer.from(String(b.data || ''), 'base64'))) }
  },
  product(acc, b) {
    const x = shopFor(acc, b.shop, 'products'), i = b.id ? x.d.products.findIndex((p) => p.id === b.id) : -1
    if (b.id && i < 0) throw new Bad('gone', 'This product is not here any more.', 404)
    if (b.remove) { for (const f of x.d.products[i].photos) dropFile(x, f); x.d.products.splice(i, 1); x.save(); return {} }
    if (i < 0 && x.d.products.length >= MAX.products) throw new Bad('many', 'Your shop is full.')
    if (!canDo(x, acc, 'profit')) delete b.cost
    const p = cleanProduct(x, b, x.d.products[i])
    if (x.d.products.some((z, n) => n !== i && plain(z.name) === plain(p.name))) throw new Bad('name', 'You have a product with this name.')
    if (i < 0) x.d.products.push(p); else x.d.products[i] = p
    x.save()
    return { product: productOut(p, canDo(x, acc, 'profit')) }
  },

  orders(acc, b) {
    const x = shopFor(acc, b.shop, 'orders'), f = String(b.filter || 'all')
    const is = { all: () => true, new: (o) => o.state === 'new', slip: (o) => o.paid === 'slip', cod: (o) => o.pay === 'cod', sent: (o) => o.state === 'sent' || o.state === 'packed' }[f] || (() => true)
    return { orders: x.orders.list.filter((o) => is(o) && (f === 'all' || o.state !== 'cancelled')).slice(-200).reverse().map((o) => orderOut(x, o)) }
  },
  order(acc, b) { const x = shopFor(acc, b.shop, 'orders'), o = x.orders.list.find((z) => z.no === +b.no); if (!o) throw new Bad('gone', 'This order is not here any more.', 404); return { order: orderOut(x, o, true) } },
  async orderSet(acc, b) {
    const x = shopFor(acc, b.shop, 'orders'), o = x.orders.list.find((z) => z.no === +b.no)
    if (!o) throw new Bad('gone', 'This order is not here any more.', 404)
    if (o.state === 'cancelled') throw new Bad('cancelled', 'This order was cancelled.', 409)
    let told = null
    if (b.pay === 'ok') {
      if (o.paid === 'ok') return { order: orderOut(x, o, true) }
      const ref = plain(line(b.ref, 40)).replace(/ /g, '')
      const same = ref && x.orders.list.find((z) => z.no !== o.no && z.ref === ref)
      if (same) throw new Bad('ref_used', `Reference ${line(b.ref, 40)} was used for order ${same.no}.`, 409)
      o.paid = 'ok'; o.ref = ref; told = tellCustomer(x, o, 'paidOk')
    } else if (b.pay === 'no') { o.paid = 'no'; told = tellCustomer(x, o, 'paidNo') } else if (b.state === 'cancelled') { o.state = 'cancelled'; giveBack(x, o); told = tellCustomer(x, o, 'st_cancelled') } else if (['new', 'packed', 'sent', 'delivered'].includes(b.state)) {
      if (b.track !== undefined) o.track = line(b.track, 60)
      const was = o.state
      o.state = b.state
      if (b.state === 'delivered' && o.pay === 'cod') o.paid = 'ok'
      const L = x.d.lang !== 'auto' ? x.d.lang : x.talks.by[o.jid]?.c.lang || 'si'
      if (was !== b.state && b.state !== 'new') told = tellCustomer(x, o, 'st_' + b.state, b.state === 'sent' && o.track ? '\n' + say(L, 'track', { t: o.track }) : '')
    } else if (b.track !== undefined) o.track = line(b.track, 60)
    x.saveOrders()
    return { told: told ? await told : false, order: orderOut(x, o, true) }
  },

  talks(acc, b) {
    const x = shopFor(acc, b.shop, 'messages')
    return { talks: Object.entries(x.talks.by).filter(([, t]) => t.msgs.length).sort((p, q) => (q[1].mode === 'person' && q[1].unread ? 1 : 0) - (p[1].mode === 'person' && p[1].unread ? 1 : 0) || q[1].at - p[1].at).slice(0, 200).map(([j, t]) => talkRow(x, j, t)) }
  },
  talk(acc, b) {
    const x = shopFor(acc, b.shop, 'messages'), t = x.talks.by[String(b.id)]
    if (!t) throw new Bad('gone', 'This chat is not here any more.', 404)
    if (t.unread) { t.unread = 0; x.saveTalks() }
    return { talk: talkRow(x, String(b.id), t), msgs: t.msgs.map(({ i, at, me, t: w, f, by, ask, tap, slip }) => ({ i, at, me: !!me, t: w, ...(f ? { f } : {}), ...(by ? { by } : {}), ...(ask ? { ask } : {}), ...(tap ? { tap: true } : {}), ...(slip ? { slip: true } : {}) })) }
  },
  async talkSend(acc, b) {
    const x = shopFor(acc, b.shop, 'messages'), t = x.talks.by[String(b.id)], text = lines(b.text, 2000)
    if (!t) throw new Bad('gone', 'This chat is not here any more.', 404)
    if (!text && !b.data) throw new Bad('empty', 'Type a message.')
    limit('send|' + acc, 60, 5 * MIN)
    const me = whoIs(x, acc)
    if (t.mode === 'person' && t.who && t.who.acc !== acc && now() - t.who.at < 5 * MIN && !b.over) throw new Bad('busy', `${t.who.name} is answering this customer.`, 409)
    if (b.data) { const p = await picture(Buffer.from(String(b.data), 'base64')); await post(x, x.s, t, { image: p, ...(text ? { caption: text } : {}) }, { t: text, f: putFile(x, p), by: me }) } else await post(x, x.s, t, { text }, { t: text, by: me })
    t.mode = 'person'; t.who = { acc, name: me, at: now() }; t.quietTill = now() + 6 * HOUR; t.unread = 0
    return { talk: talkRow(x, String(b.id), t) }
  },
  talkMode(acc, b) {
    const x = shopFor(acc, b.shop, 'messages'), t = x.talks.by[String(b.id)]
    if (!t) throw new Bad('gone', 'This chat is not here any more.', 404)
    if (b.mode === 'person') { t.mode = 'person'; t.who = { acc, name: whoIs(x, acc), at: now() }; t.quietTill = now() + 6 * HOUR } else { t.mode = 'bot'; delete t.who; delete t.quietTill; t.c = { lang: t.c.lang, met: true, buy: t.c.buy } }
    x.saveTalks()
    return { talk: talkRow(x, String(b.id), t) }
  },
  customers(acc, b) {
    const x = shopFor(acc, b.shop, 'orders'), n = {}
    for (const o of x.orders.list) if (o.state !== 'cancelled') n[o.jid] = (n[o.jid] || 0) + 1
    return { customers: Object.entries(x.talks.by).filter(([j, t]) => n[j] || t.bad).sort((p, q) => (q[1].bad ? 1 : 0) - (p[1].bad ? 1 : 0) || q[1].at - p[1].at).slice(0, 300).map(([j, t]) => ({ id: j, name: nameOf(t, j), phone: /@s\./.test(j) ? '+' + userOf(j) : '', orders: n[j] || 0, bad: !!t.bad })) }
  },
  mark(acc, b) { const x = shopFor(acc, b.shop, 'orders'), t = x.talks.by[String(b.id)]; if (!t) throw new Bad('gone', 'Not here any more.', 404); if (b.bad) t.bad = true; else delete t.bad; x.saveTalks(); return {} },

  offers(acc, b) { const x = shopFor(acc, b.shop, 'products'); return { offers: x.d.offers } },
  offer(acc, b) {
    const x = shopFor(acc, b.shop, 'products'), code = line(b.code, 20).toUpperCase().replace(/[^A-Z0-9]/g, ''), i = x.d.offers.findIndex((o) => o.code === code)
    if (code.length < 3) throw new Bad('code', 'The code needs at least 3 letters or numbers.')
    if (b.remove) { if (i >= 0) x.d.offers.splice(i, 1); x.save(); return { offers: x.d.offers } }
    const o = { code, percent: b.freeDel ? 0 : int(b.percent, 1, 90, 0), freeDel: b.freeDel === true, on: b.on !== false, used: x.d.offers[i]?.used || 0 }
    if (!o.freeDel && !o.percent) throw new Bad('percent', 'Type how many percent off (1 to 90).')
    if (i >= 0) x.d.offers[i] = o; else { if (x.d.offers.length >= MAX.offers) throw new Bad('many', 'Delete an old code first.'); x.d.offers.push(o) }
    x.save()
    return { offers: x.d.offers }
  },

  staff(acc, b) { const x = shopFor(acc, b.shop, 'owner'); return { staff: x.d.staff.map((s) => ({ id: s.id, name: s.name, email: C.accountEmail(s.acc) || s.email, can: s.can, ok: s.ok })) } },
  staffAdd(acc, b) {
    const x = shopFor(acc, b.shop, 'owner'), mail = line(b.email, 120).toLowerCase(), can = PERMS.filter((p) => (b.can || []).includes(p))
    limit('staff|' + acc, 15, HOUR)
    const who = /^\S+@\S+\.\S+$/.test(mail) ? C.accOf(mail) : ''
    if (!who || !C.accountEmail(who)) throw new Bad('no_account', 'Nobody uses Zonara with this email. Ask them to sign up first.')
    if (who === acc) throw new Bad('you', 'This is your own email.')
    if (x.d.staff.some((s) => s.acc === who)) throw new Bad('there', 'This person is in your staff already.')
    if (x.d.staff.length >= MAX.staff) throw new Bad('many', `A shop can have ${MAX.staff} staff.`)
    if (!can.length) throw new Bad('can', 'Choose what this person can do.')
    x.d.staff.push({ id: id(5), acc: who, email: mail, name: line(b.name, 30) || mail.split('@')[0].slice(0, 30), can, ok: false, at: now() })
    x.save()
    C.notify?.(who, x.d.name, 'You were invited to work in this shop. Open Zonara > Seller.')
    return DO.staff(acc, b)
  },
  staffSet(acc, b) {
    const x = shopFor(acc, b.shop, 'owner'), i = x.d.staff.findIndex((s) => s.id === b.id)
    if (i < 0) throw new Bad('gone', 'Not here any more.', 404)
    if (b.remove) x.d.staff.splice(i, 1); else { const can = PERMS.filter((p) => (b.can || []).includes(p)); if (!can.length) throw new Bad('can', 'Choose what this person can do.'); x.d.staff[i].can = can }
    x.save()
    return DO.staff(acc, b)
  },
  /** The invited person says yes or no; or leaves later. */
  join(acc, b) {
    const x = shops.get(String(b.shop)), i = x ? x.d.staff.findIndex((s) => s.acc === acc) : -1
    if (i < 0) throw new Bad('gone', 'This invitation is not here any more.', 404)
    if (b.yes) x.d.staff[i].ok = true; else x.d.staff.splice(i, 1)
    x.save()
    return DO.state(acc, { shop: b.yes ? x.d.id : '' })
  },
}
const whoIs = (x, acc) => (x.d.owner === acc ? x.d.name : x.d.staff.find((s) => s.acc === acc)?.name || 'Staff')

/** /api/seller/<what>; the account is known already. */
export async function sellerApp(req, res, url, body, { acc, sendFile }) {
  const what = url.pathname.slice('/api/seller/'.length)
  if (!acc) return C.send(res, 401, { error: 'bad_token', message: 'Log in to Zonara first.' })
  try {
    if (what === 'file') {
      const x = shopFor(acc, body.shop), f = String(body.f || '')
      const open = x.d.products.some((p) => p.photos.includes(f)) || canDo(x, acc, 'products') && !x.orders.list.some((o) => o.slip === f) && !Object.values(x.talks.by).some((t) => t.msgs.some((m) => m.f === f)) ||
        (canDo(x, acc, 'orders') && x.orders.list.some((o) => o.slip === f)) || (canDo(x, acc, 'messages') && Object.values(x.talks.by).some((t) => t.msgs.some((m) => m.f === f)))
      const b = open && getFile(x, f)
      return b ? sendFile({ data: b, mime: 'image/jpeg' }) : C.send(res, 404, { error: 'not_found' })
    }
    const f = Object.hasOwn(DO, what) && DO[what]
    if (!f) return C.send(res, 404, { error: 'not_found' })
    if (req.method !== 'POST') return C.send(res, 405, { error: 'method' })
    return C.send(res, 200, { ok: true, ...await f(acc, body) })
  } catch (e) {
    if (e instanceof Bad) return C.send(res, e.status, { error: e.code, message: e.message })
    console.log(`[seller] ${what}: ${e?.name || 'Error'}`)
    return C.send(res, 500, { error: 'failed', message: 'Something went wrong. Please try again.' })
  }
}

/** Shamar: the switches and the shops. No customer, no message, no address. */
export function sellerAdmin(body) {
  if (body) {
    if (body.cfg && typeof body.cfg === 'object') {
      const c = body.cfg
      for (const k of ['on', 'paid', 'stop', 'pro', 'premium']) if (typeof c[k] === 'boolean') db.cfg[k] = c[k]
      if (c.free !== undefined) db.cfg.free = int(c.free, 0, 100_000, db.cfg.free)
    }
    if (body.shop) { const s = String(body.shop); db.off = db.off.filter((z) => z !== s && shops.has(z)); if (body.off === true && shops.has(s)) db.off.push(s) }
    saveCfg()
  }
  const list = [...shops.values()].map((x) => { const p = sellerPlan(x.d.owner); return { id: x.d.id, name: x.d.name, kind: x.d.kind, email: C.accountEmail(x.d.owner) || '', made: x.d.made, number: x.d.wa?.number || '', status: x.d.wa?.linked ? x.s?.status || 'off' : 'none', orders: x.orders.list.length, month: p.used, open: p.open, ended: p.ended, staff: x.d.staff.length, off: db.off.includes(x.d.id) } }).sort((a, b) => b.month - a.month || b.orders - a.orders)
  return { ok: true, cfg: { ...db.cfg }, shops: list, connected: list.filter((s) => s.status === 'connected').length }
}

// for the tests
export const _test = { shops, DO, heard, tapped, startShop, tick, flush }
