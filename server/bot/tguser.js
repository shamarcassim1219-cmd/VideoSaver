// =====================================================================
//  Zanebot: a person's OWN Telegram account in the app (all chats, groups, channels), like a second Telegram client.
//  Not the bot: Telegram gives a bot only the chats people start with it.
//  The API ID / hash of my.telegram.org are set in Shamar > Tools. The login itself (phone, code, 2-step password) goes
//  straight to Telegram; the code and the password are never saved or logged. What is kept is Telegram's session key,
//  encrypted with DATA_KEY, one file per login. Only the phone that logged in holds the token that opens it; there is no
//  admin route that reads chats.
//  Library: teleproto (optional). Without it, or without an API ID, this part answers "not ready" and all else works.
// =====================================================================
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import crypto from 'node:crypto'
import { createRequire } from 'node:module'
import { readSecure, writeSecure } from './vault.js'
import { isAcc } from './plans.js'
import { makePlus } from './tgplus.js'
import { changeVoice, toOgg } from './voicefx.js'
import { hear } from './support-ai.js'

const require = createRequire(import.meta.url)
let lib = null
/** The library, loaded on first use. A test passes its own. */
let loadLib = () => (lib ||= { ...require('teleproto'), ...require('teleproto/events'), StringSession: require('teleproto/sessions').StringSession })
let dir = '', cfg = { apiId: 0, apiHash: '' }

const cfgFile = () => path.join(dir, 'config.json')
const fileOf = (id) => path.join(dir, `u-${id}.json`)
const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex')
const same = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y) }

let ctx = { allowed: () => false, notify: null }
const plus = makePlus({
  dir: () => dir, tmp: os.tmpdir(), lib: () => loadLib(), open: (id, u) => open(id, u), peer: (s, c) => peer(s, c), personOf: (x) => personOf(x), fileInfo: (c, m) => fileInfo(c, m), textOf: (m, f) => textOf(m, f),
  messages: (s, c, p, b) => messages(s, c, p, b), allowed: (a) => ctx.allowed(a), notify: (a, t, x) => ctx.notify?.(a, t, x), codeOf: (e) => codeOf(e), changeVoice, toOgg,
  warm: (s) => dialogs(s, 200), hear: (b) => hear(b), drop: (id) => { const s = live.get(id); live.delete(id); if (s) quit(s.client) },
  // Telegram ended this login: forget it here too
  dead: (id, e) => { if (!DEAD.test(codeOf(e))) return false; forget(id); return true }
})
const saved = function * () { for (const f of fs.readdirSync(dir)) { const m = /^u-([a-f0-9]{16})\.json$/.exec(f), u = m && readSecure(path.join(dir, f), null); if (u) yield [m[1], u] } }
export const tgPlus = plus
/** Keeps the accounts connected whose package runs. */
export function startTgPlus(c) {
  ctx = { ...ctx, ...c }
  const go = () => { if (ready()) plus.round(saved).catch((e) => console.log('[tg+] round ' + (e?.name || 'Error'))) }
  setTimeout(go, 20_000).unref()
  setInterval(go, 10 * 60_000).unref()
  setInterval(() => plus.look().catch(() => {}), 60_000).unref()
  setInterval(() => plus.blow().catch(() => {}), 2_000).unref()
  process.once('exit', () => plus.flush())
}

export function initTgUser(dataDir, testLib) {
  dir = path.join(dataDir, 'tg-users')
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  cfg = { ...cfg, ...readSecure(cfgFile(), {}) }
  if (testLib) loadLib = () => testLib
}

const libOk = () => { try { loadLib(); return true } catch { return false } }
const ready = () => cfg.apiId > 0 && !!cfg.apiHash && libOk()

/** Admin: sets the API ID and hash. The hash is never sent back. */
export function tgUserAdmin(body) {
  if (body) {
    const id = Math.floor(+body.apiId || 0), hash = String(body.apiHash || '').trim().toLowerCase()
    if (!(id > 0)) return { error: 'bad_id', message: 'The API ID is a number from my.telegram.org.' }
    if (hash && !/^[a-f0-9]{32}$/.test(hash)) return { error: 'bad_hash', message: 'The API hash has 32 letters and numbers.' }
    if (!hash && !cfg.apiHash) return { error: 'bad_hash', message: 'Enter the API hash too.' }
    cfg = { apiId: id, apiHash: hash || cfg.apiHash }
    writeSecure(cfgFile(), cfg)
  }
  return { ok: true, apiId: cfg.apiId, hashSet: !!cfg.apiHash, library: libOk(), accounts: fs.readdirSync(dir).filter((f) => /^u-.*\.json$/.test(f)).length }
}

// ---------------- errors ----------------
const TEXT = {
  PHONE_NUMBER_INVALID: 'This phone number is not correct. Write it with the country code.',
  PHONE_NUMBER_BANNED: 'Telegram has banned this number.',
  PHONE_NUMBER_UNOCCUPIED: 'This number has no Telegram account.',
  PHONE_NUMBER_FLOOD: 'Too many tries with this number. Try again tomorrow.',
  PHONE_CODE_INVALID: 'The code is wrong. Try again.',
  PHONE_CODE_EMPTY: 'The code is wrong. Try again.',
  PHONE_CODE_EXPIRED: 'The code has ended. Start again to get a new one.',
  PASSWORD_HASH_INVALID: 'The password is wrong. Try again.',
  API_ID_INVALID: 'The API ID or hash in Shamar is not correct.',
  CHAT_WRITE_FORBIDDEN: 'You cannot write in this chat.',
  NEED_EMAIL: 'Telegram asks for a login email. Set it in the Telegram app first, then try again.',
  NO_ACCOUNT: 'This number has no Telegram account.',
  NO_HEAR: 'This is temporarily unavailable. Please try again later.',
  NOFORWARDS: 'This chat does not allow forwarding.',
  FORWARDS_RESTRICTED: 'This chat does not allow forwarding.',
  MESSAGE_AUTHOR_REQUIRED: 'You can only edit your own messages.',
  MESSAGE_EDIT_TIME_EXPIRED: 'This message is too old to edit.',
  MESSAGE_NOT_MODIFIED: 'Nothing was changed.',
  REACTION_INVALID: 'This reaction cannot be used here.',
  PEER_FLOOD: 'Telegram stopped sending for a while. Try again later.',
  USERNAME_NOT_OCCUPIED: 'Nobody was found.',
  USERNAME_INVALID: 'Nobody was found.',
  PHONE_NOT_OCCUPIED: 'Nobody was found.',
  PINNED_DIALOGS_TOO_MUCH: 'Too many chats are pinned.',
  VOICE_MESSAGES_FORBIDDEN: 'This person does not accept voice messages.',
}
const codeOf = (e) => String(e?.errorMessage || e?.message || '').toUpperCase()
function explain(e) {
  const c = codeOf(e)
  if (+e?.seconds > 0) return `Telegram asks to wait ${Math.ceil(e.seconds / 60)} min before trying again.`
  for (const k of Object.keys(TEXT)) if (c.includes(k)) return TEXT[k]
  return 'Telegram did not answer. Please try again.'
}
const DEAD = /AUTH_KEY_(UNREGISTERED|INVALID|DUPLICATED)|SESSION_(REVOKED|EXPIRED)|USER_DEACTIVATED/

// ---------------- login ----------------
const logins = new Map()     // id -> { hash, step, error, answer, client, at, waiters }
const makeClient = (session) => {
  const { TelegramClient, StringSession } = loadLib()
  const c = new TelegramClient(new StringSession(session), cfg.apiId, cfg.apiHash, { connectionRetries: 3, deviceModel: 'Zonara', appVersion: '1.0' })
  try { c.setLogLevel?.('none') } catch { /* only quieter logs */ }
  return c
}
const quit = (c) => Promise.resolve().then(() => (c?.destroy ? c.destroy() : c?.disconnect?.())).catch(() => {})
const setStep = (l, step, error = '') => { l.step = step; l.error = error; for (const w of l.waiters.splice(0)) w() }
const nextStep = (l) => new Promise((resolve) => { const t = setTimeout(resolve, 40_000); l.waiters.push(() => { clearTimeout(t); resolve() }) })
const ask = (l, step) => new Promise((resolve, reject) => { l.answer = resolve; l.cancel = reject; setStep(l, step, l.pendingError || ''); l.pendingError = '' })

function dropLogin(id) {
  const l = logins.get(id)
  if (!l) return
  logins.delete(id)
  l.cancel?.(new Error('CANCELLED'))
  if (l.step !== 'done') quit(l.client)
}
setInterval(() => { for (const [id, l] of logins) if (Date.now() - l.at > 10 * 60_000) dropLogin(id) }, 60_000).unref()

async function startLogin(phone, device) {
  for (const [id, l] of logins) if (l.device === device) dropLogin(id)   // a new try replaces the old one
  if (logins.size >= 100) return { error: 'busy', message: 'Too many people are logging in now. Try again in a few minutes.' }
  const id = crypto.randomBytes(8).toString('hex'), secret = crypto.randomBytes(32).toString('hex')
  const l = { hash: sha(secret), step: 'wait', error: '', at: Date.now(), waiters: [], device, client: makeClient('') }
  logins.set(id, l)
  const wait = nextStep(l)
  ;(async () => {
    try {
      await l.client.connect()
      const no = (code) => async () => { throw new Error(code) }
      await l.client.signInUser({ apiId: cfg.apiId, apiHash: cfg.apiHash }, {
        phoneNumber: phone,
        phoneCode: () => ask(l, 'code'),
        password: () => ask(l, 'password'),
        emailAddress: no('NEED_EMAIL'), emailVerification: no('NEED_EMAIL'), firstAndLastNames: no('NO_ACCOUNT'),
        // a wrong code or password is asked again; anything before the first code ends the login
        onError: async (e) => {
          l.lastError = e
          if (l.step !== 'wait' || !l.asked || /NEED_EMAIL|NO_ACCOUNT|CANCELLED|PHONE_CODE_EXPIRED|PHONE_NUMBER/.test(codeOf(e))) return true
          if (++l.wrong > 5) return true
          l.pendingError = explain(e)
          return false
        }
      })
      if (!logins.has(id)) return
      const me = await l.client.getMe()
      const name = [me.firstName, me.lastName].filter(Boolean).join(' ') || me.username || ''
      writeSecure(fileOf(id), { hash: l.hash, session: l.client.session.save(), name, username: me.username || '', created: Date.now(), ...(isAcc(device) ? { acc: device } : {}) })
      if (isAcc(device)) ownIdx?.set(device, id)
      live.set(id, { client: l.client, at: Date.now(), peers: new Map(), ready: Promise.resolve() })
      l.name = name
      setStep(l, 'done')
    } catch (e) {
      const why = explain(l.lastError || e)
      quit(l.client)
      if (logins.has(id)) setStep(l, 'failed', why)
    }
  })()
  await wait
  return { ...loginState(id, l), token: `${id}.${secret}` }
}
const loginState = (id, l) => {
  if (l.step === 'failed') { logins.delete(id); return { error: 'login', message: l.error } }
  const out = { ok: true, step: l.step, message: l.error, name: l.name || '' }
  if (l.step === 'done') logins.delete(id)
  return out
}
async function answerLogin(id, l, step, value) {
  if (l.step !== step || !l.answer) return { error: 'step', message: 'Start the login again.' }
  const wait = nextStep(l), give = l.answer
  l.answer = null; l.asked = true; l.wrong ||= 0; l.step = 'wait'
  give(value)
  await wait
  if (l.step === 'wait') return { error: 'slow', message: 'Telegram did not answer. Please try again.' }
  return loginState(id, l)
}

// ---------------- the logged-in accounts ----------------
const live = new Map()   // id -> { client, at, peers: chat id -> input peer, ready }
setInterval(() => { for (const [id, s] of live) if (!s.keep && Date.now() - s.at > 10 * 60_000) { live.delete(id); quit(s.client) } }, 60_000).unref()

/** Who is asking: the header x-tgu holds "<id>.<secret>". */
function findLogin(req) {
  const m = /^([a-f0-9]{16})\.([a-f0-9]{64})$/.exec(String(req.headers['x-tgu'] || ''))
  if (!m) return null
  const l = logins.get(m[1])
  if (l) return same(l.hash, sha(m[2])) ? { id: m[1], login: l } : null
  const u = readSecure(fileOf(m[1]), null)
  return u && same(u.hash, sha(m[2])) ? { id: m[1], user: u } : null
}
let ownIdx = null   // account -> id of its Telegram login (read from disk once)
function ownerIndex() {
  if (!ownIdx) {
    ownIdx = new Map()
    for (const f of fs.readdirSync(dir)) {
      const m = /^u-([a-f0-9]{16})\.json$/.exec(f), u = m && readSecure(path.join(dir, f), null)
      if (u?.acc) ownIdx.set(u.acc, m[1])
    }
  }
  return ownIdx
}
/** A new device logged in with this account and has no Telegram login yet: it gets the account's one. The old device's key ends. */
export function tguOf(acc) {
  const id = isAcc(acc) && ownerIndex().get(acc), u = id && readSecure(fileOf(id), null)
  if (!u || u.acc !== acc) return ''
  const secret = crypto.randomBytes(32).toString('hex')
  u.hash = sha(secret)
  writeSecure(fileOf(id), u)
  return `${id}.${secret}`
}
async function open(id, u) {
  let s = live.get(id)
  if (!s) {
    if (live.size >= 200) { const x = [...live].filter((y) => !y[1].keep).sort((a, b) => a[1].at - b[1].at)[0]; if (x) { live.delete(x[0]); quit(x[1].client) } }
    s = { client: makeClient(u.session), at: Date.now(), peers: new Map() }
    s.ready = s.client.connect()
    live.set(id, s)
  }
  s.at = Date.now()
  try { await s.ready } catch (e) { live.delete(id); quit(s.client); throw e }
  return s
}
function forget(id) {
  plus.stop(id, true)
  const s = live.get(id)
  live.delete(id)
  if (s) quit(s.client)
  fs.rmSync(fileOf(id), { force: true })
}

const at = (d) => (typeof d === 'number' ? d * 1000 : d instanceof Date ? +d : 0)
const personOf = (x) => x ? (x.title || [x.firstName, x.lastName].filter(Boolean).join(' ') || x.username || '') : ''
const LIMIT = 50_000_000
/** What the app draws for the file of a message (same shape as the bot chats, see telegram.js). */
function fileInfo(chat, m) {
  const id = `u:${chat}:${m.id}`, f = m.file || {}
  const base = { id, big: Number(f.size || 0) > LIMIT || undefined }
  if (m.sticker) return { k: 'sticker', id: /tgsticker|webm|video/.test(f.mimeType || '') ? `t:${chat}:${m.id}` : id }
  if (m.photo) return { k: 'photo', id }
  const dur = Math.round(Number(f.duration || 0)) || undefined
  if (m.video || m.videoNote || m.gif) return { k: 'video', ...base, th: `t:${chat}:${m.id}`, dur }
  if (m.voice || m.audio) return { k: 'audio', ...base, dur, name: m.audio && !m.voice ? f.title || f.name || '' : undefined }
  if (m.document) return { k: 'doc', ...base, name: f.name || 'File' }
}
const LABEL = { photo: '📷 Photo', video: '🎬 Video', audio: '🎵 Audio', sticker: '🖼 Sticker' }
function textOf(m, f) {
  const t = String(m.message || '')
  const label = f ? (f.k === 'doc' ? '📎 ' + f.name : LABEL[f.k]) : ''
  return [label, t].filter(Boolean).join(' ') || (m.action ? 'ℹ️ ' + String(m.action.className || '').replace(/^MessageAction/, '').replace(/([a-z])([A-Z])/g, '$1 $2') : m.media ? '📎' : '')
}
async function dialogs(s, limit, archive = false) {
  const list = await s.client.getDialogs({ limit, ...(archive ? { folder: 1 } : {}) })
  const out = []
  for (const d of list) {
    const id = String(d.id)
    s.peers.set(id, d.inputEntity || d.entity)
    const m = d.message || {}
    out.push({ id, title: d.title || d.name || personOf(d.entity) || id, type: d.isUser ? 'private' : d.isGroup ? 'group' : 'channel',
      last: textOf(m, m.id ? fileInfo(id, m) : null).slice(0, 80), at: at(d.date || m.date), unread: d.unreadCount || 0, pinned: !!d.pinned,
      ...(archive || d.folderId === 1 || d.archived ? { arch: 1 } : {}), ...(at(d.dialog?.notifySettings?.muteUntil) > Date.now() ? { mute: 1 } : {}) })
  }
  return out
}
async function peer(s, chat) {
  if (!/^-?\d{1,20}$/.test(chat)) return null
  if (!s.peers.has(chat)) await dialogs(s, 200)   // after a restart the chat list is read again first
  if (!s.peers.has(chat)) await dialogs(s, 1000)
  return s.peers.get(chat) || null
}
async function messages(s, chat, p, before) {
  const list = await s.client.getMessages(p, { limit: 50, ...(before > 0 ? { offsetId: before } : {}) })
  const by = new Map([...list].filter((m) => m?.id).map((m) => [m.id, m]))
  return [...list].reverse().filter((m) => m && m.id).map((m) => {
    const f = fileInfo(chat, m)
    const rx = (m.reactions?.results || []).filter((x) => x.reaction?.emoticon).slice(0, 6).map((x) => [x.reaction.emoticon, x.count, x.chosenOrder != null ? 1 : 0])
    const re = m.replyTo?.replyToMsgId && by.get(m.replyTo.replyToMsgId)
    return { m: m.id, o: m.out ? 1 : 0, n: personOf(m.sender), t: textOf(m, f), at: at(m.date), f, ...(rx.length ? { rx } : {}), ...(m.editDate && !m.editHide ? { ed: 1 } : {}), ...(m.replyTo?.replyToMsgId ? { r: { m: m.replyTo.replyToMsgId, t: re ? textOf(re, re.id ? fileInfo(chat, re) : null).slice(0, 90) : '' } } : {}) }
  }).filter((m) => m.t || m.f)
}
const THUMB = (m) => {
  const all = (m.media?.document || m.document)?.thumbs || []
  for (let i = all.length - 1; i >= 0; i--) if (/^(PhotoSize|PhotoSizeProgressive|PhotoCachedSize)$/.test(all[i]?.className)) return i
  return -1
}
// the last files: a video that is read in parts is loaded from Telegram once
const files = new Map()
async function loadFile(uid, s, ref) {
  if (/^[sy]:/.test(ref)) { const k = uid + '|' + ref; if (!files.has(k)) { const j = plus.file(uid, s, ref); files.set(k, j); while (files.size > 12) files.delete(files.keys().next().value); setTimeout(() => files.delete(k), 5 * 60_000).unref(); j.then((r) => { if (!r) files.delete(k) }, () => files.delete(k)) } return files.get(k) }
  const x = /^([ut]):(-?\d{1,20}):(\d{1,12})$/.exec(ref)
  if (!x) return null
  const key = uid + '|' + ref
  if (files.has(key)) return files.get(key)
  const job = (async () => {
    const p = await peer(s, x[2])
    const m = p && (await s.client.getMessages(p, { ids: [+x[3]] }))[0]
    if (!m) return null
    if (x[1] === 't') {
      const i = THUMB(m)
      const b = i >= 0 ? await s.client.downloadMedia(m, { thumb: i }) : null
      return b?.length ? { data: Buffer.from(b), mime: 'image/jpeg' } : null
    }
    if (Number(m.file?.size || 0) > LIMIT) return null
    const b = await s.client.downloadMedia(m, {})
    return b?.length ? { data: Buffer.from(b), mime: m.photo ? 'image/jpeg' : m.file?.mimeType || 'application/octet-stream' } : null
  })()
  files.set(key, job)
  // at most 12 files stay in memory, for 5 minutes
  while (files.size > 12) files.delete(files.keys().next().value)
  setTimeout(() => files.delete(key), 5 * 60_000).unref()
  job.then((r) => { if (!r) files.delete(key) }, () => files.delete(key))
  return job
}

/** App routes /api/tgu/... `can` = Telegram is in this phone's package. sendFile answers with bytes (parts allowed). */
export async function tgUserApp(req, res, url, body, { send, sendFile, can, limited, acc = '', mine = () => false }) {
  const p = url.pathname.slice('/api/tgu/'.length)
  // the login belongs to the Zanebot account it was made with: a device that was logged out of that account cannot open it
  const whoIs = (r) => {
    const w = findLogin(r)
    if (!w) return null
    const owner = w.user ? w.user.acc : isAcc(w.login?.device) ? w.login.device : ''
    if (owner) return owner === acc || (!acc && (p === 'file' || p === 'photo') && mine(owner)) ? w : null
    if (w.user && acc) { w.user.acc = acc; writeSecure(fileOf(w.id), w.user); ownIdx?.set(acc, w.id) }   // made before this was kept
    return w
  }
  const bad = (code, error, message) => send(res, code, { error, message })
  if (p === 'status') {
    const w = whoIs(req)
    return send(res, 200, { ok: true, ready: ready(), linked: !!w?.user, step: w?.login?.step || '', name: w?.user?.name || '' })
  }
  if (!['file', 'photo'].includes(p) && req.method !== 'POST') return bad(405, 'method', '')
  // logging out always works, also when the package has ended
  if (p === 'logout') {
    const w = whoIs(req)
    if (w?.login) dropLogin(w.id)
    if (w?.user) {
      try {
        const s = await open(w.id, w.user)
        await s.client.invoke(new (loadLib().Api.auth.LogOut)())
      } catch { /* already logged out on Telegram's side */ }
      forget(w.id)
    }
    return send(res, 200, { ok: true })
  }
  if (!can) return bad(403, 'need_pro', 'Telegram is not in your package. Buy a package that has it.')
  if (!ready()) return bad(503, 'not_ready', 'This is not ready yet. Please try again later.')
  if (p === 'start') {
    const phone = '+' + String(body.phone || '').replace(/\D/g, '')
    const device = String(body.device || '').slice(0, 80)
    if (!/^\+\d{8,15}$/.test(phone)) return bad(400, 'bad_phone', TEXT.PHONE_NUMBER_INVALID)
    if (device.length < 8) return bad(400, 'no_device', 'Device missing.')
    if (limited('tgu:' + device) || limited('tgu:' + phone)) return bad(429, 'too_many', 'Too many tries. Wait a few minutes and try again.')
    const out = await startLogin(phone, device)
    if (!out.error && out.step === 'wait') { dropLogin(out.token.split('.')[0]); return bad(502, 'slow', 'Telegram did not answer. Please try again.') }
    return send(res, out.error ? 400 : 200, out)
  }
  const w = whoIs(req)
  if (!w) return bad(401, 'bad_token', 'Log in to Telegram again.')
  if (p === 'code' || p === 'password') {
    if (!w.login) return bad(400, 'step', 'Start the login again.')
    const v = p === 'code' ? String(body.code || '').replace(/\D/g, '').slice(0, 10) : String(body.password || '').slice(0, 256)
    if (!v) return bad(400, 'empty', p === 'code' ? 'Enter the code.' : 'Enter the password.')
    const out = await answerLogin(w.id, w.login, p, v)
    return send(res, out.error ? 400 : 200, out)
  }
  if (!w.user) return bad(400, 'step', 'Finish the login first.')
  try {
    const s = await open(w.id, w.user)
    const more = await plus.app(p, body, { id: w.id, u: w.user, s, reply: (x) => { send(res, 200, x); return true }, bad: (...a) => { bad(...a); return true } })
    if (more) return
    if (p === 'chats') return send(res, 200, { ok: true, chats: await dialogs(s, Math.max(20, Math.min(1000, Math.floor(+body.limit || 100))), body.archive === true) })
    if (p === 'file') {
      const f = await loadFile(w.id, s, String(body.f || ''))
      return f ? sendFile(f) : bad(404, 'not_found', 'This file is not available.')
    }
    const chat = String(body.chat || ''), to = await peer(s, chat)
    if (!to) return bad(404, 'not_found', 'This chat was not found.')
    if (p === 'photo') {
      const b = await s.client.downloadProfilePhoto(to, { isBig: false })
      return b?.length ? sendFile({ data: Buffer.from(b), mime: 'image/jpeg' }) : bad(404, 'not_found', '')
    }
    if (p === 'chat') {
      const msgs = await messages(s, chat, to, Math.floor(+body.before || 0))
      const ghost = plus.flag(w.id, 'ghost')
      if (!body.before && body.read && !ghost) s.client.markAsRead(to).catch(() => {})
      const gone = msgs.length ? plus.goneIn(w.id, chat, msgs[0].m, body.before ? msgs.at(-1).m : 0) : []
      const all = gone.length ? [...msgs, ...gone.filter((x) => !msgs.some((y) => y.m === x.m))].sort((a, b) => a.m - b.m) : msgs
      return send(res, 200, { ok: true, msgs: all, more: msgs.length >= 40, ghost })
    }
    if (p === 'send') {
      const text = String(body.text || '').trim().slice(0, 4096)
      const data = body.data ? Buffer.from(String(body.data), 'base64') : null
      if (!text && !data) return bad(400, 'empty', 'Write a message first.')
      if (data) {
        const tmp = path.join(os.tmpdir(), `tgu-${crypto.randomBytes(6).toString('hex')}.jpg`)
        try { fs.writeFileSync(tmp, data, { mode: 0o600 }); await s.client.sendFile(to, { file: tmp, caption: text.slice(0, 1024) }) } finally { fs.rmSync(tmp, { force: true }) }
      } else await s.client.sendMessage(to, { message: text, parseMode: false })
      return send(res, 200, { ok: true, msgs: await messages(s, chat, to, 0) })
    }
    return bad(404, 'not_found', '')
  } catch (e) {
    if (DEAD.test(codeOf(e))) { forget(w.id); return bad(401, 'bad_token', 'You were logged out of Telegram. Log in again.') }
    console.log(`[tgu] ${p}: ${e?.name || 'Error'}`)
    return bad(502, 'telegram', explain(e))
  }
}
