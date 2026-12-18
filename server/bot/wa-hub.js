// Category menu (reply with a number), photo editor flow, logo maker and extra commands.
// Hooked from bot.js:  hubPre() runs before the prefix check (menu / editor replies and photos),
// hubMenu() shows the menu, hubCommand() handles the new commands and returns true when it did.
// All the web commands use free APIs that need no key.
import { ffImage, ffRun } from './imgtool.js'
import { getSocial } from './social.js'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
const pick = (a) => a[Math.floor(Math.random() * a.length)]
const clip = (s, n) => (String(s || '').length > n ? String(s).slice(0, n - 1) + '…' : String(s || ''))
const strip = (h) => String(h || '').replace(/<[^>]+>/g, '').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim()

async function jget(url) {
  const r = await fetch(url, { signal: AbortSignal.timeout(15_000), headers: { 'user-agent': UA, accept: 'application/json' } })
  if (!r.ok) throw new Error('http ' + r.status)
  return r.json()
}
// image bytes from an API answer: https only, host must be on the command's own list, max 12 MB
async function getBuf(url, hosts) {
  const u = new URL(url)
  if (u.protocol !== 'https:' || !hosts.some((h) => u.hostname === h || u.hostname.endsWith('.' + h))) throw new Error('host not allowed')
  const r = await fetch(u, { signal: AbortSignal.timeout(20_000), headers: { 'user-agent': UA }, redirect: 'error' })
  if (!r.ok) throw new Error('http ' + r.status)
  const b = Buffer.from(await r.arrayBuffer())
  if (b.length > 12 * 1024 * 1024) throw new Error('too big')
  return b
}

// [style, label, bg, text color, glow color (or null), outline color, font style]
const LOGOS = {
  neon:    ['Neon glow',  '0x0a0a1f', '0x00f5ff', '0x00c8ff', '0xffffff', 'Sans:bold'],
  fire:    ['Fire',       '0x120500', '0xffb000', '0xff3c00', '0xff5a00', 'Sans:bold'],
  gold:    ['Gold',       '0x101010', '0xffd84a', '0xb8860b', '0x7a5200', 'Serif:bold'],
  pink:    ['Pink pop',   '0x1a0a1e', '0xff6ec7', '0xff1493', '0xffffff', 'Sans:bold'],
  matrix:  ['Matrix',     '0x000a00', '0x33ff33', '0x00aa00', '0x003300', 'Monospace:bold'],
  ice:     ['Ice',        '0x051224', '0xdff6ff', '0x4fc3f7', '0x0277bd', 'Sans:bold'],
  purple:  ['Royal purple', '0x0d0618', '0xd9b3ff', '0x9b4dff', '0x3b0a80', 'Serif:bold'],
  clean:   ['Clean white', '0xf5f5f5', '0x111111', null, '0xcccccc', 'Sans:bold']
}

// ===================== menu =====================
// Every item: c = command, d = what it does, k = what a tap does:
//   run  -> runs the command at once      arg -> asks the user to type something, then runs it
//   fx   -> asks for a photo, applies photo effect number fx (see FX below) and sends the result
const L = (c, d, k, o = {}) => ({ c, d, k, ...o })
const CATS = [
  ['download', '📥', 'DOWNLOAD', [
    L('dl', 'TikTok / Instagram / Facebook', 'arg', { ask: '🔗 Send the TikTok / Instagram / Facebook link.' }),
    L('vdl', 'X, Reddit, Pinterest, Vimeo, Twitch ...', 'arg', { ask: '🔗 Send the video link.' }),
    L('song', 'Song from YouTube Music', 'arg', { ask: '🎵 Type the song name.' }),
    L('video', 'YouTube video', 'arg', { ask: '🎬 Type the video name or send the link.' }),
    L('yts', 'Search YouTube', 'arg', { ask: '🔎 Type what to search.' }),
    L('thumb', 'YouTube thumbnail', 'arg', { ask: '🔗 Send the YouTube link.' }),
    L('short', 'Shorten a link', 'arg', { ask: '🔗 Send the long link.' })]],
  ['editor', '🖌️', 'EDITOR', [
    L('enhance', 'HD / make it sharper', 'fx', { fx: 1 }),
    L('sharpen', 'Extra sharp', 'fx', { fx: 2 }),
    L('blur', 'Blur', 'fx', { fx: 3 }),
    L('bw', 'Black and white', 'fx', { fx: 4 }),
    L('sepia', 'Sepia', 'fx', { fx: 5 }),
    L('invert', 'Invert colors', 'fx', { fx: 6 }),
    L('vintage', 'Vintage look', 'fx', { fx: 7 }),
    L('vivid', 'Vivid colors', 'fx', { fx: 8 }),
    L('sketch', 'Pencil sketch', 'fx', { fx: 15 })]],
  ['logo', '🎨', 'LOGO', Object.entries(LOGOS).map(([k, lg]) => L('logo', lg[0], 'arg', { pre: [k], title: `logo ${k}`, ask: `✍️ Type the text for the *${lg[0]}* logo.` }))],
  ['main', '🎯', 'MAIN', [
    L('alive', 'Is the bot running', 'run'), L('ping', 'Speed', 'run'), L('founder', 'Who made the bot', 'run'),
    L('owner', 'Owner number', 'run'), L('language', 'Change language', 'run'), L('menu', 'More commands (old list)', 'run', { pre: ['more'], title: 'menu more' })]],
  ['media', '🧿', 'MEDIA', [
    L('meme', 'Random meme', 'run'), L('cat', 'Cat photo', 'run'), L('dog', 'Dog photo', 'run'), L('fox', 'Fox photo', 'run'),
    L('pokemon', 'Pokémon card', 'arg', { ask: '⚡ Type the Pokémon name or number.' }),
    L('fancy', 'Fancy letter styles', 'arg', { ask: '✍️ Type the text.' }),
    L('tts', 'Text to voice', 'arg', { ask: '🎤 Type: language code + text.\nExample: en Hello there' }),
    L('advice', 'A piece of advice', 'run')]],
  ['movie', '🎥', 'MOVIE', [
    L('movie', 'Movie info + poster', 'arg', { ask: '🎬 Type the movie name.' }),
    L('tv', 'TV series info', 'arg', { ask: '📺 Type the series name.' }),
    L('anime', 'Anime info', 'arg', { ask: '🎌 Type the anime name.' }),
    L('trailer', 'Trailer link', 'arg', { ask: '🎞️ Type the movie or series name.' })]],
  ['tools', '🛠️', 'TOOLS', [
    L('wiki', 'Wikipedia summary', 'arg', { ask: '📖 Type the topic.' }),
    L('define', 'Dictionary', 'arg', { ask: '📚 Type the word.' }),
    L('currency', 'Currency converter', 'arg', { ask: '💱 Type like: 100 usd lkr' }),
    L('crypto', 'Crypto price', 'arg', { ask: '🪙 Type the coin, e.g. btc' }),
    L('country', 'Country info + flag', 'arg', { ask: '🌍 Type the country name.' }),
    L('ipinfo', 'Where an IP is', 'arg', { ask: '🌐 Type the IP or domain.' }),
    L('ss', 'Website screenshot', 'arg', { ask: '🖥️ Send the website link.' }),
    L('github', 'GitHub profile', 'arg', { ask: '💻 Type the GitHub username.' }),
    L('qr', 'Make a QR code', 'arg', { ask: '🔳 Type the text or link.' })]],
  ['utility', '🧰', 'UTILITY', [
    L('bmi', 'Body mass index', 'arg', { ask: '⚖️ Type: kg cm\nExample: 70 175' }),
    L('age', 'Age calculator', 'arg', { ask: '🎂 Type your birthday like 2000-05-14' }),
    L('calc', 'Calculator', 'arg', { ask: '🧮 Type the sum, e.g. 5*(3+2)' }),
    L('weather', 'Weather now', 'arg', { ask: '🌦️ Type the city.' }),
    L('time', 'Time in a place', 'arg', { ask: '🕐 Type like: Asia/Colombo' }),
    L('morse', 'Text to Morse', 'arg', { ask: '✍️ Type the text.' }),
    L('pass', 'Make a password', 'run'), L('uuid', 'Make an ID', 'run')]],
  ['fun', '🎮', 'FUN', [
    L('dice', 'Roll a dice', 'run'), L('coin', 'Flip a coin', 'run'), L('slot', 'Slot machine', 'run'),
    L('joke', 'Random joke', 'run'), L('quote', 'Random quote', 'run'), L('fact', 'Random fact', 'run'),
    L('truth', 'Truth question', 'run'), L('dare', 'Dare', 'run'),
    L('8ball', 'Ask the magic ball', 'arg', { ask: '🎱 Type your question.' })]],
  ['group', '👥', 'GROUP', [
    L('tagall', 'Mention everyone', 'run'), L('admins', 'List the admins', 'run'), L('rules', 'Group rules', 'run'),
    L('link', 'Group link', 'run'), L('ginfo', 'Group info', 'run'),
    L('antilink', 'Block group links (admins)', 'arg', { ask: 'Type on or off', title: 'antilink on/off' }),
    L('welcome', 'Welcome message (admins)', 'arg', { ask: 'Type on or off', title: 'welcome on/off' }),
    L('antispam', 'Anti-spam (admins)', 'arg', { ask: 'Type on or off', title: 'antispam on/off' })]]
]

const state = new Map()   // chat|sender -> { t, id?, fx?, buf?, cmd?, pre?, exp }
const keyOf = (from, sender) => `${from}|${String(sender).split('@')[0].split(':')[0]}`
const setState = (k, v) => { state.set(k, { ...v, exp: Date.now() + 5 * 60_000 }); if (state.size > 500) for (const [kk, s] of state) if (s.exp < Date.now()) state.delete(kk) }
const getState = (k) => { const s = state.get(k); if (s && s.exp < Date.now()) { state.delete(k); return null } return s || null }

// ids of messages this module sent, so the bot never mistakes its own text for the user's answer
const mine = new Set()
const note = (sent) => { const id = sent?.key?.id; if (id) { mine.add(id); if (mine.size > 400) mine.delete(mine.values().next().value) } return sent }

// the category a command was tapped from: after the command is done the same list comes back, so the menu is never a dead end
const lastCat = new Map()
export async function hubReshow(c) {
  const k = keyOf(c.from, c.sender)
  const x = lastCat.get(k)
  lastCat.delete(k)
  if (!x || x.exp < Date.now()) return
  const cat = CATS.find((y) => y[0] === x.cat)
  if (cat) await showCategory(c, cat).catch(() => {})
}

const BUTTONS_ON = process.env.HUB_BUTTONS !== '0'
const item = (cat, i) => cat[3][i]

const catText = (cat, p) => `${cat[1]} *${cat[2]}*\n\n` + cat[3].map((x, i) => `*${i + 1}* ${p}${x.title || x.c} - ${x.d}`).join('\n') + `\n*0* ⬅️ Back to menu\n\n_Reply with a number (0 or "back" for the menu), or use the command._`

// Tap list (single_select). Falls back to a numbered text message if the list cannot be sent.
async function sendList(c, { image, body, footer, button, sections, textFallback, st }) {
  const jid = c.from
  if (BUTTONS_ON) {
    try {
      const sent = note(await c.sock.sendMessage(jid, { interactive: {
        ...(image ? { header: { image, title: '' } } : {}),
        body, footer,
        nativeFlow: { buttons: [{ type: 'single_select', title: button, sections }] }
      } }))
      return sent
    } catch (e) { console.log('[hub] buttons failed, sending text: ' + (e?.message || e)) }
  }
  const sent = note(await c.sock.sendMessage(jid, { text: textFallback }))
  if (st) setState(keyOf(c.from, c.sender), { ...st, id: sent?.key?.id })
  return sent
}

const welcomeImg = () => { try { return fs.readFileSync(new URL('./welcome.jpg', import.meta.url)) } catch { return null } }

// ---- tap buttons like the Zanta-mini menu: one "↩ NAME" button per category / command ----
// Raw native-flow quick_reply buttons (the kind that also show on a normal, non-business number).
// If WhatsApp refuses them, the old list menu is tried, then the numbered text message.
let _bw = null
const baileys = async () => (_bw ||= await import('@whiskeysockets/baileys'))

async function sendQuick(c, { image, body, footer, buttons }) {
  const { generateWAMessageFromContent, proto, prepareWAMessageMedia } = await baileys()
  let header = { title: '', hasMediaAttachment: false }
  if (image && prepareWAMessageMedia) {
    try {
      const m = await prepareWAMessageMedia({ image }, { upload: c.sock.waUploadToServer })
      header = { title: '', hasMediaAttachment: true, imageMessage: m.imageMessage }
    } catch {}
  }
  const msg = generateWAMessageFromContent(c.from, {
    viewOnceMessage: { message: {
      messageContextInfo: { deviceListMetadata: {}, deviceListMetadataVersion: 2 },
      interactiveMessage: proto.Message.InteractiveMessage.create({
        body: { text: body }, footer: { text: footer }, header,
        nativeFlowMessage: { buttons: buttons.map((b) => ({ name: 'quick_reply', buttonParamsJson: JSON.stringify({ display_text: b.text, id: b.id }) })) }
      })
    } }
  }, { userJid: c.sock.user?.id })
  const additionalNodes = [{ tag: 'biz', attrs: {}, content: [{ tag: 'interactive', attrs: { type: 'native_flow', v: '1' }, content: [{ tag: 'native_flow', attrs: { v: '9', name: 'mixed' } }] }] }]
  if (!String(c.from).endsWith('@g.us')) additionalNodes.push({ tag: 'bot', attrs: { biz_bot: '1' } })
  await c.sock.relayMessage(c.from, msg.message, { messageId: msg.key.id, additionalNodes })
  return note(msg)
}

// quick buttons -> (old) tap list -> numbered text
async function sendMenuMsg(c, o) {
  if (BUTTONS_ON && process.env.HUB_QUICK !== '0') {
    try { return await sendQuick(c, o) } catch (e) { console.log('[hub] quick buttons failed: ' + (e?.message || e)) }
  }
  return sendList(c, o.list)
}

const PAGE = 7

export async function hubMenu(c) {
  const { botName, uptime, p, m } = c
  const ts = Number(m?.messageTimestamp) || 0
  const lat = ts ? Math.min(Math.max(1, Date.now() - ts * 1000), 9999) | 0 : 0
  const head =
`╭───「 *${botName}* 」
│ ◦ 🚀 Latency : ${lat ? lat + 'ms' : '-'}
│ ◦ 💻 Platform : ${os.platform() === 'linux' ? 'Linux' : os.platform()}
│ ◦ ⏱️ Uptime : ${uptime()}
│ ◦ 🔤 Prefix : ${p}
╰───➤

🔽 *SELECT CATEGORY BELOW*`
  const rows = CATS.map((cat) => ({ id: `hub|cat|${cat[0]}`, title: `${cat[1]} ${cat[2]}`, description: `${cat[3].length} commands` }))
  return sendMenuMsg(c, {
    image: welcomeImg(), body: head, footer: `© ${botName}`,
    buttons: CATS.map((cat) => ({ id: `hub|cat|${cat[0]}|0`, text: `${cat[1]} ${cat[2]}` })),
    list: {
      image: welcomeImg(), body: head, footer: `© ${botName}`, button: '📂 Select Category',
      sections: [{ title: 'Categories', rows }],
      textFallback: `${head}\n_Reply to this message with a number:_\n\n${CATS.map((cat, i) => `*${i + 1}* ${cat[1]} ${cat[2]}`).join('\n')}\n\n© ${botName}`,
      st: { t: 'menu' }
    }
  })
}

async function showCategory(c, cat, page = 0) {
  const pages = Math.max(1, Math.ceil(cat[3].length / PAGE))
  page = Math.min(Math.max(0, page | 0), pages - 1)
  const from = page * PAGE
  const slice = cat[3].slice(from, from + PAGE)
  const lines = slice.map((x) => `• *${c.p}${x.title || x.c}* - ${x.d}`).join('\n')
  const body = `${cat[1]} *${cat[2]}*${pages > 1 ? `  (${page + 1}/${pages})` : ''}\n\n${lines}\n\n_Tap a button below._`
  const buttons = slice.map((x, i) => ({ id: `hub|do|${cat[0]}|${from + i}`, text: `${c.p}${x.title || x.c}`.slice(0, 24) }))
  if (page > 0) buttons.push({ id: `hub|cat|${cat[0]}|${page - 1}`, text: '⬅️ Previous' })
  if (page < pages - 1) buttons.push({ id: `hub|cat|${cat[0]}|${page + 1}`, text: '➡️ Next' })
  buttons.push({ id: 'hub|menu', text: '🔙 Back to menu' })
  const rows = cat[3].map((x, i) => ({ id: `hub|do|${cat[0]}|${i}`, title: `${c.p}${x.title || x.c}`.slice(0, 24), description: x.d.slice(0, 72) }))
  rows.push({ id: 'hub|menu', title: '⬅️ Back to menu', description: 'All categories' })
  return sendMenuMsg(c, {
    body, footer: `© ${c.botName}`, buttons,
    list: {
      body: `${cat[1]} *${cat[2]}*\n\nTap a command below.`, footer: `© ${c.botName}`, button: `${cat[1]} Select`,
      sections: [{ title: cat[2], rows }],
      textFallback: catText(cat, c.p), st: { t: 'cat', key: cat[0] }
    }
  })
}

/** OFF by default: the menu is no longer sent to your own chat when the bot connects (it was repeating every ~6 hours).
 *  Set HUB_AUTOMENU=1 on the server to bring it back. The menu still works with .menu. */
export async function hubAutoMenu(sock, selfJid, o, force = false) {
  if (process.env.HUB_AUTOMENU !== '1') return
  const last = o.settings.hubMenuAt || 0
  if (!force && Date.now() - last < 6 * 3600_000) return
  const send = () => hubMenu({ sock, from: selfJid, sender: selfJid, m: null, botName: o.botName, uptime: o.uptime, p: o.p })
  try { await send() } catch {
    await new Promise((r) => setTimeout(r, 6000))
    await send()
  }
  o.settings.hubMenuAt = Date.now(); o.save()   // only after it was really sent
}

// ===================== photo editor =====================
const FX = [
  ['✨ HD / Enhance', "scale='min(iw*2,3000)':-2:flags=lanczos,unsharp=5:5:1.0:5:5:0.0,eq=saturation=1.1", 'png'],
  ['🔍 Sharpen', 'unsharp=7:7:1.6:7:7:0.0'],
  ['🌫️ Blur', 'gblur=sigma=12'],
  ['⚫ Black & white', 'hue=s=0'],
  ['🟤 Sepia', 'colorchannelmixer=.393:.769:.189:0:.349:.686:.168:0:.272:.534:.131'],
  ['🔄 Invert colors', 'negate'],
  ['📼 Vintage', 'curves=vintage'],
  ['🌈 Vivid colors', 'eq=saturation=1.7:contrast=1.1'],
  ['☀️ Brighten', 'eq=brightness=0.12:gamma=1.15'],
  ['🌙 Dark & moody', 'eq=brightness=-0.1:contrast=1.25:saturation=0.9'],
  ['↔️ Mirror', 'hflip'],
  ['↕️ Flip upside down', 'vflip'],
  ['↻ Rotate 90°', 'transpose=1'],
  ['🧩 Pixelate', "scale='max(16,iw/28)':-2:flags=neighbor,scale='iw*28':-2:flags=neighbor"],
  ['✏️ Pencil sketch', 'edgedetect=low=0.08:high=0.25,negate']
]
const editorList = (p) => `🖌️ *PHOTO EDITOR*\n\n${FX.map((f, i) => `*${i + 1}* ${f[0]}`).join('\n')}\n*0* ⬅️ Cancel\n\n_Reply with the number of the effect (0 or "back" to cancel)._`

async function applyFx(c, buf, n) {
  const [name, vf, fmt] = FX[n - 1]
  // the result always comes back in the same chat where the effect was picked
  const target = c.from
  await c.react('⏳')
  try {
    const out = await ffImage(buf, vf, fmt || 'jpg')
    note(await c.sock.sendMessage(target, { image: out, caption: `✅ ${name}` }, target === c.from ? { quoted: c.m } : {}))
    if (fmt === 'png') note(await c.sock.sendMessage(target, { document: out, mimetype: 'image/png', fileName: 'edited-hd.png' }))
    await c.react('✅')
    await hubReshow(c)
  } catch (e) {
    console.log('[editor] ' + (e?.message || e))
    await c.react('❌')
    note(await c.reply('❌ Could not edit that photo. Try another one.'))
  }
}

// ===================== logo maker =====================
const logoList = (p) => `🎨 *LOGO STYLES*\n\n${Object.entries(LOGOS).map(([k, v]) => `◦ *${k}* - ${v[0]}`).join('\n')}\n\nUse: *${p}logo <style> <text>*\nExample: ${p}logo neon ZANEBOT`

async function makeLogo(style, text) {
  const [, bg, fg, glow, edge, font] = LOGOS[style]
  const clean = text.replace(/[^\p{L}\p{N} .,!&@#_-]/gu, '').slice(0, 24) || 'LOGO'
  const tf = path.join(os.tmpdir(), `logo-${Date.now()}-${Math.random().toString(36).slice(2)}.txt`)
  fs.writeFileSync(tf, clean)
  try {
    const size = clean.length > 14 ? 92 : clean.length > 9 ? 120 : 150
    const dt = (col, extra = '') => `drawtext=textfile='${tf}':font='${font}':fontsize=${size}:fontcolor=${col}:x=(w-tw)/2:y=(h-th)/2${extra}`
    const base = `color=c=${bg}:s=1024x512:d=1,format=rgba`
    const main = `${dt(fg, `:borderw=4:bordercolor=${edge}:shadowx=6:shadowy=6:shadowcolor=black@0.6`)}`
    // glow = the same text on black, blurred, screen-blended over the finished logo (black adds nothing)
    const fc = glow
      ? `color=c=black:s=1024x512:d=1,format=gbrp,${dt(glow, ':borderw=10:bordercolor=' + glow)},gblur=sigma=22,format=gbrp[g];${base},${main},format=gbrp[t];[t][g]blend=all_mode=screen,format=yuvj420p`
      : `${base},${main},format=yuvj420p`
    return await ffRun(['-filter_complex', fc, '-frames:v', '1', '-c:v', 'mjpeg', '-q:v', '2', '-f', 'image2pipe', 'pipe:1'], Buffer.alloc(0))
  } finally { fs.rmSync(tf, { force: true }) }
}

// ===================== fancy text =====================
const FANCY = {
  bold: [0x1d400, 0x1d41a], italic: [0x1d468, 0x1d482], script: [0x1d4d0, 0x1d4ea], mono: [0x1d670, 0x1d68a], fraktur: [0x1d56c, 0x1d586], circle: [0x24b6, 0x24d0]
}
const fancy = (t, [up, lo]) => [...t].map((ch) => {
  const k = ch.charCodeAt(0)
  if (k >= 65 && k <= 90) return String.fromCodePoint(up + k - 65)
  if (k >= 97 && k <= 122) return String.fromCodePoint(lo + k - 97)
  return ch
}).join('')

// ===================== helpers for the web commands =====================
const VIDEO_RE = /https?:\/\/(?:[a-z0-9-]+\.)*(?:twitter\.com|x\.com|reddit\.com|redd\.it|pinterest\.[a-z.]{2,6}|pin\.it|vimeo\.com|dailymotion\.com|dai\.ly|twitch\.tv|snapchat\.com|threads\.(?:net|com)|streamable\.com|tiktok\.com|instagram\.com|facebook\.com|fb\.watch)\/[^\s]*/i
const needArg = (c, what) => c.reply(`Use: ${c.p}${c.cmd} ${what}`)
const ytId = (s) => String(s).match(/(?:youtu\.be\/|v=|shorts\/|embed\/)([\w-]{11})/)?.[1]

const SIMPLE = {
  async meme(c) {
    for (let i = 0; i < 4; i++) {
      const j = await jget('https://meme-api.com/gimme')
      if (j.nsfw || j.spoiler || !j.url) continue
      const buf = await getBuf(j.url, ['redd.it', 'imgur.com', 'redditmedia.com'])
      return c.sock.sendMessage(c.from, { image: buf, caption: clip(j.title, 200) }, { quoted: c.m })
    }
    throw new Error('no meme')
  },
  async cat(c) { const j = await jget('https://api.thecatapi.com/v1/images/search'); return c.sock.sendMessage(c.from, { image: await getBuf(j[0].url, ['thecatapi.com']), caption: '🐱' }, { quoted: c.m }) },
  async dog(c) { const j = await jget('https://dog.ceo/api/breeds/image/random'); return c.sock.sendMessage(c.from, { image: await getBuf(j.message, ['dog.ceo']), caption: '🐶' }, { quoted: c.m }) },
  async fox(c) { const j = await jget('https://randomfox.ca/floof/'); return c.sock.sendMessage(c.from, { image: await getBuf(j.image, ['randomfox.ca']), caption: '🦊' }, { quoted: c.m }) },
  async advice(c) { const j = await jget('https://api.adviceslip.com/advice'); return c.reply(`💡 ${j.slip.advice}`) },
  async wiki(c) {
    if (!c.q) return needArg(c, '<topic>')
    const s = await jget(`https://en.wikipedia.org/w/api.php?action=opensearch&limit=1&format=json&search=${encodeURIComponent(c.q)}`)
    const title = s[1]?.[0]
    if (!title) return c.reply('❌ Nothing found.')
    const j = await jget(`https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(title.replace(/ /g, '_'))}`)
    const text = `📖 *${j.title}*\n\n${clip(j.extract, 900)}\n\n🔗 ${j.content_urls?.desktop?.page || ''}`
    if (j.thumbnail?.source) { try { return c.sock.sendMessage(c.from, { image: await getBuf(j.thumbnail.source, ['wikimedia.org']), caption: text }, { quoted: c.m }) } catch {} }
    return c.reply(text)
  },
  async define(c) {
    if (!c.arg) return needArg(c, '<word>')
    const j = await jget(`https://api.dictionaryapi.dev/v2/entries/en/${encodeURIComponent(c.arg)}`)
    const e = j[0]
    const lines = e.meanings.slice(0, 3).map((mm) => `_${mm.partOfSpeech}_: ${mm.definitions[0].definition}${mm.definitions[0].example ? `\n   e.g. ${mm.definitions[0].example}` : ''}`)
    return c.reply(`📚 *${e.word}* ${e.phonetic || ''}\n\n${lines.join('\n\n')}`)
  },
  async currency(c) {
    const m = c.q.match(/^([\d.,]+)\s*([a-z]{3})\s*(?:to|in)?\s*([a-z]{3})$/i)
    if (!m) return c.reply(`Use: ${c.p}currency 100 usd lkr`)
    const amt = parseFloat(m[1].replace(/,/g, '')), a = m[2].toUpperCase(), b = m[3].toUpperCase()
    const j = await jget(`https://open.er-api.com/v6/latest/${a}`)
    if (j.result !== 'success' || !j.rates[b]) return c.reply('❌ Unknown currency code.')
    return c.reply(`💱 ${amt.toLocaleString()} ${a} = *${(amt * j.rates[b]).toLocaleString(undefined, { maximumFractionDigits: 2 })} ${b}*\n_Rate ${j.rates[b]} (${(j.time_last_update_utc || '').slice(0, 16)})_`)
  },
  async crypto(c) {
    if (!c.arg) return needArg(c, 'btc')
    const s = await jget(`https://api.coingecko.com/api/v3/search?query=${encodeURIComponent(c.arg)}`)
    const coin = s.coins?.[0]
    if (!coin) return c.reply('❌ Coin not found.')
    const j = await jget(`https://api.coingecko.com/api/v3/simple/price?ids=${coin.id}&vs_currencies=usd,lkr&include_24hr_change=true`)
    const d = j[coin.id]
    const ch = d.usd_24h_change || 0
    return c.reply(`🪙 *${coin.name}* (${coin.symbol})\n\n💵 $${d.usd.toLocaleString()}\n🇱🇰 Rs ${Math.round(d.lkr).toLocaleString()}\n${ch >= 0 ? '📈' : '📉'} 24h: ${ch.toFixed(2)}%`)
  },
  async country(c) {
    if (!c.q) return needArg(c, '<name>')
    const j = await jget(`https://restcountries.com/v3.1/name/${encodeURIComponent(c.q)}?fields=name,capital,population,region,languages,currencies,flags,area`)
    const x = j[0]
    const text = `🌍 *${x.name.common}*\n\n🏛️ Capital: ${(x.capital || ['-']).join(', ')}\n🗺️ Region: ${x.region}\n👥 Population: ${x.population.toLocaleString()}\n📐 Area: ${x.area.toLocaleString()} km²\n🗣️ ${Object.values(x.languages || {}).join(', ')}\n💰 ${Object.values(x.currencies || {}).map((v) => `${v.name} (${v.symbol || ''})`).join(', ')}`
    try { return c.sock.sendMessage(c.from, { image: await getBuf(x.flags.png, ['flagcdn.com']), caption: text }, { quoted: c.m }) } catch { return c.reply(text) }
  },
  async ipinfo(c) {
    if (!/^[\w.:-]{1,80}$/.test(c.arg || '')) return needArg(c, '<ip or domain>')
    const j = await jget(`https://ipwho.is/${encodeURIComponent(c.arg)}`)
    if (!j.success) return c.reply('❌ ' + (j.message || 'Not found'))
    return c.reply(`🌐 *${j.ip}*\n\n📍 ${[j.city, j.region, j.country].filter(Boolean).join(', ')} ${j.flag?.emoji || ''}\n🏢 ${j.connection?.isp || '-'}\n🕐 ${j.timezone?.id || '-'}\n🗺️ ${j.latitude}, ${j.longitude}`)
  },
  async short(c) {
    const u = (c.q || '').trim()
    if (!/^https?:\/\/\S+$/i.test(u)) return needArg(c, '<url>')
    const r = await fetch(`https://is.gd/create.php?format=simple&url=${encodeURIComponent(u)}`, { signal: AbortSignal.timeout(15_000) })
    const t = (await r.text()).trim()
    return c.reply(t.startsWith('http') ? `🔗 ${t}` : '❌ ' + t)
  },
  async ss(c) {
    const u = (c.q || '').trim()
    if (!/^https?:\/\/\S+$/i.test(u)) return needArg(c, '<url>')
    const buf = await getBuf(`https://image.thum.io/get/width/1280/crop/900/${u}`, ['thum.io'])
    return c.sock.sendMessage(c.from, { image: buf, caption: `🖥️ ${clip(u, 120)}` }, { quoted: c.m })
  },
  async github(c) {
    if (!/^[\w-]{1,39}$/.test(c.arg || '')) return needArg(c, '<username>')
    const j = await jget(`https://api.github.com/users/${c.arg}`)
    const text = `💻 *${j.name || j.login}* (@${j.login})\n\n${j.bio || ''}\n\n📦 Repos: ${j.public_repos}\n👥 Followers: ${j.followers}  ·  Following: ${j.following}\n📍 ${j.location || '-'}\n🔗 ${j.html_url}`
    try { return c.sock.sendMessage(c.from, { image: await getBuf(j.avatar_url, ['githubusercontent.com']), caption: text }, { quoted: c.m }) } catch { return c.reply(text) }
  },
  async bmi(c) {
    const [w, h] = c.args.map(Number)
    if (!(w > 0 && h > 0)) return c.reply(`Use: ${c.p}bmi <kg> <cm>\nExample: ${c.p}bmi 70 175`)
    const v = w / ((h / 100) ** 2)
    const cat = v < 18.5 ? 'Underweight' : v < 25 ? 'Normal' : v < 30 ? 'Overweight' : 'Obese'
    return c.reply(`⚖️ BMI: *${v.toFixed(1)}* (${cat})`)
  },
  async age(c) {
    const d = new Date(c.arg)
    if (!c.arg || isNaN(d)) return c.reply(`Use: ${c.p}age 2000-05-14`)
    const n = new Date()
    let y = n.getFullYear() - d.getFullYear(), mo = n.getMonth() - d.getMonth(), da = n.getDate() - d.getDate()
    if (da < 0) { mo--; da += 30 }
    if (mo < 0) { y--; mo += 12 }
    const next = new Date(n.getFullYear(), d.getMonth(), d.getDate()); if (next < n) next.setFullYear(n.getFullYear() + 1)
    return c.reply(`🎂 *${y}* years, ${mo} months, ${da} days\n🎉 Next birthday in ${Math.ceil((next - n) / 86400000)} days`)
  },
  async fancy(c) {
    if (!c.q) return needArg(c, '<text>')
    return c.reply(Object.values(FANCY).map((f) => fancy(c.q, f)).join('\n\n'))
  },
  async movie(c) {
    if (!c.q) return needArg(c, '<name>')
    const j = await jget(`https://itunes.apple.com/search?media=movie&entity=movie&limit=1&term=${encodeURIComponent(c.q)}`)
    const x = j.results?.[0]
    if (!x) return c.reply('❌ Movie not found.')
    const text = `🎬 *${x.trackName}* (${(x.releaseDate || '').slice(0, 4)})\n\n🎭 ${x.primaryGenreName}${x.contentAdvisoryRating ? `  ·  ${x.contentAdvisoryRating}` : ''}${x.trackTimeMillis ? `\n⏱️ ${Math.round(x.trackTimeMillis / 60000)} min` : ''}\n\n${clip(x.longDescription, 700)}`
    try { return c.sock.sendMessage(c.from, { image: await getBuf(x.artworkUrl100.replace('100x100', '600x600'), ['mzstatic.com']), caption: text }, { quoted: c.m }) } catch { return c.reply(text) }
  },
  async tv(c) {
    if (!c.q) return needArg(c, '<name>')
    const j = await jget(`https://api.tvmaze.com/search/shows?q=${encodeURIComponent(c.q)}`)
    const x = j[0]?.show
    if (!x) return c.reply('❌ Series not found.')
    const text = `📺 *${x.name}* (${(x.premiered || '').slice(0, 4)})\n\n🎭 ${(x.genres || []).join(', ') || '-'}\n⭐ ${x.rating?.average ?? '-'}\n📡 ${x.network?.name || x.webChannel?.name || '-'}  ·  ${x.status}\n\n${clip(strip(x.summary), 700)}`
    try { return c.sock.sendMessage(c.from, { image: await getBuf(x.image.original, ['tvmaze.com']), caption: text }, { quoted: c.m }) } catch { return c.reply(text) }
  },
  async anime(c) {
    if (!c.q) return needArg(c, '<name>')
    const j = await jget(`https://api.jikan.moe/v4/anime?limit=1&sfw=true&q=${encodeURIComponent(c.q)}`)
    const x = j.data?.[0]
    if (!x) return c.reply('❌ Anime not found.')
    const text = `🎌 *${x.title}* (${x.year || '-'})\n\n⭐ ${x.score ?? '-'}  ·  📺 ${x.episodes ?? '?'} eps  ·  ${x.status}\n🎭 ${(x.genres || []).map((g) => g.name).join(', ')}\n\n${clip(x.synopsis, 650)}`
    try { return c.sock.sendMessage(c.from, { image: await getBuf(x.images.jpg.image_url, ['myanimelist.net']), caption: text }, { quoted: c.m }) } catch { return c.reply(text) }
  },
  async trailer(c) {
    if (!c.q) return needArg(c, '<movie or series>')
    const yts = (await import('yt-search')).default
    const r = await yts(`${c.q} official trailer`)
    const v = r.videos?.[0]
    if (!v) return c.reply('❌ Trailer not found.')
    return c.reply(`🎞️ *${v.title}*\n⏱️ ${v.timestamp}  ·  👁️ ${v.views?.toLocaleString?.() || '-'}\n\n${v.url}`)
  },
  async pokemon(c) {
    if (!/^[\w-]{1,30}$/.test(c.arg || '')) return needArg(c, '<name or number>')
    const j = await jget(`https://pokeapi.co/api/v2/pokemon/${c.arg}`)
    const st = Object.fromEntries(j.stats.map((s) => [s.stat.name, s.base_stat]))
    const text = `⚡ *${j.name.toUpperCase()}* #${j.id}\n\n🔥 Type: ${j.types.map((t) => t.type.name).join(' / ')}\n📏 ${j.height / 10} m  ·  ⚖️ ${j.weight / 10} kg\n❤️ HP ${st.hp}  ⚔️ ATK ${st.attack}  🛡️ DEF ${st.defense}\n💨 SPD ${st.speed}`
    const art = j.sprites?.other?.['official-artwork']?.front_default
    try { return c.sock.sendMessage(c.from, { image: await getBuf(art, ['githubusercontent.com']), caption: text }, { quoted: c.m }) } catch { return c.reply(text) }
  },
  async thumb(c) {
    const id = ytId(c.q || (c.quoted?.msg ? c.getText(c.quoted.msg) : ''))
    if (!id) return needArg(c, '<youtube link>')
    let buf
    try { buf = await getBuf(`https://i.ytimg.com/vi/${id}/maxresdefault.jpg`, ['ytimg.com']) } catch { buf = await getBuf(`https://i.ytimg.com/vi/${id}/hqdefault.jpg`, ['ytimg.com']) }
    return c.sock.sendMessage(c.from, { image: buf, caption: '🖼️ Thumbnail' }, { quoted: c.m })
  },
  async vdl(c) {
    const link = (c.q || (c.quoted?.msg ? c.getText(c.quoted.msg) : '')).match(VIDEO_RE)?.[0]
    if (!link) return c.reply(`Use: ${c.p}vdl <link>\n\nWorks with X (Twitter), Reddit, Pinterest, Vimeo, Dailymotion, Twitch clips, Snapchat, Threads, Streamable, TikTok, Instagram, Facebook.`)
    await c.react('⏳')
    try {
      const r = await getSocial(link)
      const cap = clip(r.title, 900)
      for (const [i, ph] of r.photos.entries()) await c.sock.sendMessage(c.from, { image: ph.buf, mimetype: ph.mime, ...(i === 0 && cap ? { caption: cap } : {}) }, i === 0 ? { quoted: c.m } : {})
      if (r.video) await c.sock.sendMessage(c.from, { video: r.video.buf, mimetype: 'video/mp4', caption: cap }, { quoted: c.m })
      if (r.audio) await c.sock.sendMessage(c.from, { audio: r.audio.buf, mimetype: r.audio.mime })
      return c.react('✅')
    } catch (e) {
      await c.react('❌')
      return c.reply(/too big/.test(e.message) ? '❌ File is too big (49 MB max).' : '❌ Could not download that link. It may be private or removed. Try again later.')
    }
  }
}

export const HUB_COMMANDS = [...Object.keys(SIMPLE), 'editor', 'logo']

/** Handles the new commands. Returns true when the command was one of ours. */
export async function hubCommand(c) {
  if (c.cmd === 'editor') {
    const k = keyOf(c.from, c.sender)
    const n = parseInt(c.arg, 10)
    let buf = null
    try { buf = await c.getImage() } catch {}
    if (n >= 1 && n <= FX.length) {
      if (buf) { await applyFx(c, buf, n); return true }
      setState(k, { t: 'edit-photo', fx: n })
      await c.reply(`📸 *${FX[n - 1][0]}* - now send the photo.`)
      return true
    }
    const sent = note(await c.reply(editorList(c.p)))
    setState(k, { t: 'edit-choose', id: sent?.key?.id, buf })
    return true
  }
  if (c.cmd === 'logo') {
    const style = (c.args[0] || '').toLowerCase()
    const text = c.args.slice(1).join(' ')
    if (!LOGOS[style] || !text) { await c.reply(logoList(c.p)); return true }
    await c.react('⏳')
    try {
      const out = await makeLogo(style, text)
      await c.sock.sendMessage(c.from, { image: out, caption: `🎨 ${LOGOS[style][0]}` }, { quoted: c.m })
      await c.react('✅')
      await hubReshow(c)
    } catch (e) { console.log('[logo] ' + (e?.message || e)); await c.react('❌'); await c.reply('❌ Could not make the logo.') }
    return true
  }
  const fn = SIMPLE[c.cmd]
  if (!fn) return false
  try { await fn(c); await hubReshow(c) } catch (e) {
    console.log(`[hub] ${c.cmd}: ${e?.message || e}`)
    await c.react('❌').catch?.(() => {})
    await c.reply('❌ That did not work right now (the free service may be busy or nothing was found). Try again in a minute.')
  }
  return true
}

// what the user tapped: the id of a button / list row, or null
function tapOf(inn) {
  try {
    const r = inn.interactiveResponseMessage?.nativeFlowResponseMessage?.paramsJson
    if (r) return JSON.parse(r).id || null
    return inn.listResponseMessage?.singleSelectReply?.selectedRowId || inn.buttonsResponseMessage?.selectedButtonId || inn.templateButtonReplyMessage?.selectedId || null
  } catch { return null }
}

/**
 * Runs before the prefix check. Handles taps on the menu / category lists, the answer to "type the ...",
 * the photo that follows an effect, and numbers sent as a reply (text fallback).
 * Returns false (not ours), true (handled) or an array ['cmd', ...args] (bot.js then runs that command).
 */
export async function hubPre(c) {
  if (c.m.key?.id && mine.has(c.m.key.id)) return false
  if (c.settings.mode === 'private' && !c.isOwner) return false
  if (c.settings.off?.includes('hub')) return false
  const inn = c.unwrap(c.m.message) || {}
  const k = keyOf(c.from, c.sender)
  const reply = async (t) => note(await c.reply(t))

  // ---- taps ----
  const tap = tapOf(inn)
  if (tap && tap.startsWith('hub|')) {
    const [, kind, a, b] = tap.split('|')
    state.delete(k)
    if (kind === 'menu') { await hubMenu(c); return true }
    if (kind === 'cat') { const cat = CATS.find((x) => x[0] === a); if (cat) await showCategory(c, cat, Number(b) || 0); return true }
    if (kind === 'do') {
      const cat = CATS.find((x) => x[0] === a)
      const it = cat && item(cat, Number(b))
      if (!it) return true
      return doItem(c, k, it, cat[0])
    }
    return true
  }

  const st = getState(k)
  if (!st) return false

  // ---- the photo after an effect was picked ----
  if (st.t === 'edit-photo' && inn.imageMessage) {
    state.delete(k)
    await applyFx(c, await c.getImageFrom(c.m), st.fx)
    return true
  }
  // ---- the typed answer after "type the ..." ----
  if (st.t === 'await-arg' && c.body && !c.body.startsWith(c.p)) {
    state.delete(k)
    return [st.cmd, ...(st.pre || []), ...c.body.trim().split(/\s+/)]
  }
  // ---- numbers (text fallback, or .editor list) ----
  const text = c.body.trim()
  const ci = Object.values(inn).find((v) => v && typeof v === 'object' && v.contextInfo)?.contextInfo
  const repliedToIt = st.id && ci?.stanzaId === st.id
  const inContext = repliedToIt || !c.isGroup
  if (!inContext) return false
  // ---- "0" or "back": leaves whatever is pending (a category, the photo editor, "type the ...") and
  // goes back to the main menu; sent from the top-level menu itself, it just cancels it. ----
  if (/^(0|back)$/i.test(text)) {
    state.delete(k)
    if (st.t === 'menu') { await reply('👍 Cancelled.'); return true }
    await hubMenu(c)
    return true
  }
  if (!/^\d{1,2}$/.test(text)) return false
  const n = parseInt(text, 10)
  if (st.t === 'menu') {
    const cat = CATS[n - 1]
    if (!cat) return false
    state.delete(k)
    await showCategory(c, cat)
    return true
  }
  if (st.t === 'cat') {
    const cat = CATS.find((x) => x[0] === st.key)
    const it = cat && item(cat, n - 1)
    if (!it) return false
    state.delete(k)
    return doItem(c, k, it, cat[0])
  }
  if (st.t === 'edit-choose') {
    if (n < 1 || n > FX.length) return false
    if (st.buf) { state.delete(k); await applyFx(c, st.buf, n); return true }
    setState(k, { t: 'edit-photo', fx: n })
    await reply(`📸 *${FX[n - 1][0]}* - now send the photo.`)
    return true
  }
  return false
}

// what happens when a command is picked from a category
async function doItem(c, k, it, catKey) {
  lastCat.set(k, { cat: catKey, exp: Date.now() + 3 * 60_000 })
  if (it.k === 'run') return [it.c, ...(it.pre || [])]
  if (it.k === 'fx') {
    setState(k, { t: 'edit-photo', fx: it.fx })
    note(await c.reply(`📸 *${FX[it.fx - 1][0]}* - now send the photo.`))
    return true
  }
  setState(k, { t: 'await-arg', cmd: it.c, pre: it.pre })
  note(await c.reply(it.ask || 'Type it now.'))
  return true
}
