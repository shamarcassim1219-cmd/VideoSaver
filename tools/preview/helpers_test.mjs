// Zonara Support: helper accounts, login with a code, chats shared among the helpers, transfer to the admin, rating.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'helpers-'))
Object.assign(process.env, { SESSIONS_DIR: path.join(dir, 's'), PLANS_FILE: path.join(dir, 'plans.json'), DATA_KEY: 'x'.repeat(40), CF_AI_TOKEN: '', GEMINI_API_KEY: '' })
let bad = 0, n = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
const { initExtra, appExtra, adminExtra, closeQuiet } = await import('./ms-extra.js')
const { deskRoute } = await import('./helpers-desk.js')
const codes = {}, told = [], pings = []
const res = () => { const r = { code: 0, out: null, headers: {}, setHeader() {}, writeHead(c) { r.code = c }, end() {}, on() {}, once() {}, emit() {}, write() { return true } }; return r }
const send = (r, code, o) => { r.code = code; r.out = o }
initExtra({ dataDir: dir, send, readBody: async (req) => req.body || {}, cleanNumber: (v) => String(v || '').replace(/\D/g, ''), readMeta: () => null, tokenOk: () => false, deviceNumber: () => '', devicesOf: () => [], holderOf: (d) => d, ownerOf: (d) => d,
  accountEmail: (a) => String(a).replace(/^acc-/, '') + '@x.lk', tellAdmins: (t) => told.push(t), sendFcmTopic: async (topic, d) => { pings.push([topic, d]); return true }, fcmReady: () => true,
  accountOwnPlan: (e) => (e === 'pro@x.lk' ? { type: 'paid', until: Date.now() + 9 * 86400_000 } : null),
  findAccounts: (q) => [{ email: 'pro@x.lk', id: 'acc-pro' }, { email: 'free@x.lk', id: 'acc-free' }].filter((x) => String(q).length > 2 && x.email.includes(q)),
  helperCode: async (email, code) => { codes[email] = code; return true }, botOfDevice: () => ({ linked: false }) })
let ips = 0
const agent = async (p, body = {}, token = '', method = 'POST', ip = '9.9.9.' + (ips++ % 200)) => { const r = res(); await deskRoute({ method, headers: { 'x-agent': token }, body, resume() {} }, r, new URL('http://x/api/agent/' + p + (method === 'GET' ? '?' + new URLSearchParams(body) : '')), ip, send); return r }
const admin = async (p, body, q = '') => { const r = res(); await adminExtra({ method: body ? 'POST' : 'GET', body }, r, new URL('http://x/admin/' + p + q)); return r }
const user = async (p, body, dev = 'phone-aaaaaaaa') => { const r = res(); await appExtra({ method: 'POST' }, r, new URL('http://x/api/support/' + p), { device: dev, ...body }); return r }
const threadOf = async (id, dev) => (await user('thread', { id }, dev)).out.thread
const newChat = async (dev, text) => { const r = await user('new', { type: 'help', text }, dev); await new Promise((x) => setTimeout(x, 30)); return r.out.thread.id }

// ---- accounts ----
let r = await admin('support/helpers', { name: 'Admin', email: 'a@x.lk', password: 'longpassword1' }); ok(r.code === 400, 'a helper may not call himself Admin')
r = await admin('support/helpers', { name: 'Nimal', email: 'n@x.lk', password: 'short' }); ok(r.code === 400, 'short password')
r = await admin('support/helpers', { name: 'Nimal', email: 'N@x.lk', password: 'longpassword1' }); ok(r.code === 200 && r.out.helpers.length === 1, 'add ' + JSON.stringify(r.out))
r = await admin('support/helpers', { name: 'Kamal', email: 'k@x.lk', password: 'longpassword2' }); ok(r.out.helpers.length === 2, 'add 2')
ok(!JSON.stringify(r.out).includes('longpassword') && !/pass|hash/.test(Object.keys(r.out.helpers[0]).join()), 'no password goes back')
ok((await admin('support/helpers', { name: 'Sunil', email: 'n@x.lk', password: 'longpassword3' })).code === 409, 'same email twice')
ok(!fs.readFileSync(path.join(dir, 'helpers.json'), 'utf8').includes('longpassword'), 'passwords are not stored as text')

// ---- with helpers added but nobody on, a chat that needs a person waits ----
const c0 = await newChat('phone-zzzzzzzz', 'mata udaw ona')
let t = await threadOf(c0, 'phone-zzzzzzzz'); ok(!t.live && t.queue, 'waits ' + JSON.stringify(t.queue))

// ---- login ----
ok((await agent('login', { email: 'n@x.lk', password: 'wrongwrongwrong' })).code === 401, 'wrong password')
ok((await agent('login', { email: 'no@x.lk', password: 'longpassword1' })).code === 401, 'unknown email')
r = await agent('login', { email: 'n@x.lk', password: 'longpassword1' }); ok(r.code === 200 && r.out.ticket && !r.out.token, 'password alone gives no token')
const wrong = codes['n@x.lk'] === '111111' ? '222222' : '111111'
ok((await agent('verify', { ticket: r.out.ticket, code: wrong })).code === 401, 'wrong code')
let v = await agent('verify', { ticket: r.out.ticket, code: codes['n@x.lk'] }); ok(v.code === 200 && v.out.token.length === 64 && v.out.topic, 'in ' + JSON.stringify(v.out))
ok((await agent('verify', { ticket: r.out.ticket, code: codes['n@x.lk'] })).code === 401, 'a code works once')
const N = v.out.token
ok((await agent('home', {}, '', 'GET')).code === 401 && (await agent('home', {}, 'a'.repeat(64), 'GET')).code === 401, 'no token, no entry')
r = await agent('home', {}, N, 'GET'); ok(r.out.chats.length === 1 && r.out.chats[0].id === c0, 'the waiting chat is his now ' + JSON.stringify(r.out))
t = await threadOf(c0, 'phone-zzzzzzzz'); ok(t.helper?.name === 'Nimal' && t.helper.verified && t.messages.some((m) => m.agent?.name === 'Nimal'), 'the customer sees who came')
ok(!JSON.stringify(t).includes('n@x.lk'), 'never the helper\'s email')
// guesses of a code stop
r = await agent('login', { email: 'k@x.lk', password: 'longpassword2' })
for (let i = 0; i < 5; i++) await agent('verify', { ticket: r.out.ticket, code: codes['k@x.lk'] === '000001' ? '000002' : '000001' })
ok((await agent('verify', { ticket: r.out.ticket, code: codes['k@x.lk'] })).code === 401, 'five wrong codes end the ticket')
r = await agent('login', { email: 'k@x.lk', password: 'longpassword2' })
const K = (await agent('verify', { ticket: r.out.ticket, code: codes['k@x.lk'] })).out.token

// ---- chats are shared: the one with the fewest gets the next ----
const c1 = await newChat('phone-bbbbbbbb', 'mata udaw ona'), c2 = await newChat('phone-cccccccc', 'mata udaw ona'), c3 = await newChat('phone-dddddddd', 'mata udaw ona')
const mine = async (tk) => (await agent('home', {}, tk, 'GET')).out.chats.map((x) => x.id)
let a = await mine(N), b = await mine(K)
ok(a.length === 2 && b.length === 2 && !a.some((x) => b.includes(x)), `shared ${a.length}/${b.length}`)
ok((await agent('thread', { id: b[0] }, N, 'GET')).code === 404, 'one helper cannot read the other\'s chat')
ok((await agent('customer', { id: b[0] }, N, 'GET')).code === 404, 'nor the other\'s customer')
r = await agent('customer', { id: a[0] }, N, 'GET'); ok(r.code === 200 && r.out.customer.plan && !('device' in r.out.customer) && Array.isArray(r.out.customer.payments), 'customer ' + JSON.stringify(r.out))
// full: the rest waits, and comes when a chat is closed
const more = []; for (const d of ['e', 'f', 'g']) more.push(await newChat('phone-' + d.repeat(8), 'mata udaw ona'))
a = await mine(N); b = await mine(K); ok(a.length === 3 && b.length === 3, 'three each at most ' + a.length + '/' + b.length)
ok((await agent('home', {}, N, 'GET')).out.waiting === 1, 'one waits')

// ---- talk, transfer, close ----
r = await agent('send', { id: a[0], text: 'Hi, mama balannam' }, N); ok(r.code === 200 && r.out.thread.messages.at(-1).helper === 'Nimal', 'send')
const owner = async (id) => (await admin('support/thread', null, '?id=' + id)).out.thread
ok((await owner(a[0])).helper === 'Nimal', 'the owner sees who has it')
ok((await agent('transfer', { id: a[0], reason: '' }, N)).code === 400, 'a reason is needed')
const before = told.length
ok((await agent('transfer', { id: a[0], reason: 'payment awul' }, N)).code === 200, 'transfer')
ok(told.length > before && told.some((x) => x.includes('Transferred by Nimal')), 'the owner is told')
let ow = await owner(a[0]); ok(ow.moved?.by === 'Nimal' && !ow.helper && ow.q, 'waits for the owner')
ok(!(await mine(N)).includes(a[0]) && !(await mine(K)).includes(a[0]), 'no helper gets a passed chat')
ok((await agent('thread', { id: a[0] }, N, 'GET')).code === 404, 'gone from the helper')
ok((await mine(N)).length === 3, 'the free place was filled at once')
const all = (await admin('support/agent', { on: true })).out.agent; ok(all.live.length === 1 && all.live[0].id === a[0], 'the owner switches on and gets the passed chat')
r = await admin('support/reply', { id: b[0], text: 'admin here' }); ok(r.code === 409, 'the owner talks with one at a time')
await admin('support/close', { id: a[0] })
r = await admin('support/reply', { id: b[0], text: 'admin here' }); ok(r.code === 200 && !(await mine(K)).includes(b[0]), 'the owner may take a helper\'s chat over')
const kc = (await mine(K))[0]
ok((await agent('close', { id: kc }, K)).code === 200, 'close')

// ---- rating ----
const devOf = async (id) => { for (const d of ['z', 'b', 'c', 'd', 'e', 'f', 'g']) if ((await user('thread', { id }, 'phone-' + d.repeat(8))).code === 200) return 'phone-' + d.repeat(8) }
const d = await devOf(kc)
t = await threadOf(kc, d); ok(t.askRate === true && t.status === 'closed', 'the customer is asked for stars')
ok((await user('rate', { id: kc, stars: 9 }, d)).code === 400, '9 stars')
ok((await user('rate', { id: kc, stars: 5 }, d)).code === 200 && (await user('rate', { id: kc, stars: 1 }, d)).code === 400, 'once')
ok((await admin('support/helpers')).out.helpers.find((h) => h.name === 'Kamal').rating.stars === 5, 'Shamar sees the stars')

// ---- looking a customer up, ready answers, own password ----
r = await agent('find', { q: 'x.lk' }, N); ok(r.code === 200 && r.out.users.length === 2 && Object.keys(r.out.users[0]).join() === 'email', 'find ' + JSON.stringify(r.out))
ok((await agent('find', { q: 'x' }, N)).out.users.length === 0, 'one letter lists nobody')
ok((await agent('find', { q: 'x.lk' }, '')).code === 401 && (await agent('user', { email: 'pro@x.lk' }, '')).code === 401, 'only a helper')
ok((await agent('find', { q: 'x.lk' }, N, 'GET')).code === 405, 'emails stay out of the address')
r = await agent('user', { email: 'PRO@x.lk' }, N); ok(r.code === 200 && r.out.customer.email === 'pro@x.lk' && r.out.customer.plan.name === 'Premium' && r.out.customer.plan.until > Date.now(), 'Pro of the email is seen ' + JSON.stringify(r.out))
ok(!/acc-pro|passHash|device/.test(JSON.stringify(r.out)), 'no id, no password')
ok((await agent('user', { email: 'free@x.lk' }, N)).out.customer.plan.name === 'No Pro' && (await agent('user', { email: 'x@y.z' }, N)).code === 404, 'free, unknown')
ok((await agent('slip', { pay: 'nope' }, N, 'GET')).code === 404, 'no such slip')
r = await agent('home', {}, N, 'GET'); ok(r.out.me.quick.length === 6, 'ready answers')
r = await agent('quick', { list: ['Hi', '  ', 'x'.repeat(900)] }, N); ok(r.out.me.quick.length === 2 && r.out.me.quick[1].length === 300, 'own answers')
ok((await agent('home', {}, N, 'GET')).out.me.quick[0] === 'Hi' && (await agent('home', {}, K, 'GET')).out.me.quick.length === 6, 'only his')
ok((await agent('password', { old: 'nope', password: 'newpassword99' }, N)).code === 400 && (await agent('password', { old: 'longpassword1', password: 'short' }, N)).code === 400, 'old wrong, new short')
ok((await agent('password', { old: 'longpassword1', password: 'newpassword99' }, N)).code === 200 && (await agent('home', {}, N, 'GET')).code === 200, 'changed, still in')
ok((await agent('login', { email: 'n@x.lk', password: 'longpassword1' })).code === 401 && (await agent('login', { email: 'n@x.lk', password: 'newpassword99' })).code === 200, 'the new one counts')

// ---- blocking takes the chats away at once ----
const id = (await admin('support/helpers')).out.helpers.find((h) => h.name === 'Kamal').id
await admin('support/helpers', { id, blocked: true })
ok((await agent('home', {}, K, 'GET')).code === 401, 'blocked is out')
ok((await agent('login', { email: 'k@x.lk', password: 'longpassword2' })).code === 401, 'and cannot log in')
ok((await agent('logout', {}, N)).code === 200 && (await agent('home', {}, N, 'GET')).code === 401, 'logout')
// five wrong passwords lock the account for a while, even with the right one after
for (let i = 0; i < 5; i++) await agent('login', { email: 'n@x.lk', password: 'no-no-no-no-no' })
ok((await agent('login', { email: 'n@x.lk', password: 'newpassword99' })).code === 429, 'locked')
closeQuiet(Date.now() + 3600_000)
console.log(bad ? `HELPERS FAILED: ${bad} of ${n}` : `HELPERS PASSED: ${n} checks, 0 bad`)
process.exit(bad ? 1 : 0)
