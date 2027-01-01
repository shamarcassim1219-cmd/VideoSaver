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
// ---- favourites, own packs and what a sticker says about its pack ----
{
  const { packOf, stickerBox } = await import('./stickerbox.js')
  const webp = (n, pack) => { const j = pack ? Buffer.from('II*\0' + JSON.stringify({ 'sticker-pack-id': pack, 'sticker-pack-name': 'Cats', 'sticker-pack-publisher': 'Me' })) : null
    const ch = (t, d) => { const h = Buffer.alloc(8); h.write(t, 0, 'latin1'); h.writeUInt32LE(d.length, 4); return Buffer.concat([h, d, Buffer.alloc(d.length & 1)]) }
    const b = Buffer.concat([ch('VP8 ', Buffer.alloc(301, n)), ...(j ? [ch('EXIF', j)] : [])]), h = Buffer.alloc(12); h.write('RIFF', 0, 'latin1'); h.writeUInt32LE(b.length + 4, 4); h.write('WEBP', 8, 'latin1'); return Buffer.concat([h, b]) }
  ok(packOf(webp(1, 'c1')).name === 'Cats' && packOf(webp(1)).name === '' && packOf(Buffer.from('RIFF')).name === '' && packOf(webp(1, 'c1').subarray(0, 330)).name === '', 'the pack of a sticker')
  let pic1 = webp(1, 'c1'); testMedia(async () => pic1)
  const stk = (id) => put(id, { stickerMessage: { mimetype: 'image/webp', url: 'https://mmg.whatsapp.net/x', mediaKey: new Uint8Array(32), fileLength: 400 } })
  stk('STK1'); await bot.media('STK1'); await wait(30); pic1 = webp(2, 'c1'); stk('STK2'); await bot.media('STK2'); await wait(30); pic1 = webp(3); stk('STK3'); await bot.media('STK3'); await wait(30); pic1 = webp(1, 'c1'); stk('STK4'); await bot.media('STK4')
  let l = bot.stickerList(); ok(l.length === 3 && l[0] === 'STK1' && !l.includes('STK4'), 'the same sticker twice, or with another name than before ' + l)
  let i = await bot.stickerInfo('STK1'); ok(i.name === 'Cats' && !i.fav && i.same.length === 2 && i.same.includes('STK2'), 'info ' + JSON.stringify(i))
  const f = await bot.saveSticker('STK1'); i = await bot.stickerInfo('STK4'); ok(i.fav && i.id === f && i.same.includes(f) && bot.stickerList()[0] === f, 'a favourite ' + JSON.stringify(i))
  const { pack, packs } = await bot.stickerPack({ op: 'new', name: '  My cats ', id: 'STK3' }), t = packs[0].s[0]
  ok(packs[0].name === 'My cats' && packs[0].s.length === 1 && !(await bot.stickerInfo('STK3')).fav && !bot.stickerList().includes(t), 'a new pack ' + JSON.stringify(packs))
  await bot.stickerPack({ op: 'add', pack, id: f }); await bot.stickerPack({ op: 'add', pack, id: 'STK1' }); ok(bot.stickerPacks()[0].s.join() === [f, t].join() && (await bot.stickerInfo('STK1')).fav, 'twice in a pack, or no favourite any more')
  bot.unsaveSticker(f); ok(!(await bot.stickerInfo('STK1')).fav && bot.stickerPacks()[0].s.includes(f) && (await bot.media(f))?.buf, 'gone from the pack with the favourite')
  await bot.saveSticker(f); ok((await bot.stickerInfo(f)).fav, 'a favourite again'); await bot.stickerPack({ op: 'take', pack, id: t }); ok(!(await bot.media(t))?.buf && bot.stickerPacks()[0].s.join() === f, 'left on the disk')
  await bot.stickerPack({ op: 'name', pack, name: 'Two' }); ok(bot.stickerPacks()[0].name === 'Two', 'rename'); await bot.stickerPack({ op: 'drop', pack }); ok(!bot.stickerPacks().length && (await bot.media(f))?.buf, 'a favourite went with the pack')
  for (const x of [{ op: 'add', pack: 'zz', id: f }, { op: 'new', name: ' ' }, { op: 'boo', pack }]) ok(await bot.stickerPack(x).then(() => false, () => true), 'accepted ' + JSON.stringify(x))
  const m = bot.newSticker(webp(9).toString('base64')); ok(bot.stickerList()[0] === m, 'a made one'); try { bot.newSticker('aGk='); ok(false, 'text as a sticker') } catch { ok(true) }
  const bx = stickerBox(path.join(dir, 'full')); for (let k = 0; k < 200; k++) { const b = webp(1); b.writeUInt32LE(k, 40); bx.put(b) } try { bx.put(webp(7)); ok(false, 'more than 200') } catch (e) { ok(e.message === 'full', e.message) }
  testMedia(async () => Buffer.concat([Buffer.from('ffd8ffe0', 'hex'), Buffer.alloc(900, 5)]))
}
{ // a photo that was taken upright arrives upright
  const { uprightPhoto } = await import('./bot.js'), sharp = (await import('sharp').catch(() => null))?.default
  if (sharp) {
    const b = await sharp({ create: { width: 400, height: 300, channels: 3, background: '#a33' } }).jpeg().withMetadata({ orientation: 6 }).toBuffer(), m = await sharp(await uprightPhoto(b)).metadata()
    ok(m.width === 300 && m.height === 400 && !(m.orientation > 1), 'a photo lies on its side ' + JSON.stringify([m.width, m.height, m.orientation]))
    const p = await sharp({ create: { width: 400, height: 300, channels: 3, background: '#a33' } }).jpeg().toBuffer(); ok((await uprightPhoto(p)) === p, 'an upright photo was changed'); const j = Buffer.alloc(300, 1); ok((await uprightPhoto(j)) === j, 'no photo')
  }
}
{ // a group where only admins write
  real.user = { id: `${ME}:1@s.whatsapp.net` }; const G = '120363000000000001@g.us', wait0 = () => wait(20); let meta, err = null, asked = 0
  real.groupMetadata = async () => { asked++; if (err) throw err; return meta }
  const ppl = (admin, extra = {}) => ({ id: G, subject: 'News', announce: true, participants: [{ id: B, admin: 'admin' }, { id: `${ME}@s.whatsapp.net`, admin, ...extra }] })
  bot.testIn({ key: { remoteJid: G, id: 'G1', fromMe: false, participant: B }, pushName: 'N', messageTimestamp: at(), message: { conversation: 'news' } })
  meta = ppl(null); const r0 = bot.chatMsgs(G); await wait0(); const r1 = bot.chatMsgs(G); ok(r1.shut === 'admins' && r1.rev !== r0.rev && asked === 1, 'the box is open ' + JSON.stringify([r1.shut, asked]))
  ok(await bot.groupStop(G) === 'admins' && await bot.groupStop(A) === '', 'stop'); ok(await bot.forwardMsg(G, 'G1', [G], '').then(() => '', (e) => e.message) === 'shut', 'forwarded into it')
  bot.testGate.members({ id: G, participants: [{ id: B }], action: 'demote' }); ok(bot.chatMsgs(G).shut === 'admins', 'somebody else')
  bot.testGate.members({ id: G, participants: [`${ME}@s.whatsapp.net`], action: 'promote' }); ok(bot.chatMsgs(G).shut === '' && await bot.groupStop(G) === '', 'an admin may write')
  bot.testGate.members({ id: G, participants: [{ id: '9@lid', phoneNumber: `${ME}@s.whatsapp.net` }], action: 'demote' }); ok(bot.chatMsgs(G).shut === 'admins', 'demoted')
  bot.testGate.learn({ id: G, announce: false }); ok(bot.chatMsgs(G).shut === '', 'opened for all'); bot.testGate.learn({ id: G, announce: true }); ok(bot.chatMsgs(G).shut === 'admins', 'shut again'); bot.testGate.learn({ id: G, subject: 'Other' }); ok(bot.chatMsgs(G).shut === 'admins', 'a new name opens it')
  const H = '120363000000000002@g.us', I = '120363000000000003@g.us', K = '120363000000000004@g.us'
  meta = { ...ppl('superadmin'), id: H }; ok(await bot.groupStop(H) === '', 'the owner of the group')
  meta = { ...ppl(null), id: I, participants: [{ id: '55@lid', admin: 'admin' }] }; ok(await bot.groupStop(I) === '', 'stopped without being sure')
  err = Object.assign(new Error('forbidden'), { output: { statusCode: 403 } }); ok(await bot.groupStop(K) === 'left', 'left'); err = Object.assign(new Error('late'), { output: { statusCode: 408 } }); ok(await bot.groupStop('120363000000000005@g.us') === '', 'a slow line shuts a group')
  delete real.groupMetadata
}
{ // who saw my status
  const mine = async (id) => (await bot.statuses()).find((x) => x.id === id), post = (id, o = {}) => bot.testRun(sock, { key: { remoteJid: 'status@broadcast', id, fromMe: true, participant: ME + '@s.whatsapp.net' }, messageTimestamp: at(), message: { extendedTextMessage: { text: 'mine' } }, ...o })
  bot.testViewed('MY1', B, 1000); await post('MY1', { userReceipt: [{ userJid: C, readTimestamp: at() }, { userJid: A, receiptTimestamp: at() }] })
  let e = await mine('MY1'); ok(e?.me && e.views.map((x) => x.jid).join() === [C, B].join(), 'who saw it ' + JSON.stringify(e?.views))
  bot.testViewed('MY1', A, Date.now() + 5); bot.testViewed('MY1', A, 5); bot.testViewed('MY1', ME + '@s.whatsapp.net', 5); e = await mine('MY1'); ok(e.views.length === 3 && e.views[0].jid === A && e.views[0].name && e.views[0].t === undefined, 'once each, never myself ' + JSON.stringify(e.views))
  await bot.testRun(sock, { key: { remoteJid: 'status@broadcast', id: 'HV1', fromMe: false, participant: '94700000009@s.whatsapp.net' }, messageTimestamp: at(), message: { reactionMessage: { key: { remoteJid: 'status@broadcast', id: 'MY1', participant: ME + '@s.whatsapp.net', fromMe: true }, text: '💚' } } })
  e = await mine('MY1'); ok(e.views.length === 4 && e.views.find((x) => x.jid.startsWith('94700000009'))?.t === '💚' && e.likes.length === 1, 'a heart is a look too ' + JSON.stringify(e.views)); ok((await mine('ST1'))?.views === undefined, 'of somebody else')
}
{ // the search: saved under the hidden id, only their own name, a number nobody saved as a chat
  const find = async (q) => (await bot.search(q)).contacts.map((x) => x.name)
  bot.testContact({ id: '94770001111@s.whatsapp.net', lid: '777000111@lid' }); bot.testContact({ id: '777000111@lid', name: 'Nethmi Perera' })
  bot.testContact({ id: '888000222@lid', name: 'Sahan Only Lid' }); bot.testContact({ id: '94770003333@s.whatsapp.net', notify: 'Ruwan' }); bot.testContact({ id: '94770004444@s.whatsapp.net', name: 'Ruwani' })
  ok((await find('nethmi')).join() === 'Nethmi Perera', 'a name under the hidden id ' + await find('nethmi')); ok((await find('0770001111')).join() === 'Nethmi Perera', 'by number ' + await find('0770001111'))
  ok((await find('only lid')).length === 1, 'somebody without a known number'); ok((await find('ruwan')).join('|') === 'Ruwani|+94770003333 ~Ruwan', 'saved ones first ' + await find('ruwan')); ok((await find('zzzz')).length === 0, 'nobody')
}
{ // links with a picture, and links into a group
  const { linkInfo, readHead, inviteCode, firstLink } = await import('./linkcard.js'), { safeGet } = await import('./social.js')
  ok(inviteCode('see https://chat.whatsapp.com/AbCdEf1234567890123456?mode=x ok') === 'AbCdEf1234567890123456' && inviteCode('https://x.com/AbCdEf12345678') === '' && firstLink('a (www.zonara.lk/x).') === 'www.zonara.lk/x', 'finding links')
  const h = readHead(`<head><title>Old</title><meta content='Tom &amp; Jerry&#39;s &#x1F600;' property="og:title"><meta name=description content="a  b"><meta property="og:image" content="/p.jpg?a=1&amp;b=2"></head>`, 'https://z.lk/a/b')
  ok(h.title === "Tom & Jerry's 😀" && h.description === 'a b' && h.image === 'https://z.lk/p.jpg?a=1&b=2', 'the head of a page ' + JSON.stringify(h)); ok(readHead('', 'https://z.lk').title === '' && readHead('<meta property="og:image" content="javascript:x">', 'https://z.lk').image === '', 'an odd page')
  for (const u of ['http://127.0.0.1/', 'http://169.254.169.254/x', 'file:///etc/passwd']) ok((await linkInfo(u)) === null, 'looked inside the own network ' + u)
  const sharp = (await import('sharp').catch(() => null))?.default, jpg = sharp ? await sharp({ create: { width: 900, height: 470, channels: 3, background: '#a33' } }).jpeg().toBuffer() : Buffer.alloc(0)
  const page = async (u) => (u.endsWith('.jpg') ? new Response(jpg, { headers: { 'content-type': 'image/jpeg' } }) : new Response('<title>Zonara</title><meta property="og:description" content="Free songs"><meta property="og:image" content="/a.jpg">', { headers: { 'content-type': 'text/html; charset=utf-8' } }))
  ok((await linkInfo('https://z.lk/app', page))?.title === 'Zonara', 'a page'); ok(typeof safeGet === 'function', 'guard')
  const was = real.sendMessage; let went = null; real.sendMessage = async (j, c) => { went = c; return was(j, c) }
  await bot.sendText(A, 'get it https://z.lk/app now'); let m = (await bot.chatMsgs(A)).msgs.at(-1)
  ok(went.linkPreview?.title === 'Zonara' && went.linkPreview['matched-text'] === 'https://z.lk/app', 'sent without its card ' + JSON.stringify(went?.linkPreview?.title)); ok(m.lp?.t === 'Zonara' && m.lp.d === 'Free songs' && m.text === 'get it https://z.lk/app now' && (!sharp || m.lp.p === 2), 'its card in the chat ' + JSON.stringify(m.lp))
  if (sharp) ok((await bot.thumb(m.id))?.buf?.length > 500 && went.linkPreview.jpegThumbnail?.length > 100, 'its picture')
  await bot.sendText(A, 'https://z.lk/app', undefined, false); m = (await bot.chatMsgs(A)).msgs.at(-1); ok(went.linkPreview === null && !m.lp, 'the card was taken off'); await bot.sendText(A, 'no link'); ok(went.linkPreview === null, 'plain words')
  real.sendMessage = was
  put('LK1', { extendedTextMessage: { text: 'https://y.lk', matchedText: 'https://y.lk', title: 'Song', jpegThumbnail: new Uint8Array(sharp ? await sharp(jpg).resize(100).toBuffer() : 0), thumbnailDirectPath: '/x', mediaKey: new Uint8Array(32) } })
  m = (await bot.chatMsgs(A)).msgs.at(-1); ok(m.lp?.t === 'Song' && m.lp.u === 'https://y.lk', 'a link that came ' + JSON.stringify(m.lp)); await wait(60); m = (await bot.chatMsgs(A)).msgs.at(-1); ok(m.lp.p === 2, 'its sharp picture ' + JSON.stringify(m.lp))
  const code = 'AbCdEf1234567890123456', L = 'https://chat.whatsapp.com/' + code, GG = '120363000000000077@g.us'
  let info = { id: GG, subject: 'Zonara users', size: 212, participants: [{ id: B }], joinApprovalMode: false }, took = GG
  real.groupGetInviteInfo = async (c) => { if (c !== code) throw new Error('not-authorized'); return info }; real.groupAcceptInvite = async () => { if (took instanceof Error) throw took; return took }
  let g = await bot.inviteInfo(L); ok(g.name === 'Zonara users' && g.size === 212 && g.jid === '' && !g.ask, 'an invite ' + JSON.stringify(g))
  ok(await bot.inviteInfo('https://chat.whatsapp.com/ZZZZZZZZZZZZZZZZ').catch((e) => e.message) === 'gone' && await bot.inviteInfo('https://x.lk').catch((e) => e.message) === 'bad_link', 'a dead invite')
  took = undefined; g = await bot.joinByLink(L); ok(g.wait === true, 'an admin must say yes ' + JSON.stringify(g)); took = Object.assign(new Error('conflict'), { data: 409 }); g = await bot.joinByLink(L); ok(g.jid === GG, 'in it already'); took = new Error('x'); ok(await bot.joinByLink(L).catch((e) => e.message) === 'join_failed', 'refused')
  took = GG; g = await bot.joinByLink(L); ok(g.jid === GG && g.name === 'Zonara users' && bot.chatMsgs(GG).name === 'Zonara users', 'joined ' + JSON.stringify(g))
  info = { ...info, participants: [{ id: '5@lid', phoneNumber: `${ME}@s.whatsapp.net` }] }; ok((await bot.inviteInfo(L)).jid === GG, 'one is in it'); for (let i = 0; i < 20; i++) await bot.inviteInfo(L).catch(() => {}); ok(await bot.inviteInfo(L).catch((e) => e.message) === 'slow_down', 'asked again and again')
  delete real.groupGetInviteInfo; delete real.groupAcceptInvite
}
console.log(`CHAT ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
