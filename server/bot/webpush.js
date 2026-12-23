// Notifications for the web app (Chrome / Edge on Android and Windows), without any extra package: RFC 8291 + VAPID.
// A web user's phone id starts with "web-" (made in server.js), so fcm.js hands every notice for such an id to this file.
// Data: webpush.json in the data dir (the server's own key pair and the browsers of each id).
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

let file = ''
let db = { priv: '', pub: '', subs: {} }
const b64 = (b) => Buffer.from(b).toString('base64url')
const MAX = 5   // browsers of one user

function save() {
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file + '.tmp', JSON.stringify(db), { mode: 0o600 })
  fs.renameSync(file + '.tmp', file)
}
export function initWebPush(dir) {
  file = path.join(dir, 'webpush.json')
  try { db = { ...db, ...JSON.parse(fs.readFileSync(file, 'utf8')) } } catch (e) { if (e?.code !== 'ENOENT') throw e }
  if (!db.priv) {
    const k = crypto.createECDH('prime256v1')
    k.generateKeys()
    db.priv = b64(k.getPrivateKey()); db.pub = b64(k.getPublicKey())
    save()
  }
}
/** The web app is closed: no browser gets notices any more. */
export function webPushClear() { if (Object.keys(db.subs).length) { db.subs = {}; save() } }
export const webPushKey = () => db.pub

// only the push services of the browsers: a made-up address must not make this server call somewhere else
const HOSTS = [/^fcm\.googleapis\.com$/, /^[a-z0-9.-]+\.push\.services\.mozilla\.com$/, /^[a-z0-9.-]+\.notify\.windows\.com$/, /^[a-z0-9.-]*push\.apple\.com$/]
function clean(s) {
  let u
  try { u = new URL(String(s?.endpoint || '')) } catch { return null }
  if (u.protocol !== 'https:' || u.port || u.username || u.href.length > 1000 || !HOSTS.some((h) => h.test(u.hostname))) return null
  const p = Buffer.from(String(s.keys?.p256dh || ''), 'base64url'), a = Buffer.from(String(s.keys?.auth || ''), 'base64url')
  if (p.length !== 65 || p[0] !== 4 || a.length !== 16) return null
  return { e: u.href, p: b64(p), a: b64(a) }
}
export function webPushAdd(device, sub) {
  const s = clean(sub)
  if (!device || !s) return false
  // one browser belongs to one user: the last one who logged in there
  for (const [d, l] of Object.entries(db.subs)) { db.subs[d] = l.filter((x) => x.e !== s.e); if (!db.subs[d].length) delete db.subs[d] }
  db.subs[device] = [...(db.subs[device] || []), s].slice(-MAX)
  save()
  return true
}
export function webPushRemove(device, endpoint) {
  if (!db.subs[device]) return
  db.subs[device] = db.subs[device].filter((x) => x.e !== String(endpoint || ''))
  if (!db.subs[device].length) delete db.subs[device]
  save()
}

const hkdf = (salt, key, info, n) => Buffer.from(crypto.hkdfSync('sha256', key, salt, info, n))
/** The encrypted body of one push message (aes128gcm). Exported for the test. */
export function seal(sub, text) {
  const ua = Buffer.from(sub.p, 'base64url'), auth = Buffer.from(sub.a, 'base64url'), salt = crypto.randomBytes(16)
  const me = crypto.createECDH('prime256v1')
  me.generateKeys()
  const pub = me.getPublicKey()
  const ikm = hkdf(auth, me.computeSecret(ua), Buffer.concat([Buffer.from('WebPush: info\0'), ua, pub]), 32)
  const c = crypto.createCipheriv('aes-128-gcm', hkdf(salt, ikm, 'Content-Encoding: aes128gcm\0', 16), hkdf(salt, ikm, 'Content-Encoding: nonce\0', 12))
  const body = Buffer.concat([c.update(Buffer.concat([Buffer.from(text), Buffer.from([2])])), c.final(), c.getAuthTag()])
  const head = Buffer.alloc(21)
  salt.copy(head); head.writeUInt32BE(4096, 16); head[20] = pub.length
  return Buffer.concat([head, pub, body])
}
function vapid(origin) {
  const pub = Buffer.from(db.pub, 'base64url')
  const key = crypto.createPrivateKey({ format: 'jwk', key: { kty: 'EC', crv: 'P-256', d: db.priv, x: b64(pub.subarray(1, 33)), y: b64(pub.subarray(33)) } })
  const t = b64(JSON.stringify({ typ: 'JWT', alg: 'ES256' })) + '.' + b64(JSON.stringify({ aud: origin, exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: 'https://zanebot.online' }))
  return `vapid t=${t}.${b64(crypto.sign('sha256', Buffer.from(t), { key, dsaEncoding: 'ieee-p1363' }))}, k=${db.pub}`
}
/** Sends one notice to every browser of a web user. true = at least one took it. */
export async function webPush(device, data) {
  const text = JSON.stringify({ title: String(data.title || 'Zanebot').slice(0, 80), body: String(data.body || '').slice(0, 300), open: String(data.open || '').slice(0, 40) })
  let ok = false
  for (const s of [...(db.subs[device] || [])]) {
    try {
      const r = await fetch(s.e, { method: 'POST', redirect: 'error', signal: AbortSignal.timeout(15_000), body: seal(s, text),
        headers: { TTL: '259200', Urgency: 'high', 'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream', Authorization: vapid(new URL(s.e).origin) } })
      if (r.ok) ok = true
      else if (r.status === 404 || r.status === 410) webPushRemove(device, s.e)   // the person removed it
      else console.log('[webpush] HTTP ' + r.status)
    } catch (e) { console.log('[webpush] ' + (e?.name || 'Error')) }
  }
  return ok
}
