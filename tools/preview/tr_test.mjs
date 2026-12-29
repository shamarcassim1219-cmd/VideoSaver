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
const w = await import('./singlish.js'), [full, short] = w.count(); ok(full > 5500 && short > 60000, 'words ' + full + ' ' + short)
for (const t of ['mama heta enne na', 'boss mama heta enne na salary eka denna puluwanda', 'kohomada', 'Hari', 'oya kohedaa inne', 'mchn mkd krnne', 'ow', 'please photo eka evanna', 'salary eka denna']) ok(m.roman(t, 'si') === 'yes', 'singlish ' + t)
for (const t of ['I will come tomorrow', 'Please send the salary', 'Good morning sir', 'ok', 'මම හෙට එන්නේ නෑ', 'https://a.com', '123', 'What is the price of this one?', 'Can you call me at one', 'Dinner tonight?', 'The game was good man']) ok(m.roman(t, 'si') === 'no', 'not singlish ' + t + ' ' + m.roman(t, 'si'))
ok(m.roman('blah blah', 'en') === 'no' && m.roman('Zxqy brrt', 'si') === 'maybe', 'english writer')
// real sentences, short spellings too: nothing of these may need the internet
let c0 = asked.length
for (const [a, b] of [['mama heta enne na', 'මම හෙට එන්නේ නෑ'], ['mta heta enn bh', 'මට හෙට එන්න බැහැ'], ['mkd krnne', 'මොකද කරන්නේ'], ['mata therenne na', 'මට තේරෙන්නේ නෑ'], ['Vada karanava', 'වැඩ කරනවා'], ['eva ape', 'ඒවා අපේ'], ['salli dnna plwnd?', 'සල්ලි දෙන්න පුළුවන්ද?'], ['oya koheda inne den', 'ඔයා කොහෙද ඉන්නේ දැන්'], ['idea ekk dnna mchn', 'idea එකක් දෙන්න මචං'], ['api heta yamu neda', 'අපි හෙට යමු නේද'], ['giye nehe', 'ගියේ නෑ'], ['(hari) honda na.', '(හරි) හොඳ නෑ.'], ['boss mama leave ekak illanawa', 'boss මම leave එකක් ඉල්ලනවා'], ['epa karanna epa', 'එපා කරන්න එපා'], ['kiwwe nathuwa', 'කිව්වේ නැතුව'], ['1500k one', '1500k ඕනේ']]) { const x = (await m.toScript(a, 'si')).text; ok(x === b, `${a} => ${x}`) }
ok(asked.length === c0, 'no internet for known words')
let r = await m.toScript('boss mama Nimalta zorbiq salary eka https://a.com/x 5000 denna', 'si'); ok(r.text === 'boss මම Nimalta සි(zorbiq) salary එක https://a.com/x 5000 දෙන්න', 'letters: ' + r.text)
r = await m.toScript('mama enawa\nada', 'si'); ok(r.text === 'මම එනවා\nඅද', 'lines ' + JSON.stringify(r))
r = await m.toScript('mama zorbiq enne na', 'si', m.cleanFix({ zorbiq: 'සොර්බික්', na: 'nathuwa', '<x>': 'a', b: '' })); ok(r.text === 'මම සොර්බික් එන්නේ නැතුව' && r.pairs.length === 4, 'own words ' + JSON.stringify(r))
r = await m.turn('mama heta enne na', 'en', 'si', true); ok(r.text === 'T:en:මම හෙට එන්නේ නෑ' && r.read === 'මම හෙට එන්නේ නෑ' && asked.at(-1).includes('sl=si'), 'out ' + JSON.stringify(r))
ok((await m.turn('mama heta enne na', 'en', 'si', true, { na: 'නැද්ද' })).text.endsWith('නැද්ද'), 'a correction counts at once')
let c = asked.length; await m.turn('mama heta enne na', 'en', 'si', true); ok(asked.length === c, 'kept')
r = await m.turn('I will come', 'ar', 'si', true); ok(r.text === 'T:ar:I will come' && !r.read, 'english to arabic')
r = await m.turn('mama heta enne na', 'si', 'si', true); ok(r.text === 'මම හෙට එන්නේ නෑ', 'only the letters')
r = await m.turn('Come at 8', 'si', 'si', false); ok(r.text === 'T:si:Come at 8', 'in'); r = await m.turn('මම එනවා', 'si', 'si', false); ok(r.text === '', 'already mine')
c = asked.length; ok((await m.turn('👍 123 https://a.b/c', 'si', 'si', false)).text === '' && asked.length === c, 'nothing to translate')
r = await m.turn('word '.repeat(400), 'si', 'si', false); ok(asked.slice(c).every((u) => u.length < 9000) && asked.length - c === 3, 'long ' + (asked.length - c))
ok((await m.trRoute({ to: 'xx', texts: ['a'] }, '1'))[0] === 400 && (await m.trRoute({ to: 'en', texts: 'a' }, '1'))[0] === 400, 'bad')
down = true; r = await m.trRoute({ to: 'en', out: true, texts: ['alut ekak ganna', 'mama heta enne na'] }, '1'); ok(r[0] === 200 && r[1].list[0] === null && r[1].list[1].text, 'one failed ' + JSON.stringify(r)); down = false
// a slow or closed service: the next one is asked beside it, and a closed one is asked last after that
const real = globalThis.fetch, h = await import('./helpers.js'); let hosts = []
globalThis.fetch = async (u) => { const x = new URL(u); hosts.push(x.host); if (x.host === 'translate.googleapis.com') { await new Promise((r) => setTimeout(r, 3000)); return Response.json([[['late']], null, 'en']) } return Response.json([['second', 'si']]) }
let t0 = Date.now(); r = await h.translate('slow one', 'en'); ok(r.text === 'second' && r.from === 'si' && Date.now() - t0 < 1400, 'slow: ' + (Date.now() - t0))
globalThis.fetch = async (u) => { const x = new URL(u); hosts.push(x.host); return x.host === 'translate.googleapis.com' ? new Response('', { status: 429 }) : Response.json([['second', 'si']]) }
t0 = Date.now(); r = await h.translate('closed', 'en'); ok(r.text === 'second' && Date.now() - t0 < 300, 'closed'); hosts = []; await h.translate('closed 2', 'en'); ok(hosts.join() === 'clients5.google.com', 'asked last: ' + hosts)
// Microsoft, when both of Google are closed; it stops before the free part ends
const ms = await import('./ms-tr.js'); let sent = []
globalThis.fetch = async (u, o) => { const x = new URL(u); if (x.host.includes('microsofttranslator')) { sent.push([x.searchParams.get('to'), x.searchParams.get('from'), o.headers['ocp-apim-subscription-key'], o.headers['ocp-apim-subscription-region']]); return o.headers['ocp-apim-subscription-key'].startsWith('B') ? new Response('', { status: 401 }) : Response.json([{ detectedLanguage: { language: 'he' }, translations: [{ text: 'from microsoft' }] }]) } return new Response('', { status: 429 }) }
ok(await h.translate('no key yet', 'en').then(() => false, () => true) && !sent.length, 'without a key it is not asked')
ok((await ms.msAdmin({ key: 'short' })).error && (await ms.msAdmin({ key: 'B'.repeat(32) })).message.includes('not accept') && !(await ms.msAdmin(null)).keySet, 'a wrong key is not saved')
r = await ms.msAdmin({ key: 'A'.repeat(32), region: 'Southeast Asia' }); ok(r.keySet && r.region === 'southeastasia' && !JSON.stringify(r).includes('AAAA'), 'key saved, never shown')
r = await h.translate('hello you', 'zh-CN'); ok(r.text === 'from microsoft' && r.from === 'iw' && sent.at(-1).join() === 'zh-Hans,,' + 'A'.repeat(32) + ',southeastasia', 'microsoft ' + JSON.stringify([r, sent.at(-1)]))
r = await ms.msAdmin(null); ok(r.used === 9 && ms.msReady(ms.FREE - 9) && !ms.msReady(ms.FREE - 8), 'the end of the free part ' + r.used)
await ms.msAdmin({ remove: true }); ok(!(await ms.msAdmin(null)).keySet && !ms.msReady(), 'taken away')
globalThis.fetch = async () => new Response('', { status: 500 }); ok(await h.translate('x', 'en').then(() => false, () => true), 'all closed')
// old messages that wait do not hold back what is being written
globalThis.fetch = async (u) => { if (String(u).includes('old')) await new Promise((r) => setTimeout(r, 1500)); return Response.json([[['ok']], null, 'en']) }
const slow = m.trRoute({ to: 'si', texts: Array.from({ length: 20 }, (_, i) => 'old one ' + i) }, '3'); t0 = Date.now(); r = await m.trRoute({ to: 'en', out: true, texts: ['mama enawa dan'] }, '3'); ok(r[1].list[0].text === 'ok' && Date.now() - t0 < 700, 'writing first ' + (Date.now() - t0)); await slow
globalThis.fetch = real
let last; for (let i = 0; i < 8; i++) last = await m.trRoute({ to: 'si', texts: Array(20).fill('hi') }, '2'); ok(last[0] === 429, 'limit')
console.log(`TRANSLATE ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
