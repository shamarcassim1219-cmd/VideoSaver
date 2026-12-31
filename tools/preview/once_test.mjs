// A message that is sent again because the net was gone does not arrive twice.
const { once } = await import('./once.js')
let bad = 0, n = 0; const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
const a = once('1|m1'); ok(a.give && !a.had, 'the first one works')
const b = once('1|m1'); ok(b.had && !b.give, 'the second one waits')
let got; b.had.then((x) => { got = x }); await null; ok(!got, 'not yet'); a.give(200, { ok: true }); await b.had; ok(got[0] === 200 && got[1].ok, 'the same answer')
ok(once('1|m1').had, 'and later too'); ok(once('2|m1').give, 'another account has its own')
const c = once('1|m2'); c.give(502, {}); ok(once('1|m2').give, 'it did not go: it may be tried again')
for (let i = 0; i < 6000; i++) once('x|' + i).give(200, {}); ok(once('x|5999').had && once('x|0').give, 'not for ever in memory')
const real = Date.now; Date.now = () => real() + 16 * 60_000; once('new'); ok(once('x|5999').give, 'after 15 minutes it is forgotten')
console.log(bad ? `ONCE FAILED: ${bad} of ${n}` : `ONCE PASSED: ${n} checks, 0 bad`); process.exit(bad ? 1 : 0)
