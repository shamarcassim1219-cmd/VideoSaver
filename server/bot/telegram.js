// =====================================================================
//  ZANEBOT for Telegram – official Bot API (no ban risk), one engine for many bots.
//  Each Vidro user makes a bot in @BotFather, pastes the token in the app, and this file runs it.
// =====================================================================
import fs from 'fs'
import path from 'path'
import config from './config.js'
import { ffmpegReady, ffmpegSharp } from './imgtool.js'
import { enhance, cutout, canCut } from './enhance.js'
import { quizItem, truth, dare } from './say.js'
import { translate } from './helpers.js'
import { hasBadWord, badWordCommand } from './badwords.js'
import { ytFetch, findSong, ytReason } from './ytget.js'
import { getSocial, SOCIAL_RE } from './social.js'
import { TTS_LANGS, ttsLangList, parseTts, speak, toVoice } from './tts.js'
import { WEATHER_CODES, TG_AUTO_KEYS, TG_CMD_GROUP, TG_GROUPS } from './data.js'
import { appStopped, pausedText } from './appstate.js'
import { extraCommand } from './telegram-extra.js'

export const TG_DIR = process.env.TG_DIR || './tg-sessions'
const API = process.env.TG_API || 'https://api.telegram.org'

const tryImport = async (name) => { try { return await import(name) } catch { return null } }
const sharp = (await tryImport('sharp'))?.default || (ffmpegReady() ? ffmpegSharp : null)   // sharp cannot be installed on Termux: ffmpeg does the same
const yts = (await tryImport('yt-search'))?.default

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const pick = (a) => a[Math.floor(Math.random() * a.length)]
const onOff = (v) => (v ? '✅ ON' : '❌ OFF')
const REACTIONS = ['❤', '🔥', '👍', '😁', '🎉', '🤩', '💯', '👏']
const WIN = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]

// Shown in Telegram's "/" menu
const MENU_COMMANDS = [
  ['menu', 'All commands'], ['dl', 'TikTok, Instagram or Facebook link'], ['song', 'Download a song'], ['video', 'Download a video'],
  ['sticker', 'Photo to sticker'], ['enhance', 'Make a blurred photo clear'], ['tts', 'Text to voice'], ['ttslang', 'Voice language'],
  ['tr', 'Translate'], ['weather', 'Weather now'], ['qr', 'Make a QR code'],
  ['ttt', 'Tic-tac-toe'], ['quiz', 'Quiz'], ['truth', 'Truth'], ['dare', 'Dare'],
  ['notes', 'Saved notes'], ['filters', 'Saved auto replies'], ['rules', 'Group rules'],
  ['warn', 'Warn a member'], ['ginfo', 'Group info'], ['dice', 'Roll a dice'], ['8ball', 'Ask the magic ball'], ['time', 'Time in any place'],
  ['age', 'Age and next birthday'], ['countdown', 'Days left to a date'], ['split', 'Split a bill'], ['convert', 'Change units'], ['fancy', 'Stylish letters'],
  ['poll', 'Make a poll'], ['admins', 'List the admins'], ['founder', 'Who made this bot']
].map(([command, description]) => ({ command, description }))

function uptimeOf(start) {
  let s = Math.floor((Date.now() - start) / 1000)
  const d = Math.floor(s / 86400); s %= 86400
  const h = Math.floor(s / 3600); s %= 3600
  const m = Math.floor(s / 60); s %= 60
  return `${d ? d + 'd ' : ''}${h}h ${m}m ${s}s`
}

// ---------- Telegram Bot API ----------
async function call(token, method, params = {}, signal) {
  const r = await fetch(`${API}/bot${token}/${method}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(params),
    signal
  })
  const j = await r.json().catch(() => ({ ok: false, error_code: r.status, description: 'Bad response' }))
  if (!j.ok) {
    const e = new Error(j.description || 'Telegram error')
    e.code = j.error_code
    e.retry = j.parameters?.retry_after
    throw e
  }
  return j.result
}

async function upload(token, method, params, field, buffer, filename, mime) {
  const fd = new FormData()
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined) fd.append(k, typeof v === 'object' ? JSON.stringify(v) : String(v))
  }
  fd.append(field, new Blob([buffer], { type: mime }), filename)
  const r = await fetch(`${API}/bot${token}/${method}`, { method: 'POST', body: fd })
  const j = await r.json().catch(() => ({ ok: false, description: 'Bad response' }))
  if (!j.ok) throw Object.assign(new Error(j.description || 'Upload failed'), { code: j.error_code })
  return j.result
}

export const getMe = (token) => call(token, 'getMe')

const getJSON = async (url) => (await fetch(url)).json()
const getBuffer = async (url, opts) => {
  const r = await fetch(url, opts)
  if (!r.ok) throw new Error('HTTP ' + r.status)
  return Buffer.from(await r.arrayBuffer())
}

const chunk = (a, n) => a.reduce((r, x, i) => (i % n ? r[r.length - 1].push(x) : r.push([x]), r), [])
const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const CAT_ICON = { age: '🎂', countdown: '⏳', split: '💵', convert: '📏', fancy: '✨', social: '📲', download: '🎵', sticker: '🖼️', image: '🎨', tools: '🛠️', games: '🎮', notes: '📝', group: '👥', fun: '🎉', utils: '🧰' }
const ALL_PERMS = (on) => ({
  can_send_messages: on, can_send_audios: on, can_send_documents: on, can_send_photos: on,
  can_send_videos: on, can_send_video_notes: on, can_send_voice_notes: on, can_send_polls: on,
  can_send_other_messages: on, can_add_web_page_previews: on
})

const nameOf = (u = {}) => [u.first_name, u.last_name].filter(Boolean).join(' ') || (u.username ? '@' + u.username : 'there')

// =====================================================================
export function createTelegramBot(id, token, hooks = {}) {
  const dir = path.join(TG_DIR, String(id))
  fs.mkdirSync(dir, { recursive: true })
  const SETTINGS_FILE = path.join(dir, 'settings.json')
  const defaults = {
    autoreact: false, autotyping: true, welcome: true,
    off: [], antilink: [], antibadword: [], antispam: [], warns: {},
    owner: null, ownerName: '',
    autodl: true, inline: true, captcha: [],
    goodbye: true, autosticker: false, cooldown: false, adminonly: false, privatemode: false, chatlog: true,
    captchaAll: false, antilinkAll: false, antiurl: false, antispamAll: false, antibadwordAll: false, antiforward: false, antibot: false,
    antisticker: false, antimedia: false, antivoice: false, antifile: false, antimention: false, delservice: false, alertnew: false, alertgroup: false,
    welcomeText: '👋 Welcome to {group}, {name}!', rulesText: '',
    groupWelcome: {}, groupRules: {}, filters: {}, notes: {},
    users: {}, groups: {}, stats: { commands: 0, downloads: 0 }, ttsLang: 'en'
  }
  let settings = { ...defaults }
  try { settings = { ...defaults, ...JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8')) } } catch {}
  const save = () => fs.writeFileSync(SETTINGS_FILE, JSON.stringify(settings))
  let saveTimer = null
  const saveSoon = () => { if (!saveTimer) saveTimer = setTimeout(() => { saveTimer = null; save() }, 5000) }

  const startTime = Date.now()
  let stopped = false
  let offset = 0
  let me = null
  let ctrl = null
  const tttGames = new Map()
  const spamTrack = new Map()
  const adminCache = new Map()
  const captchas = new Map()
  const cooldowns = new Map()
  let meAt = 0

  // ---- chats shown in the app (last 200 messages per chat, only while "Chats in the app" is on) ----
  const CHATS_FILE = path.join(dir, 'chats.json')
  let chatlog = {}
  try { chatlog = JSON.parse(fs.readFileSync(CHATS_FILE, 'utf8')) } catch {}
  let chatsTimer = null
  const saveChats = () => { try { fs.writeFileSync(CHATS_FILE, JSON.stringify(chatlog)) } catch {} }
  const saveChatsSoon = () => { if (!chatsTimer) chatsTimer = setTimeout(() => { chatsTimer = null; saveChats() }, 8000) }
  const LOG_MAX = 200, LOG_CHATS = 500
  const logChat = (cid, info, entry) => {
    if (!settings.chatlog) return
    const k = String(cid)
    const c = chatlog[k] ||= { title: '', type: 'private', last: '', at: 0, unread: 0, msgs: [] }
    if (info?.title) c.title = info.title
    if (info?.type) c.type = info.type
    c.msgs.push(entry)
    if (c.msgs.length > LOG_MAX) c.msgs.splice(0, c.msgs.length - LOG_MAX)
    c.last = entry.t.slice(0, 80)
    c.at = entry.at
    if (!entry.o) c.unread = (c.unread || 0) + 1
    const keys = Object.keys(chatlog)
    if (keys.length > LOG_CHATS) for (const old of keys.sort((a, b) => chatlog[a].at - chatlog[b].at).slice(0, keys.length - LOG_CHATS)) delete chatlog[old]
    saveChatsSoon()
  }
  // the file of a message, so the app can show the photo / play the video or voice message: { k: kind, id, th: small picture, mime, name, dur }
  const fileOf = (m) => {
    if (!m || typeof m !== 'object') return undefined
    const th = (x) => (x?.thumbnail || x?.thumb)?.file_id
    if (m.photo?.length) return { k: 'photo', id: m.photo[m.photo.length - 1].file_id }
    if (m.sticker) return m.sticker.is_animated || m.sticker.is_video ? (th(m.sticker) ? { k: 'sticker', id: th(m.sticker) } : undefined) : { k: 'sticker', id: m.sticker.file_id }
    const v = m.video || m.video_note || m.animation
    if (v) return { k: 'video', id: v.file_id, th: th(v), dur: v.duration, big: (v.file_size || 0) > 20_000_000 || undefined }
    const a = m.voice || m.audio
    if (a) return { k: 'audio', id: a.file_id, dur: a.duration, name: m.audio ? [a.performer, a.title].filter(Boolean).join(' - ') || a.file_name : undefined, big: (a.file_size || 0) > 20_000_000 || undefined }
    if (m.document) return { k: 'doc', id: m.document.file_id, th: th(m.document), name: m.document.file_name, big: (m.document.file_size || 0) > 20_000_000 || undefined }
  }
  const OUT_LABEL = { sendPhoto: '📷 Photo', sendVideo: '🎬 Video', sendAudio: '🎵 Audio', sendVoice: '🎤 Voice', sendSticker: '🖼 Sticker', sendDocument: '📎 File', sendAnimation: '🎞 GIF', sendPoll: '📊 Poll', sendDice: '🎲 Dice', sendMediaGroup: '📷 Album', sendLocation: '📍 Location', sendVideoNote: '⭕ Video message' }
  // an edited message (the "Pong!" that replaces "Pinging...", game boards) or a deleted one changes the saved copy too
  const fixLog = (cid, mid, text) => {
    const c = chatlog[String(cid)]
    if (!c || mid == null) return
    const e = c.msgs.find((x) => x.m === mid)
    if (!e) return
    e.t = String(text).slice(0, 1000)
    if (c.msgs[c.msgs.length - 1] === e) c.last = e.t.slice(0, 80)
    saveChatsSoon()
  }
  const dropLog = (cid, mid) => {
    const c = chatlog[String(cid)]
    if (!c || mid == null) return
    const n = c.msgs.length
    c.msgs = c.msgs.filter((x) => x.m !== mid)
    if (c.msgs.length === n) return
    const l = c.msgs[c.msgs.length - 1]
    c.last = l ? l.t.slice(0, 80) : ''
    saveChatsSoon()
  }
  const rawApi = (method, params) => call(token, method, params)
  const api = async (method, params) => {
    const r = await rawApi(method, params)
    try {
      if (settings.chatlog && params?.chat_id) {
        if (method === 'sendMessage' || OUT_LABEL[method]) {
          let text
          if (method === 'sendMessage') text = String(params.text || '')
          else if (method === 'sendDice') text = `🎲 ${params.emoji || '🎲'} ${r?.dice?.value ?? ''}`.trim()
          else text = `${OUT_LABEL[method]}${params.caption ? ' ' + params.caption : params.question ? ' ' + params.question : ''}`
          if (text) logChat(params.chat_id, null, { o: 1, n: me?.first_name || 'Bot', t: text.slice(0, 1000), at: Date.now(), m: Array.isArray(r) ? r[0]?.message_id : r?.message_id, f: fileOf(Array.isArray(r) ? r[0] : r) })
        } else if ((method === 'editMessageText' || method === 'editMessageCaption') && params.message_id != null) {
          fixLog(params.chat_id, params.message_id, method === 'editMessageText' ? String(params.text || '') : String(params.caption || ''))
        } else if (method === 'deleteMessage' && params.message_id != null) dropLog(params.chat_id, params.message_id)
      }
    } catch {}
    return r
  }

  const photoIds = new Map()     // chat id -> its picture's file id
  const fileCache = new Map()    // the last files, so a video that is read in parts is fetched once
  const FILE_MIME = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', gif: 'image/gif', mp4: 'video/mp4', webm: 'video/webm', mov: 'video/quicktime', oga: 'audio/ogg', ogg: 'audio/ogg', mp3: 'audio/mpeg', m4a: 'audio/mp4', pdf: 'application/pdf' }
  const loadFile = async (fid) => {
    if (!/^[A-Za-z0-9_-]{10,250}$/.test(fid)) return null
    const hit = fileCache.get(fid)
    if (hit) return hit
    const job = (async () => {
      const f = await rawApi('getFile', { file_id: fid })
      const ext = String(f.file_path || '').split('.').pop().toLowerCase()
      return { data: await getBuffer(`${API}/file/bot${token}/${f.file_path}`), mime: FILE_MIME[ext] || (/^photos|profile/.test(f.file_path || '') ? 'image/jpeg' : 'application/octet-stream') }
    })()
    fileCache.set(fid, job)
    if (fileCache.size > 24) fileCache.delete(fileCache.keys().next().value)
    job.catch(() => fileCache.delete(fid))
    return job
  }

  const session = {
    id, kind: 'tg', status: 'starting', settings, me: null,
    claimCode: hooks.claimCode || null,
    uptime: () => uptimeOf(startTime),
    set: async (key, value) => {
      if (TG_AUTO_KEYS.includes(key)) settings[key] = !!value
      else {
        settings.off = settings.off.filter((g) => g !== key)
        if (!value) settings.off.push(key)
      }
      if (key === 'chatlog' && !value) { chatlog = {}; saveChats() }
      save()
    },
    // chats the app can read and answer
    // groups the bot is in and people who used it also show up before a message was logged (a group's plain messages
    // only reach a bot that is an admin there, or when privacy mode is off in BotFather)
    chats: () => [
      ...Object.entries(chatlog).map(([id, c]) => ({ id, title: c.title || id, type: c.type, last: c.last, at: c.at, unread: c.unread || 0 })),
      ...Object.entries(settings.groups || {}).filter(([id]) => !chatlog[id]).map(([id, g]) => ({ id, title: g?.title || id, type: g?.type || 'supergroup', last: '', at: 0, unread: 0 })),
      ...Object.entries(settings.users || {}).filter(([id]) => !chatlog[id]).map(([id, u]) => ({ id, title: u?.n || id, type: 'private', last: '', at: 0, unread: 0 })),
    ].sort((a, b) => b.at - a.at),
    chat: (cid, markRead = true) => {
      const c = chatlog[String(cid)]
      if (!c) {
        const g = settings.groups?.[String(cid)], u = settings.users?.[String(cid)]
        return g || u ? { id: String(cid), title: g?.title || u?.n || String(cid), type: g ? (g.type || 'supergroup') : 'private', msgs: [] } : null
      }
      if (markRead && c.unread) { c.unread = 0; saveChatsSoon() }
      return { id: String(cid), title: c.title || String(cid), type: c.type, msgs: c.msgs }
    },
    // the owner writes from the app: it goes out as the bot
    sendText: async (cid, text) => {
      const k = String(cid)
      if (!chatlog[k] && !settings.users[k] && !settings.groups[k]) throw Object.assign(new Error('Unknown chat'), { code: 404 })
      return api('sendMessage', { chat_id: /^-?\d+$/.test(k) ? Number(k) : k, text: String(text).slice(0, 4000) })
    },
    sendPhoto: async (cid, data, caption) => {
      const k = String(cid)
      if (!chatlog[k] && !settings.users[k] && !settings.groups[k]) throw Object.assign(new Error('Unknown chat'), { code: 404 })
      const r = await upload(token, 'sendPhoto', { chat_id: k, caption: String(caption || '').slice(0, 1000) || undefined }, 'photo', data, 'photo.jpg', 'image/jpeg')
      logChat(k, null, { o: 1, n: me?.first_name || 'Bot', t: ['📷 Photo', caption].filter(Boolean).join(' ').slice(0, 1000), at: Date.now(), m: r?.message_id, f: fileOf(r) })
    },
    // a file of the chats, read through Telegram (bots can load files up to 20 MB)
    file: (fid) => loadFile(fid),
    photo: async (cid) => {
      const k = String(cid)
      if (!chatlog[k] && !settings.users[k] && !settings.groups[k]) return null
      let p = photoIds.get(k)
      if (!p || Date.now() - p.t > 6 * 3600_000) {
        const c = await rawApi('getChat', { chat_id: k })
        p = { t: Date.now(), id: c.photo?.small_file_id || '' }
        if (photoIds.size > 2000) photoIds.clear()
        photoIds.set(k, p)
      }
      return p.id ? loadFile(p.id) : null
    },
    resetOwner: (code) => {
      settings.owner = null; settings.ownerName = ''; save()
      session.claimCode = code
    },
    bcast: null,
    // Sends a plain text alert to whoever claimed this Telegram bot (its owner). Fails silently if no owner yet.
    notifyOwner: (text) => { if (settings.owner) return api('sendMessage', { chat_id: settings.owner, text }).catch(() => {}); return null },
    setTexts: (welcome, rules) => {
      if (typeof welcome === 'string') settings.welcomeText = welcome.slice(0, 1000)
      if (typeof rules === 'string') settings.rulesText = rules.slice(0, 2000)
      save()
    },
    stats: () => ({
      users: Object.keys(settings.users).length,
      groups: Object.keys(settings.groups).length,
      commands: settings.stats.commands,
      downloads: settings.stats.downloads
    }),
    // Owner/app broadcast to everyone who uses the bot. Runs in the background; progress in session.bcast.
    broadcast: (text, target = 'all') => {
      if (session.bcast?.running) return null
      const ids = [
        ...(target !== 'groups' ? Object.keys(settings.users) : []),
        ...(target !== 'users' ? Object.keys(settings.groups) : [])
      ]
      const b = session.bcast = { running: true, total: ids.length, sent: 0, failed: 0, target, at: Date.now() }
      ;(async () => {
        for (const cid of ids) {
          if (stopped) break
          try { await api('sendMessage', { chat_id: cid, text }); b.sent++ } catch (e) {
            b.failed++
            if (e.code === 403 || e.code === 400) { delete settings.users[cid]; delete settings.groups[cid] }
            if (e.retry) await sleep(e.retry * 1000)
          }
          await sleep(60)
        }
        b.running = false
        save()
      })()
      return b
    },
    stop: () => { stopped = true; try { ctrl?.abort() } catch {}; if (saveTimer) { clearTimeout(saveTimer); save() }; if (chatsTimer) { clearTimeout(chatsTimer); saveChats() } },
    remove: async () => {
      session.stop()
      await api('deleteMyCommands', {}).catch(() => {})
      fs.rmSync(dir, { recursive: true, force: true })
      setStatus('removed')
    }
  }
  const setStatus = (s) => { session.status = s; hooks.onStatus?.(s, session) }

  // ---------------- polling loop ----------------
  async function loop() {
    while (!stopped) {
      try {
        if (me && Date.now() - meAt > 5 * 60_000) { me = await api('getMe').catch(() => me); session.me = me; meAt = Date.now() }
        if (!me) {
          me = await api('getMe')
          meAt = Date.now()
          session.me = me
          await api('deleteWebhook', { drop_pending_updates: false }).catch(() => {})
          await api('setMyCommands', { commands: MENU_COMMANDS }).catch(() => {})
          setStatus('connected')
        }
        ctrl = new AbortController()
        const updates = await call(token, 'getUpdates',
          { offset, timeout: 30, allowed_updates: ['message', 'edited_message', 'callback_query', 'inline_query', 'my_chat_member', 'channel_post', 'edited_channel_post'] }, ctrl.signal)
        if (session.status !== 'connected') setStatus('connected')
        for (const u of updates) {
          offset = u.update_id + 1
          handleUpdate(u).catch((e) => console.log(`[tg ${id}] ${e?.name || 'Error'}`))
        }
      } catch (e) {
        if (stopped) break
        if (e.code === 401 || e.code === 404) {   // token revoked in BotFather
          stopped = true
          setStatus('invalid')
          break
        }
        if (e.code === 409) await api('deleteWebhook', {}).catch(() => {})
        if (session.status === 'connected') setStatus('reconnecting')
        await sleep((e.retry || 5) * 1000)
      }
    }
  }

  // Telegram bots are a Pro feature: while the owner's account is not on Pro the bot only says so (once in a while per chat)
  const proNotice = new Map()
  async function lockedReply(u) {
    const chat = u.message?.chat || u.callback_query?.message?.chat
    if (!chat) return
    const k = String(chat.id), last = proNotice.get(k) || 0
    if (Date.now() - last < 2 * 3600_000) return
    proNotice.set(k, Date.now())
    await api('sendMessage', { chat_id: chat.id, text: '🔴 Your plan has expired. Please renew your plan in the Zanebot app to use commands again.' }).catch(() => {})
  }

  /** The app's Chats tab: every message that reaches the bot, also while the plan has ended or the message is not a command. */
  function logIncoming(msg) {
    if (!settings.chatlog || msg.from?.is_bot || msg.new_chat_members || msg.left_chat_member) return
    const chat = msg.chat, who = msg.from ? nameOf(msg.from) : (chat.title || ''), priv = chat.type === 'private'
    const label = msg.sticker ? `🖼 Sticker ${msg.sticker.emoji || ''}` : msg.photo ? '📷 Photo' : msg.video ? '🎬 Video' : msg.animation ? '🎞 GIF' : msg.voice ? '🎤 Voice message'
      : msg.audio ? '🎵 Audio' : msg.video_note ? '⭕ Video message' : msg.document ? `📎 ${msg.document.file_name || 'File'}` : msg.location ? '📍 Location' : msg.contact ? '👤 Contact' : msg.poll ? '📊 Poll' : ''
    const body = [label, msg.text || msg.caption || ''].filter(Boolean).join(' ')
    if (body) logChat(chat.id, { title: priv ? who : (chat.title || ''), type: chat.type }, { o: 0, n: who, t: body.slice(0, 1000), at: (msg.date || 0) * 1000 || Date.now(), m: msg.message_id, f: fileOf(msg) })
  }

  async function handleUpdate(u) {
    const inc = u.message || u.channel_post
    if (inc) logIncoming(inc)
    if (u.channel_post || u.edited_channel_post) {   // channels are only shown in the app
      const e = u.edited_channel_post
      if (e && settings.chatlog) fixLog(e.chat.id, e.message_id, [e.text || e.caption || '', '✏️'].filter(Boolean).join(' '))
      const c = (u.channel_post || e).chat
      if (settings.groups[c.id]?.type !== 'channel') { settings.groups[c.id] = { title: c.title || '', type: 'channel' }; saveSoon() }
      return
    }
    if (hooks.isPro && !hooks.isPro()) {
      if (u.my_chat_member) return onMembership(u.my_chat_member)
      if (u.message?.text?.startsWith('/start') && settings.owner == null) { /* claiming the bot is still allowed */ } else return lockedReply(u)
    }
    if (u.callback_query) return onButton(u.callback_query)
    if (u.inline_query) return onInline(u.inline_query)
    if (u.my_chat_member) return onMembership(u.my_chat_member)
    if (u.message) return onMessage(u.message)
    if (u.edited_message) {   // only keeps the app's copy of the chat up to date, the command is not run again
      const e = u.edited_message
      if (settings.chatlog && !e.from?.is_bot) fixLog(e.chat.id, e.message_id, [e.text || e.caption || ''].filter(Boolean).join(' ') + ' ✏️')
    }
  }

  const fileBuffer = async (fileId) => {
    const f = await api('getFile', { file_id: fileId })
    return getBuffer(`${API}/file/bot${token}/${f.file_path}`)
  }

  const isAdminOf = async (chatId, userId) => {
    const k = `${chatId}:${userId}`
    const c = adminCache.get(k)
    if (c && Date.now() - c.t < 60_000) return c.v
    const m = await api('getChatMember', { chat_id: chatId, user_id: userId }).catch(() => null)
    const v = ['administrator', 'creator'].includes(m?.status)
    adminCache.set(k, { v, t: Date.now() })
    return v
  }

  // ---------------- tic-tac-toe buttons ----------------
  const board = (b, done) => done ? undefined : ({
    inline_keyboard: [0, 1, 2].map((r) => [0, 1, 2].map((c) => {
      const i = r * 3 + c
      return { text: b[i] || '·', callback_data: `ttt:${i}` }
    }))
  })
  const boardText = (b) => [0, 3, 6].map((i) => b.slice(i, i + 3).map((v) => v || '⬜').join('')).join('\n')

  // ---------------- button menu ----------------
  const cats = () => TG_GROUPS.filter((g) => !settings.off.includes(g[0]))
  const menuHome = () => ({
    text: `╭━━〔 ${me.first_name} 〕━━\n┃ ⏱ Uptime: ${session.uptime()}\n┃ 👑 Made by ${config.FOUNDER.name}\n╰━━━━━━━━━━━━━\n\nPick a category 👇`,
    reply_markup: {
      inline_keyboard: [
        ...chunk(cats().map((g) => ({ text: `${CAT_ICON[g[0]] || '•'} ${g[1]}`, callback_data: 'menu:' + g[0] })), 2),
        [{ text: `👑 Made by ${config.FOUNDER.name}`, callback_data: 'menu:about' }]
      ]
    }
  })
  const menuPage = (key) => {
    if (key === 'about') {
      return {
        text: `👑 ${me.first_name}\n\nMade by ${config.FOUNDER.name}\n${config.FOUNDER.about}\n\nRuns on Zanebot.`,
        reply_markup: { inline_keyboard: [[{ text: '⬅️ Back', callback_data: 'menu:home' }]] }
      }
    }
    const g = TG_GROUPS.find((x) => x[0] === key)
    if (!g || settings.off.includes(key)) return menuHome()
    return {
      text: `${CAT_ICON[key] || ''} ${g[1]}\n${g[2]}\n\n` + g[3].map(([c, d]) => `${c}\n   ${d}`).join('\n\n'),
      reply_markup: { inline_keyboard: [[{ text: '⬅️ Back', callback_data: 'menu:home' }]] }
    }
  }

  // ---------------- inline search: @bot <song name> ----------------
  async function onInline(iq) {
    const answer = (results, extra = {}) => api('answerInlineQuery', { inline_query_id: iq.id, results, cache_time: 300, ...extra })
    if (!settings.inline || !yts) return answer([], { cache_time: 10 })
    const q = (iq.query || '').trim()
    if (q.length < 2) return answer([], { cache_time: 5 })
    const { videos } = await yts(q)
    return answer(videos.slice(0, 20).map((v) => ({
      type: 'article',
      id: v.videoId,
      title: v.title.slice(0, 120),
      description: `${v.timestamp} • ${v.author?.name || ''}`,
      thumbnail_url: v.thumbnail,
      input_message_content: { message_text: `🎵 ${v.title}\n⏱ ${v.timestamp}\n${v.url}` },
      reply_markup: {
        inline_keyboard: [
          [{ text: '▶️ Watch', url: v.url }],
          [{ text: '🎧 Get the song', url: `https://t.me/${me.username}?start=song_${v.videoId}` }]
        ]
      }
    })))
  }

  // the bot was added to / removed from a chat, or a user blocked it
  async function onMembership(u) {
    const st = u.new_chat_member?.status
    const cid = u.chat.id
    if (['left', 'kicked'].includes(st)) { delete settings.users[cid]; delete settings.groups[cid] }
    else if (u.chat.type !== 'private') settings.groups[cid] = { title: u.chat.title || '', type: u.chat.type }
    saveSoon()
  }

  // ---------------- downloads ----------------
  async function sendSong(chatId, v, kind, extra = {}) {
    if (v.seconds > 20 * 60) return api('sendMessage', { chat_id: chatId, text: '❌ Videos longer than 20 minutes are not supported.', ...extra })
    const artist = v.artist.replace(/ - Topic$/, '')
    await api('sendPhoto', { chat_id: chatId, photo: v.thumbnail, caption: `🎵 ${v.title}\n👤 ${artist}${v.timestamp ? `\n⏱ ${v.timestamp}` : ''}\n\n📥 Downloading...`, ...extra }).catch(() => {})
    try {
      await api('sendChatAction', { chat_id: chatId, action: kind === 'video' ? 'upload_video' : 'upload_voice' }).catch(() => {})
      const { buf } = await ytFetch(v, kind)
      if (kind === 'video') await upload(token, 'sendVideo', { chat_id: chatId, caption: v.title, supports_streaming: true }, 'video', buf, 'video.mp4', 'video/mp4')
      else await upload(token, 'sendAudio', { chat_id: chatId, title: v.title, performer: artist, duration: v.seconds || undefined }, 'audio', buf, 'song.m4a', 'audio/mp4')
      settings.stats.downloads++; saveSoon()
    } catch (e) {
      console.log('[tg] song: ' + (e?.name || 'Error'))
      return api('sendMessage', { chat_id: chatId, text: `❌ The download failed. ${ytReason(e)}`, ...extra })
    }
  }

  // Photos are uploaded (Telegram cannot open TikTok's picture links itself). An album takes 2-10 photos; a single one goes alone.
  async function sendPhotos(chatId, photos, caption, extra) {
    for (const [n, part] of chunk(photos, 10).entries()) {
      const cap = n === 0 ? { caption } : {}
      if (part.length === 1) { await upload(token, 'sendPhoto', { chat_id: chatId, ...cap, ...extra }, 'photo', part[0].buf, 'photo.' + part[0].ext, part[0].mime); continue }
      const fd = new FormData()
      fd.append('chat_id', String(chatId))
      for (const [k, v] of Object.entries(extra)) if (v !== undefined) fd.append(k, typeof v === 'object' ? JSON.stringify(v) : String(v))
      fd.append('media', JSON.stringify(part.map((_, i) => ({ type: 'photo', media: `attach://p${i}`, ...(i === 0 ? cap : {}) }))))
      part.forEach((p, i) => fd.append(`p${i}`, new Blob([p.buf], { type: p.mime }), `p${i}.${p.ext}`))
      const j = await (await fetch(`${API}/bot${token}/sendMediaGroup`, { method: 'POST', body: fd })).json().catch(() => ({ ok: false }))
      if (!j.ok) throw Object.assign(new Error(j.description || 'Upload failed'), { code: j.error_code })
    }
  }

  async function sendSocial(chatId, url, extra = {}) {
    await api('sendChatAction', { chat_id: chatId, action: 'upload_video' }).catch(() => {})
    const by = `✅ Downloaded by @${me.username}`
    try {
      const r = await getSocial(url)
      const caption = r.title ? `${r.title.slice(0, 900)}\n\n${by}` : by
      if (r.photos.length) await sendPhotos(chatId, r.photos, caption, extra)
      if (r.video) await upload(token, 'sendVideo', { chat_id: chatId, caption, supports_streaming: true, ...extra }, 'video', r.video.buf, 'video.mp4', 'video/mp4')
      if (r.audio) await upload(token, 'sendAudio', { chat_id: chatId, title: r.audio.title }, 'audio', r.audio.buf, 'sound.' + r.audio.ext, r.audio.mime).catch(() => {})
      if (r.photos.length && r.photos.length < r.total) await api('sendMessage', { chat_id: chatId, text: `⚠️ Got ${r.photos.length} of ${r.total} photos.` }).catch(() => {})
      settings.stats.downloads++; saveSoon()
    } catch (e) {
      console.log('[tg] dl: ' + (e?.name || 'Error'))
      return api('sendMessage', { chat_id: chatId, text: /too big/.test(e.message) ? "❌ This video is over Telegram's 50 MB bot limit." : "❌ Couldn't download that link. It may be private or deleted. If not, try again in a minute.", ...extra })
    }
  }

  // ---------------- saved replies (filters + notes) ----------------
  const savedFrom = (m, fallback) => {
    if (!m) return fallback ? { type: 'text', text: fallback } : null
    const cap = m.caption || fallback || ''
    if (m.photo?.length) return { type: 'photo', file: m.photo[m.photo.length - 1].file_id, text: cap }
    if (m.video) return { type: 'video', file: m.video.file_id, text: cap }
    if (m.animation) return { type: 'animation', file: m.animation.file_id, text: cap }
    if (m.sticker) return { type: 'sticker', file: m.sticker.file_id }
    if (m.document) return { type: 'document', file: m.document.file_id, text: cap }
    if (m.audio) return { type: 'audio', file: m.audio.file_id, text: cap }
    if (m.voice) return { type: 'voice', file: m.voice.file_id, text: cap }
    const t = fallback || m.text
    return t ? { type: 'text', text: t } : null
  }
  const sendSaved = (chatId, item, extra = {}) => {
    if (item.type === 'text') return api('sendMessage', { chat_id: chatId, text: item.text, ...extra })
    const method = { photo: 'sendPhoto', video: 'sendVideo', animation: 'sendAnimation', sticker: 'sendSticker', document: 'sendDocument', audio: 'sendAudio', voice: 'sendVoice' }[item.type]
    return api(method, { chat_id: chatId, [item.type]: item.file, ...(item.text ? { caption: item.text } : {}), ...extra })
  }

  // ---------------- welcome + captcha ----------------
  const fill = (t, user, chat) => t.replace(/\{name\}/g, nameOf(user)).replace(/\{group\}/g, chat.title || 'the group')
  const welcomeFor = (chat, user) => {
    const rules = settings.groupRules[chat.id] || settings.rulesText
    return fill(settings.groupWelcome[chat.id] || settings.welcomeText, user, chat) + (rules ? '\n\n📜 Send /rules to read the group rules.' : '')
  }

  async function startCaptcha(chat, user) {
    const k = `${chat.id}:${user.id}`
    await api('restrictChatMember', { chat_id: chat.id, user_id: user.id, permissions: ALL_PERMS(false) }).catch(() => {})
    const sent = await api('sendMessage', {
      chat_id: chat.id,
      text: `👋 ${nameOf(user)}, welcome to ${chat.title || 'the group'}!\nTap the button within 2 minutes to show you're human.`,
      reply_markup: { inline_keyboard: [[{ text: "✅ I'm human", callback_data: `cap:${user.id}` }]] }
    })
    const timer = setTimeout(async () => {
      if (!captchas.has(k)) return
      captchas.delete(k)
      await api('deleteMessage', { chat_id: chat.id, message_id: sent.message_id }).catch(() => {})
      await api('banChatMember', { chat_id: chat.id, user_id: user.id }).catch(() => {})
      await api('unbanChatMember', { chat_id: chat.id, user_id: user.id, only_if_banned: true }).catch(() => {})
      await api('sendMessage', { chat_id: chat.id, text: `🚫 ${nameOf(user)} didn't pass the captcha and was removed.` }).catch(() => {})
    }, 120_000)
    captchas.set(k, { timer, msgId: sent.message_id, user })
  }

  async function onButton(q) {
    const msg = q.message
    const answer = (text, alert = false) => api('answerCallbackQuery', { callback_query_id: q.id, ...(text ? { text, show_alert: alert } : {}) })
    if (!msg || !q.data) return answer()

    if (q.data.startsWith('menu:')) {
      const page = q.data === 'menu:home' ? menuHome() : menuPage(q.data.slice(5))
      await api('editMessageText', { chat_id: msg.chat.id, message_id: msg.message_id, ...page }).catch(() => {})
      return answer()
    }

    if (q.data.startsWith('cap:')) {
      const uid = +q.data.slice(4)
      if (q.from.id !== uid) return answer("This button isn't for you.", true)
      const k = `${msg.chat.id}:${uid}`
      const c = captchas.get(k)
      if (!c) return answer('Already done.')
      clearTimeout(c.timer)
      captchas.delete(k)
      const chatInfo = await api('getChat', { chat_id: msg.chat.id }).catch(() => null)
      await api('restrictChatMember', { chat_id: msg.chat.id, user_id: uid, permissions: chatInfo?.permissions || ALL_PERMS(true) }).catch(() => {})
      await api('deleteMessage', { chat_id: msg.chat.id, message_id: msg.message_id }).catch(() => {})
      if (settings.welcome) await api('sendMessage', { chat_id: msg.chat.id, text: welcomeFor(msg.chat, q.from) }).catch(() => {})
      return answer('Verified ✅')
    }

    if (!q.data.startsWith('ttt:')) return answer()
    const key = `${msg.chat.id}:${msg.message_id}`
    const g = tttGames.get(key)
    if (!g) return api('answerCallbackQuery', { callback_query_id: q.id, text: 'This game is over.' })
    const who = q.from
    if (!g.players[1] && who.id !== g.players[0].id) g.players[1] = who
    const cur = g.players[g.turn]
    if (!cur || cur.id !== who.id) return api('answerCallbackQuery', { callback_query_id: q.id, text: 'Not your turn.' })
    const i = +q.data.split(':')[1]
    if (g.b[i]) return api('answerCallbackQuery', { callback_query_id: q.id, text: 'That spot is taken.' })
    g.b[i] = g.turn === 0 ? '❌' : '⭕'
    const won = WIN.some((l) => l.every((x) => g.b[x] === g.b[i]))
    const draw = g.b.every(Boolean)
    let text
    if (won || draw) {
      tttGames.delete(key)
      text = `🎮 Tic-tac-toe\n\n${boardText(g.b)}\n\n${won ? `🏆 ${nameOf(cur)} wins!` : '🤝 Draw!'}`
    } else {
      g.turn = 1 - g.turn
      const next = g.players[g.turn]
      text = `🎮 Tic-tac-toe\n❌ ${nameOf(g.players[0])}  vs  ⭕ ${g.players[1] ? nameOf(g.players[1]) : 'anyone'}\n\n👉 ${next ? nameOf(next) : 'Anyone'} (${g.turn === 0 ? '❌' : '⭕'}) to play`
    }
    await api('editMessageText', { chat_id: msg.chat.id, message_id: msg.message_id, text, reply_markup: board(g.b, won || draw) }).catch(() => {})
    return api('answerCallbackQuery', { callback_query_id: q.id })
  }

  // ---------------- messages ----------------
  const lastSticker = new Map()   // chatId -> last sticker sent there (so /toimg works without replying)
  async function onMessage(msg) {
    const chat = msg.chat
    const chatId = chat.id
    if (msg.sticker) { lastSticker.set(chatId, msg.sticker); if (lastSticker.size > 500) lastSticker.clear() }
    const from = msg.from || {}
    if (from.is_bot) return
    const isGroup = chat.type === 'group' || chat.type === 'supergroup'
    const text = msg.text || msg.caption || ''
    const groupsOn = !settings.off.includes('group')

    const send = (t, extra = {}) => api('sendMessage', { chat_id: chatId, text: t, ...extra })
    const reply = (t, extra = {}) => send(t, { reply_parameters: { message_id: msg.message_id, allow_sending_without_reply: true }, ...extra })
    const replyTo = { reply_parameters: { message_id: msg.message_id, allow_sending_without_reply: true } }

    // who uses the bot (for stats and broadcast)
    if (chat.type === 'private' && !settings.users[chatId]) {
      settings.users[chatId] = { n: nameOf(from), t: Date.now() }; saveSoon()
      if (settings.alertnew && settings.owner && from.id !== settings.owner) session.notifyOwner(`🆕 New user: ${nameOf(from)}${from.username ? ' @' + from.username : ''}`)
    }
    if (isGroup && !settings.groups[chatId]) { settings.groups[chatId] = { title: chat.title || '', type: chat.type }; saveSoon() }

    // joins: captcha first, then the welcome
    if (msg.new_chat_members) {
      const meAdmin = await isAdminOf(chatId, me.id)
      const useCaptcha = groupsOn && (settings.captchaAll || settings.captcha.includes(chatId)) && meAdmin
      if (settings.delservice && meAdmin) api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
      const adderIsAdmin = from.id ? await isAdminOf(chatId, from.id) : false
      for (const m of msg.new_chat_members) {
        if (m.id === me.id) {
          if (settings.alertgroup) session.notifyOwner(`👥 I was added to a group: ${chat.title || chatId}`)
          await send(`👋 Thanks for adding me!\nMake me an admin to use the group tools. Send /menu to see everything I can do.`); continue
        }
        if (m.is_bot) {
          if (groupsOn && settings.antibot && meAdmin && !adderIsAdmin) {
            await api('banChatMember', { chat_id: chatId, user_id: m.id }).catch(() => {})
            await api('unbanChatMember', { chat_id: chatId, user_id: m.id, only_if_banned: true }).catch(() => {})
          }
          continue
        }
        if (useCaptcha) await startCaptcha(chat, m)
        else if (settings.welcome) await send(welcomeFor(chat, m))
      }
      return
    }
    if (msg.left_chat_member) {
      if (msg.left_chat_member.id === me.id) { delete settings.groups[chatId]; saveSoon(); return }
      if (settings.delservice && await isAdminOf(chatId, me.id)) api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
      if (settings.goodbye) return send(`👋 Bye, ${nameOf(msg.left_chat_member)}!`)
      return
    }

    let isAdmin = false, botAdmin = false
    if (isGroup) {
      isAdmin = await isAdminOf(chatId, from.id)
      botAdmin = await isAdminOf(chatId, me.id)
    }

    // private bot: only the owner may use it in private chat
    if (settings.privatemode && chat.type === 'private' && settings.owner && from.id !== settings.owner) {
      if (text || msg.photo) return send('🔒 This bot is private.')
      return
    }

    // ---- media / forward blocks in groups (silent delete) ----
    if (isGroup && groupsOn && !isAdmin && botAdmin) {
      const kill = () => api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
      if (settings.antiforward && (msg.forward_origin || msg.forward_date)) return kill()
      if (settings.antisticker && msg.sticker) return kill()
      if (settings.antimedia && (msg.photo || msg.video || msg.animation)) return kill()
      if (settings.antivoice && (msg.voice || msg.audio || msg.video_note)) return kill()
      if (settings.antifile && msg.document && !msg.animation) return kill()
    }

    // a photo sent to the bot in private becomes a sticker
    if (settings.autosticker && chat.type === 'private' && msg.photo && !msg.caption && sharp) {
      try {
        const webp = await sharp(await fileBuffer(msg.photo[msg.photo.length - 1].file_id)).resize(512, 512, { fit: 'contain', background: { r: 0, g: 0, b: 0, alpha: 0 } }).webp().toBuffer()
        await upload(token, 'sendSticker', { chat_id: chatId }, 'sticker', webp, 'sticker.webp', 'image/webp')
      } catch {}
      return
    }
    if (!text) return

    if (settings.autoreact) {
      api('setMessageReaction', { chat_id: chatId, message_id: msg.message_id, reaction: [{ type: 'emoji', emoji: pick(REACTIONS) }] }).catch(() => {})
    }

    const kickUser = async (userId) => {
      await api('banChatMember', { chat_id: chatId, user_id: userId })
      await api('unbanChatMember', { chat_id: chatId, user_id: userId, only_if_banned: true }).catch(() => {})
    }

    const addWarn = async (user, reason) => {
      const g = (settings.warns[chatId] ||= {})
      g[user.id] = (g[user.id] || 0) + 1
      if (g[user.id] >= config.MAX_WARNS) {
        delete g[user.id]; save()
        if (!botAdmin) return send(`⚠️ ${nameOf(user)} reached ${config.MAX_WARNS} warns, but I need to be an admin to remove them.`)
        await kickUser(user.id).catch(() => {})
        return send(`🚫 ${nameOf(user)} was removed after ${config.MAX_WARNS} warns.`)
      }
      save()
      return send(`⚠️ ${nameOf(user)} warned (${g[user.id]}/${config.MAX_WARNS})\nReason: ${reason}`)
    }

    // ---- group protection ----
    if (isGroup && groupsOn && !isAdmin) {
      if (settings.antispamAll || settings.antispam.includes(chatId)) {
        const k = `${chatId}:${from.id}`
        const now = Date.now()
        const times = (spamTrack.get(k) || []).filter((t) => now - t < 5000)
        times.push(now)
        spamTrack.set(k, times)
        if (times.length >= 6) { spamTrack.delete(k); return addWarn(from, 'Spam') }
      }
      if ((settings.antibadwordAll || settings.antibadword.includes(chatId)) && hasBadWord(text, settings.badWords?.[chatId])) {
        if (botAdmin) await api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
        return addWarn(from, 'Bad word')
      }
      if ((settings.antilinkAll || settings.antilink.includes(chatId)) && /(t\.me\/(\+|joinchat)|telegram\.me\/|chat\.whatsapp\.com\/)/i.test(text)) {
        if (botAdmin) await api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
        return send(`🚫 ${nameOf(from)}, invite links aren't allowed here.`)
      }
      if (settings.antiurl && [...(msg.entities || []), ...(msg.caption_entities || [])].some((e) => e.type === 'url' || e.type === 'text_link')) {
        if (botAdmin) await api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
        return send(`🚫 ${nameOf(from)}, links aren't allowed here.`)
      }
      if (settings.antimention && [...(msg.entities || []), ...(msg.caption_entities || [])].filter((e) => e.type === 'mention' || e.type === 'text_mention').length >= 5) {
        if (botAdmin) await api('deleteMessage', { chat_id: chatId, message_id: msg.message_id }).catch(() => {})
        return send(`🚫 ${nameOf(from)}, please don't tag so many people.`)
      }
    }

    // ---- not a command: links, #notes, filters ----
    const m = text.match(/^[/.]([a-zA-Z0-9_]+)(?:@(\w+))?(?:\s+([\s\S]*))?$/)
    if (!m) {
      const link = text.match(SOCIAL_RE)?.[0]
      if (link && settings.autodl && !settings.off.includes('social') && (!isGroup || text.trim() === link)) {
        return sendSocial(chatId, link, replyTo)
      }
      if (!settings.off.includes('notes')) {
        const tag = text.match(/^#([\w-]{1,40})$/)
        const note = tag && settings.notes[chatId]?.[tag[1].toLowerCase()]
        if (note) return sendSaved(chatId, note, replyTo)
        const fl = settings.filters[chatId]
        if (fl) {
          for (const kw of Object.keys(fl)) {
            if (new RegExp(`(^|[^\\p{L}\\p{N}])${escapeRe(kw)}($|[^\\p{L}\\p{N}])`, 'iu').test(text)) return sendSaved(chatId, fl[kw], replyTo)
          }
        }
      }
      return
    }
    if (m[2] && m[2].toLowerCase() !== (me.username || '').toLowerCase()) return
    const cmd = m[1].toLowerCase()
    const q = (m[3] || '').trim()
    const args = q.split(/\s+/).filter(Boolean)
    const arg = (args[0] || '').toLowerCase()

    // owner claim from the Zanebot app link: t.me/<bot>?start=<code>
    if (cmd === 'start') {
      // "Get the song" button from inline search
      if (args[0]?.startsWith('song_') && !settings.off.includes('download') && yts) {
        const v = await findSong(`https://youtu.be/${args[0].slice(5)}`, 'song', yts).catch(() => null)
        if (v) return sendSong(chatId, v, 'song', replyTo)
      }
      if (chat.type === 'private' && args[0] && session.claimCode && args[0] === session.claimCode && !settings.owner) {
        settings.owner = from.id
        settings.ownerName = nameOf(from)
        save()
        session.claimCode = null
        hooks.onClaim?.(session)
        return reply(`👑 You're now the owner of ${me.first_name}.\nYou can manage it from the Zanebot app.\n\nSend /menu to see everything I can do.`)
      }
      return send(`👋 Hi ${nameOf(from)}! I'm ${me.first_name}.\n\nWhat I can do 👇`, { ...menuHome(), text: `👋 Hi ${nameOf(from)}! I'm ${me.first_name}.\n\nPick a category to see what I can do 👇` })
    }

    if (appStopped()) { const t = pausedText('tg' + chatId); return t ? reply(t) : undefined }
    const group = TG_CMD_GROUP[cmd]
    if (group && settings.off.includes(group)) return reply('🔒 This command is turned off in the Zanebot app.')
    settings.stats.commands++
    saveSoon()
    const isOwner = settings.owner && from.id === settings.owner
    if (!isOwner) {
      if (settings.adminonly && isGroup && !isAdmin) return
      if (settings.cooldown) {
        const ck = `${chatId}:${from.id}`
        if (Date.now() - (cooldowns.get(ck) || 0) < 3000) return
        cooldowns.set(ck, Date.now())
        if (cooldowns.size > 2000) cooldowns.clear()
      }
    }
    if (settings.autotyping) api('sendChatAction', { chat_id: chatId, action: 'typing' }).catch(() => {})

    const target = msg.reply_to_message?.from || (msg.entities || []).find((e) => e.type === 'text_mention')?.user
    const needGroup = () => { if (!isGroup) { reply('👥 This works in groups only.'); return false } return true }
    const needAdmin = () => { if (!isAdmin) { reply('⛔ Only group admins can do this.'); return false } return true }
    const needBotAdmin = () => { if (!botAdmin) { reply('⚠️ Make me an admin first.'); return false } return true }

    const groupToggle = (key, label) => {
      if (!needGroup() || !needAdmin()) return
      if (arg !== 'on' && arg !== 'off') return reply(`Use: /${cmd} on or /${cmd} off\nNow: ${onOff(settings[key].includes(chatId))}`)
      settings[key] = settings[key].filter((c) => c !== chatId)
      if (arg === 'on') settings[key].push(chatId)
      save()
      return reply(`${label} ${onOff(arg === 'on')}`)
    }

    const photoOf = (mm) => {
      if (!mm) return null
      if (mm.photo?.length) return mm.photo[mm.photo.length - 1].file_id
      if (mm.document?.mime_type?.startsWith('image/')) return mm.document.file_id
      return null
    }
    const getImage = async () => {
      const fid = photoOf(msg) || photoOf(msg.reply_to_message)
      return fid ? fileBuffer(fid) : null
    }

    switch (cmd) {
      // ================= GENERAL =================
      case 'menu':
      case 'help':
        return send('', { ...menuHome(), ...replyTo })

      case 'alive':
        return reply(`🤖 ${me.first_name} is alive!\n⏱ Uptime: ${session.uptime()}`)

      case 'ping': {
        const t = Date.now()
        const sent = await reply('🏓 Pinging...')
        return api('editMessageText', { chat_id: chatId, message_id: sent.message_id, text: `🏓 Pong! ${Date.now() - t}ms` })
      }

      case 'founder':
      case 'creator':
      case 'dev': {
        const f = config.FOUNDER
        await reply(`👑 ${me.first_name}\n\nMade by ${f.name}\n${f.about}${f.github ? `\nGitHub: ${f.github}` : ''}`)
        if (f.number) await api('sendContact', { chat_id: chatId, phone_number: '+' + f.number, first_name: f.name }).catch(() => {})
        return
      }

      case 'id':
        return reply(`Chat ID: ${chatId}\nYour ID: ${from.id}${target ? `\n${nameOf(target)}: ${target.id}` : ''}`)

      case 'calc': {
        if (!/^[0-9+\-*/().%\s]+$/.test(q)) return reply('Use: /calc 5*(3+2)')
        try { return reply(`🧮 ${q} = ${Function(`"use strict";return (${q})`)()}`) } catch { return reply('❌ That sum is not valid.') }
      }

      // ================= DOWNLOAD =================
      case 'yts': {
        if (!yts) return reply('⚠️ Search is not installed on the server.')
        if (!q) return reply('Use: /yts <name>')
        const { videos } = await yts(q)
        if (!videos.length) return reply('❌ Nothing found.')
        return reply(videos.slice(0, 8).map((v, i) => `${i + 1}. ${v.title}\n⏱ ${v.timestamp} | 👁 ${v.views}\n${v.url}`).join('\n\n'), { link_preview_options: { is_disabled: true } })
      }

      case 'song':
      case 'play':
      case 'ytm':
      case 'video': {
        const ask = q || msg.reply_to_message?.text || ''
        if (!ask) return reply(`Use: /${cmd} <name or YouTube link>`)
        const kind = cmd === 'video' ? 'video' : 'song'
        const v = await findSong(ask.slice(0, 200), kind, yts).catch(() => null)
        if (!v) return reply('❌ Nothing found.')
        return sendSong(chatId, v, kind, replyTo)
      }

      // ================= SOCIAL =================
      case 'dl':
      case 'tiktok':
      case 'tt':
      case 'ig':
      case 'insta':
      case 'fb': {
        const link = (q || msg.reply_to_message?.text || '').match(SOCIAL_RE)?.[0]
        if (!link) return reply('Use: /dl <TikTok, Instagram or Facebook link>')
        return sendSocial(chatId, link, replyTo)
      }

      // ================= FILTERS & NOTES =================
      case 'filter':
      case 'save': {
        if (isGroup && !needAdmin()) return
        const key = (args[0] || '').toLowerCase()
        if (!key) return reply(cmd === 'filter' ? 'Use: /filter <word> <reply>\nOr reply to a message with /filter <word>' : 'Use: /save <name> <text>\nOr reply to a message with /save <name>')
        const item = savedFrom(msg.reply_to_message, args.slice(1).join(' ') || null)
        if (!item) return reply('Add the reply text, or reply to a message.')
        const store = cmd === 'filter' ? settings.filters : settings.notes
        const box = (store[chatId] ||= {})
        if (!box[key] && Object.keys(box).length >= 150) return reply('❌ This chat has too many saved items. Delete some first.')
        box[key] = item
        save()
        return reply(cmd === 'filter' ? `✅ Filter saved. I'll reply when someone says "${key}".` : `✅ Note saved. Get it with #${key}`)
      }

      case 'stop':
      case 'clear': {
        if (isGroup && !needAdmin()) return
        const key = (args[0] || '').toLowerCase()
        const store = cmd === 'stop' ? settings.filters : settings.notes
        if (!key || !store[chatId]?.[key]) return reply(`❌ No ${cmd === 'stop' ? 'filter' : 'note'} called "${key}".`)
        delete store[chatId][key]
        save()
        return reply(`🗑️ Deleted "${key}"`)
      }

      case 'filters':
      case 'notes': {
        const box = (cmd === 'filters' ? settings.filters : settings.notes)[chatId] || {}
        const keys = Object.keys(box)
        if (!keys.length) return reply(cmd === 'filters' ? 'No filters in this chat yet. Add one with /filter' : 'No notes in this chat yet. Add one with /save')
        return reply((cmd === 'filters' ? '📝 Filters\n\n' : '📒 Notes\n\n') + keys.map((k) => (cmd === 'notes' ? `#${k}` : `• ${k}`)).join('\n'))
      }

      case 'get': {
        const note = settings.notes[chatId]?.[(args[0] || '').toLowerCase()]
        if (!note) return reply('❌ No note with that name. See /notes')
        return sendSaved(chatId, note, replyTo)
      }

      // ================= WELCOME, RULES, CAPTCHA =================
      case 'captcha': return groupToggle('captcha', '🤖 Captcha')

      case 'setwelcome':
      case 'setrules': {
        if (!needGroup() || !needAdmin()) return
        const store = cmd === 'setwelcome' ? settings.groupWelcome : settings.groupRules
        if (!q) return reply(cmd === 'setwelcome' ? 'Use: /setwelcome Welcome {name} to {group}!\nSend /setwelcome reset to go back to the default.' : 'Use: /setrules <rules>\nSend /setrules reset to clear them.')
        if (q.toLowerCase() === 'reset') delete store[chatId]
        else store[chatId] = q.slice(0, cmd === 'setwelcome' ? 1000 : 2000)
        save()
        return reply(cmd === 'setwelcome' ? `✅ Welcome message saved.\n\nPreview:\n${welcomeFor(chat, from)}` : '✅ Rules saved. Members can read them with /rules')
      }

      case 'rules': {
        const r = settings.groupRules[chatId] || settings.rulesText
        return reply(r ? `📜 Rules\n\n${r}` : 'No rules have been set yet.')
      }

      // ================= OWNER =================
      case 'broadcast': {
        if (!isOwner || isGroup) return reply('⛔ Only the bot owner can do this, in a private chat.')
        if (!q) return reply('Use: /broadcast <message>')
        const b = session.broadcast(q, 'all')
        if (!b) return reply('⏳ A broadcast is already running.')
        return reply(`📣 Sending to ${b.total} chats...`)
      }

      case 'stats': {
        if (!isOwner) return reply('⛔ Only the bot owner can do this.')
        const st = session.stats()
        return reply(`📊 Stats\n\n👤 Users: ${st.users}\n👥 Groups: ${st.groups}\n⌨️ Commands run: ${st.commands}\n📥 Downloads: ${st.downloads}\n⏱ Uptime: ${session.uptime()}`)
      }

      // ================= STICKERS =================
      case 'sticker':
      case 's': {
        if (!sharp) return reply('⚠️ Image tools are not installed on the server.')
        const buf = await getImage()
        if (!buf) return reply('🖼️ Reply to a photo with /sticker')
        const webp = await sharp(buf).resize(512, 512, { fit: 'contain', background: { r: 0, g: 0, b: 0, alpha: 0 } }).webp().toBuffer()
        return upload(token, 'sendSticker', { chat_id: chatId }, 'sticker', webp, 'sticker.webp', 'image/webp')
      }

      case 'toimg': {
        if (!sharp) return reply('⚠️ Image tools are not installed on the server.')
        const st = msg.reply_to_message?.sticker || lastSticker.get(chatId)
        if (!st) return reply('Send a sticker, then reply to it with /toimg')
        if (st.is_animated || st.is_video) return reply('❌ Animated stickers are not supported yet.')
        const png = await sharp(await fileBuffer(st.file_id)).png().toBuffer()
        return upload(token, 'sendPhoto', { chat_id: chatId }, 'photo', png, 'sticker.png', 'image/png')
      }

      case 'getpp': {
        const who = target || from
        const photos = await api('getUserProfilePhotos', { user_id: who.id, limit: 1 }).catch(() => null)
        const p = photos?.photos?.[0]
        if (!p) return reply(`❌ ${nameOf(who)} has no profile photo I can see.`)
        return api('sendPhoto', { chat_id: chatId, photo: p[p.length - 1].file_id, caption: `📸 ${nameOf(who)}`, ...replyTo })
      }

      // ================= PHOTO TOOLS =================
      case 'removebg':
      case 'rmbg': {
        if (!canCut()) return reply('⚠️ Background removal is not ready on this server yet.')
        const buf = await getImage()
        if (!buf) return reply('🖼️ Reply to a photo with /removebg')
        try {
          return await upload(token, 'sendDocument', { chat_id: chatId, caption: '✅ Background removed' }, 'document', await cutout(buf), 'removebg.png', 'image/png')
        } catch (e) {
          console.log(`[removebg] ${e.message}`)
          return reply(e.message === 'busy' ? '⏳ Many photos are being made right now. Try again in a minute.' : /nothing found/.test(e.message) ? '❌ I could not find a person or thing in this photo.' : '❌ That did not work right now. Try again in a minute.')
        }
      }

      case 'enhance':
      case 'hd':
      case 'blur':
      case 'grey':
      case 'gray':
      case 'invert': {
        if (!sharp) return reply('⚠️ Image tools are not installed on the server.')
        const buf = await getImage()
        if (!buf) return reply(`🖼️ Reply to a photo with /${cmd}`)
        let img = sharp(buf)
        if (cmd === 'enhance' || cmd === 'hd') {
          api('sendChatAction', { chat_id: chatId, action: 'upload_photo' }).catch(() => {})
          const clear = await enhance(buf).catch((e) => { console.log(`[enhance] ${e.message}`); return e.message === 'busy' ? 'busy' : null })
          if (clear === 'busy') return reply('⏳ Many photos are being made right now. Try again in a minute.')
          if (clear) return upload(token, 'sendPhoto', { chat_id: chatId, caption: `✅ ${cmd}` }, 'photo', clear, 'photo.jpg', 'image/jpeg')
          const { width = 1000 } = await sharp(buf).metadata()
          img = img.resize({ width: Math.min(width * 2, 4096), kernel: 'lanczos3' }).sharpen({ sigma: 1.2 }).modulate({ saturation: 1.1 })
        } else if (cmd === 'blur') img = img.blur(10)
        else if (cmd === 'invert') img = img.negate({ alpha: false })
        else img = img.grayscale()
        const out = await img.jpeg({ quality: 95 }).toBuffer()
        return upload(token, 'sendPhoto', { chat_id: chatId, caption: `✅ ${cmd}` }, 'photo', out, 'photo.jpg', 'image/jpeg')
      }

      // ================= TOOLS =================
      case 'ttslang': {
        const l = (args[0] || '').toLowerCase()
        if (!l) return reply(`🗣️ TTS language: ${TTS_LANGS[settings.ttsLang] || 'English'} (${settings.ttsLang || 'en'})\n\n${ttsLangList('/')}`)
        if (!TTS_LANGS[l]) return reply(`❌ Unknown language.\n\n${ttsLangList('/')}`)
        settings.ttsLang = l
        save()
        return reply(`✅ TTS language: ${TTS_LANGS[l]}`)
      }

      case 'tts': {
        let { lang, text: t } = parseTts(args, settings.ttsLang)
        if (!t) {
          t = msg.reply_to_message?.text || ''
          if (t) lang = parseTts(t.split(/\s+/), settings.ttsLang).lang
        }
        if (!t) return reply(`Use: /tts hello\n/tts si ආයුබෝවන්\n\nDefault language: ${TTS_LANGS[settings.ttsLang] || 'English'} (change: /ttslang si)`)
        if (t.length > 1000) return reply('❌ Keep it under 1000 characters.')
        try {
          const mp3 = await speak(t, lang, getBuffer)
          const ogg = await toVoice(mp3)
          if (ogg) return upload(token, 'sendVoice', { chat_id: chatId }, 'voice', ogg, 'voice.ogg', 'audio/ogg')
          return upload(token, 'sendAudio', { chat_id: chatId, title: 'Voice' }, 'audio', mp3, 'voice.mp3', 'audio/mpeg')
        } catch { return reply('❌ Text to voice failed. Check the language code.') }
      }

      case 'tr':
      case 'translate': {
        const lang = args[0] || 'en'
        const t = args.slice(1).join(' ') || msg.reply_to_message?.text || ''
        if (!t) return reply('Use: /tr en Bonjour\nOr reply to a message with /tr en')
        try {
          const d = await translate(t, lang)
          return reply(`🌐 ${d.from} → ${lang}\n\n${d.text}`)
        } catch { return reply('❌ Translation failed.') }
      }

      case 'weather': {
        if (!q) return reply('Use: /weather Colombo')
        try {
          const geo = await getJSON(`https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(q)}&count=1`)
          const place = geo.results?.[0]
          if (!place) return reply('❌ City not found.')
          const w = await getJSON(`https://api.open-meteo.com/v1/forecast?latitude=${place.latitude}&longitude=${place.longitude}&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=1`)
          const c = w.current, d = w.daily
          return reply(
`🌍 ${place.name}, ${place.country}

${WEATHER_CODES[c.weather_code] || '🌡️'}
🌡️ ${c.temperature_2m}°C (feels ${c.apparent_temperature}°C)
📈 High/low: ${d.temperature_2m_max[0]}° / ${d.temperature_2m_min[0]}°
💧 Humidity: ${c.relative_humidity_2m}%
🌬️ Wind: ${c.wind_speed_10m} km/h
☔ Rain chance: ${d.precipitation_probability_max[0] ?? '-'}%`)
        } catch { return reply('❌ Couldn\'t get the weather.') }
      }

      case 'qr':
        if (!q) return reply('Use: /qr <text or link>')
        return api('sendPhoto', { chat_id: chatId, photo: `https://api.qrserver.com/v1/create-qr-code/?size=600x600&margin=10&data=${encodeURIComponent(q)}`, caption: '✅ QR code', ...replyTo })

      // ================= GAMES =================
      case 'ttt':
      case 'tictactoe': {
        const b = Array(9).fill(null)
        const opp = target && target.id !== from.id && !target.is_bot ? target : null
        const sent = await send(`🎮 Tic-tac-toe\n❌ ${nameOf(from)}  vs  ⭕ ${opp ? nameOf(opp) : 'anyone (tap to join)'}\n\n👉 ${nameOf(from)} (❌) to play`, { reply_markup: board(b) })
        tttGames.set(`${chatId}:${sent.message_id}`, { b, players: [from, opp], turn: 0 })
        return
      }

      case 'quiz': {
        const item = quizItem('en')
        return api('sendPoll', {
          chat_id: chatId, question: item.q, type: 'quiz', is_anonymous: false, open_period: 30,
          options: item.o.map((text) => ({ text })), correct_option_id: 'ABCD'.indexOf(item.a)
        })
      }

      case 'truth': return reply(`🤔 TRUTH\n\n${truth('en')}`)
      case 'dare': return reply(`😈 DARE\n\n${dare('en')}`)

      // ================= GROUP =================
      case 'antilink': return groupToggle('antilink', '🔗 Antilink')
      case 'antispam': return groupToggle('antispam', '🚫 Antispam')
      case 'antibadword': return groupToggle('antibadword', '🤬 Antibadword')
      case 'badword':
      case 'badwords': {
        if (!needGroup() || !needAdmin()) return
        const r = badWordCommand(args, settings.badWords?.[chatId], '/')
        settings.badWords = { ...settings.badWords, [chatId]: r.own }
        save()
        return reply(r.text)
      }

      case 'warn': {
        if (!needGroup() || !needAdmin()) return
        if (!target) return reply('Reply to someone\'s message with /warn [reason]')
        return addWarn(target, q || 'Admin warning')
      }

      case 'unwarn':
      case 'resetwarn': {
        if (!needGroup() || !needAdmin()) return
        if (!target) return reply(`Reply to someone's message with /${cmd}`)
        const g = (settings.warns[chatId] ||= {})
        if (cmd === 'resetwarn' || (g[target.id] || 0) <= 1) delete g[target.id]
        else g[target.id] -= 1
        save()
        return reply(`✅ ${nameOf(target)} warns: ${g[target.id] || 0}/${config.MAX_WARNS}`)
      }

      case 'warns': {
        if (!needGroup()) return
        const who = target || from
        return reply(`⚠️ ${nameOf(who)} warns: ${settings.warns[chatId]?.[who.id] || 0}/${config.MAX_WARNS}`)
      }

      case 'kick':
      case 'ban':
      case 'unban': {
        if (!needGroup() || !needAdmin() || !needBotAdmin()) return
        if (!target) return reply(`Reply to someone's message with /${cmd}`)
        if (cmd === 'kick') await kickUser(target.id)
        else if (cmd === 'ban') await api('banChatMember', { chat_id: chatId, user_id: target.id })
        else await api('unbanChatMember', { chat_id: chatId, user_id: target.id, only_if_banned: true })
        return reply(`✅ ${cmd === 'kick' ? 'Removed' : cmd === 'ban' ? 'Banned' : 'Unbanned'} ${nameOf(target)}`)
      }

      case 'promote':
      case 'demote': {
        if (!needGroup() || !needAdmin() || !needBotAdmin()) return
        if (!target) return reply(`Reply to someone's message with /${cmd}`)
        const on = cmd === 'promote'
        await api('promoteChatMember', {
          chat_id: chatId, user_id: target.id,
          can_delete_messages: on, can_restrict_members: on, can_pin_messages: on, can_invite_users: on, can_manage_chat: on
        })
        adminCache.delete(`${chatId}:${target.id}`)
        return reply(`✅ ${on ? 'Promoted' : 'Demoted'} ${nameOf(target)}`)
      }

      case 'mute':
      case 'unmute': {
        if (!needGroup() || !needAdmin() || !needBotAdmin()) return
        const open = cmd === 'unmute'
        await api('setChatPermissions', {
          chat_id: chatId,
          permissions: {
            can_send_messages: open, can_send_audios: open, can_send_documents: open, can_send_photos: open,
            can_send_videos: open, can_send_video_notes: open, can_send_voice_notes: open, can_send_polls: open,
            can_send_other_messages: open, can_add_web_page_previews: open
          }
        })
        return reply(open ? '🔊 Everyone can send messages again.' : '🔇 Only admins can send messages now.')
      }

      case 'pin':
      case 'unpin': {
        if (!needGroup() || !needAdmin() || !needBotAdmin()) return
        const r = msg.reply_to_message
        if (cmd === 'pin') {
          if (!r) return reply('Reply to a message with /pin')
          await api('pinChatMessage', { chat_id: chatId, message_id: r.message_id })
          return reply('📌 Pinned')
        }
        await api('unpinChatMessage', { chat_id: chatId, ...(r ? { message_id: r.message_id } : {}) })
        return reply('📌 Unpinned')
      }

      case 'link': {
        if (!needGroup() || !needBotAdmin()) return
        return reply(`🔗 ${await api('exportChatInviteLink', { chat_id: chatId })}`)
      }

      case 'ginfo': {
        if (!needGroup()) return
        const info = await api('getChat', { chat_id: chatId })
        const count = await api('getChatMemberCount', { chat_id: chatId }).catch(() => '-')
        return reply(`👥 ${info.title}\n🆔 ${chatId}\n👤 Members: ${count}${info.username ? `\n🔗 @${info.username}` : ''}\n\n📝 ${info.description || 'No description'}`)
      }

      default:
        return extraCommand({ cmd, q, args, arg, reply, send, api, msg, chat, chatId, from, isGroup, isAdmin, botAdmin, isOwner, target, needGroup, needAdmin, needBotAdmin, nameOf, me, replyTo })
    }
  }

  loop()
  return session
}
