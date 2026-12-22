// =====================================================================
//  The four boxes of the app's Bots tab (WhatsApp, Telegram, Discord, Freefire): the admin switches each one
//  on / off and can give it its own logo. Also the sub admins, who may only use the Freefire admin pages.
//  Data: <data dir>/platforms.json, logos in <data dir>/platform-logos/.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const KEYS = ['wa', 'tg', 'discord', 'ff']
let dataDir = ''
let db = { off: [], logos: {}, subs: [], admins: [], topicV: 1 }

const file = () => path.join(dataDir, 'platforms.json')
const logoDir = () => path.join(dataDir, 'platform-logos')
function save() {
  fs.mkdirSync(dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db), { mode: 0o600 })
  fs.renameSync(file() + '.tmp', file())
}
export function initPlatforms(dir) {
  dataDir = dir
  try { db = { ...db, ...JSON.parse(fs.readFileSync(file(), 'utf8')) } } catch { /* first run: everything on */ }
}

export const platformOn = (k) => !db.off.includes(k)
export const pubPlatforms = () => Object.fromEntries(KEYS.map((k) => [k, { on: platformOn(k), logo: db.logos[k]?.v || 0 }]))

export function sendPlatformLogo(res, send, key) {
  const l = db.logos[key]
  const p = l && path.join(logoDir(), path.basename(l.file))
  if (!p || !fs.existsSync(p)) return send(res, 404, { error: 'not_found' })
  res.writeHead(200, { 'Content-Type': p.endsWith('.png') ? 'image/png' : p.endsWith('.webp') ? 'image/webp' : 'image/jpeg', 'Cache-Control': 'public, max-age=86400' })
  fs.createReadStream(p).pipe(res)
}

/** body: {key, on?} | {key, logo: base64} | {key, removeLogo: true} */
export function setPlatform(body) {
  const k = String(body.key || '')
  if (!KEYS.includes(k)) return { error: 'bad_key', message: 'Unknown box.' }
  if (body.on != null) {
    db.off = db.off.filter((x) => x !== k)
    if (!body.on) db.off.push(k)
  }
  if (body.logo) {
    const buf = Buffer.from(String(body.logo).replace(/^data:image\/\w+;base64,/, ''), 'base64')
    const jpg = buf[0] === 0xff && buf[1] === 0xd8, png = buf[0] === 0x89 && buf[1] === 0x50
    const webp = buf.slice(0, 4).toString() === 'RIFF' && buf.slice(8, 12).toString() === 'WEBP'
    if ((!jpg && !png && !webp) || buf.length > 1_000_000) return { error: 'bad_picture', message: 'Choose a PNG or JPG picture under 1 MB.' }
    fs.mkdirSync(logoDir(), { recursive: true })
    const name = `${k}.${jpg ? 'jpg' : png ? 'png' : 'webp'}`
    fs.writeFileSync(path.join(logoDir(), name), buf)
    db.logos[k] = { file: name, v: Date.now() }
  } else if (body.removeLogo) delete db.logos[k]
  save()
  return { ok: true, platforms: pubPlatforms() }
}

// ---------------- sub admins (Freefire only) ----------------
// The owner makes the login ID and the password; nobody can register himself. The password is kept as a scrypt hash only.
// Older sub admins have a key ("hash") instead and go on working.
const hash = (k) => crypto.createHash('sha256').update(String(k)).digest('hex')
/** What the owner can allow: slips = approve top-ups, prices = packages / prices / on-off / rate, money = add or take money without asking, free = free phones and orders */
export const SUB_PERMS = ['slips', 'prices', 'money', 'free']
const SUB_DAYS = 60, SUB_PHONES = 3
const permsOf = (s) => Object.fromEntries(SUB_PERMS.map((k) => [k, s.perms ? s.perms[k] === true : true]))   // a key made before permissions existed could do everything
const liveSub = (x) => Date.now() - x.last < SUB_DAYS * 86400_000
export const listSubAdmins = () => db.subs.map((s) => ({
  id: s.id, name: s.name, user: s.user || '', created: s.created, on: s.on !== false, perms: permsOf(s),
  phones: (s.sessions || []).filter(liveSub).map(({ name, last }) => ({ name, last }))
}))
const cleanUser = (u) => String(u || '').trim().toLowerCase()
const pwHash = (pass, salt) => crypto.scryptSync(String(pass).slice(0, 100), salt, 32).toString('hex')
function setPass(s, pass) {
  s.salt = crypto.randomBytes(16).toString('hex')
  s.pw = pwHash(pass, s.salt)
  s.sessions = []      // every phone has to log in again
}
const badPass = (p) => (String(p || '').length < 8 ? { error: 'weak_password', message: 'The password needs 8 characters or more.' } : null)
const pickPerms = (p) => Object.fromEntries(SUB_PERMS.map((k) => [k, p?.[k] === true]))

/** { name, user, pass, perms } -> a new sub admin */
export function addSubAdmin({ name, user, pass, perms } = {}) {
  name = String(name || '').trim().slice(0, 40)
  user = cleanUser(user)
  if (!name) return { error: 'no_name', message: 'Enter a name.' }
  if (!/^[a-z0-9._-]{4,24}$/.test(user)) return { error: 'bad_user', message: 'The login ID needs 4 to 24 letters, numbers, dots or dashes.' }
  if (db.subs.some((s) => s.user === user)) return { error: 'user_used', message: 'This login ID is already used.' }
  const bad = badPass(pass); if (bad) return bad
  if (db.subs.length >= 20) return { error: 'too_many', message: 'You already have 20 sub admins.' }
  const s = { id: crypto.randomBytes(5).toString('hex'), name, user, created: Date.now(), on: true, perms: pickPerms(perms) }
  setPass(s, pass)
  db.subs.push(s)
  save()
  return { ok: true, subs: listSubAdmins() }
}
/** { id, name?, pass?, perms?, on?, logout? }. `moved` = somebody lost his access, so the alerts need a new address. */
export function editSubAdmin(b) {
  const s = db.subs.find((x) => x.id === String(b.id || ''))
  if (!s) return { error: 'not_found', message: 'Sub admin not found.' }
  let moved = false
  if (b.pass != null) {
    if (!s.user) return { error: 'old_key', message: 'This one uses an old key. Delete it and make a new one with an ID and a password.' }
    const bad = badPass(b.pass); if (bad) return bad
    setPass(s, b.pass); moved = true
  }
  if (b.name != null && String(b.name).trim()) s.name = String(b.name).trim().slice(0, 40)
  if (b.perms && typeof b.perms === 'object') s.perms = pickPerms(b.perms)
  if (b.logout) { s.sessions = []; moved = true }
  if (b.on != null) { if (s.on !== false && !b.on) { s.sessions = []; moved = true } s.on = !!b.on }
  if (moved) db.topicV++
  save()
  return { ok: true, subs: listSubAdmins() }
}
export function removeSubAdmin(id) {
  db.subs = db.subs.filter((s) => s.id !== String(id || ''))
  db.topicV++   // the removed one stops getting alerts
  save()
  return { ok: true, subs: listSubAdmins() }
}

// wrong passwords: 5 per address and ID, 20 per address, 40 per ID, all in 15 minutes
const subFails = new Map()
const failsOf = (k) => (subFails.get(k) || []).filter((t) => Date.now() - t < 15 * 60_000)
/** ID + password -> a pass for this one phone. */
export function loginSubAdmin({ user, pass, phone } = {}, ip = '') {
  user = cleanUser(user).slice(0, 24)
  const keys = [[`b|${ip}|${user}`, 5], [`i|${ip}`, 20], [`u|${user}`, 40]]
  if (keys.some(([k, n]) => failsOf(k).length >= n)) return { http: 429, error: 'too_many', message: 'Too many wrong tries. Wait 15 minutes.' }
  const s = db.subs.find((x) => x.user && x.user === user)
  const got = Buffer.from(pwHash(pass || '', s?.salt || 'none'), 'hex')   // also worked out for an unknown ID, so the time tells nothing
  const good = !!s && crypto.timingSafeEqual(got, Buffer.from(s.pw, 'hex'))
  if (!good) {
    for (const [k] of keys) subFails.set(k, [...failsOf(k), Date.now()])
    if (subFails.size > 5000) for (const k of subFails.keys()) if (!failsOf(k).length) subFails.delete(k)
    return { http: 401, error: 'bad_login', message: 'Wrong ID or password.' }
  }
  if (s.on === false) return { http: 403, error: 'off', message: 'This account is turned off. Ask the admin.' }
  subFails.delete(keys[0][0])
  const token = 'sf-' + crypto.randomBytes(32).toString('base64url')
  const t = Date.now()
  s.sessions = [...(s.sessions || []).filter(liveSub).slice(-(SUB_PHONES - 1)), { hash: hash(token), name: String(phone || 'Phone').trim().slice(0, 60) || 'Phone', created: t, last: t }]
  save()
  return { ok: true, token, name: s.name, perms: permsOf(s) }
}
export function logoutSubAdmin(token) {
  const h = hash(token)
  for (const s of db.subs) if (s.sessions?.some((x) => x.hash === h)) { s.sessions = s.sessions.filter((x) => x.hash !== h); save() }
  return { ok: true }
}
const sameHash = (a, b) => !!a && a.length === b.length && crypto.timingSafeEqual(Buffer.from(a), Buffer.from(b))
/** { id, name, perms } of a pass or an old key, or null. */
export function subAdminOf(key) {
  if (!key) return null
  const h = hash(key)
  for (const s of db.subs) {
    if (s.on === false) continue
    const x = (s.sessions || []).find((y) => sameHash(y.hash, h))
    if (x && !liveSub(x)) return null
    if (x && Date.now() - x.last > 3600_000) { x.last = Date.now(); save() }
    if (x || sameHash(s.hash, h)) return { id: s.id, name: s.name, perms: permsOf(s) }
  }
  return null
}
/** What the sub admins did, for the owner. */
export function noteSub(name, text) {
  db.subLog = [...(db.subLog || []).slice(-299), { at: Date.now(), name: String(name).slice(0, 40), text: String(text).slice(0, 160) }]
  save()
}
export const subLog = () => [...(db.subLog || [])].reverse()

// ---------------- phones logged in to Shamar (owners) ----------------
const PASS_DAYS = 60   // a pass that is not used for this long ends
const keyMark = (adminKey) => hash('pass|' + adminKey).slice(0, 16)   // a new ADMIN_KEY ends every pass
const livePass = (x, adminKey) => x.k === keyMark(adminKey) && Date.now() - x.last < PASS_DAYS * 86400_000
export function addAdminSession(name, adminKey) {
  const token = 'ad-' + crypto.randomBytes(32).toString('base64url')
  const t = Date.now()
  db.admins = [...db.admins.filter((x) => livePass(x, adminKey)).slice(-9),
    { id: crypto.randomBytes(5).toString('hex'), name: String(name || 'Phone').trim().slice(0, 60) || 'Phone', hash: hash(token), k: keyMark(adminKey), created: t, last: t }]
  save()
  return token
}
export function adminSessionOf(token, adminKey) {
  if (!String(token || '').startsWith('ad-')) return null
  const h = Buffer.from(hash(token))
  const x = db.admins.find((s) => crypto.timingSafeEqual(Buffer.from(s.hash), h))
  if (!x || !livePass(x, adminKey)) return null
  if (Date.now() - x.last > 3600_000) { x.last = Date.now(); save() }
  return x
}
export const listAdminSessions = (adminKey, me) => db.admins.filter((x) => livePass(x, adminKey)).map(({ id, name, created, last }) => ({ id, name, created, last, me: id === me }))
export function removeAdminSessions(match) {
  const n = db.admins.length
  db.admins = db.admins.filter((x) => !match(x))
  if (db.admins.length !== n) { db.topicV++; save() }
}
/** The secret name of the push topic of the owners ('owner') or the Freefire sub admins ('ff'). */
export const adminTopic = (who, adminKey) => `sh_${who}_` + crypto.createHmac('sha256', String(adminKey)).update(`topic|${who}|${db.topicV}`).digest('hex').slice(0, 40)
