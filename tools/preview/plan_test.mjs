// The end of a plan: the owner is told once in the own chat, a renewed plan says thanks, and a bot without a plan stays locked.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'plan-')); process.env.SESSIONS_DIR = path.join(dir, 's'); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let bad = 0, n = 0, plus = 0
const START = 10 * 3600_000   // the test's clock starts at 10 in the morning in Sri Lanka
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }, real = Date.now.bind(Date)
Date.now = () => real() + plus
{ const at = (real() + 5.5 * 3600_000) % 86400_000; plus = (START - at + 86400_000) % 86400_000 }
const { createPlanWatch, endedText, dailyText } = await import('./planwatch.js'), P = await import('./plans.js')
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
// ---- once a day until it is bought ----
const day = 24 * 3600_000, t0 = told.length; ses.delete(B)
await go(60); ok(told.length === t0, 'nothing more in the first hour')
plus += day; await go(3); ok(told.length === t0 + 1 && told.at(-1)[0] === A && told.at(-1)[1].includes('expire') && told.at(-1)[1].includes('Buy package'), 'a day later: one reminder ' + JSON.stringify(told.at(-1)))
w = make(); await go(30); ok(told.length === t0 + 1, 'started again: still one')
plus += day; await go(3); ok(told.length === t0 + 2, 'the next day again')
plus += day + 13 * 3600_000; await go(3); ok(told.length === t0 + 2, 'not at night')
plus += 11 * 3600_000; await go(3); ok(told.length === t0 + 3, 'in the morning')
P.addDays(A, 1); await go(3); ok(told.length === t0 + 4 && told.at(-1)[1].includes('💚'), 'bought: thanks')
const C = '94733333333', D = '94744444444'
meta[C] = { token: 't' }; meta[D] = { token: 't' }; ses.set(C, { id: C, status: 'connected', settings: {} }); ses.set(D, { id: D, status: 'connected', settings: {} })
P.addDays(C, 1); P.expireNow(C)   // was over before this was built: no mark
await go(5); ok(told.filter((x) => x[0] === C).length === 1 && !told.some((x) => x[0] === D), 'over since long: reminded; never had one: not ' + JSON.stringify(told.slice(-2)))
for (const l of ['en', 'si', 'singlish', 'ta', 'tanglish', 'xx']) ok(endedText(l).length > 60 && !endedText(l).includes('undefined') && dailyText(l).length > 40 && !dailyText(l).includes('undefined'), l)
// Pro that ended for the account ends the bot too
let acc = true
P.setAccountPro((x) => x === B && acc); P.expireNow(B); ok(!P.planOf(B).locked, 'the account has Pro'); acc = false; ok(P.planOf(B).locked === true, 'and when it is over the bot is locked')
// ---- Shamar adds time as Pro or as Premium ----
{ const C = '94733333333'; P.addTime(C, 3600_000, false, 'pro'); ok(P.planOf(C).tier === 'pro', 'Pro was chosen')
  P.addTime(C, 3600_000, false, 'premium'); ok(P.planOf(C).tier === 'premium', 'up to Premium')
  const u = P.planOf(C).until; P.addTime(C, 3600_000, false, 'pro'); ok(P.planOf(C).tier === 'premium' && P.planOf(C).until === u + 3600_000, 'Premium that is running is not taken away')
  P.addTime(C, 3600_000); ok(P.planOf(C).tier === 'premium', 'nothing chosen: stays') }
{ const a = 'acc-' + 'b'.repeat(24), H = 3600_000; P.addPart(a, 48 * H); const p = P.planOfDevice(a)
  ok(P.partsOf(a).join() === 'wa' && !P.hasProDevice(a) && !p.locked && Math.abs(p.until - Date.now() - 48 * H) < 5000, 'Pro by hand is the WhatsApp package ' + JSON.stringify(p))
  P.addPart(a, 24 * H); ok(Math.abs(P.planOfDevice(a).until - Date.now() - 72 * H) < 5000, 'more of it')
  const b = 'acc-' + 'c'.repeat(24); P.raiseOwner(b, Date.now() + 10 * H, 'premium'); P.addPart(b, 24 * H)
  ok(P.hasProDevice(b) && Math.abs(P.packageOfDevice(b).wa - Date.now() - 34 * H) < 5000, 'Premium goes on, Pro starts after it') }
console.log(bad ? `PLAN FAILED: ${bad} of ${n}` : `PLAN PASSED: ${n} checks, 0 bad`)
process.exit(bad ? 1 : 0)
