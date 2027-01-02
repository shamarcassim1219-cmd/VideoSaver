// The AI takes a report in the Help chat and the admin hears of it (copied into server/bot; the AI service is answered from here).
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
process.env.CF_AI_TOKEN = 'x'; process.env.DATA_KEY ||= 'x'.repeat(40); delete process.env.GEMINI_API_KEY
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rep-')); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let next = {}, asked = '', line = [], calls = 0
globalThis.fetch = async (u, o) => { asked = String(o?.body || ''); calls++; if (line.length) next = line.shift(); return new Response(JSON.stringify({ result: { response: JSON.stringify(next) } }), { status: 200 }) }
const { initExtra, appExtra, adminExtra } = await import('./ms-extra.js')
let bad = 0, n = 0; const ok = (v, what) => { n++; if (!v) { bad++; console.log('REPORT-FAIL ' + what) } }
const push = [], mail = [], wait = () => new Promise((r) => setTimeout(r, 60))
const send = (res, c, j) => { res.c = c; res.j = j }
initExtra({ dataDir: dir, send, cleanNumber: (x) => String(x || '').replace(/\D/g, ''), accountEmail: (a) => /^acc-/.test(a) ? 'nimal@t.lk' : '', ownerOf: (d) => d, getOffers: () => [], tellAdmins: (t, a, o) => push.push([t, o]), mailReport: (m) => { mail.push(m) }, readBody: async (r) => r.body || {}, readMeta: () => null, deviceNumber: () => '', sendFcmTopic: async () => true })
const app = async (p, body = {}) => { const res = {}; await appExtra({ method: 'POST' }, res, new URL('http://x/api/support/' + p), { device: 'android-abc12345', [Symbol.for('account')]: 'acc-1', ...body }); await wait(); return res }
const adm = async (p, body) => { const res = {}; await adminExtra({ method: body ? 'POST' : 'GET', body }, res, new URL('http://x/admin/support' + p)); return res }
const say = (reply, more = {}) => { next = { reply, forward: false, done: false, check: false, person: false, about: '', report: '', ...more } }

say('Kohedida wenne?'); const a = await app('new', { type: 'help', text: 'app eka close wenawa', info: 'v1.4.6' }), id = a.j.thread.id
ok(!push.length && !mail.length, 'a question alone is a report')
say('Mama team ekata kiwwa.', { report: 'The app closes when Downloads is opened.' }); await app('send', { id, text: 'downloads eke <b>' })
ok(push.length === 1 && push[0][0].includes('Downloads is opened') && push[0][1] === 'inbox:' + id, 'no notification ' + JSON.stringify(push))
ok(mail.length === 1 && mail[0].from === 'nimal@t.lk' && mail[0].text.includes('Downloads') && mail[0].text.includes('downloads eke'), 'no email ' + JSON.stringify(mail))
let l = await adm('?status=open&kind=report'); ok(l.j.threads.length === 1 && l.j.threads[0].report.includes('Downloads') && l.j.threads[0].unreadAdmin === 1 && l.j.unread === 1, 'not in the list')
await app('send', { id, text: 'thawa wenawa' }); ok(push.length === 1 && mail.length === 1, 'the same report twice')
ok(asked.includes('ALREADY REPORTED: The app closes'), 'the AI is not told what was reported')
say('Hari.'); await app('send', { id, text: 'mage nama nimal' }); l = await adm('?status=open&kind=report'); ok(l.j.threads[0].unreadAdmin === 1, 'the red number went away before anybody looked')
const mine = await app('thread', { id }), list = await app('list'); ok(!/report/i.test(JSON.stringify([mine.j, list.j]).replace(/mama team/gi, '')), 'the app is told of the report ' + JSON.stringify(list.j).slice(0, 300))
const t = await adm('/thread?id=' + id); ok(t.j.thread.reports.length === 1 && (await adm('?status=open')).j.unread === 0, 'opening it does not clear the number')
for (const x of ['none', '', 'N/A', null, false, { a: 1 }]) { say('ok na', { report: x }); await app('send', { id, text: 'x ' + x }) } ok(push.length === 1, 'an empty report was sent')
for (let i = 0; i < 9; i++) { say('Kiwwa.', { report: 'Problem number ' + 'abcdefghi'[i] + ' in the player.' }); await app('send', { id, text: 'awlak ' + i }) } ok(push.length === 5 && mail.length === 5, 'more than 5 a day: ' + push.length)
ok((await adm('/thread?id=' + id)).j.thread.reports.length === 10, 'a report was lost')
say('Team ekata damma.', { forward: true, report: 'Money is missing from the wallet.' }); const b = await app('new', { type: 'help', device: 'android-other999', [Symbol.for('account')]: 'acc-2', text: 'salli na' })
ok(push.length === 6 && mail.length === 6 && b.j.thread, 'a forwarded report: one notification and one email, got ' + push.length + ' ' + mail.length)
// it does not say the same thing again, and never that nobody can see the chats
{ const { denies, samey } = await import('./support-ai.js'), J = (reply) => ({ reply, forward: false, done: false, check: false, person: false, about: '', report: '' })
  const no = 'Na machan, api oyage chats balanne na. Oyage privacy eka api godak wadagath widiyata rakagannawa, messages okkoma encrypt karala thiyenne.'
  const yes = 'Aththama kiyannam: bot eka wada karanne ape server eken, e nisa link karapu number eke chats walata team ekata access thiyenawa.'
  ok(denies(no) && !denies(yes), 'the untrue sentence is not seen')
  for (const t of ['We never read your messages.', 'Nobody can see your chats, they are safe.', "Our team can't open your chats.", 'අපි ඔයාගේ chats බලන්නේ නෑ.', 'අපේ team එකට ඔයාගේ චැට් බලන්න බෑ', 'Ape team ekata oyage chats balanna access na', 'naanga unga chats paakka maattom', 'எங்கள் team உங்கள் செய்திகளை பார்க்க முடியாது']) ok(denies(t), 'missed: ' + t)
  for (const t of ['Bot eka link karanna kalin awa messages apita balanna ba.', 'Wena kenekge account ekaka wisthara mata balanna ba, kiyanna ba.', 'Oyage chats open karanna puluwan, Bots tab ekata yanna. Prashnayak na.', 'If the chats do not open, close the app. We are here.']) ok(!denies(t), 'stopped for nothing: ' + t)
  const D = { device: 'android-priv0001', [Symbol.for('account')]: 'acc-3' }, last = async (id) => (await app('thread', { ...D, id })).j.thread.messages.filter((m) => m.from !== 'user').at(-1).text
  line = [J(no), J(yes)]; calls = 0; const c = await app('new', { type: 'help', text: 'oyala mage chats balanawada', ...D }), cid = c.j.thread.id
  ok((await last(cid)).endsWith(yes) && calls === 2 && asked.includes('NOT true'), 'the untrue answer went out: ' + await last(cid))
  line = [J(yes), J(yes + ' Hari'), J(yes)]; calls = 0; await app('send', { ...D, id: cid, text: 'team ekata access thiyenawada' }); const l2 = await last(cid)
  ok(calls === 3 && !samey(l2, yes), 'the same answer again: ' + l2)
  line = [J(no), J(no), J(no)]; await app('send', { ...D, id: cid, text: 'na na mata hariyata kiyanna, oyalata puluwanda balanna' }); const l3 = await last(cid); ok(!denies(l3) && !samey(l3, l2), 'three times untrue: ' + l3)
  ok(asked.includes('THINK FIRST') && asked.includes('NEVER REPEAT'), 'rules') }
{ // "I want the admin": the first time already, without the AI
  for (const [i, text] of ['Can i talk to the admin', 'admin ekka katha karanna one', 'ඇඩ්මින්ට කතා කරන්න ඕන'].entries()) {
    const D = { device: 'android-want000' + i, [Symbol.for('account')]: 'acc-w' + i }; line = []; calls = 0
    const c = (await app('new', { type: 'help', text, ...D })).j.thread, t = (await adm('/thread?id=' + c.id)).j.thread, said = t.messages.filter((m) => m.from !== 'user')
    ok(calls === 0 && t.q && said.length === 1, 'not passed on at once: ' + text + ' ' + calls + ' ' + JSON.stringify(said.map((m) => m.text)))
    if (!i) console.log('SAID ' + said[0]?.text)
  }
}
console.log(`REPORTS ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
