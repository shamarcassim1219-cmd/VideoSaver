// The playful notices after a plan is over (missyou.js): which day, which language, never twice, and that they stop.
import fs from 'node:fs'
const dir = fs.mkdtempSync('/tmp/miss-'), M = await import('../../server/bot/missyou.js')
let n = 0, bad = 0; const ok = (c, t) => { n++; if (!c) { bad++; console.log('BAD ' + t) } }
const H = 3600_000, D = 24 * H, at = (d, h) => Date.UTC(2027, 0, d, h) - 5.5 * H   // Sri Lanka time
let out = [], has = new Set()
const tick = (now, list) => { out = []; M.missTick({ list, on: (w) => has.has(w), send: (...x) => out.push(x), now }); return out }
M.initMiss(dir); M.missLang('a', 'si'); M.missLang('a', 'xx')
const L = [{ who: 'a', end: at(1, 10) }, { who: 'b', end: at(1, 10) }]
ok(!tick(at(1, 12), L).length, 'not at noon')
ok(tick(at(1, 19), L).length === 2 && out[0][1].includes('breakup ද') && out[1][1].startsWith('💔 Are'), 'the first evening, each in its language')
ok(!tick(at(1, 20), L).length, 'never twice')
M.initMiss(dir); ok(!tick(at(1, 20), L).length, 'not after a restart either')
ok(M.missToday('a', at(1, 21)) && !M.missToday('a', at(3, 1)) && !M.missToday('z'), 'WhatsApp is quiet that day only')
const days = []; for (let d = 2; d <= 40; d++) for (const h of [3, 19, 20, 22]) if (tick(at(d, h), [L[0]]).length) days.push(d - 1)
ok(days.join() === '1,2,3,5,7,14', 'the days: ' + days)
ok(!tick(at(5, 19), [{ who: 'old', end: at(1, 10) - 30 * D }]).length, 'somebody who left long ago is left alone')
M.initMiss(fs.mkdtempSync('/tmp/miss-')); tick(at(2, 19), L); has.add('a')
ok(tick(at(3, 9), L).length === 1 && out[0][0] === 'a' && out[0][1].includes('🥳') && !tick(at(3, 10), L).length, 'back: once')
has.clear(); ok(M.missAdmin({ on: false }).on === false && !tick(at(4, 19), L).length, 'off')
ok(M.missAdmin({ key: '1', text: { si: ['x'] } }).error && M.missAdmin({ key: 'constructor', reset: true }).error, 'wrong words are refused')
const t = { si: ['අ', 'ආ'], ta: ['x', 'y'], en: ['New', 'Words'] }
ok(M.missAdmin({ on: true, key: '3', text: t }).list[3].mine && tick(at(4, 19), [{ who: 'c', end: at(1, 10) }])[0][1] === 'New', 'own words')
ok(!M.missAdmin({ key: '3', reset: true }).list[3].mine, 'the first words again')
ok(tick(at(4, 19), Array.from({ length: 200 }, (_, i) => ({ who: 'p' + i, end: at(1, 10) }))).length === 60, 'not all in one minute')
console.log(`MISS YOU ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
