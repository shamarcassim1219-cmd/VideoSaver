// =====================================================================
//  Zen Chat: one public room for everybody on Zanebot, and private messages between two people.
//  A person is only known by the name chosen here: no email, no number and no account id ever goes to another person.
//  Data: <data dir>/zen/state (encrypted, vault.js) and one encrypted file for each photo and voice message.
//  Off until it is switched on in Shamar; until then only the testers (emails typed in Shamar) see it.
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'
import { readSecure, writeSecure } from './vault.js'
import { hasBadWord } from './badwords.js'
import { zenSocial } from './zensocial.js'

const DAY = 86400_000, MIN = 60_000
const KEEP_ROOM = 500, KEEP_PAIR = 200, KEEP_DAYS = 30
const PAGE = 40
const ONLINE_MS = 45_000            // a waiting request lasts 25 s at most, so a person who is here is seen within this time
const NEW_PEOPLE_DAY = 15           // private chats one person can start in a day
const FIRST_MSGS = 3                // messages to somebody who has not answered yet
// different people who reported: the message is hidden / 24 h quiet / waiting until the team has looked. Shamar can change the numbers.
const RULES = { hide: 3, mute: 5, wait: 10 }
const WHY = ['spam', 'rude', 'hate', 'sexual', 'fake', 'selfharm', 'scam', 'child', 'other']

let C = {}, dir = ''
const fresh = () => ({ on: false, testers: [], users: {}, room: [], pairs: {}, reports: [], banPhones: {}, stats: [], rules: { ...RULES }, seq: 0 })
let db = fresh()
let byId = new Map()                // public id -> account id
const live = new Map()              // public id -> last request (memory only)
const typing = new Map()            // '<chat key>|<id>' -> { kind, until }
const waiting = new Map()           // chat key -> Set of wake-up functions
const told = new Map()              // '<to>|<from>' -> last notification
const hits = new Map()              // limits (memory only)
const now = () => Date.now()
const newId = (n = 6) => crypto.randomBytes(n).toString('hex')
const nextSeq = () => (db.seq = Math.max(db.seq + 1, now()))

let saveT = null
function saveNow() { clearTimeout(saveT); saveT = null; if (dir) writeSecure(path.join(dir, 'state'), db) }
function save() { saveT ??= setTimeout(() => { saveT = null; try { saveNow() } catch (e) { console.log('[zen] save: ' + (e?.code || e?.name)) } }, 1000) }

export function initZen(dataDir, ctx) {
  C = ctx
  dir = path.join(dataDir, 'zen')
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  db = { ...fresh(), ...readSecure(path.join(dir, 'state'), {}) }
  db.rules = { ...RULES, ...db.rules }
  byId = new Map(Object.entries(db.users).map(([acc, u]) => [u.id, acc]))
  clean()
  setInterval(clean, 30 * MIN).unref()
  process.once('exit', () => { if (saveT) try { saveNow() } catch {} })
}

// ---------------- photos and voice messages ----------------
const okFile = (f) => /^[a-f0-9]{24}\.(jpg|m4a|bin)$/.test(String(f || ''))
function putFile(buf, ext) { const name = `${newId(12)}.${ext}`; writeSecure(path.join(dir, name), buf.toString('base64')); return name }
const getFile = (name) => { if (!okFile(name)) return null; const s = readSecure(path.join(dir, name), null); return typeof s === 'string' ? Buffer.from(s, 'base64') : null }

let running = 0
/** Everything is made again by ffmpeg, so nothing hidden in the file goes on (the place a photo was taken, for example). */
async function remake(buf, kind) {
  if (running >= 4) throw Object.assign(new Error('busy'), { busy: true })
  running++
  const src = path.join(dir, `in-${newId()}`), out = src + (kind === 'voice' ? '.m4a' : '.jpg')
  try {
    fs.writeFileSync(src, buf, { mode: 0o600 })
    const side = kind === 'face' ? 512 : 1600
    const args = kind === 'voice'
      ? ['-f', 'mov', '-i', src, '-t', '125', '-map', '0:a:0', '-map_metadata', '-1', '-ac', '1', '-c:a', 'aac', '-b:a', '48k', '-movflags', '+faststart']
      : ['-f', kindOf(buf), '-i', src, '-frames:v', '1', '-map_metadata', '-1', '-vf',
          kind === 'face' ? `scale=${side}:${side}:force_original_aspect_ratio=increase,crop=${side}:${side}` : `scale='min(${side},iw)':'min(${side},ih)':force_original_aspect_ratio=decrease:force_divisible_by=2`,
          '-pix_fmt', 'yuvj420p', '-q:v', '4']
    await new Promise((ok, no) => {
      const p = spawn('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', '-threads', '2', '-protocol_whitelist', 'file', ...args, '-y', out], { stdio: ['ignore', 'ignore', 'ignore'] })
      const t = setTimeout(() => p.kill('SIGKILL'), 30_000)
      p.on('error', (e) => { clearTimeout(t); no(e) })
      p.on('close', (c) => { clearTimeout(t); c === 0 ? ok() : no(new Error('bad_file')) })
    })
    return fs.readFileSync(out)
  } finally {
    running--
    for (const f of [src, out]) try { fs.unlinkSync(f) } catch {}
  }
}
const kindOf = (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff ? 'jpeg_pipe' : b.toString('hex', 0, 8) === '89504e470d0a1a0a' ? 'png_pipe'
  : b.toString('latin1', 0, 4) === 'RIFF' && b.toString('latin1', 8, 12) === 'WEBP' ? 'webp_pipe' : ''
function fromB64(v, max) {
  if (typeof v !== 'string' || v.length > max * 1.4) return null
  const b = Buffer.from(v.replace(/^data:[\w/+.;=-]+,/, ''), 'base64')
  return b.length >= 100 && b.length <= max ? b : null
}

/** Old messages, and files that nothing points to any more. */
function clean() {
  const old = now() - KEEP_DAYS * DAY
  db.room = db.room.filter((m) => m.at > old).slice(-KEEP_ROOM)
  for (const [k, p] of Object.entries(db.pairs)) {
    p.msgs = p.msgs.filter((m) => m.at > old).slice(-KEEP_PAIR)
    if (!p.msgs.length) delete db.pairs[k]
  }
  db.reports = db.reports.filter((r) => r.state === 'open' ? r.at > now() - 180 * DAY : r.at > now() - 7 * DAY).slice(-1000)
  const used = new Set([...db.room, ...Object.values(db.pairs).flatMap((p) => p.msgs), ...db.reports.map((r) => r.msg || {})].map((m) => m.f).filter(Boolean))
  for (const u of Object.values(db.users)) if (u.photo) used.add(u.photo)
  S.tidy()
  for (const f of S.files()) used.add(f)
  try {
    for (const f of fs.readdirSync(dir)) {
      if (f === 'state' || used.has(f)) continue
      const p = path.join(dir, f)
      if (now() - fs.statSync(p).mtimeMs > 10 * MIN) fs.unlinkSync(p)   // a file being sent right now has no message yet
    }
  } catch {}
  for (const m of [told, hits, live]) if (m.size > 5000) m.clear()
  for (const [k, t] of typing) if (t.until < now()) typing.delete(k)
  save()
}

// ---------------- people ----------------
// Names that would make somebody look like the team or the owner. Only the owner's own accounts (the testers) can take them.
const RESERVED = /admin|administrator|zanebot|zenbot|zanbot|zenteam|zaneteam|zenchat|zanechat|localteam|botteam|support|off?i[csh]+i?al|operator|moderator|customercare|customerservice|helpdesk|helpcent(er|re)|everybody|everyone|system|developer|verified|security|whatsapp|telegram|facebook|instagram|youtube|google|assistant|supervisor|superuser|sysop|coordinator|president|announce|notification|broadcast|payment|refund|cashier|billing|wallet|recharge|topup|giveaway|freepro|propackage|premium|ezcash|mcash|police|govern?ment|cybercrime|deleteduser|unknownuser|zenadm|zaneadm|zanemod|zenmod|shamarteam|teamshamar/
const RESERVED_ALONE = /^(the|real|zen|zane|bot|app|chat)*(mod|mods|adm|adms|op|ops|owner|leader|head|chief|director|creator|maker|master|host|sup|care|contact|report|reports|rules|news|update|updates|notice|alert|bank|pay|cash|money|prize|winner|gift|reward|promo|offer|pro|vip|ai|user|guest|member|null|undefined|deleted|unknown|nobody|test|tester|login|account|password|code|otp|owner|staff|team|help|helper|manager|boss|ceo|founder|dev|root|agent|bot|zen|zane|info|service)(\d*|zen|zane|bot|app|chat|lk)*$/
const OWNER = /shamar(?!a)|shamara?[ckq]+ass?im/
/** The ways a name can be read: "adm1n", "0perator" and "sh4mar" are the same as the real words. */
const readings = (n) => {
  const flat = n.replace(/[_.]/g, ''), l = flat.replace(/0/g, 'o').replace(/3/g, 'e').replace(/4/g, 'a').replace(/5/g, 's').replace(/7/g, 't').replace(/8/g, 'b')
  return [...new Set([flat, l, l.replace(/1/g, 'i'), l.replace(/1/g, 'l')].flatMap((x) => [x, x.replace(/(.)\1+/g, '$1')]))]
}
const teamName = (n) => readings(n).some((x) => RESERVED.test(x) || RESERVED_ALONE.test(x) || OWNER.test(x))
const goodName = (v, owner = false) => {
  const n = String(v ?? '').trim().toLowerCase().replace(/^@/, '')
  if (!/^[a-z0-9][a-z0-9_.]{2,18}[a-z0-9_]$/.test(n)) return { error: 'bad_name', message: 'Use 4 to 20 letters, numbers, _ or a dot.' }
  if ((!owner && teamName(n)) || hasBadWord(n.replace(/[_.\d]+/g, ' '))) return { error: 'name_no', message: 'This name cannot be used. Choose another one.' }
  return { name: n }
}
const nameTaken = (n, acc) => Object.entries(db.users).some(([a, u]) => a !== acc && u.name === n)
/** A few free names close to one that is taken, all small letters. */
const suggestNames = (base, acc) => {
  const b = String(base || '').toLowerCase().replace(/^@/, '').replace(/[^a-z0-9]/g, '').slice(0, 14) || 'zen'
  const tries = []
  for (let i = 1; i <= 9; i++) tries.push(b + i)
  tries.push(b + 'lk', b + 'x', b + '01', b + '99', b + '123', b + '_')
  for (let i = 0; i < 40; i++) tries.push(b + (Math.floor(Math.random() * 90) + 10))
  const out = []
  for (const t of tries) {
    const g = goodName(t)
    if (!g.error && !nameTaken(g.name, acc) && !out.includes(g.name)) out.push(g.name)
    if (out.length >= 3) break
  }
  return out
}
const userOf = (id) => db.users[byId.get(String(id || ''))]
const online = (id) => now() - (live.get(id) || 0) < ONLINE_MS
/** Muted by `u`? key = a person's id, or 'all' for the public room. The other person is never told. */
const muted = (u, key) => { const t = u?.mutes && Object.hasOwn(u.mutes, key) ? u.mutes[key] : 0; return t === -1 || t > now() }
/** 'premium', 'pro' or '': only which of them, never until when. Shown by the name and round the photo in Music. */
const planMark = (id) => { try { return C.planKind?.(byId.get(id)) || '' } catch { return '' } }
const withPlan = (id) => { const pl = planMark(id); return pl ? { pl } : {} }
const face = (u, viewer) => ({ id: u.id, name: u.name, pv: u.pv || 0, ...withPlan(u.id), online: online(u.id), ...(u.pub ? { pub: u.pub } : {}), ...(viewer?.nicks?.[u.id] ? { nick: viewer.nicks[u.id] } : {}), ...(viewer && muted(viewer, u.id) ? { mute: true } : {}) })
/** The permanent id in a profile link: random, and it stays when the name is changed. */
const linkOf = (u) => { if (!u.link) { u.link = newId(8); save() } return u.link }
const pairKey = (a, b) => [a, b].sort().join('_')
// ZEN_TESTERS in the server's settings (emails with commas): somebody can try it before Shamar has its page
const envTesters = () => String(process.env.ZEN_TESTERS || '').toLowerCase().split(/[\s,]+/).filter(Boolean)
const isTester = (acc) => { const m = String(C.accountEmail(acc) || '').toLowerCase(); return !!m && (db.testers.includes(m) || envTesters().includes(m)) }
const allowed = (acc) => db.on || isTester(acc)
// Zane Music has the people and the private messages of this file, but not the public room and the status
const open = (acc, music) => music ? !!C.musicOpen?.(acc) : allowed(acc)
/** For the app's Bots tab: is the Zen Chat box shown to this account? */
export const zenFor = (acc) => !!acc && allowed(acc)
const blockedPair = (a, b) => a.blocked?.includes(b.id) || b.blocked?.includes(a.id)

function limit(key, max, ms) {
  const t = now(), l = (hits.get(key) || []).filter((x) => t - x < ms)
  if (l.length >= max) { hits.set(key, l); return true }
  l.push(t); hits.set(key, l)
  return false
}
function wake(key) { const s = waiting.get(key); if (s) for (const f of [...s]) f() }

const shut = (u) => u.banned === 'auto' ? { error: 'zen_wait', message: 'Your account is waiting for our team to check it.' }
  : u.banned ? { error: 'zen_out', message: 'You cannot use this part of Zonara any more. Write to the Shamzzz team in the live chat if this is a mistake.' }
  : u.muteUntil > now() ? { error: 'zen_quiet', message: `Other people reported you. You can write again in ${Math.max(1, Math.ceil((u.muteUntil - now()) / 3600_000))} h.`, until: u.muteUntil } : null

const cleanText = (v) => String(typeof v === 'string' ? v : '').replace(/[\u0000-\u0009\u000b-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '').replace(/\n{4,}/g, '\n\n\n').trim()
/** A photo or a voice message from the app: checked, made again, kept encrypted. */
async function makeFile(b64, kind, keep = true) {
  const voice = kind === 'voice', buf = fromB64(b64, voice ? 2_500_000 : 3_500_000)
  if (!buf || (voice ? buf.toString('latin1', 4, 8) !== 'ftyp' : !kindOf(buf))) return { code: 400, error: 'bad_file', message: 'This file cannot be sent.' }
  try { const b = await remake(buf, kind); return keep ? { f: putFile(b, voice ? 'm4a' : 'jpg') } : { buf: b } }
  catch (e) { return e.busy ? { code: 503, error: 'busy', message: 'Busy right now. Try again in a moment.' } : { code: 400, error: 'bad_file', message: 'This file cannot be sent.' } }
}

// ---------------- notifications ----------------
/** Something new for this person. The words are not sent: the phone asks this server for them (see zenPush). */
function ping(u, fallback) {
  const acc = byId.get(u.id)
  if (!acc) return
  C.notify(acc, C.musicOpen?.(acc) ? 'Zonara Music' : 'Zen Chat', fallback, Object.keys(u.push || {}))
}
const S = zenSocial({ db: () => db, now, newId, save, userOf: (id) => userOf(id), face: (u, v) => face(u, v), shut: (u) => shut(u), blockedPair: (a, b) => blockedPair(a, b), limit: (...a) => limit(...a),
  clean: cleanText, hasBadWord, makeFile: (b, k) => makeFile(b, k), getFile, ping, linkOf, muted })
// the messages of the Community (community.js): reported here like all the others
let R = { find: () => null, hide() {}, wipe: () => false, wipeAll() {}, file: () => null }

// ---------------- messages ----------------
/** Me, with the time from when the name can be changed again (0 = now). */
const mineOf = (u) => ({ ...face(u), made: u.made, nameNext: u.nameAt && now() - u.nameAt < 7 * DAY ? u.nameAt + 7 * DAY : 0 })
const textOf = (m) => m.k === 'box' ? 'New message' : m.k === 'photo' ? '📷' : m.k === 'voice' ? '🎤' : m.text
function out(m, me) {
  const base = { id: m.id, at: m.at, seq: m.seq, from: m.from, me: m.from === me.id }
  if (m.gone) return { ...base, k: 'gone' }
  if (m.hid && m.from !== me.id) return { ...base, k: 'hidden' }
  return { ...base, k: m.k, ...(m.text ? { text: m.text } : {}), ...(m.k === 'voice' ? { secs: m.secs } : {}), ...(m.k === 'box' ? { box: m.box, ...(m.f ? { file: true } : {}) } : {}), ...(m.re ? { re: m.re } : {}), ...(m.fwd ? { fwd: true } : {}) }
}
/** The messages of one chat as this person may see them ('all' = the public room). */
function listFor(me, other) {
  if (other) return db.pairs[pairKey(me.id, other.id)]?.msgs || []
  return db.room.filter((m) => !me.blocked?.includes(m.from))
}
function stateFor(me, other) {
  const key = other ? pairKey(me.id, other.id) : 'all'
  const who = []
  for (const [k, t] of typing) {
    const [c, id] = k.split('|')
    if (c === key && id !== me.id && t.until > now() && !me.blocked?.includes(id)) who.push({ name: userOf(id)?.name || '', kind: t.kind })
  }
  const st = { typing: who.slice(0, 3) }
  if (other) { st.online = online(other.id) && !blockedPair(me, other); st.read = db.pairs[key]?.read?.[other.id] || 0; st.blocked = !!me.blocked?.includes(other.id) }
  return st
}
const count = () => [...live.keys()].filter((id) => online(id)).length

function chatAnswer(me, other, after, before) {
  let l = listFor(me, other), more = false
  if (before) { const x = l.filter((m) => m.at < before); more = x.length > PAGE; l = x.slice(-PAGE) }
  else if (after) l = l.filter((m) => m.seq > after).slice(-200)
  else { more = l.length > PAGE; l = l.slice(-PAGE) }
  const people = {}
  for (const m of l) { const u = userOf(m.from); if (u) people[m.from] = { name: u.name, pv: u.pv || 0, ...withPlan(u.id), ...(me.nicks?.[u.id] ? { nick: me.nicks[u.id] } : {}) } }
  const st = stateFor(me, other)
  return { ok: true, msgs: l.map((m) => out(m, me)), more, people, ...st, sig: JSON.stringify(st), count: count(), all: S.allState(me), ...(other ? { other: face(other, me) } : {}) }
}
function markRead(me, other) {
  const p = other ? db.pairs[pairKey(me.id, other.id)] : null, last = (other ? p?.msgs : db.room)?.at(-1)?.at || 0
  if (!last) return
  if (other) { if ((p.read ||= {})[me.id] >= last) return; p.read[me.id] = last; save(); wake(pairKey(me.id, other.id)) }
  else if ((me.roomRead || 0) < last) { me.roomRead = last; save() }
}

/** Holds the request until something changes in this chat. The person who waits is here, so he counts as online. */
function hold(key, ms, res) {
  return new Promise((done) => {
    const s = waiting.get(key) || new Set()
    waiting.set(key, s)
    const end = () => { clearTimeout(t); s.delete(end); if (!s.size && waiting.get(key) === s) waiting.delete(key); done() }
    const t = setTimeout(end, ms)
    s.add(end)
    res.once('close', end)
  })
}

/** A message that was locked on the phone: this server keeps and hands on something it cannot read. */
const goodBox = (v) => typeof v === 'string' && v.length >= 60 && v.length <= 12_000 && /^[A-Za-z0-9+/=.]+$/.test(v)

async function sendMsg(me, other, body, music = false) {
  const stop = shut(me)
  if (stop) return [403, stop]
  if (other && blockedPair(me, other)) return [403, { error: 'not_available', message: 'You cannot write to this person.' }]
  if (other?.banned) return [403, { error: 'not_available', message: 'You cannot write to this person.' }]
  if (limit('s|' + me.id, 8, 12_000) || limit('S|' + me.id, 60, 5 * MIN)) return [429, { error: 'slow', message: 'Too fast. Wait a few seconds.' }]
  const key = other ? pairKey(me.id, other.id) : 'all'
  const pair = other ? db.pairs[key] : null
  if (other && !pair?.msgs.some((m) => m.from === other.id)) {
    // nobody gets a flood from a stranger
    if ((pair?.msgs.filter((m) => m.from === me.id).length || 0) >= FIRST_MSGS) return [403, { error: 'wait_answer', message: 'Wait until this person answers.' }]
    if (!pair) {
      const day = Math.floor(now() / DAY)
      if (me.newDay !== day) { me.newDay = day; me.newCount = 0 }
      if (me.newCount >= NEW_PEOPLE_DAY) return [429, { error: 'many_new', message: 'You wrote to many new people today. Try again tomorrow.' }]
      me.newCount++
    }
  }
  const m = { id: newId(8), from: me.id, at: 0, seq: 0, k: 'text' }
  if (music) {
    // no open words by mistake: in Zane Music a private message is always locked
    if (!goodBox(body.box)) return [400, { error: 'not_locked', message: 'Update Zonara to send messages.' }]
    m.k = 'box'; m.box = body.box
    if (body.file) {
      if (limit('f|' + me.id, 20, 10 * MIN)) return [429, { error: 'slow', message: 'Too many photos or voice messages. Wait a few minutes.' }]
      const buf = fromB64(body.file, 3_500_000)
      if (!buf) return [400, { error: 'bad_file', message: 'This file cannot be sent.' }]
      m.f = putFile(buf, 'bin')
    }
  }
  const text = music ? '' : cleanText(body.text).slice(0, 1000)
  if (!other && S.hasAll(text) && !S.allState(me).left) return [429, S.takeAll(me)]
  if (!music && (body.image || body.audio)) {
    if (limit('f|' + me.id, 20, 10 * MIN)) return [429, { error: 'slow', message: 'Too many photos or voice messages. Wait a few minutes.' }]
    const voice = !body.image, r = await makeFile(voice ? body.audio : body.image, voice ? 'voice' : 'photo')
    if (r.error) return [r.code, { error: r.error, message: r.message }]
    m.f = r.f
    m.k = voice ? 'voice' : 'photo'
    if (voice) m.secs = Math.min(120, Math.max(1, Math.round(+body.secs) || 1))
    // while the file was made: blocked, banned or gone in the meantime
    if (shut(me) || !userOf(me.id) || (other && (!userOf(other.id) || blockedPair(me, other)))) return [403, { error: 'not_available', message: 'You cannot write to this person.' }]
  }
  if (!text && !m.f && !m.box) return [400, { error: 'empty', message: 'Write your message.' }]
  if (!other && text && hasBadWord(text)) return [400, { error: 'bad_word', message: 'There is a word in it that is not allowed here.' }]
  if (text && m.k !== 'voice') m.text = text
  const list = other ? (db.pairs[key] ||= { msgs: [], read: {} }).msgs : db.room
  let quoted = null
  if (body.re) {
    const q = listFor(me, other).find((x) => x.id === String(body.re) && !x.gone && !x.hid)
    if (q) { quoted = q; m.re = { id: q.id, name: userOf(q.from)?.name || '', text: q.k === 'box' ? '' : textOf(q).slice(0, 90) } }
  }
  if (body.sid && other) {   // an answer to a status
    const st = S.statusById(String(body.sid))
    if (st && st.u === other.id && S.canSee(me, other)) m.re = { id: '', name: other.name, text: `Status: ${st.text || '📷'}`.slice(0, 90) }
  }
  // the same words again and again
  if (m.k === 'text' && text.length > 5 && list.slice(-12).filter((x) => x.from === me.id && x.text === text && now() - x.at < 5 * MIN).length >= 2) return [429, { error: 'again', message: 'You already sent this.' }]
  if (!other && S.hasAll(text)) { const bad = S.takeAll(me); if (bad) return [429, bad] }
  m.at = Math.max(now(), (list.at(-1)?.at || 0) + 1)
  m.seq = nextSeq()
  list.push(m)
  if (list.length > (other ? KEEP_PAIR : KEEP_ROOM) + 50) list.splice(0, 50)
  typing.delete(`${key}|${me.id}`)
  if (other) (db.pairs[key].read ||= {})[me.id] = m.at
  else me.roomRead = m.at
  save()
  wake(key)
  if (other) {
    if (!blockedPair(me, other) && !muted(other, me.id) && (other.push || !online(other.id)) && now() - (told.get(`${other.id}|${me.id}`) || 0) > (other.push ? 2000 : 10 * MIN)) {
      told.set(`${other.id}|${me.id}`, now())
      ping(other, `@${me.name} sent you a message`)   // never the words themselves
    }
  } else {
    const at = { mid: m.id, text: textOf(m).slice(0, 90), where: 'room' }
    const mentioned = new Set()
    for (const n of S.namesIn(text)) { const u = Object.values(db.users).find((x) => x.name === n && !x.banned); if (u && u.id !== me.id) { mentioned.add(u.id); S.news(u, 'mention', me, at) } }
    if (S.hasAll(text)) for (const u of Object.values(db.users)) if (u.id !== me.id && !u.banned && !mentioned.has(u.id)) S.news(u, 'mention', me, at)
    const to = quoted && quoted.from !== me.id ? userOf(quoted.from) : null
    if (to && !mentioned.has(to.id) && !S.hasAll(text)) S.news(to, 'reply', me, at)
  }
  return [200, { ok: true, msg: out(m, me), all: S.allState(me) }]
}

function report(me, body) {
  const who = userOf(body.user)
  if (!who || who.id === me.id) return [404, { error: 'not_found', message: 'This person is not here any more.' }]
  if (limit('r|' + me.id, 15, DAY)) return [429, { error: 'many_reports', message: 'You sent many reports today. Try again tomorrow.' }]
  const why = WHY.includes(body.why) ? body.why : 'other'
  let msg = null, where = 'profile'
  if (body.sid) {
    const st = S.statusById(String(body.sid))
    if (!st || st.u !== who.id || !S.canSee(me, who)) return [404, { error: 'not_found', message: 'This status is not here any more.' }]
    msg = { id: st.id, k: st.k, text: st.text || '', f: st.f || '', at: st.at }
    where = 'status'
  } else if (body.mid) {
    const room = db.room.find((m) => m.id === body.mid && m.from === who.id)
    const comm = room ? null : R.find(body.mid, who.id)
    const priv = room || comm ? null : db.pairs[pairKey(me.id, who.id)]?.msgs.find((m) => m.id === body.mid && m.from === who.id)
    msg = room || comm || priv
    if (!msg || msg.gone) return [404, { error: 'not_found', message: 'This message is not here any more.' }]
    where = room ? 'room' : comm ? 'community' : 'private'
    if (comm) msg = { id: comm.id, k: comm.k === 'song' ? 'text' : comm.k, text: comm.text || (comm.song ? `[song] ${comm.song.title}` : ''), f: comm.f || '', at: comm.at }
    // locked: only the phone of the person who reports can say what was in it, and only this one message
    if (msg.k === 'box') msg = { id: msg.id, k: 'text', text: cleanText(body.said).slice(0, 1000) || '(photo, voice message or song)', f: '', at: msg.at, said: true }
  }
  let r = db.reports.find((x) => x.state === 'open' && x.who === who.id && (msg ? x.msg?.id === msg.id : !x.msg))
  if (!r) {
    r = { id: newId(6), who: who.id, where, at: now(), by: [], state: 'open', ...(msg ? { msg: { id: msg.id, k: msg.k, text: msg.text || '', f: msg.f || '', at: msg.at, ...(msg.said ? { said: true } : {}) } } : {}) }
    db.reports.push(r)
  }
  if (r.by.some((b) => b.id === me.id)) return [200, { ok: true, again: true }]
  r.by.push({ id: me.id, why, at: now(), ...(me.phone ? { ph: me.phone } : {}) })
  r.at = now()
  if (msg && where === 'room' && new Set(r.by.map((b) => b.ph || b.id)).size >= db.rules.hide && !msg.hid) { msg.hid = true; msg.seq = nextSeq(); wake('all'); S.warn(who, 'hidden') }
  if (where === 'community' && new Set(r.by.map((b) => b.ph || b.id)).size >= db.rules.hide && !R.find(msg.id)?.hid) { R.hide(msg.id, true); S.warn(who, 'hidden') }
  if (where === 'status' && new Set(r.by.map((b) => b.ph || b.id)).size >= db.rules.hide && db.stats.some((x) => x.id === msg.id)) { db.stats = db.stats.filter((x) => x.id !== msg.id); S.warn(who, 'hidden') }
  // people, not accounts: many accounts on one phone are one person
  const people = new Set(db.reports.filter((x) => x.state === 'open' && x.who === who.id).flatMap((x) => x.by.filter((b) => now() - b.at < 7 * DAY).map((b) => b.ph || b.id)))
  let did = ''
  if (people.size >= db.rules.wait && !who.banned) { who.banned = 'auto'; did = ' Waiting until you look at it.'; S.warn(who, 'wait') }
  else if (people.size >= db.rules.mute && !(who.muteUntil > now()) && !who.banned) { who.muteUntil = now() + DAY; who.muteBy = 'auto'; did = ' Quiet for 24 hours.'; S.warn(who, 'quiet', { until: who.muteUntil }) }
  save()
  if (r.by.length === 1 || did || why === 'child') C.tellAdmins?.(`🚩 Zonara Music: @${who.name} was reported (${why}, ${people.size} ${people.size === 1 ? 'person' : 'people'}).${did}`, 'Shamar', 'zen')
  return [200, { ok: true }]
}

/** The app's routes, /api/zen/*. (A message is named by `mid`: `id` is filled in from a header by server.js.) body[acc] is the logged-in account: nobody can name another one. */
export async function zenApp(req, res, url, body, { acc, sendFile, music = false }) {
  const send = C.send, p = url.pathname.slice((music ? '/api/friends/' : '/api/zen/').length), post = req.method === 'POST'
  if (!acc) return send(res, 401, { error: 'need_login', message: 'Log in to Zonara first.' })
  if (!open(acc, music)) return send(res, 403, { error: 'zen_off', message: music ? 'Zonara Music is not open right now.' : 'Zen Chat is not open right now.' })
  if (music && (body.with === 'all' || p.startsWith('status'))) return send(res, 404, { error: 'not_found' })
  const me = db.users[acc]
  const phone = String(body.phone || '')
  if (p === 'me') return send(res, 200, { ok: true, me: me ? mineOf(me) : null, ...(me?.banned ? shut(me) : {}), count: count() })
  if (p === 'join') {
    if (!post) return send(res, 405, { error: 'method' })
    if (me?.banned || (phone && db.banPhones[phone])) return send(res, 403, shut({ banned: true }))
    if (!me && body.adult !== true) return send(res, 400, { error: 'adult', message: 'Only for people who are 18 or older.' })
    if (limit('n|' + acc, 20, 60 * MIN)) return send(res, 429, { error: 'slow', message: 'Too many tries. Wait a little.' })
    const n = goodName(body.name, isTester(acc))
    if (n.error) return send(res, 400, n)
    if (nameTaken(n.name, acc)) return send(res, 409, { error: 'taken', message: 'That name is taken.', names: suggestNames(n.name, acc) })
    if (body.check) return send(res, 200, { ok: true, free: true })
    if (me) {
      if (me.name !== n.name) {
        if (now() - (me.nameAt || 0) < 7 * DAY) return send(res, 429, { error: 'name_soon', message: 'The name can be changed once in 7 days.' })
        me.name = n.name; me.nameAt = now()
      }
    } else {
      const id = newId(8)
      db.users[acc] = { id, name: n.name, made: now(), nameAt: 0, blocked: [], following: [], requests: [], phone, roomRead: db.room.at(-1)?.at || 0 }
      byId.set(id, acc)
    }
    save()
    return send(res, 200, { ok: true, me: mineOf(db.users[acc]) })
  }
  if (!me) return send(res, 403, { error: 'zen_join', message: 'Choose your name first.' })
  // somebody who is out or waiting can still read what Zanebot told him
  if (me.banned && p === 'news' && body.box === 'zanebot') return send(res, 200, { ok: true, items: me.warns || [] })
  if (me.banned) return send(res, 403, shut(me))
  if (phone && me.phone !== phone) { me.phone = phone; save() }
  if (p === 'pushkey') {   // for the phone's notifications: a key that can only read what is new and answer it
    if (!post) return send(res, 405, { error: 'method' })
    const dev = String(body.device || body.did || '').slice(0, 80)
    if (!dev) return send(res, 400, { error: 'bad_device' })
    me.push ||= {}
    if (body.off) { delete me.push[dev]; save(); return send(res, 200, { ok: true }) }
    me.push[dev] ||= newId(24)
    const keys = Object.keys(me.push)
    if (keys.length > 6) delete me.push[keys[0]]
    save()
    return send(res, 200, { ok: true, key: me.push[dev] })
  }
  live.set(me.id, now())

  if (p === 'key') {   // the open half of this phone's key: others lock their messages with it. The other half never leaves the phone.
    if (!post) return send(res, 405, { error: 'method' })
    if (!/^[A-Za-z0-9+/]{43}=$/.test(String(body.pub || ''))) return send(res, 400, { error: 'bad_key' })
    if (me.pub !== body.pub) {
      if (limit('k|' + me.id, 10, DAY)) return send(res, 429, { error: 'slow', message: 'Too many tries. Wait a little.' })
      me.pub = body.pub; me.pubAt = now(); save()
      for (const k of waiting.keys()) if (k.split('_').includes(me.id)) wake(k)
    }
    return send(res, 200, { ok: true })
  }
  if (p === 'photo') {
    if (post) {
      if (body.remove) { me.photo = ''; me.pv = 0; save(); return send(res, 200, { ok: true, me: face(me) }) }
      if (limit('p|' + me.id, 10, 60 * MIN)) return send(res, 429, { error: 'slow', message: 'Too many tries. Wait a little.' })
      const buf = fromB64(body.image, 3_500_000)
      if (!buf || !kindOf(buf)) return send(res, 400, { error: 'bad_file', message: 'This file cannot be sent.' })
      try { me.photo = putFile(await remake(buf, 'face'), 'jpg'); me.pv = now() } catch (e) { return send(res, e.busy ? 503 : 400, { error: 'bad_file', message: 'This file cannot be sent.' }) }
      save()
      return send(res, 200, { ok: true, me: face(me) })
    }
    const u = userOf(body.u), f = u?.photo && !(u.id !== me.id && blockedPair(me, u)) ? getFile(u.photo) : null
    return f ? sendFile({ data: f, mime: 'image/jpeg' }) : send(res, 404, { error: 'not_found' })
  }
  if (p.startsWith('status') || ['profile', 'follows', 'follow', 'answer', 'settings', 'nick', 'mute', 'news'].includes(p)) {
    const r = await S.route(p, post, me, body, sendFile)
    if (r) return r[0] === 0 ? undefined : send(res, ...r)
  }
  if (p === 'list') {
    const pairs = []
    for (const [k, x] of Object.entries(db.pairs)) {
      const ids = k.split('_')
      if (!ids.includes(me.id) || !x.msgs.length) continue
      const o = userOf(ids[0] === me.id ? ids[1] : ids[0])
      if (!o || me.blocked?.includes(o.id)) continue
      const last = x.msgs.at(-1), read = x.read?.[me.id] || 0
      // a private account: somebody it does not follow and has not answered is a request
      const req = !!me.priv && !S.follows(me, o) && !x.msgs.some((m) => m.from === me.id)
      pairs.push({ ...face(o, me), online: online(o.id) && !blockedPair(me, o), at: last.at, last: out(last, me), new: x.msgs.filter((m) => m.from === o.id && m.at > read && !m.gone).length, ...(req ? { req: true } : {}) })
    }
    pairs.sort((a, b) => b.at - a.at)
    const room = listFor(me, null), last = room.at(-1)
    const st = S.statusList(me)
    return send(res, 200, { ok: true, me: face(me), count: count(), inbox: S.inbox(me), priv: !!me.priv, link: linkOf(me), all: S.allState(me), shut: shut(me),
      status: { mine: st.mine, people: st.people.slice(0, 40) },
      here: Object.values(db.users).filter((u) => u.id !== me.id && !u.banned && online(u.id) && !blockedPair(me, u)).slice(0, 20).map((u) => face(u, me)), pairs: pairs.slice(0, 200),
      room: { ...(muted(me, 'all') ? { mute: true } : {}), last: last ? { ...out(last, me), name: userOf(last.from)?.name || '' } : null, new: Math.min(99, room.filter((m) => m.at > (me.roomRead || 0) && m.from !== me.id && !m.gone).length) },
      blocked: (me.blocked || []).map((id) => userOf(id)).filter(Boolean).map((u) => ({ id: u.id, name: u.name, pv: 0 })) })
  }
  if (p === 'people') {   // who is here now; with a search also people who are not
    const q = String(body.q || '').trim().toLowerCase().replace(/^@/, '').slice(0, 20)
    const l = Object.values(db.users).filter((u) => u.id !== me.id && !u.banned && !blockedPair(me, u) && (q ? u.name.includes(q) : online(u.id)))
    l.sort((a, b) => (online(b.id) - online(a.id)) || (q ? b.name.startsWith(q) - a.name.startsWith(q) : 0) || a.name.localeCompare(b.name))
    return send(res, 200, { ok: true, count: count(), people: l.slice(0, 100).map((u) => face(u, me)) })
  }
  if (p === 'file') {
    // only a message this person can see: the public room, or his own private chats
    const o = userOf(body.with), m = listFor(me, o || null).find((x) => x.id === body.mid)
    const f = m && !m.gone && (!m.hid || m.from === me.id) ? getFile(m.f) : null
    return f ? sendFile({ data: f, mime: m.k === 'box' ? 'application/octet-stream' : m.k === 'voice' ? 'audio/mp4' : 'image/jpeg' }) : send(res, 404, { error: 'not_found' })
  }
  if (p === 'report') return post ? send(res, ...report(me, body)) : send(res, 405, { error: 'method' })
  if (p === 'block') {
    if (!post) return send(res, 405, { error: 'method' })
    const u = userOf(body.user)
    if (!u || u.id === me.id) return send(res, 404, { error: 'not_found' })
    me.blocked = (me.blocked || []).filter((x) => x !== u.id)
    if (body.on !== false) { if (me.blocked.length >= 500) me.blocked.shift(); me.blocked.push(u.id); S.blocked(me, u) }
    save(); wake(pairKey(me.id, u.id))
    return send(res, 200, { ok: true, blocked: body.on !== false })
  }
  if (!['chat', 'send', 'typing', 'delete'].includes(p)) return send(res, 404, { error: 'not_found' })
  // from here on: one chat, with 'all' (the room) or one person
  const room = body.with === 'all', other = room ? null : userOf(body.with)
  if (!room && (!other || other.id === me.id)) return send(res, 404, { error: 'not_found', message: 'This person is not here any more.' })
  const key = room ? 'all' : pairKey(me.id, other.id)
  if (p === 'chat') {
    const after = +body.after || 0, before = +body.before || 0
    const wait = after ? Math.min(25, Math.max(0, +body.wait || 0)) * 1000 : 0, end = now() + wait
    let a = chatAnswer(me, other, after, before)
    // somebody else's typing can end while nothing happens: look again now and then
    while (!a.msgs.length && a.sig === body.sig && now() < end && !res.destroyed) {
      await hold(key, Math.min(4000, end - now()), res)
      if (res.destroyed) return
      if (!userOf(me.id) || me.banned) return send(res, 403, shut({ banned: true }))
      live.set(me.id, now())
      a = chatAnswer(me, other, after, before)
    }
    if (!before) markRead(me, other)
    return send(res, 200, a)
  }
  if (!post) return send(res, 405, { error: 'method' })
  if (p === 'typing') {
    if (shut(me) || (other && blockedPair(me, other))) return send(res, 200, { ok: true })
    const k = `${key}|${me.id}`
    if (body.kind === 'typing' || body.kind === 'recording') typing.set(k, { kind: body.kind, until: now() + 6000 }); else typing.delete(k)
    if (typing.size > 2000) typing.clear()
    wake(key)
    return send(res, 200, { ok: true })
  }
  if (p === 'delete') {
    const m = (room ? db.room : db.pairs[key]?.msgs || []).find((x) => x.id === body.mid && x.from === me.id)
    if (!m) return send(res, 404, { error: 'not_found', message: 'This message is not here any more.' })
    m.gone = true; m.text = ''; m.f = ''; delete m.box; delete m.re; m.seq = nextSeq()
    save(); wake(key)
    return send(res, 200, { ok: true, msg: out(m, me) })
  }
  return send(res, ...await sendMsg(me, other, body, music))
}

/** For music.js: the people, without their accounts going any further. */
export const zenPeople = { of: (acc) => db.users[acc], byId: (id) => userOf(id), accOf: (id) => byId.get(id), face: (u, v) => face(u, v), follows: (a, b) => S.follows(a, b), followersOf: (u) => S.followersOf(u), blockedPair: (a, b) => blockedPair(a, b), shut: (u) => shut(u),
  byName: (n) => Object.values(db.users).find((u) => u.name === n && !u.banned), online: (id) => online(id), here: (id) => { live.set(id, now()) }, makeFile: (b, k) => makeFile(b, k, false),
  reportsFrom: (x) => { R = x }, reportFiles: () => db.reports.map((r) => r.msg?.f) }

/** The account was deleted: the person, all the messages and the files go. */
export function zenForget(acc) {
  const u = db.users[acc]
  if (!u) return
  delete db.users[acc]; byId.delete(u.id); live.delete(u.id)
  db.room = db.room.filter((m) => m.from !== u.id)
  for (const k of Object.keys(db.pairs)) if (k.split('_').includes(u.id)) delete db.pairs[k]
  S.tidy()
  if (u.banned && u.phone) db.banPhones[u.phone] = now()
  saveNow(); wake('all')
}

// ---------------- Shamar (the admin key is already checked) ----------------
const adminUser = (u) => u ? { ...face(u), email: C.accountEmail(byId.get(u.id)) || '', made: u.made, banned: u.banned || '', muteUntil: u.muteUntil > now() ? u.muteUntil : 0 } : null
function adminState() {
  const open = db.reports.filter((r) => r.state === 'open')
  return {
    ok: true, on: db.on, testers: db.testers, users: Object.keys(db.users).length, count: count(), today: db.room.filter((m) => now() - m.at < DAY).length, open: open.length,
    // most reported first
    reports: open.sort((a, b) => b.by.length - a.by.length || b.at - a.at).slice(0, 200).map((r) => ({
      id: r.id, at: r.at, where: r.where, who: adminUser(userOf(r.who)), n: r.by.length,
      why: Object.entries(r.by.reduce((o, b) => ({ ...o, [b.why]: (o[b.why] || 0) + 1 }), {})).sort((a, b) => b[1] - a[1]).map(([k, n]) => ({ k, n })),
      by: r.by.slice(0, 20).map((b) => userOf(b.id)?.name || '?'), msg: r.msg ? { k: r.msg.k, text: r.msg.text, at: r.msg.at, file: !!r.msg.f, ...(r.msg.said ? { said: true } : {}) } : null
    })),
    out: Object.values(db.users).filter((u) => u.banned || u.muteUntil > now()).map(adminUser),
    rules: db.rules
  }
}
export async function zenAdmin(req, res, url, body, sendFile) {
  const send = C.send
  if (url.pathname === '/admin/zen/file') {
    const n = body.user ? userOf(body.user)?.photo : db.reports.find((r) => r.id === body.id)?.msg?.f, f = getFile(n) || R.file(n)
    return f ? sendFile({ data: f, mime: f.toString('latin1', 4, 8) === 'ftyp' ? 'audio/mp4' : 'image/jpeg' }) : send(res, 404, { error: 'not_found' })
  }
  if (req.method !== 'POST') return send(res, 200, adminState())
  if (typeof body.on === 'boolean') db.on = body.on
  if (body.rules && typeof body.rules === 'object') {
    const n = (v, d) => Number.isFinite(+v) && +v >= 1 ? Math.min(1000, Math.round(+v)) : d
    const hide = n(body.rules.hide, db.rules.hide), mute = Math.max(hide, n(body.rules.mute, db.rules.mute)), wait = Math.max(mute, n(body.rules.wait, db.rules.wait))
    db.rules = { hide, mute, wait }
  }
  if (Array.isArray(body.testers)) db.testers = [...new Set(body.testers.map((e) => String(e || '').trim().toLowerCase()).filter((e) => /^[^\s@]{1,64}@[^\s@]{3,190}$/.test(e)))].slice(0, 50)
  const act = String(body.act || '')
  if (act) {
    const r = db.reports.find((x) => x.id === body.id), u = r ? userOf(r.who) : userOf(body.user)
    if (!u && !r) return send(res, 404, { error: 'not_found', message: 'This is not here any more.' })
    if (r?.where === 'status' && (act === 'remove' || act === 'ban')) db.stats = db.stats.filter((x) => x.id !== r.msg.id)
    const real = r?.msg ? (db.room.find((m) => m.id === r.msg.id) || Object.values(db.pairs).flatMap((x) => x.msgs).find((m) => m.id === r.msg.id)) : null
    if (act === 'dismiss') {   // nothing wrong with it: everything the reports did by themselves is taken back
      if (real?.hid) { real.hid = false; real.seq = nextSeq() }
      if (r?.where === 'community') R.hide(r.msg.id, false)
      if (r) r.state = 'done'
      if (u?.banned === 'auto') u.banned = ''
      if (u?.muteBy === 'auto') { u.muteUntil = 0; u.muteBy = '' }
    } else if (act === 'remove') {
      if (r?.where === 'community') R.wipe(r.msg.id)
      if (real) { real.gone = true; real.text = ''; real.f = ''; delete real.box; delete real.re; real.seq = nextSeq() }
      if (r) r.state = 'done'
    } else if (act === 'warn' && u) { S.warn(u, 'warn') }
    else if (act === 'mute' && u) { S.warn(u, 'quiet', { until: now() + Math.min(720, Math.max(1, Math.round(+body.hours) || 24)) * 3600_000 }); u.muteUntil = now() + Math.min(720, Math.max(1, Math.round(+body.hours) || 24)) * 3600_000; u.muteBy = 'team' }
    else if (act === 'ban' && u) {
      u.banned = 'team'
      R.wipeAll(u.id)
      S.warn(u, 'out')
      db.stats = db.stats.filter((x) => x.u !== u.id)
      if (u.phone) db.banPhones[u.phone] = now()
      for (const m of db.room) if (m.from === u.id && !m.gone) { m.gone = true; m.text = ''; m.f = ''; delete m.box; delete m.re; m.seq = nextSeq() }
      for (const x of db.reports) if (x.who === u.id) x.state = 'done'
      live.delete(u.id)
    } else if (act === 'free' && u) { if (u.banned || u.muteUntil > now()) S.warn(u, 'free'); u.banned = ''; u.muteUntil = 0; u.muteBy = ''; delete db.banPhones[u.phone] }
    else if (act === 'nophoto' && u) { u.photo = ''; u.pv = 0 }
    else return send(res, 400, { error: 'bad_act' })
    wake('all')
    if (real) for (const k of [...waiting.keys()]) if (k !== 'all') wake(k)
  }
  save()
  return send(res, 200, adminState())
}

/** What is new for a notification, and an answer from it. The key was given to the logged-in app of one phone (pushkey);
 *  it opens nothing else. `phonesOf` says if that phone is still logged in with the account. */
export async function zenPush(req, res, url, body, { sendFile, phonesOf }) {
  const send = C.send, p = url.pathname.slice('/api/zenpush'.length).replace(/^\//, '')
  if (req.method !== 'POST') return send(res, 405, { error: 'method' })
  const key = String(body.key || ''), dev = String(body.device || '')
  if (!/^[a-f0-9]{48}$/.test(key)) return send(res, 401, { error: 'bad_key' })
  const found = Object.entries(db.users).find(([, u]) => u.push?.[dev] === key)
  if (!found) return send(res, 401, { error: 'bad_key' })
  const [acc, me] = found
  if (!phonesOf(acc).includes(dev) || !(allowed(acc) || open(acc, true))) return send(res, 401, { error: 'bad_key' })
  const chatOf = () => body.chat === 'all' ? { room: true, other: null } : { room: false, other: userOf(body.chat) }
  if (p === 'file' || p === 'face') {
    if (p === 'face') { const u = userOf(body.u), f = u?.photo && !blockedPair(me, u) ? getFile(u.photo) : null; return f ? sendFile({ data: f, mime: 'image/jpeg' }) : send(res, 404, { error: 'not_found' }) }
    const { room, other } = chatOf()
    const m = (room || other) && listFor(me, other).find((x) => x.id === body.mid)
    const f = m && !m.gone && !m.hid && m.k === 'photo' ? getFile(m.f) : null
    return f ? sendFile({ data: f, mime: 'image/jpeg' }) : send(res, 404, { error: 'not_found' })
  }
  if (p === 'reply') {
    const { room, other } = chatOf()
    if (!room && (!other || other.id === me.id)) return send(res, 404, { error: 'not_found' })
    // a locked chat is answered in the app: the notification has no key
    if (other && (C.musicOpen?.(acc) || db.pairs[pairKey(me.id, other.id)]?.msgs.some((m) => m.k === 'box'))) return send(res, 409, { error: 'locked' })
    const r = await sendMsg(me, other, { text: body.text, ...(body.re ? { re: body.re } : {}) })
    if (r[0] === 200) markRead(me, other)
    return send(res, ...r)
  }
  if (p === 'read') {
    if (body.chat === 'activity' || body.chat === 'followers' || body.chat === 'zanebot') me[body.chat === 'activity' ? 'readA' : body.chat === 'followers' ? 'readF' : 'readW'] = now()
    else { const { room, other } = chatOf(); if (room) me.readA = now(); else if (other) markRead(me, other) }
    save()
    return send(res, 200, { ok: true })
  }
  const items = []
  for (const [k, x] of Object.entries(db.pairs)) {
    const ids = k.split('_')
    if (!ids.includes(me.id)) continue
    const o = userOf(ids[0] === me.id ? ids[1] : ids[0])
    if (!o || blockedPair(me, o) || muted(me, o.id)) continue
    const fresh = x.msgs.filter((m) => m.from === o.id && m.at > (x.read?.[me.id] || 0) && !m.gone)
    if (fresh.length) items.push({ chat: o.id, title: me.nicks?.[o.id] || `@${o.name}`, u: o.id, pv: o.pv || 0, at: fresh.at(-1).at, mid: fresh.at(-1).id, photo: fresh.at(-1).k === 'photo',
      lines: fresh.some((m) => m.k === 'box') ? [fresh.length > 1 ? `${fresh.length} new messages` : 'New message'] : fresh.slice(-5).map((m) => textOf(m).slice(0, 200)), reply: !fresh.some((m) => m.k === 'box') && !C.musicOpen?.(acc) })
  }
  if (!muted(me, 'all')) for (const n of (me.news || []).filter((x) => (x.k === 'mention' || x.k === 'reply') && x.at > (me.readA || 0) && !muted(me, x.from)).slice(-5)) {
    const o = userOf(n.from)
    if (o) items.push({ chat: 'all', title: `${me.nicks?.[o.id] || '@' + o.name} · Everybody`, u: o.id, pv: o.pv || 0, at: n.at, mid: n.mid || '', re: n.mid || '', lines: [n.text || ''], reply: true,
      photo: db.room.some((m) => m.id === n.mid && m.k === 'photo' && !m.gone && !m.hid) })
  }
  const inbox = S.inbox(me)
  if (inbox.followers.new && inbox.followers.last) items.push({ chat: 'followers', title: 'New followers', at: inbox.followers.last.at, lines: [`@${inbox.followers.last.name} ${inbox.followers.last.k === 'request' ? 'wants to follow you' : inbox.followers.last.k === 'accept' ? 'accepted your request' : 'followed you'}`] })
  const st = (me.news || []).filter((x) => x.k === 'smention' && x.at > (me.readA || 0) && !muted(me, x.from)).at(-1)
  if (st && userOf(st.from)) items.push({ chat: 'activity', title: 'Zen Chat', at: st.at, lines: [`@${userOf(st.from).name} mentioned you in a status`] })
  if (inbox.zanebot?.new) items.push({ chat: 'zanebot', title: 'Zonara ✓', at: inbox.zanebot.last.at, lines: ['A message about your account'] })
  return send(res, 200, { ok: true, items: items.sort((a, b) => a.at - b.at).slice(-10) })
}

/** The page somebody without the app sees for a profile link: name, photo and where to get the app. */
export function zenProfilePage(res, url) {
  const [, , id = '', what = ''] = url.pathname.split('/')
  const u = /^[a-f0-9]{16}$/.test(id) ? Object.values(db.users).find((x) => x.link === id && !x.banned) : null
  if (what === 'photo') {
    const f = u?.photo ? getFile(u.photo) : null
    if (!f) { res.writeHead(404); return res.end() }
    res.writeHead(200, { 'Content-Type': 'image/jpeg', 'Cache-Control': 'public, max-age=300', 'X-Content-Type-Options': 'nosniff' })
    return res.end(f)
  }
  // names are only a-z, 0-9, _ and dot: nothing of them needs escaping
  const who = u ? `${u.photo ? `<img src="/u/${id}/photo" alt="">` : `<div class="f">${u.name[0].toUpperCase()}</div>`}<h1>@${u.name}</h1><p>on Zonara Music</p>` : '<h1>Zonara</h1><p>This profile is not here.</p>'
  const open = u ? `<a class="b l" href="intent://bot.zanebot.online/u/${id}#Intent;scheme=https;package=com.shamar.videosaver;end">Open in app</a>` : ''
  res.writeHead(u ? 200 : 404, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; frame-ancestors 'none'" })
  res.end(`<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${u ? '@' + u.name + ' · ' : ''}Zonara</title>
<style>body{margin:0;font-family:system-ui,sans-serif;background:#f4f1ea;color:#17231d;text-align:center;padding:48px 28px}img,.f{width:120px;height:120px;border-radius:50%;object-fit:cover;margin:0 auto}.f{background:#1b8059;color:#fff;font:800 52px/120px system-ui}h1{margin:16px 0 4px;font-size:24px}p{color:#667;margin:0 0 30px}.b{display:block;max-width:320px;margin:12px auto;padding:15px;border-radius:30px;background:#1b8059;color:#fff;text-decoration:none;font-weight:700}.l{background:#e3efe9;color:#1b8059}</style>
${who}<a class="b" href="https://zanebot.online/download">Download Zonara</a>${open}`)
}
