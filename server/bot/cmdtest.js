// Runs the bot's commands one after the other and says which ones work: node cmdtest.js [name ...]
// Nothing is sent to anybody: the "WhatsApp" here only writes down what the bot would have sent. It uses its own empty folder.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFileSync } from 'node:child_process'

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cmdtest-')), ME = '94700000001', self = `${ME}@s.whatsapp.net`, OTHER = '94700000002@s.whatsapp.net', GROUP = '120363000000000001@g.us'
fs.mkdirSync(path.join(dir, 'sessions'))
Object.assign(process.env, { SESSIONS_DIR: path.join(dir, 'sessions'), PLANS_FILE: path.join(dir, 'plans.json'), FREE_NUMBERS: ME })
for (const k of ['DATA_KEY', 'DATA_KEY_FILE', 'DATA_KEY_CHECK_FILE', 'ARCHIVE_DIR', 'SPECIAL_FILE', 'JOIN_FILE']) delete process.env[k]
const ff = (...a) => execFileSync(process.env.FFMPEG_PATH || 'ffmpeg', ['-v', 'error', '-y', ...a])
const jpg = path.join(dir, 'a.jpg'), webp = path.join(dir, 'a.webp')
ff('-f', 'lavfi', '-i', 'testsrc2=s=640x480', '-frames:v', '1', jpg)
ff('-i', jpg, '-vf', 'scale=512:512', '-c:v', 'libwebp', webp)
const PHOTO = fs.readFileSync(jpg), STICKER = fs.readFileSync(webp)

const { createBot, testMedia } = await import('./bot.js')
testMedia(async (m) => (m.message?.stickerMessage ? STICKER : PHOTO))
const bot = createBot(ME, { test: true })

let out = [], seq = 0
const groupInfo = { id: GROUP, subject: 'Test', owner: self, participants: [{ id: self, phoneNumber: self, admin: 'superadmin' }, { id: OTHER, phoneNumber: OTHER, admin: null }] }
const real = {
  user: { id: `${ME}:1@s.whatsapp.net` }, authState: { creds: {} }, ev: { on() {}, off() {}, emit() {} }, updateMediaMessage: async (m) => m,
  sendMessage: async (jid, c) => { out.push(c); return { key: { remoteJid: jid, id: 'S' + ++seq, fromMe: true }, message: { conversation: c.text || '' } } },
  relayMessage: async (jid, m) => { out.push({ relay: m }); return 'R' + ++seq },
  groupMetadata: async () => groupInfo, groupInviteCode: async () => 'TESTCODE', groupFetchAllParticipating: async () => ({ [GROUP]: groupInfo }),
  groupParticipantsUpdate: async (j, l) => { out.push({ did: 'members' }); return l.map((x) => ({ jid: x, status: '200' })) },
  groupSettingUpdate: async () => { out.push({ did: 'lock' }) }, groupUpdateSubject: async () => { out.push({ did: 'name' }) }, groupUpdateDescription: async () => { out.push({ did: 'text' }) },
  groupRevokeInvite: async () => 'NEWCODE', profilePictureUrl: async () => 'https://www.gstatic.com/webp/gallery/1.jpg', fetchStatus: async () => [],
  waUploadToServer: async () => ({ mediaUrl: 'https://x.invalid/a', directPath: '/a' })
}
// anything else the bot asks for is answered with "nothing"
const sock = new Proxy(real, { get: (o, k) => (k in o ? o[k] : k === 'then' ? undefined : async () => undefined) })
const photoMsg = { imageMessage: { mimetype: 'image/jpeg', fileLength: PHOTO.length, url: 'x', mediaKey: new Uint8Array(32) } }
const stickerMsg = { stickerMessage: { mimetype: 'image/webp', fileLength: STICKER.length, url: 'x', mediaKey: new Uint8Array(32) } }
const textMsg = { conversation: 'https://example.com hello there' }

function msg(text, { on, group, about, friend } = {}) {
  const chat = group ? GROUP : friend ? OTHER : self
  const ctx = { ...(on ? { stanzaId: 'Q' + ++seq, participant: group ? OTHER : self, quotedMessage: on } : {}), ...(about ? { mentionedJid: [OTHER] } : {}) }
  return { key: { remoteJid: chat, id: 'T' + ++seq, fromMe: true, ...(group ? { participant: self } : {}) }, pushName: 'Test', messageTimestamp: Math.floor(Date.now() / 1000), message: { extendedTextMessage: { text, contextInfo: ctx } } }
}
const p = { on: photoMsg }, st = { on: stickerMsg }, g = { group: true }, ga = { group: true, about: true }
const TESTS = [
  ['.menu'], ['.menu more'], ['.alive'], ['.ping'], ['.owner'], ['.founder'], ['.settings', { want: /Settings/ }], ['.language'],
  ['.lock abcd hello'], ['.hide secret', p], ['.prank', { want: /people you already chat with/ }], ['.boom 5 hello'],
  ['.save', p], ['.dl https://www.tiktok.com/@scout2015/video/6718335390845095173'], ['.song shape of you'], ['.song manike mage hithe'], ['.video despacito'], ['.yts adele hello'], ['.lyrics hello adele'], ['.songinfo hello adele'],
  ['.sticker', p], ['.take pack|me', st], ['.toimg', st], ['.getpp 94700000002', { want: /@94700000002/ }], ['.getpp', { friend: true, want: /@94700000002/ }], ['.getpp', { want: /Kage photo/ }],
  ['.enhance', p], ['.removebg', p], ['.blur', p], ['.grey', p], ['.invert', p],
  ['.editor'], ['.logo', {}], ['.logo neon Zanebot'], ['.logo gold Zanebot'], ['.vdl https://streamable.com/moo'], ['.movie Inception'], ['.tv Friends'], ['.anime Naruto'], ['.trailer Inception'], ['.wiki Sri Lanka'], ['.define water'], ['.country Sri Lanka'], ['.github torvalds'],
  ['.currency 100 usd lkr'], ['.crypto bitcoin'], ['.ipinfo 8.8.8.8'], ['.short https://zanebot.online'], ['.ss https://example.com'], ['.thumb https://youtu.be/dQw4w9WgXcQ'], ['.meme'], ['.cat'], ['.dog'], ['.fox'], ['.pokemon pikachu'], ['.fancy hello'], ['.advice'], ['.bmi 60 170'], ['.age 2000-01-01'],
  ['.tts en hello'], ['.tts si ආයුබෝවන්'], ['.ttslang si'], ['.tr en ආයුබෝවන්'], ['.weather Colombo'], ['.qr hello'], ['.calc 5*3'],
  ['.ttt', { ...ga, want: /Tic-Tac-Toe/ }], ['.tttend', g], ['.quiz'], ['.truth'], ['.dare'],
  ['.dice'], ['.coin'], ['.8ball will it rain'], ['.rps rock'], ['.slot'], ['.ship', ga], ['.rate me'], ['.choose a | b'], ['.roll 2d6'], ['.joke'], ['.quote'], ['.fact'],
  ['.time Dubai'], ['.date'], ['.echo hi'], ['.reverse hi'], ['.upper hi'], ['.lower HI'], ['.count hi all'], ['.b64 enc hi'], ['.b64 dec aGk='], ['.pass 16'], ['.rand 1 10'], ['.uuid'], ['.morse sos'], ['.poll Q | A | B'], ['.me'], ['.whois', ga],
  ['.busy on'], ['.busy off'], ['.busy daily 22:00 06:00'], ['.autoreply 94700000002 hello'], ['.remind 30m tea'], ['.poststatus hello'], ['.statuslist'], ['.autoread on'], ['.antidelete on'],
  ['.antilink on', g], ['.antispam on', g], ['.antibadword on', g], ['.badword add xxxx', g], ['.welcome on', g], ['.setwelcome hi {name}', g], ['.setgoodbye bye {name}', g], ['.setrules be kind', g], ['.rules', g], ['.warn', ga], ['.warns', ga], ['.unwarn', ga], ['.tagall hello', g], ['.hidetag hello', g],
  ['.promote', ga], ['.demote', ga], ['.mute', g], ['.unmute', g], ['.admins', g], ['.report', { group: true, on: textMsg }], ['.del', { group: true, on: textMsg }], ['.settitle New', g], ['.setdesc text', g], ['.link', g], ['.ginfo', g], ['.revoke', g], ['.kick', ga],
  ['.sng hello', { want: /\.song/ }]
]
// notifications: a message comes in, the phone asks, the owner answers from the notification
{
  const note = [], at = () => Math.floor(Date.now() / 1000), key = bot.pushSet('phone-test', {}), ask = () => bot.pushAsk('phone-test', key)?.items || []
  const ok = (name, x) => note.push(`${x ? 'ok' : 'FAIL'} ${name}`)
  bot.testIn({ key: { remoteJid: OTHER, id: 'N1', fromMe: false }, pushName: 'Nimal', messageTimestamp: at(), message: { conversation: 'Hello' } })
  bot.testIn({ key: { remoteJid: GROUP, id: 'N2', fromMe: false, participant: OTHER }, pushName: 'Nimal', messageTimestamp: at(), message: { conversation: 'Hi all' } })
  const a = ask().find((x) => x.chat === OTHER), g = ask().find((x) => x.chat === GROUP)
  ok('a chat ' + JSON.stringify(a), /Nimal/.test(a?.title) && a.msgs.at(-1).text === 'Hello' && a.reply); ok('a group', g?.group && g.msgs[0].who === 'Nimal')
  ok('a wrong key', bot.pushAsk('phone-test', 'x'.repeat(48)) === null)
  await bot.muteChat(GROUP, 8); ok('muted', !ask().some((x) => x.chat === GROUP)); await bot.muteChat(GROUP, 0); ok('not muted', ask().some((x) => x.chat === GROUP))
  bot.pushRead('phone-test', key, OTHER); ok('read', !ask().some((x) => x.chat === OTHER))
  bot.pushOff('phone-test'); ok('switched off', bot.pushAsk('phone-test', key) === null)
  console.log('NOTIFICATIONS: ' + note.join(', '))
}
const only = process.argv.slice(2)
const wordsOf = (c) => String(c.text || c.caption || '')
const kind = (c) => ['image', 'video', 'audio', 'sticker', 'document', 'contacts', 'poll', 'delete', 'relay', 'did'].find((k) => c[k]) || 'text'
const fails = []
let n = 0
for (const [text, o = {}] of TESTS) {
  if (only.length && !only.includes(text.slice(1).split(' ')[0])) continue
  n++
  out = []
  const t = Date.now()
  let why = '', timer
  try {
    await Promise.race([bot.testRun(sock, msg(text, o)), new Promise((_, no) => { timer = setTimeout(() => no(new Error('no answer in 100 s')), 100_000) })])
  } catch (e) { why = 'threw ' + e.message } finally { clearTimeout(timer) }
  const got = out.filter((c) => !c.react), words = got.map(wordsOf).join(' / ')
  if (!why && !got.length) why = out.some((c) => c.react) ? 'only a reaction' : 'silent'
  if (!why && o.want && !o.want.test(words)) why = 'unexpected: ' + words.slice(0, 120)
  if (!why && !o.want && /❌|⚠️ (?!@)|Use:|⛔|🔒 (This|Ask)/.test(words) && !/could not find a person/.test(words) && text !== '.logo') why = words.replace(/\s+/g, ' ').slice(0, 170)
  if (why) fails.push(text)
  console.log(`${why ? 'FAIL' : 'ok  '} ${text.padEnd(34).slice(0, 44)} ${((Date.now() - t) / 1000).toFixed(1)}s  ${why || [...new Set(got.map(kind))].join('+')}`)
}
console.log(`\nCOMMANDS: ${n - fails.length} of ${n} work.${fails.length ? ' Not working: ' + fails.join(', ') : ''}`)
fs.rmSync(dir, { recursive: true, force: true })
process.exit(0)
