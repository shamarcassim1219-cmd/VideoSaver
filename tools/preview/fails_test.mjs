// Wrong logins (fails.js), and a number that still sits on another account's record getting the Pro of the account that uses it.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fails-')); process.env.SESSIONS_DIR = path.join(dir, 'sessions'); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let bad = 0, n = 0, plus = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }, real = Date.now.bind(Date)
Date.now = () => real() + plus
const { createFails, credOf } = await import('./fails.js')
const f = createFails(), who = '1.2.3.4|phone', ip = '1.2.3.4'
const dead = credOf({ number: '94700000000', token: 'old' }, {})
for (let i = 0; i < 500; i++) f.add([who, ip], dead)
ok(f.count(who) === 1 && f.count(ip) === 1, 'the same dead login is one try ' + f.count(who))
for (let i = 0; i < 40; i++) f.add([who, ip], credOf({ number: '94700000000', token: 'guess' + i }, {}))
ok(f.count(who) === 41, 'every new guess counts ' + f.count(who))
const g = createFails()
for (let i = 0; i < 40; i++) g.add([who, ip], credOf({ token: 'body' + i }, { 'x-token': 'same' }))
ok(g.count(who) === 40, 'a fixed header does not hide guesses in the body')
for (let i = 0; i < 40; i++) g.add([who, ip])
ok(g.count(who) === 80, 'with nothing to compare every answer counts')
ok(credOf({ token: 'a', rev: 1 }, {}) === credOf({ token: 'a', rev: 2 }, {}), 'other fields do not make it new')
plus += 11 * 60_000
ok(f.count(who) === 0 && f.count(ip) === 0, 'forgotten after ten minutes')
f.add([who, ip], dead); ok(f.count(who) === 1, 'and counted once again later')

const P = await import('./plans.js')
const num = '94711234567', oldOne = P.accId('old@x.test'), mine = P.accId('new@x.test')
let pro = new Set(['new@x.test'])
P.setAccountPro((x) => [...pro].some((mail) => P.numberOwner(x) === P.accId(mail)))   // as accounts.js: only the account that holds the number
P.startTrialIfNew?.(num)
P.claimNumber(num, oldOne)
P.expireNow?.(num)
ok(P.planOf(num).locked === true, 'on the other account the bot is locked ' + JSON.stringify(P.planOf(num)))
P.claimNumber(num, mine)
ok(P.numberOwner(num) === mine && !P.planOf(num).locked, 'with the account that uses it, it is open ' + JSON.stringify(P.planOf(num)))
console.log(`FAILS ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
