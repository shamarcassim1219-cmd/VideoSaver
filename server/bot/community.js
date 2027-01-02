// =====================================================================
//  The Community: one place for everybody who uses Zonara Music, with channels (News, General, Music, Help, Ideas, Bugs).
//  People, names, photos, block and report are zenchat.js (`P`). Who has not joined can read; who joined can write.
//  News is written only by the team (Shamar, or people Shamar gave the role to).
//  Data: <data dir>/community/state (encrypted, vault.js) and one encrypted file for each photo and voice message.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { readSecure, writeSecure } from './vault.js'
import { hasBadWord } from './badwords.js'

const MIN = 60_000, HOUR = 3600_000, DAY = 86400_000, PAGE = 40
export const CHANNELS = ['news', 'general', 'music', 'help', 'ideas', 'bugs']
const TEAM_ONLY = new Set(['news'])
const KEEP = { n: 500, days: 30, news: 200 }
export const LIKES = ['❤️', '😂', '🔥', '👍', '😮', '😢']
const TEAM = { id: 'team', name: 'Shamzzz' }          // the one who writes from Shamar
const ROLES = ['team', 'helper']

let C = {}, P = {}, clean = (s) => s, dir = ''
const fresh = () => ({ members: {}, out: {}, roles: {}, read: {}, chans: Object.fromEntries(CHANNELS.map((c) => [c, []])), pins: {}, seq: 0 })
let db = fresh()
const waiting = new Map(), typing = new Map(), hits = new Map(), told = new Map()
const now = () => Date.now()
const newId = (n = 6) => crypto.randomBytes(n).toString('hex')
const nextSeq = () => (db.seq = Math.max(db.seq + 1, now()))

let saveT = null
const saveNow = () => { clearTimeout(saveT); saveT = null; if (dir) writeSecure(path.join(dir, 'state'), db) }
const save = () => { saveT ??= setTimeout(() => { saveT = null; try { saveNow() } catch (e) { console.log('[community] save: ' + (e?.code || e?.name)) } }, 1000) }

export function initCommunity(dataDir, ctx, people, song) {
  C = ctx; P = people; clean = song
  dir = path.join(dataDir, 'community')
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  db = { ...fresh(), ...readSecure(path.join(dir, 'state'), {}) }
  for (const c of CHANNELS) db.chans[c] ||= []
  tidy()
  setInterval(tidy, 30 * MIN).unref()
  process.once('exit', () => { if (saveT) try { saveNow() } catch {} })
  P.reportsFrom({ find, hide, wipe, wipeAll, file: getFile })
}

// ---------------- files ----------------
const okFile = (f) => /^[a-f0-9]{24}\.(jpg|m4a)$/.test(String(f || ''))
function putFile(buf, ext) { const name = `${newId(12)}.${ext}`; writeSecure(path.join(dir, name), buf.toString('base64')); return name }
const getFile = (name) => { if (!okFile(name)) return null; const s = readSecure(path.join(dir, name), null); return typeof s === 'string' ? Buffer.from(s, 'base64') : null }

function tidy() {
  const old = now() - KEEP.days * DAY
  for (const c of CHANNELS) db.chans[c] = TEAM_ONLY.has(c) ? db.chans[c].slice(-KEEP.news) : db.chans[c].filter((m) => m.at > old || db.pins[c] === m.id).slice(-KEEP.n)
  for (const [k, v] of Object.entries(db.out)) if (v !== -1 && v < now()) delete db.out[k]
  const used = new Set([...Object.values(db.chans).flat().map((m) => m.f), ...P.reportFiles()].filter(Boolean))
  try {
    for (const f of fs.readdirSync(dir)) {
      if (f === 'state' || used.has(f)) continue
      const p = path.join(dir, f)
      if (now() - fs.statSync(p).mtimeMs > 10 * MIN) fs.unlinkSync(p)
    }
  } catch {}
  for (const m of [hits, told]) if (m.size > 5000) m.clear()
  for (const [k, t] of typing) if (t.until < now()) typing.delete(k)
  save()
}

// ---------------- reports (kept in zenchat.js, with all the others) ----------------
const where = (mid) => { for (const c of CHANNELS) { const m = db.chans[c].find((x) => x.id === mid); if (m) return [c, m] } return [] }
function find(mid, from) { const [, m] = where(String(mid || '')); return m && !m.gone && (!from || m.from === from) ? m : null }
function hide(mid, on) { const [c, m] = where(mid); if (!m) return; m.hid = on; m.seq = nextSeq(); save(); wake(c) }
function empty(c, m) { m.gone = true; m.text = ''; m.f = ''; delete m.song; delete m.re; delete m.likes; m.seq = nextSeq(); if (db.pins[c] === m.id) delete db.pins[c] }
function wipe(mid) { const [c, m] = where(mid); if (!m) return false; empty(c, m); save(); wake(c); return true }
/** Everything of one person (put out by the team). */
function wipeAll(id) { for (const c of CHANNELS) { let any = false; for (const m of db.chans[c]) if (m.from === id && !m.gone) { empty(c, m); any = true } if (any) wake(c) } delete db.members[id]; delete db.roles[id]; save() }

// ---------------- helpers ----------------
function limit(key, max, ms) {
  const t = now(), l = (hits.get(key) || []).filter((x) => t - x < ms)
  if (l.length >= max) { hits.set(key, l); return true }
  l.push(t); hits.set(key, l)
  return false
}
function wake(c) { const s = waiting.get(c); if (s) for (const f of [...s]) f() }
function hold(c, ms, res) {
  return new Promise((done) => {
    const s = waiting.get(c) || new Set(); waiting.set(c, s)
    const end = () => { clearTimeout(t); s.delete(end); if (!s.size && waiting.get(c) === s) waiting.delete(c); done() }
    const t = setTimeout(end, ms)
    s.add(end); res.once('close', end)
  })
}
const roleOf = (id) => id === TEAM.id ? 'team' : db.roles[id] || ''
const isOut = (id) => { const t = db.out[id]; return t === -1 || t > now() ? t : 0 }
const outMsg = (id) => ({ error: 'com_out', message: isOut(id) === -1 ? 'You cannot write in the Community any more.' : `You can write in the Community again in ${Math.max(1, Math.ceil((isOut(id) - now()) / HOUR))} h.` })
const nameOf = (id) => id === TEAM.id ? TEAM.name : P.byId(id)?.name || ''
const memberIds = () => Object.keys(db.members).filter((id) => { const u = P.byId(id); return u && !u.banned })
const onlineN = () => memberIds().filter((id) => P.online(id)).length
const textOf = (m) => m.gone ? '' : m.k === 'photo' ? '📷' + (m.text ? ' ' + m.text : '') : m.k === 'voice' ? '🎤' : m.k === 'song' ? '🎵 ' + (m.song?.title || '') : m.text || ''
const cleanText = (v) => String(typeof v === 'string' ? v : '').replace(/[\u0000-\u0009\u000b-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '').replace(/\n{4,}/g, '\n\n\n').trim()
// invitations to other groups, and phone numbers, are what spam is made of
const INVITE = /chat\.whatsapp\.com|whatsapp\.com\/channel|\bwa\.me\b|\bt\.me\b|telegram\.(me|dog)|discord\.(gg|com\/invite)|(?:\+|00)?\d[\d\s().-]{8,}\d/i

function likesOut(m, me) {
  const l = {}
  for (const [id, e] of Object.entries(m.likes || {})) (l[e] ||= []).push(id)
  return Object.entries(l).sort((a, b) => b[1].length - a[1].length).map(([e, ids]) => ({ e, n: ids.length, ...(me && ids.includes(me.id) ? { me: true } : {}) }))
}
function out(m, me) {
  const base = { id: m.id, at: m.at, seq: m.seq, from: m.from, me: !!me && m.from === me.id }
  if (m.gone) return { ...base, k: 'gone' }
  if (m.hid && !(me && m.from === me.id) && !(me && roleOf(me.id))) return { ...base, k: 'hidden' }
  return { ...base, k: m.k, ...(m.text ? { text: m.text } : {}), ...(m.k === 'voice' ? { secs: m.secs } : {}), ...(m.song ? { song: m.song } : {}), ...(m.re ? { re: m.re } : {}), ...(m.likes && Object.keys(m.likes).length ? { likes: likesOut(m, me) } : {}) }
}
const listFor = (c, me) => db.chans[c].filter((m) => !me.blocked?.includes(m.from))
const mayWrite = (me, c) => !!db.members[me.id] && !isOut(me.id) && (!TEAM_ONLY.has(c) || roleOf(me.id) === 'team')
const readAt = (me, c) => db.read[me.id]?.[c] ?? (db.members[me.id] || 1) - 1

function stateOf(c, me) {
  const who = []
  for (const [k, t] of typing) { const [ch, id] = k.split('|'); if (ch === c && id !== me.id && t.until > now() && !me.blocked?.includes(id)) who.push({ name: nameOf(id), kind: t.kind }) }
  const p = db.pins[c] && find(db.pins[c])
  return { typing: who.slice(0, 3), online: onlineN(), pin: p ? { id: p.id, name: nameOf(p.from), text: textOf(p).slice(0, 160) } : null, member: !!db.members[me.id], write: mayWrite(me, c), role: roleOf(me.id) }
}
function answer(c, me, after, before) {
  let l = listFor(c, me), more = false
  if (before) { const x = l.filter((m) => m.at < before); more = x.length > PAGE; l = x.slice(-PAGE) }
  else if (after) l = l.filter((m) => m.seq > after).slice(-200)
  else { more = l.length > PAGE; l = l.slice(-PAGE) }
  const people = {}
  for (const m of l) if (!people[m.from]) people[m.from] = m.from === TEAM.id ? { ...TEAM, role: 'team' } : P.byId(m.from) ? { ...P.face(P.byId(m.from), me), pub: undefined, role: roleOf(m.from) } : { id: m.from, name: '' }
  const st = stateOf(c, me)
  return { ok: true, msgs: l.map((m) => out(m, me)), more, people, ...st, sig: JSON.stringify(st) }
}

function home(me) {
  const ids = memberIds(), member = !!db.members[me.id], on = ids.filter((id) => P.online(id))
  return {
    ok: true, member, out: isOut(me.id) || 0, role: roleOf(me.id), members: ids.length, online: on.length,
    faces: [...on, ...ids.filter((id) => !on.includes(id)).slice(-8).reverse()].filter((id) => !P.blockedPair(me, P.byId(id))).slice(0, 5).map((id) => ({ ...P.face(P.byId(id), me), pub: undefined })),
    channels: CHANNELS.map((c) => {
      const l = listFor(c, me).filter((m) => !m.gone && !m.hid), last = l.at(-1), at = readAt(me, c)
      return { id: c, last: last ? { name: nameOf(last.from), me: last.from === me.id, text: textOf(last).slice(0, 90), at: last.at } : null, new: member ? Math.min(99, l.filter((m) => m.at > at && m.from !== me.id).length) : 0 }
    })
  }
}
const markRead = (me, c) => {
  const last = db.chans[c].at(-1)?.at || 0
  if (db.members[me.id] && last > readAt(me, c)) { (db.read[me.id] ||= {})[c] = last; save() }
}

/** A knock for somebody who was named or answered. Never more than one in 10 minutes from the same person. */
function knock(u, me, text) {
  if (!u || u.id === me.id || !db.members[u.id] || P.blockedPair(me, u) || P.online(u.id)) return
  const k = `${u.id}|${me.id}`
  if (now() - (told.get(k) || 0) < 10 * MIN) return
  told.set(k, now())
  C.notify(P.accOf(u.id), 'Zonara Community', text)
}

function put(c, from, m) {
  const list = db.chans[c]
  m.id = newId(8); m.from = from; m.at = Math.max(now(), (list.at(-1)?.at || 0) + 1); m.seq = nextSeq()
  list.push(m)
  if (list.length > KEEP.n + 50) list.splice(0, 50)
  typing.delete(`${c}|${from}`)
  save(); wake(c)
  return m
}
const quote = (c, me, id) => { const q = id && listFor(c, me).find((x) => x.id === String(id) && !x.gone && !x.hid); return q ? [{ id: q.id, name: nameOf(q.from), text: textOf(q).slice(0, 90) }, q] : [] }

async function sendMsg(me, body) {
  const c = String(body.ch || ''), stop = P.shut(me), role = roleOf(me.id)
  if (!CHANNELS.includes(c)) return [404, { error: 'not_found' }]
  if (stop) return [403, stop]
  if (!db.members[me.id]) return [403, { error: 'com_join', message: 'Join the Community first.' }]
  if (isOut(me.id)) return [403, outMsg(me.id)]
  if (!mayWrite(me, c)) return [403, { error: 'read_only', message: 'Only the team can write here.' }]
  if (limit('s|' + me.id, 6, 12_000) || limit('S|' + me.id, 50, 5 * MIN)) return [429, { error: 'slow', message: 'Too fast. Wait a few seconds.' }]
  const m = { k: 'text' }, text = cleanText(body.text).slice(0, 1000)
  if (text && hasBadWord(text)) return [400, { error: 'bad_word', message: 'There is a word in it that is not allowed here.' }]
  if (text && !role && INVITE.test(text)) return [400, { error: 'no_link', message: 'No phone numbers or links to other groups here.' }]
  if (text.length > 5 && db.chans[c].slice(-12).filter((x) => x.from === me.id && x.text === text && now() - x.at < 5 * MIN).length >= 1) return [429, { error: 'again', message: 'You already sent this.' }]
  if (body.song) {
    const s = clean(body.song)
    if (!s) return [400, { error: 'bad_song', message: 'This song cannot be sent.' }]
    m.k = 'song'; m.song = s
  } else if (body.image || body.audio) {
    if (limit('f|' + me.id, 10, 10 * MIN)) return [429, { error: 'slow', message: 'Too many photos or voice messages. Wait a few minutes.' }]
    const voice = !body.image, r = await P.makeFile(voice ? body.audio : body.image, voice ? 'voice' : 'photo')
    if (r.error) return [r.code, { error: r.error, message: r.message }]
    if (P.shut(me) || !P.byId(me.id) || !mayWrite(me, c)) return [403, { error: 'not_available', message: 'You cannot write here.' }]   // changed while the file was made
    m.f = putFile(r.buf, voice ? 'm4a' : 'jpg')
    m.k = voice ? 'voice' : 'photo'
    if (voice) m.secs = Math.min(120, Math.max(1, Math.round(+body.secs) || 1))
  }
  if (!text && !m.f && !m.song) return [400, { error: 'empty', message: 'Write your message.' }]
  if (text && m.k !== 'voice') m.text = text
  const [re, q] = quote(c, me, body.re)
  if (re) m.re = re
  put(c, me.id, m)
  ;(db.read[me.id] ||= {})[c] = m.at
  const named = new Set((text.toLowerCase().match(/@[a-z0-9_.]{4,20}/g) || []).slice(0, 5).map((x) => x.slice(1).replace(/\.+$/, '')))
  for (const n of named) knock(P.byName(n), me, `@${me.name} wrote your name`)
  if (q && !named.has(nameOf(q.from))) knock(P.byId(q.from), me, `@${me.name} answered you`)
  return [200, { ok: true, msg: out(m, me) }]
}

/** The app's routes, /api/music/community*. Gives nothing back when the request is gone. */
export async function communityApp(p, post, me, body, res, sendFile) {
  P.here(me.id)
  if (p === 'community') return [200, home(me)]
  const act = p.slice('community/'.length), c = String(body.ch || ''), role = roleOf(me.id)
  if (act === 'members') {
    const q = String(body.q || '').trim().toLowerCase().replace(/^@/, '').slice(0, 20), from = Math.max(0, +body.from || 0)
    const rank = { team: 0, helper: 1 }
    const faces = new Map(), faceOf = (u) => { if (!faces.has(u.id)) faces.set(u.id, P.face(u, me)); return faces.get(u.id) }
    const plan = (u) => ({ premium: 0, pro: 1 }[faceOf(u).pl] ?? 2)   // Premium stands first, then Pro
    const l = memberIds().map((id) => P.byId(id)).filter((u) => !P.blockedPair(me, u) && (!q || u.name.includes(q)))
      .sort((a, b) => (rank[roleOf(a.id)] ?? 2) - (rank[roleOf(b.id)] ?? 2) || plan(a) - plan(b) || P.online(b.id) - P.online(a.id) || a.name.localeCompare(b.name))
    return [200, { ok: true, total: l.length, people: l.slice(from, from + 60).map((u) => ({ ...faceOf(u), pub: undefined, role: roleOf(u.id), me: u.id === me.id, follows: P.follows(me, u), back: P.follows(u, me), asked: !!u.requests?.includes(me.id), ...(role && isOut(u.id) ? { out: isOut(u.id) } : {}) })) }]
  }
  if (act === 'chat') {
    if (!CHANNELS.includes(c)) return [404, { error: 'not_found' }]
    const after = +body.after || 0, before = +body.before || 0, end = now() + (after ? Math.min(25, Math.max(0, +body.wait || 0)) * 1000 : 0)
    let a = answer(c, me, after, before)
    while (!a.msgs.length && a.sig === body.sig && now() < end && !res.destroyed) {
      await hold(c, Math.min(5000, end - now()), res)
      if (res.destroyed) return null
      if (!P.byId(me.id) || me.banned) return [403, P.shut({ banned: true })]
      P.here(me.id)
      a = answer(c, me, after, before)
    }
    if (!before) markRead(me, c)
    return [200, a]
  }
  if (act === 'file') {
    const m = CHANNELS.includes(c) && listFor(c, me).find((x) => x.id === body.mid), f = m && !m.gone && (!m.hid || m.from === me.id || role) ? getFile(m.f) : null
    if (!f) return [404, { error: 'not_found' }]
    sendFile({ data: f, mime: m.k === 'voice' ? 'audio/mp4' : 'image/jpeg' })
    return null
  }
  if (!post) return [405, { error: 'method' }]
  if (act === 'join') {
    if (P.shut(me)) return [403, P.shut(me)]
    if (isOut(me.id) === -1) return [403, outMsg(me.id)]
    if (limit('j|' + me.id, 10, HOUR)) return [429, { error: 'slow', message: 'Too many tries. Wait a little.' }]
    db.members[me.id] ||= now(); save()
    return [200, home(me)]
  }
  if (act === 'leave') { delete db.members[me.id]; delete db.read[me.id]; save(); return [200, home(me)] }
  if (act === 'send') return sendMsg(me, body)
  if (!CHANNELS.includes(c)) return [404, { error: 'not_found' }]
  if (act === 'typing') {
    const k = `${c}|${me.id}`
    if (mayWrite(me, c) && !P.shut(me)) { if (body.kind === 'typing' || body.kind === 'recording') typing.set(k, { kind: body.kind, until: now() + 6000 }); else typing.delete(k); if (typing.size > 2000) typing.clear(); wake(c) }
    return [200, { ok: true }]
  }
  const m = db.chans[c].find((x) => x.id === body.mid && !x.gone)
  if (!m) return [404, { error: 'not_found', message: 'This message is not here any more.' }]
  if (act === 'like') {   // everybody who joined, also in News
    if (P.shut(me)) return [403, P.shut(me)]
    if (!db.members[me.id]) return [403, { error: 'com_join', message: 'Join the Community first.' }]
    if (isOut(me.id)) return [403, outMsg(me.id)]
    if (m.hid || !LIKES.includes(body.e)) return [400, { error: 'bad_like' }]
    if (limit('l|' + me.id, 30, MIN)) return [429, { error: 'slow', message: 'Too fast. Wait a few seconds.' }]
    m.likes ||= {}
    if (m.likes[me.id] === body.e) delete m.likes[me.id]; else m.likes[me.id] = body.e
    m.seq = nextSeq(); save(); wake(c)
    return [200, { ok: true, msg: out(m, me) }]
  }
  if (act === 'delete') {
    // a helper takes away what customers write, never what the team wrote
    if (m.from !== me.id && !(role === 'team' || (role === 'helper' && roleOf(m.from) !== 'team'))) return [403, { error: 'not_yours' }]
    empty(c, m); save(); wake(c)
    return [200, { ok: true, msg: out(m, me) }]
  }
  if (act === 'pin') {
    if (role !== 'team') return [403, { error: 'team_only' }]
    if (body.on === false) delete db.pins[c]; else db.pins[c] = m.id
    save(); wake(c)
    return [200, { ok: true }]
  }
  if (act === 'quiet') {   // the one who wrote it cannot write for some hours
    if (!role || m.from === me.id || roleOf(m.from)) return [403, { error: 'team_only' }]
    db.out[m.from] = now() + Math.min(role === 'team' ? 720 : 24, Math.max(1, Math.round(+body.hours) || 24)) * HOUR
    save(); wake(c)
    return [200, { ok: true }]
  }
  return [404, { error: 'not_found' }]
}

/** The account was deleted. */
export function communityForget(id) {
  for (const c of CHANNELS) { db.chans[c] = db.chans[c].filter((m) => m.from !== id); for (const m of db.chans[c]) if (m.likes) delete m.likes[id] }
  delete db.members[id]; delete db.read[id]; delete db.roles[id]; delete db.out[id]
  saveNow()
  for (const c of CHANNELS) wake(c)
}

// ---------------- Shamar (the admin key is already checked) ----------------
const adminUser = (id) => { const u = P.byId(id); return { id, name: nameOf(id), email: u ? C.accountEmail(P.accOf(id)) || '' : '', role: roleOf(id), out: isOut(id) } }
function adminState(ch) {
  const c = CHANNELS.includes(ch) ? ch : 'news', l = db.chans[c].slice(-60)
  return {
    ok: true, ch: c, members: memberIds().length, online: onlineN(), today: Object.values(db.chans).flat().filter((m) => now() - m.at < DAY && !m.gone).length,
    counts: Object.fromEntries(CHANNELS.map((x) => [x, db.chans[x].filter((m) => !m.gone).length])), pin: db.pins[c] || '',
    msgs: l.filter((m) => !m.gone).map((m) => ({ id: m.id, at: m.at, k: m.k, text: m.text || (m.song ? `${m.song.title} · ${m.song.artist}` : ''), file: !!m.f, likes: Object.keys(m.likes || {}).length, ...(m.hid ? { hid: true } : {}), who: adminUser(m.from) })),
    roles: Object.keys(db.roles).map(adminUser), out: Object.keys(db.out).filter(isOut).map(adminUser)
  }
}
export async function communityAdmin(req, res, url, body, sendFile) {
  const send = C.send
  if (url.pathname === '/admin/community/file') {
    const [, m] = where(String(body.mid || '')), f = m && getFile(m.f)
    return f ? sendFile({ data: f, mime: m.k === 'voice' ? 'audio/mp4' : 'image/jpeg' }) : send(res, 404, { error: 'not_found' })
  }
  if (req.method !== 'POST') return send(res, 200, adminState(body.ch))
  const act = String(body.act || ''), c = String(body.ch || '')
  const u = body.name ? P.byName(String(body.name).trim().toLowerCase().replace(/^@/, '')) : P.byId(String(body.user || ''))
  if (act === 'say') {
    if (!CHANNELS.includes(c)) return send(res, 404, { error: 'not_found' })
    const m = { k: 'text' }, text = cleanText(body.text).slice(0, 2000)
    if (body.image) {
      const r = await P.makeFile(body.image, 'photo')
      if (r.error) return send(res, r.code, { error: r.error, message: r.message })
      m.f = putFile(r.buf, 'jpg'); m.k = 'photo'
    }
    if (!text && !m.f) return send(res, 400, { error: 'empty', message: 'Write your message.' })
    if (text) m.text = text
    put(c, TEAM.id, m)
    if (body.pin) db.pins[c] = m.id
  } else if (act === 'delete') { if (!wipe(String(body.mid || ''))) return send(res, 404, { error: 'not_found', message: 'This message is not here any more.' }) }
  else if (act === 'pin') { const m = find(String(body.mid || '')); if (body.on === false) delete db.pins[c]; else if (m && CHANNELS.includes(c)) db.pins[c] = m.id; wake(c) }
  else if (!u) return send(res, 404, { error: 'not_found', message: 'Nobody has this name.' })
  else if (act === 'role') { if (ROLES.includes(body.role)) { db.roles[u.id] = body.role; db.members[u.id] ||= now(); delete db.out[u.id] } else delete db.roles[u.id] }
  else if (act === 'quiet') { db.out[u.id] = now() + Math.min(720, Math.max(1, Math.round(+body.hours) || 24)) * HOUR }
  else if (act === 'out') { wipeAll(u.id); db.out[u.id] = -1 }
  else if (act === 'free') delete db.out[u.id]
  else return send(res, 400, { error: 'bad_act' })
  save()
  for (const x of CHANNELS) wake(x)
  return send(res, 200, adminState(c))
}
