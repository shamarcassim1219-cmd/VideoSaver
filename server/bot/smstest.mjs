// node smstest.mjs : checks sms.js against a pretend Text.lk
import assert from 'node:assert/strict'
import http from 'node:http'; import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import crypto from 'node:crypto'
const got = []
const s = http.createServer(async (q, r) => { let b = ''; for await (const c of q) b += c; got.push([q.method, q.url, q.headers.authorization, b && JSON.parse(b)]); const ok = q.headers.authorization === 'Bearer 12|goodkey12345'; r.writeHead(ok ? 200 : 401, { 'content-type': 'application/json' }); r.end(JSON.stringify(ok ? { status: 'success', data: q.url.endsWith('balance') ? { remaining_balance: '120 SMS' } : { uid: 'x' } } : { status: 'error', message: 'no' })) }).listen(0)
await new Promise((r) => s.once('listening', r))
Object.assign(process.env, { TEXTLK_URL: `http://127.0.0.1:${s.address().port}/api/v3`, DATA_KEY: crypto.randomBytes(32).toString('hex') })
const { initSms, smsAdmin, smsNumber, smsParts } = await import('./sms.js')
for (const v of ['0771234567', '+94 77 123 4567', '94771234567', '771234567']) assert.equal(smsNumber(v), '94771234567')
for (const v of ['0112345678', '12', '', '+14155550100']) assert.equal(smsNumber(v), '')
assert.deepEqual([smsParts('a'.repeat(160)), smsParts('a'.repeat(161)), smsParts('ආ'.repeat(70)), smsParts('ආ'.repeat(71))], [1, 2, 1, 2])
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sms-')); let last
initSms({ dataDir: dir, send: (res, code, j) => (last = [code, j]) })
const call = async (p, method, body = {}) => { await smsAdmin({ method }, {}, { pathname: p }, body); return last }
assert.equal((await call('/admin/sms/send', 'POST', { to: '0771234567', text: 'x' }))[0], 400)
assert.match((await call('/admin/sms', 'POST', { sender: 'Zanora', key: 'wrong-key-123' }))[1].problem, /refused/)
const st = await call('/admin/sms', 'POST', { sender: 'Zanora', key: '12|goodkey12345' }); assert.equal(st[1].balance, '120 SMS'); assert.ok(!JSON.stringify(st).includes('goodkey'))
assert.ok(!fs.readFileSync(path.join(dir, 'sms.json'), 'utf8').includes('goodkey'))
assert.equal((await call('/admin/sms/send', 'POST', { to: '077 123 4567', text: 'Hi' }))[0], 200)
assert.deepEqual(got.find((x) => x[1].endsWith('/sms/send'))[3], { recipient: '94771234567', sender_id: 'Zanora', type: 'plain', message: 'Hi' })
assert.equal((await call('/admin/sms/send', 'POST', { to: '0771234567', text: 'Hi' }))[0], 409); assert.equal((await call('/admin/sms/send', 'POST', { to: '0112', text: 'Hi' }))[0], 400)
fs.rmSync(dir, { recursive: true }); s.close(); console.log('sms ok')
