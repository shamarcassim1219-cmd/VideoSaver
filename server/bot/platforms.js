// =====================================================================
//  The boxes of the app's Bots tab (WhatsApp, Telegram, Discord): the admin switches each one
//  on / off and can give it its own logo.
//  Data: <data dir>/platforms.json, logos in <data dir>/platform-logos/.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const KEYS = ['wa', 'tg', 'discord']
let dataDir = ''
let db = { off: [], logos: {} }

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
// apps from before Freefire was removed still draw its box: for them it is off
export const pubPlatforms = () => ({ ...Object.fromEntries(KEYS.map((k) => [k, { on: platformOn(k), logo: db.logos[k]?.v || 0 }])), ff: { on: false, logo: 0 } })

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
