// The AI takes a report in the Help chat and the admin hears of it (copied into server/bot; the AI service is answered from here).
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
process.env.CF_AI_TOKEN = 'x'; process.env.DATA_KEY ||= 'x'.repeat(40); delete process.env.GEMINI_API_KEY
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rep-')); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let next = {}, asked = ''
globalThis.fetch = async (u, o) => { asked = String(o?.body || ''); return new Response(JSON.stringify({ result: { response: JSON.stringify(next) } }), { status: 200 }) }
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
console.log(`REPORTS ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
