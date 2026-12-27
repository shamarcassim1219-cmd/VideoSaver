// Minimal Firebase Cloud Messaging (HTTP v1) sender, no extra npm packages.
// Set FCM_SERVICE_ACCOUNT_JSON on the server to the service-account JSON (raw JSON or base64).
// Without it, online alerts still go to the owner's own WhatsApp chat; only the app push is skipped.
import crypto from 'node:crypto'
import config from './config.js'
import { webPush } from './webpush.js'
import { iosQueue } from './ios.js'

let account = null
try {
  const raw = process.env.FCM_SERVICE_ACCOUNT_JSON || ''
  if (raw) account = JSON.parse(raw.trim().startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8'))
} catch (e) { console.log(`[fcm] bad FCM_SERVICE_ACCOUNT_JSON: ${e?.name || 'Error'}`) }

// A key from another Firebase project "works" (Google answers OK) but no phone ever gets the message, so it is refused here.
const WANT = process.env.FCM_PROJECT_ID || config.FIREBASE_PROJECT
/** '' when push is set up right, otherwise what is wrong in plain words. */
export function fcmProblem() {
  if (!account) return 'The push key is not on the server yet. Run: tools/vps.sh fcmkey FILE.json'
  if (!account.private_key || !account.client_email || !account.project_id) return 'The push key is not a service-account key (google-services.json is a different file).'
  if (account.project_id !== WANT) return `The push key is from the Firebase project "${account.project_id}" but the app uses "${WANT}".`
  return ''
}
let relay = null
/** An extra server has no push key: what its bots want to tell a phone goes through the main server. */
export function setFcmRelay(f) { relay = f }
export const fcmReady = () => !!relay || !fcmProblem()
console.log(fcmReady() ? `[fcm] push is on (project ${account.project_id})` : `[fcm] push is OFF: ${fcmProblem()}`)

const b64u = (b) => Buffer.from(b).toString('base64url')
let cached = { token: '', exp: 0 }

async function accessToken() {
  if (cached.token && Date.now() < cached.exp - 60_000) return cached.token
  const now = Math.floor(Date.now() / 1000)
  const head = b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const claim = b64u(JSON.stringify({
    iss: account.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600
  }))
  const sig = crypto.createSign('RSA-SHA256').update(`${head}.${claim}`).sign(account.private_key).toString('base64url')
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${claim}.${sig}` })
  })
  const j = await r.json()
  if (!j.access_token) throw new Error(`Google refused the push key: ${j.error_description || j.error || r.status}`)
  cached = { token: j.access_token, exp: Date.now() + (Number(j.expires_in) || 3600) * 1000 }
  return cached.token
}

// ttl: how long Firebase keeps the message for a phone that is off or has no internet
async function fcmSend(target, data, ttl, dryRun = false, how = {}) {
  if (!fcmReady()) return false
  const body = { ...(dryRun ? { validate_only: true } : {}), message: { ...target, data: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v)])),
    android: { priority: 'HIGH', ttl, ...how } } }
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
    method: 'POST', headers: { Authorization: `Bearer ${await accessToken()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  })
  if (r.ok) return true
  const why = await r.json().then((j) => j.error?.message || '').catch(() => '')
  console.log(`[fcm] send failed: HTTP ${r.status}`)
  if (r.status === 404 || r.status === 400) return false   // UNREGISTERED / invalid token (or topic), bad request
  throw new Error(`Firebase ${r.status}: ${why}`)
}

/** Sends a high-priority data-only message to one device token. Resolves false when the token is dead. */
// two keys: a quiet one that waits at Google must not take the place of a new message
const waHow = (d) => (d.quiet ? { priority: 'NORMAL', collapse_key: 'wa_q' } : { priority: 'HIGH', collapse_key: 'wa' })
export async function sendFcm(token, data) {
  if (!token) return false
  if (String(token).startsWith('topic:dev_')) return sendFcmTopic(token.slice(6), data)   // from a bot on an extra server
  if (relay) return relay(token, data)
  if (data?.type === 'wa') return fcmSend({ token }, { type: 'wa' }, '43200s', false, waHow(data))
  return fcmSend({ token }, data, '120s')   // "is online" alerts are useless later
}

/** Same, but to everyone subscribed to a topic (e.g. "dev_<deviceId>", one per phone — the app
 *  joins it on start, see MainActivity.kt / PushService.kt). Used for Help-chat reply pushes. */
let phonesOf = () => []
/** server.js: the phones an account is logged in on. */
export function setAccountPhones(f) { phonesOf = f }
export async function sendFcmTopic(topic, data) {
  if (!topic) return false
  if (relay) return relay('topic:' + topic, data)
  if (String(topic).startsWith('dev_acc-')) {   // a notice for an account goes to every phone that is logged in with it
    const r = await Promise.allSettled([...new Set(phonesOf(topic.slice(4)))].map((d) => sendFcmTopic('dev_' + d, data)))
    return r.some((x) => x.status === 'fulfilled' && x.value)
  }
  // "ask what is new": only the newest one matters; one that only takes a notification away need not wake a sleeping phone
  if (data?.type === 'wa' && !/^dev_(ios|web)-/.test(topic)) return fcmSend({ topic }, { type: 'wa' }, '43200s', false, waHow(data))
  if (String(topic).startsWith('dev_ios-')) return iosQueue(topic.slice(4), data)   // an iPhone asks for its notices by itself
  if (String(topic).startsWith('dev_web-')) return webPush(topic.slice(4), data)   // a browser, not an Android phone
  return fcmSend({ topic }, data, '259200s')   // 3 days: a reply still arrives when the phone was off
}

/** Checks the key with Google without sending anything. Throws with the reason. */
export async function fcmCheck() {
  if (fcmProblem()) throw new Error(fcmProblem())
  if (!await fcmSend({ topic: 'dev_check' }, { type: 'check' }, '60s', true)) throw new Error('Firebase refused the test message')
}
