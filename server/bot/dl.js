// Zanebot video downloader: the app sends a TikTok / Instagram / Facebook link, the server gets the video with yt-dlp
// and the app downloads the file from /api/dl/file/<id>. Files are kept for 20 minutes, then deleted.
import { spawn } from 'node:child_process'
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const YTDLP = process.env.YTDLP_PATH || 'yt-dlp'
const MAX_MB = +(process.env.DL_MAX_MB || 300)
const KEEP_MS = 20 * 60_000
const MAX_RUNNING = +(process.env.DL_MAX_RUNNING || 3)
const ROOT = path.join(os.tmpdir(), 'zanebot-dl')
fs.rmSync(ROOT, { recursive: true, force: true })
fs.mkdirSync(ROOT, { recursive: true })

const SITES = [/(^|\.)tiktok\.com$/, /(^|\.)instagram\.com$/, /(^|\.)facebook\.com$/, /(^|\.)fb\.watch$/, /(^|\.)fb\.com$/]
export function allowedUrl(raw) {
  try {
    const u = new URL(String(raw).trim())
    if (u.protocol !== 'https:' && u.protocol !== 'http:') return null
    if (!SITES.some((re) => re.test(u.hostname.toLowerCase()))) return null
    return u.toString()
  } catch { return null }
}

const files = new Map() // id -> { dir, file, title, ext, size, at }
let running = 0
const hits = new Map()  // ip -> times
function limited(ip) {
  const now = Date.now()
  const list = (hits.get(ip) || []).filter((t) => now - t < 10 * 60_000)
  list.push(now); hits.set(ip, list)
  return list.length > 20
}
setInterval(() => {
  const now = Date.now()
  for (const [id, f] of files) if (now - f.at > KEEP_MS) { files.delete(id); fs.rmSync(f.dir, { recursive: true, force: true }) }
  for (const [ip, l] of hits) if (!l.some((t) => now - t < 10 * 60_000)) hits.delete(ip)
}, 60_000).unref()

function fetchVideo(url) {
  return new Promise((resolve, reject) => {
    const dir = fs.mkdtempSync(path.join(ROOT, 'v-'))
    const args = ['--no-playlist', '--no-simulate', '--print', '%(title).90s', '--print', '%(thumbnail)s', '--print', '%(duration)s', '--print', '%(uploader).60s', '--max-filesize', `${MAX_MB}M`, '--force-ipv4',
      '-f', 'bv*[ext=mp4][height<=1080]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b', '--merge-output-format', 'mp4',
      '-o', path.join(dir, 'media.%(ext)s'), '--', url]
    const p = spawn(YTDLP, args, { stdio: ['ignore', 'pipe', 'pipe'] })
    let out = '', err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 180_000)
    p.stdout.on('data', (d) => { out = (out + d).slice(-1000) })
    p.stderr.on('data', (d) => { err = (err + d).slice(-600) })
    p.on('error', (e) => { clearTimeout(kill); fs.rmSync(dir, { recursive: true, force: true }); reject(e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      const f = fs.readdirSync(dir).find((n) => n.startsWith('media.') && !n.endsWith('.part') && !n.endsWith('.ytdl'))
      if (code !== 0 || !f) {
        fs.rmSync(dir, { recursive: true, force: true })
        return reject(new Error(err.split('\n').filter(Boolean).pop() || 'yt-dlp failed'))
      }
      const file = path.join(dir, f)
      const [title, thumb, dur, by] = out.trim().split('\n')
      const ok = (v) => v && v !== 'NA' && v !== 'None'
      resolve({ dir, file, title: ok(title) ? title : 'video', thumb: ok(thumb) && /^https:\/\//.test(thumb) ? thumb : '',
        duration: ok(dur) ? Math.round(+dur) || 0 : 0, by: ok(by) ? by : '', ext: path.extname(f).slice(1).toLowerCase(), size: fs.statSync(file).size })
    })
  })
}

const MIME = { mp4: 'video/mp4', webm: 'video/webm', mkv: 'video/x-matroska', mov: 'video/quicktime', jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', m4a: 'audio/mp4', mp3: 'audio/mpeg' }

/** Handles /api/dl and /api/dl/file/<id>. Returns true when it answered. */
export async function dlRoute(req, res, url, body, ip, send) {
  const p = url.pathname
  if (p === '/api/dl') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const link = allowedUrl(body.url)
    if (!link) return send(res, 400, { error: 'bad_link', message: 'Paste a TikTok, Instagram or Facebook link.' }), true
    if (limited(ip)) return send(res, 429, { error: 'too_many', message: 'Too many downloads. Wait a few minutes and try again.' }), true
    if (running >= MAX_RUNNING) return send(res, 503, { error: 'busy', message: 'The server is busy. Try again in a minute.' }), true
    running++
    try {
      const v = await fetchVideo(link)
      const id = crypto.randomBytes(12).toString('hex')
      files.set(id, { ...v, at: Date.now() })
      console.log(`[dl] ${new URL(link).hostname} ${(v.size / 1e6).toFixed(1)}MB`)
      return send(res, 200, { ok: true, id, title: v.title, thumb: v.thumb, duration: v.duration, by: v.by, ext: v.ext, size: v.size, mime: MIME[v.ext] || 'application/octet-stream' }), true
    } catch (e) {
      console.log('[dl] failed: ' + String(e.message).slice(0, 200))
      return send(res, 422, { error: 'dl_failed', message: "Couldn't download this video. It may be private or deleted." }), true
    } finally { running-- }
  }
  const m = /^\/api\/dl\/file\/([a-f0-9]{24})$/.exec(p)
  if (m) {
    const f = files.get(m[1])
    if (!f || !fs.existsSync(f.file)) return send(res, 404, { error: 'gone', message: 'This download expired. Try again.' }), true
    const type = MIME[f.ext] || 'application/octet-stream'
    // Range: video players ask for parts of the file to play and seek before it is all downloaded
    const r = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || '')
    if (r && (r[1] || r[2])) {
      let start = r[1] ? +r[1] : Math.max(0, f.size - +r[2])
      let end = r[1] && r[2] ? Math.min(+r[2], f.size - 1) : f.size - 1
      if (start >= f.size || start > end) { res.writeHead(416, { 'Content-Range': `bytes */${f.size}` }); res.end(); return true }
      res.writeHead(206, { 'Content-Type': type, 'Content-Length': end - start + 1, 'Content-Range': `bytes ${start}-${end}/${f.size}`, 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' })
      fs.createReadStream(f.file, { start, end }).pipe(res)
      return true
    }
    res.writeHead(200, { 'Content-Type': type, 'Content-Length': f.size, 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' })
    if (req.method === 'HEAD') { res.end(); return true }
    fs.createReadStream(f.file).pipe(res)
    return true
  }
  return false
}
