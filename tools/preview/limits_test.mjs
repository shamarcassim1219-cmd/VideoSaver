// What one person, or one address, can use of the server: codes, passwords, uploads. With a made-up clock and a made-up mail service.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import crypto from 'node:crypto'
Object.assign(process.env, { EMAIL_PROVIDER: 'brevo', EMAIL_API_KEY: 'x', EMAIL_FROM: 'a@limits.test', EMAIL_TEST_URL: 'http://mail.test/', DATA_KEY: crypto.randomBytes(32).toString('hex') })
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'limits-')); process.env.SESSIONS_DIR = path.join(dir, 'sessions'); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let bad = 0, n = 0, code = '', mails = 0, plus = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }, real = Date.now.bind(Date), MIN = 60_000
Date.now = () => real() + plus
globalThis.fetch = async (u, o) => { mails++; code = />(\d{6})</.exec(JSON.parse(o.body).htmlContent)?.[1] || ''; return Response.json({ messageId: 'm' }) }
const A = await import('./accounts.js'), mail = 'me@limits.test'
const salt = 'ab', pass = (p) => `${salt}:${crypto.scryptSync(p, salt, 64).toString('hex')}`
fs.writeFileSync(path.join(dir, 'accounts.json'), JSON.stringify({ byEmail: { [mail]: { email: mail, provider: 'password', passHash: pass('old pass'), tier: null, tierUntil: 0, resetsUsed: 0, created: real(), tokens: [] } } }))
const hits = new Map(), rateLimited = (k, max = 5) => { const l = (hits.get(k) || []).filter((t) => Date.now() - t < 10 * MIN); l.push(Date.now()); hits.set(k, l); return l.length > max }
let last
A.initAccounts({ dataDir: dir, send: (res, c, j) => { last = { c, j } }, rateLimited, sharedLimited: (k, ip, who) => rateLimited(`${k}:${ip}|${who}`) || rateLimited(`${k}-all:${ip}`, 80), botsOf: () => [], waState: () => '' })
const go = async (p, body, ip = '203.0.113.7') => { last = null; await A.accountsApp({ method: 'POST', headers: {} }, {}, new URL('http://x/api/account/' + p), body, ip); return last }
const wrong = () => (code === '111111' ? '222222' : '111111')
// a code of somebody who forgot the password: guessing gets slower each time, the right person still gets in
const waits = []
for (let round = 0; round < 4; round++) {
  const s = await go('forgot/start', { email: mail }); ok(s.c === 200, 'code ' + round + ' ' + JSON.stringify(s))
  for (let i = 0; i < 4; i++) ok((await go('forgot/verify', { email: mail, code: wrong() })).c === 400, 'a wrong code')
  const l = await go('forgot/verify', { email: mail, code: wrong() }); ok(l.c === 429, 'locked'); waits.push(Math.round(l.j.wait / 60))
  ok((await go('forgot/verify', { email: mail, code })).c === 429 && (await go('forgot/start', { email: mail })).c === 429, 'closed while it is locked')
  plus += l.j.wait * 1000 + 11 * MIN
}
ok(JSON.stringify(waits) === '[5,15,60,60]', 'waiting ' + JSON.stringify(waits))
// an address without an account answers the same way
const ghost = []
for (let round = 0; round < 3; round++) { await go('forgot/start', { email: 'nobody@limits.test' }); let l; for (let i = 0; i < 5; i++) l = await go('forgot/verify', { email: 'nobody@limits.test', code: '111111' }); ghost.push(Math.round(l.j.wait / 60)); plus += l.j.wait * 1000 + 11 * MIN }
ok(JSON.stringify(ghost) === '[5,15,60]', 'nobody ' + JSON.stringify(ghost))
await go('forgot/start', { email: mail }); const v = await go('forgot/verify', { email: mail, code }); ok(v.c === 200 && v.j.resetToken, 'the right code')
const r = await go('forgot/reset', { email: mail, resetToken: v.j.resetToken, newPassword: 'new pass' }); ok(r.c === 200 && r.j.accountToken, 'new password')
plus += 25 * 60 * MIN
await go('forgot/start', { email: mail }); let l; for (let i = 0; i < 5; i++) l = await go('forgot/verify', { email: mail, code: wrong() }); ok(Math.round(l.j.wait / 60) === 5, 'the next day starts at 5 minutes again')
// the old password cannot be tried without end by somebody who holds the phone
let stop = 0; for (let i = 0; i < 14; i++) if ((await go('change-password', { accountToken: r.j.accountToken, oldPassword: 'x' + i, newPassword: 'abcdef' })).c === 429) stop++
ok(stop === 4, 'password tries ' + stop)
// one address cannot use up all the emails of a day, others are not touched by it
mails = 0; plus += 60 * MIN
for (let h = 0; h < 6; h++) { for (let i = 0; i < 45; i++) { await go('signup/start', { email: `x${h}-${i}@limits.test`, password: 'abcdef' }, '203.0.113.9'); if (i % 20 === 19) plus += 11 * MIN } plus += 40 * MIN }
ok(mails >= 60 && mails <= 90, 'emails of one address ' + mails)
ok((await go('signup/start', { email: 'friend@limits.test', password: 'abcdef' }, '203.0.113.10')).c === 200, 'another address')
console.log(`LIMITS ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
