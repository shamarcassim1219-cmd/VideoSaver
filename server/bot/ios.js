// The iPhone app. An .ipa has no APK signature, so an iPhone proves who it is in another way:
//  - at the first start the phone makes a key that never leaves its keychain (the Secure Enclave when it has one),
//  - POST /api/ios/hello, signed with that key, gives back a ticket for some hours,
//  - every other call carries the ticket. The phone id is made HERE from the key, so nobody can claim to be another
//    iPhone (its wallet, its Pro) by sending an id, and an id that is only typed in is worth nothing.
// The switch, the message and the oldest build are set in Shamar. Data: ios.json and ios-ticket-key in the data dir.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'

const TICKET_MS = 12 * 3600_000, SKEW_MS = 5 * 60_000
let dir = '', key = null
let cfg = { on: true, message: '', minBuild: 0 }

export function initIos(dataDir) {
  dir = dataDir
  try { cfg = { ...cfg, ...JSON.parse(fs.readFileSync(path.join(dir, 'ios.json'), 'utf8')) } } catch { /* first run: on */ }
}
export const iosConfig = () => ({ ...cfg })
export function setIosConfig(b) {
  if (b.on != null) cfg.on = !!b.on
  if (b.message != null) cfg.message = String(b.message).trim().slice(0, 300)
  if (b.minBuild != null) cfg.minBuild = Math.max(0, Math.min(1e9, Math.floor(+b.minBuild || 0)))
  fs.mkdirSync(dir, { recursive: true })
  const f = path.join(dir, 'ios.json')
  fs.writeFileSync(f + '.tmp', JSON.stringify(cfg), { mode: 0o600 })
  fs.renameSync(f + '.tmp', f)
  return { ok: true, ...iosConfig() }
}

function ticketKey() {
  if (key) return key
  const f = path.join(dir, 'ios-ticket-key')
  let k = ''
  try { k = fs.readFileSync(f, 'utf8').trim() } catch (e) { if (e?.code !== 'ENOENT') throw e }
  if (k.length < 32) { k = crypto.randomBytes(32).toString('hex'); fs.mkdirSync(dir, { recursive: true }); fs.writeFileSync(f, k, { mode: 0o600 }) }
  return (key = k)
}
const mac = (s) => crypto.createHmac('sha256', ticketKey()).update(s).digest('base64url')

// many phones share one address on mobile data, so this is far above what people need
const hits = new Map()
export function helloLimited(ip) {
  const now = Date.now(), h = hits.get(ip)
  if (hits.size > 5000) for (const [k, v] of hits) if (now - v.at > 600_000) hits.delete(k)
  if (!h || now - h.at > 600_000) { hits.set(ip, { at: now, n: 1 }); return false }
  return ++h.n > 150
}
const seen = new Map()   // nonce -> time: a hello that was overheard cannot be sent a second time
/** body: { pub: base64 of the 65-byte P-256 point, at: ms, nonce, sig: base64 DER } -> { ok, device, ticket, until, ...config } */
export function iosHello(body) {
  const now = Date.now()
  const pub = Buffer.from(String(body.pub || ''), 'base64'), sig = Buffer.from(String(body.sig || ''), 'base64')
  const at = Math.floor(+body.at || 0), nonce = String(body.nonce || '')
  if (pub.length !== 65 || pub[0] !== 4 || !sig.length || sig.length > 80 || !/^[A-Za-z0-9-]{16,64}$/.test(nonce)) return { error: 'bad_hello', message: 'Update the app and try again.' }
  // a phone with a wrong clock gets the right time and asks again
  if (Math.abs(now - at) > SKEW_MS) return { error: 'clock', message: 'Try again.', now }
  let ok = false
  try {
    const k = crypto.createPublicKey({ key: { kty: 'EC', crv: 'P-256', x: pub.subarray(1, 33).toString('base64url'), y: pub.subarray(33).toString('base64url') }, format: 'jwk' })
    ok = crypto.verify('sha256', Buffer.from(`zanebot-ios|${at}|${nonce}`), k, sig)
  } catch { ok = false }
  if (!ok) return { error: 'bad_hello', message: 'Update the app and try again.' }
  if (seen.has(nonce)) return { error: 'used', message: 'Try again.' }
  if (seen.size > 20_000) for (const [n, t] of seen) if (now - t > 2 * SKEW_MS) seen.delete(n)
  seen.set(nonce, now)
  const device = 'ios-' + crypto.createHash('sha256').update(pub).digest('hex').slice(0, 40)
  const until = now + TICKET_MS, head = `${device}.${until}`
  return { ok: true, device, ticket: `${head}.${mac(head)}`, until, now, ...iosConfig() }
}
/** The phone id of a ticket, or '' when it is not ours or too old. */
export function iosDevice(ticket) {
  const m = /^(ios-[a-f0-9]{40})\.(\d{13})\.([A-Za-z0-9_-]{43})$/.exec(String(ticket || ''))
  if (!m || +m[2] < Date.now()) return ''
  const want = Buffer.from(mac(`${m[1]}.${m[2]}`)), got = Buffer.from(m[3])
  return want.length === got.length && crypto.timingSafeEqual(want, got) ? m[1] : ''
}

// ---------- WhatsApp and Telegram voice messages are Ogg/Opus, which an iPhone cannot play: they are sent as .m4a ----------
const done = new Map()
let running = 0
export async function forIphone(f) {
  if (!/ogg|opus/i.test(f.mime || '') && f.data.toString('latin1', 0, 4) !== 'OggS') return f
  const id = crypto.createHash('sha1').update(f.data).digest('hex')
  if (done.has(id)) return done.get(id)
  if (running >= 4 || f.data.length > 20_000_000) return f
  running++
  const base = path.join(os.tmpdir(), 'ios-' + crypto.randomBytes(8).toString('hex'))
  try {
    await fs.promises.writeFile(base + '.ogg', f.data, { mode: 0o600 })
    await new Promise((resolve, reject) => {
      const p = spawn('ffmpeg', ['-hide_banner', '-v', 'error', '-y', '-f', 'ogg', '-i', base + '.ogg', '-vn', '-c:a', 'aac', '-b:a', '64k', '-movflags', '+faststart', base + '.m4a'], { stdio: 'ignore' })
      const kill = setTimeout(() => p.kill('SIGKILL'), 40_000)
      p.on('error', (e) => { clearTimeout(kill); reject(e) })
      p.on('close', (c) => { clearTimeout(kill); c === 0 ? resolve() : reject(new Error('ffmpeg')) })
    })
    const out = { data: await fs.promises.readFile(base + '.m4a'), mime: 'audio/mp4' }
    done.set(id, out)
    if (done.size > 40) done.delete(done.keys().next().value)
    return out
  } catch { return f } finally {
    running--
    for (const e of ['.ogg', '.m4a']) fs.promises.rm(base + e, { force: true }).catch(() => {})
  }
}
