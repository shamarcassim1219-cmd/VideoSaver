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
let db = { off: [], logos: {}, subs: [], subLog: [], sessions: [], phones: [], topic: '', newAlerts: {} }

const file = () => path.join(dataDir, 'platforms.json')
const logoDir = () => path.join(dataDir, 'platform-logos')
function save() {
  fs.mkdirSync(dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db), { mode: 0o600 })
  fs.renameSync(file() + '.tmp', file())
}
export function initPlatforms(dir) {
  dataDir = dir
  // a damaged file must stop the start: read as "empty" it would drop every admin login and then be overwritten
  if (fs.existsSync(file())) db = { ...db, ...JSON.parse(fs.readFileSync(file(), 'utf8')) }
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
const hash = (k) => crypto.createHash('sha256').update(String(k)).digest('hex')
const rid = () => crypto.randomBytes(5).toString('hex')
const byKey = (list, key) => {
  if (!key) return null
  const h = Buffer.from(hash(key))
  return list.find((s) => s.hash && crypto.timingSafeEqual(Buffer.from(s.hash), h)) || null
}
const IDLE_MS = 90 * 24 * 3600_000     // a login nobody used for this long ends
const seen = (r) => { if (Date.now() - (r.last || 0) > 10 * 60_000) { r.last = Date.now(); save() } }

// slips = approve top-ups, prices = packages, prices and the rate, money = move money without asking, free = free phones / orders
export const PERMS = ['slips', 'prices', 'money', 'free']
const cleanPerms = (p) => Object.fromEntries(PERMS.map((k) => [k, p?.[k] === true]))
const hashPass = (pw) => { const salt = crypto.randomBytes(16).toString('hex'); return salt + ':' + crypto.scryptSync(pw, salt, 64).toString('hex') }
function passOk(pw, stored) {
  const [salt, h] = String(stored || '').split(':')
  if (!salt || !h) return false
  const got = crypto.scryptSync(pw, salt, 64), want = Buffer.from(h, 'hex')
  return got.length === want.length && crypto.timingSafeEqual(got, want)
}
const DUMMY = hashPass(rid())           // an unknown ID takes as long as a wrong password
const PASS_TEXT = 'The password needs 8 to 100 characters.'
const goodPass = (p) => p.length >= 8 && p.length <= 100

export const listSubAdmins = () => db.subs.map((s) => ({ id: s.id, name: s.name, created: s.created, user: s.user || '', on: s.on !== false,
  perms: cleanPerms(s.perms), phones: (s.phones || []).map(({ id, name, last }) => ({ id, name, last })) }))
export const subLog = () => db.subLog.slice(-300).reverse()
export function noteSub(name, text) {
  db.subLog.push({ at: Date.now(), name, text: String(text).slice(0, 200) })
  if (db.subLog.length > 1000) db.subLog.splice(0, db.subLog.length - 1000)
  save()
}
const subsOut = () => ({ ok: true, subs: listSubAdmins(), log: subLog() })

/** body: {name, user, pass, perms} = new | {id, on?, pass?, perms?, logout?} = change | {delete: id} */
export function editSubAdmin(body) {
  if (body.delete) {
    db.subs = db.subs.filter((s) => s.id !== String(body.delete))
    save()
    return subsOut()
  }
  if (body.id) {
    const s = db.subs.find((x) => x.id === String(body.id))
    if (!s) return { error: 'not_found', message: 'This sub admin is gone.' }
    const pass = body.pass == null ? null : String(body.pass)
    if (pass != null) {
      if (!s.user) return { error: 'old_key', message: 'This one uses an old key. Create a new sub admin instead.' }
      if (!goodPass(pass)) return { error: 'bad_password', message: PASS_TEXT }
      s.pass = hashPass(pass)
    }
    if (body.on != null) s.on = body.on === true
    if (body.perms) s.perms = cleanPerms(body.perms)
    if (pass != null || body.logout || s.on === false) { s.phones = []; delete s.topic }   // the old alert address dies too
    save()
    return subsOut()
  }
  const name = String(body.name || '').trim().slice(0, 40), user = String(body.user || '').trim().toLowerCase(), pass = String(body.pass || '')
  if (!name) return { error: 'no_name', message: 'Enter a name.' }
  if (!/^[a-z0-9._-]{4,24}$/.test(user)) return { error: 'bad_user', message: 'The login ID needs 4 to 24 letters, numbers, dots or dashes.' }
  if (!goodPass(pass)) return { error: 'bad_password', message: PASS_TEXT }
  if (db.subs.some((s) => s.user === user)) return { error: 'user_taken', message: 'This login ID is already used.' }
  if (db.subs.length >= 20) return { error: 'too_many', message: 'You already have 20 sub admins.' }
  db.subs.push({ id: rid(), name, user, pass: hashPass(pass), perms: cleanPerms(body.perms), on: true, phones: [], created: Date.now() })
  save()
  return subsOut()
}

/** ID + password -> a pass for this phone, or null. */
export function subLogin(user, pass, phoneName) {
  user = String(user || '').trim().toLowerCase(); pass = String(pass || '').slice(0, 200)
  const s = user ? db.subs.find((x) => x.user === user) : null
  const ok = passOk(pass, s?.pass || DUMMY)
  if (!s || !ok || s.on === false) return null
  const token = 'fs-' + crypto.randomBytes(32).toString('base64url'), t = Date.now()
  s.phones = [...(s.phones || []).slice(-4), { id: rid(), name: String(phoneName || 'Phone').trim().slice(0, 60) || 'Phone', hash: hash(token), created: t, last: t }]
  save()
  return { token, sub: subAdminOf(token) }
}
/** Who holds this key: { id, name, perms, rec } (rec = the record that has the alert topic) or null. An old key (ff-...) works on, with the permissions set in Shamar. */
export function subAdminOf(key) {
  if (!key) return null
  for (const s of db.subs) {
    if (s.on === false) continue
    const old = byKey([s], key), ph = old ? null : byKey(s.phones || [], key)
    if (!old && !ph) continue
    if (ph) { if (Date.now() - ph.last > IDLE_MS) return null; seen(ph) }
    return { id: s.id, name: s.name, perms: cleanPerms(s.perms), rec: ph || s, phone: ph?.id || '' }
  }
  return null
}
export function subLogout(sub) {
  const s = db.subs.find((x) => x.id === sub.id)
  if (s && sub.phone) { s.phones = (s.phones || []).filter((p) => p.id !== sub.phone); save() }
}

// ---------------- the owner's logged-in phones: ADMIN_KEY is typed once, then the phone uses a pass of its own ----------------
// A pass is tied to the ADMIN_KEY it was made with: a new ADMIN_KEY ends all of them.
export function addSession(name, adminKey) {
  const token = 'ad-' + crypto.randomBytes(32).toString('base64url'), t = Date.now(), k = hash('tag:' + adminKey)
  db.sessions = db.sessions.filter((s) => s.k === k && t - s.last < IDLE_MS).sort((a, b) => b.last - a.last).slice(0, 19)
  db.sessions.push({ id: rid(), name: String(name || 'Phone').trim().slice(0, 60) || 'Phone', hash: hash(token), k, created: t, last: t })
  save()
  return token
}
export function sessionOf(key, adminKey) {
  if (!String(key || '').startsWith('ad-')) return null
  const s = byKey(db.sessions, key)
  if (!s || s.k !== hash('tag:' + adminKey) || Date.now() - s.last > IDLE_MS) return null
  seen(s)
  return s
}
export const listSessions = (me) => db.sessions.map(({ id, name, last }) => ({ id, name, last, me: id === me?.id })).sort((a, b) => (b.me - a.me) || b.last - a.last)
/** body: {remove: 'me' | id} or {others: true} */
export function removeSessions(body, me) {
  if (body.others) { db.sessions = db.sessions.filter((s) => s.id === me?.id); db.topic = '' }
  else {
    const id = body.remove === 'me' ? me?.id : String(body.remove || '')
    db.sessions = db.sessions.filter((s) => s.id !== id)
  }
  save()
  return { ok: true, sessions: listSessions(me) }
}

// ---------------- phones with a password made on the VPS (tools/vps.sh adminphone) ----------------
export const listAdminPhones = () => db.phones.map(({ id, name, created, topic }) => ({ id, name, created, alerts: !!topic }))
/** Returns the password once; only its hash is kept. */
export function addAdminPhone(name) {
  name = String(name || '').trim().slice(0, 40)
  if (!name) return { error: 'no_name', message: 'Enter a name.' }
  if (db.phones.length >= 10) return { error: 'too_many', message: 'You already have 10 phones.' }
  const key = 'ph-' + crypto.randomBytes(24).toString('base64url')
  db.phones.push({ id: rid(), name, hash: hash(key), created: Date.now() })
  save()
  return { ok: true, key, phones: listAdminPhones() }
}
export function removeAdminPhone(id) {
  db.phones = db.phones.filter((p) => p.id !== String(id || ''))
  save()
  return { ok: true, phones: listAdminPhones() }
}
export const adminPhoneOf = (key) => byKey(db.phones, key)

// ---------------- alerts: a secret Firebase topic for every admin phone / sub admin phone ----------------
// Anybody with the app's Firebase settings can listen to a topic whose name they know ("admin"), so the names are random.
// who = the record of the phone, or null for the main ADMIN_KEY.
export function alertTopic(who, ff = false) {
  const o = who || db, k = ff ? 'ff' : 'main'
  if (o.topic && db.newAlerts[k]) return o.topic
  if (!o.topic) o.topic = 'adm_' + crypto.randomBytes(16).toString('hex')
  db.newAlerts[k] = true    // the new admin app is in use: the old public topic gets nothing any more
  save()
  return o.topic
}
/** { secret: [...topics], old: topic name or '' }. The old name is used only until the updated admin app asked for its topic. */
export function alertTopics(ff) {
  if (ff) {
    const subs = db.subs.filter((s) => s.on !== false)
    return { secret: subs.flatMap((s) => [s.topic, ...(s.phones || []).map((p) => p.topic)]).filter(Boolean), old: db.newAlerts.ff ? '' : 'adminff' }
  }
  return { secret: [db.topic, ...db.phones.map((p) => p.topic), ...db.sessions.map((p) => p.topic)].filter(Boolean), old: db.newAlerts.main ? '' : 'admin' }
}
