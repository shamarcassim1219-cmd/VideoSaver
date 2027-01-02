// =====================================================================
//  Zane Music: who listens most (Boards), what friends listen to now, and listening together (Jam).
//  The songs never touch this server: they go straight to the phones. People, names, photos, follow, block, report and the
//  private messages are zenchat.js (`Z.people`); an account never leaves this file, only the public id.
//  Data: <data dir>/music/state (encrypted, vault.js). What somebody listens to now and the Jams are only in memory.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { readSecure, writeSecure } from './vault.js'
import { hasBadWord } from './badwords.js'
import { initCommunity, communityApp, communityForget } from './community.js'

const MIN = 60_000, HOUR = 3600_000, DAY = 86400_000, LK = 5.5 * HOUR
export const CATS = ['all', 'si', 'love', 'night', 'jam']
// against cheating: a day has only so many hours of listening, and one song only so much of them
const DAY_MAX = 12 * HOUR, SONG_DAY = 40 * MIN
const NOW_MS = 4 * MIN                     // no news from the phone for this long: not listening any more
const JAM = { people: 20, queue: 200, perDay: 15, lines: 60, idle: 30 * MIN }

let C = {}, P = {}, file = ''
const fresh = () => ({ mode: 'on', testers: [], users: {}, week: '', last: null, notes: [] })   // mode: on | test | off
let db = fresh()
const ears = new Map()                     // account -> when it last said that a song plays (only counted, for Shamar)
const nowOn = new Map()                    // public id -> { song, at, playing }
const jams = new Map()                     // id -> jam
const waiting = new Map(), hits = new Map(), starts = new Map()
const now = () => Date.now()
const newId = (n = 6) => crypto.randomBytes(n).toString('hex')

let saveT = null
const saveNow = () => { clearTimeout(saveT); saveT = null; if (file) writeSecure(file, db) }
const save = () => { saveT ??= setTimeout(() => { saveT = null; try { saveNow() } catch (e) { console.log('[music] save: ' + (e?.code || e?.name)) } }, 1500) }

const dayOf = (t) => new Date(t + LK).toISOString().slice(0, 10)
/** The Monday (Sri Lanka) of the week a moment is in, and when that week ends. */
const weekOf = (t) => { const d = new Date(t + LK); return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - (d.getUTCDay() + 6) % 7)).toISOString().slice(0, 10) }
const weekEnd = (w) => Date.parse(w + 'T00:00:00Z') - LK + 7 * DAY

export function initMusic(dataDir, ctx, people) {
  C = ctx; P = people
  const dir = path.join(dataDir, 'music')
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  file = path.join(dir, 'state')
  db = { ...fresh(), ...readSecure(file, {}) }
  if (!['on', 'test', 'off'].includes(db.mode)) db.mode = 'on'
  initCommunity(dataDir, ctx, people, cleanSong)
  tidy()
  setInterval(tidy, 5 * MIN).unref()
  process.once('exit', () => { if (saveT) try { saveNow() } catch {} })
}

function tidy() {
  roll()
  coolDown()
  for (const [k, v] of ears) if (now() - v > NOW_MS) ears.delete(k)
  for (const [k, v] of nowOn) if (now() - v.at > NOW_MS) nowOn.delete(k)
  for (const j of jams.values()) if (now() - j.seen > JAM.idle || !j.members.size) endJam(j, 'idle')
  for (const [k, l] of hits) if (!l.length || now() - l.at(-1) > DAY) hits.delete(k)
  for (const [k, v] of starts) if (v.day !== dayOf(now())) starts.delete(k)
  for (const u of Object.values(db.users)) if (u.day && u.day.d !== dayOf(now())) delete u.day
}
/** A new week: the winners are kept, everybody starts again. */
function roll() {
  const w = weekOf(now())
  if (db.week === w) return
  if (db.week) db.last = { week: db.week, top: Object.fromEntries(CATS.map((c) => [c, rows(c).slice(0, 3).map((r) => ({ id: r.id, ms: r.ms }))])) }
  for (const u of Object.values(db.users)) u.w = {}
  db.week = w
  save()
}

const emailOf = (acc) => String(C.accountEmail(acc) || '').toLowerCase()
export const musicOpen = (acc) => db.mode === 'on' || (db.mode === 'test' && !!acc && db.testers.includes(emailOf(acc)))
const mine = (acc) => (db.users[acc] ||= { w: {}, see: { board: true, now: true }, at: 0 })

function limit(key, max, ms) {
  const t = now(), l = (hits.get(key) || []).filter((x) => t - x < ms)
  if (l.length >= max) { hits.set(key, l); return true }
  l.push(t); hits.set(key, l)
  return false
}

// ---------------- the songs in messages ----------------
const line = (v, n) => String(typeof v === 'string' ? v : '').replace(/[\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, ' ').trim().slice(0, n)
/** Only what a song needs; a cover only from the two places covers come from. */
export function cleanSong(s) {
  if (!s || typeof s !== 'object' || !/^[\w-]{11}$/.test(String(s.id || ''))) return null
  const thumb = /^https:\/\/([a-z0-9-]+\.googleusercontent\.com|i\.ytimg\.com)\/[\w\-./=?&%]{1,300}$/.test(String(s.thumb || '')) ? s.thumb : ''
  return { id: s.id, title: line(s.title, 140) || 'Song', artist: line(s.artist, 140), album: line(s.album, 140), thumb, ms: Math.min(4 * HOUR, Math.max(0, Math.round(+s.ms) || 0)) }
}

// ---------------- which list a song counts for ----------------
const LANKA = /bathiya|santhush|\bbns\b|sanuka|wickramasinghe|kasun kalhara|yohani|dushyanth|weeraman|umaria|umara|wayo|daddy band|chamara weerasinghe|chamara ranawaka|sangeeth wickramasinghe|amaradeva|victor rat?hnayak[ae]|sunil edirisinghe|nanda malini|clarence wijewardena|jothipala|milton mallawarachchi|rookantha|chandraleka|nirosha virajini|centigradz|marians|iraj|ravi jay|ravi royster|costa|smokio|adk|dinupa|mihindu ariyaratne|shan putha|theekshana anuradha|dilki uresha|raween kanishka|raveen tharuka|piyath rajapakse|supun perera|kaizer kaiz|zany inzane|dilu beats|ashanthi|randhir|sanka dineth|lahiru perera|la signore|samitha mudunkotuwa|nadeemal perera|infinity|midlane|news \(?band|flashback|sunflower|gypsies|desmond de silva|punsiri soysa|edward jayakody|t\.?m\.? jayaratne|karunarathna divulgane|athma liyanage|amal perera|damith asanka|saman lenin|shihan mihiranga|surendra perera|hector dias|mangala denex|jaya sri|dushan jayathilaka|uvindu ayshcharya|sinhala/i
const LOVE = /ආදර|පෙම්|සෙනෙහ|හද|ප්‍රේම|\bada?r(e|a|ey|aya|en)\b|aadar|\bpem\b|prem|senehas|hadawath|\blove|heart|romance|romantic|\bkiss|kadhal|kaadhal|காதல்|\bpyaa?r|ishq|\bdil\b|mohabbat/i
function catsOf(s, t, jam) {
  const all = `${s.title} ${s.artist} ${s.album}`, h = new Date(t + LK).getUTCHours(), out = ['all']
  if (/[\u0d80-\u0dff]/.test(all) || LANKA.test(all)) out.push('si')
  if (LOVE.test(all)) out.push('love')
  if (h < 5) out.push('night')
  if (jam) out.push('jam')
  return out
}

// ---------------- what is trending in Zonara ----------------
// Every minute somebody listens warms a song up, and it cools down by half in eight hours: so the list moves by itself, all day.
// One person alone never puts a song there (it would tell what that person hears), and a song on repeat counts only a little more.
const HEAT = { half: 8 * HOUR, one: 6 * MIN, songs: 1500, people: 2, out: 40 }
let hot = null
const cool = (v, t) => v[0] * 0.5 ** ((t - v[1]) / HEAT.half)
function warm(acc, s, ms, t) {
  const h = (db.heat ||= {})[s.id] ||= { song: s, by: {} }
  h.song = s
  h.by[acc] = [Math.min(HEAT.one, (h.by[acc] ? cool(h.by[acc], t) : 0) + ms), t]
}
function coolDown() {
  const t = now(), l = Object.entries(db.heat || {})
  for (const [id, h] of l) {
    for (const [a, v] of Object.entries(h.by)) if (cool(v, t) < 5000) delete h.by[a]
    if (!Object.keys(h.by).length) delete db.heat[id]
  }
  const rest = Object.entries(db.heat || {})
  if (rest.length > HEAT.songs) for (const [id] of rest.map(([id, h]) => [id, Math.max(...Object.values(h.by).map((v) => v[1]))]).sort((a, b) => a[1] - b[1]).slice(0, rest.length - HEAT.songs)) delete db.heat[id]
}
/** The songs most people listen to right now, the hottest first. Only songs, never who. */
function trend() {
  const t = now()
  if (hot && t - hot.at < MIN) return hot.songs
  const l = Object.values(db.heat || {}).map((h) => {
    const v = Object.entries(h.by).filter(([a]) => !db.users[a]?.off).map(([, x]) => cool(x, t)).filter((x) => x >= 5000)
    return { song: h.song, n: v.length, heat: v.reduce((a, x) => a + Math.sqrt(x / MIN), 0) }
  }).filter((x) => x.n >= HEAT.people).sort((a, b) => b.heat - a.heat)
  hot = { at: t, songs: l.slice(0, HEAT.out).map((x) => x.song) }
  return hot.songs
}

/** What the phone played since it told us last. The time is checked against this server's own clock: more than the time that
 *  really went by is never counted, whatever the phone says. */
function heard(acc, me, items) {
  const u = mine(acc), t = now(), day = dayOf(t)
  if (u.day?.d !== day) u.day = { d: day, ms: 0, songs: {} }
  // never more than what went by since the last time (the first time: the length of a song), and at most 6 hours that were offline
  let left = Math.min(6 * HOUR, u.at ? t - u.at + 5000 : 10 * MIN)
  let took = 0
  const inJam = me && [...jams.values()].some((j) => j.members.has(me.id))
  for (const x of items.slice(0, 100)) {
    const s = cleanSong(x?.song)
    if (!s) continue
    let ms = Math.max(0, Math.round(+x.ms) || 0)
    ms = Math.min(ms, left, DAY_MAX - u.day.ms, SONG_DAY - (u.day.songs[s.id] || 0))
    if (ms < 5000) continue
    left -= ms; took += ms
    u.day.ms += ms
    u.day.songs[s.id] = (u.day.songs[s.id] || 0) + ms
    warm(acc, s, ms, t)
    for (const c of catsOf(s, t, inJam && x.jam === true)) u.w[c] = (u.w[c] || 0) + ms
  }
  u.at = t
  if (Object.keys(u.day.songs).length > 1000) u.day.songs = {}
  save()
  return took
}

// ---------------- Boards ----------------
function rows(cat) {
  const l = []
  for (const [acc, u] of Object.entries(db.users)) {
    const ms = u.w?.[cat] || 0, p = P.of(acc)
    if (ms >= MIN && p && !p.banned && u.see?.board !== false && !u.off) l.push({ id: p.id, acc, ms })
  }
  return l.sort((a, b) => b.ms - a.ms || (a.id < b.id ? -1 : 1))
}
function board(acc, me, cat) {
  roll()
  const l = rows(cat), i = l.findIndex((r) => r.acc === acc), u = mine(acc)
  const seen = l.map((r, n) => ({ ...r, rank: n + 1 })).filter((r) => !me || !P.blockedPair(me, P.byId(r.id)))
  const face = (r) => ({ rank: r.rank, ms: r.ms, user: P.face(P.byId(r.id), me) })
  const ms = u.w?.[cat] || 0
  return {
    ok: true, cat, week: db.week, ends: weekEnd(db.week), total: l.length, top: seen.slice(0, 50).map(face),
    me: { rank: i + 1, ms, listed: u.see?.board !== false, named: !!me, ...(u.off ? { off: true } : {}), next: i > 0 ? l[i - 1].ms - ms + 1000 : 0, podium: i > 2 ? l[2].ms - ms + 1000 : 0 },
    last: (db.last?.top?.[cat] || []).map((r, n) => { const p = P.byId(r.id); return p && !p.banned && !(me && P.blockedPair(me, p)) ? { rank: n + 1, ms: r.ms, user: P.face(p, me) } : null }).filter(Boolean)
  }
}

// ---------------- friends ----------------
const songNow = (id) => { const n = nowOn.get(id); return n && now() - n.at < NOW_MS && n.playing ? n.song : null }
/** Somebody's song may be seen by people he follows himself, when he did not turn it off. */
const maySee = (me, u) => u.id === me.id || (P.follows(u, me) && !P.blockedPair(me, u) && db.users[P.accOf(u.id)]?.see?.now !== false)
function friends(me) {
  const ids = new Set([...(me.following || []), ...P.followersOf(me).map((x) => x.id)])
  return [...ids].map((id) => P.byId(id)).filter((u) => u && !u.banned && !P.blockedPair(me, u)).slice(0, 500).map((u) => {
    const song = maySee(me, u) ? songNow(u.id) : null
    return { ...P.face(u, me), follows: P.follows(me, u), back: P.follows(u, me), ...(song ? { song } : {}) }
  }).sort((a, b) => !!b.song - !!a.song || (b.follows && b.back) - (a.follows && a.back) || a.name.localeCompare(b.name))
}

// ---------------- Jam ----------------
const wake = (id) => { const s = waiting.get(id); if (s) for (const f of [...s]) f() }
function hold(id, ms, res) {
  return new Promise((done) => {
    const s = waiting.get(id) || new Set(); waiting.set(id, s)
    const end = () => { clearTimeout(t); s.delete(end); if (!s.size && waiting.get(id) === s) waiting.delete(id); done() }
    const t = setTimeout(end, ms)
    s.add(end); res.once('close', end)
  })
}
const jamOf = (id) => [...jams.values()].find((j) => j.members.has(id))
function endJam(j, why) { jams.delete(j.id); j.over = why; j.v++; wake(j.id) }
function say(j, k, from, text = '') { j.lines.push({ id: newId(4), k, from: from?.id || '', name: from?.name || '', text, at: now() }); if (j.lines.length > JAM.lines) j.lines.splice(0, j.lines.length - JAM.lines) }
const place = (j) => j.playing ? j.pos + (now() - j.at) : j.pos
function change(j) { j.v++; j.seen = now(); wake(j.id) }
function jamOut(j, me) {
  return {
    id: j.id, title: j.title, code: j.code, open: j.open, all: j.all, host: j.host, mine: j.host === me.id, v: j.v, index: j.index, playing: j.playing, pos: Math.max(0, Math.round(place(j))), perms: j.perms,
    queue: j.queue.map((q) => ({ qid: q.qid, song: q.song, by: P.byId(q.by)?.name || '' })),
    members: [...j.members.keys()].map((id) => P.byId(id)).filter(Boolean).map((u) => ({ ...P.face(u, me), host: u.id === j.host })),
    lines: j.lines.filter((l) => !l.from || !me.blocked?.includes(l.from))
  }
}
function leave(j, me, k = 'left') {
  if (!j.members.delete(me.id)) return
  j.out.delete(me.id)
  if (!j.members.size) return endJam(j, 'empty')
  say(j, k, me)
  if (j.host === me.id) j.host = j.members.keys().next().value     // the one who is here longest goes on
  change(j)
}
/** Goes to a song of the list. */
function goTo(j, i) { j.index = Math.min(Math.max(0, i), Math.max(0, j.queue.length - 1)); j.pos = 0; j.at = now(); j.playing = j.queue.length > 0 }

/** May this person come in without the code: a friend is in it, or it was opened for everybody in the Community. */
const mayJoin = (j, me) => j.open && (j.all || [...j.members.keys()].some((id) => { const u = P.byId(id); return u && P.follows(u, me) && P.follows(me, u) }))
async function jamRoute(p, post, me, body, res) {
  const stop = P.shut(me)
  if (p === 'jams') {
    const l = [...jams.values()].filter((j) => j.members.has(me.id) || mayJoin(j, me))
      .filter((j) => j.members.has(me.id) || (!j.out.has(me.id) && !P.blockedPair(me, P.byId(j.host))))
    return [200, { ok: true, jams: l.slice(0, 30).map((j) => ({ id: j.id, title: j.title, count: j.members.size, mine: j.members.has(me.id), all: j.all && j.open, full: j.members.size >= JAM.people, song: j.queue[j.index]?.song || null, people: [...j.members.keys()].slice(0, 3).map((id) => P.face(P.byId(id), me)) })) }]
  }
  if (p === 'jam') {   // waits until something in it changes
    const j = jams.get(String(body.jam || ''))
    if (!j || !j.members.has(me.id)) return [404, { error: 'jam_over', message: 'This Jam has ended.' }]
    const v = +body.v || 0, end = now() + Math.min(25, Math.max(0, +body.wait || 0)) * 1000
    j.members.set(me.id, now()); j.seen = now()
    while (v && j.v === v && !j.over && now() < end && !res.destroyed) await hold(j.id, end - now(), res)
    if (res.destroyed) return [0]
    if (j.over || !j.members.has(me.id)) return [404, { error: 'jam_over', message: 'This Jam has ended.' }]
    j.members.set(me.id, now())
    return [200, { ok: true, jam: jamOut(j, me) }]
  }
  if (!post) return [405, { error: 'method' }]
  if (stop) return [403, stop]
  if (limit('j|' + me.id, 60, 20_000)) return [429, { error: 'slow', message: 'Too fast. Wait a few seconds.' }]
  if (p === 'jam/start') {
    const s = starts.get(me.id), d = dayOf(now())
    if ((s?.day === d ? s.n : 0) >= JAM.perDay) return [429, { error: 'many', message: 'You started many Jams today. Try again tomorrow.' }]
    const old = jamOf(me.id)
    if (old) leave(old, me)
    starts.set(me.id, { day: d, n: (s?.day === d ? s.n : 0) + 1 })
    const songs = (Array.isArray(body.songs) ? body.songs : []).slice(0, 50).map(cleanSong).filter(Boolean)
    const j = { id: newId(8), code: crypto.randomInt(100_000, 1_000_000) + '', title: `${me.name}'s Jam`, host: me.id, open: body.open !== false, all: body.all === true, made: now(), seen: now(), v: 1, members: new Map([[me.id, now()]]), out: new Set(),
      queue: songs.map((song) => ({ qid: newId(4), song, by: me.id })), index: 0, playing: songs.length > 0, pos: Math.max(0, Math.min(+body.pos || 0, songs[0]?.ms || 0)), at: now(), lines: [], perms: { add: true, control: false } }
    while ([...jams.values()].some((x) => x.code === j.code)) j.code = crypto.randomInt(100_000, 1_000_000) + ''
    jams.set(j.id, j)
    return [200, { ok: true, jam: jamOut(j, me) }]
  }
  if (p === 'jam/join') {
    if (limit('jj|' + me.id, 12, 10 * MIN)) return [429, { error: 'slow', message: 'Too many tries. Wait a little.' }]   // the code has 6 numbers: nobody can try them all
    const code = String(body.code || ''), j = code ? [...jams.values()].find((x) => x.code === code) : jams.get(String(body.jam || ''))
    const h = j && P.byId(j.host)
    const invited = j && (code || mayJoin(j, me))
    if (!j || !h || !invited || j.out.has(me.id) || P.blockedPair(me, h)) return [404, { error: 'jam_over', message: 'This Jam is not here.' }]
    if (!j.members.has(me.id)) {
      if (j.members.size >= JAM.people) return [429, { error: 'full', message: 'This Jam is full.' }]
      const old = jamOf(me.id)
      if (old) leave(old, me)
      j.members.set(me.id, now()); say(j, 'joined', me); change(j)
    }
    return [200, { ok: true, jam: jamOut(j, me) }]
  }
  const j = jams.get(String(body.jam || ''))
  if (!j || !j.members.has(me.id)) return [404, { error: 'jam_over', message: 'This Jam has ended.' }]
  const host = j.host === me.id, ctl = host || j.perms.control
  const no = [403, { error: 'host_only', message: 'Only the host can do this.' }]
  const act = String(body.act || '')
  if (act === 'leave') { leave(j, me); return [200, { ok: true }] }
  if (act === 'end') { if (!host) return no; endJam(j, 'host'); return [200, { ok: true }] }
  if (act === 'say') {
    const t = line(body.text, 300)
    if (!t) return [400, { error: 'empty' }]
    if (hasBadWord(t)) return [400, { error: 'bad_word', message: 'There is a word in it that is not allowed here.' }]
    say(j, 'text', me, t)
  } else if (act === 'add') {
    if (!host && !j.perms.add) return no
    const l = (Array.isArray(body.songs) ? body.songs : []).slice(0, 30).map(cleanSong).filter(Boolean)
    if (!l.length) return [400, { error: 'bad_song' }]
    if (j.queue.length + l.length > JAM.queue) return [429, { error: 'full', message: 'The list is full.' }]
    const was = j.queue.length
    j.queue.push(...l.map((song) => ({ qid: newId(4), song, by: me.id })))
    say(j, 'added', me, l[0].title)
    if (!was) goTo(j, 0)
  } else if (act === 'remove') {
    const i = j.queue.findIndex((q) => q.qid === body.qid)
    if (i < 0 || i === j.index) return [404, { error: 'not_found' }]
    if (!ctl && j.queue[i].by !== me.id) return no
    j.queue.splice(i, 1)
    if (i < j.index) j.index--
  } else if (act === 'play' || act === 'pause') {
    if (!ctl) return no
    j.pos = place(j); j.at = now(); j.playing = act === 'play' && j.queue.length > 0
  } else if (act === 'seek') {
    if (!ctl) return no
    j.pos = Math.min(Math.max(0, +body.pos || 0), j.queue[j.index]?.song.ms || 4 * HOUR); j.at = now()
  } else if (act === 'go') {
    if (!ctl) return no
    const i = j.queue.findIndex((q) => q.qid === body.qid)
    if (i < 0) return [404, { error: 'not_found' }]
    goTo(j, i)
  } else if (act === 'done') {   // the song ended on somebody's phone: the first one who says it moves everybody on
    const q = j.queue[j.index]
    if (!q || q.qid !== body.qid) return [200, { ok: true, jam: jamOut(j, me) }]
    if (q.song.ms && place(j) < q.song.ms - 8000) return [200, { ok: true, jam: jamOut(j, me) }]
    if (j.index + 1 < j.queue.length) goTo(j, j.index + 1); else { j.playing = false; j.pos = 0; j.at = now() }
  } else if (act === 'perms') {
    if (!host) return no
    for (const k of ['add', 'control']) if (typeof body[k] === 'boolean') j.perms[k] = body[k]
    if (typeof body.open === 'boolean') j.open = body.open
    if (typeof body.all === 'boolean') { j.all = body.all; if (j.all) j.open = true }
  } else if (act === 'kick') {
    const u = P.byId(body.user)
    if (!host || !u || u.id === me.id) return no
    leave(j, u, 'removed'); j.out.add(u.id)
    if (jams.has(j.id)) change(j)
  } else return [400, { error: 'bad_act' }]
  if (act !== 'kick') change(j)
  return [200, { ok: true, jam: jamOut(j, me) }]
}

/** The app's routes, /api/music/*. */
export async function musicApp(req, res, url, body, { acc, sendFile }) {
  const send = C.send, p = url.pathname.slice('/api/music/'.length), post = req.method === 'POST'
  // asked by every phone with the app, also without a login: is Zane Music open?
  if (p === 'open') return send(res, 200, { ok: true, open: musicOpen(acc) })
  if (!acc) return send(res, 401, { error: 'need_login', message: 'Log in to Zonara first.' })
  if (!musicOpen(acc)) return send(res, 403, { error: 'music_off', message: 'Zonara Music is not open right now.' })
  const me = P.of(acc)
  const u = mine(acc)
  if (p === 'heard') {
    if (!post) return send(res, 405, { error: 'method' })
    if (limit('h|' + acc, 40, 10 * MIN)) return send(res, 429, { error: 'slow' })
    const took = heard(acc, me, Array.isArray(body.items) ? body.items : [])
    if (body.playing === true) ears.set(acc, now()); else ears.delete(acc)
    if (me) {
      const song = cleanSong(body.now)
      if (song && body.playing === true && u.see?.now !== false) nowOn.set(me.id, { song, at: now(), playing: true }); else nowOn.delete(me.id)
    }
    return send(res, 200, { ok: true, took })
  }
  if (p === 'board') return send(res, 200, board(acc, me, CATS.includes(body.cat) ? body.cat : 'all'))
  if (p === 'trend') return send(res, 200, { ok: true, songs: trend() })
  if (p === 'see') {
    if (post) { for (const k of ['board', 'now']) if (typeof body[k] === 'boolean') (u.see ||= {})[k] = body[k]; if (u.see?.now === false && me) nowOn.delete(me.id); save() }
    return send(res, 200, { ok: true, see: { board: u.see?.board !== false, now: u.see?.now !== false } })
  }
  if (!me) return send(res, 403, { error: 'zen_join', message: 'Choose your name first.' })
  if (me.banned) return send(res, 403, P.shut(me))
  // one song that stands on the profile, and where it begins
  if (p === 'mysong' && post) {
    const song = body.song == null ? null : cleanSong(body.song)
    if (body.song != null && !song) return send(res, 400, { error: 'bad', message: 'This song cannot be used.' })
    if (song) u.mine = { song, at: Math.min(4 * HOUR, Math.max(0, Math.round(+body.at) || 0)) }; else delete u.mine
    save()
    return send(res, 200, { ok: true, mine: u.mine || null })
  }
  if (p === 'friends') return send(res, 200, { ok: true, me: P.face(me), friends: friends(me), jam: jamOf(me.id)?.id || '' })
  if (p === 'community' || p.startsWith('community/')) { const r = await communityApp(p, post, me, body, res, sendFile); return r ? send(res, ...r) : undefined }
  if (p === 'person') {
    const o = P.byId(body.u)
    if (!o || o.banned || (P.blockedPair(me, o) && !me.blocked?.includes(o.id))) return send(res, 404, { error: 'not_found', message: 'This person is not here any more.' })
    const oa = P.accOf(o.id), l = rows('all'), i = l.findIndex((r) => r.id === o.id)
    return send(res, 200, { ok: true, rank: i + 1, ms: i >= 0 ? l[i].ms : 0, song: maySee(me, o) && db.users[oa]?.see?.now !== false ? songNow(o.id) : null,
      // a private profile shows it to followers only, like the rest
      mine: o.id === me.id || !o.priv || P.follows(me, o) ? db.users[oa]?.mine || null : null })
  }
  if (p === 'jams' || p === 'jam' || p.startsWith('jam/')) { const r = await jamRoute(p, post, me, body, res); return r[0] === 0 ? undefined : send(res, ...r) }
  return send(res, 404, { error: 'not_found' })
}

/** The account was deleted. */
export function musicForget(acc) {
  const me = P.of?.(acc)
  if (me) { communityForget(me.id); nowOn.delete(me.id); const j = jamOf(me.id); if (j) leave(j, me) }
  ears.delete(acc)
  for (const h of Object.values(db.heat || {})) delete h.by[acc]
  hot = null
  if (db.users[acc]) { delete db.users[acc]; saveNow() }
}

// ---------------- Shamar (the admin key is already checked) ----------------
function adminState() {
  roll()
  const people = Object.entries(db.users), l = people.filter(([, u]) => (u.w?.all || 0) >= MIN).sort((a, b) => b[1].w.all - a[1].w.all).slice(0, 50)
  return {
    ok: true, mode: db.mode, testers: db.testers, users: people.length, today: people.filter(([, u]) => dayOf(u.at || 0) === dayOf(now())).length, named: people.filter(([acc]) => P.of(acc)).length, now: [...ears.values()].filter((t) => now() - t < NOW_MS).length, jams: jams.size,
    week: people.filter(([, u]) => (u.w?.all || 0) > 0).length, minutes: Math.round(people.reduce((a, [, u]) => a + (u.w?.all || 0), 0) / MIN), ends: weekEnd(db.week),
    // the best three of the week before, for a gift
    last: (db.last?.top?.all || []).map((r) => { const acc = P.accOf?.(r.id); return acc ? { name: P.byId(r.id)?.name || '', email: emailOf(acc), ms: r.ms, pl: C.planKind?.(acc) || '' } : null }).filter((x) => x?.email),
    top: l.map(([acc, u]) => ({ pl: C.planKind?.(acc) || '', id: P.of(acc)?.id || '', name: P.of(acc)?.name || '', email: emailOf(acc), ms: u.w.all, today: u.day?.d === dayOf(now()) ? u.day.ms : 0, off: !!u.off, hidden: u.see?.board === false }))
  }
}
export function musicAdmin(req, res, url, body) {
  if (req.method === 'POST') {
    if (['on', 'test', 'off'].includes(body.mode)) { db.mode = body.mode; if (db.mode === 'off') { nowOn.clear(); ears.clear(); for (const j of [...jams.values()]) endJam(j, 'off') } }
    if (Array.isArray(body.testers)) db.testers = [...new Set(body.testers.map((e) => String(e || '').trim().toLowerCase()).filter((e) => /^[^\s@]{1,64}@[^\s@]{3,190}$/.test(e)))].slice(0, 50)
    if (body.email && typeof body.off === 'boolean') {   // out of the Boards (cheating), or back again
      const f = Object.entries(db.users).find(([acc]) => emailOf(acc) === String(body.email).toLowerCase())
      if (!f) return C.send(res, 404, { error: 'not_found', message: 'This account is not here.' })
      f[1].off = body.off
      if (body.off) f[1].w = {}
    }
    saveNow()
  }
  return C.send(res, 200, adminState())
}
