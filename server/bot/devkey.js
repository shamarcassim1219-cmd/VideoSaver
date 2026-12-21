// =====================================================================
//  Zanebot: proof that a request really comes from the phone it names.
//  The phone id is only a NAME (people see it, copy it, send it in chats). Each phone also makes a secret of its own
//  (64 hex letters, never shown) and registers it once. From then on everything that belongs to the phone - wallet,
//  Freefire orders, Help chats, payments, presents - needs that secret.
//  Installed again = new secret: allowed only for the email account that held the phone before, or after Shamar unlocked it.
//  Data: <data dir>/devkeys.json (only SHA-256 of each secret is kept).
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

let file = ''
let hasAssets = () => false
let db = null   // { keys: {dev: {h, email, at}}, owners: {dev: [emails]} }

const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex')
const same = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y) }
const goodDev = (d) => /^[A-Za-z0-9][\w-]{7,79}$/.test(d)
const goodKey = (k) => /^[a-f0-9]{64}$/.test(k)
const NEW_PER_DAY = 5   // new phones for one email in 24 hours

function save() {
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file + '.tmp', JSON.stringify(db), { mode: 0o600 })
  fs.renameSync(file + '.tmp', file)
}

/** knownOwners() = { phone id: [emails] } as the accounts know it. Read only once, on the first start with this file,
 *  so nobody can add himself as the owner of an old phone afterwards. assets(dev) = is there money or history on it? */
export function initDevKeys({ dataDir, knownOwners, assets }) {
  file = path.join(dataDir, 'devkeys.json')
  hasAssets = assets
  try { db = JSON.parse(fs.readFileSync(file, 'utf8')) } catch (e) {
    // a damaged file must not open every phone again
    if (e?.code !== 'ENOENT') throw new Error('devkeys.json cannot be read. Restore it from a backup.')
  }
  if (!db) { db = { keys: {}, owners: knownOwners() }; save() }
}

/** 'ok' = the right secret, 'none' = this phone has no secret yet, 'bad' = missing or wrong */
export function checkDev(dev, key) {
  const k = Object.hasOwn(db.keys, dev) ? db.keys[dev] : null
  if (!k) return 'none'
  return goodKey(String(key || '')) && same(k.h, sha(key)) ? 'ok' : 'bad'
}

/** The phone registers its secret. email = the logged-in account of the request ('' = nobody). */
export function helloDev(dev, key, email) {
  if (!goodDev(dev) || !goodKey(String(key || ''))) return { error: 'no_device', message: 'Device missing.' }
  if (!email) return { error: 'login_first', message: 'Log in to your account first.' }
  const cur = Object.hasOwn(db.keys, dev) ? db.keys[dev] : null
  if (cur && same(cur.h, sha(key))) {
    if (cur.email !== email) { cur.email = email; save() }
    return { ok: true }
  }
  const owners = Object.hasOwn(db.owners, dev) ? db.owners[dev] : null
  const mine = cur ? cur.email === email : owners?.length ? owners.includes(email) : !hasAssets(dev)
  if (!mine) return { error: 'device_locked', message: 'This phone belongs to another account. Log in with the email you used on this phone before, or contact us on WhatsApp.' }
  const t = Date.now()
  if (!cur && !owners?.length && Object.values(db.keys).filter((k) => k.email === email && t - k.at < 86400_000).length >= NEW_PER_DAY)
    return { error: 'too_many', message: 'Too many new phones on this account today. Try again tomorrow.' }
  db.keys[dev] = { h: sha(key), email, at: t }
  delete db.owners[dev]
  save()
  return { ok: true }
}

/** Shamar: this phone now belongs to this email. The next start of the app with that account registers a new secret. */
export function unlockDev(dev, email) {
  dev = String(dev || '').trim()
  email = String(email || '').trim().toLowerCase()
  if (!goodDev(dev)) return { error: 'no_device', message: 'Enter the phone id.' }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return { error: 'bad_email', message: 'Enter the email of the account.' }
  delete db.keys[dev]
  db.owners[dev] = [email]
  save()
  return { ok: true }
}
