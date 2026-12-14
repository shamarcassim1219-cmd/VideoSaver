// Sends "new Zanebot version" to the Firebase topic "msbot" (only Zanebot 2.x listens there, not the old Vidro app).
// Used by GitHub Actions after a build. Needs env FIREBASE_SA (service-account JSON), CODE, NAME, NOTES.
import crypto from 'node:crypto'

const sa = JSON.parse(process.env.FIREBASE_SA || '{}')
if (!sa.private_key) { console.log('No Firebase service account secret: no notification sent'); process.exit(0) }
const b64u = (b) => Buffer.from(b).toString('base64url')
const now = Math.floor(Date.now() / 1000)
const head = b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
const claim = b64u(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }))
const sig = crypto.createSign('RSA-SHA256').update(head + '.' + claim).sign(sa.private_key)
const tok = await (await fetch('https://oauth2.googleapis.com/token', {
  method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
  body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${claim}.${b64u(sig)}` })
})).json()
if (!tok.access_token) { console.log('Firebase login failed:', tok.error_description || tok.error); process.exit(0) }
const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
  method: 'POST', headers: { authorization: 'Bearer ' + tok.access_token, 'content-type': 'application/json' },
  body: JSON.stringify({ message: { topic: 'msbot', android: { priority: 'high' },
    data: { type: 'update', code: String(process.env.CODE), name: String(process.env.NAME), notes: String(process.env.NOTES || '').replace(/\[force\]|\[min=\d+\]/gi, '').trim().slice(0, 300) } } })
})
console.log('Notification:', r.status, await r.text())
