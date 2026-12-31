// WhatsApp chats with a made-up WhatsApp: an HD photo is one message, the last seen says only what WhatsApp said, several messages are forwarded.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'chattest-')), ME = '94700000001', A = '94700000002@s.whatsapp.net', B = '94700000003@s.whatsapp.net', C = '94700000004@s.whatsapp.net', LID = '55555555555@lid'
fs.mkdirSync(path.join(dir, 'sessions'))
Object.assign(process.env, { SESSIONS_DIR: path.join(dir, 'sessions'), PLANS_FILE: path.join(dir, 'plans.json'), FREE_NUMBERS: ME, DATA_KEY: 'x'.repeat(40) })
let bad = 0, n = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }, wait = (ms) => new Promise((r) => setTimeout(r, ms))
const { createBot, testMedia, copyOf, mentionOf } = await import('./bot.js')
testMedia(async () => Buffer.concat([Buffer.from('ffd8ffe0', 'hex'), Buffer.alloc(900, 5)]))
const bot = createBot(ME, { test: true })
let out = [], subs = [], seq = 0, fail = '', privacy = { last: 'all' }
const real = { user: { id: `${ME}:1@s.whatsapp.net` }, authState: { creds: {} }, ev: { on() {}, off() {}, emit() {} },
  sendMessage: async (jid, c) => { if (jid === fail) throw new Error('no'); out.push([jid, c.text || c.caption || Object.keys(c)[0]]); return { key: { remoteJid: jid, id: 'S' + ++seq, fromMe: true }, message: { conversation: c.text || 'x' } } },
  presenceSubscribe: async (j) => { subs.push(j) }, fetchPrivacySettings: async () => privacy,
  signalRepository: { lidMapping: { getLIDForPN: async (j) => (j === C ? LID : null) } } }
const sock = new Proxy(real, { get: (o, k) => (k in o ? o[k] : k === 'then' ? undefined : async () => undefined) })
bot.testSock(sock)
const at = () => Math.floor(Date.now() / 1000), pic = (caption = '') => ({ imageMessage: { mimetype: 'image/jpeg', url: 'https://mmg.whatsapp.net/x', mediaKey: new Uint8Array(32), fileLength: 900, caption } })
const put = (id, message, o = {}) => bot.testIn({ key: { remoteJid: o.jid || A, id, fromMe: o.me ?? false }, pushName: 'Nimal', messageTimestamp: at(), message })
const ids = async (j = A) => ((await bot.chatMsgs(j))?.msgs || []).map((m) => m.id)
const link = (type, parent) => ({ messageContextInfo: { messageAssociation: { associationType: type, parentMessageKey: { id: parent, remoteJid: A } } } })
// ---- one photo is one message ----
put('P1', pic('hello')); put('P1hd', { associatedChildMessage: { message: pic() }, ...link(10, 'P1') })
ok((await ids()).join() === 'P1', 'an HD photo is shown twice ' + await ids())
put('P2', { deviceSentMessage: { message: pic() } }, { me: true }); put('P2hd', { deviceSentMessage: { message: { associatedChildMessage: { message: pic() }, ...link('HD_IMAGE_DUAL_UPLOAD', 'P2') } } }, { me: true })
ok((await ids()).join() === 'P1,P2', 'an HD photo from the own phone ' + await ids())
put('P3', pic()); put('P3m', { videoMessage: { mimetype: 'video/mp4', url: 'x', mediaKey: new Uint8Array(32) }, ...link(12, 'P3') }); ok(!(await ids()).includes('P3m'), 'a motion photo')
put('AL1', { ...pic(), ...link(1, 'ALBUM') }); put('AL2', { ...pic(), ...link(1, 'ALBUM') }); ok((await ids()).slice(-2).join() === 'AL1,AL2', 'the photos of an album are missing ' + await ids())
put('L1', { associatedChildMessage: { message: pic() }, ...link(10, 'NEVER') }); put('L2hd', { associatedChildMessage: { message: pic() }, ...link(10, 'L2') }); await wait(300); put('L2', pic())
ok(!(await ids()).includes('L1'), 'shown at once'); await wait(8200); { const l = await ids(); ok(l.includes('L1') && l.includes('L2') && !l.includes('L2hd'), 'a photo whose first half never came is lost ' + l) }
ok(copyOf(null) === '' && copyOf({}) === '' && copyOf({ conversation: 'x', messageContextInfo: { messageAssociation: { associationType: 10 } } }) === '', 'odd messages')
// ---- last seen ----
await bot.allowChatOnline()
let s = await bot.seen(A); ok(s.wait === true && s.connected === false && !s.hidden, 'no answer yet is not "hidden" ' + JSON.stringify(s)); ok(subs.includes(A), 'WhatsApp was not asked')
const t = at() - 600; bot.testSeen(A, { type: 'unavailable', last: t }); s = await bot.seen(A); ok(s.lastSeen === t * 1000 && !s.wait && !s.hidden && s.connected, 'the last seen ' + JSON.stringify(s))
bot.testSeen(A, {}); s = await bot.seen(A); ok(s.presence === 'available', 'online'); bot.testSeen(B, { type: 'unavailable', last: 'deny' })
const p = bot.seen(B); await wait(200); bot.testSeen(B, { type: 'unavailable', last: 'deny' }); s = await p; ok(s.hidden === true && !s.mine && !s.wait, 'hidden ' + JSON.stringify(s))
bot.testSeen(B, { type: 'unavailable', last: t }); s = await bot.seen(B); ok(s.lastSeen === t * 1000 && !s.hidden, 'shown again')
subs = []; const q = bot.seen(C); await wait(300); ok(subs.includes(LID), 'the hidden id was not asked for ' + subs); bot.testSeen(LID, { type: 'unavailable', last: t }); s = await q; ok(s.lastSeen === t * 1000, 'an answer under the hidden id is lost ' + JSON.stringify(s))
// ---- hearts on statuses, and "mentioned you in a status" ----
{
  const stat = (id, message, o = {}) => bot.testRun(sock, { key: { remoteJid: 'status@broadcast', id, fromMe: o.me ?? false, participant: o.me ? ME + '@s.whatsapp.net' : A }, pushName: 'Nimal', messageTimestamp: at(), message })
  const heart = (sid, text, o = {}) => stat('H' + ++seq, { reactionMessage: { key: { remoteJid: 'status@broadcast', id: sid, participant: A, fromMe: false }, text } }, { me: true, ...o })
  const st = async (id) => (await bot.statuses()).find((x) => x.id === id)
  await stat('ST1', { extendedTextMessage: { text: 'hello all' } }); let e = await st('ST1'); ok(e && e.like === undefined && e.unl === undefined, 'a new status ' + JSON.stringify(e))
  await heart('ST1', '💚'); ok((await st('ST1')).like === 1, 'a heart from the phone is not seen')
  await heart('ST1', ''); e = await st('ST1'); ok(e.like === undefined && e.unl === 1, 'taken back on the phone ' + JSON.stringify(e))
  await bot.likeStatus(A, 'ST1', true); ok((await st('ST1')).like === 1, 'from the app'); await bot.likeStatus(A, 'ST1', false); ok((await st('ST1')).unl === 1, 'taken back in the app')
  await heart('ST2', '💚'); await stat('ST2', pic('my trip')); ok((await st('ST2'))?.like === 1, 'the heart came before the status')
  const chat = async (j = A) => (await bot.chatMsgs(j)).msgs, notice = (sid, k = 'statusMentionMessage') => ({ [k]: { message: { protocolMessage: { key: { remoteJid: 'status@broadcast', id: sid, fromMe: false }, type: 25 } } } })
  put('MN1', notice('ST2')); let x = (await chat()).at(-1); ok(x.id === 'MN1' && x.ms === 'ST2' && x.kind === 'image' && x.msj === A && /Mentioned you in a status/.test(x.caption), 'a mention ' + JSON.stringify(x))
  ok((await bot.media('MN1'))?.buf?.length > 100, 'its picture does not open')
  put('MN2', notice('ST3')); x = (await chat()).at(-1); ok(x.id === 'MN2' && x.kind === 'text' && /Mentioned you/.test(x.text) && !x.msj, 'the notice before the status ' + JSON.stringify(x))
  await stat('ST3', { extendedTextMessage: { text: 'party tonight' } }); x = (await chat()).at(-1); ok(x.msj === A && x.msk === 'text' && x.text.includes('party tonight'), 'the status came after it ' + JSON.stringify(x))
  put('MN3', { deviceSentMessage: { message: notice('ST1') } }, { me: true }); x = (await chat()).at(-1); ok(x.ms === 'ST1' && x.fromMe && /You mentioned them/.test(x.text), 'my own ' + JSON.stringify(x))
  put('MN4', notice('ST1', 'groupStatusMentionMessage'), { jid: '123456@g.us' }); x = (await chat('123456@g.us')).at(-1); ok(x?.ms === 'ST1' && /this group/.test(x.text), 'a group ' + JSON.stringify(x))
  ok(mentionOf(null) === null && mentionOf({ conversation: 'x' }) === null && mentionOf({ statusMentionMessage: {} }) === null, 'odd notices')
}
// ---- several messages to several chats ----
for (const [i, w] of ['one', 'two', 'three'].entries()) put('F' + i, { conversation: w })
out = []; let r = await bot.forwardMsg(A, ['F2', 'F0', 'GONE', 'F1'], [B, C], 'look'); ok(r.sent === 2 && out.map((x) => x[1]).join() === 'one,one,two,two,three,three,look,look', 'order ' + JSON.stringify(out))
out = []; r = await bot.forwardMsg(A, 'F1', [B]); ok(r.sent === 1 && out.length === 1 && out[0][1] === 'two', 'one alone')
fail = C; out = []; r = await bot.forwardMsg(A, ['F0', 'F1'], [B, C]); ok(r.sent === 1 && r.of === 2 && out.length === 2, 'one chat does not take it ' + JSON.stringify(r)); fail = ''
for (const [a, b, e] of [[['GONE'], [B], 'gone'], ['F0', [], 'no_target'], ['F0', [1, 2, 3, 4, 5, 6].map((x) => `9471000000${x}@s.whatsapp.net`), 'too_many']]) { let m = ''; try { await bot.forwardMsg(A, a, b) } catch (x) { m = x.message } ok(m === e, e + ' ' + m) }
// ---- without Pro: no command, and only the owner hears why, in the own chat ----
const cfg = (await import('./config.js')).default, plans = await import('./plans.js'), OWNER = String(cfg.FOUNDER.number)
const say = (me, text, o = {}) => ({ key: { remoteJid: o.chat || me + '@s.whatsapp.net', id: 'Z' + ++seq, fromMe: o.me ?? true }, pushName: 'x', messageTimestamp: at(), message: { conversation: text } })
for (const me of ['94700000077', OWNER]) {
  real.user = { id: `${me}:1@s.whatsapp.net` }; const own = me + '@s.whatsapp.net', b2 = createBot(me, { test: true })
  ok(plans.planOf(me).locked === true && plans.planOf(me).active === true, 'not locked without Pro ' + JSON.stringify(plans.planOf(me)))
  out = []; await b2.testRun(sock, say(me, '.menu')); ok(out.length === 1 && out[0][0] === own && /Pro/.test(out[0][1]) && !/DOWNLOAD/.test(out[0][1]), '.menu without Pro ' + JSON.stringify(out).slice(0, 200))
  out = []; for (const t of ['.ping', '1', 'hello']) await b2.testRun(sock, say(me, t)); ok(!out.length, 'more than one answer ' + JSON.stringify(out).slice(0, 200))
  out = []; await b2.testRun(sock, say(me, '.menu', { chat: A, me: false })); ok(!out.length, 'other people hear of it ' + JSON.stringify(out).slice(0, 200))
  plans.bindDevice?.('acc-' + 'a'.repeat(40), me); plans.addDays(me, 1, true, 'pro', 'acc-' + 'a'.repeat(40))
  ok(!plans.planOf(me).locked, 'locked with Pro ' + JSON.stringify(plans.planOf(me)))
  out = []; await b2.testRun(sock, say(me, '.ping')); ok(out.some((x) => x[0] === own && !/works with Pro/.test(x[1])), '.ping with Pro ' + JSON.stringify(out).slice(0, 200))
  plans.expireNow(me); ok(plans.planOf(me).locked === true, 'open after the end')
}
plans.raiseOwner('acc-' + 'a'.repeat(40), Date.now() + 3600_000, 'pro'); plans.bindDevice('acc-' + 'a'.repeat(40), OWNER); ok(!plans.planOf(OWNER).locked, 'Pro on the owner\'s account does not open his bot')
{ const x = '94700000078'; plans.startTrialIfNew(x, 'android-trial-0001'); ok(plans.planOf(x).locked === true, 'linking gives a free day'); plans.addTime(x, 3600_000, true); const t = plans.planOf(x); ok(!t.locked && t.type === 'trial' && Math.abs(t.until - Date.now() - 3600_000) < 5000, 'a reward is lost ' + JSON.stringify(t))
  plans.addTime(x, -3700_000); ok(plans.planOf(x).locked === true, 'time taken away') }
console.log(`CHAT ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
