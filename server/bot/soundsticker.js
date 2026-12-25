// Zanebot "Sound sticker" tool: a sticker + a sound sent as ONE WhatsApp message (sticker with a speaker badge).
// Sticker: a gallery photo / video / gif, or a sticker already kept from your chats. Sound: a file from the phone,
// a TikTok link (its sound), or the video's own sound.
import { prepareWAMessageMedia, generateWAMessageFromContent, generateMessageIDV2 } from '@whiskeysockets/baileys'
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import pino from 'pino'
import { isTikTok, ytdlpUrl } from './social.js'

const logger = pino({ level: 'silent' })
const YTDLP = process.env.YTDLP_PATH || 'yt-dlp'
export const SOUND_STICKER_MAX_SEC = 8
const STICKER_MAX = 500 * 1024

// ---- the sound-effect library: audio files in a folder on the server (SFX_DIR, default ./sounds). Sub-folders = categories. ----
const SFX_DIR = path.resolve(process.env.SFX_DIR || './sounds')
const SFX_EXT = /\.(mp3|ogg|opus|m4a|aac|wav|webm)$/i
const SFX_MIME = { mp3: 'audio/mpeg', ogg: 'audio/ogg', opus: 'audio/ogg', m4a: 'audio/mp4', aac: 'audio/aac', wav: 'audio/wav', webm: 'audio/webm' }
let sfxCache = { at: 0, list: [] }
export function listSfx() {
  if (Date.now() - sfxCache.at < 60_000) return sfxCache.list
  const out = []
  const walk = (dir, cat, depth) => {
    let ents = []
    try { ents = fs.readdirSync(dir, { withFileTypes: true }) } catch { return }
    for (const d of ents) {
      if (d.name.startsWith('.') || out.length >= 3000) continue
      const full = path.join(dir, d.name)
      if (d.isDirectory()) { if (depth < 2) walk(full, depth === 0 ? d.name : cat, depth + 1) }
      else if (SFX_EXT.test(d.name)) out.push({ id: path.relative(SFX_DIR, full).split(path.sep).join('/'), name: d.name.replace(SFX_EXT, '').replace(/[_-]+/g, ' ').trim(), cat })
    }
  }
  walk(SFX_DIR, '', 0)
  out.sort((a, b) => a.name.localeCompare(b.name))
  sfxCache = { at: Date.now(), list: out }
  return out
}
/** Full path of a library sound, or '' when the id is not a real file inside the sounds folder. */
export function sfxFile(id) {
  const rel = String(id || '')
  if (!SFX_EXT.test(rel) || rel.includes('\0')) return ''
  const full = path.resolve(SFX_DIR, rel)
  if (!full.startsWith(SFX_DIR + path.sep)) return ''
  try { const st = fs.statSync(full); return st.isFile() && st.size <= 10 * 1024 * 1024 ? full : '' } catch { return '' }
}
export const sfxMime = (file) => SFX_MIME[path.extname(file).slice(1).toLowerCase()] || 'application/octet-stream'

const isWebp = (b) => b.length > 12 && b.subarray(0, 4).toString() === 'RIFF' && b.subarray(8, 12).toString() === 'WEBP'
const isAnimWebp = (b) => isWebp(b) && b.subarray(0, 128).includes('ANIM')

function run(cmd, args, { stdout = false, timeout = 120_000, signal } = {}) {
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { stdio: ['ignore', stdout ? 'pipe' : 'ignore', 'pipe'] })
    const out = []
    let err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), timeout)
    signal?.addEventListener('abort', () => p.kill('SIGKILL'), { once: true })
    if (stdout) p.stdout.on('data', (d) => out.push(d))
    p.stderr.on('data', (d) => { err = (err + d).slice(-400) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (code) => { clearTimeout(kill); code === 0 ? resolve(Buffer.concat(out)) : reject(new Error(cmd + ': ' + (err.split('\n').filter(Boolean).pop() || 'failed'))) })
  })
}
const ffmpeg = (args, o) => run('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', '-y', ...args], o)

// 64 loudness values (0..100): the wave WhatsApp draws for the sound
export function waveFromPcm(pcmBuf) {
  const pcm = new Int16Array(pcmBuf.buffer, pcmBuf.byteOffset, Math.floor(pcmBuf.length / 2))
  const out = new Uint8Array(64)
  if (!pcm.length) return out
  const step = Math.max(1, Math.floor(pcm.length / 64))
  const vals = []
  let max = 1
  for (let i = 0; i < 64; i++) {
    let s = 0, n = 0
    for (let j = i * step; j < Math.min(pcm.length, (i + 1) * step); j++) { s += Math.abs(pcm[j]); n++ }
    const v = n ? s / n : 0
    vals.push(v); if (v > max) max = v
  }
  vals.forEach((v, i) => { out[i] = Math.round((v / max) * 100) })
  return out
}

async function durationSec(file) {
  try {
    const out = await run('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', file], { stdout: true, timeout: 20_000 })
    return Math.max(1, Math.round(parseFloat(out.toString()) || SOUND_STICKER_MAX_SEC))
  } catch { return SOUND_STICKER_MAX_SEC }
}

// The sound of a TikTok link, saved in dir (yt-dlp, the same tool the downloader uses)
async function tiktokSound(link, dir) {
  const url = String(link || '').trim()
  if (!isTikTok(url)) throw new Error('bad_link')
  const tmpl = path.join(dir, 'tt.%(ext)s')
  await run(YTDLP, ['--no-playlist', '--force-ipv4', '--max-filesize', '40M', '-f', 'ba/b', '-o', tmpl, '--', ytdlpUrl(url)], { timeout: 120_000 })
  const f = fs.readdirSync(dir).find((n) => n.startsWith('tt.') && !n.endsWith('.part') && !n.endsWith('.ytdl'))
  if (!f) throw new Error('bad_link')
  return path.join(dir, f)
}

/**
 * Make the two parts of a sound sticker.
 *  media: Buffer of the picture (jpg / png / webp sticker) or a video / gif
 *  kind:  'image' | 'video' (a hint; a .webp sticker is detected by itself)
 *  audio: Buffer of a sound file from the phone (optional)   tiktok: a TikTok link (optional)   start: seconds to skip in the sound   soundLen: how many seconds of it to use (1 .. maxSec, default maxSec)
 *  With neither audio nor tiktok, the video's own sound is used.
 * Returns { webp, ogg, seconds, waveform, animated }.
 */
export async function buildSoundSticker({ media, kind = 'image', audio = null, tiktok = '', start = 0, soundLen = 0, clipStart = 0, clipLen = 0, maxSec = SOUND_STICKER_MAX_SEC }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ss-'))
  const inFile = path.join(dir, 'in'), oggFile = path.join(dir, 'a.ogg')
  try {
    fs.writeFileSync(inFile, media)
    // the part of the video that becomes the sticker (and, with the video's own sound, the sound too)
    const clipSec = Math.max(1, Math.min(maxSec, Number(clipLen) || maxSec))
    let cs = Math.max(0, Math.min(600, Number(clipStart) || 0))
    if (kind === 'video' && cs > 0 && !isWebp(media)) {
      const vd = await durationSec(inFile)
      cs = Math.min(cs, Math.max(0, vd - 1))
    }
    // ---- the sound first, so a bad link / silent video fails before the slow sticker work ----
    let soundFile = null, soundIsVideo = false
    if (audio && audio.length) { soundFile = path.join(dir, 'snd'); fs.writeFileSync(soundFile, audio) }
    else if (tiktok) soundFile = await tiktokSound(tiktok, dir)
    else { soundFile = inFile; soundIsVideo = true }
    // the video's own sound follows the chosen clip; a phone / TikTok sound uses its own start
    let ss = soundIsVideo ? cs : Math.max(0, Math.min(600, Number(start) || 0))
    // a start that is past the end of a short sound (e.g. start 8 s on a 2 s effect) would give an empty file ("could not be read"):
    // play it from the beginning instead
    if (!soundIsVideo && ss > 0) {
      const sd = await durationSec(soundFile)
      if (sd > 0 && ss >= sd - 0.3) ss = 0
    }
    const sndSec = soundIsVideo && kind === 'video' ? clipSec : Math.max(1, Math.min(maxSec, Number(soundLen) || maxSec))
    // the voice, the wave drawn for it and its length come from one reading of the file
    const len = String(sndSec)
    const soundWork = ffmpeg([...(ss ? ['-ss', String(ss)] : []), '-i', soundFile,
      '-map', '0:a:0', '-t', len, '-c:a', 'libopus', '-b:a', '32k', '-ar', '48000', '-ac', '1', oggFile,
      '-map', '0:a:0', '-t', len, '-f', 's16le', '-ac', '1', '-ar', '8000', 'pipe:1'], { stdout: true })
      .then((pcm) => {
        if (!fs.existsSync(oggFile) || fs.statSync(oggFile).size < 200) throw new Error('empty')
        return { ogg: fs.readFileSync(oggFile), waveform: waveFromPcm(pcm), seconds: Math.max(1, Math.round(pcm.length / 16000)) }
      }).catch(() => { throw new Error(soundIsVideo ? 'no_audio' : 'bad_audio') })

    // ---- the sticker, at the same time ----
    // a sticker that is already a valid webp (e.g. one kept from a chat) is used as it is
    if (isWebp(media) && media.length <= STICKER_MAX) return { webp: media, ...await soundWork, animated: isAnimWebp(media) }
    const animated = kind === 'video'
    const pad = 'scale=512:512:force_original_aspect_ratio=decrease,format=rgba,pad=512:512:(ow-iw)/2:(oh-ih)/2:color=black@0'
    let n = 0
    const make = async ([fps, q], signal) => {
      const out = path.join(dir, `s${++n}.webp`)
      await ffmpeg(animated
        ? [...(cs ? ['-ss', String(cs)] : []), '-i', inFile, '-t', String(clipSec), '-an', '-vf', `fps=${fps},${pad}`, '-c:v', 'libwebp', '-lossless', '0', '-q:v', String(q), '-compression_level', '1', '-loop', '0', out]
        : ['-i', inFile, '-an', '-frames:v', '1', '-vf', pad, '-c:v', 'libwebp', '-lossless', '0', '-q:v', String(q), '-compression_level', '4', out], { signal })
      return fs.statSync(out).size <= STICKER_MAX ? fs.readFileSync(out) : null
    }
    // Best first. A few sizes are made side by side; the better one that WhatsApp takes (500 KB) wins and the others are stopped.
    const tries = animated ? [[[12, 40], [10, 25], [8, 15]], [[8, 5], [6, 5]]] : [[[0, 80]], [[0, 50], [0, 20]]]
    const stickerWork = (async () => {
      for (const pair of tries) {
        const stop = new AbortController()
        const jobs = pair.map((t) => make(t, stop.signal))
        for (const j of jobs) j.catch(() => {})
        try { for (const j of jobs) { const b = await j; if (b) return b } } finally { stop.abort(); await Promise.allSettled(jobs) }
      }
      throw new Error('too_big')
    })()
    stickerWork.catch(() => {})
    // a bad link or a silent video is the answer to give, also when the picture failed too
    const sound = await soundWork.catch(async (e) => { await stickerWork.catch(() => {}); throw e })
    return { webp: await stickerWork, ...sound, animated }
  } finally { try { fs.rmSync(dir, { recursive: true, force: true }) } catch {} }
}

// Upload both files and send them as ONE sound sticker message (the sound lives inside the sticker message).
export async function sendSoundStickerMsg(sock, jid, { webp, ogg, seconds, waveform, animated = true }) {
  const upload = sock.waUploadToServer
  // both files go to WhatsApp at the same time
  const [{ stickerMessage: st }, { audioMessage: au }] = await Promise.all([
    prepareWAMessageMedia({ sticker: webp, isAnimated: !!animated, mimetype: 'image/webp', width: 512, height: 512 }, { upload, logger }),
    prepareWAMessageMedia({ audio: ogg, mimetype: 'audio/ogg; codecs=opus', ptt: false, seconds }, { upload, logger })])
  au.seconds = seconds
  au.waveform = Buffer.from(waveform || new Uint8Array(64))
  for (const m of [st, au]) m.contextInfo = { mediaDomainInfo: { mediaKeyDomain: 'MEDIA_KEY_DOMAIN_E2EE', e2EeMediaKey: m.mediaKey } }
  Object.assign(st, { stickerSentTs: String(Date.now()), isAvatar: false, isAiSticker: false, isLottie: false, premium: 0, emojis: '🔊', audioMessage: au })
  const content = { audioStickerMessage: { message: { stickerMessage: st } } }
  const msg = generateWAMessageFromContent(jid, content, { userJid: sock.user.id, messageId: generateMessageIDV2(sock.user.id) })
  await sock.relayMessage(jid, msg.message, { messageId: msg.key.id })
  return msg.key.id
}
