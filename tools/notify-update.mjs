// Sends "new Zanebot version" to the Firebase topic "msbot" (only Zanebot listens there, not the old Vidro app).
// Used by GitHub Actions after a build. Env: FIREBASE_SA and FIREBASE_SA2 (service-account JSON), CODE, NAME, NOTES.
// With keys of two projects it is sent in both, so phones that still have the app from before the move hear about it too.
import crypto from 'node:crypto'
import fs from 'node:fs'

const want = /name="project_id"[^>]*>([^<]+)</.exec(fs.readFileSync(new URL('../android/app/src/main/res/values/firebase.xml', import.meta.url), 'utf8'))?.[1]
const warn = (m) => console.log('::warning title=Push notification::' + m)
const b64u = (b) => Buffer.from(b).toString('base64url')

const keys = new Map()
for (const [name, raw] of [['FIREBASE_SERVICE_ACCOUNT_JSON', process.env.FIREBASE_SA], ['FCM_SERVICE_ACCOUNT', process.env.FIREBASE_SA2]]) {
  if (!raw?.trim()) continue
  try {
    const sa = JSON.parse(raw.trim().startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8'))
    if (sa.project_info) warn(`Secret ${name} holds google-services.json. It must be the service-account key (Firebase > Project settings > Service accounts > Generate new private key).`)
    else if (!sa.private_key || !sa.client_email) warn(`Secret ${name} is not a service-account key.`)
    else keys.set(sa.project_id, sa)
  } catch { warn(`Secret ${name} is not valid JSON: paste the whole file, from { to }.`) }
}
if (!keys.has(want)) warn(`No service-account key of the project "${want}" in the GitHub secrets (found: ${[...keys.keys()].join(', ') || 'none'}). Phones with this version get no update notification.`)

for (const sa of keys.values()) {
  try {
    const now = Math.floor(Date.now() / 1000)
    const head = b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
    const claim = b64u(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 }))
    const sig = crypto.createSign('RSA-SHA256').update(head + '.' + claim).sign(sa.private_key)
    const tok = await (await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${claim}.${b64u(sig)}` })
    })).json()
    if (!tok.access_token) throw new Error('Google refused the key: ' + (tok.error_description || tok.error))
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST', headers: { authorization: 'Bearer ' + tok.access_token, 'content-type': 'application/json' },
      body: JSON.stringify({ message: { topic: 'msbot', android: { priority: 'high' },
        data: { type: 'update', code: String(process.env.CODE), name: String(process.env.NAME), notes: String(process.env.NOTES || '').replace(/\[force\]|\[min=\d+\]/gi, '').trim().slice(0, 300) } } })
    })
    if (!r.ok) throw new Error(`Firebase ${r.status}: ${(await r.text()).slice(0, 300)}`)
    console.log(`Update notification sent (${sa.project_id})`)
  } catch (e) { warn(`${sa.project_id}: ${String(e.message).replace(/\n/g, ' ')}`) }
}
