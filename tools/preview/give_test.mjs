// Shamar gives or takes days: what is left moves by exactly that much, wherever the plan of that person is written.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'give-')); process.env.SESSIONS_DIR = path.join(dir, 'sessions'); process.env.PLANS_FILE = path.join(dir, 'plans.json')
const DAY = 86400_000, now = Date.now(), mails = 'abcdefghijklmnop'.split('').map((x) => x + '@x.test')
const byEmail = Object.fromEntries(mails.map((email) => [email, { email, provider: 'password', tier: null, tierUntil: 0, created: now, tokens: [], numbers: [] }]))
byEmail['d@x.test'].tier = 'pro'; byEmail['d@x.test'].tierUntil = now + 50 * DAY   // given by an older server: only on the account
byEmail['i@x.test'].tier = 'pro'; byEmail['i@x.test'].tierUntil = now + DAY        // the sign-up day
byEmail['c@x.test'].numbers = ['94711111103']; byEmail['p@x.test'].numbers = ['94711111116']
fs.writeFileSync(path.join(dir, 'accounts.json'), JSON.stringify({ byEmail }))
let bad = 0, n = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
const P = await import('./plans.js'), A = await import('./accounts.js'), { default: config } = await import('./config.js')
let last; const send = (res, code, o) => { last = { code, ...o } }
A.initAccounts({ dataDir: dir, send, rateLimited: () => false, sharedLimited: () => false, botsOf: () => [], waState: () => 'connected' })
const admin = async (p, body = {}, method = 'POST') => { const url = new URL('http://x' + p); await A.accountsAdmin({ method, headers: {} }, {}, url, body, send); return last }
const give = (l, days, x = { tier: 'premium' }) => admin('/admin/account/set-tier', { email: l + '@x.test', days, ...x })
const row = async (l) => (await admin('/admin/account/list?q=' + l + '@x.test', {}, 'GET')).accounts[0]
const days = async (l) => { const a = await row(l); return a.tier ? Math.round((a.tierUntil - now) / DAY * 100) / 100 : 0 }
const part = async (l, k) => Math.round(((await row(l)).partsUntil?.[k] - now) / DAY * 100) / 100
const acc = (l) => P.accId(l + '@x.test'), is = async (l, want, w) => { const d = await days(l); ok(Math.abs(d - want) < .02, `${w}: ${d}, not ${want}`) }

await give('a', 30); await is('a', 30, 'nothing before'); await give('a', 30); await is('a', 60, 'twice'); await give('a', '7'); await is('a', 67, 'as text')
P.bindDevice(acc('b'), '94711111102'); P.addDays('94711111102', 12, true, 'pro'); await give('b', 30); await is('b', 42, 'on a bought plan')
P.bindDevice('phone-old', '94711111103'); P.addDays('94711111103', 20, true, 'pro'); await is('c', 20, 'the plan is still on an old phone'); await give('c', 30); await is('c', 50, 'and counts')
await give('d', 30); await is('d', 80, 'on the days of an older server'); await give('i', 30); await is('i', 31, 'on the sign-up day')
// the number page: the days reach the account that holds the bot
const N = '94711111104'
await give('d', 1); ok(A.moveNumberTime(N, acc('d'), 30 * DAY, 'premium'), 'given on the number'); await is('d', 111, 'a number that sits nowhere')
ok(P.numberOwner(N) === acc('d') && Math.abs(P.planOf(N).until - now - 111 * DAY) < DAY / 50, 'and the bot runs as long')
A.moveNumberTime(N, acc('d'), -11 * DAY); await is('d', 100, 'taken away'); ok(Math.abs(P.planOf(N).until - now - 100 * DAY) < DAY / 50, 'from the bot too')
A.moveNumberTime(N, acc('d'), -200 * DAY); await is('d', 0, 'all taken away'); ok(P.planOf(N).locked, 'locked')
A.moveNumberTime(N, acc('d'), 5 * DAY, 'premium'); await is('d', 5, 'given again after that')
// the owner's own number has no end date of its own
const own = config.FOUNDER.number
A.moveNumberTime(own, acc('e'), 30 * DAY, 'premium'); await is('e', 30, 'the number of the owner'); A.moveNumberTime(own, acc('e'), 30 * DAY, 'premium'); await is('e', 60, 'twice')
ok(Math.abs(A.shownPlan(own, acc('e')).until - now - 60 * DAY) < DAY / 50 && A.shownPlan(own, acc('e')).type === 'paid', 'and it is shown')
// no account: the number itself
ok(A.moveNumberTime('94711111109', '', 30 * DAY, 'premium') === false, 'no account'); P.addDays('94711111109', 30); P.addDays('94711111109', 30)
ok(Math.abs(A.shownPlan('94711111109', '').until - now - 60 * DAY) < DAY / 50, 'its own days')
// only WhatsApp / only Telegram
await give('f', 30, { what: 'wa' }); ok(await part('f', 'wa') === 30, 'WhatsApp'); await give('f', 30, { what: 'wa' }); ok(await part('f', 'wa') === 60, 'WhatsApp twice'); await give('f', 10, { what: 'tg' }); ok(await part('f', 'tg') === 10, 'Telegram')
await give('f', 30); await is('f', 30, 'Premium on it'); ok(await part('f', 'wa') === 90 && await part('f', 'tg') === 40, 'the parts wait ' + await part('f', 'wa'))
await give('g', 30); await give('g', 30, { what: 'wa' }); ok(await part('g', 'wa') === 60, 'a part after Premium'); await give('i', 10, { what: 'wa' }); ok(await part('i', 'wa') === 41, 'a part after days')
A.moveNumberTime('94711111107', acc('g'), -10 * DAY); await is('g', 20, 'Premium shorter'); ok(await part('g', 'wa') === 50, 'the part comes earlier ' + await part('g', 'wa'))
await give('h', 30, { what: 'wa' }); const H = '94711111108'; ok(!A.moveNumberTime(H, acc('h'), 5 * DAY), 'time on a part'); P.addTime(H, 5 * DAY); ok(await part('h', 'wa') === 35 && !(await row('h')).tier, 'makes the part longer, not Premium')
P.addTime(H, -5 * DAY); ok(await part('h', 'wa') === 30, 'and shorter')
// taken away and given again
await give('a', 0, { tier: null }); await is('a', 0, 'removed'); await give('a', 30); await is('a', 30, 'given after it was removed')
// another account's plan stays with that account
await give('j', 40); P.claimNumber('94711111110', acc('j')); await give('k', 10); A.moveNumberTime('94711111110', acc('k'), 5 * DAY, 'premium'); await is('k', 15, 'the one that holds the bot'); await is('j', 40, 'the other one keeps its days')
console.log(bad ? `GIVE FAILED: ${bad} of ${n}` : `GIVE PASSED: ${n} checks, 0 bad`)
process.exit(bad ? 1 : 0)
