import makeWASocket, {
  useMultiFileAuthState,
  DisconnectReason,
  fetchLatestBaileysVersion,
  Browsers,
  jidNormalizedUser,
  downloadMediaMessage,
  downloadContentFromMessage
} from '@whiskeysockets/baileys'
import pino from 'pino'
import path from 'path'
import fs from 'fs'
import config from './config.js'
import { QUIZ, TRUTHS, DARES, WEATHER_CODES, CMD_GROUP, AUTO_KEYS } from './data.js'

const logger = pino({ level: 'silent' })

// Heavy packages – install nathi unath bot eka crash wenne naha
const tryImport = async (name) => { try { return await import(name) } catch { return null } }
const stickerLib = await tryImport('wa-sticker-formatter')
const sharpLib = await tryImport('sharp')
const ytsLib = await tryImport('yt-search')
const ytdlLib = await tryImport('@distube/ytdl-core')
const Sticker = stickerLib?.Sticker || stickerLib?.default?.Sticker
const StickerTypes = stickerLib?.StickerTypes || stickerLib?.default?.StickerTypes
const sharp = sharpLib?.default
const yts = ytsLib?.default
const ytdl = ytdlLib?.default

export const SESSIONS_DIR = process.env.SESSIONS_DIR || './sessions'

const num = (jid = '') => jid.split('@')[0].split(':')[0]
const EMOJIS = ['❤️', '🔥', '😂', '👍', '😍', '💯', '😎', '🥰']
const pick = (a) => a[Math.floor(Math.random() * a.length)]
const onOff = (v) => (v ? '✅ ON' : '❌ OFF')

const NUM_EMOJI = ['1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣']
const WIN_LINES = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]
const renderTTT = (b) => {
  const s = b.map((v, i) => v || NUM_EMOJI[i])
  return `${s[0]}${s[1]}${s[2]}\n${s[3]}${s[4]}${s[5]}\n${s[6]}${s[7]}${s[8]}`
}

const getJSON = async (url) => (await fetch(url)).json()
const getBuffer = async (url, opts) => {
  const r = await fetch(url, opts)
  if (!r.ok) throw new Error('HTTP ' + r.status)
  return Buffer.from(await r.arrayBuffer())
}

function unwrap(message = {}) {
  let msg = message
  for (let i = 0; i < 3; i++) {
    const next = msg.ephemeralMessage?.message ||
      msg.documentWithCaptionMessage?.message
    if (!next) break
    msg = next
  }
  return msg
}


function getText(m) {
  const inner = unwrap(m.message)
  return (
    inner.conversation ||
    inner.extendedTextMessage?.text ||
    inner.imageMessage?.caption ||
    inner.videoMessage?.caption ||
    ''
  )
}

function uptimeOf(startTime) {
  let s = Math.floor((Date.now() - startTime) / 1000)
  const d = Math.floor(s / 86400); s %= 86400
  const h = Math.floor(s / 3600); s %= 3600
  const mi = Math.floor(s / 60); s %= 60
  return `${d ? d + 'd ' : ''}${h}h ${mi}m ${s}s`
}

async function mediaToContent(sock, msgObj, extraCaption = '') {
  const inner = unwrap(msgObj.message)
  const type = Object.keys(inner).find((k) =>
    ['imageMessage', 'videoMessage', 'audioMessage', 'stickerMessage', 'documentMessage'].includes(k))
  if (!type) {
    const text = inner.conversation || inner.extendedTextMessage?.text
    return text ? { text: text + extraCaption } : null
  }
  const buffer = await downloadMediaMessage({ ...msgObj, message: inner }, 'buffer', {}, {
    logger, reuploadRequest: sock.updateMediaMessage
  })
  const media = inner[type]
  const caption = (media.caption || '') + extraCaption
  switch (type) {
    case 'imageMessage': return { image: buffer, caption }
    case 'videoMessage': return { video: buffer, caption }
    case 'audioMessage': return { audio: buffer, mimetype: media.mimetype || 'audio/mp4', ptt: !!media.ptt }
    case 'stickerMessage': return { sticker: buffer }
    default: return { document: buffer, mimetype: media.mimetype, fileName: media.fileName || 'file' }
  }
}

// Quote karapu message eka download karanna puluwan widihata hadanawa
function quotedMsg(m) {
  const ctx = unwrap(m.message).extendedTextMessage?.contextInfo
  if (!ctx?.quotedMessage) return null
  return {
    ctx,
    msg: {
      key: { remoteJid: ctx.remoteJid || m.key.remoteJid, id: ctx.stanzaId, participant: ctx.participant },
      message: ctx.quotedMessage
    }
  }
}

// View once photo / video / voice eka quote eken eliyata ganna
function viewOnceOf(message = {}, any = false) {
  let msg = unwrap(message)
  let wrapped = false
  for (let i = 0; i < 3; i++) {
    const next = msg.viewOnceMessage?.message || msg.viewOnceMessageV2?.message ||
      msg.viewOnceMessageV2Extension?.message
    if (!next) break
    msg = unwrap(next)
    wrapped = true
  }
  const type = ['imageMessage', 'videoMessage', 'audioMessage'].find((k) => msg[k])
  if (!type) return null
  if (!any && !wrapped && !msg[type].viewOnce) return null   // normal photo, not view once
  return { [type]: { ...msg[type], viewOnce: false } }
}

// Media key eken kelinma download karanawa (downloadMediaMessage fail unoth)
async function directViewOnce(vo) {
  const type = Object.keys(vo)[0]
  const media = vo[type]
  const kind = type.replace('Message', '')
  const stream = await downloadContentFromMessage(media, kind)
  const chunks = []
  for await (const c of stream) chunks.push(c)
  const buffer = Buffer.concat(chunks)
  if (!buffer.length) throw new Error('empty media')
  if (type === 'imageMessage') return { image: buffer, caption: media.caption || '' }
  if (type === 'videoMessage') return { video: buffer, caption: media.caption || '' }
  return { audio: buffer, mimetype: media.mimetype || 'audio/mp4', ptt: !!media.ptt }
}

const streamToBuffer = (stream) => new Promise((res, rej) => {
  const chunks = []
  stream.on('data', (c) => chunks.push(c))
  stream.on('end', () => res(Buffer.concat(chunks)))
  stream.on('error', rej)
})

// ======================================================================
// Ekka user kenekta (number ekakata) ekka bot session ekak
// ======================================================================
export function createBot(id, hooks = {}) {
  const dir = path.join(SESSIONS_DIR, id)
  fs.mkdirSync(dir, { recursive: true })

// ---------------- Settings ----------------
const SETTINGS_FILE = path.join(dir, 'settings.json')
const defaults = {
  mode: config.DEFAULT_MODE,
  autoread: false,       // messages auto blue tick
  autostatus: false,     // status auto view
  statusreact: false,    // status walata auto react
  autosavestatus: false, // hama status ekakma owner DM ekata save wenawa
  statussend: true,      // kenek oyage status ekata "send" kiwwama auto ewanawa
  autotyping: false,
  autorecording: false,
  autoreact: false,
  anticall: false,       // calls auto reject
  alwaysonline: false,
  autobio: false,        // bio eka uptime ekka auto update
  antiviewonce: false,   // hama view once ekakma owner chat ekata save wenawa
  antidelete: false,     // "delete for everyone" karapu messages owner chat ekata yawanawa
  welcome: [],
  antilink: [],
  antibadword: [],
  antispam: [],
  warns: {},             // { groupJid: { number: count } }
  off: [],               // command groups turned off from the app
  applock: {},           // auto features the app turned off (WhatsApp can't turn them back on)
  busy: false,           // busy mode: auto reply to private chats
  busyText: '',
  busyForward: true,     // busy mode: copy unanswered messages to your own chat
  replies: [],           // [{ k: 'hi', r: 'Hello! ...' }] word → answer (set in the app)
  schedules: []          // [{ id, to, text, at }] messages sent at a time
}
let settings = { ...defaults }
try {
  settings = { ...defaults, ...JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8')) }
} catch {}
const save = () => fs.writeFileSync(SETTINGS_FILE, JSON.stringify(settings, null, 2))



// Scheduled messages: checked every 20 seconds
const schedTimer = setInterval(async () => {
  const sock = session.sock
  if (!sock || session.status !== 'connected' || !settings.schedules?.length) return
  const now = Date.now()
  const due = settings.schedules.filter((x) => x.at <= now)
  if (!due.length) return
  settings.schedules = settings.schedules.filter((x) => x.at > now)
  save()
  for (const x of due) {
    if (now - x.at > 6 * 60 * 60_000) continue   // more than 6 hours late (bot was off): skip
    await sock.sendMessage(`${x.to}@s.whatsapp.net`, { text: x.text }).catch((e) => console.log(`[${id}] schedule failed: ${e.message}`))
  }
}, 20_000)

// Busy mode / auto replies: one reply per person per word, not more often than this
const replied = new Map()
const recently = (k, ms) => { const t = replied.get(k); if (t && Date.now() - t < ms) return true; replied.set(k, Date.now()); if (replied.size > 2000) replied.clear(); return false }
const escRe = (t) => t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
function findReply(text) {
  const t = String(text || '').toLowerCase().trim()
  if (!t) return null
  for (const x of settings.replies || []) {
    const k = x.k.toLowerCase()
    if (t === k || new RegExp('(^|[^\\p{L}\\p{N}])' + escRe(k) + '($|[^\\p{L}\\p{N}])', 'u').test(t)) return x.r
  }
  return null
}

// Games & antispam state
const tttGames = new Map()
const quizGames = new Map()
const spamTrack = new Map()
  const startTime = Date.now()
  const uptime = () => uptimeOf(startTime)
  let stopped = false
  let pairTimer = null

  const session = {
    id, status: 'starting', code: null, sock: null, settings, uptime,
    set: async (key, value) => {
      if (AUTO_KEYS.includes(key)) {
        settings[key] = value
        settings.applock[key] = !value
      } else {
        settings.off = settings.off.filter((g) => g !== key)
        if (!value) settings.off.push(key)
      }
      save()
      const sock = session.sock
      if (!sock) return
      if (key === 'alwaysonline') await sock.sendPresenceUpdate(value ? 'available' : 'unavailable').catch(() => {})
      if (key === 'autobio' && value) await updateBio(sock)
    },
    tools: () => ({ busy: !!settings.busy, busyText: settings.busyText || '', busyForward: settings.busyForward !== false, replies: settings.replies || [], schedules: settings.schedules || [] }),
    setTools: (t = {}) => {
      if (typeof t.busy === 'boolean') settings.busy = t.busy
      if (typeof t.busyForward === 'boolean') settings.busyForward = t.busyForward
      if (typeof t.busyText === 'string') settings.busyText = t.busyText.slice(0, 1000)
      if (Array.isArray(t.replies)) {
        settings.replies = t.replies.slice(0, 50)
          .map((x) => ({ k: String(x.k || '').trim().slice(0, 60), r: String(x.r || '').slice(0, 1000) }))
          .filter((x) => x.k && x.r)
      }
      save()
      return session.tools()
    },
    addSchedule: (to, text, at) => {
      settings.schedules = (settings.schedules || []).slice(-49)
      settings.schedules.push({ id: Date.now().toString(36) + Math.random().toString(36).slice(2, 6), to, text: String(text).slice(0, 2000), at })
      save()
      return session.tools()
    },
    delSchedule: (sid) => {
      settings.schedules = (settings.schedules || []).filter((x) => x.id !== sid)
      save()
      return session.tools()
    },
    stop: () => {
      stopped = true
      clearInterval(schedTimer)
      clearInterval(onlineTimer); clearInterval(bioTimer); clearTimeout(pairTimer)
      try { session.sock?.end(undefined) } catch {}
    },
    logout: async () => {
      stopped = true
      clearInterval(schedTimer)
      clearInterval(onlineTimer); clearInterval(bioTimer); clearTimeout(pairTimer)
      try { await session.sock?.logout() } catch {}
      fs.rmSync(dir, { recursive: true, force: true })
      setStatus('logged_out')
    }
  }
  const setStatus = (s) => { session.status = s; hooks.onStatus?.(s, session) }

// ---------------- Bot start ----------------
let onlineTimer, bioTimer
const updateBio = (sock) => sock.updateProfileStatus(
  `🤖 ${config.BOT_NAME} | ⏱ ${uptime()} | 👑 ${config.FOUNDER.name}`
).catch(() => {})

async function startBot() {
  if (stopped) return
  const { state, saveCreds } = await useMultiFileAuthState(dir)
  const { version } = await fetchLatestBaileysVersion().catch(() => ({ version: undefined }))

  const sock = makeWASocket({
    version,
    auth: state,
    logger,
    browser: Browsers.ubuntu('Chrome'),
    markOnlineOnConnect: false
  })

  session.sock = sock
  let askCode = null

  // Pairing code eka app ekata yawanawa. Minithu 3k athuladi link karanna one.
  if (!sock.authState.creds.registered && !session.code) {
    setStatus('pairing')
    // WhatsApp socket eka ready unama (qr event eka awama) witharai code eka illanne
    let asking = false, tries = 0
    askCode = async () => {
      if (asking || stopped || session.code || sock.authState.creds.registered) return
      asking = true
      try {
        const code = await sock.requestPairingCode(id)
        session.code = code?.match(/.{1,4}/g)?.join('-') || code
        console.log(`[${id}] pairing code ready`)
        hooks.onCode?.(session.code, session)
      } catch (e) {
        hooks.onError?.(e, session)
        if (++tries < 3) setTimeout(() => { asking = false; askCode() }, 3000)
        return
      }
      asking = false
    }
    setTimeout(() => askCode(), 8000)   // qr event eka awe nathnam
    pairTimer = setTimeout(() => {
      if (session.status === 'connected') return
      session.stop()
      fs.rmSync(dir, { recursive: true, force: true })
      setStatus('expired')
    }, 3 * 60_000)
  }

  sock.ev.on('creds.update', saveCreds)

  // the phone can send the view-once photo later as an update of the same message
  sock.ev.on('messages.update', (updates) => {
    for (const { key, update } of updates) {
      // deleted for everyone (some WhatsApp versions send it like this)
      if (settings.antidelete && update && update.message === null && key?.id && !key.fromMe) onDeleted(sock, key.id).catch(() => {})
      const vo = update?.message && !key.fromMe && viewOnceOf(update.message)
      if (vo) grabViewOnce(sock, { key, message: update.message }, vo).catch(() => {})
    }
  })

  sock.ev.on('connection.update', async ({ connection, lastDisconnect, qr }) => {
    if (qr && askCode) askCode()
    if (connection === 'close') {
      clearInterval(onlineTimer)
      clearInterval(bioTimer)
      if (stopped) return
      const code = lastDisconnect?.error?.output?.statusCode
      console.log(`[${id}] connection closed (${code || lastDisconnect?.error?.message || 'unknown'})`)
      if (code === DisconnectReason.loggedOut) {
        // User WhatsApp eken unlink kala
        stopped = true
        clearTimeout(pairTimer)
        fs.rmSync(dir, { recursive: true, force: true })
        return setStatus('logged_out')
      }
      if (session.status === 'connected') setStatus('reconnecting')
      setTimeout(startBot, 3000)
    } else if (connection === 'open') {
      clearTimeout(pairTimer)
      const firstTime = session.status === 'pairing'
      session.code = null
      setStatus('connected')
      onlineTimer = setInterval(() => {
        if (settings.alwaysonline) sock.sendPresenceUpdate('available').catch(() => {})
      }, 30_000)
      // WhatsApp limit nisa bio eka minithu 5ta sarayak witharai update wenne
      bioTimer = setInterval(() => { if (settings.autobio) updateBio(sock) }, 5 * 60_000)
      if (settings.autobio) updateBio(sock)
      if (firstTime) {
        await sock.sendMessage(jidNormalizedUser(sock.user.id), {
          text: `✅ *${config.BOT_NAME} connected!*\n\n` +
            `Your bot is now active on this WhatsApp 🎉\n\n` +
            `Prefix: *${config.PREFIX}*\nType *${config.PREFIX}menu* to see all commands.\n\n` +
            `Thank you for using our service! 💚\n` +
            `👑 Made by ${config.FOUNDER.name}`
        }).catch(() => {})
      }
    }
  })

  // Anti call
  sock.ev.on('call', async (calls) => {
    if (!settings.anticall) return
    for (const c of calls) {
      if (c.status !== 'offer') continue
      await sock.rejectCall(c.id, c.from).catch(() => {})
      await sock.sendMessage(c.from, { text: '📵 Calls auto reject wenawa. Message ekak dapan.' }).catch(() => {})
    }
  })

  // Welcome / goodbye
  sock.ev.on('group-participants.update', async ({ id, participants, action }) => {
    if (settings.off.includes('group') || !settings.welcome.includes(id)) return
    for (const p of participants) {
      const jid = typeof p === 'string' ? p : (p.phoneNumber || p.id)
      const text = action === 'add' ? `👋 Welcome @${num(jid)}!` : action === 'remove' ? `👋 Bye @${num(jid)}!` : null
      if (text) await sock.sendMessage(id, { text, mentions: [jid] }).catch(() => {})
    }
  })

  sock.ev.on('messages.upsert', async ({ messages, type }) => {
    if (type !== 'notify') {
      // view once synced from the phone (for example after it was opened there): keep a copy
      for (const m of messages) {
        const vo = m.message && !m.key.fromMe && viewOnceOf(m.message)
        if (vo) grabViewOnce(sock, m, vo).catch(() => {})
      }
      return
    }
    for (const m of messages) {
      try {
        await handle(sock, m)
      } catch (e) {
        console.log('Error:', e.message)
      }
    }
  })
}

// ---------------- View once cache ----------------
// View once copies are kept on disk (bot's own folder), so .vv works later and after a restart.
// Nothing is sent anywhere until the owner asks with .vv / .vv2 (or turns on Auto save).
const voDir = path.join(dir, 'viewonce')
fs.mkdirSync(voDir, { recursive: true })
const voSafe = (mid) => String(mid || '').replace(/[^A-Za-z0-9_-]/g, '')
const voCache = {
  has: (mid) => fs.existsSync(path.join(voDir, voSafe(mid) + '.json')),
  get: (mid) => {
    try {
      const meta = JSON.parse(fs.readFileSync(path.join(voDir, voSafe(mid) + '.json'), 'utf8'))
      const buf = fs.readFileSync(path.join(voDir, voSafe(mid) + '.bin'))
      const c = meta.kind === 'image' ? { image: buf, caption: meta.caption || '' }
        : meta.kind === 'video' ? { video: buf, caption: meta.caption || '' }
        : { audio: buf, mimetype: meta.mimetype || 'audio/mp4', ptt: !!meta.ptt }
      return { content: c }
    } catch { return null }
  },
  set: (mid, content) => {
    try {
      const kind = content.image ? 'image' : content.video ? 'video' : 'audio'
      const buf = content.image || content.video || content.audio
      fs.writeFileSync(path.join(voDir, voSafe(mid) + '.bin'), buf)
      fs.writeFileSync(path.join(voDir, voSafe(mid) + '.json'), JSON.stringify({ kind, caption: content.caption || '', mimetype: content.mimetype || '', ptt: !!content.ptt, at: Date.now() }))
      // keep the newest 100, and nothing older than 7 days
      const files = fs.readdirSync(voDir).filter((f) => f.endsWith('.json'))
        .map((f) => ({ f, t: fs.statSync(path.join(voDir, f)).mtimeMs })).sort((a, b) => b.t - a.t)
      files.forEach((x, i) => {
        if (i >= 100 || Date.now() - x.t > 7 * 86400_000) {
          fs.rmSync(path.join(voDir, x.f), { force: true })
          fs.rmSync(path.join(voDir, x.f.replace('.json', '.bin')), { force: true })
        }
      })
    } catch (e) { console.log(`[${id}] view once not stored: ${e.message}`) }
  }
}
async function grabViewOnce(sock, m, vo) {
  if (voCache.has(m.key.id)) return
  // view once eka open karana kalin ikmanin download karanna one – fail unoth 4 parak try karanawa
  let content = null
  for (let i = 0; i < 4 && !content; i++) {
    try { content = await mediaToContent(sock, { ...m, message: vo }) } catch {}
    if (!content) { try { content = await directViewOnce(vo) } catch (e) { if (i === 3) console.log(`[${id}] view once not saved: ${e.message}`) } }
    if (!content) await new Promise((r) => setTimeout(r, 1500))
  }
  if (!content) return
  voCache.set(m.key.id, content)
  console.log(`[${id}] view once saved (${Object.keys(content)[0]})`)
  if (settings.antiviewonce) {
    const who = num(m.key.participantAlt || m.key.participant || m.key.remoteJidAlt || m.key.remoteJid)
    const c = { ...content }
    if (c.image || c.video) c.caption = (c.caption ? c.caption + '\n\n' : '') + `👁️ View once from +${who}`
    await sock.sendMessage(jidNormalizedUser(sock.user.id), c).catch(() => {})
  }
}

// ---------------- Anti delete ----------------
// Recent messages are kept in memory (with their media keys) so a deleted one can still be shown.
const recent = new Map()   // message id -> { m, at }
const deletedDone = new Set()
function keepForDelete(m) {
  recent.set(m.key.id, { m, at: Date.now() })
  if (recent.size > 400) {
    const cut = Date.now() - 12 * 60 * 60_000
    for (const [k, v] of recent) { if (v.at < cut || recent.size > 400) recent.delete(k); else break }
  }
}
async function onDeleted(sock, mid) {
  if (deletedDone.has(mid)) return
  const hit = recent.get(mid)
  if (!hit) return
  deletedDone.add(mid); if (deletedDone.size > 500) deletedDone.clear()
  recent.delete(mid)
  const m = hit.m
  const me = jidNormalizedUser(sock.user.id)
  const chat = m.key.remoteJid
  const isGroup = chat.endsWith('@g.us')
  const who = '+' + num(m.key.participantAlt || m.key.participant || m.key.remoteJidAlt || chat) + (m.pushName ? ` (${m.pushName})` : '')
  let where = ''
  if (isGroup) { const g = await sock.groupMetadata(chat).catch(() => null); where = `\nGroup: ${g?.subject || 'a group'}` }
  const sent = new Date(hit.at).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Colombo' })
  const head = `🗑️ *Deleted message*\nFrom: ${who}${where}\nSent at: ${sent}`
  console.log(`[${id}] deleted message caught from ${who}`)
  const text = getText(m)
  const inner = unwrap(m.message)
  const hasMedia = ['imageMessage', 'videoMessage', 'audioMessage', 'stickerMessage', 'documentMessage'].some((k) => inner[k])
  if (!hasMedia) {
    if (text) await sock.sendMessage(me, { text: `${head}\n\n${text}` }).catch(() => {})
    return
  }
  let content = null
  try { content = await mediaToContent(sock, m) } catch (e) { console.log(`[${id}] deleted media not saved: ${e.message}`) }
  if (!content) { await sock.sendMessage(me, { text: `${head}\n\n(A photo / video / voice that could not be downloaded)` }).catch(() => {}); return }
  if (content.image || content.video || content.document) {
    content.caption = head + (content.caption ? `\n\n${content.caption}` : '')
    await sock.sendMessage(me, content).catch(() => {})
  } else {
    await sock.sendMessage(me, { text: head }).catch(() => {})
    await sock.sendMessage(me, content).catch(() => {})
  }
}

// ---------------- Message handler ----------------
async function handle(sock, m) {
  if (!m.message) return
  // ===== Anti delete =====
  const proto = unwrap(m.message).protocolMessage
  if (proto && (proto.type === 0 || proto.type === 'REVOKE') && proto.key?.id) {
    if (settings.antidelete) await onDeleted(sock, proto.key.id)
    return
  }
  if (settings.antidelete && !m.key.fromMe && m.key.remoteJid !== 'status@broadcast' &&
      !m.key.remoteJid.endsWith('@newsletter') && !proto) keepForDelete(m)
  // View once ekak awa gaman copy ekak thiyaganawa (WhatsApp eka photo eka me device ekata ewuwoth)
  const voNow = viewOnceOf(m.message)
  if (voNow && !m.key.fromMe) grabViewOnce(sock, m, voNow)
  const from = m.key.remoteJid
  const myJid = jidNormalizedUser(sock.user.id)

  // ===== Status updates =====
  if (from === 'status@broadcast') {
    if (m.key.fromMe || m.message.protocolMessage) return
    const poster = m.key.participantAlt || m.key.participant
    if (settings.autostatus) await sock.readMessages([m.key]).catch(() => {})
    if (settings.statusreact) {
      await sock.sendMessage(from, { react: { text: '💚', key: m.key } },
        { statusJidList: [poster, myJid] }).catch(() => {})
    }
    if (settings.autosavestatus) {
      const content = await mediaToContent(sock, m, `\n\n📥 Status from @${num(poster)}`).catch(() => null)
      if (content) {
        if (content.caption !== undefined || content.text !== undefined) content.mentions = [poster]
        await sock.sendMessage(myJid, content).catch(() => {})
      }
    }
    return
  }


  if (unwrap(m.message).protocolMessage) return

  const isGroup = from.endsWith('@g.us')
  const sender = m.key.fromMe ? myJid
    : isGroup ? (m.key.participantAlt || m.key.participant) : (m.key.remoteJidAlt || from)
  const senderIds = (m.key.fromMe
    ? [myJid, sock.user.lid]
    : [m.key.participant, m.key.participantAlt, m.key.remoteJidAlt, isGroup ? null : from]
  ).filter(Boolean).map(num)
  const isOwner = m.key.fromMe || senderIds.includes(id)
  const body = getText(m)
  const quoted = quotedMsg(m)

  // ===== Status reply eken save / send =====
  if (quoted?.ctx.remoteJid === 'status@broadcast' && !settings.off.includes('status')) {
    const word = body.trim().toLowerCase().replace(config.PREFIX, '')
    if (config.STATUS_SEND_WORDS.includes(word)) {
      const quotedFromMe = senderIds.length && quoted.ctx.participant &&
        [num(quoted.ctx.participant)].some((p) => p === num(myJid) || p === num(sock.user.lid || ''))
      // 1) Owner kenekge status ekakata "save" kiwwoth → owner DM ekata
      if (m.key.fromMe) {
        const content = await mediaToContent(sock, quoted.msg, '\n\n📥 Saved status').catch(() => null)
        if (content) await sock.sendMessage(myJid, content)
        return
      }
      // 2) Kenek oyage status ekata "send" kiwwoth → eyata ewanawa
      if (settings.statussend && quotedFromMe) {
        const content = await mediaToContent(sock, quoted.msg).catch(() => null)
        if (content) await sock.sendMessage(from, content, { quoted: m })
        return
      }
    }
  }


  // ===== Auto replies (words set in the app) and busy mode – private chats only =====
  if (!isGroup && !m.key.fromMe && body && !body.startsWith(config.PREFIX) && !from.endsWith('@newsletter')) {
    const ans = findReply(body)
    if (ans && !recently(from + '|' + body.toLowerCase().trim(), 60_000)) {
      await sock.sendMessage(from, { text: ans }, { quoted: m }).catch(() => {})
    } else if (!ans && settings.busy) {
      if (settings.busyText && !recently(from + '|busy', 30 * 60_000)) {
        await sock.sendMessage(from, { text: settings.busyText }).catch(() => {})
      }
      // copy the message to your own chat, so nothing is missed while you are busy
      if (settings.busyForward !== false) {
        const who = '+' + num(m.key.remoteJidAlt || from) + (m.pushName ? ` (${m.pushName})` : '')
        await sock.sendMessage(myJid, { text: `📩 *Message while you were busy*\nFrom: ${who}\n\n${body}` }).catch(() => {})
      }
    }
  } else if (!isGroup && !m.key.fromMe && !body && settings.busy && settings.busyForward !== false &&
      !from.endsWith('@newsletter') && !unwrap(m.message).reactionMessage) {
    // photo / voice / sticker while busy: forward it as it is
    const who = '+' + num(m.key.remoteJidAlt || from) + (m.pushName ? ` (${m.pushName})` : '')
    await sock.sendMessage(myJid, { text: `📩 *Message while you were busy*\nFrom: ${who}` }).catch(() => {})
    await sock.sendMessage(myJid, { forward: m }).catch(() => {})
    if (settings.busyText && !recently(from + '|busy', 30 * 60_000)) await sock.sendMessage(from, { text: settings.busyText }).catch(() => {})
  }

  if (settings.autoread && !m.key.fromMe) await sock.readMessages([m.key]).catch(() => {})
  if (settings.autoreact && !m.key.fromMe) {
    await sock.sendMessage(from, { react: { text: pick(EMOJIS), key: m.key } }).catch(() => {})
  }

  // Group info
  let meta, isAdmin = false, botAdmin = false
  if (isGroup) {
    meta = await sock.groupMetadata(from).catch(() => null)
    if (meta) {
      const adminIds = meta.participants.filter((p) => p.admin)
        .flatMap((p) => [p.id, p.phoneNumber, p.lid].filter(Boolean).map(num))
      isAdmin = senderIds.some((s) => adminIds.includes(s))
      botAdmin = [sock.user.id, sock.user.lid].filter(Boolean).map(num).some((b) => adminIds.includes(b))
    }
  }

  // Antilink
  if (isGroup && !settings.off.includes('group') && settings.antilink.includes(from) && !isAdmin && !isOwner &&
      /chat\.whatsapp\.com\//i.test(body)) {
    if (botAdmin) {
      await sock.sendMessage(from, { delete: m.key })
      await sock.sendMessage(from, { text: `🚫 @${num(sender)} group links allow naha!`, mentions: [sender] })
    }
    return
  }

  const reply = (text, extra = {}) => sock.sendMessage(from, { text, ...extra }, { quoted: m })
  const react = (e) => sock.sendMessage(from, { react: { text: e, key: m.key } }).catch(() => {})

  // Warn system (3 warns → kick)
  const addWarn = async (who, reason) => {
    const g = (settings.warns[from] ||= {})
    const n = num(who)
    g[n] = (g[n] || 0) + 1
    if (g[n] >= config.MAX_WARNS) {
      delete g[n]
      save()
      if (!botAdmin) return sock.sendMessage(from, { text: `⚠️ @${n} max warns! Eth bot admin naha kick karanna.`, mentions: [who] })
      await sock.sendMessage(from, { text: `🚫 @${n} warns ${config.MAX_WARNS}k nisa kick kala.`, mentions: [who] })
      return sock.groupParticipantsUpdate(from, [who], 'remove').catch(() => {})
    }
    save()
    return sock.sendMessage(from, { text: `⚠️ @${n} warned (${g[n]}/${config.MAX_WARNS})\n📝 Reason: ${reason}`, mentions: [who] })
  }

  // Antispam (seconds 5ka message 6k+ → warn)
  if (isGroup && !settings.off.includes('group') && settings.antispam.includes(from) && !isAdmin && !isOwner) {
    const k = from + num(sender)
    const now = Date.now()
    const times = (spamTrack.get(k) || []).filter((t) => now - t < 5000)
    times.push(now)
    spamTrack.set(k, times)
    if (times.length >= 6) {
      spamTrack.delete(k)
      return addWarn(sender, 'Spam')
    }
  }

  // Antibadword
  if (isGroup && !settings.off.includes('group') && settings.antibadword.includes(from) && !isAdmin && !isOwner && body) {
    const low = body.toLowerCase()
    if (config.BAD_WORDS.some((w) => w && low.includes(w.toLowerCase()))) {
      if (botAdmin) await sock.sendMessage(from, { delete: m.key }).catch(() => {})
      return addWarn(sender, 'Bad word')
    }
  }

  // ===== Tic-tac-toe move (1-9) =====
  const ttt = tttGames.get(from)
  if (ttt && /^[1-9]$/.test(body.trim())) {
    const cur = ttt.players[ttt.turn]
    if (senderIds.includes(num(cur)) || (m.key.fromMe && num(cur) === num(myJid))) {
      const i = +body.trim() - 1
      if (ttt.board[i]) return reply('❌ E kotuwa dan full.')
      ttt.board[i] = ttt.turn === 0 ? '❌' : '⭕'
      const won = WIN_LINES.some((l) => l.every((x) => ttt.board[x] === ttt.board[i]))
      const draw = ttt.board.every(Boolean)
      if (won || draw) {
        tttGames.delete(from)
        const text = `${renderTTT(ttt.board)}\n\n` + (won ? `🏆 @${num(cur)} dinuwa!` : '🤝 Draw!')
        return sock.sendMessage(from, { text, mentions: ttt.players })
      }
      ttt.turn = 1 - ttt.turn
      const next = ttt.players[ttt.turn]
      return sock.sendMessage(from, {
        text: `${renderTTT(ttt.board)}\n\n👉 @${num(next)} ge turn (${ttt.turn === 0 ? '❌' : '⭕'})`,
        mentions: [next]
      })
    }
  }

  // ===== Quiz answer (A-D) =====
  const quiz = quizGames.get(from)
  if (quiz && /^[a-d]$/i.test(body.trim())) {
    const n = num(sender)
    if (quiz.tried.has(n)) return
    quiz.tried.add(n)
    if (body.trim().toUpperCase() === quiz.a) {
      clearTimeout(quiz.timer)
      quizGames.delete(from)
      return reply(`🎉 Hari! @${n} dinuwa! Answer: *${quiz.a}*`, { mentions: [sender] })
    }
    return react('❌')
  }

  if (!body.startsWith(config.PREFIX)) return
  if (settings.mode === 'private' && !isOwner) return

  const [cmdRaw, ...args] = body.slice(config.PREFIX.length).trim().split(/\s+/)
  const cmd = (cmdRaw || '').toLowerCase()
  const arg = (args[0] || '').toLowerCase()
  const q = args.join(' ')

  // Commands turned off from the Vidro app
  const group = CMD_GROUP[cmd]
  if (group && settings.off.includes(group)) {
    return reply('🔒 This command is turned off in the Vidro app.')
  }

  // Photo ekak (reply or caption) buffer ekak widihata
  const getImage = async () => {
    const src = quoted?.msg || m
    const inner = unwrap(src.message)
    if (!inner.imageMessage && !inner.stickerMessage) return null
    return downloadMediaMessage({ ...src, message: inner }, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
  }

  if (settings.autotyping) await sock.sendPresenceUpdate('composing', from).catch(() => {})
  else if (settings.autorecording) await sock.sendPresenceUpdate('recording', from).catch(() => {})

  const toggle = async (key, label) => {
    if (!isOwner) return reply('⛔ Owner command ekak.')
    if (arg !== 'on' && arg !== 'off') {
      return reply(`Use: ${config.PREFIX}${cmd} on / off\nNow: ${onOff(settings[key])}`)
    }
    if (arg === 'on' && settings.applock[key]) {
      return reply('🔒 This feature was turned off in the Vidro app. Turn it on from the app.')
    }
    settings[key] = arg === 'on'
    save()
    if (key === 'alwaysonline') await sock.sendPresenceUpdate(settings[key] ? 'available' : 'unavailable').catch(() => {})
    if (key === 'autobio' && settings[key]) await updateBio(sock)
    return reply(`${label} ${onOff(settings[key])}`)
  }

  const groupToggle = async (key, label) => {
    if (!isGroup) return reply('👥 Group ekaka witharai.')
    if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
    if (arg !== 'on' && arg !== 'off') {
      return reply(`Use: ${config.PREFIX}${cmd} on / off\nNow: ${onOff(settings[key].includes(from))}`)
    }
    settings[key] = settings[key].filter((g) => g !== from)
    if (arg === 'on') settings[key].push(from)
    save()
    return reply(`${label} ${onOff(arg === 'on')}`)
  }

  const ctxInfo = unwrap(m.message).extendedTextMessage?.contextInfo
  const mentioned = ctxInfo?.mentionedJid || []
  const target = mentioned[0] || ctxInfo?.participant ||
    (args[0] && /^\d{7,}$/.test(args[0]) ? `${args[0]}@s.whatsapp.net` : null)

  switch (cmd) {
    // ================= GENERAL =================
    case 'menu':
    case 'help': {
      const p = config.PREFIX
      return reply(
`╭━━〔 *${config.BOT_NAME}* 〕━━
┃ 👤 User: @${num(sender)}
┃ 🔒 Mode: ${settings.mode}
┃ ⏱ Uptime: ${uptime()}
╰━━━━━━━━━━━━━

*📥 STATUS*
Status ekakata reply karala: send / save
${p}autosavestatus on/off
${p}statussend on/off
${p}autostatus on/off
${p}statusreact on/off

*👁️ VIEW ONCE*
${p}vv (reply to a view once)
${p}vv2 (send it to your own chat)
${p}antiviewonce on/off

*🗑️ ANTI DELETE*
${p}antidelete on/off

*🎵 DOWNLOAD*
${p}song <name>
${p}video <name>
${p}yts <name>

*🖼️ CONVERT*
${p}sticker (img/video reply)
${p}take <pack|author> (sticker reply)
${p}toimg (sticker reply)
${p}getpp @user

*🎨 IMAGE*
${p}removebg  ${p}enhance
${p}blur  ${p}grey  ${p}invert
(photo ekakata reply karanna)

*🛠️ TOOLS*
${p}tts [lang] <text>
${p}tr <lang> <text> (or reply)
${p}weather <city>
${p}qr <text>

*🎮 GAMES*
${p}ttt @user  ${p}tttend
${p}quiz
${p}truth  ${p}dare

*⚙️ SETTINGS (owner)*
${p}autobio on/off
${p}autoread on/off
${p}autotyping on/off
${p}autorecording on/off
${p}autoreact on/off
${p}anticall on/off
${p}alwaysonline on/off
${p}mode public/private
${p}block / ${p}unblock @user
${p}settings

*👥 GROUP (admin)*
${p}antilink on/off
${p}welcome on/off
${p}antibadword on/off
${p}antispam on/off
${p}warn / ${p}unwarn @user
${p}warns @user  ${p}resetwarn @user
${p}tagall [msg]
${p}hidetag [msg]
${p}kick / ${p}promote / ${p}demote @user
${p}mute / ${p}unmute
${p}link / ${p}revoke
${p}ginfo

*ℹ️ OTHER*
${p}alive  ${p}ping  ${p}founder
${p}owner  ${p}jid  ${p}calc <sum>`, { mentions: [sender] })
    }

    case 'alive':
      return reply(`🤖 *${config.BOT_NAME}* is alive!\n⏱ Uptime: ${uptime()}`)

    case 'ping': {
      const t = Date.now()
      const sent = await reply('🏓 Pinging...')
      return sock.sendMessage(from, { text: `🏓 Pong! ${Date.now() - t}ms`, edit: sent.key })
    }

    case 'founder':
    case 'creator':
    case 'dev': {
      const f = config.FOUNDER
      const vcard = 'BEGIN:VCARD\nVERSION:3.0\n' +
        `FN:${f.name}\nTEL;type=CELL;waid=${f.number}:+${f.number}\nEND:VCARD`
      await reply(
`👑 *${config.BOT_NAME} FOUNDER*

👤 Name: ${f.name}
📞 Number: wa.me/${f.number}
💬 ${f.about}${f.github ? `\n💻 GitHub: ${f.github}` : ''}`)
      return sock.sendMessage(from, { contacts: { displayName: f.name, contacts: [{ vcard }] } })
    }

    case 'owner':
      return reply(`👑 Owner: wa.me/${id}`)

    case 'jid':
      return reply(`Chat: ${from}\nYou: ${sender}`)

    case 'calc': {
      if (!/^[0-9+\-*/().%\s]+$/.test(q)) return reply(`Use: ${config.PREFIX}calc 5*(3+2)`)
      try {
        const r = Function(`"use strict";return (${q})`)()
        return reply(`🧮 ${q} = *${r}*`)
      } catch { return reply('❌ Wrong sum.') }
    }

    // ================= STATUS =================
    case 'save': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      if (!quoted) return reply('Status ekakata (or message ekakata) reply karala .save gahanna.')
      const content = await mediaToContent(sock, quoted.msg)
      if (!content) return reply('❌ Save karanna deyak naha.')
      await sock.sendMessage(myJid, content)
      return react('✅')
    }
    case 'autobio': return toggle('autobio', '📝 Auto bio')
    case 'antidelete': return toggle('antidelete', '🗑️ Anti delete')
    case 'antiviewonce':
    case 'antivv': return toggle('antiviewonce', '👁️ Auto save view once')

    // ================= VIEW ONCE =================
    case 'vv':
    case 'vv2':
    case 'viewonce': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      if (!quoted) return reply(`Reply to a view-once photo, video or voice note with ${config.PREFIX}vv`)
      await react('⏳')
      // 1) copy saved when it arrived  2) download from the reply  3) download with the media key
      let content = voCache.get(quoted.ctx.stanzaId)?.content || null
      if (!content) {
        const vo = viewOnceOf(quoted.msg.message, true)
        if (!vo) { await react('❌'); return reply('❌ That is not a view-once photo, video or voice note.') }
        try { content = await mediaToContent(sock, { ...quoted.msg, message: vo }) } catch (e) { console.log(`[${id}] vv: ${e.message}`) }
        if (!content) { try { content = await directViewOnce(vo) } catch (e) { console.log(`[${id}] vv direct: ${e.message}`) } }
      }
      if (!content) {
        // what WhatsApp actually sent in the reply (no media keys printed)
        try {
          const qm = viewOnceOf(quoted.msg.message, true)
          const media = qm && Object.values(qm)[0]
          console.log(`[${id}] vv debug: quoted=${JSON.stringify(Object.keys(quoted.msg.message || {}))} ` +
            `mediaKey=${!!media?.mediaKey?.length} directPath=${!!media?.directPath} url=${!!media?.url}`)
        } catch {}
        await react('❌')
        return reply('❌ The bot does not have this one yet.\n\nWhatsApp gives a view-once photo to the bot only after you open it on your phone. Open it once, then reply to it with ' + config.PREFIX + 'vv again.')
      }
      const out = { ...content }
      if (out.image || out.video) out.caption = (out.caption ? out.caption + '\n\n' : '') + '👁️ View once'
      if (cmd === 'vv2') await sock.sendMessage(myJid, out)
      else await sock.sendMessage(from, out, { quoted: m })
      return react('✅')
    }

    // ================= IMAGE =================
    case 'removebg':
    case 'rmbg': {
      if (!config.REMOVEBG_KEY) return reply('⚠️ config.js eke REMOVEBG_KEY eka danna (free: remove.bg/api).')
      const buf = await getImage()
      if (!buf) return reply('🖼️ Photo ekakata reply karala .removebg gahanna.')
      await react('⏳')
      const fd = new FormData()
      fd.append('size', 'auto')
      fd.append('image_file', new Blob([buf]), 'image.jpg')
      const r = await fetch('https://api.remove.bg/v1.0/removebg', {
        method: 'POST', headers: { 'X-Api-Key': config.REMOVEBG_KEY }, body: fd
      })
      if (!r.ok) { await react('❌'); return reply(`❌ remove.bg error (${r.status}). Key eka / credits check karanna.`) }
      const out = Buffer.from(await r.arrayBuffer())
      await sock.sendMessage(from, { document: out, mimetype: 'image/png', fileName: 'removebg.png', caption: '✅ Background removed' }, { quoted: m })
      return react('✅')
    }

    case 'enhance':
    case 'hd':
    case 'blur':
    case 'grey':
    case 'gray':
    case 'invert': {
      if (!sharp) return reply('⚠️ sharp install wela naha.')
      const buf = await getImage()
      if (!buf) return reply(`🖼️ Photo ekakata reply karala .${cmd} gahanna.`)
      await react('⏳')
      let img = sharp(buf)
      if (cmd === 'enhance' || cmd === 'hd') {
        const { width = 1000 } = await sharp(buf).metadata()
        img = img.resize({ width: Math.min(width * 2, 4096), kernel: 'lanczos3' })
          .sharpen({ sigma: 1.2 }).modulate({ saturation: 1.1 })
      } else if (cmd === 'blur') img = img.blur(10)
      else if (cmd === 'invert') img = img.negate({ alpha: false })
      else img = img.grayscale()
      const out = await img.jpeg({ quality: 95 }).toBuffer()
      await sock.sendMessage(from, { image: out, caption: `✅ ${cmd}` }, { quoted: m })
      return react('✅')
    }

    // ================= TOOLS =================
    case 'tts': {
      let lang = 'en', text = q
      if (/^[a-z]{2}(-[a-z]{2})?$/i.test(args[0] || '') && args.length > 1) { lang = args[0]; text = args.slice(1).join(' ') }
      if (!text && quoted) text = unwrap(quoted.ctx.quotedMessage).conversation || unwrap(quoted.ctx.quotedMessage).extendedTextMessage?.text || ''
      if (!text) return reply(`Use: ${config.PREFIX}tts si ආයුබෝවන්\n${config.PREFIX}tts hello`)
      if (text.length > 200) return reply('❌ Characters 200ta adu wenna one.')
      try {
        const audio = await getBuffer(`https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob&tl=${lang}&q=${encodeURIComponent(text)}`,
          { headers: { 'User-Agent': 'Mozilla/5.0' } })
        return sock.sendMessage(from, { audio, mimetype: 'audio/mpeg' }, { quoted: m })
      } catch { return reply('❌ TTS fail una. Language code eka hari da balanna.') }
    }

    case 'tr':
    case 'translate': {
      const lang = args[0] || 'si'
      let text = args.slice(1).join(' ')
      if (!text && quoted) text = unwrap(quoted.ctx.quotedMessage).conversation || unwrap(quoted.ctx.quotedMessage).extendedTextMessage?.text || ''
      if (!text) return reply(`Use: ${config.PREFIX}tr si Hello friend\n(or message ekakata reply karala ${config.PREFIX}tr en)`)
      try {
        const data = await getJSON(`https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=${lang}&dt=t&q=${encodeURIComponent(text)}`)
        return reply(`🌐 *Translate (${data[2]} → ${lang})*\n\n${data[0].map((x) => x[0]).join('')}`)
      } catch { return reply('❌ Translate fail una.') }
    }

    case 'weather': {
      if (!q) return reply(`Use: ${config.PREFIX}weather Colombo`)
      try {
        const geo = await getJSON(`https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(q)}&count=1`)
        const place = geo.results?.[0]
        if (!place) return reply('❌ City eka hambune naha.')
        const w = await getJSON(`https://api.open-meteo.com/v1/forecast?latitude=${place.latitude}&longitude=${place.longitude}&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=1`)
        const c = w.current, d = w.daily
        return reply(
`🌍 *${place.name}, ${place.country}*

${WEATHER_CODES[c.weather_code] || '🌡️'}
🌡️ Temp: ${c.temperature_2m}°C (feels ${c.apparent_temperature}°C)
📈 Max/Min: ${d.temperature_2m_max[0]}° / ${d.temperature_2m_min[0]}°
💧 Humidity: ${c.relative_humidity_2m}%
🌬️ Wind: ${c.wind_speed_10m} km/h
☔ Rain chance: ${d.precipitation_probability_max[0] ?? '-'}%`)
      } catch { return reply('❌ Weather ganna bari una.') }
    }

    case 'qr': {
      if (!q) return reply(`Use: ${config.PREFIX}qr <text or link>`)
      try {
        const img = await getBuffer(`https://api.qrserver.com/v1/create-qr-code/?size=600x600&margin=10&data=${encodeURIComponent(q)}`)
        return sock.sendMessage(from, { image: img, caption: '✅ QR code' }, { quoted: m })
      } catch { return reply('❌ QR hadanna bari una.') }
    }

    // ================= GAMES =================
    case 'ttt':
    case 'tictactoe': {
      if (tttGames.has(from)) return reply(`🎮 Game ekak dan yanawa. Iwara karanna ${config.PREFIX}tttend`)
      const opp = target || (!isGroup && !m.key.fromMe ? myJid : (!isGroup ? from : null))
      if (!opp) return reply(`Use: ${config.PREFIX}ttt @user`)
      if (num(opp) === num(sender)) return reply('😅 Oyath ekkama sellam karanna ba.')
      const players = [sender, opp]
      tttGames.set(from, { board: Array(9).fill(null), players, turn: 0 })
      return sock.sendMessage(from, {
        text: `🎮 *Tic-Tac-Toe*\n❌ @${num(players[0])}\n⭕ @${num(players[1])}\n\n${renderTTT(Array(9).fill(null))}\n\n👉 @${num(players[0])} ge turn. 1-9 number ekak type karanna.`,
        mentions: players
      })
    }

    case 'tttend': {
      const g = tttGames.get(from)
      if (!g) return reply('🎮 Game ekak yanne naha.')
      if (!isOwner && !isAdmin && !g.players.some((p) => senderIds.includes(num(p)))) return reply('⛔ Players la witharai.')
      tttGames.delete(from)
      return reply('🛑 Game eka nawathuwa.')
    }

    case 'quiz': {
      if (quizGames.has(from)) return reply('❓ Quiz ekak dan yanawa! Answer karanna.')
      const item = pick(QUIZ)
      const timer = setTimeout(() => {
        if (quizGames.get(from)?.item !== item) return
        quizGames.delete(from)
        sock.sendMessage(from, { text: `⏰ Time up! Answer eka: *${item.a}*` }).catch(() => {})
      }, 30_000)
      quizGames.set(from, { item, a: item.a, tried: new Set(), timer })
      return reply(`❓ *QUIZ* (seconds 30)\n\n${item.q}\n\n` +
        item.o.map((o, i) => `*${'ABCD'[i]}.* ${o}`).join('\n') + '\n\nA / B / C / D type karanna!')
    }

    case 'truth':
      return reply(`🤔 *TRUTH*\n\n${pick(TRUTHS)}`)

    case 'dare':
      return reply(`😈 *DARE*\n\n${pick(DARES)}`)

    // ================= WARN =================
    case 'warn': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
      if (!target) return reply(`Use: ${config.PREFIX}warn @user [reason]`)
      return addWarn(target, args.filter((a) => !a.startsWith('@')).join(' ') || 'Admin warn')
    }

    case 'unwarn':
    case 'resetwarn': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
      if (!target) return reply(`Use: ${config.PREFIX}${cmd} @user`)
      const g = (settings.warns[from] ||= {})
      const n = num(target)
      if (cmd === 'resetwarn' || (g[n] || 0) <= 1) delete g[n]
      else g[n] -= 1
      save()
      return reply(`✅ @${n} warns: ${g[n] || 0}/${config.MAX_WARNS}`, { mentions: [target] })
    }

    case 'warns': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      const who = target || sender
      const c = settings.warns[from]?.[num(who)] || 0
      return reply(`⚠️ @${num(who)} warns: ${c}/${config.MAX_WARNS}`, { mentions: [who] })
    }

    case 'antibadword': return groupToggle('antibadword', '🤬 Antibadword')
    case 'antispam': return groupToggle('antispam', '🚫 Antispam')

    case 'autosavestatus': return toggle('autosavestatus', '📥 Auto save status')
    case 'statussend': return toggle('statussend', '📤 Status send on reply')
    case 'autostatus': return toggle('autostatus', '📸 Auto status view')
    case 'statusreact': return toggle('statusreact', '💚 Status react')

    // ================= DOWNLOAD =================
    case 'yts': {
      if (!yts) return reply('⚠️ yt-search install wela naha (npm install).')
      if (!q) return reply(`Use: ${config.PREFIX}yts <name>`)
      const { videos } = await yts(q)
      if (!videos.length) return reply('❌ Hambune naha.')
      return reply(videos.slice(0, 8).map((v, i) =>
        `*${i + 1}.* ${v.title}\n⏱ ${v.timestamp} | 👁 ${v.views}\n🔗 ${v.url}`).join('\n\n'))
    }

    case 'song':
    case 'play':
    case 'video': {
      if (!yts || !ytdl) return reply('⚠️ yt-search / ytdl-core install wela naha (npm install).')
      if (!q) return reply(`Use: ${config.PREFIX}${cmd} <name or link>`)
      await react('⏳')
      const { videos } = await yts(q)
      const v = videos?.[0]
      if (!v) return reply('❌ Hambune naha.')
      if (v.seconds > 20 * 60) return reply('❌ Minutes 20ta wadi ewa download karanna ba.')
      await sock.sendMessage(from, {
        image: { url: v.thumbnail },
        caption: `🎵 *${v.title}*\n⏱ ${v.timestamp}\n👁 ${v.views}\n📺 ${v.author?.name}\n\n📥 Downloading...`
      }, { quoted: m })
      try {
        if (cmd === 'video') {
          const buf = await streamToBuffer(ytdl(v.url, { filter: 'audioandvideo', quality: 'highest' }))
          await sock.sendMessage(from, { video: buf, mimetype: 'video/mp4', caption: v.title }, { quoted: m })
        } else {
          const buf = await streamToBuffer(ytdl(v.url, { filter: 'audioonly', quality: 'highestaudio' }))
          await sock.sendMessage(from, { audio: buf, mimetype: 'audio/mp4' }, { quoted: m })
        }
        return react('✅')
      } catch (e) {
        await react('❌')
        return reply('❌ Download fail una (YouTube block karanna athi). ytdl-core update karala balanna:\nnpm i @distube/ytdl-core@latest')
      }
    }

    // ================= CONVERT =================
    case 'sticker':
    case 's': {
      if (!Sticker) return reply('⚠️ wa-sticker-formatter install wela naha.')
      const src = quoted?.msg || m
      const inner = unwrap(src.message)
      if (!inner.imageMessage && !inner.videoMessage) return reply('🖼️ Photo/video ekakata reply karala .sticker gahanna.')
      if (inner.videoMessage?.seconds > 10) return reply('❌ Video eka seconds 10ta adu wenna one.')
      await react('⏳')
      const buf = await downloadMediaMessage(src, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
      const st = new Sticker(buf, {
        pack: config.STICKER_PACK, author: config.STICKER_AUTHOR,
        type: StickerTypes.FULL, quality: 50
      })
      await sock.sendMessage(from, { sticker: await st.toBuffer() }, { quoted: m })
      return react('✅')
    }

    case 'take': {
      if (!Sticker) return reply('⚠️ wa-sticker-formatter install wela naha.')
      if (!quoted?.msg.message.stickerMessage) return reply('Sticker ekakata reply karanna.')
      const [pack, author] = q.split('|').map((s) => s?.trim())
      const buf = await downloadMediaMessage(quoted.msg, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
      const st = new Sticker(buf, { pack: pack || config.STICKER_PACK, author: author || config.STICKER_AUTHOR })
      return sock.sendMessage(from, { sticker: await st.toBuffer() }, { quoted: m })
    }

    case 'toimg': {
      if (!sharp) return reply('⚠️ sharp install wela naha.')
      if (!quoted?.msg.message.stickerMessage) return reply('Sticker ekakata reply karanna.')
      const buf = await downloadMediaMessage(quoted.msg, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
      const png = await sharp(buf).png().toBuffer()
      return sock.sendMessage(from, { image: png, caption: '✅ Done' }, { quoted: m })
    }

    case 'getpp': {
      const who = target || sender
      try {
        const url = await sock.profilePictureUrl(who, 'image')
        return sock.sendMessage(from, { image: { url }, caption: `📸 @${num(who)}`, mentions: [who] }, { quoted: m })
      } catch { return reply('❌ Profile picture eka private / naha.') }
    }

    // ================= SETTINGS =================
    case 'autoread': return toggle('autoread', '👀 Auto read')
    case 'autotyping': return toggle('autotyping', '⌨️ Auto typing')
    case 'autorecording': return toggle('autorecording', '🎙️ Auto recording')
    case 'autoreact': return toggle('autoreact', '😍 Auto react')
    case 'anticall': return toggle('anticall', '📵 Anti call')
    case 'alwaysonline': return toggle('alwaysonline', '🟢 Always online')

    case 'mode': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      if (!['public', 'private'].includes(arg)) return reply(`Use: ${config.PREFIX}mode public / private\nNow: ${settings.mode}`)
      settings.mode = arg
      save()
      return reply(`🔒 Mode: *${arg}*`)
    }

    case 'block':
    case 'unblock': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      const who = target || (!isGroup ? from : null)
      if (!who) return reply(`Use: ${config.PREFIX}${cmd} @user`)
      await sock.updateBlockStatus(who, cmd)
      return reply(`✅ ${cmd}ed @${num(who)}`, { mentions: [who] })
    }

    case 'settings':
      return reply(
`*⚙️ Bot Settings*
🔒 Mode: ${settings.mode}
👀 Auto read: ${onOff(settings.autoread)}
📸 Auto status view: ${onOff(settings.autostatus)}
💚 Status react: ${onOff(settings.statusreact)}
📥 Auto save status: ${onOff(settings.autosavestatus)}
📤 Status send: ${onOff(settings.statussend)}
📝 Auto bio: ${onOff(settings.autobio)}
⌨️ Auto typing: ${onOff(settings.autotyping)}
🎙️ Auto recording: ${onOff(settings.autorecording)}
😍 Auto react: ${onOff(settings.autoreact)}
📵 Anti call: ${onOff(settings.anticall)}
🟢 Always online: ${onOff(settings.alwaysonline)}` +
        (isGroup ? `\n🔗 Antilink: ${onOff(settings.antilink.includes(from))}\n👋 Welcome: ${onOff(settings.welcome.includes(from))}\n🤬 Antibadword: ${onOff(settings.antibadword.includes(from))}\n🚫 Antispam: ${onOff(settings.antispam.includes(from))}` : ''))

    // ================= GROUP =================
    case 'antilink': return groupToggle('antilink', '🔗 Antilink')
    case 'welcome': return groupToggle('welcome', '👋 Welcome')

    case 'tagall':
    case 'hidetag': {
      if (!isGroup || !meta) return reply('👥 Group ekaka witharai.')
      if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
      const ids = meta.participants.map((p) => p.id)
      const text = cmd === 'hidetag'
        ? (q || '📢')
        : `📢 ${q || 'Attention!'}\n\n` + ids.map((id) => `@${num(id)}`).join('\n')
      return sock.sendMessage(from, { text, mentions: ids })
    }

    case 'kick':
    case 'promote':
    case 'demote': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
      if (!botAdmin) return reply('⚠️ Bot eka admin karanna one.')
      if (!target) return reply(`Use: ${config.PREFIX}${cmd} @user (or reply)`)
      await sock.groupParticipantsUpdate(from, [target], cmd === 'kick' ? 'remove' : cmd)
      return reply(`✅ ${cmd} @${num(target)}`, { mentions: [target] })
    }

    case 'mute':
    case 'unmute': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
      if (!botAdmin) return reply('⚠️ Bot eka admin karanna one.')
      await sock.groupSettingUpdate(from, cmd === 'mute' ? 'announcement' : 'not_announcement')
      return reply(cmd === 'mute' ? '🔇 Group muted' : '🔊 Group unmuted')
    }

    case 'link':
    case 'revoke': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      if (!botAdmin) return reply('⚠️ Bot eka admin karanna one.')
      if (cmd === 'revoke') {
        if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
        await sock.groupRevokeInvite(from)
        return reply('✅ Link reset kala.')
      }
      return reply(`🔗 https://chat.whatsapp.com/${await sock.groupInviteCode(from)}`)
    }

    case 'ginfo': {
      if (!isGroup || !meta) return reply('👥 Group ekaka witharai.')
      const admins = meta.participants.filter((p) => p.admin).length
      return reply(
`👥 *${meta.subject}*
🆔 ${meta.id}
👤 Members: ${meta.participants.length}
👑 Admins: ${admins}
📅 Created: ${meta.creation ? new Date(meta.creation * 1000).toLocaleDateString() : '-'}

📝 ${meta.desc || 'No description'}`)
    }
  }
}


  startBot()
  return session
}
