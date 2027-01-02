// What is trending in Zonara Music: it moves with the hours, one person alone puts nothing there, and nobody's name comes with it.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
process.env.DATA_KEY ||= 'ab'.repeat(32); let plus = 0; const real = Date.now.bind(Date); Date.now = () => real() + plus
const { initMusic, musicApp, musicForget, musicAdmin } = await import('./music.js')
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mus-')), send = (res, c, o) => { res.c = c; res.j = o }
const people = { of: () => null, byId: () => null, accOf: () => '', face: () => null, follows: () => false, blockedPair: () => false, reportFiles: () => [], reportsFrom() {} }
let bad = 0, n = 0; const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
initMusic(dir, { send, accountEmail: (a) => a + '@t.lk', notify() {}, tellAdmins() {} }, people)
const run = async (acc, p, b) => { const r = {}; await musicApp({ method: b ? 'POST' : 'GET' }, r, new URL('http://x/api/music/' + p), b || {}, { acc }); return r }
const song = (i) => ({ id: ('song' + i).padEnd(11, 'x'), title: 'S' + i, artist: 'A' + i, thumb: 'https://lh3.googleusercontent.com/x', ms: 200000 })
const MIN = 60_000, H = 60 * MIN
const hear = (acc, i, min = 3) => run(acc, 'heard', { items: [{ song: song(i), ms: min * MIN }], playing: false })
const top = async () => { plus += 61_000; const r = await run('z', 'trend'); ok(r.c === 200, 'answers'); return r.j.songs.map((s) => s.title) }
ok((await run('', 'trend')).c === 401, 'only with a login')
ok(!(await top()).length, 'empty at first')
await hear('a', 1); ok(!(await top()).length, 'one person alone puts nothing there')
await hear('b', 1); ok((await top()).join() === 'S1', 'two do')
plus += 10 * MIN
await hear('a', 2); await hear('b', 2); await hear('c', 2); ok((await top()).join() === 'S2,S1', 'three are more than two')
const r = await run('z', 'trend'); ok(!/"by"|"a"|@t\.lk/.test(JSON.stringify(r.j)), 'only songs, never who')
// one person who plays the same song all day does not carry it
for (let i = 0; i < 8; i++) { plus += 6 * MIN; await hear('a', 1, 5) }
ok((await top())[0] === 'S2', 'on repeat counts only a little more')
// hours later other songs are there
plus += 9 * H; for (const x of ['a', 'b', 'c', 'd']) await hear(x, 3); ok((await top())[0] === 'S3', 'the new one is first')
plus += 60 * H; await hear('a', 4); await hear('b', 4); ok((await top()).join() === 'S4', 'the old ones are gone')
musicForget('b'); ok(!(await top()).length, 'an account that was deleted counts no more')
plus += 10 * MIN; await hear('c', 4); await hear('a', 4); ok((await top()).join() === 'S4', 'again two')
const q = {}; musicAdmin({ method: 'POST' }, q, new URL('http://x/admin/music'), { email: 'c@t.lk', off: true }); ok(!(await top()).length, 'somebody who was taken out for cheating does not count')
for (let i = 0; i < 60; i++) { plus += 5 * MIN; await hear('d', 100 + i); await hear('e', 100 + i) }
ok((await top()).length === 40, 'forty at most')
// a song on the profile
people.byId = (id) => id === 'ub' ? { id: 'ub', priv: closed } : id === 'ua' ? { id: 'ua' } : null
people.of = (acc) => people.byId('u' + acc); people.accOf = (id) => id.slice(1)
let closed = false, follows = false; people.follows = () => follows
const put = await run('b', 'mysong', { song: song(7), at: 42000.4 }); ok(put.c === 200 && put.j.mine.at === 42000, 'a song is put on the profile')
const look = async (acc) => (await run(acc, 'person', { u: 'ub' })).j
ok((await look('a')).mine?.song.title === 'S7', 'others see it')
closed = true; ok((await look('a')).mine === null, 'not when the profile is private')
follows = true; ok((await look('a')).mine?.at === 42000, 'a follower does')
closed = false; follows = false
ok((await run('b', 'mysong', { song: { id: '<x>', title: 'no' } })).c === 400, 'a broken song is not taken')
ok((await look('b')).mine, 'the one before stays')
ok((await run('b', 'mysong', { song: null })).j.mine === null && (await look('a')).mine === null, 'it can be taken away')
console.log(bad ? `MUSIC FAILED: ${bad} of ${n}` : `MUSIC PASSED: ${n} checks, 0 bad`); process.exit(bad ? 1 : 0)
