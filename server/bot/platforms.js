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
let db = { off: [], logos: {}, subs: [] }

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
const hash = (k) => crypto.createHash('sha256').update(String(k)).digest('hex')
export const listSubAdmins = () => db.subs.map(({ id, name, created }) => ({ id, name, created }))
/** Makes a sub admin and returns its key. The key is shown once; only its hash is kept. */
export function addSubAdmin(name) {
  name = String(name || '').trim().slice(0, 40)
  if (!name) return { error: 'no_name', message: 'Enter a name.' }
  if (db.subs.length >= 10) return { error: 'too_many', message: 'You already have 10 sub admins.' }
  const key = 'ff-' + crypto.randomBytes(18).toString('base64url')
  db.subs.push({ id: crypto.randomBytes(5).toString('hex'), name, hash: hash(key), created: Date.now() })
  save()
  return { ok: true, key, subs: listSubAdmins() }
}
export function removeSubAdmin(id) {
  db.subs = db.subs.filter((s) => s.id !== String(id || ''))
  save()
  return { ok: true, subs: listSubAdmins() }
}
export function subAdminOf(key) {
  if (!key) return null
  const h = Buffer.from(hash(key))
  return db.subs.find((s) => crypto.timingSafeEqual(Buffer.from(s.hash), h)) || null
}
