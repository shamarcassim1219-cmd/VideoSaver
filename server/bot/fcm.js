// Minimal Firebase Cloud Messaging (HTTP v1) sender, no extra npm packages.
// Set FCM_SERVICE_ACCOUNT_JSON on the server to the service-account JSON (raw JSON or base64).
// Without it, online alerts still go to the owner's own WhatsApp chat; only the app push is skipped.
import crypto from 'node:crypto'

let account = null
try {
  const raw = process.env.FCM_SERVICE_ACCOUNT_JSON || ''
  if (raw) account = JSON.parse(raw.trim().startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8'))
} catch (e) { console.log(`[fcm] bad FCM_SERVICE_ACCOUNT_JSON: ${e.message}`) }

export const fcmReady = () => !!(account?.private_key && account?.client_email && account?.project_id)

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
  if (!j.access_token) throw new Error(`fcm_auth_${r.status}`)
  cached = { token: j.access_token, exp: Date.now() + (Number(j.expires_in) || 3600) * 1000 }
  return cached.token
}

async function fcmSend(target, data) {
  if (!fcmReady()) return false
  const body = { message: { ...target, data: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v)])),
    android: { priority: 'HIGH', ttl: '120s' } } }
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
    method: 'POST', headers: { Authorization: `Bearer ${await accessToken()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  })
  if (r.ok) return true
  if (r.status === 404 || r.status === 400) return false   // UNREGISTERED / invalid token (or topic), bad request
  throw new Error(`fcm_${r.status}`)
}

/** Sends a high-priority data-only message to one device token. Resolves false when the token is dead. */
export async function sendFcm(token, data) {
  if (!token) return false
  return fcmSend({ token }, data)
}

/** Same, but to everyone subscribed to a topic (e.g. "dev_<deviceId>", one per phone — the app
 *  joins it on start, see MainActivity.kt / PushService.kt). Used for Help-chat reply pushes. */
export async function sendFcmTopic(topic, data) {
  if (!topic) return false
  return fcmSend({ topic }, data)
}
