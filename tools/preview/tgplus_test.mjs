// The extra things of a person's own Telegram account, with a made-up Telegram (copied into server/bot).
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import crypto from 'node:crypto'
process.env.DATA_KEY ||= 'x'.repeat(40)
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tgp-'))
let bad = 0, n = 0; const ok = (v, what) => { n++; if (!v) { bad++; console.log('TG-FAIL ' + what) } }
const wait = (ms = 30) => new Promise((r) => setTimeout(r, ms)), T = () => Math.floor(Date.now() / 1000)
const cls = (name) => class { constructor(a) { Object.assign(this, a); this.className = name } }
const calls = [], did = (k) => calls.filter((c) => c[0] === k)
const user = (id, firstName, more = {}) => ({ className: 'User', id, firstName, ...more })
const people = { 11: user(11, 'Kasun', { contact: true, status: { className: 'UserStatusOffline', wasOnline: T() - 500 } }), 12: user(12, 'Stranger'), 13: user(13, 'Wrote'), 14: user(14, 'Nimali', { contact: true }), 777: user(777, 'Bot', { bot: true }) }
const chats = [['11', people[11], 'user'], ['12', people[12], 'user'], ['13', people[13], 'user'], ['14', people[14], 'user'], ['777', people[777], 'user'], ['-100500', { className: 'Channel', id: 500, title: 'Big group' }, 'group'], ['-60', { className: 'Chat', id: 60, title: 'Old group' }, 'group']]
const hist = { 11: [], 12: [], 13: [{ id: 1, out: true, message: 'hey', date: T() - 9e5 }], '-100500': [] }
let events = [], nextId = 100, dead = false
class TelegramClient {
  constructor() { this.connected = true; this.session = { save: () => 'S' } }
  async connect() { if (dead) throw Object.assign(new Error('x'), { errorMessage: 'AUTH_KEY_UNREGISTERED' }) }
  async destroy() { calls.push(['destroy']) }
  addEventHandler(f, e) { events.push([f, e]) } removeEventHandler(f) { events = events.filter((x) => x[0] !== f) }
  async getDialogs() { return chats.map(([id, entity, k]) => ({ id, entity, inputEntity: entity, title: entity.title || entity.firstName, isUser: k === 'user', isGroup: k === 'group', date: id === '-60' ? T() - 200 * 86400 : T(), message: {} })) }
  async getEntity(e) { return e } async getInputEntity(e) { return e }
  async getMessages(p, a) { if (a.search) return [{ id: 5, peerId: { userId: 11 }, sender: people[11], message: 'found ' + a.search, date: T() }]; const l = hist[p?.className === 'Channel' ? '-100' + p.id : p?.id] || []; if (a.fromUser) { const o = l.filter((m) => m.out); return o } return a.ids ? l.filter((m) => a.ids.includes(m.id)) : [...l].reverse().slice(0, a.limit) }
  async sendMessage(p, a) { const m = { id: ++nextId, out: true, message: a.message, date: T(), peerId: { userId: p.id } }; calls.push(['send', p.id, a]); if (!a.schedule) (hist[p.id] ||= []).push(m); return m }
  async sendFile(p, a) { calls.push(['file', p.id, { ...a, bytes: fs.readFileSync(a.file).length }]) }
  async downloadMedia(m) { calls.push(['load', m.id]); return Buffer.from('MEDIA-' + (m.id || 'story')) }
  async deleteMessages(p, ids, a) { calls.push(['delete', p.id, ids, a]); for (const k in hist) hist[k] = hist[k].filter((m) => !ids.includes(m.id)) }
  async editPeerFolders(p, f) { calls.push(['folder', p.id, f]) } async updateNotifySettings(p, a) { calls.push(['mute', p.id, a.muteUntil]) }
  async markAsRead(p) { calls.push(['read', p.id]) } async block(p) { calls.push(['block', p.id]) }
  async sendReaction(p, m, r) { calls.push(['react', m, r]) } async editMessage(p, a) { calls.push(['edit', a]) } async forwardMessages(p, a) { calls.push(['forward', p.id, a]) }
  async leaveChannel(p) { calls.push(['leave', p.id]) } async getScheduledMessages() { return [{ id: 3, message: 'later', date: T() + 900 }] } async deleteScheduledMessages(p, i) { calls.push(['unplan', i]) }
  async getAllStories() { return { users: [people[11]], chats: [], peerStories: [{ peer: { userId: 11 }, maxReadId: 0, stories: [{ id: 9, date: T(), media: {} }] }] } }
  async getPeerStories() { return { stories: { stories: [{ id: 9, date: T(), caption: 'Beach', media: { photo: {} } }] } } }
  async getStoriesByID() { return { stories: [{ id: 9, media: { photo: {} } }] } }
  async invoke(r) { calls.push(['invoke', r.className, r]); const nu = user(55, 'New one', { username: 'newone' }), nc = { className: 'Channel', id: 900, title: 'News', broadcast: true }
    if (r.className === 'ResolvePhone') { if (r.phone !== '94771234567') throw Object.assign(new Error('x'), { errorMessage: 'PHONE_NOT_OCCUPIED' }); return { peer: { className: 'PeerUser', userId: 55 }, users: [nu], chats: [] } }
    if (r.className === 'ResolveUsername') return { peer: { className: 'PeerUser', userId: 55 }, users: [nu], chats: [] }
    if (r.className === 'Search') return { myResults: [{ className: 'PeerUser', userId: 55 }], results: [{ className: 'PeerUser', userId: 55 }, { className: 'PeerChannel', channelId: 900 }], users: [nu], chats: [nc] }
    if (r.className === 'GetFullUser') return { fullUser: { about: 'Hello there', commonChatsCount: 2 } }; if (r.className === 'GetFullChannel') return { fullChat: { about: 'All of us', participantsCount: 321 } }
    if (r.className === 'TranslateText') return { result: [{ text: 'Hello' }] }; if (r.className === 'GetOutboxReadDate') return { date: 1766900000 }; if (r.className === 'GetMessageReadParticipants') return [{ userId: 11, date: 1766900000 }] }
}
const M = Object.fromEntries(['ToggleDialogPin', 'GetFullChat', 'TranslateText', 'GetOutboxReadDate', 'GetMessageReadParticipants', 'DeleteChatUser'].map((k) => [k, cls(k)]))
const lib = { TelegramClient, StringSession: class {}, NewMessage: cls('new'), Raw: cls('raw'), Api: { messages: M, contacts: { Search: cls('Search'), ResolvePhone: cls('ResolvePhone'), ResolveUsername: cls('ResolveUsername') }, users: { GetFullUser: cls('GetFullUser') }, channels: { GetFullChannel: cls('GetFullChannel') }, InputDialogPeer: cls('InputDialogPeer'), InputUserSelf: cls('self'), ReactionEmoji: cls('emoji'), auth: { LogOut: cls('LogOut') } } }
const { initTgUser, tgUserApp, tgUserAdmin, startTgPlus, tgPlus } = await import('./tguser.js'), { writeSecure } = await import('./vault.js')
initTgUser(dir, lib); tgUserAdmin({ apiId: 1, apiHash: 'a'.repeat(32) })
const acc = 'acc-' + 'a'.repeat(40), id = 'a'.repeat(16), secret = 'b'.repeat(64), push = []; let paid = true
const file = path.join(dir, 'tg-users', `u-${id}.json`), put = () => writeSecure(file, { hash: crypto.createHash('sha256').update(secret).digest('hex'), session: 'S', name: 'Me', acc }); put()
startTgPlus({ allowed: () => paid, notify: (a, t, x) => push.push([t, x]) })
const call = async (p, body = {}, who = acc, tok = `${id}.${secret}`) => { let r = {}; await tgUserApp({ method: 'POST', headers: { 'x-tgu': tok } }, {}, new URL('http://x/api/tgu/' + p), body, { send: (_, c, j) => { r = { c, j } }, sendFile: async (f) => { r = { c: 200, f } }, can: paid, limited: () => false, acc: who }); return r }
const fire = async (k, x) => { for (const [f, e] of events) if (e.className === k) await f(k === 'new' ? { message: x } : x); await wait(5) }
const come = (from, message, more = {}) => { const m = { id: ++nextId, peerId: { userId: from }, message, date: T(), sender: people[from], ...more }; (hist[from] ||= []).push(m); return fire('new', m).then(() => m) }

ok((await call('plus', {}, 'acc-' + 'c'.repeat(40))).c === 401 && (await call('plus', {}, acc, `${id}.${'c'.repeat(64)}`)).c === 401, 'somebody else opens it')
ok((await call('plus')).j.set.deleted === true && events.length === 2 && tgPlus.size() === 1, 'not connected')
// deleted, with its photo; edited; a reaction is no edit; own messages are not kept
const a = await come(11, 'secret words', { photo: {}, file: { size: 10 } }); await fire('raw', { className: 'UpdateDeleteMessages', messages: [a.id, 99999] })
let r = await call('log', { tab: 'deleted' }); ok(r.j.list.length === 1 && r.j.list[0].t.includes('secret words') && r.j.list[0].n === 'Kasun' && r.j.list[0].f?.k === 'photo', 'deleted ' + JSON.stringify(r.j))
ok((await call('file', { f: r.j.list[0].f.id })).f?.data.toString() === 'MEDIA-' + a.id, 'the photo of a deleted message'); ok((await call('file', { f: 's:../../x' })).c === 404, 'odd file name')
ok(!fs.readdirSync(path.join(dir, 'tg-users', 'm-' + id)).some((f) => fs.readFileSync(path.join(dir, 'tg-users', 'm-' + id, f), 'utf8').includes('MEDIA')), 'saved without encryption')
const b = await come(11, 'old text'); await fire('raw', { className: 'UpdateEditMessage', message: { ...b, message: 'old text' } }); await fire('raw', { className: 'UpdateEditMessage', message: { ...b, message: 'new text' } })
r = await call('log', { tab: 'edits' }); ok(r.j.list.length === 1 && r.j.list[0].old === 'old text' && r.j.list[0].t === 'new text', 'edited')
const own = { id: ++nextId, out: true, peerId: { userId: 11 }, message: 'mine', date: T() }; await fire('new', own); await fire('raw', { className: 'UpdateDeleteMessages', messages: [own.id] }); ok((await call('log', { tab: 'deleted' })).j.list.length === 1, 'own deleted message was kept')
hist[11] = [{ id: a.id - 1, message: 'first', date: T() }, ...hist[11].filter((m) => m.id !== a.id)]; r = await call('chat', { chat: '11', read: true }); ok(r.j.msgs[1].x === 1 && r.j.msgs[1].t.includes('secret') && r.j.msgs.length === 3 && did('read').length === 1, 'chat page ' + JSON.stringify(r.j.msgs))
await call('plus', { set: { ghost: true, bad: true, deleted: 'x' } }); await call('chat', { chat: '11', read: true }); ok(did('read').length === 1, 'ghost mode told that it was read')
// view once
const v = await come(11, '', { photo: {}, media: { ttlSeconds: 10 }, file: { size: 5 } }); r = await call('log', { tab: 'once' }); ok(r.j.list.length === 1 && r.j.list[0].f.k === 'photo' && push.some((p) => p[0] === 'View once saved') && did('load').some((c) => c[1] === v.id), 'view once')
// online
ok((await call('watch', { chat: '11' })).j.list[0].on === false && (await call('watch', { chat: '-100500' })).c === 400, 'watch'); push.length = 0
await new Promise((q) => setTimeout(q, 5)); await fire('raw', { className: 'UpdateUserStatus', userId: 11, status: { className: 'UserStatusOnline', expires: T() + 300 } })
r = await call('online'); ok(r.j.list[0].on && r.j.list[0].log.length === 1, 'online'); await fire('raw', { className: 'UpdateUserStatus', userId: 11, status: { className: 'UserStatusOffline', wasOnline: T() } }); ok((await call('online')).j.list[0].on === false, 'offline')
await tgPlus.look(); ok((await call('watch', { chat: '11', off: true })).j.list.length === 0, 'not watched any more')
// words, in a group too
await call('words', { words: ['Zonara', 'x', 'zonara '] }); push.length = 0
await fire('new', { id: ++nextId, peerId: { channelId: 500 }, fromId: { userId: 13 }, sender: people[13], chat: { title: 'Big group' }, message: 'is ZONARA good', date: T() }); r = await call('words'); ok(r.j.words.length === 1 && r.j.list.length === 1 && r.j.list[0].g === 'Big group' && push.length === 1, 'word ' + JSON.stringify(r.j))
// answers
await call('auto', { auto: { on: true, text: 'Busy now', from: '', to: '', rules: [{ w: 'Price', t: 'Rs. 500' }, { w: '', t: 'x' }] } }); calls.length = 0
await come(11, 'just wrote to him'); await come(14, 'hello'); await come(14, 'hello again'); ok(did('send').length === 1 && did('send')[0][2].message === 'Busy now', 'busy answer ' + did('send').length)
await come(13, 'what is the price'); ok(did('send').length === 2 && did('send')[1][2].message === 'Rs. 500', 'word answer'); await come(777, 'price'); ok(did('send').length === 2, 'answered a bot')
await call('auto', { auto: { on: false } })
// strangers
await call('plus', { set: { strangers: true } }); calls.length = 0; await come(12, 'buy followers'); await come(12, 'again'); await come(13, 'hi'); r = await call('strangers'); ok(r.j.list.length === 1 && r.j.list[0].cnt === 2 && did('folder').length === 1 && did('mute').length === 1, 'strangers ' + JSON.stringify(r.j))
await call('strangers', { chat: '12', act: 'allow' }); ok(did('folder').at(-1)[2] === 0 && (await call('strangers')).j.list.length === 0 && (await call('strangers', { chat: '11', act: 'block' })).c === 404, 'allow')
// writing
calls.length = 0; ok((await call('say', { chat: '11', text: 'later', at: Date.now() + 9e5 })).j.planned && did('send')[0][2].schedule > T() && (await call('say', { chat: '11', text: 'x', at: 5 })).c === 400, 'planned')
await call('say', { chat: '11', text: 'poof', boom: 5 }); await tgPlus.blow(); ok(!did('delete').length, 'too early'); const real = Date.now; Date.now = () => real() + 6000; await tgPlus.blow(); Date.now = real; ok(did('delete').length === 1 && did('delete')[0][3].revoke === true, 'self-destruct')
await call('forward', { chat: '11', ms: [b.id], to: '13', hide: true }); ok(did('forward')[0][1] === 13 && did('forward')[0][2].dropAuthor === true, 'forward')
await call('react', { chat: '11', m: b.id, e: '🔥' }); await call('edit', { chat: '11', m: b.id, text: 'z' }); await call('del', { chat: '11', ms: [b.id], all: true }); ok(did('react')[0][2][0].emoticon === '🔥' && did('edit')[0][1].text === 'z' && did('delete').at(-1)[3].revoke, 'react, edit, delete')
await fire('raw', { className: 'UpdateDeleteMessages', messages: [b.id] }); ok(!(await call('log', { tab: 'deleted' })).j.list.some((x) => x.m === b.id), 'deleted by myself is no news')
await call('media', { chat: '11', data: Buffer.alloc(200).toString('base64'), name: '../../a b.pdf', doc: true }); ok(path.basename(did('file')[0][2].file) === 'a b.pdf' && did('file')[0][2].bytes === 200 && !fs.existsSync(did('file')[0][2].file), 'file')
ok((await call('translate', { chat: '11', m: 5, lang: 'en' })).j.text === 'Hello' && (await call('read', { chat: '11', m: 5 })).j.at === 1766900000000 && (await call('read', { chat: '-100500', m: 5 })).j.list[0].n === 'Kasun', 'translate, read')
ok((await call('planned', { chat: '11' })).j.list.length === 1 && (await call('search', { q: 'abc' })).j.list[0].t === 'found abc', 'planned list, search')
r = await call('stories'); ok(r.j.list[0].n === 'Kasun' && r.j.list[0].new, 'stories'); r = await call('story', { chat: '11' }); ok(r.j.list[0].f.id === 'y:11:9' && (await call('file', { f: 'y:11:9' })).f?.data.length > 3, 'story')
r = await call('cleaner', { days: 90 }); ok(r.j.list.length === 1 && r.j.list[0].c === '-60', 'cleaner ' + JSON.stringify(r.j)); ok((await call('leave', { chats: ['-60', '11'] })).j.n === 1, 'leave')
hist['-100500'].push({ id: 7001, out: true }, { id: 7002, out: false }); ok((await call('wipe', { chat: '-100500' })).j.n === 1 && (await call('wipe', { chat: '11' })).c === 400, 'wipe')
// somebody new, the profile, and what holding a chat does
r = await call('find', { q: 'new' }); ok(r.j.list.length === 2 && r.j.list[0].c === '55' && r.j.list[1].c === '-100900' && r.j.list[1].type === 'channel', 'find ' + JSON.stringify(r.j))
ok((await call('find', { q: '+94 77 123 4567' })).j.list[0].u === 'newone' && (await call('find', { q: '0771234567' })).j.message === 'Nobody was found.' && (await call('find', { q: 'https://t.me/newone' })).j.list.length === 1 && did('invoke').at(-1)[2].username === 'newone', 'find a number, a link')
ok((await call('say', { chat: '55', text: 'hi' })).c === 200, 'write to somebody new')
r = await call('info', { chat: '55' }); ok(r.j.ok === true && r.j.ver === false && r.j.about === 'Hello there' && r.j.same === 2 && r.j.u === 'newone', 'info ' + JSON.stringify(r.j)); ok((await call('info', { chat: '-100500' })).j.cnt === 321, 'info of a group')
calls.length = 0; for (const a of ['read', 'mute', 'unmute', 'archive', 'unarchive', 'pin', 'unpin']) ok((await call('mark', { chat: '11', act: a })).c === 200, 'mark ' + a)
ok(did('read').length === 1 && did('mute').map((x) => x[2]).join() === '2147483647,0' && did('folder').map((x) => x[2]).join() === '1,0' && did('invoke').map((x) => x[2].pinned).join() === 'true,false' && (await call('mark', { chat: '11', act: 'x' })).c === 400, 'mark')
ok((await call('search', { chat: '11', q: 'abc' })).j.list.length === 1 && (await call('search', { chat: '999', q: 'abc' })).c === 404, 'search in one chat')
r = await call('stats', { days: 7 }); ok(r.j.got > 5 && r.j.top[0].n && r.j.days.length === 1, 'stats')
for (const p of tgPlus.WHAT) for (const o of [{}, { chat: '__proto__', tab: '__proto__', m: -1 }, { chat: {}, auto: { rules: 'x' }, words: {}, chats: 'x', ms: 'x', set: [] }, { chat: '11', m: 'x', e: {}, text: {}, at: 'x', to: null }]) { const x = await call(p, o); ok(x.c && x.c !== 500 && x.c !== 502, `${p} breaks with ${JSON.stringify(o)}: ${x.c} ${JSON.stringify(x.j).slice(0, 90)}`) }
// it stays after a restart, and ends with the package, with a log out and when Telegram ends it
await call('plus', { set: { ghost: true } }); tgPlus.stop(id); ok(events.length === 0 && (await call('plus')).j.set.ghost === true && (await call('log', { tab: 'edits' })).j.list.length === 1, 'forgotten after a restart')
paid = false; await tgPlus.round(() => []); ok(tgPlus.size() === 0 && (await call('log')).c === 403, 'goes on without a package'); paid = true
await call('plus'); await call('logout'); ok(!fs.readdirSync(path.join(dir, 'tg-users')).some((f) => f.includes(id)), 'log out leaves something: ' + fs.readdirSync(path.join(dir, 'tg-users')))
put(); dead = true; ok((await call('plus')).c === 401 && !fs.existsSync(file), 'a login that Telegram ended')
console.log(`TELEGRAM ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
