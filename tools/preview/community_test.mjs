// The Community on the server: runs by itself (copied into server/bot), without a phone and without the internet.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import { EventEmitter } from 'node:events'; import { spawnSync } from 'node:child_process'
process.env.DATA_KEY ||= 'x'.repeat(40)
const { initZen, zenApp, zenAdmin, zenForget, zenPeople } = await import('./zenchat.js'), { initMusic, musicApp, musicForget } = await import('./music.js'), { communityAdmin } = await import('./community.js')
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'com-')), knocks = []
const send = (res, c, o) => { res.c = c; res.j = o }
const ctx = { send, accountEmail: (a) => a + '@t.lk', notify: (a, t, x) => knocks.push([a, t, x]), tellAdmins() {}, musicOpen: () => true }
initZen(dir, ctx); initMusic(dir, ctx, zenPeople)
let bad = 0, n = 0
const ok = (v, what) => { n++; if (!v) { bad++; console.log('COMMUNITY-FAIL ' + what) } }
const run = async (f, acc, p, body, post) => { const res = new EventEmitter(); let file = null; await f({ method: post ? 'POST' : 'GET' }, res, new URL('http://x/api/' + p), { phone: 'ph-' + acc, ...body }, { acc, sendFile: (x) => { file = x } }); return { c: res.c, j: res.j, file } }
const mu = (acc, p, b = {}, post = true) => run(musicApp, acc, 'music/' + p, b, post), get = (acc, p, b = {}) => mu(acc, p, b, false)
const fr = (acc, p, b = {}, post = true) => run((a, r, u, o, x) => zenApp(a, r, u, o, { ...x, music: true }), acc, 'friends/' + p, b, post)
const ad = async (body, post = true, p = '/admin/community') => { const res = {}; let file = null; await communityAdmin({ method: post ? 'POST' : 'GET' }, res, new URL('http://x' + p), body, (x) => { file = x }); return { c: res.c, j: res.j, file } }
const za = async (body) => { const res = {}; await zenAdmin({ method: 'POST' }, res, new URL('http://x/admin/zen'), body, () => {}); return res }
const id = {}
for (const a of ['nethmi', 'kavindu', 'sachini', 'dilan', 'tharu5']) { const r = await fr(a, 'join', { name: a, adult: true }); id[a] = r.j?.me?.id; ok(r.c === 200, 'name ' + a + ' ' + JSON.stringify(r.j)) }
{ // the profile: the name once in 7 days, and the page is told when it is free again
  let p = (await fr('dilan', 'me', {}, false)).j.me; ok(p.nameNext === 0, 'a new name is free to change')
  p = await fr('dilan', 'join', { name: 'dilan_lk' }); ok(p.c === 200 && p.j.me.name === 'dilan_lk' && p.j.me.nameNext > Date.now() + 6.9 * 864e5, 'changed, next in 7 days ' + JSON.stringify(p.j))
  ok((await fr('dilan', 'join', { name: 'dilan_x' })).j.error === 'name_soon' && (await fr('dilan', 'me', {}, false)).j.me.name === 'dilan_lk', 'not twice in 7 days')
}
let r = await get('nethmi', 'community')
ok(r.j.channels.length === 6 && !r.j.member && r.j.members === 0, 'home')
ok((await mu('nethmi', 'community/send', { ch: 'general', text: 'hi' })).c === 403, 'write without joining')
for (const a of ['nethmi', 'kavindu', 'sachini', 'dilan', 'tharu5']) await mu(a, 'community/join')
r = await get('nethmi', 'community'); ok(r.j.member && r.j.members === 5 && r.j.faces.length === 5 && !JSON.stringify(r.j).includes('t.lk'), 'joined')
ok((await mu('nethmi', 'community/send', { ch: 'news', text: 'hello' })).j.error === 'read_only', 'news is only for the team')
const m1 = (await mu('nethmi', 'community/send', { ch: 'general', text: 'Good evening all' })).j.msg; ok(m1?.k === 'text' && m1.me, 'text')
ok((await mu('nethmi', 'community/send', { ch: 'general', text: 'Good evening all' })).j.error === 'again', 'twice')
ok((await mu('nethmi', 'community/send', { ch: 'general', text: 'join https://chat.whatsapp.com/abc' })).j.error === 'no_link', 'group link')
ok((await mu('nethmi', 'community/send', { ch: 'general', text: 'call me 077 123 4567' })).j.error === 'no_link', 'number')
ok((await mu('nethmi', 'community/send', { ch: 'general', text: 'fuck you' })).j.error === 'bad_word', 'bad word')
r = await get('kavindu', 'community'); ok(r.j.channels.find((c) => c.id === 'general').new === 1 && r.j.channels[1].last.name === 'nethmi', 'unread')
r = await get('kavindu', 'community/chat', { ch: 'general' }); ok(r.j.msgs.length === 1 && r.j.people[id.nethmi].name === 'nethmi' && r.j.write && !r.j.people[id.nethmi].pub, 'chat')
r = await get('kavindu', 'community'); ok(r.j.channels[1].new === 0, 'read')
const song = { id: 'abcdefghijk', title: 'Night drive', artist: 'A', thumb: 'https://i.ytimg.com/vi/x/mq.jpg', ms: 200000 }
const m2 = (await mu('kavindu', 'community/send', { ch: 'general', song, re: m1.id })).j.msg; ok(m2.k === 'song' && m2.song.title === 'Night drive' && m2.re.name === 'nethmi', 'song')
// waits until something is new
const after = m2.seq, w = get('sachini', 'community/chat', { ch: 'general', after, wait: 20, sig: (await get('sachini', 'community/chat', { ch: 'general' })).j.sig }), t0 = Date.now()
setTimeout(() => mu('nethmi', 'community/like', { ch: 'general', mid: m2.id, e: '🔥' }), 150)
r = await w; ok(Date.now() - t0 < 3000 && r.j.msgs[0]?.likes?.[0]?.n === 1 && !r.j.msgs[0].likes[0].me, 'wakes for a heart')
await mu('nethmi', 'community/like', { ch: 'general', mid: m2.id, e: '🔥' }); r = await get('nethmi', 'community/chat', { ch: 'general' }); ok(!r.j.msgs[1].likes, 'like taken back')
ok((await mu('nethmi', 'community/like', { ch: 'general', mid: m2.id, e: '<b>' })).c === 400, 'strange like')
// rights
ok((await mu('dilan', 'community/delete', { ch: 'general', mid: m1.id })).c === 403 && (await mu('dilan', 'community/pin', { ch: 'general', mid: m1.id })).c === 403 && (await mu('dilan', 'community/quiet', { ch: 'general', mid: m1.id })).c === 403, 'nobody else may delete, pin or quiet')
r = await ad({ act: 'say', ch: 'news', text: 'Zonara 1.3 is here', pin: true }); ok(r.c === 200 && r.j.msgs[0].who.name === 'Shamzzz' && r.j.pin, 'team writes')
r = await get('dilan', 'community/chat', { ch: 'news' }); ok(r.j.pin?.text === 'Zonara 1.3 is here' && r.j.people.team.role === 'team' && !r.j.write, 'pinned')
r = await ad({ act: 'role', name: 'sachini', role: 'helper' }); ok(r.j.roles[0]?.name === 'sachini', 'helper')
ok((await mu('sachini', 'community/quiet', { ch: 'general', mid: m1.id, hours: 500 })).c === 200 && (await mu('nethmi', 'community/send', { ch: 'general', text: 'again me' })).j.error === 'com_out', 'quiet')
ok((await ad({}, false)).j.out[0].out < Date.now() + 25 * 3600e3, 'a helper only for a day')
ok((await mu('sachini', 'community/delete', { ch: 'news', mid: (await get('sachini', 'community/chat', { ch: 'news' })).j.msgs[0].id })).c === 403, 'a helper cannot delete the team')
await ad({ act: 'free', name: 'nethmi' })
// photo and voice are made again, and a stranger's file name opens nothing
if (spawnSync('ffmpeg', ['-version']).status === 0) {
  spawnSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'color=red:s=320x200', '-frames:v', '1', '-y', dir + '/a.jpg']); spawnSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'sine=d=2', '-y', dir + '/a.m4a'])
  const ph = (await mu('dilan', 'community/send', { ch: 'music', image: fs.readFileSync(dir + '/a.jpg', 'base64'), text: 'look' })).j.msg, vo = (await mu('dilan', 'community/send', { ch: 'music', audio: fs.readFileSync(dir + '/a.m4a', 'base64'), secs: 2 })).j.msg
  ok(ph?.k === 'photo' && vo?.k === 'voice', 'photo and voice'); ok((await get('tharu5', 'community/file', { ch: 'music', mid: ph.id })).file?.mime === 'image/jpeg' && (await get('tharu5', 'community/file', { ch: 'general', mid: ph.id })).c === 404, 'file')
  ok((await ad({ mid: ph.id }, false, '/admin/community/file')).file?.data?.length > 100, 'file for Shamar')
}
ok((await mu('dilan', 'community/send', { ch: 'music', image: Buffer.alloc(500, 65).toString('base64') })).c === 400, 'not a picture')
// block and reports
await fr('tharu5', 'block', { user: id.kavindu }); r = await get('tharu5', 'community/chat', { ch: 'general' }); ok(!r.j.msgs.some((m) => m.from === id.kavindu), 'blocked people are not seen')
await fr('tharu5', 'block', { user: id.kavindu, on: false })
for (const a of ['nethmi', 'sachini', 'dilan']) ok((await fr(a, 'report', { user: id.kavindu, mid: m2.id, why: 'spam' })).c === 200, 'report ' + a)
r = await get('tharu5', 'community/chat', { ch: 'general' }); ok(r.j.msgs.find((m) => m.id === m2.id).k === 'hidden', 'three reports hide it')
r = await za({ act: 'dismiss', id: (await za({})).j.reports[0].id }); ok((await get('tharu5', 'community/chat', { ch: 'general' })).j.msgs.find((m) => m.id === m2.id).k === 'song', 'Shamar gives it back')
await za({ act: 'ban', user: id.kavindu }); r = await get('tharu5', 'community/chat', { ch: 'general' }); ok(r.j.msgs.find((m) => m.id === m2.id).k === 'gone' && (await get('kavindu', 'community')).c === 403, 'put out')
// a Jam for everybody
const jam = (await mu('dilan', 'jam/start', { songs: [song], all: true })).j.jam; r = await get('tharu5', 'jams'); ok(r.j.jams[0]?.id === jam.id && r.j.jams[0].all, 'open Jam'); ok((await mu('tharu5', 'jam/join', { jam: jam.id })).c === 200, 'into the open Jam')
await mu('dilan', 'jam/act', { jam: jam.id, act: 'perms', open: false }); ok((await mu('nethmi', 'jam/join', { jam: jam.id })).c === 404, 'closed again')
// members, a name in a message, leaving, deleting the account
r = await get('nethmi', 'community/members', { q: 'th' }); ok(r.j.people.map((p) => p.name).sort().join() === 'nethmi,tharu5', 'members search'); r = await get('nethmi', 'community/members'); ok(r.j.people[0].role === 'helper', 'helpers first')
const m3 = (await mu('dilan', 'community/send', { ch: 'general', text: 'hello @nethmi' })).j.msg; ok(m3, 'name in it')
await mu('nethmi', 'community/leave'); ok(!(await get('nethmi', 'community')).j.member, 'left')
musicForget('dilan'); zenForget('dilan'); r = await get('tharu5', 'community/chat', { ch: 'general' }); ok(!r.j.msgs.some((m) => m.from === id.dilan), 'deleted account')
for (let i = 0, slow = 0; i < 9; i++) { const x = await mu('tharu5', 'community/send', { ch: 'general', text: 'number ' + 'abcdefghi'[i] }); if (x.c === 429) slow++; if (i === 8) ok(slow > 0, 'too fast') }
fs.rmSync(dir, { recursive: true, force: true })
console.log(`COMMUNITY ${n} checks, ${bad} wrong`); process.exit(bad ? 1 : 0)
