// Security check of the real server (runs in the preview build, copied into server/bot): starts it with two accounts and attacks it.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import crypto from 'node:crypto'; import { spawn } from 'node:child_process'
const R = fs.mkdtempSync(path.join(os.tmpdir(), 'audit-')), S = path.join(R, 'sessions'), PORT = 3977, KEY = crypto.randomBytes(24).toString('hex'), B = `http://127.0.0.1:${PORT}`
fs.mkdirSync(S)
const findFile = (d, n) => { for (const e of fs.readdirSync(d, { withFileTypes: true, recursive: true })) if (e.name === n) return path.join(e.parentPath || e.path, n); return path.join(d, n) }
const sha = (t) => crypto.createHash('sha256').update(t).digest('hex'), now = Date.now()
const acc = (email, created = now) => { const t = crypto.randomBytes(32).toString('hex'); return [t, { email, provider: 'google', googleId: '1', tier: null, tierUntil: 0, resetsUsed: 0, created, tokens: [`${sha(t)}.${now}`], sess: { [sha(t)]: { who: '', kind: 'android', ask: 1, seen: now } } }] }
const [TA, A] = acc('a@audit.test'), [TB, C] = acc('b@audit.test'), [TO, O] = acc('old@audit.test', now - 90 * 864e5)
fs.writeFileSync(path.join(R, 'accounts.json'), JSON.stringify({ byEmail: { [A.email]: A, [C.email]: C, [O.email]: O } }))
const src = fs.readFileSync('./server.js', 'utf8') + fs.readFileSync('./ms-extra.js', 'utf8') + fs.readFileSync('./accounts.js', 'utf8') + fs.readFileSync('./rewards.js', 'utf8')
const routes = [...new Set([...src.matchAll(/'(\/(?:api|admin)\/[a-z0-9/-]*[a-z0-9])'/g)].map((m) => m[1]))]
routes.push(...['', '/src', '/strip', '/upload', '/file'].map((x) => '/admin/howto' + x))   // written as one pattern in server.js
// a bot of account A on the server's disk; B will try to get it with A's own bot key
const NA = '94722222222', KA = crypto.randomBytes(24).toString('hex'), accOf = (e) => 'acc-' + sha('zanebot-account|' + e).slice(0, 40)
const makeBot = () => { fs.mkdirSync(path.join(S, NA), { recursive: true }); fs.writeFileSync(path.join(S, NA, 'meta.json'), JSON.stringify({ token: KA, created: now, acc: accOf('a@audit.test'), device: 'android-audit-phone-000a' })) }
let bad = 0, n = 0
const ok = (c, what) => { n++; if (!c) { bad++; console.log('AUDIT-FAIL ' + what) } }
import http from 'node:http'
const mock = { reports: [], emails: [], broadcasts: [], seg: new Set(['stranger@x.lk']) }
http.createServer((q, r) => { let t = ''; q.on('data', (d) => { t += d }); q.on('end', () => {
  const b = t ? JSON.parse(t) : {}, u = decodeURIComponent(q.url.split('?')[0]), done = (c, o) => { r.writeHead(c, { 'content-type': 'application/json' }); r.end(JSON.stringify(o)) }
  if (u === '/brevo') { mock.reports.push(b); return done(201, { messageId: 'm' }) }
  if (u === '/emails') { mock.emails.push(b); return done(200, { id: 'e' }) }
  if (u === '/broadcasts') { mock.broadcasts.push(b); return done(200, { id: 'b' }) }
  if (u === '/segments') return done(200, q.method === 'POST' ? { id: 's1' } : { data: [], has_more: false })
  if (u === '/segments/s1/contacts') return done(200, { data: [...mock.seg].map((e) => ({ id: e, email: e })), has_more: false })
  if (u === '/contacts') { mock.seg.add(b.email); return done(200, { id: b.email }) }
  if (q.method === 'DELETE') { mock.seg.delete(u.split('/')[2]); return done(200, {}) }
  return done(404, { name: 'not_found' }) }) }).listen(3978, '127.0.0.1')
const p = spawn('node', ['server.js'], { env: { RESEND_URL: 'http://127.0.0.1:3978', RESEND_API_KEY: 're_audit', PATH: process.env.PATH, HOME: R, NODE_ENV: 'production', PORT, HOST: '127.0.0.1', SESSIONS_DIR: S, PLANS_FILE: path.join(R, 'plans.json'), ADMIN_KEY: KEY, DATA_KEY: crypto.randomBytes(32).toString('hex'), REQUIRE_SIG: '0', TRUST_PROXY: '1', EMAIL_PROVIDER: 'brevo', EMAIL_API_KEY: 'x', EMAIL_FROM: 'a@audit.test', EMAIL_TEST_URL: 'http://127.0.0.1:3978/brevo', LICENSE_SERVER: 'http://127.0.0.1:9' }, stdio: ['ignore', 'pipe', 'pipe'] })
let log = ''; p.stdout.on('data', (d) => { log += d }); p.stderr.on('data', (d) => { log += d })
let ip = 1
const call = async (url, { body, token, dev = 'android-audit-phone-0001', head = {}, method, fresh = true } = {}) => {
  if (fresh) ip++
  const h = { 'x-id': dev, 'cf-connecting-ip': `10.${ip >> 16 & 255}.${ip >> 8 & 255}.${ip & 255}`, 'x-forwarded-for': `10.${ip >> 16 & 255}.${ip >> 8 & 255}.${ip & 255}`, ...(token ? { 'x-account-token': token } : {}), ...head }
  method ||= body === undefined ? 'GET' : 'POST'
  const u = method === 'GET' ? B + url + (url.includes('?') ? '&' : '?') + 'device=' + dev : B + url
  const r = await fetch(u, { method, headers: { ...h, 'content-type': 'application/json' }, ...(method === 'POST' ? { body: typeof body === 'string' ? body : JSON.stringify({ device: dev, ...body }) } : {}), signal: AbortSignal.timeout(15000) })
  const t = await r.text(); let j = null; try { j = JSON.parse(t) } catch {}
  return { c: r.status, j, t }
}
try {
  for (let i = 0; i < 60; i++) { try { await fetch(B + '/api/platforms'); break } catch { await new Promise((k) => setTimeout(k, 500)) } }
  // 1. every admin route without the key, with a wrong key and with a customer's token
  for (const r of routes.filter((x) => x.startsWith('/admin/'))) for (const m of ['GET', 'POST']) {
    const a = await call(r, { method: m, body: m === 'POST' ? {} : undefined }), b = await call(r, { method: m, body: m === 'POST' ? {} : undefined, token: TA, head: { 'x-admin-key': 'wrong' } })
    ok([401, 429].includes(a.c) && [401, 429].includes(b.c), `${m} ${r} open without the admin key: ${a.c} ${b.c}`)
  }
  // 2. every app route with nobody logged in
  const open = /^\/api\/(account\/|ios\/|support\/|platforms|links$|logo|site$|guide$|howto$|web\/tools$|info$|offers$|language$|note$|game$|tgu?\/(file|photo)$|dl\/)/
  for (const r of routes.filter((x) => x.startsWith('/api/') && !open.test(x))) for (const m of ['GET', 'POST']) {
    const a = await call(r, { method: m, body: m === 'POST' ? { number: '94711111111', token: 'x' } : undefined })
    ok([401, 403, 404, 405, 429].includes(a.c), `${m} ${r} answers without a login: ${a.c} ${a.t.slice(0, 80)}`)
  }
  // 3. a logged-in person with somebody else's number and a made-up key; strange values must never break the server
  const odd = [{ number: '94711111111', token: 'x' }, { number: { $gt: '' }, token: [] }, { number: '../../etc', jid: '../../../etc/passwd', id: '../../../etc/passwd', name: '../../accounts.json' }, { id: null, what: '__proto__', code: '__proto__', offerId: 'constructor', days: 'NaN', amount: -1e9 }]
  for (const r of routes.filter((x) => x.startsWith('/api/') && !/logout|account\/delete/.test(x))) for (const o of odd) {
    const a = await call(r, { body: o, token: TB, dev: 'android-audit-phone-000b' })
    ok(a.c !== 500, `POST ${r} breaks with ${JSON.stringify(o).slice(0, 60)}: ${a.t.slice(0, 80)}`)
    ok(!/root:x:|passHash|"tokens"/.test(a.t), `${r} tells a secret`)
  }
  for (const raw of ['null', '[]', '1', '{', '"x"']) ok((await call('/api/wallet', { body: raw, token: TA })).c < 500, 'odd body ' + raw)
  // 4. ids made on the server may not come from outside
  for (const d of ['acc-' + 'a'.repeat(40), 'web-abcdefgh', 'ios-abcdefgh', ' ACC-12345678']) ok((await call('/api/wallet', { body: {}, token: TA, dev: d.trim(), head: { 'x-id': d.trim() } })).c === 403, 'made-up id ' + d)
  // 5. codes and money
  const adm = (u, body) => call(u, { body, head: { 'x-admin-key': KEY } })
  ok((await adm('/admin/codes', { isNew: true, code: 'AUDIT20', percent: 20, days: 7 })).c === 200, 'code cannot be made')
  ok((await call('/api/promo/status', { token: TA, dev: 'android-audit-phone-000a' })).j?.ask === true, 'new account is not asked')
  ok((await call('/api/promo/status', { token: TO, dev: 'android-audit-phone-000o' })).j?.ask === false, 'old account is asked')
  ok((await call('/api/promo/code', { token: TO, dev: 'android-audit-phone-000o', body: { code: 'AUDIT20', created: now, made: now } })).c === 400, 'old account used a code')
  const two = await Promise.all([1, 2, 3, 4].map(() => call('/api/promo/code', { token: TA, dev: 'android-audit-phone-000a', body: { code: 'AUDIT20' } })))
  ok(two.filter((x) => x.c === 200).length === 1, 'code used ' + two.map((x) => x.c))
  ok((await call('/api/promo/code', { token: TB, dev: 'android-audit-phone-000a', body: { code: 'AUDIT20' } })).c >= 400, 'second code on one phone')
  const ea = await adm('/admin/wallets?q=a@audit.test'); void ea
  let w = await call('/api/wallet/buy', { token: TA, dev: 'android-audit-phone-000a', body: { what: 'pro', days: 7, price: 0, promo: 'AUDIT20' } }); ok(w.c >= 400, 'bought without money')
  for (const x of [{ amount: -500 }, { amount: 1e12 }, { amount: '1e999' }]) ok((await call('/api/wallet/topup', { token: TA, dev: 'android-audit-phone-000a', body: { ...x, ref: 'REF123456' } })).c >= 400, 'top-up ' + JSON.stringify(x))
  ok((await call('/api/wallet', { token: TA, dev: 'android-audit-phone-000a', body: { balance: 9999 } })).j?.balance === 0, 'wallet is not 0')
  // 6. help chats: another email on the same phone, and nobody
  const D = 'android-audit-phone-000a', h = await call('/api/support/new', { token: TA, dev: D, body: { type: 'help', text: 'secret of A' } }), id = h.j?.thread?.id
  ok(!!id, 'help chat cannot be made')
  for (const [t, who] of [[TB, 'B'], ['', 'nobody']]) {
    ok(!(await call('/api/support/list', { token: t, dev: D })).t.includes('secret of A'), who + ' sees the chat of A')
    for (const r of ['thread', 'send', 'human', 'img', 'typing']) { const a = await call('/api/support/' + r, { token: t, dev: D, body: { id, text: 'x', name: 'x', acc: 'a', account: 'a@audit.test' } }); ok(a.c === 404 || r === 'typing', `${who} reaches ${r} of A: ${a.c}`); ok(!a.t.includes('secret of A'), who + ' reads A') }
  }
  // linking is free, the tools on the Pro list are not
  { const lc = (await call('/api/link/check', { token: TA, dev: 'android-audit-phone-000a', body: { number: '94755555555' } })).j; ok(lc?.state === 'ok' && lc.trial === false, 'linking asks for a plan ' + JSON.stringify(lc))
    const dp = (await call('/api/device/plan', { token: TA, dev: 'android-audit-phone-000a', body: {} })).j; ok(dp?.plan?.active === true && dp.feats?.includes('wa') && !dp.plan.tier, 'plan without Pro ' + JSON.stringify(dp).slice(0, 200)) }
  // emails of the team: a pretend Resend on this computer writes down what it is asked
  { const wait = (ms) => new Promise((k) => setTimeout(k, ms)), M = { subject: 'Offer <b>', text: 'Hi {{{RESEND_X}}}\n<script>x</script>', code: 'NEW10', link: 'https://zanebot.online/x', button: 'Get it' }
    ok((await call('/admin/mail', { token: TA })).c === 401 && (await call('/admin/mail/send', { token: TA, body: { ...M, to: 'all', expect: 3 } })).c === 401, 'mail without the admin key')
    const s0 = (await call('/admin/mail', { head: { 'x-admin-key': KEY } })).j, N = s0?.counts?.all; ok(s0?.ready && s0.counts.all >= 2 && !JSON.stringify(s0).includes('re_audit'), 'mail state ' + JSON.stringify(s0).slice(0, 200))
    ok((await adm('/admin/mail/send', { ...M, to: 'all', expect: 999 })).c === 409 && !mock.broadcasts.length, 'sent without the right number')
    for (const bad of [{ link: 'javascript:alert(1)' }, { link: 'http://x.lk' }, { subject: '' }, { text: '' }, { img: '../../accounts.json' }]) { const r = await adm('/admin/mail/preview', { ...M, ...bad }); ok(bad.img ? !r.t.includes('accounts.json') : r.c === 400, 'bad mail ' + JSON.stringify(bad)) }
    const h = (await adm('/admin/mail/preview', M)).j?.html || ''; ok(h.includes('&lt;script&gt;') && !h.includes('<script>') && !h.includes('{{{') && h.includes('NEW10'), 'mail html')
    ok((await adm('/admin/mail/test', { ...M, email: 'me@audit.test' })).c === 200 && mock.emails.length === 1, 'test mail')
    const link = new URL(/<([^>]+)>/.exec(mock.emails[0].headers['List-Unsubscribe'])[1]), bye = link.pathname + link.search
    const two = await Promise.all([adm('/admin/mail/send', { ...M, to: 'all', expect: N }), adm('/admin/mail/send', { ...M, to: 'all', expect: N })]); ok(two.filter((r) => r.c === 200).length === 1, 'a double tap sends twice')
    for (let i = 0; i < 60 && (await call('/admin/mail', { head: { 'x-admin-key': KEY } })).j?.busy; i++) await wait(200)
    ok(mock.broadcasts.length === 1 && mock.seg.size === N && !mock.seg.has('stranger@x.lk') && mock.broadcasts[0].html.includes('{{{RESEND_UNSUBSCRIBE_URL}}}'), 'broadcast ' + JSON.stringify([...mock.seg]))
    ok((await adm('/admin/mail/send', { ...M, to: 'all', expect: N })).c === 409, 'the same email again')
    // leaving: only the button, only the own address
    const get = (u, m = 'GET') => fetch(B + u, { method: m }); await get(bye); ok((await call('/admin/mail', { head: { 'x-admin-key': KEY } })).j.left === 0, 'opening the page already unsubscribes')
    ok((await get(bye.replace('me%40', 'a%40'), 'POST')).status === 400 && (await get('/mail/leave?e=a@audit.test&k=', 'POST')).status === 400, 'somebody else is unsubscribed')
    ok((await get(bye, 'POST')).status === 200 && (await adm('/admin/mail/send', { ...M, to: 'one', email: 'me@audit.test' })).c === 409, 'unsubscribe does not work')
    for (const u of ['/mail/img/../accounts.json', '/mail/img/%2e%2e%2faccounts.json', '/mail/x']) ok((await get(u)).status === 404, 'mail file ' + u) }
  // the live agent: in line while offline, one at a time, and nobody but the admin moves it (no AI key here: the fixed texts answer)
  { const wait = () => new Promise((k) => setTimeout(k, 150)), D2 = 'android-audit-phone-000b'; await wait()
    const see = async (t, d, i) => (await call('/api/support/thread?id=' + i, { token: t, dev: d })).j?.thread, a1 = await see(TA, D, id)
    ok(a1?.queue?.n === 1 && a1.queue.here === false && !a1.live, 'A is not first in line ' + JSON.stringify(a1?.queue))
    ok(!('email' in a1) && !('about' in a1) && !('device' in a1), 'the app is told too much of a chat')
    const h2 = await call('/api/support/new', { token: TB, dev: D2, body: { type: 'help', text: 'mata admin kenek ona' } }), id2 = h2.j?.thread?.id; await wait()
    ok((await see(TB, D2, id2))?.queue?.n === 2, 'B is not second in line')
    const st = await adm('/admin/support/agent', { on: true }); ok(st.j?.agent?.live?.[0]?.id === id && st.j.agent.line.length === 1 && st.j.agent.live[0].email === 'a@audit.test', 'going online does not take the first one')
    ok((await see(TA, D, id))?.live === true && (await see(TB, D2, id2))?.queue?.n === 1 && (await see(TB, D2, id2)).queue.here === true, 'the line did not move')
    ok((await adm('/admin/support/take', { id: id2 })).c === 409 && (await adm('/admin/support/reply', { id: id2, text: 'x' })).c === 409, 'two chats at the same time')
    ok((await adm('/admin/support/reply', { id, text: 'Hello from the team' })).c === 200, 'agent reply')
    const cl = await adm('/admin/support/close', { id }); ok(cl.j?.agent?.live?.length === 0 && cl.j.agent.line[0]?.id === id2, 'closing takes the next one by itself')
    const h3 = await call('/api/support/new', { token: TO, dev: 'android-audit-phone-000c', body: { type: 'help', text: 'agent please' } }); await wait()
    ok((await see(TO, 'android-audit-phone-000c', h3.j?.thread?.id))?.queue?.n === 2, 'somebody went past the line')
    ok((await adm('/admin/support/take', {})).j?.agent?.live?.[0]?.id === id2, 'next one'); await adm('/admin/support/close', { id: id2 }); await adm('/admin/support/take', {}); await adm('/admin/support/close', { id: h3.j?.thread?.id })
    const h4 = await call('/api/support/new', { token: TB, dev: D2, body: { type: 'help', text: 'hello' } }); await wait(); ok((await see(TB, D2, h4.j?.thread?.id))?.live === true, 'a free agent does not get the chat'); await adm('/admin/support/close', { id: h4.j?.thread?.id })
    const le = await adm('/admin/support/learned', { q: 'my number is 0771234567 a@b.lk', a: 'Pay to 1234567890 ref REF12345678 now' }); ok(le.c === 200 && !/077|a@b|1234567|REF1/.test(le.t.replace(/"at":\d+/g, '')), 'the AI learns private things ' + le.t.slice(0, 200))
    ok((await adm('/admin/support/agent', { on: false })).j?.agent?.on === false, 'offline') }
  // what the AI may never write, whatever it was talked into
  { const { closing } = await import('./support-ai.js'), u = (text) => ({ from: 'user', text }), ai = (text) => ({ from: 'admin', text, ai: true }), h = [u('bot eka wada na'), ai('1. Ayeth link karanna.')]
    const c1 = closing([...h, u('ok machan')], '', 'en'); ok(c1?.next === 'asked' && /close/.test(c1.reply) && /Oyage|Dan/.test(c1.reply), 'an ok is asked if the chat can be closed')
    ok(closing([...h, ai(c1?.reply), u('ow')], 'asked')?.done === true, 'a yes closes it'); const c2 = closing([...h, ai('?'), u('epa')], 'asked'); ok(c2?.next === 'stays' && !c2.done && /inn|sitinnam/.test(c2.reply), 'a no keeps it open')
    for (const [m, c] of [[[...h, u('ok')], 'stays'], [[u('hi'), ai('Mokada wenne?'), u('ok')], ''], [[...h, u('ok but video eka na')], ''], [[u('x'), { from: 'admin', text: 'team' }, u('ok')], '']]) ok(closing(m, c) === null, 'asked at a wrong time') }
  { const { leak } = await import('./support-ai.js'), known = 'number ending in 4567\nWallet balance: Rs. 1,550.5\nMONTHLY: Rs. 500\nexample 94711234567\nI wrote from 0779998887 me@x.lk'
    for (const [t, w] of [['Eyage number eka 0712223334', 'number'], ['+94 71 222 3334 kiyanne eyage', 'number'], ['Email: other@gmail.com', 'email'], ['Wallet eke Rs. 9,999 thiyenawa', 'amount'], ['ඒකේ රු. 750 තියෙනවා', 'amount'],
      ['Rs. 1550.50 thiyenawa', ''], ['MONTHLY eka Rs. 500', ''], ['94711234567 wage', ''], ['me@x.lk ekata', ''], ['0779998887', ''], ['Dec 31 1:59 am, dawas 6i paya 23i', '']]) ok(leak(t, known) === w, 'leak check: ' + t) }
  // without a login the Help chat is limited
  let stop = 0; for (let i = 0; i < 20; i++) if ((await call('/api/support/new', { dev: 'android-flood-' + i, body: { type: 'help', text: 'x' }, fresh: false })).c === 429) stop++
  ok(stop >= 4, 'flood of help chats is not stopped')
  makeBot()   // after the start: the server clears folders of bots that were never linked
  { const x = await call('/api/chats', { token: TA, dev: 'android-audit-phone-000a', body: { number: NA, token: KA } }); ok(x.c === 403 && /need_pro|tool_off/.test(x.j?.error), 'the test bot of A is not known: ' + x.c + x.t.slice(0, 80)) }
  // a changed app: B has A's phone id and A's bot key, and calls every tool directly
  for (const r of routes.filter((x) => /^\/api\/(chat|media|photos|profile|status|settings|bulk|spy|stego|boom|prank|schedule|calls|viewonce|deleted|logout|report|blocked|videocall|presence|meme|hide-online)/.test(x))) {
    for (const t of [TB, '']) { const x = await call(r, { token: t, dev: 'android-audit-phone-000a', body: { number: NA, token: KA, jid: 'x@s.whatsapp.net', id: 'x', text: 'x', acc: accOf('a@audit.test') } }); ok(x.c >= 400 && !x.t.includes(KA) && !/need_pro|tool_off|not_running/.test(x.j?.error), `${r} works with a stolen bot key: ${x.c} ${x.j?.error}`) }
  }
  // A himself without a plan: a changed app does not open the paid tools
  for (const r of ['/api/bulk', '/api/spy/lock', '/api/stego/hide', '/api/boom', '/api/prank', '/api/schedule', '/api/videocall', '/api/voice/try', '/api/chatvideo', '/api/soundsticker']) { const x = await call(r, { token: TA, dev: 'android-audit-phone-000a', body: { number: NA, token: KA, pro: true, tier: 'pro', plan: 'pro' } }); ok(x.c === 403 && /need_pro|tool_off/.test(x.j?.error), `${r} opens without a plan: ${x.c} ${x.j?.error}`) }
  // Zen Chat: closed until it is opened; then two people, and nothing of the account is told to the other one
  const zen = (t, u, body) => call('/api/zen/' + u, { token: t, dev: 'android-zen-' + (t === TA ? 'a' : 'b') + '-0001', body })
  ok((await zen(TA, 'me', {})).j?.error === 'zen_off', 'Zen Chat is open before it was switched on')
  ok((await adm('/admin/zen', { on: true })).c === 200, 'Zen Chat cannot be opened')
  for (const [t, n] of [[TA, 'audit_a'], [TB, 'audit_b']]) { const x = await zen(t, 'join', { name: n, adult: true }); ok(x.c === 200, 'zen join ' + x.t.slice(0, 90)) }
  { const s = await zen(TA, 'send', { with: 'all', text: 'hello zen', from: 'x', me: false }), l = await zen(TB, 'chat', { with: 'all' }); ok(s.c === 200 && l.j?.msgs?.length === 1, 'zen room ' + s.c + l.c)
    ok(!/audit\.test|acc-|android-zen/.test(l.t), 'Zen Chat tells an email or an account id')
    const idA = l.j.msgs[0].from; ok((await zen(TB, 'report', { user: idA, mid: l.j.msgs[0].id, why: 'spam' })).c === 200, 'zen report'); ok((await call('/admin/zen', { head: { 'x-admin-key': KEY } })).j?.reports?.[0]?.who?.email === 'a@audit.test', 'zen report is not in Shamar')
    ok((await zen(TB, 'delete', { with: 'all', mid: l.j.msgs[0].id })).c === 404, 'B deletes what A wrote') }
  // follow, private accounts, status and the notification key
  { const me = async (t) => (await zen(t, 'me', {})).j?.me?.id, A = await me(TA), B = await me(TB); ok(A && B, 'zen ids')
    ok((await zen(TA, 'settings', { priv: true })).j?.priv === true, 'zen private')
    const st = await zen(TA, 'status/add', { text: 'only for followers' }); ok(st.c === 200, 'zen status ' + st.c + st.t.slice(0, 80))
    const sid = (await call('/api/zen/status', { token: TA, dev: 'android-zen-a-0001' })).j?.mine?.items?.[0]?.id; ok(!!sid, 'zen my status')
    const seen = await call('/api/zen/status', { token: TB, dev: 'android-zen-b-0001' }); ok(seen.c === 200 && !seen.t.includes('only for followers'), 'a private status is seen by a stranger')
    ok((await zen(TB, 'status/view', { sid })).c !== 200, 'a stranger can view a private status')
    ok((await zen(TB, 'status/delete', { sid })).c !== 200 && (await zen(TB, 'status/viewers?sid=' + sid)).c !== 200, 'B handles the status of A')
    ok((await zen(TB, 'follows?u=' + A + '&kind=followers')).c === 403, 'followers of a private account are listed')
    ok((await zen(TB, 'follow', { user: A, on: true })).c === 200, 'zen follow request')
    ok((await zen(TB, 'answer', { user: A, ok: true })).c !== undefined && !(await call('/api/zen/status', { token: TB, dev: 'android-zen-b-0001' })).t.includes('only for followers'), 'B accepts the own request')
    ok((await zen(TA, 'answer', { user: B, ok: true })).c === 200 && (await call('/api/zen/status', { token: TB, dev: 'android-zen-b-0001' })).t.includes('only for followers'), 'a follower does not see the status')
    const list = await call('/api/zen/list', { token: TB, dev: 'android-zen-b-0001' }); ok(list.c === 200 && !/audit\.test|acc-|android-zen/.test(list.t), 'the Zen list tells an email or an account id')
    ok((await zen(TB, 'mute', { user: A, hours: 8 })).c === 200 && (await call('/api/zen/profile?u=' + A, { token: TB, dev: 'android-zen-b-0001' })).j?.user?.mute === true, 'zen mute')
    ok(!(await call('/api/zen/profile?u=' + B, { token: TA, dev: 'android-zen-a-0001' })).t.includes('mute'), 'A is told about the mute')
    ok((await zen(TB, 'mute', { user: A, on: false })).c === 200 && !(await call('/api/zen/profile?u=' + A, { token: TB, dev: 'android-zen-b-0001' })).j?.user?.mute, 'zen unmute')
    for (const w of ['__proto__', 'constructor', '', null]) ok((await zen(TB, 'mute', { user: w })).c === 404, 'mute of nobody ' + w)
    for (const x of ['', '/reply', '/read', '/face?u=' + A, '/file?id=x']) ok((await call('/api/zenpush' + x, { fresh: false, body: { key: 'x'.repeat(64), with: A, text: 'x' } })).c >= 400, 'zenpush opens without its key ' + x)
    ok((await call('/u/' + '0'.repeat(16))).c === 404 || (await call('/u/' + '0'.repeat(16))).c === 200, 'profile page')
    ok((await call('/admin/zen', { token: TB, body: { on: true } })).c >= 400, 'admin Zen without the key') }
  // Zane Music: open by itself, and only its private half (no public room, no status, no open words)
  { const da = 'android-zen-a-0001', dbb = 'android-zen-b-0001', fr = (t, u, body) => call('/api/friends/' + u, { token: t, dev: t === TA ? da : dbb, body }), mu = (t, u, body) => call('/api/music/' + u, { token: t, dev: t === TA ? da : t === TB ? dbb : 'android-zen-o-0001', body })
    const A = (await fr(TA, 'me', {})).j?.me?.id, B = (await fr(TB, 'me', {})).j?.me?.id; ok(A && B, 'friends me')
    ok((await call('/api/music/open')).c === 401 && (await mu(TA, 'open')).j?.open === true && (await call('/api/music/board', { dev: 'android-zen-n-0001' })).c === 401 && (await call('/api/friends/list', { dev: 'android-zen-n-0001' })).c === 401, 'music without a login')
    ok((await fr(TA, 'chat', { with: 'all' })).c === 404 && (await fr(TA, 'send', { with: 'all', box: 'A'.repeat(80) })).c === 404 && (await fr(TA, 'status/add', { text: 'x' })).c === 404, 'the public room is in Zane Music')
    ok((await fr(TA, 'send', { with: B, text: 'open words' })).j?.error === 'not_locked', 'open words are taken')
    for (const b of ['x', 5, null, '<script>'.repeat(20), 'A'.repeat(13_000)]) ok((await fr(TA, 'send', { with: B, box: b })).c === 400, 'odd box ' + String(b).slice(0, 10))
    ok((await fr(TA, 'key', { pub: 'nokey' })).c === 400 && (await fr(TA, 'key', { pub: Buffer.alloc(32, 7).toString('base64') })).c === 200, 'key')
    ok((await fr(TB, 'profile?u=' + A)).j?.user?.pub === Buffer.alloc(32, 7).toString('base64'), 'B does not get the key of A')
    const x = await fr(TA, 'send', { with: B, box: 'Qk9Y'.repeat(30), file: Buffer.alloc(500, 3).toString('base64') }); ok(x.c === 200 && x.j.msg.k === 'box' && x.j.msg.file, 'locked message ' + x.t.slice(0, 90))
    ok((await fr(TB, 'chat?with=' + A)).j?.msgs?.at(-1)?.box === 'Qk9Y'.repeat(30), 'B does not get the locked message')
    ok((await fr(TB, 'file?with=' + A + '&mid=' + x.j.msg.id)).c === 200 && (await call('/api/friends/file?with=' + A + '&mid=' + x.j.msg.id, { token: TO, dev: 'android-zen-o-0001' })).c >= 400, 'locked file')
    ok((await fr(TB, 'report', { user: A, mid: x.j.msg.id, why: 'hate', said: 'what A wrote' })).c === 200, 'report of a locked message')
    { const r = (await call('/admin/zen', { head: { 'x-admin-key': KEY } })).j?.reports?.find((v) => v.msg?.said); ok(r?.msg?.text === 'what A wrote' && r.where === 'private', 'the report does not reach Shamar') }
    // the time of listening is checked with the clock of the server
    const song = (i) => ({ id: ('audit' + i).padEnd(11, 'x'), title: 'Adare ' + i, artist: 'Bathiya', ms: 200000, thumb: 'https://evil.test/x.jpg' })
    const h1 = await mu(TA, 'heard', { items: Array.from({ length: 100 }, (_, i) => ({ song: song(i), ms: 9e9 })), now: song(1), playing: true }); ok(h1.c === 200 && h1.j.took <= 600_000, 'more time than possible: ' + h1.t)
    const h2 = await mu(TA, 'heard', { items: [{ song: song(3), ms: 9e9 }, { song: song(4), ms: 9e9 }] }); ok(h2.j.took <= 60_000, 'the same time twice: ' + h2.t)
    for (const it of [[null], [{}], [{ song: { id: '../x' }, ms: 1e6 }], 'x', [{ song: song(1), ms: 'NaN' }], [{ song: song(1), ms: -5 }]]) ok((await mu(TB, 'heard', { items: it })).j?.took === 0, 'odd items ' + JSON.stringify(it).slice(0, 40))
    const bo = await mu(TB, 'board?cat=si'); ok(bo.j?.top?.[0]?.user?.name === 'audit_a' && bo.j.top[0].rank === 1 && !/audit\.test|acc-|android-zen/.test(bo.t), 'board ' + bo.t.slice(0, 200))
    ok((await mu(TA, 'see', { board: false })).j?.see?.board === false && (await mu(TB, 'board')).j?.top?.length === 0, 'hidden people are on the board'); await mu(TA, 'see', { board: true })
    // what A listens to: only for somebody A follows, never for a stranger
    await mu(TA, 'heard', { items: [], now: song(1), playing: true })
    ok((await mu(TB, 'person?u=' + A)).j?.song === null, 'a stranger sees the song of A'); await fr(TA, 'follow', { user: B, on: true })
    if ((await fr(TA, 'profile?u=' + B)).j?.requested) await fr(TB, 'answer', { user: A, ok: true })
    const pe = await mu(TB, 'person?u=' + A); ok(pe.j?.song?.title === 'Adare 1' && pe.j.song.thumb === '', 'song of a friend ' + pe.t.slice(0, 120))
    ok((await mu(TB, 'friends')).j?.friends?.some((f) => f.id === A && f.song), 'friends list')
    // Jam: a stranger cannot come in, only the host leads
    const j = (await mu(TA, 'jam/start', { songs: [song(1), song(2)], open: false })).j?.jam; ok(j?.queue?.length === 2 && j.mine, 'jam start')
    ok((await mu(TB, 'jam/join', { jam: j.id })).c === 404 && (await mu(TB, 'jam?jam=' + j.id)).c === 404 && (await mu(TB, 'jam/act', { jam: j.id, act: 'end' })).c === 404, 'a closed Jam is open')
    ok((await mu(TB, 'jam/join', { code: j.code })).c === 200, 'jam code'); ok((await mu(TB, 'jam/act', { jam: j.id, act: 'pause' })).c === 403 && (await mu(TB, 'jam/act', { jam: j.id, act: 'kick', user: A })).c === 403 && (await mu(TB, 'jam/act', { jam: j.id, act: 'end' })).c === 403, 'a guest leads the Jam')
    ok((await mu(TB, 'jam/act', { jam: j.id, act: 'add', songs: [song(3)] })).j?.jam?.queue?.length === 3 && (await mu(TB, 'jam/act', { jam: j.id, act: 'done', qid: j.queue[0].qid })).j?.jam?.index === 0, 'jam add / a song is ended early')
    { const w = mu(TB, 'jam?jam=' + j.id + '&v=' + (await mu(TB, 'jam?jam=' + j.id)).j.jam.v + '&wait=10'), t0 = Date.now(); await new Promise((k) => setTimeout(k, 300)); await mu(TA, 'jam/act', { jam: j.id, act: 'pause' }); ok((await w).j?.jam?.playing === false && Date.now() - t0 < 5000, 'jam does not wake up') }
    ok((await mu(TA, 'jam/act', { jam: j.id, act: 'kick', user: B })).c === 200 && (await mu(TB, 'jam/join', { code: j.code })).c === 404, 'somebody put out comes back')
    ok((await mu(TA, 'jam/act', { jam: j.id, act: 'end' })).c === 200 && (await mu(TA, 'jam?jam=' + j.id)).c === 404, 'jam end')
    for (const a of ['__proto__', null, 'x']) ok((await mu(TA, 'jam/act', { jam: a, act: 'say', text: 'x' })).c === 404 && (await mu(TA, 'board?cat=' + a)).c === 200, 'odd jam ' + a)
    // Shamar
    ok((await call('/admin/music', { token: TA, body: { mode: 'off' } })).c === 401 && (await call('/admin/music', { token: TA })).c === 401, 'admin music without the key')
    const st = await adm('/admin/music', { email: 'a@audit.test', off: true }); ok(st.j?.users >= 2 && st.j.today >= 2 && st.j.top.length === 0 && (await mu(TB, 'board')).j.top.length === 0, 'out of the board'); await adm('/admin/music', { email: 'a@audit.test', off: false })
    ok((await adm('/admin/music', { mode: 'off' })).c === 200 && (await mu(TA, 'open')).j?.open === false && (await mu(TA, 'board')).c === 403 && (await fr(TA, 'list')).c === 403, 'music off'); await adm('/admin/music', { mode: 'on' }) }
  ok((await adm('/admin/zen', { on: false })).c === 200 && (await zen(TA, 'chat', { with: 'all' })).c === 403, 'Zen Chat cannot be closed')
  // money: many buys in the same moment, own prices, minus days
  const W = (body) => call('/api/wallet/buy', { token: TA, dev: 'android-audit-phone-000a', body })
  const dp = await adm('/admin/offers', { offers: [{ name: 'Audit', days: 30, price: 'Rs. 300', tier: 'pro' }] }); ok(dp.c === 200, 'offers ' + dp.c)
  const g = await adm('/admin/wallet/adjust', { device: accOf('a@audit.test'), amount: 1000 }); ok(g.c === 200, 'wallet adjust ' + g.c + g.t.slice(0, 80))
  // own prices and days are refused, and take nothing
  for (const x of [{ price: 1 }, { days: 9999 }, { days: 1 }, { days: 29 }, { days: 30.5 }, { days: -30 }, { days: 31, price: 300 }, { days: '1e9' }]) { const y = await W({ offer: 0, ...x }); ok(y.c === 400, 'own price or days ' + JSON.stringify(x) + ' ' + y.c) }
  ok((await W({ what: 'pro', days: 7, price: 7 })).c === 400, 'Pro is still sold by the day')
  const many = await Promise.all(Array.from({ length: 12 }, () => W({ offer: 0, amount: 1, days: 30, price: 300 }))); const paid = many.filter((x) => x.c === 200)
  const left = (await call('/api/wallet', { token: TA, dev: 'android-audit-phone-000a', body: {} })).j?.balance
  ok(paid.length === 3 && left === 100, `12 buys at once with 1000: ${paid.length} went through, ${left} left`)
  // the voice changer comes with Pro: A (Pro now) opens it once it is switched on, it is not sold alone, B still gets nothing
  ok((await W({ what: 'voice', days: 1, price: 0 })).c === 400 && (await W({ what: 'voice', days: 5, price: 50 })).c === 400, 'the voice changer is sold alone')
  const voice = (t) => call('/api/voice/try', { token: t, dev: 'android-audit-phone-000a', method: 'POST', body: { number: NA, token: KA, voice: 'x', audio: '' } })
  { const x = await voice(TA); ok(x.j?.error === 'tool_off', 'voice changer is not off at the start: ' + x.c + x.j?.error) }
  const offNow = (await call('/admin/tools', { head: { 'x-admin-key': KEY } })).j?.off || []
  ok((await adm('/admin/tools', { off: offNow.filter((k) => k !== 'voice') })).c === 200, 'voice changer cannot be switched on')
  { const x = await voice(TA); ok(!/need_pro|tool_off|bad_token/.test(x.j?.error), 'Pro does not open the voice changer: ' + x.c + x.j?.error) }
  { const x = await voice(TB); ok(x.c === 401, 'B opens the voice changer of A: ' + x.c) }
  for (const x of [{ offer: -1 }, { offer: 0, promo: 'AUDIT20', percent: 100 }, { what: 'pro', days: -5, price: -100 }, { what: 'pro', days: 1, price: 0 }, { what: '__proto__', days: 1 }]) { const y = await W(x); ok(y.c >= 400, 'strange buy ' + JSON.stringify(x) + ' ' + y.c) }
  const gifts = await Promise.all(Array.from({ length: 8 }, () => call('/api/gift/claim', { token: TA, dev: 'android-audit-phone-000a', body: {} }))); ok(gifts.filter((x) => x.c === 200 && !x.j?.again && !x.j?.already).length <= 1, 'gift taken more than once: ' + gifts.map((x) => x.c))
  // broken addresses, a huge body, a header flood, poisoned objects, paths out of the folder
  const net = await import('node:net')
  const raw = (txt) => new Promise((k) => { const c = net.connect(PORT, '127.0.0.1', () => c.write(txt)); let o = ''; c.on('data', (d) => { o += d }); c.on('close', () => k(o)); c.on('error', () => k(o)); setTimeout(() => { c.destroy(); k(o) }, 2500) })
  for (const u of ['//', '/%', '/%2e%2e/%2e%2e/etc/passwd', '/../../accounts.json', '/i/%00', '/l/../../x', '/get/..%2f..%2faccounts.json', '/api/platforms/logo?k=../../accounts.json', '/api/logo?f=../accounts.json', 'http://evil.test/admin/me', '*']) {
    const o = await raw(`GET ${u} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n`); ok(!/passHash|root:x:|"tokens"/.test(o), 'file from outside the folder: ' + u)
  }
  await raw('POST /api/wallet HTTP/1.1\r\nHost: x\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\nGET /admin/me HTTP/1.1\r\nHost: x\r\n\r\n')
  await call('/api/wallet', { token: TA, body: '{"a":"' + 'x'.repeat(6_000_000) + '"}' }).catch(() => {})
  await call('/api/wallet', { token: TA, body: '['.repeat(9000) }).catch(() => {})
  await call('/api/support/new', { token: TA, dev: D, body: '{"__proto__":{"admin":true,"acc":"x"},"constructor":{"prototype":{"admin":true}},"type":"help","text":"x"}' })
  ok((await call('/admin/me', {})).c === 401, 'poisoned object opened the admin side')
  // login: made-up polls, codes tried by force
  for (const x of ['', 'a'.repeat(64), { a: 1 }, null]) ok((await call('/api/account/login/wait', { body: { poll: x } })).c !== 200, 'made-up log in poll')
  let blocked = 0; for (let i = 0; i < 14; i++) if ((await call('/api/account/login/start', { body: { email: 'a@audit.test', password: 'p' + i }, fresh: false })).c === 429) blocked++
  ok(blocked >= 5, 'passwords can be tried without a limit')
  // 600 requests in one moment: the server goes on
  const t0 = Date.now(); await Promise.all(Array.from({ length: 600 }, () => call('/api/platforms').catch(() => null))); ok(Date.now() - t0 < 20000, 'slow under load'); console.log('600 requests in ' + (Date.now() - t0) + ' ms')
  // a reported problem goes to the email set in Shamar; the app is never told that address
  ok((await adm('/admin/links', { links: [{ url: 'team@audit.test', on: true }, { url: 'https://example.com', on: true }] })).c === 200, 'links are not saved')
  const seen = await call('/api/links'); ok(seen.j?.links?.length === 1 && !seen.t.includes('team@'), 'the report email is told to the app: ' + seen.t.slice(0, 120))
  mock.reports = []
  const rp = await call('/api/support/new', { token: TA, dev: 'android-audit-phone-000a', body: { type: 'report', subject: 'App problem', text: 'Song <b>stops</b>', info: 'Zonara 1' } }); await new Promise((k) => setTimeout(k, 600))
  const m = mock.reports[0]; ok(rp.c === 200 && mock.reports.length === 1 && m?.to?.[0]?.email === 'team@audit.test' && m.replyTo?.email === 'a@audit.test' && m.subject.includes('App problem') && m.htmlContent.includes('&lt;b&gt;stops'), 'report email: ' + JSON.stringify(mock.reports).slice(0, 300))
  await call('/api/support/new', { token: TA, dev: 'android-audit-phone-000a', body: { type: 'help', text: 'hello' } }); await new Promise((k) => setTimeout(k, 300)); ok(mock.reports.length === 1, 'a help chat was emailed')
  // who is in the app now: only the person's own login says it, and leaving takes it away
  { const row = async (e) => (await call('/admin/account/list?q=' + e, { head: { 'x-admin-key': KEY } })).j.accounts.find((a) => a.email === e)
    ok((await call('/api/here', { token: TA, dev: 'android-audit-phone-000a', body: {} })).c === 200 && (await row('a@audit.test')).now >= 1, 'in the app is not seen')
    ok((await call('/admin/account/list?now=1', { head: { 'x-admin-key': KEY } })).j.accounts.some((a) => a.email === 'a@audit.test') && (await call('/admin/bots', { head: { 'x-admin-key': KEY } })).j.totals.here >= 1, 'not in the list of now')
    await call('/api/here', { token: TA, dev: 'android-audit-phone-000a', body: { off: true, acc: 'x' } }); await call('/api/wallet', { token: TA, dev: 'android-audit-phone-000a' })
    ok((await row('a@audit.test')).now === 0 && !(await call('/admin/account/list?now=1', { head: { 'x-admin-key': KEY } })).j.accounts.some((a) => a.email === 'a@audit.test'), 'left the app, still seen')
    ok((await call('/api/here', { body: {} })).c === 401, 'in the app without a login') }
  // a gift for everybody: at its time only, once per account and phone
  { const t = Date.now(), D9 = 'android-audit-phone-000a', st = async (k, d) => (await call('/api/drop/status', { token: k, dev: d })).j, take = (k, d, id) => call('/api/drop/claim', { token: k, dev: d, body: { gift: id } })
    ok((await adm('/admin/drops', { title: 'x', days: 0, from: t, to: t + 9e6 })).c === 400 && (await adm('/admin/drops', { title: 'x', days: 2, from: t, to: t })).c === 400, 'odd gift')
    const mk = await adm('/admin/drops', { title: 'Happy New Year', text: 'Thank you', days: 2, from: t + 3600e3, to: t + 7200e3, what: 'all', look: 'newyear', push: false }), id = mk.j?.drops?.[0]?.id
    let s1 = await st(TA, D9); ok(s1.drop === null && s1.next === t + 3600e3 && (await take(TA, D9, id)).c === 409, 'gift before its time')
    await adm('/admin/drops', { id, title: 'Happy New Year', text: 'Thank you', days: 2, from: t - 1000, to: t + 7200e3, what: 'all', look: 'newyear', push: false }); s1 = await st(TA, D9)
    ok(s1.drop?.title === 'Happy New Year' && !('got' in s1.drop) && !('claimed' in s1.drop), 'gift is not shown')
    const all = await Promise.all([1, 2, 3].map(() => take(TA, D9, id))); ok(all.filter((x) => x.c === 200).length === 1 && all.find((x) => x.c === 200).j.plan.type === 'paid', 'gift claimed ' + all.map((x) => x.c))
    ok((await st(TA, 'android-audit-phone-00zz')).drop === null && (await take(TB, D9, id)).c === 409 && (await call('/api/drop/claim', { body: { gift: id } })).c === 401, 'gift twice')
    ok((await take(TB, 'android-audit-phone-000b', id)).c === 200 && (await adm('/admin/drops', { remove: 'x' })).j.drops[0].claimed === 2, 'gift of B')
    ok((await adm('/admin/drops', { remove: id })).j.drops.length === 0, 'gift is not deleted') }
  // the question to everybody: one vote each, the numbers are for Shamar only
  { const D9 = 'android-audit-phone-000a', DB = 'android-audit-phone-000b', ask = async (k, d) => (await call('/api/poll', { token: k, dev: d })).j, vote = (k, d, b) => call('/api/poll/vote', { token: k, dev: d, body: b })
    ok((await adm('/admin/poll', { q: 'x', options: ['one'], days: 3 })).c === 400 && (await call('/admin/poll')).c >= 401, 'odd poll')
    const mk = await adm('/admin/poll', { q: 'Next?', options: ['V2Ray', 'Music'], days: 3, other: true }), id = mk.j?.polls?.[0]?.id, s1 = await ask(TA, D9)
    ok(s1.poll?.id.split('~')[0] === id && s1.poll.options.length === 2 && !/votes|"n"/.test(JSON.stringify(s1)), 'poll is not shown ' + JSON.stringify(s1))
    ok((await call('/api/poll')).j.poll == null && (await call('/api/poll/vote', { body: { poll: id, k: 'o0' } })).c === 401, 'poll without a login')
    ok((await vote(TA, D9, { poll: id, k: 'zz' })).c === 400 && (await vote(TA, D9, { poll: id, k: { a: 1 } })).c === 400 && (await vote(TA, D9, { poll: id, k: 'other', text: '' })).c === 400, 'odd vote')
    const all = await Promise.all([1, 2, 3].map(() => vote(TA, D9, { poll: id, k: 'o0' }))); ok(all.every((x) => x.c === 200) && (await ask(TA, D9)).poll === null, 'vote')
    ok((await vote(TB, DB, { poll: id, k: 'other', text: 'Bigger text' })).c === 200, 'own idea')
    const p = (await adm('/admin/poll', { stop: id })).j.polls[0]; ok(p.votes === 2 && p.options[0].n === 1 && p.ideas[0]?.text === 'Bigger text' && !p.live && !/@audit/.test(JSON.stringify(p)), 'numbers ' + JSON.stringify(p))
    ok((await adm('/admin/poll', { remove: id })).j.polls.every((x) => x.id !== id), 'poll is not deleted') }
  // the photo of a notification can be opened by everybody, but no other picture
  { const png = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47]), crypto.randomBytes(2_600_000)]).toString('base64'), n0 = await adm('/admin/notify', { title: 'Hi', body: 'There', image: png }), nm = n0.j?.last?.img || ''
    ok(n0.c === 200 && nm.startsWith('notice-') && (await fetch(`${B}/api/notice/img?name=${nm}`)).status === 200, 'photo of a notification ' + n0.c)
    { const ask = async () => (await call('/api/note')).j?.note, a0 = await ask(); ok(a0 === null, 'a short notification covers the page ' + JSON.stringify(a0))
      const f = await adm('/admin/notify', { title: ' New! ', body: 'Words', image: png, full: true, act: 'link', url: 'https://zanebot.online', btn: 'See  it' }), x = await ask()
      ok(f.c === 200 && x?.title === 'New!' && x.text === 'Words' && x.act === 'link' && x.url === 'https://zanebot.online' && x.btn === 'See it' && /^notice-/.test(x.img), 'a full message ' + JSON.stringify(x))
      await adm('/admin/notify', { title: 'B', body: 'b', full: true, act: 'link', url: 'javascript:alert(1)' }); const y = await ask(); ok(y.id !== x.id && y.act === '' && y.url === '' && y.img === '', 'an odd link ' + JSON.stringify(y))
      ok((await call('/admin/notify', { body: { title: 'x', body: 'x', full: true } })).c >= 401 && (await ask()).id === y.id, 'sent by a stranger'); await adm('/admin/notify', { stop: true }); ok((await ask()) === null, 'taken back') }
    const up = path.dirname(findFile(R, nm)); fs.writeFileSync(path.join(up, 'slip-secret.jpg'), 'x'.repeat(200)); fs.writeFileSync(path.join(up, 'sup-secret.jpg'), 'x'.repeat(200))
    for (const x of ['slip-secret.jpg', 'sup-secret.jpg', '../accounts.json', 'notice-/../slip-secret.jpg', '']) ok((await fetch(`${B}/api/notice/img?name=${encodeURIComponent(x)}`)).status === 404, 'open to strangers: ' + x) }
  // big files: only from people who are logged in, only so many at the same time, and nothing that keeps the server busy
  { const big = 'x'.repeat(3_000_000), t0 = Date.now()
    for (const r of ['/api/soundsticker', '/api/chatvideo', '/api/videocall', '/api/videocall/file', '/api/chat/send-media', '/api/pay/submit', '/api/friends/send', '/api/tgu/media']) {
      const a = await call(r, { body: { media: big, number: NA, token: 'x' }, head: { 'x-number': NA, 'x-token': 'x' } }).catch(() => ({ c: 0 })); ok([0, 401, 403].includes(a.c), 'a big file from nobody ' + r + ' ' + a.c) }
    const many = await Promise.all(Array.from({ length: 30 }, () => call('/api/friends/send', { token: TO, dev: 'android-audit-phone-000o', body: { with: 'all', text: big }, fresh: false }).catch(() => ({ c: 0 })))); ok(many.every((x) => x.c < 500), 'many big files ' + many.map((x) => x.c))
    const tangle = await call('/api/friends/send', { token: TA, dev: D, body: '{"a":' + '['.repeat(2_000_000) }).catch(() => ({ c: 0 })), lists = await call('/api/friends/send', { token: TA, dev: D, body: '{"a":[' + '[],'.repeat(900_000) + '[]]}' }).catch(() => ({ c: 0 }))
    ok(tangle.c < 500 && lists.c < 500 && Date.now() - t0 < 40_000, 'lists inside lists ' + tangle.c + ' ' + lists.c)
    ok((await call('/api/platforms')).c === 200, 'the server died of big files')
    const si = 'මල'.repeat(30_000), L = await call('/api/support/new', { token: TO, dev: 'android-audit-phone-000o', body: { type: 'report', subject: 'Other', text: si } }); ok(L.c === 200 && !L.t.includes('\uFFFD'), 'Sinhala letters broke on the way ' + L.c)
    const pic = Buffer.concat([Buffer.from('ffd8ffe0', 'hex'), Buffer.alloc(400, 7)]).toString('base64'), S9 = (await call('/api/support/new', { token: TO, dev: 'android-audit-phone-000o', body: { type: 'help', text: 'photos' } })).j?.thread?.id
    let full = 0, sent = 0; for (let i = 0; i < 22; i++) { const x = await call('/api/support/send', { token: TO, dev: 'android-audit-phone-000o', body: { id: S9, text: 'p', image: pic } }); if (x.c === 429) full++; else if (x.c === 200) sent++ }
    ok(sent >= 10 && sent <= 15 && full >= 7, 'photos in the help chat ' + sent + ' ' + full)
    if (process.platform !== 'win32') ok(((fs.statSync(path.join(R, 'support.json')).mode) & 0o077) === 0, 'the files are open to other users of the machine') }
  // 7. wrong admin keys are stopped
  let lock = 0; for (let i = 0; i < 9; i++) if ((await call('/admin/me', { head: { 'x-admin-key': 'no' + i }, fresh: false })).c === 429) lock++
  ok(lock >= 3, 'admin key can be guessed without a limit')
  // 8. log out and an ended token
  ok((await call('/api/account/logout', { token: TB, dev: D, body: {} })).c === 200 && (await call('/api/wallet', { token: TB, dev: D, body: {} })).c === 401, 'token works after the log out')
  ok((await call('/api/platforms')).c === 200, 'the server died')
  ok(!log.includes(TA) && !log.includes(KEY), 'a secret is in the log')
} catch (e) { bad++; console.log('AUDIT-ERROR ' + (e?.stack || e)) }
p.kill('SIGKILL')
console.log(`AUDIT ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad, ${routes.length} routes`)
if (bad) console.log('LOG ' + log.slice(-2500))
process.exit(bad ? 1 : 0)
