// YouTube / YouTube Music for the WhatsApp and Telegram bots, through yt-dlp.
// - .song searches YouTube Music first (the real song, not a random video), then normal YouTube
// - YouTube needs a JavaScript runtime in yt-dlp since late 2025: this server's own Node is used for that
// - if YouTube refuses this server, the same song is looked up on SoundCloud (only when title and length match)
// - optional: YT_COOKIES=/path/cookies.txt (tools/vps.sh cookies FILE) when YouTube asks the server to sign in
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const YTDLP = process.env.YTDLP_PATH || 'yt-dlp'
const MAX_RUNNING = +(process.env.YT_MAX_RUNNING || 3)
const MAX_SECONDS = 20 * 60

export const YT_LINK_RE = /https?:\/\/(?:(?:www|m|music)\.)?(?:youtube\.com|youtu\.be)\/[^\s]+/i
export function videoIdOf(link) {
  try {
    const u = new URL(link)
    const id = /(^|\.)youtu\.be$/.test(u.hostname) ? u.pathname.slice(1)
      : u.searchParams.get('v') || (/^\/(?:shorts|live|embed)\/([^/]+)/.exec(u.pathname) || [])[1]
    return /^[\w-]{11}$/.test(id || '') ? id : null
  } catch { return null }
}

// a very old yt-dlp does not know --js-runtimes and would stop on it, so look once
let jsArgs = null
async function runtimeArgs() {
  if (jsArgs === null) {
    const help = await run(['--help'], 30_000).catch(() => '')
    if (!help) return []
    jsArgs = /--js-runtimes/.test(help) ? ['--js-runtimes', `node:${process.execPath}`] : []
    if (!jsArgs.length) console.log('[yt] yt-dlp is too old for YouTube: run tools/vps.sh update')
  }
  return jsArgs
}
const cookieArgs = () => (process.env.YT_COOKIES && fs.existsSync(process.env.YT_COOKIES) ? ['--cookies', process.env.YT_COOKIES] : [])

// only a few yt-dlp at the same time, the rest wait for their turn
let running = 0
const waiting = []
async function slot(fn) {
  if (running >= MAX_RUNNING) await new Promise((r) => waiting.push(r))   // the slot is handed over, not freed
  else running++
  try { return await fn() } finally { const next = waiting.shift(); if (next) next(); else running-- }
}

function run(args, ms) {
  return new Promise((resolve, reject) => {
    const p = spawn(YTDLP, args, { stdio: ['ignore', 'pipe', 'pipe'] })
    const out = []
    let err = ''
    const kill = setTimeout(() => { err += '\nERROR: timed out'; p.kill('SIGKILL') }, ms)
    p.stdout.on('data', (d) => out.push(d))
    p.stderr.on('data', (d) => { err = (err + d).slice(-3000) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      if (code === 0) return resolve(Buffer.concat(out).toString('utf8'))
      reject(new Error(err.split('\n').filter((l) => /^ERROR/.test(l)).pop() || err.trim().split('\n').pop() || 'yt-dlp failed'))
    })
  })
}

async function grab(url, kind, maxMb, extra = []) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'yt-'))
  try {
    const fmt = kind === 'video'
      ? ['-f', `bv*[vcodec^=avc1][height<=720][filesize<${maxMb - 6}M]+ba[ext=m4a]/b[ext=mp4][height<=720]/bv*[vcodec^=avc1][height<=480]+ba[ext=m4a]/b[ext=mp4]/b`, '--merge-output-format', 'mp4']
      : ['-f', 'ba[ext=m4a]/ba/b', '-x', '--audio-format', 'm4a']
    await run([...await runtimeArgs(), ...fmt, '--no-playlist', '--max-filesize', `${maxMb}M`, '--force-ipv4', '--retries', '3',
      ...extra, '-o', path.join(dir, 'media.%(ext)s'), '--', url], 240_000)
    const f = fs.readdirSync(dir).find((n) => /^media\.(m4a|mp3|mp4|webm|mkv|opus|ogg)$/.test(n))
    if (!f) throw new Error('the file is too big')
    if (fs.statSync(path.join(dir, f)).size > maxMb * 1024 * 1024) throw new Error('the file is too big')
    return { buf: fs.readFileSync(path.join(dir, f)), ext: path.extname(f).slice(1) }
  } finally { fs.rmSync(dir, { recursive: true, force: true }) }
}

// ---------- search ----------
const clock = (s) => (s > 0 ? `${Math.floor(s / 60)}:${String(Math.round(s % 60)).padStart(2, '0')}` : '')
const fromYts = (v, id) => ({
  id: v.videoId || id, title: v.title || '', artist: v.author?.name || '', seconds: +v.seconds || 0, timestamp: v.timestamp || '',
  thumbnail: v.thumbnail || v.image || `https://i.ytimg.com/vi/${v.videoId || id}/hqdefault.jpg`, url: `https://www.youtube.com/watch?v=${v.videoId || id}`
})

async function byId(id, yts, e = {}) {
  const v = yts ? await yts({ videoId: id }).catch(() => null) : null
  if (v?.title) return fromYts(v, id)
  const s = +e.duration || 0
  return { id, title: e.title || '', artist: e.uploader || e.channel || '', seconds: s, timestamp: clock(s),
    thumbnail: `https://i.ytimg.com/vi/${id}/hqdefault.jpg`, url: `https://www.youtube.com/watch?v=${id}` }
}

/** Song name or YouTube / YouTube Music link -> { id, title, artist, seconds, timestamp, thumbnail, url } or null. */
export async function findSong(q, kind, yts) {
  const link = q.match(YT_LINK_RE)?.[0]
  if (link) { const id = videoIdOf(link); return id ? byId(id, yts) : null }
  if (kind !== 'video') {
    try {
      const j = JSON.parse(await slot(async () => run([...await runtimeArgs(), '-J', '--flat-playlist', '--playlist-items', '1:3', '--force-ipv4', '--',
        `https://music.youtube.com/search?q=${encodeURIComponent(q)}#songs`], 25_000)))
      const e = (j.entries || []).find((x) => /^[\w-]{11}$/.test(x?.id || ''))
      if (e) { const s = await byId(e.id, yts, e); if (s.title) return s }
    } catch (e) { console.log('[ytmusic] search: ' + (e?.name || 'Error')) }
  }
  if (!yts) return null
  const { videos } = await yts(q)
  return videos?.[0] ? fromYts(videos[0]) : null
}

// ---------- SoundCloud, when YouTube refuses ----------
const words = (s) => [...new Set(String(s).toLowerCase().replace(/\(.*?\)|\[.*?\]/g, ' ').match(/[\p{L}\p{M}\p{N}]+/gu) || [])]
  .filter((w) => !['official', 'video', 'audio', 'lyrics', 'lyric', 'music', 'song', 'hd', 'ft', 'feat'].includes(w))
/** The same song only: most title words must be there and the length must agree (no covers, previews or mixes). */
export function sameSong(want, got) {
  const a = words(want.title), b = new Set(words(`${got.title || ''} ${got.uploader || ''}`))
  if (!a.length || !(got.duration > 45)) return false
  if (want.seconds && Math.abs(got.duration - want.seconds) > 12) return false
  return a.filter((w) => b.has(w)).length / a.length >= (want.seconds ? 0.6 : 0.8)
}
async function viaSoundcloud(song, maxMb) {
  const artist = song.artist.replace(/\s*-\s*Topic$/i, '')
  const j = JSON.parse(await run(['-J', '--ignore-errors', '--force-ipv4', '--', `scsearch8:${song.title} ${artist}`], 60_000))
  const hits = (j.entries || []).filter((e) => e && sameSong(song, e))
  if (!hits.length) throw new Error('not on SoundCloud')
  for (const [i, hit] of hits.entries()) {   // the official one is often locked, another upload of the same song is not
    try { return { ...await grab(hit.webpage_url, 'audio', maxMb), from: 'SoundCloud' } } catch (e) { if (i === hits.length - 1) throw e }
  }
}

/** Downloads what findSong gave. Returns { buf, ext, from }: audio is always m4a, video is mp4. */
export async function ytFetch(song, kind, maxMb = 49) {
  if (song.seconds > MAX_SECONDS) throw new Error('too long')
  return slot(async () => {
    let first
    const tries = [cookieArgs(), [...cookieArgs(), '--extractor-args', 'youtube:player_client=web_embedded,tv,mweb'],
      // without the saved login: an old one makes YouTube refuse everything, and these players often need none
      ['--extractor-args', 'youtube:player_client=android_vr,tv_simply,web_safari']]
    for (const extra of tries) {
      try { return { ...await grab(song.url, kind, maxMb, extra), from: 'YouTube' } } catch (e) {
        first = first || e
        console.log('[yt] ' + String(e?.message || 'Error').slice(0, 170))
        if (/too big|private video|video unavailable|ENOENT/i.test(e.message)) break
      }
    }
    if (kind !== 'video') {
      try { return await viaSoundcloud(song, maxMb) } catch (e) { console.log('[soundcloud] ' + String(e?.message || 'Error').slice(0, 170)) }
    }
    throw first
  })
}

/** Why it failed, in words a user understands. */
export function ytReason(e) {
  const m = String(e?.message || e)
  if (/too long/i.test(m)) return 'Longer than 20 minutes.'
  if (/too big/i.test(m)) return 'The file is too big to send.'
  if (/not a bot|sign in|login/i.test(m)) return 'YouTube is not letting the server in right now.'
  if (/private|unavailable|removed/i.test(m)) return 'This video is private or not available.'
  return 'Try again in a minute, or try another name.'
}
