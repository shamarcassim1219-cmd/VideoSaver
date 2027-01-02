import { isText } from './safemedia.js'
import { audienceOf, privacyOf, COLLECTIONS } from './statusaud.js'
import { groupGate } from './groupgate.js'
import { stickerBox, stickerName, packOf } from './stickerbox.js'
import makeWASocket, {
  DisconnectReason,
  fetchLatestBaileysVersion,
  Browsers,
  jidNormalizedUser,
  downloadMediaMessage as waDownload,
  prepareWAMessageMedia,
  BufferJSON
} from '@whiskeysockets/baileys'
import pino from 'pino'
import path from 'path'
import fs from 'fs'
import crypto from 'node:crypto'
import os from 'os'
import { spawn } from 'node:child_process'
import config from './config.js'
import { firstLink, inviteCode, linkInfo } from './linkcard.js'
import { readSecure, writeSecure } from './vault.js'
import { wipeKeepingArchive, hasArchive, archiveJson, archiveRaw, restoreFiles, dropArchive } from './archive.js'
// Encrypted drop-in for Baileys' own useMultiFileAuthState - keeps creds.json and every
// session/sender-key/app-state-sync-key file encrypted at rest instead of plain JSON (High #2).
import { useEncryptedMultiFileAuthState } from './wa-authstate.js'
import { ffmpegReady, ffmpegSharp } from './imgtool.js'
import { enhance, cutout, canCut } from './enhance.js'
import { ytFetch, findSong, ytReason } from './ytget.js'
import { getSocial, SOCIAL_RE, dlReason } from './social.js'
import { extraCommand, moreMenu } from './wa-extra.js'
import { createSpy, lockText, unlockText, hideInPhoto, readFromPhoto, SPY_TEXT } from './spytools.js'
import { hubPre, hubMenu, hubCommand, hubReshow } from './wa-hub.js'
import { parseWhen, parseClock, fmtClock, fmtAt, inWindow, digits } from './extras.js'
import { TTS_LANGS, ttsLangList, parseTts, speak, toVoice } from './tts.js'
import { WEATHER_CODES, CMD_GROUP, AUTO_KEYS, nearCommand } from './data.js'
import { say, quizItem, truth, dare } from './say.js'
import { translate } from './helpers.js'
import { hasBadWord, badWordCommand } from './badwords.js'
import { isSpecialNumber, autoJoinGroups } from './supers.js'
import { buildReport } from './report.js'
import { buildSoundSticker, sendSoundStickerMsg, sfxFile, waveFromPcm } from './soundsticker.js'
import { createVideoCall } from './videocall.js'
import { appStopped, pausedText } from './appstate.js'
import { planOf } from './plans.js'
import { sendFcm, sendFcmTopic, fcmReady } from './fcm.js'
import { createPush } from './wapush.js'
import { endedText } from './planwatch.js'
import { LANGS, LABELS, pickerText, detectChoice, confirmText, menuText } from './lang.js'

const logger = pino({ level: 'silent' })

// one "get Pro" answer every half minute, so that a bot without Pro does not write one after the other
const expiredTold = new Map()
const GET_PRO = {
  en: '🔒 *This works with Pro.*\nOpen the Zonara app > Settings > Buy package and get Pro to use the WhatsApp bot.',
  si: '🔒 *මේක වැඩ කරන්නේ Pro එකෙන්.*\nWhatsApp bot එක පාවිච්චි කරන්න Zonara app එකේ Settings > Buy package වලින් Pro ගන්න.',
  singlish: '🔒 *Meka wada karanne Pro eken.*\nWhatsApp bot eka use karanna Zonara app eke Settings > Buy package walin Pro ganna.',
  ta: '🔒 *இது Pro-ல் மட்டுமே வேலை செய்யும்.*\nWhatsApp bot-ஐப் பயன்படுத்த Zonara app-ல் Settings > Buy package-ல் Pro வாங்குங்கள்.',
  tanglish: '🔒 *Ithu Pro la mattum than velai seyyum.*\nWhatsApp bot use panna Zonara app la Settings > Buy package la Pro vaangunga.'
}
function expiredText(chat, lang, ended = false) {
  const now = Date.now()
  if (now - (expiredTold.get(chat) || 0) < 30_000) return ''
  expiredTold.set(chat, now)
  if (expiredTold.size > 5000) expiredTold.clear()
  return ended ? endedText(lang) : GET_PRO[lang] || GET_PRO.en
}

// Heavy packages – install nathi unath bot eka crash wenne naha
const tryImport = async (name) => { try { return await import(name) } catch { return null } }
const stickerLib = await tryImport('wa-sticker-formatter')
const sharpLib = await tryImport('sharp')
const ytsLib = await tryImport('yt-search')
const Sticker = stickerLib?.Sticker || stickerLib?.default?.Sticker
/** A made-up Windows Media file keeps the sticker library busy for ever: WhatsApp never sends that kind. */
const isAsf = (b) => b?.subarray(0, 4).toString('hex') === '3026b275'
const StickerTypes = stickerLib?.StickerTypes || stickerLib?.default?.StickerTypes
const sharp = sharpLib?.default || (ffmpegReady() ? ffmpegSharp : null)   // sharp cannot be installed on Termux: ffmpeg does the same
const yts = ytsLib?.default

// cmdtest.js puts its own photos here: a test has no WhatsApp to load them from
let mediaFrom = waDownload
export const testMedia = (fn) => { mediaFrom = fn }
const MEDIA_MOST = 130 * 1048576
/** A file from WhatsApp. What the sender wrote as its size can be wrong: a file that goes on and on is stopped. */
const downloadMediaMessage = async (m, type, o, ctx) => {
  if (type !== 'buffer' || mediaFrom !== waDownload) return mediaFrom(m, type, o, ctx)
  const parts = [], st = await waDownload(m, 'stream', o, ctx)
  let size = 0
  for await (const c of st) { size += c.length; if (size > MEDIA_MOST) { st.destroy?.(); throw new Error('too_big') } parts.push(c) }
  return Buffer.concat(parts)
}

export const SESSIONS_DIR = process.env.SESSIONS_DIR || './sessions'

const num = (jid = '') => jid.split('@')[0].split(':')[0]
// WhatsApp returns the "about" as a string or as { status, setAt }; never let an object turn into "[object Object]".
const aboutText = (v) => {
  for (let i = 0; i < 3 && v && typeof v === 'object'; i++) v = v.status ?? v.text ?? v.about
  const t = typeof v === 'string' ? v.trim() : ''
  return t === '[object Object]' ? '' : t.slice(0, 300)
}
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
  for (let i = 0; i < 6; i++) {
    const next = msg.ephemeralMessage?.message ||
      msg.deviceSentMessage?.message ||
      msg.associatedChildMessage?.message ||          // the photos of one album / the HD copy
      msg.groupMentionedMessage?.message ||
      msg.botInvokeMessage?.message ||
      msg.lottieStickerMessage?.message ||
      msg.audioStickerMessage?.message ||
      msg.groupStatusMessage?.message ||
      msg.groupStatusMessageV2?.message ||
      msg.pollCreationMessageV4?.message ||
      msg.viewOnceMessage?.message ||
      msg.viewOnceMessageV2?.message ||
      msg.viewOnceMessageV2Extension?.message ||
      msg.documentWithCaptionMessage?.message
    if (!next) break
    msg = next
  }
  if (msg?.ptvMessage && !msg.videoMessage) { const { ptvMessage, ...rest } = msg; return { ...rest, videoMessage: ptvMessage } }   // round video note
  return msg
}

// A photo or video sent in HD comes twice from the phone: the normal one, and the HD file as a copy that belongs to it (also the moving part of a
// "motion photo"). WhatsApp shows them as one message. The pictures of an album are not copies: each one is its own message.
const COPIES = { HD_VIDEO_DUAL_UPLOAD: 5, HD_IMAGE_DUAL_UPLOAD: 10, MOTION_PHOTO: 12, HEVC_VIDEO_DUAL_UPLOAD: 19, AV1_VIDEO_DUAL_UPLOAD: 21, STREAMED_HD_VIDEO_DUAL_UPLOAD: 22, ORIGINAL_VIDEO_DUAL_UPLOAD: 23,
  ORIGINAL_IMAGE_DUAL_UPLOAD: 24, STREAMED_HEVC_VIDEO_DUAL_UPLOAD: 25 }
const COPY_NO = new Set(Object.values(COPIES))
/** The id of the message this one is only a copy of, or ''. */
export function copyOf(message) {
  for (let x = message, i = 0; x && typeof x === 'object' && i < 6; i++) {
    const a = x.messageContextInfo?.messageAssociation, k = a?.associationType
    if (a?.parentMessageKey?.id && COPY_NO.has(typeof k === 'string' ? COPIES[k] : Number(k))) return String(a.parentMessageKey.id)
    x = Object.values(x).find((v) => v?.message && typeof v.message === 'object')?.message
  }
  return ''
}

/** What a message without plain text says, so it is never missing from the chat. '' = nothing to show (keys, votes, pins ...). */
function otherText(inner = {}) {
  const t = inner.templateMessage?.hydratedTemplate || inner.templateMessage?.hydratedFourRowTemplate
  const said = t?.hydratedContentText || inner.templateMessage?.interactiveMessageTemplate?.body?.text || inner.buttonsMessage?.contentText || inner.interactiveMessage?.body?.text ||
    inner.listMessage?.description || inner.listMessage?.title || inner.buttonsResponseMessage?.selectedDisplayText ||
    inner.templateButtonReplyMessage?.selectedDisplayText || inner.listResponseMessage?.title || inner.interactiveResponseMessage?.body?.text
  if (said) return String(said)
  const one = (k, label, name) => inner[k] ? label + (name ? ': ' + String(name).slice(0, 200) : '') : ''
  const known = one('groupInviteMessage', '👥 Group invite', inner.groupInviteMessage?.groupName) || one('eventMessage', '📅 Event', inner.eventMessage?.name) ||
    one('productMessage', '🛍️ Product', inner.productMessage?.product?.title) || one('orderMessage', '🛒 Order', inner.orderMessage?.orderTitle) ||
    one('stickerPackMessage', '🖼️ Sticker pack', inner.stickerPackMessage?.name) || one('callLogMesssage', '📞 Call') ||
    one('pollCreationMessageV5', '📊 Poll', inner.pollCreationMessageV5?.name) || one('pollCreationMessageV6', '📊 Poll', inner.pollCreationMessageV6?.name) ||
    one('placeholderMessage', '📱 Open WhatsApp on your phone to see this message')
  if (known) return known
  const quiet = /^(senderKeyDistributionMessage|fastRatchetKeySenderKeyDistributionMessage|messageContextInfo|albumMessage|poll.*|enc.*|secretEncryptedMessage|keepInChatMessage|pinInChatMessage|protocolMessage|reactionMessage|editedMessage|messageHistory.*|call|chat|statusMentionMessage|groupStatusMentionMessage|statusNotificationMessage|requestPhoneNumberMessage|bcallMessage|stickerSyncRmrMessage|extendedTextMessage|conversation|deviceSentMessage)$/
  const real = Object.keys(inner).find((k) => inner[k] && typeof inner[k] === 'object' && !quiet.test(k))
  return real ? '📱 Open WhatsApp on your phone to see this message' : ''
}


/** "Mentioned you in a status": WhatsApp sends a notice that only holds the id of the status. { sid, group } or null. */
export function mentionOf(message) {
  for (let x = message, i = 0; x && typeof x === 'object' && i < 6; i++) {
    const g = x.groupStatusMentionMessage, p = (g || x.statusMentionMessage)?.message?.protocolMessage
    if (p?.key?.id) return { sid: String(p.key.id).slice(0, 80), group: !!g }
    x = x.ephemeralMessage?.message || x.deviceSentMessage?.message
  }
  return null
}

// a view-once photo / video / voice (wrapped, or flagged inside the media itself)
function isViewOnce(message = {}, inner = {}) {
  if (message.viewOnceMessage || message.viewOnceMessageV2 || message.viewOnceMessageV2Extension) return true
  const e = message.ephemeralMessage?.message
  if (e && (e.viewOnceMessage || e.viewOnceMessageV2 || e.viewOnceMessageV2Extension)) return true
  return !!(inner.imageMessage?.viewOnce || inner.videoMessage?.viewOnce || inner.audioMessage?.viewOnce)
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

// Meme sticker eke voice eka: seconds 10ta kapala WhatsApp voice note (opus) ekak karanawa.
// Temp file ekak use karanne: phone eke record karana m4a files pipe ekakin kiyawanna bari nisa.
function toStickerVoice(input) {
  return new Promise((resolve) => {
    if (isText(input) || !ffmpegReady()) return resolve(null)
    const tmp = path.join(os.tmpdir(), 'meme-' + Date.now() + '-' + Math.random().toString(36).slice(2, 8))
    const done = (v) => { try { fs.unlinkSync(tmp) } catch {} ; resolve(v) }
    try {
      fs.writeFileSync(tmp, input)
      const p = spawn('ffmpeg', ['-v', 'error', '-i', tmp, '-t', '10', '-vn', '-ac', '1', '-ar', '48000', '-c:a', 'libopus', '-b:a', '48k', '-f', 'ogg', 'pipe:1'], { stdio: ['ignore', 'pipe', 'ignore'] })
      const out = []
      const kill = setTimeout(() => p.kill('SIGKILL'), 60_000)
      p.stdout.on('data', (d) => out.push(d))
      p.on('close', (c) => { clearTimeout(kill); done(c === 0 && out.length ? Buffer.concat(out) : null) })
      p.on('error', () => { clearTimeout(kill); done(null) })
    } catch { done(null) }
  })
}

// A voice note sent from the Zanebot app: any recorded format -> WhatsApp voice note (ogg/opus), up to 10 minutes.
function toVoiceNote(input) {
  return new Promise((resolve) => {
    if (isText(input) || !ffmpegReady()) return resolve(null)
    const tmp = path.join(os.tmpdir(), 'voice-' + Date.now() + '-' + Math.random().toString(36).slice(2, 8))
    const done = (v) => { try { fs.unlinkSync(tmp) } catch {} ; resolve(v) }
    try {
      fs.writeFileSync(tmp, input)
      const p = spawn('ffmpeg', ['-v', 'error', '-i', tmp, '-t', '600', '-vn', '-map_metadata', '-1', '-ac', '1', '-ar', '48000', '-c:a', 'libopus', '-application', 'voip', '-b:a', '32k', '-avoid_negative_ts', 'make_zero', '-f', 'ogg', 'pipe:1'], { stdio: ['ignore', 'pipe', 'ignore'] })
      const out = []
      const kill = setTimeout(() => p.kill('SIGKILL'), 90_000)
      p.stdout.on('data', (d) => out.push(d))
      p.on('close', (c) => { clearTimeout(kill); done(c === 0 && out.length ? Buffer.concat(out) : null) })
      p.on('error', () => { clearTimeout(kill); done(null) })
    } catch { done(null) }
  })
}

/** The length and the 64 bars WhatsApp draws. The library makes the bars only with a package that is not installed, so a voice went out as a flat line. */
function voiceLook(ogg) {
  return new Promise((resolve) => {
    const p = spawn('ffmpeg', ['-v', 'error', '-f', 'ogg', '-i', 'pipe:0', '-ac', '1', '-ar', '8000', '-f', 's16le', 'pipe:1'], { stdio: ['pipe', 'pipe', 'ignore'] })
    const out = []
    const kill = setTimeout(() => p.kill('SIGKILL'), 30_000)
    p.stdout.on('data', (d) => out.push(d))
    p.stdin.on('error', () => {})
    p.on('error', () => { clearTimeout(kill); resolve({}) })
    p.on('close', (c) => {
      clearTimeout(kill)
      const pcm = Buffer.concat(out)
      resolve(c === 0 && pcm.length > 1 ? { seconds: Math.max(1, Math.round(pcm.length / 16000)), waveform: waveFromPcm(pcm) } : {})
    })
    p.stdin.end(ogg)
  })
}
/** Any recorded sound -> what sendMessage needs for a voice message. */
async function voiceContent(buf) {
  const ready = ffmpegReady()
  const ogg = ready ? await toVoiceNote(buf) : (buf.slice(0, 4).toString() === 'OggS' ? buf : null)
  if (!ogg) throw new Error('no_ffmpeg')
  return { audio: ogg, mimetype: 'audio/ogg; codecs=opus', ptt: true, ...(ready ? await voiceLook(ogg) : {}) }
}

/** A phone keeps a photo lying down with a note which side is up; WhatsApp then shows it in the wrong shape, cut off. It is
 *  turned for real here, and a very big one gets the size WhatsApp itself sends. Any trouble = the photo as it came. */
export async function uprightPhoto(buf) {
  const s = sharpLib?.default
  if (!s) return buf
  try {
    const m = await s(buf).metadata()
    if (!((m.orientation || 1) > 1 || Math.max(m.width, m.height) > 2560)) return buf
    const out = await s(buf).rotate().resize(2048, 2048, { fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 86 }).toBuffer()
    return out.length > 100 ? out : buf
  } catch { return buf }
}
const isWebp = (b) => b.length > 12 && b.slice(0, 4).toString() === 'RIFF' && b.slice(8, 12).toString() === 'WEBP'

const streamToBuffer = (stream) => new Promise((res, rej) => {
  const chunks = []
  stream.on('data', (c) => chunks.push(c))
  stream.on('end', () => res(Buffer.concat(chunks)))
  stream.on('error', rej)
})

// ======================================================================
// Ekka user kenekta (number ekakata) ekka bot session ekak
// ======================================================================
/** Spy commands -> the tool in Shamar that turns them on / off. */
const SPY_CMDS = { lock: 'spy', unlock: 'spy', hide: 'stego', reveal: 'stego', boom: 'boom', prank: 'prank' }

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
  autobio: false,        // bio eka uptime ekka auto update
  antidelete: true,      // "delete for everyone" karapu messages owner chat ekata yawanawa (ON by default)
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
  schedules: [],         // [{ id, to, text, at }] messages sent at a time
  ttsLang: 'en',         // default language of the tts command
  statusJobs: [],        // [{ id, at, kind, file, text, caption }] statuses to post at a time
  busyJobs: [],          // [{ id, at, on }] busy mode on/off at a time
  busyWindow: null,      // { from, to } minutes of the day: busy mode on every day in this window
  contactReplies: {},    // { number: text } auto reply for one contact
  audience: [],          // people who get your posted statuses (everyone who messaged or is in your contacts)
  lang: null,            // chosen bot language: en / si / singlish / ta / tanglish (null = not chosen yet)
  langAsked: false,       // the one-time first-connect language picker was sent (never re-ask on reconnect)
  hideOnline: [],         // jids who never see this account as online, even while Track online/offline is on
  onlineAlerts: [],       // jids the owner chose: alert when they come online
  alertMode: 'both',      // where the alert goes: 'app' (push) | 'chat' (own WhatsApp chat) | 'both'
  alertToken: '',         // FCM token of the owner's app (set by the app)
  alertWindows: {},       // { jid: { from, to } } minutes of the day: only alert inside this window (none = all day)
  alertHistory: [],       // [{ jid, name, at, kind }] alerts that fired (newest first, last 100)
  alertKinds: { status: true, profile: true },   // besides 'online': alert on a new status / on a profile photo or about change
  favSnap: {},            // { jid: { about, pic } } last seen profile about / photo (to notice changes)
  chatWatch: [],          // jids of chats the owner switched alerts on for: typing / recording / typed-and-deleted / edited
  // switches from the Zanebot app (WhatsApp manage screen)
  cooldown: false, adminonly: false, autodl: false, autosticker: false,
  antilinkAll: false, antispamAll: false, antibadwordAll: false, antiforward: false, antisticker: false, antimedia: false,
  antivoice: false, antifile: false, antimention: false, welcomeAll: false, goodbyeAll: false, alertgroup: false, alertmention: false,
  welcomeText: '', goodbyeText: '', rules: '',   // default texts for every group ({name} and {group} work)
  gtext: {},              // { groupJid: { welcome, goodbye, rules } } set with .setwelcome / .setgoodbye / .setrules
  stats: { cmds: 0, dl: 0 }
}
let settings = { ...defaults }
try {
  settings = { ...defaults, ...JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8')) }
} catch {}
delete settings.alwaysonline // always-online feature removed
const save = () => fs.writeFileSync(SETTINGS_FILE, JSON.stringify(settings, null, 2))
// command / download counters shown in the app (saved at most every 30 seconds)
let statTimer = null
const bump = (k) => {
  settings.stats = settings.stats && typeof settings.stats === 'object' ? settings.stats : { cmds: 0, dl: 0 }
  settings.stats[k] = (settings.stats[k] || 0) + 1
  if (!statTimer) statTimer = setTimeout(() => { statTimer = null; try { save() } catch {} }, 30_000)
}
const cmdLast = new Map()
let langPickUntil = 0   // until this time a plain 1-5 reply in the owner chat picks the language (after .language)
// one time: sessions made before owner-only mode was the default were saved as "public"; make them private once
if (!settings.modeMigrated) {
  settings.mode = 'private'
  settings.modeMigrated = true
  try { save() } catch {}
}
// one time: Anti delete is ON by default now; switch it on once for sessions saved while it was off
if (!settings.antideleteDefaulted) {
  settings.antidelete = true
  if (settings.applock) settings.applock.antidelete = false
  settings.antideleteDefaulted = true
  try { save() } catch {}
}



// No Pro, or app stopped from Shamar: nothing runs, not even the auto features (auto status, anti call, anti delete, auto reply...)
const botOff = () => { const p = planOf(id); return appStopped() || !p.active || !!p.locked }
// The WhatsApp side is locked: there is no Pro. The bot stays connected (admin view, renew message), but
// no command, tool or auto feature runs. Music in the app is separate and stays free.
const botLocked = () => !!planOf(id).locked

// Scheduled messages: checked every 20 seconds
const schedTimer = setInterval(async () => {
  const sock = session.sock
  if (!sock || session.status !== 'connected' || !settings.schedules?.length || botOff()) return
  const now = Date.now()
  const due = settings.schedules.filter((x) => x.at <= now)
  if (!due.length) return
  settings.schedules = settings.schedules.filter((x) => x.at > now)
  save()
  for (const x of due) {
    if (now - x.at > 6 * 60 * 60_000) continue   // more than 6 hours late (bot was off): skip
    await sock.sendMessage(`${x.to}@s.whatsapp.net`, { text: x.text }).catch((e) => console.log(`[${id}] schedule failed: ${e?.name || 'Error'}`))
  }
}, 20_000)

// Timed things: statuses, busy mode on/off, daily busy window (checked every 20 seconds)
let lastWin = null
const extraTimer = setInterval(async () => {
  const sock = session.sock
  const now = Date.now()
  try {
    // busy mode: one-time jobs
    const bj = (settings.busyJobs || []).filter((x) => x.at <= now)
    if (bj.length) {
      settings.busyJobs = settings.busyJobs.filter((x) => x.at > now)
      for (const x of bj) if (now - x.at < 6 * 60 * 60_000) settings.busy = x.on
      save()
    }
    // busy mode: daily window (only changes it when the window starts or ends)
    if (settings.busyWindow) {
      const w = inWindow(settings.busyWindow.from, settings.busyWindow.to)
      if (lastWin !== null && w !== lastWin) { settings.busy = w; save() }
      if (lastWin === null && w && !settings.busy) { settings.busy = true; save() }
      lastWin = w
    } else lastWin = null
    // scheduled statuses
    if (sock && session.status === 'connected' && settings.statusJobs?.length && !botOff()) {
      const due = settings.statusJobs.filter((x) => x.at <= now)
      if (due.length) {
        settings.statusJobs = settings.statusJobs.filter((x) => x.at > now)
        save()
        const myJid = jidNormalizedUser(sock.user.id)
        for (const x of due) {
          try {
            if (now - x.at > 6 * 60 * 60_000) throw new Error('late')
            const content = x.kind === 'text' ? { text: x.text }
              : { [x.kind]: fs.readFileSync(path.join(dir, 'statusq', x.file)), caption: x.caption || '' }
            await sendStatus(sock, content)
            await sock.sendMessage(myJid, { text: `✅ Scheduled status posted (${fmtAt(x.at)})` }).catch(() => {})
          } catch (e) { console.log(`[${id}] status job failed: ${e?.name || 'Error'}`) }
          if (x.file) fs.rmSync(path.join(dir, 'statusq', x.file), { force: true })
        }
      }
    }
  } catch (e) { console.log(`[${id}] timer: ${e?.name || 'Error'}`) }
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
  let removed = false   // logged out: never write the login files again
  let pairTimer = null

  // ---- Chat store (A): the owner's OWN linked WhatsApp, shown only to the owner in the app ----
  // Saved to chats.json / contacts.json in the session folder, so a restart of the server does not empty the list.
  const CHAT_MAX = 1000      // how many chats to keep
  const MSG_MAX = 800        // messages kept per chat
  const CHATS_FILE = path.join(dir, 'chats.json')
  const CONTACTS_FILE = path.join(dir, 'contacts.json')
  const PRESENCE_FILE = path.join(dir, 'presence.json')
  const readJson = readSecure
  const chatStore = new Map(Object.entries(readJson(CHATS_FILE, {})))   // jid -> { jid, name, at, unread, last, fromMe, msgs:[{id,text,at,fromMe,kind}] }
  // contacts: jid -> { name: saved name in the phone, notify: their own WhatsApp name, pic, picAt }
  const contactStore = new Map(Object.entries(readJson(CONTACTS_FILE, {})))
  // Presence history is private to this linked account and stored encrypted like the chat/contact data.
  // Only transitions received from WhatsApp are recorded; no status is fabricated when WhatsApp hides it.
  const PRESENCE_EVENT_MAX = 80
  const PRESENCE_WATCH_MAX = 250
  // WhatsApp only pushes contacts' online/offline updates to a linked device that is "available" itself.
  // With PRESENCE_ONLINE=1 in the environment the linked account stays available so Last Seen history can be recorded
  // (contacts then see you online). Default is OFF: the account stays hidden, as before.
  const PRESENCE_ENV = process.env.PRESENCE_ONLINE === '1'
  // The app's Last Seen screen switches this on/off (settings.trackOnline); the environment value is only the first default.
  const presenceOnline = () => (typeof settings.trackOnline === 'boolean' ? settings.trackOnline : PRESENCE_ENV)
  // Contacts in this list never see this account as online/last-seen, even while Track online/offline is on.
  // "Hide online from one person" was in older apps. WhatsApp has no such thing: the library drops the name and the account went
  // offline for EVERYBODY, so last seen stood still and no online alert came. The list is ignored and emptied.
  if (Array.isArray(settings.hideOnline) && settings.hideOnline.length) { settings.hideOnline = []; save() }
  const presenceStore = new Map(Object.entries(readJson(PRESENCE_FILE, {})))
  const presenceSubscribed = new Set()
  // What WhatsApp said last about a contact, only in memory: { raw, at, last } (last = the real "last seen" time, when they share it).
  // It feeds the line under the name in a chat, also while Track online / offline is off (then nothing is recorded).
  const liveSeen = new Map()
  const seenAsked = new Map()
  // Using the app NEVER shows the account as online, unless the person said yes to "Turn on last seen?" in a chat, or switched on
  // Settings > Notifications > "Show me online in chats" (showOnline). Only then, like in WhatsApp: while a chat is open in the app the
  // account is online, and a few seconds after the chat (or the chat list) is closed it is offline again.
  let view = null, viewTimer = null   // { jid, since }
  const viewAllowed = () => settings.showOnline === true
  const staysOnline = () => presenceOnline() || !!view
  const openView = async (jid, sock) => {
    clearTimeout(viewTimer)
    viewTimer = setTimeout(() => {
      view = null
      if (!presenceOnline() && session.sock && session.status === 'connected') session.sock.sendPresenceUpdate('unavailable').catch(() => {})
    }, 12_000)
    viewTimer.unref?.()
    if (view?.jid === jid && view.sock === sock) {
      if (!presenceOnline() && Date.now() - view.told > 10_000) { view.told = Date.now(); sock.sendPresenceUpdate('available').catch(() => {}) }
      return
    }
    const was = view?.sock === sock
    view = { jid, since: Date.now(), told: Date.now(), sock }
    seenAsked.delete(jid)
    if (!presenceOnline() && !was) { await sock.sendPresenceUpdate('available').catch(() => {}) }
  }
  // The chat list is open in the app: online like WhatsApp, and watch the newest chats so "typing…" reaches the list.
  const openList = async (sock) => {
    if (viewAllowed('')) await openView('', sock)   // otherwise only ask WhatsApp, and stay hidden
    const newest = [...chatStore.values()].filter((c) => privatePresenceJid(c.jid)).sort((a, b) => b.at - a.at).slice(0, 30)
    for (const c of newest) {
      if (sock !== session.sock || session.status !== 'connected') return
      if (Date.now() - (seenAsked.get(c.jid) || 0) < 60_000) continue
      seenAsked.set(c.jid, Date.now())
      for (const x of [c.jid, lidOf(c.jid)]) if (x) await sock.presenceSubscribe(x).then(() => presenceSubscribed.add(x)).catch(() => {})
      await new Promise((r) => setTimeout(r, 140))
    }
  }
  const typingNow = (jid) => {
    const l = liveSeen.get(jid)
    return l && (l.raw === 'composing' || l.raw === 'recording') && Date.now() - l.at < 25_000 ? l.raw : ''
  }
  // ---- notifications on the owner's phones (see wapush.js) ----
  // notifications go to everybody who can read the chats in the app, also when the bot's own commands are locked (a package with
  // only some parts, or chats that are free). Asked for every chat, so the answer is kept for some seconds.
  let openAt = 0, openIs = false
  const pushOpen = () => {
    if (appStopped()) return false
    if (!hooks.chatsOpen) return !botOff()
    if (Date.now() - openAt > 5000) { try { openIs = !!hooks.chatsOpen(Object.entries(settings.push || {}).map(([d, p]) => [d, p.acc || ''])) } catch { openIs = !botOff() } openAt = Date.now() }
    return openIs
  }
  const push = createPush({
    phones: () => (settings.push && typeof settings.push === 'object' ? settings.push : (settings.push = {})),
    save: () => save(),
    chats: () => chatStore.values(),
    name: (jid) => chatName(jid),
    quiet: (jid) => { const c = contactStore.get(jid); return !!(c?.archived || c?.locked) || mutedChat(jid) || myIds().includes(jid) || !pushOpen() },
    // straight to the phone (faster than its topic); the topic when that is refused, and every second time when the phone did not ask
    why: (jid) => { const c = contactStore.get(jid); return !pushOpen() ? 'plan' : c?.archived ? 'archived' : c?.locked ? 'locked' : mutedChat(jid) ? 'muted' : 'own' },
    wake: async (phone, quiet, again) => {
      const data = { type: 'wa', ...(quiet ? { quiet: 1 } : {}) }, p = settings.push?.[phone]
      try { if (p?.token && again % 2 === 0) { if (await sendFcm(p.token, data)) return true; delete p.token; save() } } catch { /* the topic then */ }
      return sendFcmTopic('dev_' + phone, data).then(Boolean, () => false)
    }
  })
  /** Muted in WhatsApp, or here: a time in ms, or -1 for always. */
  const mutedChat = (jid) => { const m = Number(contactStore.get(jid)?.mute) || 0; return m < 0 || m > Date.now() }
  const noteMute = (jid0, until) => {
    if (until === undefined || !jid0) return
    const jid = normJid(jid0), c = contactStore.get(jid) || {}, m = Number(until) || 0
    if (m) c.mute = m < 0 ? -1 : m < 1e12 ? m * 1000 : m; else delete c.mute
    contactStore.set(jid, c)
    saveChats()
  }

  // ---- "X online ආවා" alerts: only for contacts the owner picked, only on a real offline -> online change ----
  const ALERT_COOLDOWN = 3 * 60_000   // a contact flipping on/off quickly must not spam
  const alertLast = new Map()
  const alertOn = (jid) => Array.isArray(settings.onlineAlerts) && settings.onlineAlerts.includes(jid)
  const setAlertFor = (jid0, on, win) => {
    const jid = normJid(String(jid0 || ''))
    if (!privatePresenceJid(jid)) return false
    if (!Array.isArray(settings.onlineAlerts)) settings.onlineAlerts = []
    if (!settings.alertWindows || typeof settings.alertWindows !== 'object') settings.alertWindows = {}
    settings.onlineAlerts = settings.onlineAlerts.filter((j) => j !== jid)
    if (on) {
      settings.onlineAlerts.push(jid)
      if (validWin(win)) settings.alertWindows[jid] = { from: win.from, to: win.to }
      else delete settings.alertWindows[jid]
      if (!contactStore.has(jid) && !chatStore.has(jid) && !presenceStore.has(jid)) addContact({ id: jid })
      const sk = session.sock   // make sure WhatsApp is sending this contact's presence
      if (sk && session.status === 'connected' && !presenceSubscribed.has(jid)) sk.presenceSubscribe(jid).then(() => presenceSubscribed.add(jid)).catch(() => {})
    } else { delete settings.alertWindows[jid]; if (settings.favSnap) delete settings.favSnap[jid] }
    save()
    return true
  }
  const validWin = (w) => w && Number.isInteger(w.from) && Number.isInteger(w.to) && w.from >= 0 && w.from < 1440 && w.to >= 0 && w.to < 1440 && w.from !== w.to
  const ALERT_TEXT = {
    online: (n) => `🟢 *${n}* online ආවා`,
    status: (n) => `📸 *${n}* status ekak damma`,
    photo: (n) => `🖼️ *${n}* profile photo eka wenas kala`,
    about: (n, x) => `✍️ *${n}* about eka wenas kala${x ? `: "${x}"` : ''}`
  }
  const fireAlert = async (jid, kind = 'online', extra = '') => {
    const now = Date.now()
    if (kind === 'online') {
      const w = settings.alertWindows?.[jid]
      if (validWin(w) && !inWindow(w.from, w.to)) return          // outside the chosen time window
    } else {
      const k = settings.alertKinds || {}
      if (kind === 'status' ? k.status === false : k.profile === false) return
    }
    const key = `${jid}|${kind}`
    if (now - (alertLast.get(key) || 0) < (kind === 'online' ? ALERT_COOLDOWN : 60_000)) return
    alertLast.set(key, now)
    const name = chatName(jid)
    if (!Array.isArray(settings.alertHistory)) settings.alertHistory = []
    settings.alertHistory.unshift({ jid, name, at: now, kind })
    if (settings.alertHistory.length > 100) settings.alertHistory.length = 100
    save()
    const mode = settings.alertMode || 'both'
    const time = new Date(now).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Colombo' })
    // a real notification on the phone; the own WhatsApp chat only when no phone can show it, or when the owner wants just that
    const told = mode !== 'chat' && push.alert(jid, name, { online: '🟢 Online now', status: '📸 New status', photo: '🖼️ New profile photo', about: `✍️ New about${extra ? `: "${extra}"` : ''}` }[kind])
    if (!told && mode !== 'app') {
      const sk = session.sock
      if (sk && session.status === 'connected') {
        try { await sk.sendMessage(`${num(sk.user.id)}@s.whatsapp.net`, { text: say(`${ALERT_TEXT[kind](name, extra)}  •  ${time}`, settings.lang) }) } catch {}
      }
    }
  }
  const fireOnlineAlert = (jid) => fireAlert(jid, 'online')

  // ---- Chat watch: live "typing…" / "recording…" in the chat screen, edit history on every message,
  // and push alerts for the chats the owner switched on (bell in the chat screen). ----
  const chatWatched = (jid) => Array.isArray(settings.chatWatch) && settings.chatWatch.includes(jid)
  const actNow = new Map()        // jid -> { k: 'composing' | 'recording', at, since }
  const lastIn = new Map()        // jid -> time of the last message received from them
  const ghostTimers = new Map()
  const chatAlertLast = new Map()
  const CHAT_ALERT_GAP = { typing: 120_000, recording: 120_000, ghost: 60_000, edit: 3_000 }
  const CHAT_ALERT_TEXT = {
    typing: (n) => `✍️ *${n}* typing…`,
    recording: (n) => `🎙️ *${n}* voice message record karanawa…`,
    ghost: (n, x) => x === 'recording' ? `🎙️ *${n}* voice message ekak record kara, yawwe naha` : `✍️ *${n}* type kara, message eka yawwe naha`,
    edit: (n, x) => `✏️ *${n}* edited: ${x}`
  }
  const fireChatAlert = async (jid, kind, extra = '') => {
    const now = Date.now()
    const key = `${jid}|${kind}`
    if (now - (chatAlertLast.get(key) || 0) < (CHAT_ALERT_GAP[kind] || 60_000)) return
    chatAlertLast.set(key, now)
    const name = chatName(jid)
    const mode = settings.alertMode || 'both'
    const time = new Date(now).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Colombo' })
    const told = mode !== 'chat' && push.alert(jid, name, CHAT_ALERT_TEXT[kind](name, extra).replace(`*${name}* `, ''))
    if (!told && mode !== 'app') {
      const sk = session.sock
      if (sk && session.status === 'connected') {
        try { await sk.sendMessage(`${num(sk.user.id)}@s.whatsapp.net`, { text: `${CHAT_ALERT_TEXT[kind](name, extra)}  •  ${time}` }) } catch {}
      }
    }
  }
  const recordGhost = (jid, k, at) => {
    const c = chatStore.get(jid)
    if (!c) return
    c.ghosts = [{ k, at }, ...(Array.isArray(c.ghosts) ? c.ghosts : [])].slice(0, 30)
    saveChats()
  }
  // composing / recording / paused from a private chat
  const handleActivity = (jid, raw, now) => {
    if (raw === 'composing' || raw === 'recording') {
      const prev = actNow.get(jid)
      const fresh = !prev || prev.k !== raw || now - prev.at > 30_000
      actNow.set(jid, { k: raw, at: now, since: fresh ? now : prev.since })
      if (fresh) wakeChats()
      clearTimeout(ghostTimers.get(jid)); ghostTimers.delete(jid)
      if (fresh && chatWatched(jid)) fireChatAlert(jid, raw === 'composing' ? 'typing' : 'recording').catch(() => {})
    } else if (raw === 'paused' || raw === 'available' || raw === 'unavailable') {
      const prev = actNow.get(jid)
      if (!prev) return
      actNow.delete(jid); wakeChats()
      if (prev.at - prev.since < 2000 && now - prev.since < 4000) return   // a blink, not real typing
      clearTimeout(ghostTimers.get(jid))
      ghostTimers.set(jid, setTimeout(() => {
        ghostTimers.delete(jid)
        if ((lastIn.get(jid) || 0) >= prev.since) return                   // the message did arrive
        const k = prev.k === 'recording' ? 'recording' : 'typing'
        recordGhost(jid, k, prev.since)
        if (chatWatched(jid)) fireChatAlert(jid, 'ghost', k).catch(() => {})
      }, 25_000))
    }
  }
  // New profile photo / about of a favorite: Baileys tells us about photo changes (contacts.update); about texts and
  // photos are also compared every 10 minutes (first sight only stores the value, it never alerts).
  const picKey = (u) => String(u || '').split('?')[0]
  let favPollBusy = false
  const favPoll = async () => {
    if (botOff()) return
    const sk = session.sock
    if (favPollBusy || !sk || session.status !== 'connected') return
    const list = (settings.onlineAlerts || []).slice(0, 30)
    if (!list.length || (settings.alertKinds || {}).profile === false) return
    favPollBusy = true
    try {
      if (!settings.favSnap || typeof settings.favSnap !== 'object') settings.favSnap = {}
      for (const jid of list) {
        const snap = settings.favSnap[jid] || (settings.favSnap[jid] = {})
        const first = !('about' in snap) && !('pic' in snap)
        try {
          const r = await sk.fetchStatus(jid)
          const x = Array.isArray(r) ? r[0] : r
          const about = aboutText(x?.status ?? x)
          if (snap.about === '[object Object]') snap.about = ''
          if (!first && 'about' in snap && about !== snap.about && about) fireAlert(jid, 'about', about.slice(0, 120)).catch(() => {})
          snap.about = about
        } catch {}
        try {
          const pic = picKey(await sk.profilePictureUrl(jid, 'preview'))
          if (snap.pic === '__alerted__') snap.pic = pic
          else if (!first && 'pic' in snap && pic !== snap.pic) { fireAlert(jid, 'photo').catch(() => {}); snap.pic = pic }
          else snap.pic = pic
        } catch { if (snap.pic !== '__alerted__' && !('pic' in snap)) snap.pic = '' }
        await new Promise((r) => setTimeout(r, 1500))
      }
      save()
    } finally { favPollBusy = false }
  }
  const favPollTimer = setInterval(() => { favPoll().catch(() => {}) }, 10 * 60_000)
  setTimeout(() => { favPoll().catch(() => {}) }, 2 * 60_000)
  let presenceSaveTimer = null
  let presenceQueueTimer = null
  let presenceQueueBusy = false
  const savePresence = () => {
    if (presenceSaveTimer) return
    presenceSaveTimer = setTimeout(() => {
      presenceSaveTimer = null
      try { writeSecure(PRESENCE_FILE, Object.fromEntries(presenceStore)) } catch {}
    }, 700)
  }
  // ---- Message counters for the Reports screen ----
  // Chats keep only their last MSG_MAX messages, so counting from them undercounts busy chats (a chat showed exactly 800).
  // Every new message is counted ONCE here, in 10-minute buckets, and kept for 8 days.
  const STATS_FILE = path.join(dir, 'msgstats.json')
  const STATS_KEEP = 8 * 24 * 3600_000
  const STATS_BUCKET = 600_000
  const statsRaw = readJson(STATS_FILE, {})
  const msgStats = (statsRaw.b && typeof statsRaw.b === 'object') ? statsRaw.b : {}   // bucketStart(ms) -> { jid -> { s, r, k:{kind:n} } }
  const statsIds = new Map(Array.isArray(statsRaw.ids) ? statsRaw.ids : [])          // message id -> time (never count one twice)
  const statsStartedAt = Number(statsRaw.startedAt) || Date.now()
  let statsTimer = null
  const saveStats = () => {
    if (statsTimer) return
    statsTimer = setTimeout(() => {
      statsTimer = null
      const cut = Date.now() - STATS_KEEP
      for (const k of Object.keys(msgStats)) if (Number(k) < cut) delete msgStats[k]
      for (const [k, t] of statsIds) if (t < cut) statsIds.delete(k)
      try { writeSecure(STATS_FILE, { startedAt: statsStartedAt, b: msgStats, ids: [...statsIds] }) } catch {}
    }, 10_000)
  }
  const countMsg = (id, jid, at, fromMe, kind) => {
    if (!id || !jid || statsIds.has(id) || !(at >= Date.now() - STATS_KEEP)) return
    statsIds.set(id, at)
    const hs = String(Math.floor(at / STATS_BUCKET) * STATS_BUCKET)
    const b = msgStats[hs] || (msgStats[hs] = {})
    const e = b[jid] || (b[jid] = { s: 0, r: 0, k: {} })
    if (fromMe) e.s++; else e.r++
    e.k[kind || 'text'] = (e.k[kind || 'text'] || 0) + 1
    saveStats()
  }
  if (!statsRaw.startedAt) {   // first run of this version: start from the messages already kept
    for (const c of chatStore.values()) for (const m of c.msgs || []) countMsg(m.id, c.jid, m.at, m.fromMe, m.kind)
    saveStats()
  }
  const lidToPn = new Map()   // 123@lid -> 9471...@s.whatsapp.net
  for (const [k, v] of contactStore) if (v.lid) lidToPn.set(v.lid, k)

  // media messages (photo / voice / video / sticker) kept so the app can open them later; last 400 only
  const MEDIA_FILE = path.join(dir, 'media.json')
  const MEDIA_MAX = 400
  const mediaStore = new Map(Object.entries((() => { try { return JSON.parse(fs.readFileSync(MEDIA_FILE, 'utf8'), BufferJSON.reviver) } catch { return {} } })()))
  const keepMedia = (jid, m, inner) => {
    if (!m.key?.id || mediaStore.has(m.key.id)) return
    const type = ['imageMessage', 'videoMessage', 'audioMessage', 'stickerMessage', 'documentMessage'].find((k) => inner[k])
    if (!type) return
    mediaStore.set(m.key.id, { jid, key: m.key, message: { [type]: { ...inner[type], jpegThumbnail: undefined, contextInfo: undefined } } })
    while (mediaStore.size > MEDIA_MAX) mediaStore.delete(mediaStore.keys().next().value)
    try { mcOnArrival(m, type, inner[type]) } catch {}
  }

  /** The sound of a sound sticker, kept beside the sticker as "<id>.snd". */
  const keepSound = (m, au) => {
    const sid = m.key.id + '.snd'
    if (mediaStore.has(sid) || !au?.mediaKey) return
    mediaStore.set(sid, { jid: m.key.remoteJid, key: m.key, message: { audioMessage: { ...au, contextInfo: undefined } } })
    try { mcOnArrival({ ...m, key: { ...m.key, id: sid } }, 'audioMessage', au) } catch {}
  }
  const unwrapsToPtv = (message) => { let x = message; for (let i = 0; i < 6 && x; i++) { if (x.ptvMessage) return true; x = Object.values(x).find((v) => v?.message)?.message } return false }

  // View-once media: WhatsApp removes the file from its servers soon after it is opened, so the bytes are downloaded the
  // moment the message arrives and kept on this server (last 150 files). The app opens them like any other photo / video.
  const VO_DIR = path.join(dir, 'viewonce')
  const VO_MAX = 150
  const voPath = (mid) => path.join(VO_DIR, String(mid).replace(/[^A-Za-z0-9_-]/g, '_'))
  const saveViewOnce = async (m, inner) => {
    try {
      const type = ['imageMessage', 'videoMessage', 'audioMessage'].find((k) => inner[k])
      if (!type || !m.key?.id) return
      const f = voPath(m.key.id)
      if (fs.existsSync(f)) return
      const md = inner[type]
      if (type === 'videoMessage' && Number(md.fileLength) > 100 * 1048576) return
      let buf = null
      for (const wait of [0, 4_000, 30_000, 5 * 60_000]) {   // a line that broke must not lose it: it can be opened only once
        if (wait) await new Promise((r) => setTimeout(r, wait).unref?.())
        try { buf = await downloadMediaMessage({ key: m.key, message: { [type]: md } }, 'buffer', {}, { logger, reuploadRequest: session.sock?.updateMediaMessage }) } catch (e) { console.log(`[view-once] try again: ${e?.name || 'Error'}`) }
        if (buf?.length || fs.existsSync(f)) break
      }
      if (!buf?.length || fs.existsSync(f)) return
      fs.mkdirSync(VO_DIR, { recursive: true })
      fs.writeFileSync(f, buf)
      fs.writeFileSync(f + '.mime', md.mimetype || ({ imageMessage: 'image/jpeg', videoMessage: 'video/mp4', audioMessage: 'audio/ogg' })[type])
      fs.writeFileSync(f + '.json', JSON.stringify({ jid: m.key.remoteJid, who: m.key.participant || '', fromMe: !!m.key.fromMe,
        at: (Number(m.messageTimestamp) || Math.floor(Date.now() / 1000)) * 1000, kind: type }))
      const files = fs.readdirSync(VO_DIR).filter((n) => !n.endsWith('.mime') && !n.endsWith('.json')).map((n) => ({ n, t: fs.statSync(path.join(VO_DIR, n)).mtimeMs })).sort((a, b) => a.t - b.t)
      while (files.length > VO_MAX) { const o = files.shift().n; for (const x of [o, o + '.mime', o + '.json']) try { fs.unlinkSync(path.join(VO_DIR, x)) } catch {} }
    } catch (e) { console.log(`[view-once] not saved: ${e?.name || 'Error'}`) }
  }

  // ---- Call log + status log (shown in the app: Calls and Statuses screens) ----
  const CALLS_FILE = path.join(dir, 'calls.json')
  const STATUS_FILE = path.join(dir, 'statuses.json')
  const callLog = readJson(CALLS_FILE, [])       // [{ id, jid, at, video, group, state: ringing|missed|answered|rejected, secs }]
  let statusLog = readJson(STATUS_FILE, [])      // [{ id, jid, at, kind, text }]  (WhatsApp keeps a status 24 hours)
  const STATUS_KEEP = 24 * 3600_000, STATUS_DEL_KEEP = 2 * 24 * 3600_000   // a status its owner deleted stays 2 days
  // Blocked-contacts log: WhatsApp gives no block time, so we record when each number was FIRST SEEN blocked / unblocked.
  const BLOCKLOG_FILE = path.join(dir, 'blocklog.json')
  const blockLog = readJson(BLOCKLOG_FILE, {})   // jid -> { since, unblockedAt }
  const saveBlockLog = () => { try { writeSecure(BLOCKLOG_FILE, blockLog) } catch {} }
  const syncBlockLog = (list) => {
    const now = Date.now(); const cur = new Set(list)
    for (const j of cur) { const e = blockLog[j]; if (!e) blockLog[j] = { since: now }; else if (e.unblockedAt) { e.since = now; delete e.unblockedAt } }
    for (const [j, e] of Object.entries(blockLog)) if (!cur.has(j) && !e.unblockedAt) e.unblockedAt = now
    saveBlockLog()
  }
  const markBlocked = (jids, on) => {
    const now = Date.now()
    for (const j of jids) {
      const e = blockLog[j]
      if (on) { if (!e || e.unblockedAt || !e.since) blockLog[j] = { since: now } }
      else {
        if (e && !e.unblockedAt) e.unblockedAt = now; else if (!e) blockLog[j] = { since: 0, unblockedAt: now }
        photoStale(j)                                              // their photo may have changed meanwhile
      }
      profilePhotoCache.delete(j)
    }
    saveBlockLog()
  }
  const saveLogs = () => {
    try { writeSecure(CALLS_FILE, callLog) } catch {}
    try { writeSecure(STATUS_FILE, statusLog) } catch {}
  }
  const pruneStatuses = () => { const now = Date.now(); statusLog = statusLog.filter((x) => x.del ? now - x.del < STATUS_DEL_KEEP : now - x.at < STATUS_KEEP) }
  // a heart on a status: mine on somebody's, or somebody's on mine. True = it was one.
  // like: 1 = there is a heart, 0 = it was taken back (here or in WhatsApp), nothing = there never was one
  const likeSoon = new Map()   // my heart came before the status itself was read
  const statusLike = (m, r) => {
    const e = r?.key?.id && statusLog.find((x) => x.id === r.key.id)
    const text = String(r?.text || '').slice(0, 16), k = m.key || {}
    if (!e) {
      if (r?.key?.remoteJid !== 'status@broadcast') return false
      if (k.fromMe && r.key.id) { likeSoon.set(r.key.id, text ? 1 : 0); if (likeSoon.size > 200) likeSoon.delete(likeSoon.keys().next().value) }
      return true
    }
    if (k.fromMe) { if (!e.me) e.like = text ? 1 : 0 } else if (e.me) {
      const raw = k.participant || (k.remoteJid === 'status@broadcast' ? '' : k.remoteJid), who = raw && normJid(raw, k.participantAlt || k.remoteJidAlt)
      if (!who) return true
      const l = (e.likes || []).filter((x) => x.j !== who)
      if (text) l.unshift({ j: who, t: text, at: Date.now() })
      e.likes = l.slice(0, 300)
      if (m.pushName) { const ct = contactStore.get(who) || {}; if (!ct.notify) { ct.notify = String(m.pushName).slice(0, 80); contactStore.set(who, ct) } }
    }
    saveLogs(); saveChats()
    return true
  }
  // Who looked at my status: WhatsApp tells it with a "read" of each person. Who has read receipts off is never named, like in WhatsApp.
  const viewSoon = new Map()   // told before the status itself was here
  const statusViewed = (sid, raw, at) => {
    if (!sid || !raw) return
    const who = normJid(String(raw))
    if (!who || myIds().includes(who)) return
    const e = statusLog.find((x) => x.id === sid)
    if (!e) {
      const l = viewSoon.get(sid) || []
      if (l.length < 600) l.push([who, at])
      viewSoon.set(sid, l)
      if (viewSoon.size > 60) viewSoon.delete(viewSoon.keys().next().value)
      return
    }
    if (!e.me || (e.views || []).some((x) => x.j === who)) return
    e.views = [{ j: who, at: at || Date.now() }, ...(e.views || [])].slice(0, 1000)
    saveLogs(); saveChats()
  }
  // somebody took a status back: it is kept (and shown in "Deleted statuses")
  const statusDeleted = (sid, by) => {
    const e = statusLog.find((x) => x.id === sid && !x.me)
    if (!e || e.del) return
    if (by && normJid(String(by)) !== e.jid && !String(by).endsWith('@lid') && !e.jid.endsWith('@lid')) return
    e.del = Date.now()
    saveLogs(); saveChats()
  }
  const logCall = (c) => {
    if (!c?.id) return
    let e = callLog.find((x) => x.id === c.id)
    if (c.status === 'offer') {
      if (e) return
      const from = String(c.from || c.chatId || '')
      const jid = normJid(from, c.fromAlt || c.chatId || c.peerJid)
      e = { id: c.id, jid: jid || from, at: c.date ? new Date(c.date).getTime() : Date.now(), video: !!c.isVideo, group: !!c.isGroup, state: 'ringing', secs: 0 }
      callLog.unshift(e)
      if (callLog.length > 1000) callLog.length = 1000
    } else if (e) {
      if (c.status === 'accept') { e.state = 'answered'; e.acceptAt = Date.now() }
      else if (c.status === 'reject') e.state = 'rejected'
      else if (c.status === 'timeout') e.state = 'missed'
      else if (c.status === 'terminate') {
        if (e.state === 'ringing') e.state = 'missed'
        if (e.state === 'answered' && e.acceptAt) e.secs = Math.round((Date.now() - e.acceptAt) / 1000)
      }
    } else return
    saveLogs()
  }
  const logStatus = (m, posterRaw, poster) => {
    const id = m.key?.id
    if (!id || statusLog.some((x) => x.id === id)) return
    const jid = normJid(String(poster || posterRaw), posterRaw !== poster ? posterRaw : undefined)
    const inner = unwrap(m.message) || {}
    // a heart on a status, or only the keys for one, is not a status
    if (inner.reactionMessage || !Object.keys(inner).some((k) => k !== 'senderKeyDistributionMessage' && k !== 'messageContextInfo')) return
    const me = !!m.key.fromMe
    const kind = kindOf(inner)
    const text = String(getText(m) || inner.extendedTextMessage?.description || inner.extendedTextMessage?.title || '').slice(0, 1500)
    // no words and no picture: a notice between the phones (somebody was mentioned, a group was told ...), nothing to look at
    if (kind === 'text' && !text.trim()) return
    // a written status has its own colours and letters
    const et = inner.extendedTextMessage, argb = (v) => { const n = Number(v?.low ?? v); return Number.isFinite(n) && n !== 0 ? n >>> 0 : 0 }
    const look = kind === 'text' && et ? { ...(argb(et.backgroundArgb) ? { bg: argb(et.backgroundArgb) } : {}), ...(argb(et.textArgb) ? { fg: argb(et.textArgb) } : {}), ...(Number(et.font) > 0 ? { font: Number(et.font) } : {}) } : {}
    if (kind !== 'text') {
      keepMedia(jid, m, inner)
      const small = inner.imageMessage?.jpegThumbnail || inner.videoMessage?.jpegThumbnail   // seen at once, while the real one comes
      if (small?.length && !fs.existsSync(thPath(id))) thSave(id, small)
    }
    if (m.pushName && !me) {
      const ct = contactStore.get(jid) || {}
      if (!ct.notify) { ct.notify = String(m.pushName).slice(0, 80); contactStore.set(jid, ct) }
    }
    const at = (Number(m.messageTimestamp?.low ?? m.messageTimestamp) || Math.floor(Date.now() / 1000)) * 1000
    const heart = me ? undefined : likeSoon.get(id)
    likeSoon.delete(id)
    statusLog.unshift({ id, jid, at, kind, text, ...look, ...(heart !== undefined ? { like: heart } : {}), ...(me ? { me } : posterRaw && posterRaw !== jid ? { p: posterRaw } : {}) })
    pruneStatuses()
    if (statusLog.length > 300) statusLog.length = 300
    if (me) {
      for (const r of Array.isArray(m.userReceipt) ? m.userReceipt : []) { const t = r?.readTimestamp || r?.playedTimestamp; if (t) statusViewed(id, r.userJid, (Number(t?.low ?? t) || 0) * 1000) }   // an older one brings them along
      for (const [who, t] of viewSoon.get(id) || []) statusViewed(id, who, t)
    }
    viewSoon.delete(id)
    saveLogs(); saveChats()
    if (!me && alertOn(jid) && Date.now() - at < 10 * 60_000) fireAlert(jid, 'status').catch(() => {})   // only fresh statuses, not old ones replayed after a reconnect
  }

  // who has a status from the last 24 hours, and when the newest came (the ring around the photo: green = new, grey = watched)
  const freshStatusFrom = () => { const cut = Date.now() - 24 * 3600_000; const r = new Map(); for (const x of statusLog) if (!x.me && !x.del && x.at > cut && x.at > (r.get(x.jid) || 0)) r.set(x.jid, x.at); return r }
  /** The status privacy is read once from all synced settings (later changes come by themselves). false = not sure of it. */
  let reading = null
  let canSeePrivacy = false
  try { canSeePrivacy = fs.readFileSync(new URL('./node_modules/@whiskeysockets/baileys/lib/Utils/chat-utils.js', import.meta.url), 'utf8').includes('ZANE_STATUS_PRIVACY') } catch {}
  const readPrivacy = (sock) => {
    if (!canSeePrivacy) return false
    if (settings.privacyRead) return true
    return (reading ||= (async () => {
      try {
        const keys = sock.authState.keys
        await keys.set({ 'app-state-sync-version': Object.fromEntries(COLLECTIONS.map((c) => [c, null])) })
        // never longer than this: the status must not hang on it (it is tried again with the next one)
        await Promise.race([sock.resyncAppState(COLLECTIONS, true), new Promise((_, no) => setTimeout(() => no(new Error('slow')), 25_000).unref?.())])
        const got = await keys.get('app-state-sync-version', COLLECTIONS)
        if (!COLLECTIONS.every((c) => got?.[c])) return false
        settings.privacyRead = true; save()
        return true
      } catch { return false } finally { reading = null }
    })())
  }
  /** Posts to the owner's status for all saved contacts. While the privacy setting could not be read, only the people who
   *  write with this number get it, as before: never somebody it may be hidden from. */
  const sendStatus = async (sock, content) => {
    const me = jidNormalizedUser(sock.user.id), sure = await readPrivacy(sock)
    const all = sure ? audienceOf(contactStore, settings.statusPriv, (j) => lidToPn.get(j) || j) : settings.audience || []
    const list = [...new Set([me, ...all])]
    await sock.sendMessage('status@broadcast', content, { statusJidList: list, backgroundColor: '#128C7E', font: 2 })
    return { sent: list.length - 1, all: !!sure }
  }
  const dropMyStatus = (sid) => { const n = statusLog.length; statusLog = statusLog.filter((x) => !(x.me && x.id === sid)); if (statusLog.length !== n) saveLogs() }

  // The app keeps one request open while a chat is on the screen; it is answered the moment something changed
  // (a tick, a new message, typing), so nothing waits for the next poll.
  const chatWaiters = new Set()
  let wakeTimer = null
  const wakeChats = () => {
    if (wakeTimer || !chatWaiters.size) return
    wakeTimer = setTimeout(() => { wakeTimer = null; for (const w of [...chatWaiters]) w() }, 60)
  }
  let saveTimer = null
  const saveChats = () => {
    wakeChats()
    if (saveTimer) return
    saveTimer = setTimeout(() => {
      saveTimer = null
      try { writeSecure(CHATS_FILE, Object.fromEntries(chatStore)) } catch {}
      try { writeSecure(CONTACTS_FILE, Object.fromEntries(contactStore)) } catch {}
      try { fs.writeFileSync(MEDIA_FILE, JSON.stringify(Object.fromEntries(mediaStore), BufferJSON.replacer)) } catch {}
    }, 3000)
  }

  // Writes the chats / contacts / media list to disk right now (used just before a number is unlinked, so the copy is complete).
  const flushStores = () => {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null }
    try { writeSecure(CHATS_FILE, Object.fromEntries(chatStore)) } catch {}
    try { writeSecure(CONTACTS_FILE, Object.fromEntries(contactStore)) } catch {}
    try { fs.writeFileSync(MEDIA_FILE, JSON.stringify(Object.fromEntries(mediaStore), BufferJSON.replacer)) } catch {}
  }
  // Unlinking: keep a small copy (chats, saved photos, view-once) so they come back if this number links again.
  const wipeSession = () => { try { flushStores() } catch {} ; wipeKeepingArchive(dir, id) }

  // ---- Photos / voice / stickers kept on this server (survive a restart and a re-link; the chat list alone does not hold the bytes) ----
  const MC_DIR = path.join(dir, 'mcache')
  const MC_MAX = (+process.env.MEDIA_CACHE_MB || 300) * 1048576
  const stkIdx = new Map() // sticker list index: file key -> { at, hash } (null = not a sticker)
  const mcPath = (mid) => path.join(MC_DIR, String(mid).replace(/[^A-Za-z0-9_-]/g, '_'))
  const mcRead = (mid) => {
    try { const f = mcPath(mid); if (fs.existsSync(f)) return { buf: fs.readFileSync(f), mime: fs.readFileSync(f + '.mime', 'utf8') } } catch {}
    return null
  }
  const mcSave = (mid, buf, mime) => {
    try {
      if (!buf || !buf.length || buf.length > 40 * 1048576) return
      fs.mkdirSync(MC_DIR, { recursive: true })
      const f = mcPath(mid)
      fs.writeFileSync(f, buf); fs.writeFileSync(f + '.mime', mime || 'application/octet-stream')
      const files = fs.readdirSync(MC_DIR).filter((n) => !n.endsWith('.mime')).map((n) => ({ n, st: fs.statSync(path.join(MC_DIR, n)) })).sort((a, b) => a.st.mtimeMs - b.st.mtimeMs)
      let total = files.reduce((s, x) => s + x.st.size, 0)
      while (total > MC_MAX && files.length > 1) { const o = files.shift(); total -= o.st.size; for (const e of ['', '.mime']) try { fs.unlinkSync(path.join(MC_DIR, o.n + e)) } catch {} }
    } catch {}
  }
  // Small pictures shown in the chat before anything is opened: a video's first picture, a document's first page, a map.
  const TH_DIR = path.join(dir, 'thumbs')
  const thPath = (mid) => path.join(TH_DIR, String(mid).replace(/[^A-Za-z0-9_-]/g, '_') + '.jpg')
  let thSaves = 0
  const thSave = (mid, raw) => {
    try {
      const buf = typeof raw === 'string' ? Buffer.from(raw, 'base64') : raw && raw.length ? Buffer.from(raw) : null
      if (!buf || buf.length < 100 || buf.length > 300_000 || buf[0] !== 0xff || buf[1] !== 0xd8) return false
      fs.mkdirSync(TH_DIR, { recursive: true })
      fs.writeFileSync(thPath(mid), buf)
      if (++thSaves % 200 === 0) {
        const all = fs.readdirSync(TH_DIR).map((n) => ({ n, t: fs.statSync(path.join(TH_DIR, n)).mtimeMs })).sort((a, b) => b.t - a.t)
        for (const x of all.slice(1500)) fs.unlinkSync(path.join(TH_DIR, x.n))
      }
      return true
    } catch { return false }
  }
  // the sharp picture of a link lies on WhatsApp's server; the small one is shown until it is here. lp.p: 1 = small, 2 = sharp
  let linksBusy = 0
  const bigLink = (jid, m, lt) => {
    if (!lt.thumbnailDirectPath || !lt.mediaKey?.length || linksBusy >= 6) return
    linksBusy++
    downloadMediaMessage({ key: m.key, message: { extendedTextMessage: { thumbnailDirectPath: lt.thumbnailDirectPath, mediaKey: lt.mediaKey } } }, 'buffer', {}, { logger, reuploadRequest: session.sock?.updateMediaMessage })
      .then(async (b) => {
        if (b.length > 290_000 && sharp) b = await sharp(b).resize({ width: 700, withoutEnlargement: true }).jpeg({ quality: 80 }).toBuffer()
        const x = chatStore.get(jid)?.msgs?.find((y) => y.id === m.key.id)
        if (x?.lp && thSave(m.key.id, b)) { x.lp.p = 2; saveChats() }
      }).catch(() => {}).finally(() => { linksBusy-- })
  }
  // the card of a link the owner sends. A slow page never holds the message back for long.
  const linkOf = async (sock, text) => {
    const link = firstLink(text)
    if (!link) return null
    let t
    const i = await Promise.race([linkInfo(link), new Promise((ok) => { t = setTimeout(() => ok(null), 4500); t.unref?.() })])
    clearTimeout(t)
    if (!i) return null
    const out = { 'canonical-url': i.url, 'matched-text': link, title: i.title, description: i.description || undefined }
    let big = null
    if (i.pic && sharp) {
      try {
        big = await sharp(i.pic).resize({ width: 700, withoutEnlargement: true }).jpeg({ quality: 80 }).toBuffer()
        out.jpegThumbnail = await sharp(big).resize({ width: 192 }).jpeg({ quality: 70 }).toBuffer()
        if (sock.waUploadToServer) out.highQualityThumbnail = (await Promise.race([prepareWAMessageMedia({ image: big, jpegThumbnail: out.jpegThumbnail }, { upload: sock.waUploadToServer, mediaTypeOverride: 'thumbnail-link', logger }), new Promise((_, no) => setTimeout(() => no(new Error('late')), 5000).unref?.())])).imageMessage
      } catch {}
    }
    return { out, big }
  }
  let postersBusy = 0
  const posters = new Map()
  const makePoster = (mid) => new Promise((resolve) => {
    if (postersBusy >= 3) return resolve(null)
    postersBusy++
    const p = spawn(process.env.FFMPEG_PATH || 'ffmpeg', ['-hide_banner', '-v', 'error', '-nostdin', '-i', mcPath(mid), '-frames:v', '1', '-vf', "scale='min(480,iw)':-2", '-q:v', '4', '-f', 'mjpeg', 'pipe:1'], { stdio: ['ignore', 'pipe', 'ignore'] })
    const out = [], stop = setTimeout(() => p.kill('SIGKILL'), 15_000)
    p.stdout.on('data', (d) => out.push(d))
    const end = (ok) => { clearTimeout(stop); if (!resolve) return; postersBusy--; const r = resolve; resolve = null; const b = ok ? Buffer.concat(out) : null; if (b?.length) thSave(mid, b); r(b?.length ? b : null) }
    p.on('error', () => end(false)); p.on('close', (c) => end(c === 0))
  })
  /** Length of an Ogg sound in seconds (its last page says how many samples were played). */
  const oggSecs = (b) => { const i = b.lastIndexOf('OggS'); return i >= 0 && i + 14 <= b.length ? Math.max(1, Math.round(Number(b.readBigInt64LE(i + 6)) / 48000)) : 1 }
  // Stickers the owner saved: never cleaned away, first in the sticker tray, sent as real stickers (with their sound).
  const SV_DIR = path.join(dir, 'mystickers')
  const svRead = (mid) => {
    if (!/^sv-[a-f0-9]{32}(\.snd)?$/.test(String(mid))) return null
    try { const f = path.join(SV_DIR, String(mid).replace('.', '_')); return { buf: fs.readFileSync(f), mime: fs.readFileSync(f + '.mime', 'utf8') } } catch { return null }
  }
  const box = stickerBox(SV_DIR)   // favourites and the own packs
  const svList = () => box.favs()
  // New photos / voice / stickers / small videos are downloaded right away (a few at a time), not only when the app asks.
  let mcBusy = 0
  const mcQueue = []
  const mcPump = () => {
    while (mcBusy < 3 && mcQueue.length) {
      const job = mcQueue.shift()
      mcBusy++
      job().catch(() => {}).finally(() => { mcBusy--; mcPump() })
    }
  }
  // One download of a file at a time, whoever asks for it (the app often asks while it is on its way already). A line to WhatsApp that
  // stands still is given up: three of those used to hold back every file after them.
  const fetching = new Map()
  const fetchMedia = (mid) => {
    if (fetching.has(mid)) return fetching.get(mid)
    const p = (async () => {
      const x = mediaStore.get(mid)
      if (!x) return null
      const type = Object.keys(x.message)[0], md = x.message[type]
      if (type === 'videoMessage' && Number(md.fileLength) > 40 * 1048576) throw new Error('too_big')
      let stop
      const late = new Promise((_, no) => { stop = setTimeout(() => no(new Error('late')), 60_000) })
      const got = downloadMediaMessage({ key: x.key, message: x.message }, 'buffer', {}, { logger, reuploadRequest: session.sock?.updateMediaMessage })
      got.catch(() => {})
      const buf = await Promise.race([got, late]).finally(() => clearTimeout(stop))
      const mime = md.mimetype || ({ imageMessage: 'image/jpeg', videoMessage: 'video/mp4', audioMessage: 'audio/ogg', stickerMessage: 'image/webp' })[type] || 'application/octet-stream'
      mcSave(mid, buf, mime)
      return { buf, mime }
    })()
    fetching.set(mid, p)
    p.catch(() => {}).finally(() => fetching.delete(mid))
    return p
  }
  const mcOnArrival = (m, type, md) => {
    const mid = m.key?.id, status = m.key?.remoteJid === 'status@broadcast'
    if (!mid || fs.existsSync(mcPath(mid)) || mcQueue.length > (status ? 250 : 60)) return
    const ts = Number(m.messageTimestamp?.low ?? m.messageTimestamp) || 0
    const voice = type === 'audioMessage'
    // The admin's chat view needs the bytes on disk to open a voice note or a video later (also after the plan ends and the
    // bot is offline). So keep them for a wide window, not only the 10 minutes an image got; voice notes are tiny, keep them longest.
    const windowSec = status ? 86400 : voice ? 7 * 86400 : 6 * 3600
    if (ts && Date.now() / 1000 - ts > windowSec) return
    if (type === 'documentMessage' || (Number(md.fileLength) || 0) > (status ? 25 : voice ? 16 : 25) * 1048576) return
    mcQueue.push(() => fetchMedia(mid))
    mcPump()
  }
  /** Somebody looks at this status: the next three of the same person are made ready. */
  const nextStatuses = (mid) => {
    const e = statusLog.find((x) => x.id === mid)
    if (!e) return
    const l = statusLog.filter((x) => x.jid === e.jid && x.at >= e.at && x.id !== mid && x.kind !== 'text').sort((a, b) => a.at - b.at).slice(0, 3)
    for (const x of l.reverse()) if (mediaStore.has(x.id) && !fetching.has(x.id) && !fs.existsSync(mcPath(x.id))) mcQueue.unshift(() => fetchMedia(x.id))
    mcPump()
  }

  // Gives back the chats / photos / view-once of an earlier link of this same number (once, when it connects again).
  let archiveBack = false
  const restoreFromArchive = () => {
    if (archiveBack || !hasArchive(id)) return
    archiveBack = true
    try {
      const ac = archiveJson(id, 'chats.json')
      for (const [j, c] of Object.entries(ac || {})) {
        const cur = chatStore.get(j)
        if (!cur) { chatStore.set(j, { ...c, unread: 0 }); continue }
        keepTicks(cur.msgs, c.msgs)
        const seen = new Set((cur.msgs || []).map((x) => x.id))
        cur.msgs = [...(c.msgs || []).filter((x) => !seen.has(x.id)), ...(cur.msgs || [])].sort((a, b) => (a.at || 0) - (b.at || 0)).slice(-MSG_MAX)
        if (!cur.name && c.name) cur.name = c.name
      }
      for (const [j, c] of Object.entries(archiveJson(id, 'contacts.json') || {})) contactStore.set(j, { ...c, ...(contactStore.get(j) || {}) })
      try {
        const raw = archiveRaw(id, 'media.json')
        if (raw) for (const [k, v] of Object.entries(JSON.parse(raw, BufferJSON.reviver))) if (!mediaStore.has(k)) mediaStore.set(k, v)
      } catch {}
      const ids = new Set(callLog.map((x) => x.id))
      for (const x of archiveJson(id, 'calls.json') || []) if (!ids.has(x.id)) callLog.push(x)
      callLog.sort((a, b) => (b.at || 0) - (a.at || 0))
      const sids = new Set(statusLog.map((x) => x.id))
      statusLog = [...statusLog, ...(archiveJson(id, 'statuses.json') || []).filter((x) => !sids.has(x.id))].sort((a, b) => (b.at || 0) - (a.at || 0))
      restoreFiles(dir, id)
      saveChats(); saveLogs()
      dropArchive(id)
      console.log(`[${id}] chats and files from the earlier link are back`)
    } catch (e) { console.log(`[${id}] archive restore failed: ${e?.name || 'Error'}`) }
  }

  const myIds = () => {
    const u = session.sock?.user
    return u ? [jidNormalizedUser(u.id), u.lid ? jidNormalizedUser(u.lid) : null].filter(Boolean) : []
  }
  const isPn = (j) => typeof j === 'string' && j.endsWith('@s.whatsapp.net')
  const gate = groupGate({ sock: () => session.sock, mine: myIds, num, changed: () => wakeChats() })   // who may write in a group
  /** One key per person: @lid chats are moved to the phone-number jid when we know it. */
  const normJid = (jid, alt) => {
    if (!jid) return jid
    jid = jidNormalizedUser(jid)
    if (jid.endsWith('@lid')) {
      const me = myIds()
      if (me[1] === jid) return me[0]
      // A message sent from the owner's phone can carry the OWNER's number as the "other id" of the chat. Taking it put
      // that message into the chat with oneself, so it was missing from the right chat.
      const other = (p) => p && p !== me[0] && p !== id + '@s.whatsapp.net'
      const given = isPn(alt) ? jidNormalizedUser(alt) : ''
      const pn = other(given) ? given : lidToPn.get(jid)
      if (other(pn)) { lidToPn.set(jid, pn); return pn }
      lidToPn.delete(jid)
    }
    return jid
  }
  /** A @lid chat that we now know the number of: join it into the number chat. */
  // Two copies of the same sent message: the higher delivery state stays (it went back from two ticks to one before).
  const keepTicks = (keep, other) => {
    const st = new Map((other || []).filter((x) => x.fromMe && x.st).map((x) => [x.id, x.st]))
    for (const x of keep || []) if (x.fromMe && (st.get(x.id) || 0) > (x.st || 0)) x.st = st.get(x.id)
  }
  const mergeLid = (lid, pn) => {
    const old = chatStore.get(lid)
    if (!old) return
    chatStore.delete(lid)
    const c = chatStore.get(pn)
    if (!c) { chatStore.set(pn, { ...old, jid: pn }); return }
    keepTicks(c.msgs, old.msgs)
    const seen = new Set(c.msgs.map((x) => x.id))
    c.msgs = [...c.msgs, ...old.msgs.filter((x) => !seen.has(x.id))].sort((x, y) => x.at - y.at).slice(-MSG_MAX)
    c.unread = (c.unread || 0) + (old.unread || 0)
    if (old.at > c.at) { c.at = old.at; c.last = old.last; c.fromMe = old.fromMe }
    if (!c.name) c.name = old.name
  }
  const addContact = (ct) => {
    if (!ct) return
    let id = ct.id ? jidNormalizedUser(ct.id) : null
    const pn = [ct.phoneNumber, ct.jid, id].find(isPn)
    const lid = [ct.lid, id].find((j) => j && j.endsWith('@lid'))
    if (lid && pn) { lidToPn.set(jidNormalizedUser(lid), jidNormalizedUser(pn)); mergeLid(jidNormalizedUser(lid), jidNormalizedUser(pn)) }
    id = pn ? jidNormalizedUser(pn) : id
    if (!id || id.endsWith('@broadcast') || id.endsWith('@newsletter')) return
    const c = contactStore.get(id) || {}
    if (ct.name) c.name = String(ct.name).slice(0, 80)                       // the name saved in the phone
    if (ct.notify) c.notify = String(ct.notify).slice(0, 80)                 // their own WhatsApp name
    if (!c.notify && ct.verifiedName) c.notify = String(ct.verifiedName).slice(0, 80)
    if (id.endsWith('@g.us') && ct.subject) c.name = String(ct.subject).slice(0, 80)
    if (lid) c.lid = jidNormalizedUser(lid)
    contactStore.set(id, c)
    saveChats()
  }

  const kindOf = (inner) => inner.imageMessage ? 'image' : inner.videoMessage ? 'video' : inner.audioMessage ? 'audio' : (inner.stickerMessage ? 'sticker' : (inner.documentMessage ? 'document'
    : inner.locationMessage || inner.liveLocationMessage ? 'location'
    : inner.contactMessage || inner.contactsArrayMessage ? 'contact'
    : inner.pollCreationMessage || inner.pollCreationMessageV2 || inner.pollCreationMessageV3 ? 'poll' : 'text'))
  // The status somebody was mentioned in, looked up each time: it can come after the notice, and it is over after a day.
  // An app that does not know "ms" shows it as a photo / video with the words under it; a newer one opens the status itself.
  const mentioned = new Map()   // message id -> status id, so that the picture opens under the id of the message
  const withStatus = (x) => {
    if (!x.ms) return x
    mentioned.set(x.id, x.ms)
    if (mentioned.size > 500) mentioned.delete(mentioned.keys().next().value)
    const st = statusLog.find((y) => y.id === x.ms && !y.del && Date.now() - y.at < STATUS_KEEP)
    if (!st) return x
    return { ...x, msj: st.jid, msk: st.kind, ...(st.text ? { mst: st.text.slice(0, 300) } : {}), ...(st.me ? { msm: true } : {}),
      ...(['image', 'video'].includes(st.kind) ? { kind: st.kind, caption: x.text } : { text: x.text + (st.text ? '\n\n' + st.text.slice(0, 700) : '') }) }
  }
  /** history = true for old messages from the phone (no unread count). */
  let emptyLogs = 0
  // Raises the delivery state of one of our own messages (never lowers it). 2 sent, 3 delivered, 4 read (5 played = read).
  // A delivered / read receipt can arrive BEFORE the message itself is recorded (the app's own send is recorded only after
  // WhatsApp answered). It was dropped then, so the message stayed on one tick for ever. Remember it and apply it on record.
  const pendingSt = new Map()
  // when it was delivered / seen / played, for "Message info". Only times learnt from a receipt: nothing is guessed for old messages.
  const pendingAt = new Map()
  const stamp = (o, n, at) => {
    let set = false
    if (n >= 3 && !o.dt) { o.dt = at; set = true }
    if (n >= 4 && !o.rt) { o.rt = at; set = true }
    return set
  }
  // one receipt of one message; `more` = { at, played, who (the group member) }
  const setMsgStatus = (jid, id, st, alt, more = {}) => {
    try {
      const n = Number(st) >= 5 ? 4 : Number(st)
      if (!(n >= 2) || !jid || !id) return
      const nj = normJid(jid, alt)
      const c = chatStore.get(nj)
      let x = c?.msgs?.find((y) => y.id === id)
      // the receipt can name the chat by another id (@lid) than the one the message is kept under
      if (!x) for (const o of chatStore.values()) { x = o.msgs?.slice(-60).find((y) => y.id === id && y.fromMe); if (x) break }
      const at = more.at || Date.now()
      if (x && x.fromMe) {
        let changed = stamp(x, n, at)
        if (more.played && !x.pt) { x.pt = at; changed = true }
        if (more.who && nj.endsWith('@g.us')) {
          const who = normJid(more.who)
          x.by = x.by || {}
          if (x.by[who] || Object.keys(x.by).length < 300) {
            const b = x.by[who] || (x.by[who] = { n: chatName(who) })
            if (stamp(b, n, at)) changed = true
          }
        }
        if (n > (x.st || 0)) { x.st = n; changed = true }
        if (changed) saveChats()
        return
      }
      const k = nj + '|' + id
      const p = pendingAt.get(k) || {}
      const early = more.played && !p.pt
      if (early) p.pt = at
      if (stamp(p, n, at) || early) { pendingAt.set(k, p); if (pendingAt.size > 500) pendingAt.delete(pendingAt.keys().next().value) }
      if (n > (pendingSt.get(k) || 0)) {
        pendingSt.set(k, n)
        if (pendingSt.size > 500) pendingSt.delete(pendingSt.keys().next().value)
      }
    } catch {}
  }
  // ---- reactions: msg.re = { me | jid: { e: emoji, n: name } } ----
  const setReaction = (jid, mid, who, emoji, name) => {
    const x = chatStore.get(jid)?.msgs?.find((y) => y.id === mid)
    if (!x) return false
    const re = { ...(x.re || {}) }
    const e = String(emoji || '').slice(0, 24)
    if ((re[who]?.e || '') === e) return true
    if (e) re[who] = { e, ...(name ? { n: String(name).slice(0, 60) } : {}) }; else delete re[who]
    if (Object.keys(re).length > 300) return true
    if (Object.keys(re).length) x.re = re; else delete x.re
    saveChats()
    return true
  }
  const reactorOf = (key, chat) => key?.fromMe ? 'me' : normJid(key?.participant || key?.remoteJid || chat, key?.participantAlt || key?.remoteJidAlt)
  const recordReaction = (m, r) => {
    const jid = normJid(m.key.remoteJid, m.key.remoteJidAlt)
    const who = reactorOf(m.key, jid)
    setReaction(jid, r?.key?.id, who, r?.text, who === 'me' ? '' : contactStore.get(who)?.name || m.pushName || contactStore.get(who)?.notify)
  }
  // A chat known only by its hidden id: ask for the number once, then both halves become one chat.
  const lidAsked = new Set()
  const findNumber = async (lid) => {
    if (lidAsked.has(lid)) return
    lidAsked.add(lid)
    try {
      const pn = await session.sock?.signalRepository?.lidMapping?.getPNForLID?.(lid)
      if (isPn(pn) && jidNormalizedUser(pn) !== myIds()[0]) addContact({ id: jidNormalizedUser(pn), lid })
      else setTimeout(() => lidAsked.delete(lid), 10 * 60_000).unref?.()
    } catch { lidAsked.delete(lid) }
  }
  // A message that arrived but cannot be read yet. WhatsApp sends it again; when that takes longer the chat says so, instead of nothing.
  const waitingFor = (m) => {
    if (m.message || !m.key?.id || !(m.messageStubType === 2 || m.key.isViewOnce)) return
    setTimeout(() => recordMsg({ ...m, messageStubType: undefined, message: { conversation: m.key.isViewOnce ? '👁️ View once. Open it on your phone.' : '⏳ Waiting for this message. Open WhatsApp on your phone.' }, waiting: true }, m.pushName), m.key.isViewOnce ? 3000 : 20_000).unref?.()
    // still not here: the owner's own phone is asked for it, again later when it was off. (Not for "view once": WhatsApp keeps those on the phone.)
    if (m.key.isViewOnce) return
    const jid = normJid(m.key.remoteJid, m.key.remoteJidAlt), open = () => chatStore.get(jid)?.msgs?.some((x) => x.id === m.key.id && x.ph)
    for (const min of [.5, 5, 70, 360]) setTimeout(() => { if (open() && session.status === 'connected') session.sock?.requestPlaceholderResend?.({ remoteJid: m.key.remoteJid, fromMe: !!m.key.fromMe, id: m.key.id, participant: m.key.participant }, m).catch(() => {}) }, min * 60_000).unref?.()
  }
  // A copy is left out. Only when the message it belongs to never came (some seconds later still nothing) it takes its place, so no photo is lost.
  const alone = new Set()
  const isCopy = (m, there, go) => {
    const of = copyOf(m?.message)
    if (!of || alone.has(m.key?.id)) return false
    if (!there(of)) setTimeout(() => { if (there(of) || stopped) return; if (alone.size > 500) alone.clear(); alone.add(m.key?.id); try { go() } catch {} }, 8000).unref?.()
    return true
  }
  const recordMsg = (m, nameHint, history = false) => {
    try {
      const raw = m.key?.remoteJid
      if (!raw || raw === 'status@broadcast' || raw.endsWith('@newsletter') || raw.endsWith('@broadcast')) return
      const jid = normJid(raw, m.key.remoteJidAlt)
      if (isCopy(m, (id) => chatStore.get(jid)?.msgs?.some((x) => x.id === id), () => recordMsg(m, nameHint, history))) return
      if (raw !== jid && raw.endsWith('@lid')) mergeLid(jidNormalizedUser(raw), jid)
      const inner = unwrap(m.message || undefined); if (!inner) return
      if (inner.reactionMessage) return statusLike(m, inner.reactionMessage) ? undefined : recordReaction(m, inner.reactionMessage)
      if (inner.protocolMessage) return
      if (jid.endsWith('@lid')) findNumber(jid)
      const fromMe = !!m.key.fromMe, men = mentionOf(m.message)
      const kind = kindOf(inner)
      const vo = kind !== 'text' && isViewOnce(m.message, inner)
      let text = getText(m)
      if (!text && kind !== 'text') text = ({ image: '📷 Photo', video: '🎥 Video', audio: '🎤 Voice', sticker: '🖼️ Sticker', document: '📄 File', location: '📍 Location', contact: '👤 Contact', poll: '📊 Poll' })[kind] || ''
      if (men) text = '🟢 ' + (fromMe ? 'You mentioned ' + (jid.endsWith('@g.us') ? 'this group' : 'them') : 'Mentioned ' + (jid.endsWith('@g.us') ? 'this group' : 'you')) + ' in a status'
      if (!text) text = otherText(inner)
      if (!text) {
        // diagnostics: a message that arrives but shows nothing (for example a view-once photo WhatsApp did not send to this linked device)
        if (emptyLogs++ < 60) console.log(`[empty-msg] wrapper=${Object.keys(m.message || {}).join(',')} inner=${Object.keys(inner).join(',')} stub=${m.messageStubType || ''}`)
        return
      }
      const c = chatStore.get(jid) || { jid, name: '', at: 0, unread: 0, last: '', fromMe: false, msgs: [] }
      // the sender's own WhatsApp name – only from THEIR messages (a message from you carries YOUR name)
      if (nameHint && !fromMe && !jid.endsWith('@g.us')) {
        const ct = contactStore.get(jid) || {}
        if (ct.notify !== nameHint) { ct.notify = String(nameHint).slice(0, 80); contactStore.set(jid, ct) }
      }
      const wait = c.msgs.findIndex((x) => x.id === m.key.id && x.ph)
      const late = wait >= 0 && !m.waiting
      if (late) { c.msgs.splice(wait, 1); history = true }   // the real message is here now
      if (c.msgs.some((x) => x.id === m.key.id)) { if (fromMe) setMsgStatus(raw, m.key.id, m.status, m.key.remoteJidAlt); return }
      const at = (Number(m.messageTimestamp?.low ?? m.messageTimestamp) || Math.floor(Date.now() / 1000)) * 1000
      // the copy recorded when the app sent it (id "app...") and WhatsApp's echo of the same message are ONE message
      if (fromMe && !String(m.key.id).startsWith('app')) {
        const dup = c.msgs.find((x) => x.fromMe && String(x.id).startsWith('app') && x.text === String(text).slice(0, 2000) && Math.abs(x.at - at) < 60_000)
        if (dup) { dup.id = m.key.id; const pd = pendingSt.get(jid + '|' + m.key.id) || 0; if (pd > (dup.st || 0)) dup.st = pd; Object.assign(dup, pendingAt.get(jid + '|' + m.key.id)); return }
      }
      if (!fromMe && !history) { lastIn.set(jid, Date.now()); actNow.delete(jid) }
      countMsg(m.key.id, jid, at, fromMe, kind)
      let who = ''
      if (jid.endsWith('@g.us') && !fromMe) {
        const pj = normJid(m.key.participant, m.key.participantAlt)
        who = (pj && (contactStore.get(pj)?.name || m.pushName || contactStore.get(pj)?.notify)) || ''
      }
      // also one that came late, or while the bot was off: WhatsApp keeps the file only for some days
      if (vo && (!history || late || Date.now() - at < 7 * 86400_000)) saveViewOnce(m, inner)
      const msg = { id: m.key.id, text: String(text).slice(0, 5000), at, fromMe, kind, who, rj: raw, ...(men ? { ms: men.sid } : {}), ...(m.waiting ? { ph: true } : {}), ...(vo ? { vo: true } : {}), ...(m.key.participant ? { part: m.key.participant } : {}) }
      // delivery state of our own messages: 2 sent, 3 delivered, 4 read (later raised by messages.update / receipts)
      if (fromMe) {
        let st0 = Number(m.status) > 0 ? Number(m.status) : (history ? 0 : 2)
        st0 = Math.max(st0 >= 5 ? 4 : st0, pendingSt.get(jid + '|' + m.key.id) || 0)
        if (st0 > 0) msg.st = st0
        Object.assign(msg, pendingAt.get(jid + '|' + m.key.id))
      }
      {
        const ci = (inner.extendedTextMessage || inner[kind + 'Message'] || {}).contextInfo
        if (ci?.stanzaId && ci.quotedMessage) {
          const qi = unwrap(ci.quotedMessage) || {}
          const qk = kindOf(qi)
          const qt = String(getText({ message: ci.quotedMessage }) || ({ image: '📷 Photo', video: '🎥 Video', audio: '🎤 Voice', sticker: '🖼️ Sticker', document: '📄 File', location: '📍 Location', contact: '👤 Contact', poll: '📊 Poll' })[qk] || '').slice(0, 1500)
          if (qt) msg.q = { id: ci.stanzaId, text: qt, ...(qk && qk !== 'text' ? { k: qk } : {}), mine: ci.participant ? myIds().includes(jidNormalizedUser(ci.participant)) : false }
        }
      }
      // a link with its picture and title, as the sender's WhatsApp made it
      const lt = kind === 'text' && !vo ? inner.extendedTextMessage : null
      if (lt?.title && (lt.matchedText || firstLink(text))) {
        msg.lp = { u: String(lt.matchedText || firstLink(text)).slice(0, 2000), t: String(lt.title).slice(0, 200), ...(lt.description ? { d: String(lt.description).slice(0, 300) } : {}) }
        if (thSave(m.key.id, lt.jpegThumbnail)) msg.lp.p = 1
        if (!history || Date.now() - at < 3 * 86400_000) bigLink(jid, m, lt)
      }
      if (kind !== 'text') {
        keepMedia(jid, m, inner)
        const md = inner[kind + 'Message']
        if (md?.seconds) msg.secs = md.seconds
        if (md?.ptt) msg.ptt = true
        if (md?.fileName) msg.file = String(md.fileName).slice(0, 80)
        if (Number(md?.fileLength) > 0) msg.size = Number(md.fileLength)
        if (Number(md?.width) > 0 && Number(md?.height) > 0) { msg.w = Number(md.width); msg.h = Number(md.height) }
        if (md?.pageCount) msg.pages = Number(md.pageCount)
        if (md?.gifPlayback) msg.gif = true
        if (kind === 'document') { if (!msg.file && md?.title) msg.file = String(md.title).slice(0, 80); msg.mime = String(md?.mimetype || '').slice(0, 80) }
        if (kind === 'video' && unwrapsToPtv(m.message)) msg.ptv = true
        if (['video', 'document', 'location'].includes(kind) && thSave(m.key.id, md?.jpegThumbnail || inner.liveLocationMessage?.jpegThumbnail)) msg.th = true
        // a sound sticker: the sound lives inside the sticker
        if (kind === 'sticker' && md?.audioMessage) {
          msg.snd = Number(md.audioMessage.seconds) || 1
          keepSound(m, md.audioMessage)
        }
        const lo = inner.locationMessage || inner.liveLocationMessage
        if (lo) msg.loc = { la: Number(lo.degreesLatitude) || 0, lo: Number(lo.degreesLongitude) || 0, ...(lo.name ? { n: String(lo.name).slice(0, 120) } : {}), ...(lo.address ? { a: String(lo.address).slice(0, 200) } : {}), ...(inner.liveLocationMessage ? { live: true } : {}) }
        if (kind === 'contact') {
          const cs = inner.contactMessage ? [inner.contactMessage] : inner.contactsArrayMessage?.contacts || []
          msg.ct = cs.slice(0, 5).map((x) => ({ n: String(x?.displayName || '').slice(0, 80), p: (/waid=(\d{6,15})/.exec(x?.vcard || '')?.[1] || (/TEL[^:\n]*:([^\r\n]+)/.exec(x?.vcard || '')?.[1] || '').replace(/[^\d+]/g, '')).slice(0, 20) }))
          if (cs.length > 5) msg.ctMore = cs.length - 5
        }
        const po = inner.pollCreationMessage || inner.pollCreationMessageV2 || inner.pollCreationMessageV3
        if (po) msg.poll = { q: String(po.name || '').slice(0, 300), o: (po.options || []).slice(0, 12).map((x) => String(x?.optionName || '').slice(0, 100)) }
        // the caption is the text; "📷 Photo" style labels are not shown under a photo
        msg.caption = (md?.caption || '').slice(0, 2000)
      }
      for (const r of Array.isArray(m.reactions) ? m.reactions : []) {         // old messages bring their reactions along
        if (!r?.text) continue
        const w = reactorOf(r.key, jid)
        ;(msg.re ||= {})[w] = { e: String(r.text).slice(0, 24), ...(w !== 'me' && contactStore.get(w)?.name ? { n: contactStore.get(w).name } : {}) }
      }
      c.msgs.push(msg)
      c.msgs.sort((x, y) => x.at - y.at)
      if (c.msgs.length > MSG_MAX) c.msgs = c.msgs.slice(-MSG_MAX)
      const lastM = c.msgs[c.msgs.length - 1]
      c.last = (lastM.who ? lastM.who + ': ' : '') + lastM.text.slice(0, 120); c.at = lastM.at; c.fromMe = lastM.fromMe
      if (fromMe && !history) c.unread = 0                     // you replied from the phone = read
      else if (!fromMe && !history) c.unread = (c.unread || 0) + 1
      chatStore.set(jid, c)
      if (!history) { if (fromMe) push.read(jid); else if (!m.waiting) push.message(jid, at) } else if (late && !fromMe && c.unread) push.message(jid, Date.now())
      if (chatStore.size > CHAT_MAX) {   // drop the oldest chat
        let oldK = null, oldAt = Infinity
        for (const [k, v] of chatStore) if (v.at < oldAt) { oldAt = v.at; oldK = k }
        if (oldK) chatStore.delete(oldK)
      }
      saveChats()
    } catch {}
  }
  // ---- Edited messages: the earlier text stays on the message (msg.hist), the new text replaces it ----
  const applyEdit = (key, newMessage) => {
    try {
      if (!key?.id || !newMessage) return
      const raw = key.remoteJid
      if (!raw || raw === 'status@broadcast') return
      const jid = normJid(raw, key.remoteJidAlt)
      const c = chatStore.get(jid)
      const msg = c?.msgs?.find((x) => x.id === key.id)
      if (!msg) return
      const nt = String(getText({ message: unwrap(newMessage) }) || '').slice(0, 2000)
      if (!nt) return
      const field = msg.kind && msg.kind !== 'text' ? 'caption' : 'text'
      const old = String(msg[field] || '')
      if (old === nt) return
      msg.hist = [...(Array.isArray(msg.hist) ? msg.hist : []), { text: old, at: Date.now() }].slice(-10)
      msg[field] = nt
      msg.edited = Date.now()
      const lastM = c.msgs[c.msgs.length - 1]
      if (lastM === msg && field === 'text') c.last = (lastM.who ? lastM.who + ': ' : '') + nt.slice(0, 120)
      saveChats()
      if (!msg.fromMe && chatWatched(jid)) fireChatAlert(jid, 'edit', `"${old.slice(0, 80)}" → "${nt.slice(0, 80)}"`).catch(() => {})
    } catch {}
  }
  // ---- Deleted messages: the text of every message is kept on disk (7 days), so a message that is deleted
  // later is still found after a server restart. Every deleted message goes into deleted.json (shown in the app). ----
  const DELETED_FILE = path.join(dir, 'deleted.json')
  const MSGCACHE_FILE = path.join(dir, 'msgcache.json')
  // Be tolerant of data written by older builds. A malformed legacy file must not
  // make s.deleted() throw and break the entire /api/deleted response.
  const deletedRaw = readJson(DELETED_FILE, [])
  const deletedLog = Array.isArray(deletedRaw) ? deletedRaw.filter((x) => x && typeof x === 'object') : []
  const msgCacheRaw = readJson(MSGCACHE_FILE, {})
  const msgCache = new Map(Object.entries(msgCacheRaw && typeof msgCacheRaw === 'object' && !Array.isArray(msgCacheRaw) ? msgCacheRaw : {}))
  // Keep the most recent records only, and normalise optional legacy fields.
  for (const e of deletedLog) {
    if (!e.who) e.who = e.participant || e.sender || e.from || e.jid || ''
    if (!e.kind) e.kind = 'text'
    if (!Number.isFinite(Number(e.at))) e.at = Number(e.sentAt) || 0
    if (typeof e.text !== 'string') e.text = ''
  }
  if (deletedLog.length > 400) deletedLog.length = 400
  let cacheTimer = null
  const saveCacheSoon = () => {
    if (cacheTimer) return
    cacheTimer = setTimeout(() => {
      cacheTimer = null
      const cut = Date.now() - 7 * 86400_000
      for (const [k, v] of msgCache) { if (v.at < cut || msgCache.size > 4000) msgCache.delete(k); else break }
      try { writeSecure(MSGCACHE_FILE, Object.fromEntries(msgCache)) } catch {}
    }, 20_000)
  }
  const describeMsg = (m) => {
    const inner = unwrap(m.message) || {}
    const kind = kindOf(inner)
    const text = String(getText(m) || inner.imageMessage?.caption || inner.videoMessage?.caption || '').slice(0, 1500)
    const raw = m.key.participantAlt || m.key.participant || m.key.remoteJidAlt || m.key.remoteJid
    return { jid: m.key.remoteJid, who: normJid(String(raw), m.key.participantAlt || m.key.remoteJidAlt), name: m.pushName || '', kind, text }
  }
  const cacheMsg = (m) => {
    try {
      const mid = m.key?.id; if (!mid) return
      const d = describeMsg(m)
      if (!d.text && d.kind === 'text') return
      msgCache.set(mid, { ...d, at: Date.now() })
      saveCacheSoon()
    } catch {}
  }
  const logDeleted = (mid, d, sentAt) => {
    try {
      deletedLog.unshift({ id: mid, jid: d.jid, who: d.who, name: d.name || '', sentAt: sentAt || 0, at: Date.now(), kind: d.kind, text: d.text || '', group: String(d.jid).endsWith('@g.us') })
      if (deletedLog.length > 400) deletedLog.length = 400
      writeSecure(DELETED_FILE, deletedLog)
    } catch {}
  }

  // ---- "Delete for me": the owner's own deletes on the phone reach this linked device as messages.delete (only the id).
  // What the message said is taken from the kept chat. A message the bot never got cannot be shown. ----
  const FORME_FILE = path.join(dir, 'deletedme.json')
  let forMeLog = (() => { const x = readJson(FORME_FILE, []); return Array.isArray(x) ? x.filter((e) => e && typeof e === 'object' && e.id) : [] })()
  // Deleted before the bot was linked: the phone still names those messages when the bot is linked, but not what they said.
  // If somebody answered one of them, the answer carries a copy of it: that copy is shown. Ids wait here until the chats have arrived.
  const forMeWait = new Map()
  const quotedCopy = (jid, id) => {
    const m = chatStore.get(jid)?.msgs?.find((x) => x.q?.id === id && x.q.text)
    return m ? { text: m.q.text, at: m.at, kind: 'text', quote: true } : null
  }
  const retryForMe = () => { if (forMeWait.size) logForMe([...forMeWait.values()]) }
  const logForMe = (keys) => {
    let added = 0
    for (const k of Array.isArray(keys) ? keys : []) {
      if (!k?.id || !k.remoteJid || k.remoteJid === 'status@broadcast' || forMeLog.some((e) => e.id === k.id)) continue
      const jid = normJid(k.remoteJid)
      const kept = chatStore.get(jid)?.msgs?.find((x) => x.id === k.id), old = kept ? null : msgCache.get(k.id)
      const copy = kept || old ? null : quotedCopy(jid, k.id)
      if (!kept && !old && !copy) {
        forMeWait.set(k.id, { id: k.id, remoteJid: k.remoteJid, fromMe: k.fromMe })
        if (forMeWait.size > 5000) forMeWait.delete(forMeWait.keys().next().value)
        continue
      }
      forMeWait.delete(k.id)
      if (copy) {
        forMeLog.push({ id: k.id, jid, me: !!k.fromMe, from: '', kind: 'text', quote: true, text: String(copy.text).slice(0, 5000), sentAt: 0, at: copy.at })
        added++
        continue
      }
      const kind = kept?.kind || old?.kind || 'text'
      const text = kept ? (kind === 'text' || !('caption' in kept) ? kept.text : kept.caption || (['location', 'contact', 'poll'].includes(kind) ? kept.text : '')) : old.text
      forMeLog.unshift({ id: k.id, jid, me: kept ? !!kept.fromMe : !!k.fromMe, from: String(kept?.who || old?.name || '').slice(0, 80), kind, text: String(text || '').slice(0, 5000), sentAt: kept?.at || old?.at || 0, at: Date.now() })
      added++
    }
    if (!added) return
    forMeLog.sort((x, y) => y.at - x.at)
    if (forMeLog.length > 400) forMeLog.length = 400
    try { writeSecure(FORME_FILE, forMeLog) } catch {}
  }

  const chatName = (jid) => {
    if (typeof jid !== 'string' || !jid) return 'Unknown'
    if (myIds().includes(jid)) return 'You (message yourself)'
    let ct = contactStore.get(jid)
    // The same person can be stored twice: once under the phone number and once under the @lid id. Use both, so a saved
    // name that arrived on the other id still shows.
    if (!jid.endsWith('@g.us')) {
      const other = jid.endsWith('@lid') ? contactStore.get(lidToPn.get(jid) || '') : (ct?.lid ? contactStore.get(ct.lid) : null)
      if (other) ct = { ...other, ...ct, name: ct?.name || other.name, notify: ct?.notify || other.notify }
    }
    if (ct?.name) return ct.name                                // saved name, like in the phone
    if (jid.endsWith('@g.us')) return chatStore.get(jid)?.name || 'Group'
    const n = '+' + jid.split('@')[0].split(':')[0]
    if (ct?.notify) return jid.endsWith('@lid') ? '~ ' + ct.notify : `${n} ~${ct.notify}`
    return jid.endsWith('@lid') ? (ct?.notify || 'Unknown contact') : n
  }

  /** The phone number (digits only) of a chat: from the number jid, or - for a @lid chat - from the number we learned for it. '' for groups / unknown. */
  const numberOf = (jid) => {
    if (typeof jid !== 'string' || !jid || jid.endsWith('@g.us')) return ''
    let j = jid
    if (j.endsWith('@lid')) j = lidToPn.get(j) || contactStore.get(j)?.phoneNumber || ''
    if (!j) return ''
    if (!j.endsWith('@s.whatsapp.net')) { const d = String(j).replace(/[^0-9]/g, ''); return /^\d{8,15}$/.test(d) && !String(j).includes('@') ? d : '' }
    const d = j.split('@')[0].split(':')[0]
    return /^\d{8,15}$/.test(d) ? d : ''
  }

  // is this person in the phone's contacts? Groups, my own chat and somebody without a known number: nothing to save (true)
  const savedContact = (jid) => !privatePresenceJid(jid) || !numberOf(jid) || !!(contactStore.get(jid)?.name || contactStore.get(contactStore.get(jid)?.lid || '')?.name)

  // Profile photos are fetched only when the app actually displays a contact.
  // Do not queue/download hundreds of photos just because Calls/Statuses/Chats were opened.
  const PIC_TTL = 12 * 3600_000
  const picOf = (jid) => {
    const ct = contactStore.get(jid)
    if (blockLog[jid] && !blockLog[jid].unblockedAt) return ''
    return ct?.pic && ct.picAt && Date.now() - ct.picAt < PIC_TTL ? ct.pic : ''
  }
  const profilePhotoCache = new Map()            // jid -> { buf, mime, at, key }
  // WhatsApp silently stops answering when too many picture lookups arrive at once, so: 2 at a time,
  // one lookup per contact in flight, and a failed lookup is not repeated for 2 minutes.
  // What is known about a photo lives in contactStore: pic (address), picAt (when WhatsApp last confirmed it),
  // picGone (WhatsApp said there is none we may see: removed, hidden, or they blocked us).
  const photoNeg = new Map()
  const photoInflight = new Map()
  const photoAsking = new Map()
  const photoWaiters = []
  let photoActive = 0
  const PHOTO_AGE = 60 * 60_000                  // lists: ask WhatsApp again after an hour (changes of contacts also arrive live)
  const PHOTO_AGE_OPEN = 60_000                  // the chat / profile on the screen: after a minute
  const photoSlot = async () => { if (photoActive >= 2) await new Promise((r) => photoWaiters.push(r)); else photoActive++ }
  const photoRelease = () => { const w = photoWaiters.shift(); if (w) w(); else photoActive-- }
  const isBlocked = (j) => !!blockLog[j] && !blockLog[j].unblockedAt
  const photoKey = (u) => { try { return new URL(u).pathname } catch { return String(u || '').split('?')[0] } }
  /** The version of a contact's photo: '' = show no photo, null = not known yet. */
  const photoVer = (j) => {
    if (isBlocked(j)) return ''
    const ct = contactStore.get(j)
    if (ct?.picGone) return ''
    return ct?.pic ? crypto.createHash('sha1').update(photoKey(ct.pic)).digest('hex').slice(0, 12) : null
  }
  const setPhoto = (j, url) => {
    const ct = contactStore.get(j) || {}
    if (!url || photoKey(url) !== photoKey(ct.pic)) profilePhotoCache.delete(j)
    if (url) { ct.pic = url; delete ct.picGone } else { delete ct.pic; ct.picGone = true }
    ct.picAt = Date.now()
    contactStore.set(j, ct); photoNeg.delete(j); saveChats()
  }
  /** Something changed: what is known must be asked again. */
  const photoStale = (j) => { const ct = contactStore.get(j); if (ct) ct.picAt = 0; photoNeg.delete(j) }
  const photoOld = (j, age) => { const ct = contactStore.get(j) || {}; return !(ct.pic || ct.picGone) || Date.now() - (ct.picAt || 0) > age }
  // Asks WhatsApp for the photo address now. true = answered (stored), false = no clear answer (nothing is changed).
  const askPhoto = (j) => {
    if (photoAsking.has(j)) return photoAsking.get(j)
    if (Date.now() < (photoNeg.get(j) || 0)) return Promise.resolve(false)
    const p = (async () => {
      await photoSlot()
      try {
        const sock = session.sock && session.status === 'connected' ? session.sock : null
        if (!sock) return false
        // -> address | '' (WhatsApp clearly said no photo) | null (no answer / a passing error)
        const ask = async (jid, type) => {
          let t
          try {
            return await Promise.race([sock.profilePictureUrl(jid, type), new Promise((_, rej) => { t = setTimeout(() => rej(new Error('timeout')), 8000) })]) || ''
          } catch (e) {
            // WhatsApp's own answer carries the number in e.data. A lost connection also has a status (401 = logged out): not that one.
            return [401, 403, 404].includes(Number(e?.data)) || /^(item-not-found|not-authorized|forbidden)$/.test(String(e?.message)) ? '' : null
          } finally { clearTimeout(t) }
        }
        let r = await ask(j, 'image')
        if (!r) {
          // some accounts only answer for the @lid id
          let lid = null
          for (const [l, pn] of lidToPn) if (pn === j) { lid = l; break }
          if (!lid) { try { lid = await sock.signalRepository?.lidMapping?.getLIDForPN?.(j) } catch {} }
          if (lid) { const x = await ask(lid, 'image'); if (x || r === null) r = x }
        }
        if (r === '') r = await ask(j, 'preview')
        if (r === null) { photoNeg.set(j, Date.now() + 2 * 60_000); return false }
        setPhoto(j, r)
        return true
      } finally { photoRelease() }
    })()
    photoAsking.set(j, p)
    return p.finally(() => photoAsking.delete(j))
  }
  const downloadPhoto = async (u) => {
    if (!u) return null
    try {
      const response = await fetch(u, { signal: AbortSignal.timeout(8_000), headers: { Accept: 'image/*' } })
      if (!response.ok) return null
      const mime = (response.headers.get('content-type') || 'image/jpeg').split(';')[0]
      if (!mime.startsWith('image/')) return null
      const buf = Buffer.from(await response.arrayBuffer())
      return buf.length && buf.length <= 8 * 1024 * 1024 ? { buf, mime } : null
    } catch { return null }
  }
  // One profile photo. null = there is none to show; throws when it could not be loaded right now.
  const fetchProfilePhoto = async (j) => {
    // Right after a restart the app asks for photos before WhatsApp has reconnected: wait a little for the socket.
    for (let i = 0; i < 16 && !(session.sock && session.status === 'connected'); i++) await new Promise((r) => setTimeout(r, 500))
    let asked = false
    if (photoOld(j, PHOTO_AGE)) asked = await askPhoto(j)
    for (let i = 0; i < 2; i++) {
      if (photoVer(j) === '') return null
      const url = contactStore.get(j)?.pic
      const photo = await downloadPhoto(url)
      if (photoVer(j) === '') return null                          // blocked / removed while it was loading
      if (photo) {
        profilePhotoCache.set(j, { ...photo, key: photoKey(url), at: Date.now() })
        if (profilePhotoCache.size > 200) profilePhotoCache.delete(profilePhotoCache.keys().next().value)
        return photo
      }
      if (asked || !(await askPhoto(j))) break                     // the address had expired: one new address, one more try
      asked = true
    }
    throw new Error(session.sock && session.status === 'connected' ? 'photo_timeout' : 'not_connected')
  }

  /** A sound sticker this server sent: into the chat, with its picture and sound. */
  const noteSoundSticker = (jid, mid, webp, ogg, seconds) => {
    mcSave(mid, webp, 'image/webp'); mcSave(mid + '.snd', ogg, 'audio/ogg; codecs=opus')
    recordMsg({ key: { remoteJid: jid, id: mid, fromMe: true }, message: { audioStickerMessage: { message: { stickerMessage: { mimetype: 'image/webp', audioMessage: { seconds } } } } }, messageTimestamp: Math.floor(Date.now() / 1000) })
  }
  /** Everybody who saw a status of mine, the newest first. Who put a heart on it has seen it too. */
  const viewsOf = (e) => {
    const heart = new Map((e.likes || []).map((x) => [x.j, x])), l = [...(e.views || [])]
    for (const x of heart.values()) if (!l.some((y) => y.j === x.j)) l.push({ j: x.j, at: x.at || 0 })
    return l.sort((a, b) => b.at - a.at).map((x) => ({ jid: x.j, name: chatName(x.j), at: x.at, ...(heart.has(x.j) ? { t: heart.get(x.j).t } : {}) }))
  }
  const session = {
    id, status: 'starting', code: null, sock: null, settings, uptime,
    markThanks: () => { settings.thanksPending = true; save() },
    clearThanks: () => { delete settings.thanksPending; save() },
    set: async (key, value) => {
      if (key === 'publicmode') {
        settings.mode = value ? 'public' : 'private'
        save()
        return
      }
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
      if (key === 'autobio' && value) await updateBio(sock)
    },
    stats: () => {
      const all = [...chatStore.values()].filter((c) => c?.jid && !c.jid.endsWith('@broadcast') && !c.jid.endsWith('@newsletter'))
      return {
        chats: all.filter((c) => !c.jid.endsWith('@g.us')).length,
        groups: all.filter((c) => c.jid.endsWith('@g.us')).length,
        commands: settings.stats?.cmds || 0,
        downloads: settings.stats?.dl || 0
      }
    },
    texts: () => ({ welcome: settings.welcomeText || '', goodbye: settings.goodbyeText || '', rules: settings.rules || '' }),
    setTexts: (t = {}) => {
      if (typeof t.welcome === 'string') settings.welcomeText = t.welcome.slice(0, 1000)
      if (typeof t.goodbye === 'string') settings.goodbyeText = t.goodbye.slice(0, 1000)
      if (typeof t.rules === 'string') settings.rules = t.rules.slice(0, 2000)
      save()
    },
    tools: () => ({ busy: !!settings.busy, busyText: settings.busyText || '', busyForward: settings.busyForward !== false, busyWindow: settings.busyWindow || null, replies: settings.replies || [], schedules: settings.schedules || [] }),
    setTools: (t = {}) => {
      if (typeof t.busy === 'boolean') settings.busy = t.busy
      if (typeof t.busyForward === 'boolean') settings.busyForward = t.busyForward
      if (typeof t.busyText === 'string') settings.busyText = t.busyText.slice(0, 1000)
      // daily busy window from the app: { from, to } minutes of the day, or null to turn it off
      if ('busyWindow' in t) {
        const w = t.busyWindow
        if (w && Number.isInteger(w.from) && Number.isInteger(w.to) && w.from >= 0 && w.from < 1440 && w.to >= 0 && w.to < 1440)
          settings.busyWindow = { from: w.from, to: w.to }
        else settings.busyWindow = null
      }
      if (Array.isArray(t.replies)) {
        settings.replies = t.replies.slice(0, 50)
          .map((x) => ({ k: String(x.k || '').trim().slice(0, 60), r: String(x.r || '').slice(0, 1000) }))
          .filter((x) => x.k && x.r)
      }
      save()
      return session.tools()
    },
    // locked = false: normal list (locked chats hidden, like on the phone); true: only the locked chats
    // groups you are in show up even before a message was seen in them (names come from WhatsApp's group list)
    chats: (locked = false, archived = false, ring = freshStatusFrom()) => [...chatStore.values(), ...[...contactStore.entries()]
      .filter(([j, ct]) => j.endsWith('@g.us') && ct?.name && !ct.removed && !chatStore.has(j))
      .map(([j]) => ({ jid: j, name: '', at: 0, unread: 0, last: '', fromMe: false, msgs: [] }))]
      .filter((c) => {
        const ct = contactStore.get(c.jid)
        if (archived) return !!ct?.archived && !ct?.locked   // the Archived folder
        if (locked) return !!ct?.locked                       // the Locked folder (its own, archive aside)
        return !ct?.locked && !ct?.archived                   // the normal list hides locked and archived
      })
      .sort((a, b) => b.at - a.at)
      .map((c, i) => ({ jid: c.jid, name: chatName(c.jid), number: numberOf(c.jid), last: c.last, at: c.at, unread: c.unread || 0, fromMe: c.fromMe, st: c.fromMe ? (c.msgs?.[c.msgs.length - 1]?.st || 0) : 0, group: c.jid.endsWith('@g.us'),
        me: myIds().includes(c.jid), typing: typingNow(c.jid), story: ring.has(c.jid), storyAt: ring.get(c.jid) || 0, saved: savedContact(c.jid), locked: !!contactStore.get(c.jid)?.locked, archived: !!contactStore.get(c.jid)?.archived, muted: mutedChat(c.jid), pic: i < 80 ? picOf(c.jid) : (contactStore.get(c.jid)?.pic || '') })),
    // the phones that get notifications
    pushSet: (phone, how) => { openAt = 0; return push.set(phone, how) },
    pushState: (phone) => push.state(phone),
    pushAcc: (phone) => push.acc(phone),
    pushOff: (phone) => { push.off(phone); return true },
    pushAsk: (phone, key) => { if (!push.ok(phone, key)) return null; push.asked(phone); return { items: push.items(phone) } },
    pushRead: (phone, key, jid) => { if (!push.ok(phone, key)) return false; session.readChat(String(jid)); return true },
    pushReply: async (phone, key, jid0, text) => {
      if (!push.ok(phone, key)) return false
      const jid = normJid(String(jid0)), t = String(text || '').trim().slice(0, 4000)
      if (!t || !chatStore.has(jid)) throw new Error('bad_chat')
      if (session.status !== 'connected') throw new Error('not_connected')
      await session.sendText(jid, t)
      session.readChat(jid)
      return true
    },
    // Mute a chat like in WhatsApp: hours, 0 = not muted any more, -1 = always
    muteChat: async (jid0, hours) => {
      const j = normJid(String(jid0)), h = Number(hours) || 0, until = h < 0 ? -1 : h > 0 ? Date.now() + Math.min(h, 8760) * 3600_000 : 0
      noteMute(j, until)
      const sock = session.sock && session.status === 'connected' ? session.sock : null
      if (!sock?.chatModify) return { synced: false }
      let timer
      try {
        await Promise.race([sock.chatModify({ mute: until || null }, chatStore.get(j)?.msgs?.at(-1)?.rj || j), new Promise((_, no) => { timer = setTimeout(() => no(new Error('slow')), 8000) })])
        return { synced: true }
      } catch { return { synced: false } } finally { clearTimeout(timer) }
    },
    archivedCount: () => [...chatStore.keys()].filter((j) => contactStore.get(j)?.archived && !contactStore.get(j)?.locked).length,
    // download one kept photo / voice / video / sticker for the app
    media: async (mid) => {
      mid = mentioned.get(String(mid)) || mid
      try {
        const f = voPath(mid)
        if (fs.existsSync(f)) return { buf: fs.readFileSync(f), mime: fs.readFileSync(f + '.mime', 'utf8') }
      } catch {}
      if (String(mid).startsWith('sv-')) return svRead(mid)
      try { nextStatuses(String(mid)) } catch {}
      return mcRead(mid) || fetchMedia(String(mid))
    },
    // the small picture of a video / document / place, or null
    thumb: async (mid) => {
      mid = mentioned.get(String(mid)) || String(mid)
      try { return { buf: fs.readFileSync(thPath(mid)), mime: 'image/jpeg' } } catch {}
      const x = mediaStore.get(mid)
      if (x && !x.message.videoMessage) return null
      if (!fs.existsSync(mcPath(mid))) {
        if (!x || !(Number(x.message.videoMessage.fileLength) <= 16 * 1048576)) return null
        if (!(await session.media(mid).catch(() => null))) return null
      }
      if (!posters.has(mid)) { const p = makePoster(mid); posters.set(mid, p); p.finally(() => posters.delete(mid)) }
      const buf = await posters.get(mid)
      return buf ? { buf, mime: 'image/jpeg' } : null
    },
    // every view-once photo / video / voice kept on this server (newest first), for the app's "View once" screen
    viewOnceList: () => {
      try {
        if (!fs.existsSync(VO_DIR)) return []
        const out = []
        for (const n of fs.readdirSync(VO_DIR)) {
          if (n.endsWith('.mime') || n.endsWith('.json')) continue
          const f = path.join(VO_DIR, n)
          let meta = {}
          try { meta = JSON.parse(fs.readFileSync(f + '.json', 'utf8')) } catch {}
          let mime = ''
          try { mime = fs.readFileSync(f + '.mime', 'utf8') } catch {}
          let jid = meta.jid || '', at = meta.at || 0, fromMe = !!meta.fromMe, who = meta.who || ''
          if (!jid) {   // saved before the details were kept: find the message in the chats
            for (const [j, c] of chatStore) {
              const hit = (c.msgs || []).find((x) => x.id === n)
              if (hit) { jid = j; at = hit.at; fromMe = !!hit.fromMe; who = hit.who || ''; break }
            }
          }
          out.push({ id: n, jid, name: jid ? chatName(jid) : 'Unknown', at: at || Math.round(fs.statSync(f).mtimeMs),
            kind: mime.startsWith('video') ? 'video' : mime.startsWith('audio') ? 'audio' : 'image', mime, size: fs.statSync(f).size,
            fromMe, who: who && who !== jid ? chatName(who) : '' })
        }
        return out.sort((a, b) => b.at - a.at).slice(0, VO_MAX)
      } catch { return [] }
    },
    viewOnceDelete: (id) => {
      let ok = false
      for (const x of ['', '.mime', '.json']) { try { fs.unlinkSync(voPath(id) + x); ok = true } catch {} }
      return ok
    },
    // Bot's chosen language (null = not chosen yet) and the list of valid codes, for the app's language screen.
    language: () => ({ lang: settings.lang || null, langs: LANGS, labels: LABELS }),
    setLanguage: (lang) => {
      if (!LANGS.includes(lang)) return false
      settings.lang = lang
      settings.langAsked = true
      save()
      return true
    },
    // Contacts who never see this account as online, even while Track online/offline is on.
    hiddenOnline: () => [],
    addHiddenOnline: () => false,
    removeHiddenOnline: () => true,
    // call log and statuses for the app
    // a call still "ringing" after 2 minutes never got its end event (for example the bot was restarting): it was missed
    calls: () => callLog.map((e) => ({ id: e.id, jid: e.jid, name: chatName(e.jid), at: e.at, video: e.video, group: e.group,
      state: e.state === 'ringing' && Date.now() - e.at > 120_000 ? 'missed' : e.state, secs: e.secs || 0, pic: picOf(e.jid) })),
    // Deleted messages the bot caught (newest first). A legacy row with a missing
    // sender must never crash the whole cloud list.
    deleted: () => deletedLog.slice(0, 400).map((e) => {
      const who = typeof e.who === 'string' ? e.who : ''
      const jid = typeof e.jid === 'string' ? e.jid : ''
      return { ...e, who, jid, name: (who ? chatName(who) : '') || e.name || 'Unknown',
        chat: jid ? chatName(jid) : '', pic: who ? picOf(who) : '' }
    }),
    // Messages the owner deleted "for me" on the phone. Chats that are locked stay out of the list.
    deletedForMe: () => forMeLog.filter((e) => !contactStore.get(e.jid)?.locked).map((e) => {
      const group = String(e.jid).endsWith('@g.us')
      return { ...e, group, name: chatName(e.jid), pic: picOf(e.jid) }
    }),
    clearDeletedForMe: () => { forMeLog = []; writeSecure(FORME_FILE, forMeLog) },
    // Current and recent presence visible to this linked WhatsApp account.
    presence: () => {
      const contacts = presenceContacts().map((jid) => {
        const lid = lidOf(jid)
        const p = [presenceStore.get(jid), lid && presenceStore.get(lid)].filter(Boolean).sort((x, y) => (y.updatedAt || 0) - (x.updatedAt || 0))[0] || {}
        return {
          jid, name: chatName(jid), pic: contactStore.get(jid)?.pic || '',
          // Never label a stale state as live while the WhatsApp socket is disconnected.
          // Keep the last event separately so the app can show useful historical information.
          state: session.status === 'connected' ? (p.state || 'unknown') : 'unknown',
          lastState: (Array.isArray(p.events) && p.events[0]?.state) || (p.state !== 'unknown' ? p.state : null),
          lastEventAt: (Array.isArray(p.events) && Number(p.events[0]?.at)) || p.updatedAt || 0,
          onlineAt: p.onlineAt || 0, offlineAt: p.offlineAt || 0, updatedAt: p.updatedAt || 0,
          alert: alertOn(jid) || (!!lid && alertOn(lid)), win: settings.alertWindows?.[jid] || null, watching: presenceSubscribed.has(jid), events: Array.isArray(p.events) ? p.events.slice(0, PRESENCE_EVENT_MAX) : []
        }
      })
      contacts.sort((a, b) => {
        const rank = (x) => x.state === 'online' ? 0 : (x.state === 'offline' ? 1 : 2)
        return rank(a) - rank(b) || (b.updatedAt - a.updatedAt) || a.name.localeCompare(b.name)
      })
      return { connected: session.status === 'connected', trackOnline: presenceOnline(), alertMode: settings.alertMode || 'both', alertKinds: { status: settings.alertKinds?.status !== false, profile: settings.alertKinds?.profile !== false }, alertPush: fcmReady(), alertCount: (settings.onlineAlerts || []).length, history: (settings.alertHistory || []).slice(0, 100),
        favs: (settings.onlineAlerts || []).map((jid) => ({ jid, name: chatName(jid), win: settings.alertWindows?.[jid] || null,
          state: session.status === 'connected' ? (presenceStore.get(jid)?.state || 'unknown') : 'unknown', onlineAt: presenceStore.get(jid)?.onlineAt || 0, offlineAt: presenceStore.get(jid)?.offlineAt || 0 })),
        watchingCount: presenceSubscribed.size,
        onlineCount: contacts.filter((x) => x.state === 'online').length, contacts: contacts.slice(0, 500) }
    },
    // Turn "stay online so contacts' online/offline can be recorded" on or off (from the app's Last Seen screen).
    setOnlineAlert: (jid0, on, win) => setAlertFor(jid0, on, win),
    setAlertWindow: (jid0, win) => {
      const jid = normJid(String(jid0 || ''))
      if (!alertOn(jid)) return false
      if (!settings.alertWindows || typeof settings.alertWindows !== 'object') settings.alertWindows = {}
      if (validWin(win)) settings.alertWindows[jid] = { from: win.from, to: win.to }
      else delete settings.alertWindows[jid]
      save()
      return true
    },
    clearAlertHistory: () => { settings.alertHistory = []; save() },
    // A typed number (already cleaned to digits with the country code by the app): checked against WhatsApp first.
    addFavNumber: async (numIn, win) => {
      const d = digits(numIn)
      if (d.length < 8 || d.length > 15) throw new Error('bad_number')
      const sk = session.sock
      if (!sk || session.status !== 'connected') throw new Error('not_connected')
      let jid = `${d}@s.whatsapp.net`
      try {
        const r = await sk.onWhatsApp(jid)
        const x = Array.isArray(r) ? r[0] : null
        if (!x || !x.exists) throw new Error('not_on_whatsapp')
        jid = normJid(x.jid || jid)
      } catch (e) { if (e.message === 'not_on_whatsapp') throw e }
      if (!setAlertFor(jid, true, win)) throw new Error('bad_number')
      return jid
    },
    // Number Checker: asks WhatsApp whether a typed number is registered, and if it is a BUSINESS account,
    // returns the profile the business itself published (name, category, address, website, verified badge).
    // For a personal account it returns only onWa:true - never that person's push name or photo, so this can
    // never be used to put a name/face to a stranger's number.
    numInfo: async (numIn) => {
      const d = digits(numIn)
      if (d.length < 8 || d.length > 15) throw new Error('bad_number')
      const sk = session.sock
      if (!sk || session.status !== 'connected') throw new Error('not_connected')
      const jid = `${d}@s.whatsapp.net`
      let onWa = false, bizJid = null
      try {
        const r = await sk.onWhatsApp(jid)
        const x = Array.isArray(r) ? r[0] : null
        if (x && x.exists) { onWa = true; bizJid = normJid(x.jid || jid) }
      } catch (e) { /* WhatsApp lookup failed - treat as unknown, not "not registered" */ throw new Error('lookup_failed') }
      if (!onWa) return { onWa: false, business: false }
      let biz = null
      try {
        const b = await sk.getBusinessProfile(bizJid)
        if (b && (b.description || b.category || b.address || b.website)) {
          biz = {
            category: String(b.category || '').slice(0, 80) || null,
            address: String(b.address || '').slice(0, 200) || null,
            description: String(b.description || '').slice(0, 300) || null,
            website: Array.isArray(b.website) ? b.website.slice(0, 2).map((w) => String(w).slice(0, 200)) : (b.website ? [String(b.website).slice(0, 200)] : []),
            verified: b.verified === true || b.business_hours != null && b.verified === true,
          }
        }
      } catch (e) { /* not a business profile, or could not fetch - leave biz null */ }
      return { onWa: true, business: !!biz, ...(biz || {}) }
    },
    setAlertConfig: ({ mode, token, kinds }) => {
      if (kinds && typeof kinds === 'object') settings.alertKinds = { status: kinds.status !== false, profile: kinds.profile !== false }
      if (['app', 'chat', 'both'].includes(mode)) settings.alertMode = mode
      if (typeof token === 'string' && token.length > 20 && token.length < 400) settings.alertToken = token
      save()
    },
    setChatWatch: (jid0, on) => {
      const jid = normJid(String(jid0 || ''))
      if (!privatePresenceJid(jid)) return false
      settings.chatWatch = (Array.isArray(settings.chatWatch) ? settings.chatWatch : []).filter((j) => j !== jid)
      if (on) {
        settings.chatWatch.push(jid)
        const sk = session.sock
        if (sk && session.status === 'connected' && !presenceSubscribed.has(jid)) sk.presenceSubscribe(jid).then(() => presenceSubscribed.add(jid)).catch(() => {})
      }
      save()
      return true
    },
    setPresenceMode: (on) => {
      settings.trackOnline = !!on
      save()
      seenAsked.clear()
      try { markPresenceUnknown() } catch {}   // switching on/off is a gap: old online/offline states must not be trusted
      const sk = session.sock
      if (sk && session.status === 'connected') {
        if (settings.trackOnline) startOnline(sk)
        else { clearInterval(onlineTimer); sk.sendPresenceUpdate('unavailable').catch(() => {}) }
      }
      return { trackOnline: presenceOnline() }
    },
    watchPresence: async (jid0) => {
      const sock = session.sock
      if (!sock || session.status !== 'connected') throw new Error('not_connected')
      const jid = normJid(String(jid0 || ''))
      if (!privatePresenceJid(jid)) throw new Error('not_a_contact')
      // A sender reached from a deleted group message may not have been in contacts
      // before the profile was opened. It is still a real sender JID, so remember it.
      if (!contactStore.has(jid) && !chatStore.has(jid) && !presenceStore.has(jid)) addContact({ id: jid })
      await sock.presenceSubscribe(jid)
      presenceSubscribed.add(jid)
      return true
    },
    // The line under the name in a chat (asked every few seconds, so it only looks at what is known).
    seen: async (jid0) => {
      const j = normJid(String(jid0 || ''))
      if (!privatePresenceJid(j)) throw new Error('bad_jid')
      return seenOf(j, true)
    },
    allowChatOnline: () => { settings.showOnline = true; save() },
    chatOnline: (on) => { if (typeof on === 'boolean') { settings.showOnline = on; save(); if (!on && view) { clearTimeout(viewTimer); view = null; if (!presenceOnline()) session.sock?.sendPresenceUpdate?.('unavailable').catch(() => {}) } } return settings.showOnline === true },
    listOpen: async () => { if (session.sock && session.status === 'connected' && !botOff()) await openList(session.sock) },
    // the app user is typing / recording in this chat: shown to the other side only when the account may look online (typing gives it away)
    typing: async (jid0, kind) => {
      const j = normJid(String(jid0 || ''))
      const sock = session.sock && session.status === 'connected' ? session.sock : null
      if (!privatePresenceJid(j) || !['composing', 'recording', 'paused'].includes(kind) || !sock || botOff() || !viewAllowed(j)) return false
      if (kind !== 'paused') await openView(j, sock)
      await sock.sendPresenceUpdate(kind, j)
      return true
    },
    // One contact's profile details. Return saved history even while the linked
    // device is reconnecting; only live fields are omitted during a disconnect.
    profile: async (jid0) => {
      const j = normJid(String(jid0 || ''))
      if (!privatePresenceJid(j)) throw new Error('bad_jid')
      const ct = contactStore.get(j) || {}
      if (!contactStore.has(j)) addContact({ id: j })
      const sock = session.sock && session.status === 'connected' ? session.sock : null
      let about = aboutText(ct.about)
      const tracking = presenceOnline()          // last seen / online is only recorded and shown while "Track online / offline" is on
      let tracked = presenceStore.get(j) || {}
      let history = Array.isArray(tracked.events) ? tracked.events.slice(0, PRESENCE_EVENT_MAX) : []
      if (!history.length) {
        const syn = []
        if (tracked.offlineAt) syn.push({ state: 'offline', at: tracked.offlineAt })
        if (tracked.onlineAt) syn.push({ state: 'online', at: tracked.onlineAt })
        if (!syn.length && tracked.state && tracked.updatedAt) syn.push({ state: tracked.state, at: tracked.updatedAt })
        history = syn.sort((x, y) => y.at - x.at)
      }
      const live = seenOf(j).catch(() => ({}))   // asked now, together with the about text

      if (sock) {
        try {
          const r = await sock.fetchStatus(j)
          const x = Array.isArray(r) ? r[0] : r
          const freshAbout = aboutText(x?.status ?? x)
          if (freshAbout) {
            about = freshAbout
            const latest = contactStore.get(j) || {}
            latest.about = freshAbout
            latest.aboutAt = Date.now()
            contactStore.set(j, latest)
            saveChats()
          }
        } catch {}
      }
      const { presence = null, lastSeen = null } = await live
      tracked = presenceStore.get(j) || tracked
      if (Array.isArray(tracked.events) && tracked.events.length) history = tracked.events.slice(0, PRESENCE_EVENT_MAX)

      if (!tracking) history = []                 // nothing is shown while tracking is off
      const lastEvent = history[0]
      const lastPresence = lastEvent?.state || null
      const lastPresenceAt = Number(lastEvent?.at) || 0
      if (sock && !staysOnline()) sock.sendPresenceUpdate('unavailable').catch(() => {})
      return { jid: j, name: chatName(j), pic: picOf(j), blocked: isBlocked(j), about, presence, lastSeen,
        lastPresence, lastPresenceAt, connected: !!sock, trackOnline: tracking,
        hidden: denied.has(j) && !presence && !lastSeen && !lastPresence, presenceHistory: history }
    },
    // Return the profile picture bytes through the authenticated app API. The WhatsApp CDN URL
    // stays on the server and is refreshed when expired; Android only keeps an in-memory bitmap.
    profilePhoto: async (jid0) => {
      const j = normJid(String(jid0 || ''))
      if (!(j.endsWith('@s.whatsapp.net') || j.endsWith('@lid'))) throw new Error('bad_jid')
      if (photoVer(j) === '' && (isBlocked(j) || !photoOld(j, PHOTO_AGE))) return null
      const cached = profilePhotoCache.get(j)
      if (cached && !photoOld(j, PHOTO_AGE) && cached.key === photoKey(contactStore.get(j)?.pic)) return { buf: cached.buf, mime: cached.mime }
      if (photoInflight.has(j)) return photoInflight.get(j)
      const p = fetchProfilePhoto(j)
      photoInflight.set(j, p)
      try { return await p } finally { photoInflight.delete(j) }
    },
    // The photo versions of some contacts, so the app reloads a photo exactly when it changed. { v: {jid: version}, wait }
    photoVersions: async (list, open) => {
      const v = {}; const asks = []
      for (const raw of (Array.isArray(list) ? list : []).slice(0, 60)) {
        const j = normJid(String(raw || '').slice(0, 100))
        if (!(j.endsWith('@s.whatsapp.net') || j.endsWith('@lid')) || !contactStore.has(j) && !chatStore.has(j)) continue
        v[raw] = j
        if (isBlocked(j) || !session.sock || session.status !== 'connected' || Date.now() < (photoNeg.get(j) || 0)) continue
        if (photoOld(j, open ? PHOTO_AGE_OPEN : PHOTO_AGE) && (open || photoWaiters.length < 100)) asks.push(askPhoto(j).catch(() => false))
      }
      let wait = asks.length > 0
      if (open && wait) await Promise.race([Promise.all(asks).then(() => { wait = false }), new Promise((r) => setTimeout(r, 6000))])
      for (const raw of Object.keys(v)) v[raw] = photoVer(v[raw])
      return { v, wait }
    },
    statuses: () => { pruneStatuses(); return statusLog.map((e) => ({ id: e.id, jid: e.jid, name: chatName(e.jid), at: e.at, kind: e.kind, text: e.text, ...(e.like ? { like: 1 } : e.like === 0 ? { unl: 1 } : {}), ...(e.likes?.length ? { likes: e.likes.map((x) => ({ jid: x.j, name: chatName(x.j), t: x.t })) } : {}), ...(e.me ? { views: viewsOf(e) } : {}), ...(e.bg ? { bg: e.bg } : {}), ...(e.fg ? { fg: e.fg } : {}), ...(e.font ? { font: e.font } : {}), pic: picOf(e.jid), ...(e.me ? { me: true } : {}), ...(e.del ? { del: e.del } : {}) })) },
    report: (period) => buildReport(period, { chatStore, callLog, statusLog: statusLog.filter((e) => !e.me), chatName, picOf, msgMax: MSG_MAX, msgStats, statsStartedAt }),
    lockedCount: () => [...chatStore.keys()].filter((j) => contactStore.get(j)?.locked).length,
    // blocked contacts of the owner's own WhatsApp
    blocked: async () => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const list = await sock.fetchBlocklist()
      const jids = (list || []).filter(Boolean).map((j) => normJid(String(j)))
      syncBlockLog(jids)
      return jids.map((jid) => ({ jid, name: chatName(jid), pic: picOf(jid), since: blockLog[jid]?.since || 0 }))
    },
    unblock: async (jid) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const j = normJid(jid)
      await sock.updateBlockStatus(j, 'unblock')
      markBlocked([j], false)
      return true
    },
    // Saves a contact like "New contact" in WhatsApp: it goes to the owner's WhatsApp, and with `phone` also into the phone's contacts.
    saveContact: async (jid0, first0, last0, phone) => {
      const clean = (v) => String(v ?? '').replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 40)
      const first = clean(first0), last = clean(last0), n = numberOf(normJid(String(jid0 || '')))
      if (!n || myIds().includes(n + '@s.whatsapp.net')) throw new Error('bad_jid')
      if (!first) throw new Error('no_name')
      const sock = session.sock && session.status === 'connected' ? session.sock : null
      if (!sock?.chatModify) throw new Error('not_connected')
      const j = n + '@s.whatsapp.net', full = [first, last].filter(Boolean).join(' '), lid = lidOf(j)
      let timer
      try {
        await Promise.race([sock.chatModify({ contact: { fullName: full, firstName: first, saveOnPrimaryAddressbook: phone !== false, ...(lid ? { lidJid: lid } : {}) } }, j),
          new Promise((_, no) => { timer = setTimeout(() => no(new Error('slow')), 12_000) })])
      } finally { clearTimeout(timer) }
      addContact({ id: j, name: full, ...(lid ? { lid } : {}) })
      saveChats()
      return chatName(j)
    },
    // block / unblock one contact of the owner's own WhatsApp (same as tapping Block in WhatsApp)
    setBlock: async (jid, on) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const j = normJid(jid)
      await sock.updateBlockStatus(j, on ? 'block' : 'unblock')
      markBlocked([j], !!on)
      return true
    },
    /** Search of the Chats page: chats, contacts without a chat, and words inside messages. Locked chats are never in it. */
    search: (query) => {
      const s = String(query || '').trim().toLowerCase().slice(0, 60), out = { chats: [], contacts: [], messages: [] }
      if (!s) return out
      const digits = /^[+\d\s()-]+$/.test(s) ? s.replace(/\D/g, '').replace(/^0+/, '') : ''   // 077… is saved as 9477…
      const hit = (j) => chatName(j).toLowerCase().includes(s) || (digits.length >= 3 && !j.endsWith('@g.us') && String(numberOf(j) || '').replace(/\D/g, '').includes(digits))
      const open = (j) => !contactStore.get(j)?.locked && !contactStore.get(lidToPn.get(j) || '')?.locked && !j.endsWith('@broadcast') && !j.endsWith('@newsletter')
      const row = (j) => ({ jid: j, name: chatName(j), number: numberOf(j) || '', group: j.endsWith('@g.us') })
      const all = [...chatStore.values()].filter((c) => c?.jid && open(c.jid)).sort((a, b) => b.at - a.at)
      out.chats = all.filter((c) => hit(c.jid)).slice(0, 30).map((c) => ({ ...row(c.jid), last: c.last, at: c.at }))
      // One person can be kept under the number and under WhatsApp's hidden id (@lid), with the name on either of them: shown once.
      // Saved people first, then the ones who only have their own WhatsApp name.
      const seen = new Set(all.flatMap((c) => [c.jid, lidToPn.get(c.jid) || '', contactStore.get(c.jid)?.lid || '']))
      const saved = [], others = []
      for (const k of contactStore.keys()) {
        if (!/@(s\.whatsapp\.net|lid)$/.test(k)) continue
        const j = k.endsWith('@lid') ? lidToPn.get(k) || k : k
        if (seen.has(j) || seen.has(k) || myIds().includes(j) || myIds().includes(k) || !open(j) || !open(k)) continue
        const a = contactStore.get(j), b = contactStore.get(a?.lid || k), name = a?.name || b?.name
        if (!name && !a?.notify && !b?.notify && !digits) continue
        if (!hit(j) && !String(name || '').toLowerCase().includes(s)) continue
        seen.add(j)
        ;(name ? saved : others).push({ ...row(j), ...(name ? { name } : {}) })
      }
      const abc = (x, y) => x.name.localeCompare(y.name)
      out.contacts = [...saved.sort(abc).slice(0, 60), ...others.sort(abc).slice(0, 20)]
      if (s.length > 1) {
        find: for (const c of all) {
          let here = 0
          for (let i = (c.msgs?.length || 0) - 1; i >= 0 && here < 15; i--) {
            const m = c.msgs[i], t = String((m.kind || 'text') === 'text' ? m.text || '' : m.caption || '')
            if (m.del || !m.id || !t) continue
            const at = t.toLowerCase().indexOf(s)
            if (at < 0) continue
            here++
            out.messages.push({ ...row(c.jid), id: m.id, text: (at > 40 ? '…' : '') + t.slice(at > 40 ? at - 25 : 0).replace(/\s+/g, ' ').slice(0, 140), at: m.at, fromMe: !!m.fromMe })
            if (out.messages.length >= 60) break find
          }
        }
        out.messages.sort((a, b) => b.at - a.at)
      }
      return out
    },
    /** A command tapped in the app: written in the owner's own chat and run there, like one that was typed. */
    // to: chats this number has already (at most 5); without one it runs in the own chat. Answers with the chats it was sent to.
    runCommand: async (text, to) => {
      const sock = session.sock
      if (!sock || session.status !== 'connected') throw new Error('not_running')
      const own = `${id}@s.whatsapp.net`
      const asked = [...new Set((Array.isArray(to) ? to : []).map((j) => (j === 'me' ? own : normJid(String(j).slice(0, 100)))))]
      if (asked.length > 5) throw new Error('too_many')
      const go = asked.filter((j) => j === own || (/@(s\.whatsapp\.net|lid|g\.us)$/.test(j) && chatStore.has(j)))
      if (asked.length && !go.length) throw new Error('no_target')
      const done = []
      for (const jid of go.length ? go : [own]) {
        try {
          const sent = await sock.sendMessage(jid, { text })
          if (!sent?.key?.id) continue
          done.push(jid)
          handle(sock, sent).catch((e) => console.log(`[${id}] command from the app failed: ${e?.name || 'Error'}`))
        } catch (e) { if (!done.length && go.length < 2) throw e }
        if (go.length > 1) await new Promise((r) => setTimeout(r, 700))
      }
      if (!done.length) throw new Error('send_failed')
      return done
    },
    groupStop: (jid) => gate.stop(normJid(String(jid || ''))),
    chatMsgs: (jid, limit = 200) => {
      jid = normJid(jid)
      const c = chatStore.get(jid)
      const lim = Math.max(20, Math.min(MSG_MAX, Math.floor(+limit) || 200))
      const r = { jid, name: chatName(jid), number: numberOf(jid), group: jid.endsWith('@g.us'), pic: contactStore.get(jid)?.pic || '',
        msgs: c ? c.msgs.slice(-lim).map(withStatus) : [], total: c ? c.msgs.length : 0, oldest: c?.msgs?.[0]?.at || 0,
        watch: chatWatched(jid), act: (() => { const a = actNow.get(jid); return a && Date.now() - a.at < 25_000 ? { k: a.k, at: a.at } : null })(),
        ghosts: Array.isArray(c?.ghosts) ? c.ghosts : [],
        seen: liveSeen.get(jid)?.raw || '', storyAt: freshStatusFrom().get(jid) || 0, saved: savedContact(jid) }
      r.story = r.storyAt > 0
      if (r.group) { gate.look(jid).catch(() => {}); r.shut = gate.shut(jid) }   // '' | admins | left
      r.rev = crypto.createHash('sha1').update(JSON.stringify([r.name, r.msgs, r.total, r.watch, r.act?.k, r.ghosts, r.seen, r.storyAt, r.saved, r.shut])).digest('hex').slice(0, 16)
      return r
    },
    // chatMsgs, but answers only when the chat is not at version `rev` any more (or after `ms`). gone(f): f is called when the app hung up.
    waitChat: async (jid, limit, rev, ms, gone) => {
      const end = Date.now() + ms
      let left = false, wake = () => {}
      gone(() => { left = true; wake() })
      for (;;) {
        const r = session.chatMsgs(jid, limit)
        const rest = end - Date.now()
        if (r.rev !== rev) return r
        if (left || rest <= 0 || chatWaiters.size >= 24) return { rev, same: true }
        await new Promise((ok) => {
          const t = setTimeout(() => wake(), rest)
          wake = () => { clearTimeout(t); chatWaiters.delete(wake); ok() }
          chatWaiters.add(wake)
        })
      }
    },
    // resolves the moment anything in the chats changes (true), after `ms`, or when the app hung up. false: too many are waiting already.
    waitChange: (ms, gone) => new Promise((ok) => {
      if (chatWaiters.size >= 24) return ok(false)
      let t
      const wake = () => { clearTimeout(t); chatWaiters.delete(wake); ok(true) }
      t = setTimeout(wake, ms)
      chatWaiters.add(wake)
      gone(wake)
    }),
    // asks the owner's phone for 50 older messages of this chat; they arrive a few seconds later (messaging-history.set)
    loadOlder: async (jid) => {
      const sock = session.sock
      if (!sock || typeof sock.fetchMessageHistory !== 'function') throw new Error('not_running')
      jid = normJid(jid)
      const old = chatStore.get(jid)?.msgs?.[0]
      if (!old) throw new Error('no_messages')
      const key = { remoteJid: old.rj || jid, id: old.id, fromMe: !!old.fromMe, ...(old.part ? { participant: old.part } : {}) }
      await sock.fetchMessageHistory(50, key, Math.floor(old.at / 1000))
      return true
    },
    readChat: (jid0) => {
      const jid = normJid(jid0)
      const c = chatStore.get(jid)
      if (c && c.unread) { c.unread = 0; saveChats(); push.read(jid) }
      // Viewing a chat in the app is private: it only clears the unread badge INSIDE the app. No WhatsApp read
      // receipt (blue tick / "seen") is sent, so the sender never learns the message was opened here.
      // (The "Auto read" switch in settings is the only thing that sends blue ticks, and it is off by default.)
      return true
    },
    // admin announcement: send a message to this bot's OWNER (their own WhatsApp), not to their contacts
    announce: async (text) => {
      const sock = session.sock
      if (!sock) return false
      // same fix as the connected message below: use the real number, not jidNormalizedUser(sock.user.id)
      await sock.sendMessage(`${id}@s.whatsapp.net`, { text: String(text).slice(0, 4000) }).catch(() => {})
      return true
    },
    // What a reply needs: the message WhatsApp shows above ours (a sticker as its own small picture, not as words), and
    // the same for the app's own list.
    replyTo: (jid, replyId) => {
      const cj = normJid(jid)
      const t = replyId ? chatStore.get(cj)?.msgs?.find((y) => y.id === String(replyId)) : null
      if (!t || t.del || String(t.id).startsWith('app')) return {}
      const kind = t.kind && t.kind !== 'text' ? t.kind : ''
      const word = { image: '📷 Photo', video: '🎥 Video', audio: '🎤 Voice', sticker: '🖼️ Sticker', document: '📄 File', location: '📍 Location', contact: '👤 Contact', poll: '📊 Poll' }[kind] || ''
      const qt = String((kind ? t.caption : t.text) || word || t.text || '').slice(0, 1000)
      // view-once media is never handed on inside a quote
      const real = kind && !t.vo ? mediaStore.get(t.id)?.message : null
      return {
        opts: { quoted: { key: { remoteJid: t.rj || cj, id: t.id, fromMe: !!t.fromMe, ...(t.part ? { participant: t.part } : {}) }, message: real || { conversation: qt } } },
        q: { id: t.id, text: qt.slice(0, 160), ...(kind ? { k: kind } : {}), mine: !!t.fromMe }
      }
    },
    noteReply: (jid, mid, q) => { if (!q || !mid) return; const mm = chatStore.get(normJid(jid))?.msgs?.find((y) => y.id === mid); if (mm) { mm.q = q; saveChats() } },
    sendText: async (jid, text, replyId, card = true) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const body = String(text).slice(0, 4000)
      const { opts, q } = session.replyTo(jid, replyId)
      const lk = card ? await linkOf(sock, body).catch(() => null) : null
      const sent = await sock.sendMessage(jid, { text: body, linkPreview: lk?.out || null }, opts)
      const mid = sent?.key?.id || ('app' + Date.now())
      // use the id WhatsApp gave the message: the copy WhatsApp echoes back is then recognised and not shown twice
      if (lk) {
        recordMsg({ key: { remoteJid: jid, id: mid, fromMe: true }, message: { extendedTextMessage: { text: body, matchedText: lk.out['matched-text'], title: lk.out.title, description: lk.out.description, jpegThumbnail: lk.out.jpegThumbnail } }, messageTimestamp: Math.floor(Date.now() / 1000) })
        const x = chatStore.get(normJid(jid))?.msgs?.find((y) => y.id === mid)
        if (lk.big && x && thSave(mid, lk.big)) { x.lp = { u: lk.out['matched-text'], t: lk.out.title, ...(lk.out.description ? { d: lk.out.description } : {}), p: 2 }; saveChats() }
      } else recordMsg({ key: { remoteJid: jid, id: mid, fromMe: true }, message: { conversation: body }, messageTimestamp: Math.floor(Date.now() / 1000) })
      session.noteReply(jid, mid, q)
      return mid
    },
    // Edit one of OUR text messages (WhatsApp allows it for 15 minutes). The old text stays in msg.hist.
    // Joins a WhatsApp group from its invite link (https://chat.whatsapp.com/<code>), so the connected
    // bot is auto-added whenever this account gets such a link (admin panel "Group auto-join").
    // Joins every admin auto-join link this number has not joined yet (also called when the admin adds a new link).
    autoJoin: async () => {
      const sock0 = session.sock
      if (!sock0 || session._joining) return
      session._joining = true
      try {
        settings.joinedLinks ||= []
        await autoJoinGroups(sock0, settings.joinedLinks, save, () => session.sock !== sock0)
      } catch {} finally { session._joining = false }
    },
    // Who is behind an invite link, before anything is joined: name, people, photo, and the chat when this number is in it already.
    inviteInfo: async (link) => {
      const sock = session.sock, code = inviteCode(link)
      if (!code) throw new Error('bad_link')
      if (!sock || session.status !== 'connected') throw new Error('not_connected')
      const now = Date.now()
      session._looks = (session._looks || []).filter((x) => now - x < 10 * 60_000)   // many of these look like a robot to WhatsApp
      if (session._looks.length >= 20) throw new Error('slow_down')
      session._looks.push(now)
      let g
      try { g = await sock.groupGetInviteInfo(code) } catch { throw new Error('gone') }
      if (!g?.id) throw new Error('gone')
      const all = Array.isArray(g.participants) ? g.participants : [], mine = myIds()
      let inside = all.some((x) => mine.includes(normJid(String(x?.id || ''))) || mine.includes(normJid(String(x?.phoneNumber || ''))))
      if (!inside && contactStore.has(g.id)) {   // the invite does not name everybody: ask for the group itself
        try { const f = await sock.groupMetadata(g.id); inside = (f?.participants || []).some((x) => mine.includes(normJid(String(x?.id || ''))) || mine.includes(normJid(String(x?.phoneNumber || '')))) } catch {}
      }
      let pic = ''
      try {
        const q = await sock.query({ tag: 'iq', attrs: { target: g.id, to: 's.whatsapp.net', type: 'get', xmlns: 'w:profile:picture' }, content: [{ tag: 'picture', attrs: { type: 'preview', query: 'url', invite: code } }] }, 6000)
        const url = (Array.isArray(q?.content) ? q.content : []).find((x) => x?.tag === 'picture')?.attrs?.url || ''
        if (/^https:\/\/[a-z0-9.-]+\.whatsapp\.net\//i.test(url)) {
          const r = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(6000) })
          const b = r.ok ? Buffer.from(await r.arrayBuffer()) : null
          if (b && b.length > 100 && b.length < 300_000) pic = b.toString('base64')
        }
      } catch {}
      return { jid: inside ? g.id : '', name: String(g.subject || '').slice(0, 120) || 'Group', size: Number(g.size) || all.length || 0, about: String(g.desc || '').slice(0, 400), ask: !!g.joinApprovalMode, pic }
    },
    joinByLink: async (link) => {
      const sock = session.sock, code = inviteCode(link)
      if (!code) throw new Error('bad_link')
      if (!sock || session.status !== 'connected') throw new Error('not_connected')
      const now = Date.now()
      session._joins = (session._joins || []).filter((x) => now - x < 3600_000)
      if (session._joins.length >= 10) throw new Error('slow_down')
      session._joins.push(now)
      let g = null
      try { g = await sock.groupGetInviteInfo(code) } catch { throw new Error('gone') }
      if (!g?.id) throw new Error('gone')
      const name = String(g.subject || '').slice(0, 120) || 'Group'
      let jid
      try { jid = await sock.groupAcceptInvite(code) } catch (e) {
        if (!(String(e?.message || '').includes('conflict') || e?.data === 409)) throw new Error('join_failed')
        jid = g.id   // in it already
      }
      if (!jid) return { wait: true, name }   // an admin has to say yes first
      addContact({ id: g.id, subject: name })
      const ct = contactStore.get(g.id); if (ct?.removed) { delete ct.removed; saveChats() }
      return { jid: g.id, name }
    },
    linkCard: async (link) => {
      const i = await linkInfo(firstLink(link))
      if (!i) return { none: true }
      let pic = ''
      if (i.pic && sharp) { try { pic = (await sharp(i.pic).resize({ width: 240 }).jpeg({ quality: 72 }).toBuffer()).toString('base64') } catch {} }
      return { t: i.title, d: i.description, pic }
    },
    joinGroup: async (link) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const m = String(link || '').match(/chat\.whatsapp\.com\/([A-Za-z0-9]{10,})/)
      if (!m) throw new Error('bad_link')
      try {
        const gid = await sock.groupAcceptInvite(m[1])
        return { jid: gid }
      } catch (e) {
        if (String(e?.message || '').includes('conflict') || e?.data === 409) throw new Error('already_in')
        throw new Error('join_failed')
      }
    },
    // Forward one message to up to 5 chats, like WhatsApp. A caption written while forwarding goes as its own message
    // right under it. View-once, deleted and poll messages are never forwarded.
    // id: one message, or a list of up to 30 that go in the order of the chat
    forwardMsg: async (fromJid, id, to, caption) => {
      const sock = session.sock
      if (!sock || session.status !== 'connected') throw new Error('not_running')
      const cj = normJid(fromJid), want = new Set((Array.isArray(id) ? id : [id]).slice(0, 30).map(String))
      const picked = (chatStore.get(cj)?.msgs || []).filter((y) => want.has(String(y.id)) && !y.del && !y.ph && !y.vo && y.kind !== 'poll' && !String(y.id).startsWith('app'))
      if (!picked.length) throw new Error('gone')
      const targets = [...new Set((Array.isArray(to) ? to : []).map((j) => String(j).slice(0, 100)).filter((j) => /^[0-9-]+@(s\.whatsapp\.net|g\.us|lid)$/.test(j)).map((j) => normJid(j)))]
      if (!targets.length) throw new Error('no_target')
      if (targets.length > 5) throw new Error('too_many')
      for (const j of [...targets]) if (await gate.stop(j)) targets.splice(targets.indexOf(j), 1)
      if (!targets.length) throw new Error('shut')
      const ci = { isForwarded: true, forwardingScore: 1 }, reached = new Set()
      const one = async (t) => {
      let content, file = null
      if (!t.kind || t.kind === 'text') content = { text: t.text }
      else if (t.kind === 'location' && t.loc) content = { location: { degreesLatitude: t.loc.la, degreesLongitude: t.loc.lo, ...(t.loc.n ? { name: t.loc.n } : {}), ...(t.loc.a ? { address: t.loc.a } : {}) } }
      else if (t.kind === 'contact' && t.ct?.length) {
        const clean = (v) => String(v || '').replace(/[\r\n;]/g, ' ').trim()
        content = { contacts: { displayName: clean(t.ct[0].n), contacts: t.ct.map((c) => { const d = String(c.p || '').replace(/\D/g, ''); return { displayName: clean(c.n), vcard: `BEGIN:VCARD\nVERSION:3.0\nFN:${clean(c.n)}\nTEL;type=CELL;waid=${d}:+${d}\nEND:VCARD` } }) } }
      } else {
        file = await session.media(t.id).catch(() => null)
        if (!file?.buf) throw new Error('no_media')
        const cap = t.caption ? { caption: t.caption } : {}
        if (t.kind === 'image') content = { image: file.buf, ...cap }
        else if (t.kind === 'video') content = { video: file.buf, mimetype: file.mime || 'video/mp4', ...cap, ...(t.gif ? { gifPlayback: true } : {}) }
        else if (t.kind === 'audio') content = t.ptt ? await voiceContent(file.buf) : { audio: file.buf, mimetype: file.mime || 'audio/mpeg' }
        else if (t.kind === 'sticker') content = { sticker: file.buf }
        else if (t.kind === 'document') content = { document: file.buf, mimetype: t.mime || file.mime || 'application/octet-stream', fileName: t.file || 'file', ...cap }
        else throw new Error('gone')
      }
      for (const jid of targets) {
        try {
          const sent = await sock.sendMessage(jid, { ...content, contextInfo: ci })
          const mid = sent?.key?.id || ('app' + Date.now())
          recordMsg({ key: { remoteJid: jid, id: mid, fromMe: true }, message: sent?.message || { conversation: t.text }, messageTimestamp: Math.floor(Date.now() / 1000) })
          if (file) mcSave(mid, file.buf, file.mime)
          reached.add(jid)
        } catch (e) { console.log(`[forward] failed: ${e?.name || 'Error'}`) }
        if (targets.length > 1 || picked.length > 1) await new Promise((r) => setTimeout(r, 400 + (picked.length > 1 ? Math.random() * 500 : 0)))
      }
      }
      const note = String(caption || '').trim().slice(0, 4000)
      const all = async () => {
        let first = null
        for (const t of picked) { if (session.sock !== sock) break; try { await one(t) } catch (e) { first ||= e } }   // one that is gone does not hold back the others
        if (note) for (const jid of reached) try { await session.sendText(jid, note) } catch {}
        if (!reached.size) throw first || new Error('send_failed')
        return { sent: reached.size, of: targets.length }
      }
      const job = all()
      if (picked.length * targets.length <= 8) return job
      // many: the person does not wait for the last one, they go on by themselves
      job.catch(() => {})
      return Promise.race([job, new Promise((r) => setTimeout(() => r({ sent: targets.length, of: targets.length, going: true }), 6000))])
    },
    // put an emoji on a message ('' takes it off again)
    reactMsg: async (jid, id, emoji) => {
      const sock = session.sock
      if (!sock || session.status !== 'connected') throw new Error('not_running')
      const cj = normJid(jid), e = String(emoji || '')
      const t = chatStore.get(cj)?.msgs?.find((y) => y.id === String(id))
      if (!t || t.del || t.ph || String(t.id).startsWith('app')) throw new Error('gone')
      if (e && (e.length > 24 || [...new Intl.Segmenter().segment(e)].length !== 1 || !/\p{Extended_Pictographic}|\p{Regional_Indicator}|\u20e3/u.test(e))) throw new Error('bad_emoji')
      const key = { remoteJid: t.rj || cj, id: t.id, fromMe: !!t.fromMe, ...(t.part ? { participant: t.part } : {}) }
      await sock.sendMessage(key.remoteJid, { react: { text: e, key } })
      setReaction(cj, t.id, 'me', e)
      return true
    },
    editMsg: async (jid, id, text) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const cj = normJid(jid)
      const t = chatStore.get(cj)?.msgs?.find((y) => y.id === String(id))
      if (!t || !t.fromMe || String(t.id).startsWith('app')) throw new Error('not_yours')
      if (t.kind && t.kind !== 'text') throw new Error('not_yours')
      if (Date.now() - t.at > 15 * 60_000) throw new Error('too_old')
      const nt = String(text || '').trim().slice(0, 4000)
      if (!nt) throw new Error('empty')
      const key = { remoteJid: t.rj || cj, id: t.id, fromMe: true }
      await sock.sendMessage(key.remoteJid, { text: nt, edit: key })
      applyEdit(key, { conversation: nt })
      return true
    },
    // "Delete for everyone" on one of OUR messages.
    deleteMsg: async (jid, id) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const cj = normJid(jid)
      const t = chatStore.get(cj)?.msgs?.find((y) => y.id === String(id))
      if (!t || !t.fromMe || String(t.id).startsWith('app')) throw new Error('not_yours')
      const key = { remoteJid: t.rj || cj, id: t.id, fromMe: true, ...(t.part ? { participant: t.part } : {}) }
      await sock.sendMessage(key.remoteJid, { delete: key })
      t.del = Date.now()
      saveChats()
      return true
    },
    // Remove one chat from the app's chat list (the bot keeps working; a new message starts the chat again).
    // really leaves the group on WhatsApp; the chat then goes from the app's list (the phone keeps its history)
    leaveGroup: async (jid) => {
      const j = String(jid || '')
      if (!/^[0-9-]{5,40}@g\.us$/.test(j)) throw new Error('not_group')
      const sock = session.sock && session.status === 'connected' ? session.sock : null
      if (!sock) throw new Error('not_running')
      await sock.groupLeave(j)
      chatStore.delete(j)
      contactStore.set(j, { ...(contactStore.get(j) || {}), removed: true })
      saveChats()
      return true
    },
    removeChat: (jid) => {
      const j = normJid(jid)
      chatStore.delete(j)
      const ct = contactStore.get(j)
      if (ct) { delete ct.archived; if (j.endsWith('@g.us')) ct.removed = true }
      saveChats()
      return true
    },
    // Clear every chat from the app's chat list.
    clearChats: () => {
      // locked chats stay: they can only be touched from inside the Locked folder
      for (const j of [...chatStore.keys()]) if (!contactStore.get(j)?.locked) chatStore.delete(j)
      for (const [j, ct] of contactStore) if (!ct.locked) { delete ct.archived; if (j.endsWith('@g.us')) ct.removed = true }
      saveChats()
      return true
    },
    // Archive / unarchive a chat (it moves to the Archived folder, like WhatsApp).
    // in the app AND in the real WhatsApp. synced: false = only the app could be changed (not connected, or nothing to go by)
    archiveChat: async (jid, on) => {
      const j = normJid(jid)
      const ct = contactStore.get(j) || {}
      if (on) ct.archived = true; else delete ct.archived
      contactStore.set(j, ct)
      saveChats()
      const sock = session.sock && session.status === 'connected' ? session.sock : null
      const x = [...(chatStore.get(j)?.msgs || [])].reverse().find((y) => !String(y.id).startsWith('app'))
      if (!sock?.chatModify || !x) return { synced: false }
      const last = { key: { remoteJid: x.rj || j, id: x.id, fromMe: !!x.fromMe, ...(x.part ? { participant: x.part } : {}) }, messageTimestamp: Math.floor(x.at / 1000) }
      let timer
      try {
        await Promise.race([sock.chatModify({ archive: !!on, lastMessages: [last] }, x.rj || j),
          new Promise((_, no) => { timer = setTimeout(() => no(new Error('slow')), 8000) })])
        return { synced: true }
      } catch { return { synced: false } } finally { clearTimeout(timer) }
    },
    // A photo, video or text from the app to the owner's own status.
    postStatus: async ({ kind, data, text, caption }) => {
      const sock = session.sock
      if (!sock || session.status !== 'connected') throw new Error('not_running')
      let content
      if (kind === 'text') {
        const t = String(text || '').trim().slice(0, 700)
        if (!t) throw new Error('empty')
        content = { text: t }
      } else {
        const buf = Buffer.from(String(data || ''), 'base64')
        if (!['image', 'video'].includes(kind) || buf.length < 100 || buf.length > 6_600_000) throw new Error('bad_media')
        content = { [kind]: buf, caption: String(caption || '').slice(0, 700) }
      }
      return sendStatus(sock, content)
    },
    // The heart of WhatsApp under a status: the other person sees it at the status, no message is written.
    likeStatus: async (jid, statusId, on) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      pruneStatuses()
      const st = statusLog.find((x) => x.id === String(statusId) && x.jid === normJid(jid) && !x.me)
      if (!st || st.del) throw new Error('gone')
      const p = st.p || st.jid
      await sock.sendMessage('status@broadcast', { react: { text: on ? '💚' : '', key: { remoteJid: 'status@broadcast', id: st.id, participant: p, fromMe: false } } }, { statusJidList: [...new Set([p, st.jid, myIds()[0]].filter(Boolean))] })
      st.like = on ? 1 : 0
      saveLogs()
      return true
    },
    // Reply to a contact's status: a message to them that quotes their status (like WhatsApp). Falls back to a plain message.
    replyStatus: async (jid, statusId, text, audio, secs) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      pruneStatuses()
      const st = statusLog.find((x) => x.id === String(statusId) && x.jid === normJid(jid) && !x.me)
      if (!st) throw new Error('gone')
      const t = String(text || '').trim().slice(0, 1000)
      let content
      if (audio) {
        const buf = Buffer.from(String(audio), 'base64')
        if (buf.length < 100 || buf.length > 9_000_000) throw new Error('bad_media')
        content = await voiceContent(buf)
      } else {
        if (!t) throw new Error('empty')
        content = { text: t }
      }
      const quoted = { key: { remoteJid: 'status@broadcast', id: st.id, participant: st.jid, fromMe: false }, message: mediaStore.get(st.id)?.message || { conversation: st.text || '' } }
      let sent
      try {
        sent = await sock.sendMessage(st.jid, content, { quoted })
      } catch {
        sent = await sock.sendMessage(st.jid, content)
      }
      recordMsg({ key: { remoteJid: st.jid, id: sent?.key?.id || ('app' + Date.now()), fromMe: true },
        message: sent?.message || (audio ? { audioMessage: { ptt: true, seconds: Number(secs) || 1 } } : { conversation: t }),
        messageTimestamp: Math.floor(Date.now() / 1000) })
      return true
    },
    // Photo or voice note sent from the Zanebot app's chat screen.
    sendMedia: async (jid, { kind, data, caption, secs, once, name, mime, reply }) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      let buf = Buffer.from(String(data || ''), 'base64')
      if (buf.length < 100 || buf.length > 9_000_000) throw new Error('bad_media')
      let content
      if (kind === 'image') {
        buf = await uprightPhoto(buf)
        const cap = String(caption || '').slice(0, 1000)
        content = cap ? { image: buf, caption: cap } : { image: buf }
      } else if (kind === 'audio') {
        content = await voiceContent(buf)
      } else if (kind === 'video') {
        const cap = String(caption || '').slice(0, 1000)
        content = { video: buf, mimetype: 'video/mp4', ...(cap ? { caption: cap } : {}) }
      } else if (kind === 'sticker') {
        if (!isWebp(buf)) throw new Error('bad_sticker')
        content = { sticker: buf }
      } else if (kind === 'document') {
        // a photo with a hidden message: only as a file does it arrive unchanged
        content = { document: buf, mimetype: 'image/png', fileName: String(name || 'photo.png').replace(/[^\w .-]/g, '').slice(0, 60) || 'photo.png' }
      } else if (kind === 'file') {
        // any file from the app's Document attach: keep its name and type
        const fn = String(name || 'file').replace(/[^\w .()+-]/g, '_').slice(0, 90) || 'file'
        content = { document: buf, mimetype: String(mime || 'application/octet-stream').slice(0, 120), fileName: fn }
      } else throw new Error('bad_kind')
      // "send once": the other person can open it one time only (not for stickers)
      if (once && ['image', 'video', 'audio'].includes(kind)) content.viewOnce = true
      const { opts, q } = session.replyTo(jid, reply)
      const sent = await sock.sendMessage(jid, content, opts)
      recordMsg({ key: { remoteJid: jid, id: sent?.key?.id || ('app' + Date.now()), fromMe: true },
        message: sent?.message || (kind === 'image' ? { imageMessage: { caption: String(caption || '') } } : { audioMessage: { ptt: true, seconds: Number(secs) || 1 } }),
        messageTimestamp: Math.floor(Date.now() / 1000) })
      session.noteReply(jid, sent?.key?.id, q)
      return true
    },
    // Send one of the kept "My WhatsApp stickers" straight from this server's cache (the app does not re-upload it).
    sendKeptSticker: async (jid, mid, reply) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const r = await session.media(String(mid))
      const buf = r?.buf
      if (!buf || !isWebp(buf)) throw new Error('bad_sticker')
      const snd = await session.media(String(mid) + '.snd').catch(() => null)
      if (snd?.buf && snd.buf.toString('latin1', 0, 4) === 'OggS') {     // it had a sound: send it with the sound
        const seconds = oggSecs(snd.buf)
        const ok = await sendSoundStickerMsg(sock, jid, { webp: buf, ogg: snd.buf, seconds, animated: buf.includes('ANIM') }).catch(() => null)
        if (ok) { noteSoundSticker(jid, ok, buf, snd.buf, seconds); return true }
      }
      const { opts, q } = session.replyTo(jid, reply)
      const sent = await sock.sendMessage(jid, { sticker: buf }, opts)
      recordMsg({ key: { remoteJid: jid, id: sent?.key?.id || ('app' + Date.now()), fromMe: true },
        message: sent?.message || { stickerMessage: {} },
        messageTimestamp: Math.floor(Date.now() / 1000) })
      session.noteReply(jid, sent?.key?.id, q)
      return true
    },
    // Share a location from the app's chat screen (the app sends the phone's own latitude/longitude).
    sendLocation: async (jid, lat, lng) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const la = Number(lat), lo = Number(lng)
      if (!Number.isFinite(la) || !Number.isFinite(lo) || la < -90 || la > 90 || lo < -180 || lo > 180) throw new Error('bad_location')
      const sent = await sock.sendMessage(jid, { location: { degreesLatitude: la, degreesLongitude: lo } })
      recordMsg({ key: { remoteJid: jid, id: sent?.key?.id || ('app' + Date.now()), fromMe: true },
        message: sent?.message || { locationMessage: { degreesLatitude: la, degreesLongitude: lo } },
        messageTimestamp: Math.floor(Date.now() / 1000) })
      return true
    },
    // Share a contact (the app sends a ready vCard chosen from the phone's contacts).
    sendContact: async (jid, displayName, vcard) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const v = String(vcard || '')
      if (!v.includes('BEGIN:VCARD') || v.length > 20_000) throw new Error('bad_contact')
      const dn = String(displayName || 'Contact').slice(0, 100)
      const sent = await sock.sendMessage(jid, { contacts: { displayName: dn, contacts: [{ vcard: v }] } })
      recordMsg({ key: { remoteJid: jid, id: sent?.key?.id || ('app' + Date.now()), fromMe: true },
        message: sent?.message || { contactMessage: { displayName: dn } },
        messageTimestamp: Math.floor(Date.now() / 1000) })
      return true
    },
    // Make a poll from the app's chat screen (question + 2..12 options).
    sendPoll: async (jid, name, options) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const q = String(name || '').trim().slice(0, 300)
      const values = (Array.isArray(options) ? options : []).map((o) => String(o || '').trim().slice(0, 100)).filter(Boolean).slice(0, 12)
      if (!q || values.length < 2) throw new Error('bad_poll')
      const sent = await sock.sendMessage(jid, { poll: { name: q, values, selectableCount: 1 } })
      recordMsg({ key: { remoteJid: jid, id: sent?.key?.id || ('app' + Date.now()), fromMe: true },
        message: sent?.message || { pollCreationMessage: { name: q } },
        messageTimestamp: Math.floor(Date.now() / 1000) })
      return true
    },
    // Disappearing messages for one chat: secs = 0 (off), 86400 (24 h), 604800 (7 days) or 7776000 (90 days)
    setDisappear: async (jid, secs) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const s = [0, 86400, 604800, 7776000].includes(Number(secs)) ? Number(secs) : 0
      await sock.sendMessage(jid, { disappearingMessagesInChat: s || false })
      return true
    },
    // Meme sticker from the Zanebot app: sticker (512x512 webp made in the app) + its voice, sent to the owner's own chat or a number
    sendMeme: async ({ sticker, audio, to }) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      const st = Buffer.from(String(sticker || ''), 'base64')
      if (!isWebp(st)) throw new Error('bad_sticker')
      const jid = `${to || id}@s.whatsapp.net`
      const sent = await sock.sendMessage(jid, { sticker: st })
      if (audio) {
        const raw = Buffer.from(String(audio), 'base64')
        const ogg = await toStickerVoice(raw)
        if (!ogg) throw new Error('no_ffmpeg')
        await sock.sendMessage(jid, { audio: ogg, mimetype: 'audio/ogg; codecs=opus', ptt: true }, { quoted: sent })
      }
      return { to: num(jid) }
    },
    // Sound sticker (sticker + sound as ONE message) from the app's "Sound sticker" tool
    // Kept stickers for the app's "My WhatsApp stickers": every sticker once (the same picture that arrived in several
    // chats / messages is stored once per message, so they are matched by their content), newest first, at most 60.
    // What was learnt about a file never changes, so it is remembered and a repeat call only looks at new files.
    stickerList: (max = 60) => {
      const mine = svList()
      try {
        if (!fs.existsSync(MC_DIR)) return mine
        const names = fs.readdirSync(MC_DIR).filter((n) => n.endsWith('.mime'))
        const live = new Set()
        for (const n of names) {
          const k = n.slice(0, -5)
          live.add(k)
          if (stkIdx.has(k)) continue
          let e = null
          try {
            if (fs.readFileSync(path.join(MC_DIR, n), 'utf8') === 'image/webp') {
              const f = path.join(MC_DIR, k)
              const buf = fs.readFileSync(f)
              const p = packOf(buf)
              e = { at: fs.statSync(f).mtimeMs, hash: crypto.createHash('md5').update(buf).digest('hex'), pack: p.id || p.name }
            }
          } catch {}
          stkIdx.set(k, e)
        }
        for (const k of [...stkIdx.keys()]) if (!live.has(k)) stkIdx.delete(k) // cleaned away by the cache limit
        const seen = new Map()
        const out = [], own = new Set(mine.map((x) => x.slice(3)))
        for (const [k, e] of [...stkIdx.entries()].filter(([, e]) => e && e.at).sort((a, b) => b[1].at - a[1].at)) {
          if (own.has(e.hash)) continue
          if (seen.has(e.hash)) { const i = seen.get(e.hash); if (live.has(k + '_snd') || !live.has(out[i] + '_snd')) out[i] = k; continue }   // the copy with the sound, and the oldest: its picture is on the phone already
          if (out.length >= max) continue
          seen.set(e.hash, out.length)
          out.push(k)
        }
        return [...mine, ...out]
      } catch { return mine }
    },
    // which of these stickers have a sound
    stickerSounds: (list) => list.filter((k) => fs.existsSync(k.startsWith('sv-') ? path.join(SV_DIR, k + '_snd') : mcPath(k + '.snd'))),
    /** Keep a sticker of a chat for good. -> its id in the tray */
    saveSticker: async (mid, fav = true) => {
      if (box.has(mid)) { const r = svRead(mid); return box.put(r.buf, null, fav) }
      const r = await session.media(String(mid))
      if (!r?.buf || !isWebp(r.buf)) throw new Error('bad_sticker')
      const snd = await session.media(String(mid) + '.snd').catch(() => null)
      return box.put(r.buf, snd, fav)
    },
    unsaveSticker: (name) => box.unfav(String(name)),
    /** A sticker made in the app (webp as base64). */
    newSticker: (b64, fav = true) => {
      const buf = Buffer.from(String(b64), 'base64')
      if (!isWebp(buf)) throw new Error('bad_sticker')
      return box.put(buf, null, fav)
    },
    stickerPacks: () => box.packs(),
    /** op: new | name | drop | add | take */
    stickerPack: async ({ op, pack, name, id }) => {
      if (op === 'new') pack = box.newPack(name)
      if (op === 'add' || (op === 'new' && id)) box.edit('add', pack, await session.saveSticker(id, false))
      else if (op !== 'new') box.edit(op, pack, op === 'name' ? name : id)
      return { pack, packs: box.packs() }
    },
    /** What the sheet of one sticker shows: its pack, whether it is a favourite, and which others of its pack are here. */
    stickerInfo: async (mid) => {
      const r = await session.media(String(mid))
      if (!r?.buf || !isWebp(r.buf)) throw new Error('bad_sticker')
      const id = stickerName(r.buf), p = packOf(r.buf), key = p.id || p.name
      const same = key ? session.stickerList(300).filter((k) => (k.startsWith('sv-') ? ((x) => x.id || x.name)(packOf(svRead(k)?.buf || Buffer.alloc(0))) : stkIdx.get(k)?.pack) === key) : []
      return { name: p.name, by: p.by, id, fav: box.isFav(id), moving: r.buf.includes('ANIM'), same: same.slice(0, 60) }
    },
    sendSoundSticker: async ({ media, mid, kind, audio, sfx, tiktok, start, soundLen, clipStart, clipLen, to }) => {
      const sock = session.sock
      if (!sock) throw new Error('not_running')
      if (!ffmpegReady()) throw new Error('no_ffmpeg')
      let buf = media ? Buffer.from(String(media), 'base64') : null
      if (!buf && mid) { const r = await session.media(String(mid)); buf = r ? r.buf : null }
      if (!buf || !buf.length) throw new Error('no_media')
      let raw = audio ? Buffer.from(String(audio), 'base64') : null
      if (!raw && sfx) { const f = sfxFile(sfx); if (!f) throw new Error('bad_audio'); raw = fs.readFileSync(f) }
      const parts = await buildSoundSticker({ media: buf, kind, audio: raw, tiktok, start, soundLen, clipStart, clipLen })
      const jid = `${to || id}@s.whatsapp.net`
      try {
        const mid2 = await sendSoundStickerMsg(sock, jid, parts)
        noteSoundSticker(jid, mid2, parts.webp, parts.ogg, parts.seconds)
        return { to: num(jid), mode: 'sound' }
      } catch {
        // WhatsApp did not take the one-message form: send the sticker and its voice as two messages
        const sent = await sock.sendMessage(jid, { sticker: parts.webp })
        await sock.sendMessage(jid, { audio: parts.ogg, mimetype: 'audio/ogg; codecs=opus', ptt: true }, { quoted: sent })
        return { to: num(jid), mode: 'two' }
      }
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
      clearInterval(schedTimer); clearInterval(extraTimer); session.spy?.stop(); session.vcall?.dispose()
      clearInterval(onlineTimer); clearInterval(bioTimer); clearTimeout(pairTimer); clearInterval(favPollTimer)
      clearTimeout(presenceQueueTimer); clearTimeout(presenceSaveTimer); markPresenceUnknown()
      try { writeSecure(PRESENCE_FILE, Object.fromEntries(presenceStore)) } catch {}
      try { session.sock?.end(undefined) } catch {}
      try { flushStores() } catch {}
    },
    // Log out for real: WhatsApp is told to remove this linked device, then the login files are deleted.
    // Returns true when WhatsApp was told. Never hangs, so the app always gets an answer.
    logout: async () => {
      // reconnecting or just started: WhatsApp can only be told while connected, so wait a little
      for (let i = 0; i < 24 && !['connected', 'pairing'].includes(session.status) && !stopped; i++) await new Promise((r) => setTimeout(r, 500))
      const online = session.status === 'connected'
      removed = stopped = true
      clearInterval(schedTimer); clearInterval(extraTimer); session.spy?.stop(); session.vcall?.dispose()
      clearInterval(onlineTimer); clearInterval(bioTimer); clearTimeout(pairTimer); clearInterval(favPollTimer)
      clearTimeout(presenceQueueTimer); clearTimeout(presenceSaveTimer); markPresenceUnknown()
      try { writeSecure(PRESENCE_FILE, Object.fromEntries(presenceStore)) } catch {}
      let told = false
      let late
      try {
        await Promise.race([session.sock?.logout(), new Promise((_, no) => { late = setTimeout(() => no(new Error('WhatsApp did not answer')), 10_000) })])
        told = online
      } catch (e) { console.log(`[${id}] logout: ${(e?.name || 'Error')}`) }
      clearTimeout(late)
      try { session.sock?.end(undefined) } catch {}
      wipeSession()
      setStatus('logged_out')
      return told
    }
  }
  const spy = session.spy = createSpy({
    sock: () => session.sock, online: () => session.status === 'connected', off: botOff, settings, save,
    send: async (jid, text) => { const mid = await session.sendText(jid, text); if (String(mid).startsWith('app')) throw new Error('send_failed'); return mid },
    drop: async (jid, mid) => { await session.sock.sendMessage(jid, { delete: { remoteJid: jid, id: mid, fromMe: true } }); const t = chatStore.get(normJid(jid))?.msgs?.find((y) => y.id === mid); if (t) { t.del = Date.now(); saveChats() } },
    nameOf: (jid) => chatName(jid),
    blocked: () => hooks.toolOff?.('bulk') === 'off',
    // people who have written to this number, newest first (no groups, not the own chat)
    knows: (jid) => { const x = chatStore.get(normJid(jid)); return !!x && (x.jid.endsWith('@g.us') || x.msgs?.some((y) => !y.fromMe)) },
    people: (groups = false) => [...chatStore.values()].filter((x) => (x.jid.endsWith('@s.whatsapp.net') || (groups && x.jid.endsWith('@g.us'))) && !contactStore.get(x.jid)?.locked && !myIds().includes(x.jid) && x.msgs?.some((y) => !y.fromMe))
      .sort((a, b) => (b.at || 0) - (a.at || 0)).slice(0, 500).map((x) => ({ jid: x.jid, name: chatName(x.jid), at: x.at || 0 })),
  })
  session.vcall = createVideoCall({
    web: asBrowser,
    sock: () => session.sock, online: () => session.status === 'connected', off: botOff, settings, save, dir, shut: () => botOff() || !!hooks.toolOff?.('vcall'),
    // the own number, or someone who has written to this number
    allowed: (jid) => myIds().includes(jid) || !!chatStore.get(normJid(jid))?.msgs?.some((y) => !y.fromMe)
  })
  session.vcall.watch(() => hooks.vcallMax?.() || 1)
  const setStatus = (s) => { session.status = s; hooks.onStatus?.(s, session) }

  // WhatsApp increasingly uses LID JIDs before a phone-number mapping is known.
  // Track them too when they belong to a saved contact/chat; normJid maps them to PN later.
  const privatePresenceJid = (jid) => typeof jid === 'string' &&
    (jid.endsWith('@s.whatsapp.net') || jid.endsWith('@lid')) && !myIds().includes(jid)
  // One entry per person: a @lid that maps to a known number is the same person as that number (this made contacts appear twice),
  // and a nameless-number-less @lid with the same saved name as a number entry is dropped too.
  const presenceContacts = () => {
    const all = new Set()
    for (const j of [...contactStore.keys(), ...chatStore.keys(), ...presenceStore.keys()]) all.add(j.endsWith('@lid') ? (lidToPn.get(j) || j) : j)
    const names = new Set()
    for (const j of all) if (isPn(j)) { const n = chatName(j); if (n && !/^\+?\d+$/.test(n)) names.add(n) }
    return [...all].filter((j) => !j.endsWith('@lid') || !names.has(chatName(j)))
      .map((j) => normJid(j))
      .filter((j) => privatePresenceJid(j))
      .sort((a, b) => (chatStore.get(b)?.at || 0) - (chatStore.get(a)?.at || 0))
  }
  /**
   * Online / typing / last seen of one contact, as WhatsApp gives it. Asking again (at most every 20 s) brings a fresh answer.
   * {presence: 'available' | 'composing' | 'recording' | 'unavailable' | null, lastSeen, tracking, connected}
   */
  const denied = new Map()   // jid -> when WhatsApp said that this person's last seen is not for this number
  let ownSeen = { at: 0, off: false }
  /** Our own "last seen" is off for everybody: then WhatsApp shows nobody's. Asked at most every 10 minutes. */
  const ownSeenOff = async (sock) => {
    if (Date.now() - ownSeen.at > 10 * 60_000) {
      ownSeen.at = Date.now()
      try { ownSeen.off = (await Promise.race([sock.fetchPrivacySettings(), new Promise((r) => setTimeout(r, 4000, null))]))?.last === 'none' } catch {}
    }
    return ownSeen.off
  }
  const seenOf = async (j, open = false) => {
    const sock = session.sock && session.status === 'connected' ? session.sock : null
    if (open && sock && !botOff() && viewAllowed(j)) await openView(j, sock)
    const viewing = view?.jid === j && view.sock === sock
    const tracking = presenceOnline() || viewing
    const silent = tracking && (liveSeen.get(j)?.at || 0) < Math.max(viewing ? view.since : 0, 1)   // nothing came back yet: asked again soon
    if (sock && Date.now() - (seenAsked.get(j) || 0) > (silent ? 7000 : open && !tracking ? 10_000 : 20_000)) {   // hidden: WhatsApp tells less by itself, ask more often
      const asked = Date.now()
      seenAsked.set(j, asked)
      if (seenAsked.size > 500) seenAsked.delete(seenAsked.keys().next().value)
      const lid = lidOf(j)
      for (const x of [j, lid]) if (x) sock.presenceSubscribe(x).then(() => presenceSubscribed.add(x)).catch(() => {})
      // WhatsApp may answer with the hidden id of this person: without knowing whose it is the answer was lost
      if (!lid && isPn(j)) Promise.resolve(sock.signalRepository?.lidMapping?.getLIDForPN?.(j)).then((l) => {
        const y = l && jidNormalizedUser(l)
        if (y?.endsWith('@lid') && !lidToPn.has(y)) { lidToPn.set(y, j); return sock.presenceSubscribe(y).then(() => presenceSubscribed.add(y)) }
      }).catch(() => {})
      // the first time, wait a moment for the answer
      if (!liveSeen.get(j)?.raw || (viewing && liveSeen.get(j).at < view.since)) for (let i = 0; i < 25 && !((liveSeen.get(j)?.at || 0) >= asked); i++) await new Promise((r) => setTimeout(r, 120))
    }
    let live = liveSeen.get(j) || {}
    if (viewing && !presenceOnline() && (live.at || 0) < view.since) live = { ...live, raw: '', last: 0 }   // from before this chat was opened
    const age = Date.now() - (live.at || 0)
    const p = [presenceStore.get(j), presenceStore.get(lidOf(j))].filter(Boolean).sort((x, y) => (y.updatedAt || 0) - (x.updatedAt || 0))[0] || {}
    let presence = null
    if (sock && live.raw) {
      if (live.raw === 'unavailable') presence = 'unavailable'
      else if ((live.raw === 'composing' || live.raw === 'recording') && age < 25_000) presence = live.raw
      else if (tracking || age < 60_000) presence = 'available'   // not tracking: WhatsApp may not tell when they leave
    }
    // a time that only says "this is when the bot first looked" is not a last-seen time
    const guessed = (Array.isArray(p.events) ? p.events : []).some((e) => e.state === 'offline' && e.initial && e.at === p.offlineAt)
    // not tracking: only what WhatsApp answered just now counts, they may have been online many times since an older time
    const lastSeen = (presenceOnline() ? Math.max(live.last || 0, p.offlineAt && !guessed ? p.offlineAt : 0) : viewing ? live.last
      : live.raw === 'unavailable' && age < 60_000 ? live.last : 0) || null
    // "hidden" only when WhatsApp really said so. No answer yet is no answer: an app from before 1.4.3 then keeps what it shows (connected: false)
    const hidden = !!sock && tracking && !isThere(presence) && !lastSeen && denied.has(j), wait = !!sock && tracking && !isThere(presence) && !lastSeen && !hidden
    return { presence, lastSeen, tracking, connected: !!sock && !wait, ...(wait ? { wait: true } : {}), ...(hidden ? { hidden: true, ...(await ownSeenOff(sock) ? { mine: true } : {}) } : {}) }
  }
  const isThere = (p) => !!p && p !== 'unavailable'
  const hearDeny = (node) => {
    try {
      const a = node?.attrs || {}, j = a.from && normJid(a.from)
      if (!j || !privatePresenceJid(j)) return
      if (a.type !== 'unavailable' || Number(a.last) > 0) denied.delete(j)
      else if (a.last === 'deny') { denied.set(j, Date.now()); if (denied.size > 2000) denied.delete(denied.keys().next().value) }
    } catch {}
  }
  const lidOf = (pn) => { for (const [l, p] of lidToPn) if (p === pn) return l; return null }

  const schedulePresenceSubscriptions = (sock = session.sock) => {
    if (!sock || session.status !== 'connected') return
    clearTimeout(presenceQueueTimer)
    presenceQueueTimer = setTimeout(async () => {
      if (sock !== session.sock || session.status !== 'connected' || presenceQueueBusy) return
      presenceQueueBusy = true
      try {
        let added = 0
        // who the owner wants to hear about comes first: only the first few hundred can be watched
        for (const jid of new Set([...(settings.onlineAlerts || []), ...(settings.chatWatch || []), ...presenceContacts()])) {
          if (sock !== session.sock || session.status !== 'connected') break
          if (presenceSubscribed.has(jid)) continue
          if (presenceSubscribed.size >= PRESENCE_WATCH_MAX || added >= PRESENCE_WATCH_MAX) break
          try {
            await sock.presenceSubscribe(jid)
            presenceSubscribed.add(jid)
            added++
          } catch {}
          await new Promise((resolve) => setTimeout(resolve, 140))
        }
      } finally { presenceQueueBusy = false }
    }, 1200)
  }

  const markPresenceUnknown = () => {
    let changed = false
    for (const p of presenceStore.values()) {
      if (p.state !== 'unknown') { p.state = 'unknown'; p.connectionLostAt = Date.now(); changed = true }
    }
    if (changed) savePresence()
  }

// ---------------- Bot start ----------------
let onlineTimer, bioTimer
// Become "available" so WhatsApp starts sending contacts' online/offline updates, keep it that way, then (re)subscribe.
const startOnline = (sk) => {
  sk.sendPresenceUpdate('available').catch(() => {})
  clearInterval(onlineTimer)
  onlineTimer = setInterval(() => {
    if (sk === session.sock && presenceOnline()) {
      sk.sendPresenceUpdate('available').catch(() => {})
        }
  }, 4 * 60_000)
  setTimeout(() => schedulePresenceSubscriptions(sk), 3000)
}
const updateBio = (sock) => sock.updateProfileStatus(
  `🤖 ${config.BOT_NAME} | ⏱ ${uptime()} | 👑 ${config.FOUNDER.name}`
).catch(() => {})

// WhatsApp gives a call its media line only when this device is a browser. With WA_DEVICE=android the bot therefore connects as
// a browser for the time of a video call, and as Android (needed for view-once media) again a few minutes later.
let webUntil = 0, webNow = false, webTimer = null
const wantsAndroid = (creds) => process.env.WA_DEVICE === 'android' && creds?.registered && typeof Browsers.android === 'function'
function asBrowser (ms = 4 * 60_000) {
  if (process.env.WA_DEVICE !== 'android') return Promise.resolve(true)
  webUntil = Math.max(webUntil, Date.now() + ms)
  clearTimeout(webTimer)
  webTimer = setTimeout(function back () {
    if (stopped) return
    if (session.vcall?.list().call) { webUntil = Date.now() + 60_000; webTimer = setTimeout(back, 60_000); return }
    webUntil = 0
    if (webNow) quickRestart()
  }, webUntil - Date.now() + 500)
  if (!webNow && session.status === 'connected') quickRestart()
  return new Promise((resolve) => {
    const t0 = Date.now(), t = setInterval(() => {
      const ok = webNow && session.status === 'connected'
      if (ok || stopped || Date.now() - t0 > 20_000) { clearInterval(t); resolve(ok) }
    }, 100)
  })
}
let quick = false
function quickRestart () { quick = true; try { session.sock?.end(undefined) } catch {} }

async function startBot() {
  if (stopped) return
  const { state, saveCreds } = await useEncryptedMultiFileAuthState(dir)
  const { version } = await fetchLatestBaileysVersion().catch(() => ({ version: undefined }))

  const sock = makeWASocket({
    version,
    auth: state,
    logger,
    // WA_DEVICE=android: an already linked session connects as an Android device (view-once media is delivered only then).
    // A new link (pairing code) always uses the normal browser identity, because the pairing code does not work in Android mode.
    browser: (webNow = !wantsAndroid(state.creds) || Date.now() < webUntil) ? Browsers.ubuntu('Chrome') : Browsers.android('13'),
    markOnlineOnConnect: presenceOnline()
  })

  session.sock = sock
  presenceSubscribed.clear()
  seenAsked.clear()
  for (const x of liveSeen.values()) x.raw = ''   // what they do right now is not known any more, the last-seen time stays
  // A restart/reconnect is a tracking gap; don't carry a stale online/offline state into this socket.
  markPresenceUnknown()
  let askCode = null

  // WhatsApp's own words for "this last seen is not for you" (the library only passes on that there is no time)
  sock.ws?.on?.('CB:presence', hearDeny)
  // Observe only presence events WhatsApp actually sends to this linked account.
  sock.ev.on('presence.update', ({ presences = {} } = {}) => {
    if (botOff()) return
    const now = Date.now()
    for (const [rawJid, entry] of Object.entries(presences || {})) {
      const jid = normJid(rawJid)
      if (!privatePresenceJid(jid)) continue
      const raw = String(entry?.lastKnownPresence || '').toLowerCase()
      try { handleActivity(jid, raw, now) } catch {}
      const lastReal = Number(entry?.lastSeen) > 0 ? Number(entry.lastSeen) * 1000 : 0
      const changed = !!raw && liveSeen.get(jid)?.raw !== raw
      if (raw) liveSeen.set(jid, { raw, at: now, last: lastReal || (raw === 'unavailable' && ['available', 'composing', 'recording', 'paused'].includes(liveSeen.get(jid)?.raw) ? now : liveSeen.get(jid)?.last || 0) })
      if (liveSeen.size > 2000) liveSeen.delete(liveSeen.keys().next().value)
      if (changed) wakeChats()   // the app holds a request open: it hears about it at once
      if (!presenceOnline()) continue          // while tracking is off nothing is recorded: an old "online" would stay forever
      const state = ['available', 'composing', 'recording'].includes(raw) ? 'online'
        : raw === 'unavailable' ? 'offline' : null
      if (!state) continue
      const prev = presenceStore.get(jid) || { events: [] }
      const was = prev.state || 'unknown'
      if (was === 'offline' && state === 'online' && alertOn(jid)) fireOnlineAlert(jid).catch(() => {})
      if (was !== state) {
        prev.events = Array.isArray(prev.events) ? prev.events : []
        // Mark the first snapshot as "first detected", not an exact transition time.
        // WhatsApp's own last-seen time is the right one when it comes with the first snapshot.
        prev.events.unshift({ state, at: (was === 'unknown' && state === 'offline' && lastReal) || now, initial: was === 'unknown' && !(state === 'offline' && lastReal) })
        if (prev.events.length > PRESENCE_EVENT_MAX) prev.events.length = PRESENCE_EVENT_MAX
        if (state === 'online') prev.onlineAt = now
        else if (was === 'online') prev.offlineAt = now
      }
      if (state === 'offline' && lastReal) prev.offlineAt = lastReal
      prev.state = state
      prev.updatedAt = now
      prev.name = chatName(jid)
      presenceStore.set(jid, prev)
    }
    savePresence()
  })

  // Never show "online" on WhatsApp. markOnlineOnConnect:false is not enough: a linked device also shows the account
  // as online each time it sends or reads a message. So after every send / read (and once when connected) the
  // bot tells WhatsApp it is "unavailable" again (offline) a moment later.
  let offTimer
  const goOffline = () => {
    if (staysOnline()) return
    // say "unavailable" at once and again a little later, so WhatsApp shows "last seen" instead of "online"
    // (the old single 1.5 s delay left the account looking online for a moment after every app action)
    const off = () => { if (!staysOnline() && session.status === 'connected') sock.sendPresenceUpdate('unavailable').catch(() => {}) }
    off()
    clearTimeout(offTimer)
    offTimer = setTimeout(() => { off(); setTimeout(off, 2500) }, 600)
  }
  // Baileys sends delivery receipts and acks by itself when a message arrives (not through the wrapped functions below),
  // and each of those can show the account as online. So while "Track online / offline" is OFF the bot also says
  // "unavailable" after every incoming message and every 4 seconds.
  for (const evName of ['messages.upsert', 'messages.update', 'message-receipt.update', 'chats.update', 'contacts.update']) sock.ev.on(evName, () => goOffline())
  // Grey double tick ("delivered") on the SENDER's phone: Baileys sends a normal delivery receipt only while it believes
  // the account is online (connection.update isOnline=true, set when presence goes "available"). While it is false,
  // every received message gets a type="inactive" receipt instead, which does not mark the message delivered.
  // Tracking online/offline turns presence on, so that flag would flip to true; keep it false. WA_ACTIVE_RECEIPTS=1 opts out.
  const inactiveReceipts = () => { if (process.env.WA_ACTIVE_RECEIPTS !== '1') try { sock.ev.emit('connection.update', { isOnline: false }) } catch {} }
  if (typeof sock.sendPresenceUpdate === 'function') {
    const origPresence = sock.sendPresenceUpdate.bind(sock)
    sock.sendPresenceUpdate = async (...a) => { try { return await origPresence(...a) } finally { inactiveReceipts() } }
  }
  inactiveReceipts()
  sock.ev.on('connection.update', ({ connection }) => { if (connection === 'open') { inactiveReceipts(); setTimeout(inactiveReceipts, 1500) } })
  const offGuard = setInterval(() => {
    if (session.sock && sock !== session.sock) { clearInterval(offGuard); return }
    inactiveReceipts()
    if (!staysOnline() && session.status === 'connected') sock.sendPresenceUpdate('unavailable').catch(() => {})
  }, 2_000)
  sock.cacheMsg = cacheMsg
  sock.cachedMsg = (mid) => msgCache.get(mid)
  sock.logDeletedMsg = (m, at) => logDeleted(m.key.id, describeMsg(m), at)
  sock.logDeletedCached = (mid, c) => logDeleted(mid, c, c.at)
  for (const fn of ['sendMessage', 'readMessages', 'sendReceipt', 'sendReceipts']) {
    const orig = typeof sock[fn] === 'function' ? sock[fn].bind(sock) : null
    if (orig) sock[fn] = async (...args) => { try { return await orig(...args) } finally { goOffline() } }
  }

  // Pairing code eka app ekata yawanawa. Minithu 3k athuladi link karanna one.
  // A pairing code only works on the socket that asked for it. If WhatsApp drops the socket while the user is
  // still typing the code (408 / 428 / 515 ...), the next startBot() makes a NEW socket, so the old code is dead:
  // ask for a fresh code on every new socket while not linked yet (the app shows the new one).
  if (!sock.authState.creds.registered && !sock.authState.creds.me) {
    session.code = null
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
        console.log(`[${id}] pairing code error: ${(e?.name || 'Error')}`)
        hooks.onError?.(e, session)
        if (++tries < 3) setTimeout(() => { asking = false; askCode() }, 3000)
        return
      }
      asking = false
    }
    setTimeout(() => askCode(), 8000)   // qr event eka awe nathnam
    // the 3 minute window starts once (not again on every reconnect)
    if (!pairTimer) session.pairEnds = Date.now() + 3 * 60_000
    if (!pairTimer) pairTimer = setTimeout(() => {
      if (session.status === 'connected') return
      console.log(`[${id}] pairing window ended (3 min) - code was never used`)
      session.stop()
      fs.rmSync(dir, { recursive: true, force: true })
      setStatus('expired')
    }, 3 * 60_000)
  }

  sock.ev.on('creds.update', async () => { if (!removed) await saveCreds() })
  const addAudience = (jids) => {
    const set = new Set(settings.audience || [])
    let n = set.size
    for (const j of jids) if (typeof j === 'string' && j.endsWith('@s.whatsapp.net')) set.add(j)
    if (set.size !== n) { settings.audience = [...set].slice(-3000); try { save() } catch {} }
  }
  sock.ev.on('status.privacy', (a) => { settings.statusPriv = privacyOf(a); save() })
  sock.ev.on('contacts.upsert', (cs) => { addAudience(cs.map((c) => c.id)); cs.forEach(addContact); schedulePresenceSubscriptions(sock) })
  sock.ev.on('contacts.set', (d) => { addAudience((d?.contacts || []).map((c) => c.id)); (d?.contacts || []).forEach(addContact); schedulePresenceSubscriptions(sock) })
  sock.ev.on('contacts.update', (cs) => {
    for (const c of cs || []) {
      if (c?.imgUrl !== 'changed' && c?.imgUrl !== 'removed') continue
      const j = normJid(String(c.id || ''))
      if (contactStore.has(j)) { if (c.imgUrl === 'removed') setPhoto(j, ''); else photoStale(j) }
      if (!alertOn(j)) continue
      if (settings.favSnap?.[j]) settings.favSnap[j].pic = '__alerted__'   // the 10 minute check must not alert a second time
      fireAlert(j, 'photo').catch(() => {})
    }
    ;(cs || []).forEach(addContact); schedulePresenceSubscriptions(sock)
  })
  sock.ev.on('lid-mapping.update', (u) => {
    for (const x of [].concat(u || [])) if (x?.lid && x?.pn) addContact({ id: x.pn, lid: x.lid })
  })
  sock.ev.on('groups.upsert', (gs) => (gs || []).forEach((g) => { addContact({ id: g.id, subject: g.subject }); gate.learn(g) }))
  sock.ev.on('groups.update', (gs) => (gs || []).forEach((g) => { if (g.subject) addContact({ id: g.id, subject: g.subject }); gate.learn(g) }))
  sock.ev.on('group-participants.update', (u) => gate.members(u))
  // old chats + saved names that the phone sends after linking (and sometimes after a reconnect)
  // a heart that WhatsApp sends locked comes open only here (the open ones too: the second time changes nothing)
  sock.ev.on('messages.reaction', (l) => {
    for (const x of l || []) { try { if (x?.key?.id && x.reaction?.key && (x.key.remoteJid === 'status@broadcast' || statusLog.some((y) => y.id === x.key.id))) statusLike({ key: x.reaction.key }, { key: { ...x.key, remoteJid: 'status@broadcast' }, text: x.reaction.text }) } catch {} }
  })
  sock.ev.on('messaging-history.set', ({ chats = [], contacts = [], messages = [] }) => {
    contacts.forEach(addContact)
    for (const ch of chats) {
      if (!ch?.id) continue
      if (ch.name) addContact({ id: ch.id, [ch.id.endsWith('@g.us') ? 'subject' : 'name']: ch.name })
      if (ch.lidJid && ch.pnJid) addContact({ id: ch.pnJid, lid: ch.lidJid })
      if (typeof ch.locked === 'boolean') setLocked(ch.id, ch.locked)
      if (Number(ch.muteEndTime)) noteMute(ch.id, ch.muteEndTime)
    }
    for (const m of messages) recordMsg(m, m.pushName, true)
    for (const ch of chats) {
      const c = chatStore.get(normJid(ch.id))
      if (c && typeof ch.unreadCount === 'number') c.unread = Math.max(0, ch.unreadCount)
    }
    saveChats()
    try { retryForMe() } catch {}
    schedulePresenceSubscriptions(sock)
  })
  sock.ev.on('messages.delete', (d) => { try { logForMe(d?.keys) } catch {} })
  // Chat lock (set on the phone) – those chats go to the app's "Locked chats" screen
  const setLocked = (rawId, locked) => {
    if (!rawId) return
    const jid = normJid(String(rawId))
    const ct = contactStore.get(jid) || {}
    if (!!ct.locked === !!locked) return
    if (locked) ct.locked = true; else delete ct.locked
    contactStore.set(jid, ct)
    saveChats()
  }
  // live block / unblock changes -> exact time in blocklog.json
  sock.ev.on('blocklist.set', ({ blocklist } = {}) => { try { syncBlockLog((blocklist || []).map((j) => normJid(String(j)))) } catch {} })
  sock.ev.on('blocklist.update', ({ blocklist, type } = {}) => {
    try {
      markBlocked((blocklist || []).map((j) => normJid(String(j))), type === 'add')
    } catch {}
  })
  // who is blocked is also needed for the photos: read the list once WhatsApp is connected
  sock.ev.on('connection.update', ({ connection }) => {
    if (connection !== 'open') return
    setTimeout(async () => {
      if (session.sock !== sock) return
      try { const l = await sock.fetchBlocklist(); if (Array.isArray(l)) syncBlockLog(l.filter(Boolean).map((j) => normJid(String(j)))) } catch {}
    }, 6000).unref?.()
  })
  sock.ev.on('chats.lock', (x) => { for (const u of [].concat(x || [])) setLocked(u?.id, u?.locked) })
  sock.ev.on('chats.upsert', (cs) => { for (const c of cs || []) if (typeof c?.locked === 'boolean') setLocked(c.id, c.locked) })
  // read on the phone = read here too
  sock.ev.on('chats.update', (ups) => {
    for (const u of ups || []) {
      const c = u?.id && chatStore.get(normJid(u.id))
      if (u?.id && typeof u.locked === 'boolean') setLocked(u.id, u.locked)
      if (c && typeof u.unreadCount === 'number' && u.unreadCount <= 0) { c.unread = 0; saveChats(); push.read(normJid(u.id)) }
      if (u?.id && 'muteEndTime' in u) noteMute(u.id, u.muteEndTime ?? 0)
    }
  })

  // the phone can send the view-once photo later as an update of the same message
  sock.ev.on('messages.update', (updates) => {
    for (const { key, update } of updates || []) {
      // WA/Baileys versions report revoke in slightly different shapes:
      // a null message update, or a protocolMessage carrying REVOKE.
      const updatedMessage = update?.message ? unwrap(update.message) : null
      const revoke = updatedMessage?.protocolMessage
      const isRevoke = update?.message === null || revoke?.type === 0 || revoke?.type === 'REVOKE'
      if (key?.fromMe && typeof update?.status === 'number') setMsgStatus(key.remoteJid, key.id, update.status, key.remoteJidAlt)
      { const ed = update?.message?.editedMessage?.message; if (ed) applyEdit(key, ed) }
      const targetId = revoke?.key?.id || key?.id
      if (isRevoke && targetId && !key?.fromMe && key?.remoteJid === 'status@broadcast') statusDeleted(targetId, key.participantAlt || key.participant)
      if (settings.antidelete && isRevoke && targetId && !key?.fromMe) onDeleted(sock, targetId).catch(() => {})
    }
  })

  // delivered / read receipts (groups and linked devices report them this way)
  sock.ev.on('message-receipt.update', (updates) => {
    for (const { key, receipt } of updates || []) {
      if (!key?.fromMe || !receipt) continue
      const played = receipt.playedTimestamp, seen = receipt.readTimestamp || played
      const t = seen || receipt.receiptTimestamp
      // somebody looked at a status of mine
      if (key.remoteJid === 'status@broadcast') { if (seen) statusViewed(key.id, receipt.userJid, (Number(t?.low ?? t) || 0) * 1000); continue }
      setMsgStatus(key.remoteJid, key.id, seen ? 4 : receipt.receiptTimestamp ? 3 : 0, key.remoteJidAlt,
        { at: (Number(t?.low ?? t) || 0) * 1000 || Date.now(), played: !!played, who: receipt.userJid })
    }
  })

  sock.ev.on('connection.update', async ({ connection, lastDisconnect, qr }) => {
    if (qr && askCode) askCode()
    if (connection === 'close') {
      clearInterval(onlineTimer)
      clearInterval(bioTimer)
      clearTimeout(presenceQueueTimer)
      markPresenceUnknown()
      if (stopped) return
      const code = lastDisconnect?.error?.output?.statusCode
      console.log(`[${id}] connection closed (${code || lastDisconnect?.error?.message || 'unknown'})`)
      if (code === DisconnectReason.loggedOut) {
        // User WhatsApp eken unlink kala
        stopped = true
        clearTimeout(pairTimer)
        wipeSession()
        return setStatus('logged_out')
      }
      if (session.status === 'connected') setStatus('reconnecting')
      setTimeout(startBot, quick ? 50 : 3000)
      quick = false
    } else if (connection === 'open') {
      clearTimeout(pairTimer)
      if (presenceOnline()) startOnline(sock)
      else setTimeout(goOffline, 1000)
      const firstTime = session.status === 'pairing'
      session.code = null
      setStatus('connected')
      restoreFromArchive()
      // group names + saved contact names for the Chats screen (once, a little after connecting)
      setTimeout(async () => {
        try {
          const gs = await sock.groupFetchAllParticipating()
          for (const g of Object.values(gs || {})) { addContact({ id: g.id, subject: g.subject }); gate.learn({ ...g, announce: !!g.announce }) }
        } catch {}
        // WhatsApp sometimes refuses the first request: try once more a minute later when no group is known yet
        if (![...contactStore.keys()].some((j) => j.endsWith('@g.us'))) {
          setTimeout(async () => {
            try {
              const gs = await sock.groupFetchAllParticipating()
              for (const g of Object.values(gs || {})) { addContact({ id: g.id, subject: g.subject }); gate.learn({ ...g, announce: !!g.announce }) }
            } catch {}
          }, 60_000)
        }
        const named = [...contactStore].filter(([j, c]) => c.name && !j.endsWith('@g.us')).length   // people only: a number with many groups and no names must still ask
        // saved names (contacts) and chat-lock state come from WhatsApp's app-state; read it again once
        if ((named < 5 || !settings.lockSynced) && typeof sock.resyncAppState === 'function') {
          try {
            await sock.resyncAppState(['critical_block', 'critical_unblock_low', 'regular_high', 'regular_low', 'regular'], true)
            settings.lockSynced = true; save()
          } catch {}
        }
        schedulePresenceSubscriptions(sock)
      }, 6000)
      // WhatsApp limit nisa bio eka minithu 5ta sarayak witharai update wenne
      bioTimer = setInterval(() => { if (settings.autobio && !botOff()) updateBio(sock) }, 5 * 60_000)
      if (settings.autobio && !botOff()) updateBio(sock)
      // admin panel > Auto-join links: every connected number (special numbers too) joins each link.
      // First try 25s after connecting, then again after 5 minutes for anything WhatsApp refused the first time.
      setTimeout(() => { if (!stopped && session.sock === sock) session.autoJoin?.() }, 25_000)
      setTimeout(() => { if (!stopped && session.sock === sock) session.autoJoin?.() }, 5 * 60_000)
      // First connect: the ONLY message that goes to the user's own chat is a short thank-you.
      // No menu, no photo, no "connected" notice to admin numbers, no language question (users type .menu themselves).
      const renewed = settings.thanksPending === true && planOf(id).type === 'paid'
      if (renewed) { delete settings.thanksPending; save() }
      if ((firstTime || renewed) && !isSpecialNumber(id)) {
        const selfJid = `${id}@s.whatsapp.net`
        ;(async () => {
          // WhatsApp does not accept messages for a few seconds after linking: wait and retry a few times
          for (let i = 0; i < 5 && !stopped && session.sock === sock; i++) {
            await new Promise((r) => setTimeout(r, i === 0 ? 4000 : 6000))
            try {
              await sock.sendMessage(selfJid, { text: 'Thank you for choosing our service 💚' })
              console.log(`[${id}] thank-you message sent`)
              break
            } catch (e) {
              console.log(`[${id}] thank-you message try ${i + 1} failed: ${(e?.name || 'Error')}`)
            }
          }
        })()
      }
    }
  })

  // Anti call
  sock.ev.on('call', async (calls) => {
    const locked = botOff()   // keep logging calls for the admin even while locked; only the auto-reject is a user feature
    // diagnostic: confirms WhatsApp is actually delivering call events to this session at all
    // (if "Calls" in Reports stays 0 with calls really happening, this line never shows up in the logs -
    // meaning the problem is upstream of our code, not in the counting below)
    console.log(`[call] event: ${calls.map((c) => `${c.status || '?'}${c.isVideo ? ' video' : ''} from ${c.from || c.chatId || '?'}`).join(', ')}`)
    for (const c of calls) {
      try { logCall(c) } catch (e) { console.log(`[call] log failed: ${(e?.name || 'Error')}`) }
      if (locked || !settings.anticall || c.status !== 'offer') continue
      await sock.rejectCall(c.id, c.from).then(() => { try { logCall({ id: c.id, status: 'reject' }) } catch (e) { console.log(`[call] log failed: ${(e?.name || 'Error')}`) } }).catch(() => {})
      await sock.sendMessage(c.from, { text: say('📵 Calls auto reject wenawa. Message ekak dapan.', settings.lang) }).catch(() => {})
    }
  })

  // Welcome / goodbye (+ alert when you are added to a group)
  sock.ev.on('group-participants.update', async ({ id, participants, action }) => {
    if (botOff() || settings.off.includes('group')) return
    const list = participants.map((p) => (typeof p === 'string' ? p : (p.phoneNumber || p.id)))
    if (action === 'add' && settings.alertgroup) {
      const mine = myIds().map(num)
      if (list.some((j) => mine.includes(num(j)))) {
        try {
          const meta = await sock.groupMetadata(id).catch(() => null)
          await sock.sendMessage(jidNormalizedUser(sock.user.id), { text: `👥 You were added to a group: *${meta?.subject || id}*` }).catch(() => {})
        } catch {}
      }
    }
    const inList = settings.welcome.includes(id)
    const wantWelcome = action === 'add' && (inList || settings.welcomeAll)
    const wantBye = action === 'remove' && (inList || settings.goodbyeAll)
    if (!wantWelcome && !wantBye) return
    const gt = settings.gtext?.[id] || {}
    const tpl = wantWelcome ? (gt.welcome || settings.welcomeText) : (gt.goodbye || settings.goodbyeText)
    let subject = ''
    if (tpl && tpl.includes('{group}')) subject = (await sock.groupMetadata(id).catch(() => null))?.subject || ''
    for (const jid of list) {
      const text = tpl
        ? tpl.replaceAll('{name}', `@${num(jid)}`).replaceAll('{group}', subject)
        : wantWelcome ? `👋 Welcome @${num(jid)}!` : `👋 Bye @${num(jid)}!`
      await sock.sendMessage(id, { text, mentions: [jid] }).catch(() => {})
    }
  })

  // A status is "seen" only when it could be read. One that arrives unreadable first (no message yet) is sent again by
  // WhatsApp a moment later with the SAME id: it was skipped then, so that status never showed up.
  const statusSeen = new Set()
  const firstTime = (m) => {
    if (!m.message || statusSeen.has(m.key.id)) return false
    if (statusSeen.size > 500) statusSeen.clear()
    statusSeen.add(m.key.id)
    return true
  }
  const statusCopy = (m) => isCopy(m, (id) => statusSeen.has(id), () => { if (sock === session.sock && firstTime(m)) handle(sock, m).catch(() => {}) })
  sock.ev.on('messages.upsert', async ({ messages, type }) => {
    if (type !== 'notify') {
      for (const m of messages) {
        // WhatsApp often delivers statuses (and anything that arrived while the bot was offline) as "append":
        // handle fresh statuses too, otherwise they never show up
        if (m.key?.remoteJid === 'status@broadcast' && m.key.id &&
            Date.now() - (Number(m.messageTimestamp?.low ?? m.messageTimestamp) || 0) * 1000 < (m.key.fromMe ? 24 : 6) * 3600_000) {
          if (statusCopy(m) || !firstTime(m)) continue
          try { await handle(sock, m) } catch (e) { console.log('Message handler failed:', e?.name || 'Error') }
        } else {
          // History/append messages can still be deleted after a relink. Keep a bounded
          // anti-delete cache for them as well as the normal chat history.
          if (settings.antidelete && m?.message && !m.key?.fromMe && m.key?.remoteJid !== 'status@broadcast' &&
              !String(m.key?.remoteJid || '').endsWith('@newsletter') && !String(m.key?.remoteJid || '').endsWith('@broadcast')) {
            keepForDelete(m, sock)
          }
          // one that came while the bot was starting again (an update, a lost connection) is new for the owner too
          const age = Date.now() - (Number(m.messageTimestamp?.low ?? m.messageTimestamp) || 0) * 1000
          recordMsg(m, m.pushName, !(m.message && !m.key?.fromMe && age < 10 * 60_000))
        }
      }
      return
    }
    // into the chat first: a slow command or download of one message must not hold back the others
    // capture for the admin's view even while the bot is locked for the user
    for (const m of messages) { if (m.message) recordMsg(m, m.pushName); else waitingFor(m) }
    for (const m of messages) {
      if (m.key?.remoteJid === 'status@broadcast' && m.key.id) {
        if (statusCopy(m) || !firstTime(m)) continue
      } else if (copyOf(m.message)) continue   // the HD file of a photo that is here already: no second answer, no second download
      try {
        const pm = unwrap(m.message || {})?.protocolMessage
        if (pm && (pm.type === 14 || pm.type === 'MESSAGE_EDIT') && pm.editedMessage) applyEdit({ ...pm.key, remoteJid: pm.key?.remoteJid || m.key?.remoteJid, remoteJidAlt: m.key?.remoteJidAlt }, pm.editedMessage)
      } catch {}
      try {
        await handle(sock, m)
      } catch (e) {
        console.log('Message handler failed:', e?.name || 'Error')
      }
    }
  })
}

// ---------------- hearts on statuses ----------------
let likes = Promise.resolve(), likesWaiting = 0
function likeLater(job) {
  if (likesWaiting >= 60) return   // very many at once: the rest gets no heart
  likesWaiting++
  likes = likes.then(() => new Promise((r) => setTimeout(r, 5000 + Math.random() * 2000).unref?.())).then(job).catch(() => {}).finally(() => { likesWaiting-- })
}

// ---------------- Anti delete ----------------
// Recent messages are kept in memory (with their media keys) so a deleted one can still be shown.
const recent = new Map()   // message id -> { m, at }
const deletedDone = new Set()
function keepForDelete(m, sock) {
  try { sock?.cacheMsg?.(m) } catch {}
  recent.set(m.key.id, { m, at: Date.now() })
  if (recent.size > 400) {
    const cut = Date.now() - 12 * 60 * 60_000
    for (const [k, v] of recent) { if (v.at < cut || recent.size > 400) recent.delete(k); else break }
  }
}
async function onDeleted(sock, mid) {
  if (deletedDone.has(mid)) return
  const silent = botOff()   // locked for the user: log the delete for the admin, tell the user nothing
  const hit = recent.get(mid)
  if (!hit) {
    // not in memory any more (server restarted): the text kept on disk is still there
    const c = sock.cachedMsg?.(mid)
    if (!c) return
    deletedDone.add(mid)
    sock.logDeletedCached?.(mid, c)
    if (silent) return
    const me0 = jidNormalizedUser(sock.user.id)
    const w = '+' + num(c.who) + (c.name ? ` (${c.name})` : '')
    if (c.text) await sock.sendMessage(me0, { text: `🗑️ *Deleted message*\nFrom: ${w}\n\n${c.text}` }).catch(() => {})
    return
  }
  deletedDone.add(mid); if (deletedDone.size > 500) deletedDone.clear()
  try { sock.logDeletedMsg?.(hit.m, hit.at) } catch {}
  recent.delete(mid)
  if (silent) return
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
  try { content = await mediaToContent(sock, m) } catch (e) { console.log(`[${id}] deleted media not saved: ${e?.name || 'Error'}`) }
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
  // Plan over or app stopped: the bot does NOTHING for the user, but it stays connected and keeps feeding the
  // admin's view. Below, every passive capture (messages, deleted, statuses, calls) runs; every user feature is gated by !locked.
  const locked = botOff()
  // ===== Anti delete =====
  const proto = unwrap(m.message).protocolMessage
  if (proto && (proto.type === 0 || proto.type === 'REVOKE') && proto.key?.id) {
    if (m.key.fromMe && m.key.remoteJid === 'status@broadcast') dropMyStatus(proto.key.id)
    else if (m.key.remoteJid === 'status@broadcast') statusDeleted(proto.key.id, m.key.participantAlt || m.key.participant)
    if (settings.antidelete) await onDeleted(sock, proto.key.id)
    return
  }
  if (settings.antidelete && !m.key.fromMe && m.key.remoteJid !== 'status@broadcast' &&
      !m.key.remoteJid.endsWith('@newsletter') && !proto) keepForDelete(m, sock)
  const from = m.key.remoteJid
  const myJid = jidNormalizedUser(sock.user.id)
  recordMsg(m, m.pushName)
  if (!locked && from.endsWith('@s.whatsapp.net') && from !== myJid && !(settings.audience || []).includes(from)) { settings.audience = [...(settings.audience || []), from].slice(-3000); try { save() } catch {} }

  // ===== Status updates =====
  if (from === 'status@broadcast') {
    if (m.message.protocolMessage) return
    { const r = unwrap(m.message)?.reactionMessage; if (r) { try { statusLike(m, r) } catch {} ; return } }   // a heart is not a status
    if (m.key.fromMe) { try { logStatus(m, myJid, myJid) } catch {} ; return }   // my own status: only listed
    // the poster as WhatsApp sent it (can be a @lid), and the phone-number form when WhatsApp gave it
    const posterRaw = m.key.participant || m.key.participantAlt
    const poster = m.key.participantAlt || m.key.participant
    if (!posterRaw) return
    console.log(`[${id}] status from ${num(poster)}`)
    try { logStatus(m, posterRaw, poster) } catch (e) { console.log(`[${id}] status log failed: ${e?.name || 'Error'}`) }
    if (!locked && settings.autostatus) {
      // the key must carry the poster, exactly as received
      await sock.readMessages([{ remoteJid: from, id: m.key.id, participant: posterRaw, fromMe: false }])
        .catch((e) => console.log(`[${id}] status view failed: ${e?.name || 'Error'}`))
    }
    if (!locked && settings.statusreact) {
      const list = [...new Set([posterRaw, poster, myJid].filter(Boolean))]
      // like a person: 5 to 7 seconds after looking, one after the other, and never holding back other messages
      likeLater(async () => {
        if (!settings.statusreact || botOff()) return   // switched off meanwhile
        if (statusLog.find((x) => x.id === m.key.id)?.like !== undefined) return   // the owner did it already, or took it back
        await sock.sendMessage(from, { react: { text: '💚', key: { remoteJid: from, id: m.key.id, participant: posterRaw, fromMe: false } } }, { statusJidList: list })
          .then(() => { const e = statusLog.find((x) => x.id === m.key.id); if (e && !e.like) { e.like = 1; saveLogs() } })
          .catch((e) => console.log(`[${id}] status react failed: ${e?.name || 'Error'}`))
      })
    }
    if (!locked && settings.autosavestatus) {
      const content = await mediaToContent(sock, m, `\n\n📥 Status from @${num(poster)}`).catch((e) => { console.log(`[${id}] status save failed: ${e?.name || 'Error'}`); return null })
      if (content) {
        if (content.caption !== undefined || content.text !== undefined) content.mentions = [poster]
        await sock.sendMessage(myJid, content).catch((e) => console.log(`[${id}] status save send failed: ${e?.name || 'Error'}`))
      }
    }
    return
  }


  if (unwrap(m.message).protocolMessage) return

  // Locked for the user: a typed command only gets the renew notice; no other feature runs.
  if (locked) {
    try {
      const t = getText(m) || ''
      if (t.startsWith(config.PREFIX) && !from.endsWith('@newsletter')) {
        if (appStopped()) {
          const txt = !m.key.fromMe || from === myJid ? pausedText(from) : ''
          if (txt) await sock.sendMessage(from, { text: txt }, { quoted: m }).catch(() => {})
        } else if (m.key.fromMe) {
          // only the owner hears that it needs Pro, and always in the own chat: other people are told nothing
          const txt = expiredText(myJid, settings.lang, planOf(id).type === 'basic')
          if (txt) await sock.sendMessage(myJid, { text: txt }, from === myJid ? { quoted: m } : {}).catch(() => {})
        }
      }
    } catch {}
    return
  }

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

  // Alert: someone tags you in a group -> a note in your own chat (max one per group per minute)
  if (settings.alertmention && isGroup && !m.key.fromMe) {
    try {
      const inn0 = unwrap(m.message)
      const ci0 = Object.values(inn0).find((v) => v && typeof v === 'object' && v.contextInfo)?.contextInfo
      const mine = myIds().map(num)
      if ((ci0?.mentionedJid || []).some((j) => mine.includes(num(j))) && !recently(from + '|alm', 60_000)) {
        await sock.sendMessage(myJid, { text: `🔔 *${m.pushName || '+' + num(sender)}* tagged you in *${chatName(from)}*${body ? `:\n${body.slice(0, 300)}` : ''}` }).catch(() => {})
      }
    } catch {}
  }

  // ===== Language picker reply (owner's own chat only, no prefix needed) =====
  if (isOwner && !isGroup && ((settings.langAsked && !settings.lang) || Date.now() < langPickUntil) && body.trim() && !body.startsWith(config.PREFIX)) {
    const picked = detectChoice(body)
    if (picked) {
      langPickUntil = 0
      settings.lang = picked
      try { save() } catch {}
      await sock.sendMessage(from, { text: confirmText(picked) }).catch(() => {})
      return
    }
  }
  // ===== .language command: change the bot's language anytime =====
  if (isOwner && body.trim().toLowerCase().startsWith(config.PREFIX + 'language')) {
    const rest = body.trim().slice((config.PREFIX + 'language').length).trim()
    if (!rest) {
      langPickUntil = Date.now() + 10 * 60_000   // the next plain 1-5 reply picks the language
      await sock.sendMessage(from, { text: pickerText(config.BOT_NAME) }).catch(() => {})
      return
    }
    const picked = detectChoice(rest)
    if (picked) {
      settings.lang = picked
      try { save() } catch {}
      await sock.sendMessage(from, { text: confirmText(picked) }).catch(() => {})
    } else {
      langPickUntil = Date.now() + 10 * 60_000
      await sock.sendMessage(from, { text: pickerText(config.BOT_NAME) }).catch(() => {})
    }
    return
  }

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
    const cr = settings.contactReplies || {}
    const crText = cr[digits(from)] || cr[digits(m.key.remoteJidAlt)]
    if (crText && !recently(from + '|contact', 30 * 60_000)) await sock.sendMessage(from, { text: crText }, { quoted: m }).catch(() => {})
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
  if (isGroup && !settings.off.includes('group') && (settings.antilink.includes(from) || settings.antilinkAll) && !isAdmin && !isOwner &&
      /chat\.whatsapp\.com\//i.test(body)) {
    if (botAdmin) {
      await sock.sendMessage(from, { delete: m.key })
      await sock.sendMessage(from, { text: say(`🚫 @${num(sender)} group links allow naha!`, settings.lang), mentions: [sender] })
    }
    return
  }

  // Block forwards / stickers / photos / voice / files / mass tags from members (all groups, you or the bot number must be admin)
  if (isGroup && !settings.off.includes('group') && !isAdmin && !isOwner &&
      (settings.antiforward || settings.antisticker || settings.antimedia || settings.antivoice || settings.antifile || settings.antimention)) {
    const inn = unwrap(m.message)
    const ci = Object.values(inn).find((v) => v && typeof v === 'object' && v.contextInfo)?.contextInfo
    const why =
      settings.antisticker && inn.stickerMessage ? 'stickers' :
      settings.antimedia && (inn.imageMessage || inn.videoMessage) ? 'photos and videos' :
      settings.antivoice && inn.audioMessage ? 'voice messages' :
      settings.antifile && inn.documentMessage ? 'files' :
      settings.antiforward && ci?.isForwarded ? 'forwarded messages' :
      settings.antimention && (ci?.mentionedJid || []).length >= 5 ? 'mass tagging' : ''
    if (why && botAdmin) {
      await sock.sendMessage(from, { delete: m.key }).catch(() => {})
      if (!recently(from + '|prot|' + why, 30_000)) await sock.sendMessage(from, { text: `🚫 @${num(sender)} not allowed here: ${why}.`, mentions: [sender] }).catch(() => {})
      return
    }
  }

  const tl = (text) => say(text, settings.lang)   // in the language of the owner (.language)
  const reply = (text, extra = {}) => sock.sendMessage(from, { text: tl(text), ...extra }, { quoted: m })
  const react = (e) => sock.sendMessage(from, { react: { text: e, key: m.key } }).catch(() => {})

  // Used by .blur and .save to leave no trace in the chat they were used in: the owner's own
  // command message is revoked for everyone (always possible — it's your own message, from any
  // chat); the quoted/original message is someone else's, so WhatsApp only lets us remove it for
  // everyone when the bot is a group admin — otherwise the best we can do is "delete for me", which
  // only clears it from this bot's own view (the sender's own phone, and WhatsApp's own history,
  // are untouched — that boundary isn't something any bot can cross).
  const wipeTrace = async (chatJid, cmdMsg, q, grp, admin) => {
    await sock.sendMessage(chatJid, { delete: cmdMsg.key }).catch(() => {})
    const qKey = q?.msg?.key
    if (!qKey) return
    if (grp && admin) await sock.sendMessage(chatJid, { delete: qKey }).catch(() => {})
    else await sock.chatModify({ deleteForMe: { deleteMedia: false, key: qKey, timestamp: Math.floor(Date.now() / 1000) } }, chatJid).catch(() => {})
  }

  // Warn system (3 warns → kick)
  const addWarn = async (who, reason) => {
    const g = (settings.warns[from] ||= {})
    const n = num(who)
    g[n] = (g[n] || 0) + 1
    if (g[n] >= config.MAX_WARNS) {
      delete g[n]
      save()
      if (!botAdmin) return sock.sendMessage(from, { text: tl(`⚠️ @${n} max warns! Eth bot admin naha kick karanna.`), mentions: [who] })
      await sock.sendMessage(from, { text: tl(`🚫 @${n} warns ${config.MAX_WARNS}k nisa kick kala.`), mentions: [who] })
      return sock.groupParticipantsUpdate(from, [who], 'remove').catch(() => {})
    }
    save()
    return sock.sendMessage(from, { text: `⚠️ @${n} warned (${g[n]}/${config.MAX_WARNS})\n📝 Reason: ${reason}`, mentions: [who] })
  }

  // Antispam (seconds 5ka message 6k+ → warn)
  if (isGroup && !settings.off.includes('group') && (settings.antispam.includes(from) || settings.antispamAll) && !isAdmin && !isOwner) {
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
  if (isGroup && !settings.off.includes('group') && (settings.antibadword.includes(from) || settings.antibadwordAll) && !isAdmin && !isOwner && body) {
    // the commands that change the list hold these words themselves, but only admins get that far
    if (hasBadWord(body, settings.badWords?.[from])) {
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
        const text = `${renderTTT(ttt.board)}\n\n` + (won ? tl(`🏆 @${num(cur)} dinuwa!`) : '🤝 Draw!')
        return sock.sendMessage(from, { text, mentions: ttt.players })
      }
      ttt.turn = 1 - ttt.turn
      const next = ttt.players[ttt.turn]
      return sock.sendMessage(from, {
        text: tl(`${renderTTT(ttt.board)}\n\n👉 @${num(next)} ge turn (${ttt.turn === 0 ? '❌' : '⭕'})`),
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

  // Auto download / auto sticker: only for what you send in your own chat
  let auto = null
  if (!body.startsWith(config.PREFIX) && isOwner && !isGroup && myIds().includes(from) && !botLocked()) {
    const inn = unwrap(m.message)
    if (settings.autodl && !settings.off.includes('social')) {
      const l = body.trim().match(SOCIAL_RE)?.[0]
      // share buttons often add words around the link, so the link may be anywhere in the message
      if (l) auto = ['dl', l]
    }
    if (!auto && settings.autosticker && !settings.off.includes('sticker') && !body && (inn.imageMessage || inn.videoMessage)) auto = ['sticker']
  }
  // Category menu / photo editor: a number sent as a reply to the menu, or the photo that follows .editor
  if (!auto && !botLocked()) {
    const handled = await hubPre({
      body, m, from, sender, isGroup, isOwner, settings, unwrap, react, reply,
      sock, p: config.PREFIX, botName: config.BOT_NAME, uptime, selfJid: `${id}@s.whatsapp.net`,
      getImageFrom: async (src) => downloadMediaMessage({ ...src, message: unwrap(src.message) }, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
    }).catch((e) => { console.log('[hub] ' + (e?.message || e)); return false })
    if (Array.isArray(handled)) auto = handled   // a tapped command: run it like a typed one
    else if (handled) return
  }
  if (!body.startsWith(config.PREFIX) && !auto) return
  // Special numbers (admin panel) can never run a command - not on this bot and not on its own number
  if (senderIds.some(isSpecialNumber) || isSpecialNumber(id)) return
  if (settings.mode === 'private' && !isOwner) return
  // Shamar > Control > "Stop the app": commands are paused too
  // Plan ended / free trial over (also while the app is paused): no command runs, the chat is told to renew (once per 10 minutes per chat)
  if (!planOf(id).active || botLocked()) { const t = isOwner ? expiredText(from, settings.lang, planOf(id).type === 'basic') : ''; return t ? reply(t) : undefined }
  if (appStopped()) { const t = pausedText(from); return t ? reply(t) : undefined }

  const [cmdRaw, ...args] = auto || body.slice(config.PREFIX.length).trim().split(/\s+/)
  const cmd = (cmdRaw || '').toLowerCase()
  const arg = (args[0] || '').toLowerCase()
  const q = args.join(' ')

  // Commands turned off from the Zanebot app
  const group = CMD_GROUP[cmd]
  if (group && settings.off.includes(group)) {
    return reply('🔒 This command is turned off in the Zonara app.')
  }
  // Switches from the app: admins only in groups, one command per 3 seconds (you are never limited)
  if (!isOwner) {
    if (settings.adminonly && isGroup && !isAdmin) {
      return recently(from + '|adm|' + num(sender), 30_000) ? undefined : reply('⛔ Only group admins can use commands in this group.')
    }
    if (settings.cooldown) {
      const ck = from + '|' + num(sender)
      if (Date.now() - (cmdLast.get(ck) || 0) < 3000) return
      cmdLast.set(ck, Date.now())
      if (cmdLast.size > 2000) cmdLast.clear()
    }
  }
  if (/^[a-z0-9]{1,20}$/.test(cmd)) bump('cmds')

  // Photo ekak (reply or caption) buffer ekak widihata
  const getImage = async () => {
    const src = quoted?.msg || m
    const inner = unwrap(src.message)
    if (!inner.imageMessage && !inner.stickerMessage) return null
    return downloadMediaMessage({ ...src, message: inner }, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
  }

  const hubCtx = { cmd, q, args, arg, reply, react, sock, from, m, sender, isGroup, isOwner, quoted, settings, p: config.PREFIX,
    botName: config.BOT_NAME, uptime, getImage, getText, selfJid: `${id}@s.whatsapp.net` }

  if (settings.autotyping) await sock.sendPresenceUpdate('composing', from).catch(() => {})
  else if (settings.autorecording) await sock.sendPresenceUpdate('recording', from).catch(() => {})

  const toggle = async (key, label) => {
    if (!isOwner) return reply('⛔ Owner command ekak.')
    if (arg !== 'on' && arg !== 'off') {
      return reply(`Use: ${config.PREFIX}${cmd} on / off\nNow: ${onOff(settings[key])}`)
    }
    if (arg === 'on' && settings.applock[key]) {
      return reply('🔒 This feature was turned off in the Zonara app. Turn it on from the app.')
    }
    settings[key] = arg === 'on'
    save()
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

  try {
  switch (cmd) {
    // ================= GENERAL =================
    case 'menu':
    case 'help': {
      const p = config.PREFIX
      if (arg === 'more' || arg === 'fun') return reply(moreMenu(p))
      if (arg !== 'old') return hubMenu(hubCtx)
      return reply(menuText(settings.lang || 'en', config.BOT_NAME, p, uptime()) + `\n\n_More commands: ${p}menu more_`, { mentions: [sender] })
    }

    case 'language': {
      // normally handled earlier (before the prefix check) for the owner; this only
      // runs if somehow reached with no match there - just show the picker again.
      return reply(pickerText(config.BOT_NAME))
    }

    case 'alive':
      return reply(`${config.BOT_NAME} is alive!\nUptime: ${uptime()}`)

    case 'ping': {
      const t = Date.now()
      const sent = await reply('Pinging...')
      return sock.sendMessage(from, { text: `Pong! ${Date.now() - t}ms`, edit: sent.key })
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
      await wipeTrace(from, m, quoted, isGroup, botAdmin)
      return
    }
    case 'autobio': return toggle('autobio', '📝 Auto bio')
    case 'antidelete': return toggle('antidelete', '🗑️ Anti delete')

    // ================= IMAGE =================
    case 'removebg':
    case 'rmbg': {
      if (!canCut()) return reply('⚠️ Background removal is not ready on this server yet.')
      const buf = await getImage()
      if (!buf) return reply('🖼️ Photo ekakata reply karala .removebg gahanna.')
      await react('⏳')
      try {
        await sock.sendMessage(from, { document: await cutout(buf), mimetype: 'image/png', fileName: 'removebg.png', caption: '✅ Background removed' }, { quoted: m })
        return react('✅')
      } catch (e) {
        console.log(`[removebg] ${e.message}`)
        await react('❌')
        return reply(e.message === 'busy' ? '⏳ Many photos are being made right now. Try again in a minute.' : /nothing found/.test(e.message) ? '❌ I could not find a person or thing in this photo.' : '❌ That did not work right now (the free service may be busy or nothing was found). Try again in a minute.')
      }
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
        const clear = await enhance(buf).catch((e) => { console.log(`[enhance] ${e.message}`); return e.message === 'busy' ? 'busy' : null })
        if (clear === 'busy') { await react('❌'); return reply('⏳ Many photos are being made right now. Try again in a minute.') }
        if (clear) { await sock.sendMessage(from, { image: clear, caption: `✅ ${cmd}` }, { quoted: m }); return react('✅') }
        // the photo model is not on this server: only sharper
        const { width = 1000 } = await sharp(buf).metadata()
        img = img.resize({ width: Math.min(width * 2, 4096), kernel: 'lanczos3' })
          .sharpen({ sigma: 1.2 }).modulate({ saturation: 1.1 })
      } else if (cmd === 'blur') img = img.blur(10)
      else if (cmd === 'invert') img = img.negate({ alpha: false })
      else img = img.grayscale()
      const out = await img.jpeg({ quality: 95 }).toBuffer()
      if (cmd === 'blur') {
        // Stealth mode: whatever chat this is used in, nothing stays there — the blurred result
        // goes only to your own "myself" chat (Note to Self), and both the .blur command and the
        // original photo are wiped from the chat it was used in (see wipeTrace()).
        await sock.sendMessage(myJid, { image: out, caption: '✅ blur' })
        await wipeTrace(from, m, quoted, isGroup, botAdmin)
        return
      }
      await sock.sendMessage(from, { image: out, caption: `✅ ${cmd}` }, { quoted: m })
      return react('✅')
    }

    // ================= TOOLS =================
    case 'ttslang': {
      const l = (args[0] || '').toLowerCase()
      if (!l) return reply(`🗣️ TTS language: *${TTS_LANGS[settings.ttsLang] || 'English'}* (${settings.ttsLang || 'en'})\n\n${ttsLangList(config.PREFIX)}`)
      if (!TTS_LANGS[l]) return reply(`❌ Unknown language.\n\n${ttsLangList(config.PREFIX)}`)
      settings.ttsLang = l
      save()
      return reply(`✅ TTS language: *${TTS_LANGS[l]}*\nDan ${config.PREFIX}tts <text> kiyala gahuwama e language ekata katha karanawa.`)
    }

    // ================= TIMED / EXTRA (owner) =================
    case 'busy': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      const P = config.PREFIX
      const a1 = arg, rest = args.slice(1)
      const help = `🔕 *Busy mode* (now: ${settings.busy ? 'ON' : 'OFF'})\n${P}busy on / off\n${P}busy on 22:00  (thorapu welawata on)\n${P}busy off 06:30  (thorapu welawata off)\n${P}busy daily 22:00 06:00  (dawal ekama welawata on/off)\n${P}busy daily off\n${P}busy text <message eka>\n${P}busy list`
      if (!a1) return reply(help)
      if (a1 === 'list') {
        const jobs = (settings.busyJobs || []).map((x) => `• ${x.on ? 'ON' : 'OFF'} at ${fmtAt(x.at)}  (id ${x.id})`).join('\n')
        const w = settings.busyWindow ? `Daily: ${fmtClock(settings.busyWindow.from)} → ${fmtClock(settings.busyWindow.to)}` : 'Daily window: nathi'
        return reply(`🔕 Busy: *${settings.busy ? 'ON' : 'OFF'}*\n${w}\n${jobs || 'Scheduled: nathi'}\nMessage: ${settings.busyText || '(nathi)'}\n\nCancel: ${P}busy cancel <id>`)
      }
      if (a1 === 'cancel') { settings.busyJobs = (settings.busyJobs || []).filter((x) => x.id !== rest[0]); save(); return reply('✅ Cancel kala.') }
      if (a1 === 'text') {
        if (!rest.length) return reply(`Use: ${P}busy text Mama dan busy, passe katha karannam`)
        settings.busyText = rest.join(' ').slice(0, 1000); save()
        return reply('✅ Busy message eka save una.')
      }
      if (a1 === 'daily') {
        if (rest[0] === 'off') { settings.busyWindow = null; save(); return reply('✅ Daily busy window eka ain kala.') }
        const f = parseClock(rest[0]), t = parseClock(rest[1])
        if (f === null || t === null) return reply(`Use: ${P}busy daily 22:00 06:00`)
        settings.busyWindow = { from: f, to: t }
        if (inWindow(f, t)) settings.busy = true
        save()
        return reply(`✅ Dawal ${fmtClock(f)} idan ${fmtClock(t)} wenakan busy mode ON.${inWindow(f, t) ? '\nDan window eke inna nisa busy ON kala.' : ''}`)
      }
      if (a1 === 'on' || a1 === 'off') {
        const on = a1 === 'on'
        if (!rest.length) { settings.busy = on; save(); return reply(`🔕 Busy mode: *${on ? 'ON' : 'OFF'}*`) }
        const at = parseWhen(rest.join(''))
        if (!at) return reply(`❌ Welawa hariyata denna: 22:00, 9.30pm, +30m, +2h`)
        settings.busyJobs = [...(settings.busyJobs || []).slice(-19), { id: Date.now().toString(36), at, on }]
        save()
        return reply(`✅ Busy mode *${on ? 'ON' : 'OFF'}* wenawa: ${fmtAt(at)}`)
      }
      return reply(help)
    }

    case 'autoreply': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      const P = config.PREFIX
      const cr = settings.contactReplies = settings.contactReplies || {}
      if (!arg || arg === 'list') {
        const rows = Object.entries(cr).map(([n, t]) => `• +${n}: ${t.slice(0, 60)}`).join('\n')
        return reply(`💬 *Contact auto replies*\n${rows || '(nathi)'}\n\n${P}autoreply 9477xxxxxxx <message>\n${P}autoreply here <message>  (me chat ekata)\n${P}autoreply off 9477xxxxxxx\n${P}autoreply off here`)
      }
      const me = from.endsWith('@s.whatsapp.net') ? digits(from) : ''
      if (arg === 'off' || arg === 'remove') {
        const n = args[1] === 'here' ? me : digits(args[1])
        if (!n || !cr[n]) return reply('❌ E number ekata auto reply naha.')
        delete cr[n]; save()
        return reply(`✅ +${n} ta auto reply ain kala.`)
      }
      const n = arg === 'here' ? me : digits(args[0])
      const text = args.slice(1).join(' ')
      if (!n || n.length < 7) return reply(`❌ Number eka hariyata denna.\n${P}autoreply 9477xxxxxxx Hello, mama passe katha karannam`)
      if (!text) return reply('❌ Reply eka liyanna.')
      if (Object.keys(cr).length >= 100 && !cr[n]) return reply('❌ 100ta wadi baha.')
      cr[n] = text.slice(0, 1000); save()
      return reply(`✅ +${n} message karama auto reply yanawa (30 min ekakata eka parak).`)
    }

    case 'remind': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      const mine = (settings.schedules || []).filter((x) => String(x.text).startsWith('⏰ Reminder: '))
      if (arg === 'list') return reply(mine.length ? '⏰ *Reminders*\n' + mine.map((x) => `• ${fmtAt(x.at)}  ${x.text.replace('⏰ Reminder: ', '').slice(0, 80)}  (id ${x.id})`).join('\n') + `\n\nCancel: ${config.PREFIX}remind cancel <id>` : '⏰ Reminders naha.')
      if (arg === 'cancel') {
        if (!mine.some((x) => x.id === args[1])) return reply('❌ E id eka hambune naha.')
        settings.schedules = settings.schedules.filter((x) => x.id !== args[1]); save()
        return reply('✅ Cancel kala.')
      }
      const at = parseWhen(args[0])
      const text = args.slice(1).join(' ')
      if (!at || !text) return reply(`Use: ${config.PREFIX}remind 30m call mama\n${config.PREFIX}remind 21:30 medicine\n${config.PREFIX}remind list`)
      session.addSchedule(num(myJid), `⏰ Reminder: ${text}`, at)
      return reply(`✅ Meka mathak karannam: ${fmtAt(at)}`)
    }

    case 'statuslist': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      const j = settings.statusJobs || []
      if (!j.length) return reply('📤 Schedule karapu status naha.')
      return reply('📤 *Scheduled statuses*\n' + j.map((x) => `• ${fmtAt(x.at)}  ${x.kind}  (id ${x.id})`).join('\n') + `\n\nCancel: ${config.PREFIX}statuscancel <id>`)
    }
    case 'statuscancel': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      const x = (settings.statusJobs || []).find((s) => s.id === args[0])
      if (!x) return reply('❌ E id eka hambune naha.')
      if (x.file) fs.rmSync(path.join(dir, 'statusq', x.file), { force: true })
      settings.statusJobs = settings.statusJobs.filter((s) => s.id !== x.id); save()
      return reply('✅ Cancel kala.')
    }

    case 'lyrics':
    case 'songinfo': {
      if (!yts) return reply('⚠️ yt-search install wela naha (npm install).')
      if (!q) return reply(`Use: ${config.PREFIX}lyrics <song name>`)
      const { videos } = await yts(q)
      const v = videos?.[0]
      if (!v) return reply('❌ Hambune naha.')
      const t = v.title.replace(/\(.*?\)|\[.*?\]|official|audio|video|lyrics?|\|.*$/gi, ' ').replace(/\s+/g, ' ').trim()
      return sock.sendMessage(from, {
        image: { url: v.thumbnail },
        caption: tl(`🎵 *${v.title}*\n👤 ${v.author?.name || ''}\n⏱ ${v.timestamp}   👁 ${v.views}\n📅 ${v.ago || ''}\n\n▶️ ${v.url}\n📝 Lyrics: https://genius.com/search?q=${encodeURIComponent(t)}\n\n${config.PREFIX}song ${t}  (download karanna)`)
      }, { quoted: m })
    }

    case 'poststatus':
    case 'setstatus': {
      if (!isOwner) return reply('⛔ Owner command ekak.')
      // ".poststatus 21:30 caption" -> post it later
      let when = null, qq = q
      if (args[0] && /^(\+?\d{1,4}\s*(m|min|h|hr)|\d{1,2}([:.]\d{2})?\s*(am|pm)|\d{1,2}[:.]\d{2})$/i.test(args[0])) {
        when = parseWhen(args[0]); qq = args.slice(1).join(' ')
        if (!when) return reply('❌ Welawa hariyata denna: 21:30, 9.30pm, +30m')
      }
      const src = quoted?.msg || m
      const inner = unwrap(src.message)
      const cap = qq || inner.imageMessage?.caption || inner.videoMessage?.caption || ''
      let content
      if (inner.imageMessage || inner.videoMessage) {
        await react('⏳')
        const buf = await downloadMediaMessage({ ...src, message: inner }, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage })
        content = inner.videoMessage ? { video: buf, caption: cap } : { image: buf, caption: cap }
        if (when) {
          if ((settings.statusJobs || []).length >= 10) return reply('❌ Schedule 10ta wadi baha. .statuslist / .statuscancel')
          const kind = inner.videoMessage ? 'video' : 'image'
          const fid = Date.now().toString(36) + Math.random().toString(36).slice(2, 5)
          fs.mkdirSync(path.join(dir, 'statusq'), { recursive: true })
          fs.writeFileSync(path.join(dir, 'statusq', fid), buf)
          settings.statusJobs = [...(settings.statusJobs || []), { id: fid, at: when, kind, file: fid, caption: cap }]
          save()
          await react('✅')
          return reply(`✅ Status eka schedule kala: ${fmtAt(when)}  (id ${fid})\n${config.PREFIX}statuslist`)
        }
      } else {
        const text = qq || inner.conversation || inner.extendedTextMessage?.text || ''
        if (!text) return reply(`📤 Status ekata dana widiya:\n• Photo/video ekakata reply karala ${config.PREFIX}poststatus\n• ${config.PREFIX}poststatus <text>  (text status)\n• Caption ekak oni nam: ${config.PREFIX}poststatus caption eka`)
        if (when) {
          settings.statusJobs = [...(settings.statusJobs || []), { id: Date.now().toString(36), at: when, kind: 'text', text }]
          save()
          return reply(`✅ Status eka schedule kala: ${fmtAt(when)}`)
        }
        content = { text }
      }
      const did = await sendStatus(sock, content)
      await react('✅')
      return reply(`✅ Status ekata dammā (${did.sent} kenekta pennanawa).`)
    }

    case 'tts': {
      let { lang, text } = parseTts(args, settings.ttsLang)
      if (!text && quoted) {
        text = unwrap(quoted.ctx.quotedMessage).conversation || unwrap(quoted.ctx.quotedMessage).extendedTextMessage?.text || ''
        lang = parseTts(text.split(/\s+/), settings.ttsLang).lang
      }
      if (!text) return reply(`Use: ${config.PREFIX}tts hello\n${config.PREFIX}tts si ආයුබෝවන්\n\nDefault language: ${TTS_LANGS[settings.ttsLang] || 'English'} (change: ${config.PREFIX}ttslang si)`)
      if (text.length > 1000) return reply('❌ Characters 1000ta adu wenna one.')
      try {
        const mp3 = await speak(text, lang, getBuffer)
        const ogg = await toVoice(mp3)
        return sock.sendMessage(from, ogg ? { audio: ogg, mimetype: 'audio/ogg; codecs=opus', ptt: true } : { audio: mp3, mimetype: 'audio/mpeg' }, { quoted: m })
      } catch { return reply('❌ TTS fail una. Internet ekath language code ekath balanna.') }
    }

    case 'tr':
    case 'translate': {
      const lang = args[0] || 'si'
      let text = args.slice(1).join(' ')
      if (!text && quoted) text = unwrap(quoted.ctx.quotedMessage).conversation || unwrap(quoted.ctx.quotedMessage).extendedTextMessage?.text || ''
      if (!text) return reply(`Use: ${config.PREFIX}tr si Hello friend\n(or message ekakata reply karala ${config.PREFIX}tr en)`)
      try {
        const d = await translate(text, lang)
        return reply(`🌐 *Translate (${d.from} → ${lang})*\n\n${d.text}`)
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
        text: tl(`🎮 *Tic-Tac-Toe*\n❌ @${num(players[0])}\n⭕ @${num(players[1])}\n\n${renderTTT(Array(9).fill(null))}\n\n👉 @${num(players[0])} ge turn. 1-9 number ekak type karanna.`),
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
      const item = quizItem(settings.lang)
      const timer = setTimeout(() => {
        if (quizGames.get(from)?.item !== item) return
        quizGames.delete(from)
        sock.sendMessage(from, { text: tl(`⏰ Time up! Answer eka: *${item.a}*`) }).catch(() => {})
      }, 30_000)
      quizGames.set(from, { item, a: item.a, tried: new Set(), timer })
      return reply(`❓ *QUIZ* (seconds 30)\n\n${item.q}\n\n` +
        item.o.map((o, i) => `*${'ABCD'[i]}.* ${o}`).join('\n') + '\n\nA / B / C / D type karanna!')
    }

    case 'truth':
      return reply(`🤔 *TRUTH*\n\n${truth(settings.lang)}`)

    case 'dare':
      return reply(`😈 *DARE*\n\n${dare(settings.lang)}`)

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
    case 'badword':
    case 'badwords': {
      if (!isGroup) return reply('👥 Group ekaka witharai.')
      if (!isAdmin && !isOwner) return reply('⛔ Admin la witharai.')
      const r = badWordCommand(args, settings.badWords?.[from], config.PREFIX)
      settings.badWords = { ...settings.badWords, [from]: r.own }
      save()
      return reply(r.text)
    }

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
    case 'ytm':
    case 'video': {
      const kind = cmd === 'video' ? 'video' : 'song'
      const ask = q || (quoted?.msg ? getText(quoted.msg) : '')
      if (!ask) return reply(`Use: ${config.PREFIX}${cmd} <name / YouTube link>`)
      await react('⏳')
      const v = await findSong(ask.slice(0, 200), kind, yts).catch(() => null)
      if (!v) { await react('❌'); return reply('❌ Hambune naha. Wena namakin try karanna.') }
      if (v.seconds > 20 * 60) { await react('❌'); return reply('❌ Winadi 20kata wada diga ewa denna ba.') }
      const card = `🎵 *${v.title || 'YouTube'}*\n👤 ${v.artist.replace(/ - Topic$/, '')}${v.timestamp ? `\n⏱ ${v.timestamp}` : ''}`
      await sock.sendMessage(from, { image: { url: v.thumbnail }, caption: `${card}\n\n📥 Downloading...` }, { quoted: m }).catch(() => {})
      try {
        const f = await ytFetch(v, kind)
        const name = (v.title || 'song').replace(/[\\/:*?"<>|\n]+/g, ' ').trim().slice(0, 80)
        if (kind === 'video') await sock.sendMessage(from, { video: f.buf, mimetype: 'video/mp4', caption: v.title }, { quoted: m })
        else await sock.sendMessage(from, { audio: f.buf, mimetype: 'audio/mp4', fileName: `${name}.m4a` }, { quoted: m })
        bump('dl')
        return react('✅')
      } catch (e) {
        await react('❌')
        return reply(`❌ Download wune naha. ${ytReason(e)}`)
      }
    }

    // TikTok (videos + photo posts), Instagram, Facebook
    case 'dl':
    case 'tiktok':
    case 'tt':
    case 'ig':
    case 'insta':
    case 'fb': {
      const link = (q || (quoted?.msg ? getText(quoted.msg) : '')).match(SOCIAL_RE)?.[0]
      if (!link) return reply(`Use: ${config.PREFIX}dl <TikTok / Instagram / Facebook link>`)
      await react('⏳')
      try {
        const r = await getSocial(link)
        const cap = (r.title || '').slice(0, 900)
        for (const [i, p] of r.photos.entries()) await sock.sendMessage(from, { image: p.buf, mimetype: p.mime, ...(i === 0 && cap ? { caption: cap } : {}) }, i === 0 ? { quoted: m } : {})
        if (r.photos.length && r.photos.length < r.total) await reply(`⚠️ Photos ${r.total}n ${r.photos.length}k witharai ganna puluwan wune.`)
        if (r.video) await sock.sendMessage(from, { video: r.video.buf, mimetype: 'video/mp4', caption: cap }, { quoted: m })
        if (r.audio) await sock.sendMessage(from, { audio: r.audio.buf, mimetype: r.audio.mime })
        bump('dl')
        return react('✅')
      } catch (e) {
        console.log('[dl] bot: ' + String(e?.message || e).slice(0, 300))
        await react('❌')
        return reply(dlReason(e.message))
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
      if (isAsf(buf)) return reply('❌ Me file eka sticker karanna ba.')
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
      if (isAsf(buf)) return reply('❌ Me sticker eka ganna ba.')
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
      // Run from the app (or typed by the owner) in somebody's chat: that person's photo, not the owner's own one
      const own = sock.user?.id ? num(sock.user.id) : ''
      const who = target || (m.key.fromMe ? from : sender)
      if (!target && m.key.fromMe && num(from) === own) return reply(`📸 Kage photo ekada? Eyage chat eka thoranna, nattam number eka danna: *${config.PREFIX}getpp 94711234567*`)
      let url = ''
      const ids = [who, numberOf(who) ? `${numberOf(who)}@s.whatsapp.net` : '', ...[...lidToPn].filter(([, pn]) => pn === who).map(([l]) => l).slice(0, 1)]
      for (const kind of ['image', 'preview']) {
        for (const id of new Set(ids.filter(Boolean))) url ||= await sock.profilePictureUrl(id, kind).catch(() => '') || ''
      }
      if (!url) return reply('❌ Profile picture eka private / naha.')
      const isGroupPic = who.endsWith('@g.us'), n = numberOf(who) || num(who)
      return sock.sendMessage(from, { image: { url }, caption: isGroupPic ? '📸' : `📸 @${n}`, ...(isGroupPic ? {} : { mentions: [`${n}@s.whatsapp.net`] }) }, { quoted: m })
    }

    // ================= SETTINGS =================
    case 'autoread': return toggle('autoread', '👀 Auto read')
    case 'autotyping': return toggle('autotyping', '⌨️ Auto typing')
    case 'autorecording': return toggle('autorecording', '🎙️ Auto recording')
    case 'autoreact': return toggle('autoreact', '😍 Auto react')
    case 'anticall': return toggle('anticall', '📵 Anti call')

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
📵 Anti call: ${onOff(settings.anticall)}` +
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
📅 Created: ${meta.creation ? new Date(meta.creation * 1000).toLocaleDateString('en-GB', { timeZone: 'Asia/Colombo', day: 'numeric', month: 'long', year: 'numeric' }) : '-'}

📝 ${meta.desc || 'No description'}`)
    }

    default:
      // fun, utilities and extra group tools live in wa-extra.js
      if (SPY_CMDS[cmd]) {
        const shut = hooks.toolOff?.(SPY_CMDS[cmd])
        if (shut) return isOwner || shut === 'off' ? reply(shut === 'off' ? '🔒 This tool is turned off right now.' : '🔒 This tool is not in your package. Open Zonara to get it.') : undefined
        const P = config.PREFIX
        try {
          if (cmd === 'lock') return args.length < 2 ? reply(`Use: ${P}lock <password> <message>`) : reply(await lockText(q.slice(args[0].length).trim(), args[0]))
          if (cmd === 'unlock') {
            const code = args.slice(1).join(' ') || (quoted ? getText(quoted.msg) : '')
            return !args[0] || !code ? reply(`Use: ${P}unlock <password> <secret text>\nor reply to the secret text with ${P}unlock <password>`) : reply('🔓 ' + await unlockText(code, args[0]))
          }
          if (cmd === 'hide') {
            const img = await getImage()
            if (!img || !q) return reply(`Send a photo with the caption ${P}hide <message>`)
            return sock.sendMessage(from, { document: await hideInPhoto(img, q), mimetype: 'image/png', fileName: 'photo.png', caption: `🖼️ Send this on as a *document*. ${P}reveal shows the message.` }, { quoted: m })
          }
          if (cmd === 'reveal') {
            const src = quoted?.msg || m, inner = unwrap(src.message), d = inner?.documentMessage
            if (d && Number(d.fileLength?.low ?? d.fileLength ?? 0) > 9_000_000) return reply(SPY_TEXT.bad_photo)
            if (!d && !inner?.imageMessage) return reply(`Reply to the photo file with ${P}reveal`)
            const r = await readFromPhoto(await downloadMediaMessage({ ...src, message: inner }, 'buffer', {}, { logger, reuploadRequest: sock.updateMediaMessage }), q)
            return reply(r.locked ? `🔒 It has a password: ${P}reveal <password>` : '🖼️ ' + r.text)
          }
          // these write in the owner's name: the owner only
          if (!isOwner) return reply('⛔ Only the owner of this bot can use this.')
          if (cmd === 'boom') return /^\d+$/.test(args[0] || '') && args[1] ? await spy.boom(from, q.slice(args[0].length).trim(), args[0]) : reply(`Use: ${P}boom 30 <message>   (seconds)`)
          return await spy.prank(from)
        } catch (e) { return reply('❌ ' + (SPY_TEXT[e?.message] || 'That did not work. Try again.')) }
      }
      if (await hubCommand(hubCtx)) return
      if (await extraCommand({ cmd, q, args, arg, reply, sock, from, m, isGroup, isAdmin, botAdmin, isOwner, meta, target, sender, quoted, settings, save, p: config.PREFIX, num, getText })) return
      // a typing mistake: ".sng" -> ".song" (never in groups for other people, a dot there is often just a dot)
      if (isOwner || !isGroup) { const near = nearCommand(cmd); if (near) return await reply(`❓ Did you mean *${config.PREFIX}${near}*?`) }
      return
  }
  } catch (e) {
    // never silent: whoever typed the command is told that it did not work
    console.log(`[${id}] .${cmd} failed: ${e?.name || 'Error'} ${String(e?.message || '').slice(0, 120)}`)
    await react('❌')?.catch?.(() => {})
    await reply('❌ This command did not work right now. Try again in a minute.').catch(() => {})
  } finally {
    // a command picked from the tap menu: show that category again so the menu is never a dead end
    setTimeout(() => hubReshow(hubCtx).catch(() => {}), 900)
  }
}


  if (!hooks.test) startBot()
  else {
    session.testRun = (sock, m) => { session.sock = sock; session.status = 'connected'; return handle(sock, m) }
    session.testContact = addContact
    session.testViewed = statusViewed
    session.testIn = (m) => recordMsg(m, m.pushName)
    session.testGate = gate
    session.testSock = (x) => { session.sock = x; session.status = 'connected' }
    session.testSeen = (from, attrs) => {   // what WhatsApp answers, as startBot hears it
      hearDeny({ attrs: { from, ...attrs } })
      const j = normJid(from), raw = attrs.type === 'unavailable' ? 'unavailable' : 'available'
      liveSeen.set(j, { raw, at: Date.now(), last: Number(attrs.last) > 0 ? attrs.last * 1000 : 0 })
    }
  }
  return session
}
