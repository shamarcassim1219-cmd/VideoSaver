// The end of a plan: the owner is told once in the own chat, a renewed plan says thanks, and a bot without a plan stays locked.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'plan-')); process.env.SESSIONS_DIR = path.join(dir, 's'); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let bad = 0, n = 0, plus = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }, real = Date.now.bind(Date)
Date.now = () => real() + plus
const { createPlanWatch, endedText } = await import('./planwatch.js'), P = await import('./plans.js')
const A = '94711111111', B = '94722222222', meta = { [A]: { token: 't' }, [B]: { token: 't' } }, told = []
let down = false, quiet = false
const make = () => createPlanWatch({ planOf: P.planOf, readMeta: (x) => meta[x] && { ...meta[x] }, writeMeta: (x, m) => { meta[x] = m }, wasPaid: P.wasPaid, offers: () => '• *DAILY* – 1 day – Rs. 50', quiet: () => quiet,
  send: async (s, t) => { if (down) throw new Error('offline'); told.push([s.id, t]) } })
let w = make()
const ses = new Map([[A, { id: A, status: 'connected', settings: { lang: 'si' } }], [B, { id: B, status: 'connected', settings: {} }]])
const go = async (min = 1) => { for (let i = 0; i < min; i++) { plus += 60_000; await w.tick(ses) } }
P.bindDevice?.(A, 'phone-a'); P.addDays(A, 1)
await go(3); ok(!told.length, 'a running plan and somebody without one are told nothing ' + JSON.stringify(told))
ok(meta[A].planOn === true && !meta[B].planOn && meta[A].token === 't', 'marked')
plus += 24 * 3600_000
ok(P.planOf(A).locked === true, 'the plan is over: locked')
down = true; await go(3); ok(!told.length && meta[A].planOn, 'WhatsApp did not take it: not marked as told')
down = false; quiet = true; await go(2); ok(!told.length, 'nothing while the app is stopped')
quiet = false; await go(3); ok(told.length === 1 && told[0][0] === A && told[0][1].includes('ඉවරයි') && told[0][1].includes('Buy package') && told[0][1].includes('DAILY'), 'told once ' + JSON.stringify(told))
w = make(); await go(3); ok(told.length === 1, 'the server started again: not told again')
P.addDays(A, 30); await go(2); ok(told.length === 2 && told[1][1].includes('💚') && /20\d\d/.test(told[1][1]), 'paid: thanks with the new end ' + JSON.stringify(told[1]))
ok(!P.planOf(A).locked && !meta[A].planEnd, 'open again')
w = make(); await go(3); ok(told.length === 2, 'thanks once')
P.expireNow(A); await w.tick(ses); P.addDays(A, 2); await go(3); ok(told.length === 2, 'changed within a moment: nothing is said')
P.expireNow(A); await go(3); ok(told.length === 3, 'the next end is told again')
P.addDays(B, 1); await go(2); ok(told.length === 3, 'a first plan is no "again"')
for (const l of ['en', 'si', 'singlish', 'ta', 'tanglish', 'xx']) ok(endedText(l).length > 60 && !endedText(l).includes('undefined'), l)
// Pro that ended for the account ends the bot too
let acc = true
P.setAccountPro((x) => x === B && acc); P.expireNow(B); ok(!P.planOf(B).locked, 'the account has Pro'); acc = false; ok(P.planOf(B).locked === true, 'and when it is over the bot is locked')
console.log(bad ? `PLAN FAILED: ${bad} of ${n}` : `PLAN PASSED: ${n} checks, 0 bad`)
process.exit(bad ? 1 : 0)
