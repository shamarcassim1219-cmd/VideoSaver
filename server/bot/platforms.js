// =====================================================================
//  The boxes of the app's Bots tab (WhatsApp, Telegram): the admin switches each one
//  on / off and can give it its own logo.
//  Data: <data dir>/platforms.json, logos in <data dir>/platform-logos/.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const KEYS = ['wa', 'tg']
let dataDir = ''
let db = { off: [], logos: {}, admins: [], topicV: 1 }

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
// apps from before Freefire and Discord were removed still draw their boxes: for them these are off
export const pubPlatforms = () => ({ ...Object.fromEntries(KEYS.map((k) => [k, { on: platformOn(k), logo: db.logos[k]?.v || 0 }])), ff: { on: false, logo: 0 }, discord: { on: false, logo: 0 } })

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

// ---------------- phones logged in to Shamar ----------------
// ADMIN_KEY is typed once; the phone gets a pass of its own and keeps only that, so a lost phone is removed alone.
const PASS_DAYS = 60   // a pass that is not used for this long ends
const hash = (s) => crypto.createHash('sha256').update(String(s)).digest('hex')
const keyMark = (adminKey) => hash('pass|' + adminKey).slice(0, 16)   // a new ADMIN_KEY ends every pass
const livePass = (x, adminKey) => x.k === keyMark(adminKey) && Date.now() - x.last < PASS_DAYS * 86400_000
export function addAdminSession(name, adminKey) {
  const token = 'ad-' + crypto.randomBytes(32).toString('base64url'), t = Date.now()
  db.admins = [...db.admins.filter((x) => livePass(x, adminKey)).slice(-9),
    { id: crypto.randomBytes(5).toString('hex'), name: String(name || 'Phone').trim().slice(0, 60) || 'Phone', hash: hash(token), k: keyMark(adminKey), created: t, last: t }]
  save()
  return token
}
export function adminSessionOf(token, adminKey) {
  if (!String(token || '').startsWith('ad-')) return null
  const h = Buffer.from(hash(token)), x = db.admins.find((s) => crypto.timingSafeEqual(Buffer.from(s.hash), h))
  if (!x || !livePass(x, adminKey)) return null
  if (Date.now() - x.last > 3600_000) { x.last = Date.now(); save() }
  return x
}
export const listAdminSessions = (adminKey, me) => db.admins.filter((x) => livePass(x, adminKey)).map(({ id, name, created, last }) => ({ id, name, created, last, me: id === me }))
/** true = a phone was taken away: the alerts got a new address. */
export function removeAdminSessions(match) {
  const n = db.admins.length
  db.admins = db.admins.filter((x) => !match(x))
  if (db.admins.length === n) return false
  db.topicV++
  save()
  return true
}
/** The secret name of the push topic of Shamar: anybody who knows a topic's name can join it. */
export const adminTopic = (adminKey) => 'sh_owner_' + crypto.createHmac('sha256', String(adminKey)).update(`topic|owner|${db.topicV}`).digest('hex').slice(0, 40)
