// The chat in two languages, with a made-up internet.
let bad = 0, n = 0, asked = []
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
let down = false
globalThis.fetch = async (u) => {
  asked.push(String(u)); if (down) return new Response('{}', { status: 404 })
  const x = new URL(u), q = x.searchParams.get('q') || x.searchParams.get('text')
  if (x.host === 'inputtools.google.com') return Response.json(['SUCCESS', [[q, ['සි(' + q + ')']]]])
  return Response.json([[['T:' + x.searchParams.get('tl') + ':' + q]], null, /[\u0D80-\u0DFF]/.test(q) ? 'si' : 'en'])
}
const m = await import('./chat-tr.js')
for (const t of ['mama heta enne na', 'boss mama heta enne na salary eka denna puluwanda', 'kohomada', 'Hari', 'oya kohedaa inne', 'mchn mkd krnne', 'ow']) ok(m.isRoman(t, 'si'), 'singlish ' + t)
for (const t of ['I will come tomorrow', 'Please send the salary', 'Good morning sir', 'ok', 'මම හෙට එන්නේ නෑ', 'https://a.com', '123', 'What is the price of this one?']) ok(!m.isRoman(t, 'si'), 'not singlish ' + t)
ok(!m.isRoman('blah blah', 'en'), 'english writer')
let r = await m.toScript('boss mama heta enne na, salary eka https://a.com/x 5000 denna', 'si')
ok(r === 'boss සි(mama heta enne na), salary සි(eka) https://a.com/x 5000 සි(denna)', 'letters: ' + r)
r = await m.toScript('mama enawa\nada', 'si'); ok(r === 'සි(mama enawa)\nසි(ada)', 'lines ' + JSON.stringify(r))
r = await m.turn('mama heta enne na', 'en', 'si', true); ok(r.text === 'T:en:සි(mama heta enne na)' && r.read === 'සි(mama heta enne na)' && asked.at(-1).includes('sl=si'), 'out ' + JSON.stringify(r))
let c = asked.length; await m.turn('mama heta enne na', 'en', 'si', true); ok(asked.length === c, 'kept')
r = await m.turn('I will come', 'ar', 'si', true); ok(r.text === 'T:ar:I will come' && !r.read, 'english to arabic')
r = await m.turn('mama heta enne na', 'si', 'si', true); ok(r.text === 'සි(mama heta enne na)', 'only the letters')
r = await m.turn('Come at 8', 'si', 'si', false); ok(r.text === 'T:si:Come at 8', 'in'); r = await m.turn('මම එනවා', 'si', 'si', false); ok(r.text === '', 'already mine')
c = asked.length; ok((await m.turn('👍 123 https://a.b/c', 'si', 'si', false)).text === '' && asked.length === c, 'nothing to translate')
r = await m.turn('word '.repeat(400), 'si', 'si', false); ok(asked.slice(c).every((u) => u.length < 9000) && asked.length - c === 3, 'long ' + (asked.length - c))
ok((await m.trRoute({ to: 'xx', texts: ['a'] }, '1'))[0] === 400 && (await m.trRoute({ to: 'en', texts: 'a' }, '1'))[0] === 400, 'bad')
down = true; r = await m.trRoute({ to: 'en', out: true, texts: ['alut ekak', 'mama heta enne na'] }, '1'); ok(r[0] === 200 && r[1].list[0] === null && r[1].list[1].text, 'one failed ' + JSON.stringify(r)); down = false
let last; for (let i = 0; i < 8; i++) last = await m.trRoute({ to: 'si', texts: Array(20).fill('hi') }, '2'); ok(last[0] === 429, 'limit')
console.log(`TRANSLATE ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
