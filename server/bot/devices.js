// =====================================================================
//  Zanebot: the secret key of each phone.
//  The phone id (32 hex) is only a NAME: it is shown in the app, sent to support and used in push topics. Before, whoever knew
//  it could open that phone's wallet, orders and help chat. Now the app makes a random key on first start and sends it with
//  every request (x-device + x-dev-key). A phone id counts only together with its key.
//
//  - new phone: the first key that comes is kept
//  - phone the server already knows (from before keys existed): only the account, or the linked bot, of that phone may set the key
//  - installed again (new key): only the email that was signed in on that phone last
//  - a phone with money, a paid plan, open orders or help chats and nobody to prove it: closed until Shamar gives it to an account
//    (before, the first one who knew the phone id got the plan)
//  Data: <data dir>/device-keys.json - only SHA-256 hashes of the keys.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const OPEN_MS = 3 * 24 * 3600_000      // after "Reset phone" a new key is accepted for 3 days
const NEW_PER_HOUR = 100               // new phones from one IP per hour (one mobile IP is shared by many people)
const ID_RE = /^[A-Za-z0-9_-]{8,80}$/
const KEY_RE = /^[a-f0-9]{64}$/

let C = null       // { dataDir, emailOf(req), emailsOf(id), botOf(id), ownsBot(req, number), valueOf(id) }
let db = {}        // id -> { h: hash, email, at } or { open: until }
const file = () => path.join(C.dataDir, 'device-keys.json')

function save() {
  fs.mkdirSync(C.dataDir, { recursive: true })
  fs.writeFileSync(file() + '.tmp', JSON.stringify(db), { mode: 0o600 })
  fs.renameSync(file() + '.tmp', file())
}

export function initDevices(ctx) {
  C = ctx
  db = Object.create(null)
  // A damaged file must stop the start: reading it as "empty" would let anybody set a new key for every phone.
  if (fs.existsSync(file())) Object.assign(db, JSON.parse(fs.readFileSync(file(), 'utf8')))
}

const hash = (k) => crypto.createHash('sha256').update(k).digest('hex')
const same = (a, b) => { const x = Buffer.from(String(a || '')), y = Buffer.from(b); return x.length === y.length && crypto.timingSafeEqual(x, y) }

function read(req) {
  const id = String(req.headers['x-device'] || ''), key = String(req.headers['x-dev-key'] || '').toLowerCase()
  return ID_RE.test(id) && KEY_RE.test(key) ? { id, h: hash(key) } : null
}

/** The phone id of this request when its key is right, otherwise ''. Changes nothing. */
export function deviceOf(req) {
  const d = read(req)
  return d && same(db[d.id]?.h, d.h) ? d.id : ''
}

const fresh = new Map()   // ip -> times a new phone was added
function tooManyNew(ip) {
  if (!ip) return false
  const t = Date.now(), list = (fresh.get(ip) || []).filter((x) => t - x < 3600_000)
  if (list.length >= NEW_PER_HOUR) return true
  list.push(t)
  fresh.set(ip, list)
  if (fresh.size > 5000) for (const [k, v] of fresh) if (t - v.at(-1) > 3600_000) fresh.delete(k)
  return false
}

/**
 * Checks the key, and sets it when this request may. ip = '' when the real address is not known.
 * Returns { id } (right key), or { error: 'none' | 'other' | 'busy' }.
 */
export function signDevice(req, ip) {
  const d = read(req)
  if (!d) return { error: 'none' }
  const r = db[d.id], email = C.emailOf(req)
  if (same(r?.h, d.h)) {
    if (email && r.email !== email) { r.email = email; save() }   // the account used last on this phone
    return { id: d.id }
  }
  let ok
  const value = C.valueOf?.(d.id) || []
  if (r) ok = (!value.length && (r.open || 0) > Date.now()) || (!!email && r.email === email)
  else {
    const owners = C.emailsOf(d.id), bot = C.botOf(d.id)
    ok = owners.length ? owners.includes(email) : bot ? C.ownsBot(req, bot) : !value.length
  }
  if (!ok) { noteLocked(d.id, email, value); return { error: 'other' } }
  if (!r && tooManyNew(ip)) return { error: 'busy' }
  db[d.id] = { h: d.h, email: email || '', at: Date.now() }
  save()
  return { id: d.id }
}

// Phones that were refused since the server started, for the list in Shamar: id -> { email that asked, at, what is on it }
const locked = new Map()
function noteLocked(id, email, has) {
  locked.delete(id)
  locked.set(id, { email, at: Date.now(), has })
  if (locked.size > 300) locked.delete(locked.keys().next().value)
}
export const listLocked = () => [...locked].map(([device, x]) => ({ device, ...x })).reverse().slice(0, 100)

/** Shamar > Reset phone: the old key stops working and the next key this phone sends is kept. Not for a phone with something on it:
 *  whoever knows its id could take that. Such a phone is given to an account (giveDevice). */
export function resetDeviceKey(id) {
  id = String(id || '')
  if (!ID_RE.test(id) || C.valueOf?.(id).length) return false
  db[id] = { open: Date.now() + OPEN_MS }
  save()
  return true
}

/** Shamar > Locked phone: from now on only this account may set the key of the phone (it does so by logging in there). */
export function giveDevice(id, email) {
  id = String(id || '').trim()
  if (!ID_RE.test(id) || !email) return false
  db[id] = { email, at: Date.now() }
  locked.delete(id)
  save()
  return true
}

// What belongs to one phone. These answer only a request that proves which phone it is.
const PREFIX = ['/api/wallet', '/api/ff/', '/api/pay/', '/api/support/', '/api/gift/', '/api/promo/', '/api/reward/', '/api/invite/']
const EXACT = new Set(['/api/redeem', '/api/pair', '/api/trial/start', '/api/trial/claim', '/api/device/plan', '/api/device/reset',
  '/api/discord/code', '/api/push/test', '/api/tgu/start'])
export const needsKey = (p) => EXACT.has(p) || PREFIX.some((x) => p.startsWith(x))
