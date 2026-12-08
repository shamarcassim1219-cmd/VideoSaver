// YouTube download: yt-dlp first (YouTube keeps breaking ytdl-core), ytdl-core only as a fallback.
// Install once on the server:  pkg install python -y && pip install -U yt-dlp
import { spawn, spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const YTDLP = process.env.YTDLP_PATH || 'yt-dlp'
let ytOk = null   // checked once: "yt-dlp --version" takes seconds on a phone, so not on every download
export const ytdlpReady = () => {
  if (ytOk === null) { try { ytOk = spawnSync(YTDLP, ['--version'], { stdio: 'ignore' }).status === 0 } catch { ytOk = false } }
  return ytOk
}

function viaYtdlp(url, kind, maxMb) {
  return new Promise((resolve, reject) => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'yt-'))
    const fmt = kind === 'video'
      ? `best[ext=mp4][height<=720][filesize<${maxMb}M]/best[ext=mp4][height<=480]/best[ext=mp4]/best`
      : 'bestaudio[ext=m4a]/bestaudio'
    const args = ['-f', fmt, '--no-playlist', '--max-filesize', `${maxMb}M`, '--force-ipv4',
      '--extractor-args', 'youtube:player_client=android,web', '-o', path.join(dir, 'media.%(ext)s'), url]
    if (process.env.YT_COOKIES && fs.existsSync(process.env.YT_COOKIES)) args.unshift('--cookies', process.env.YT_COOKIES)
    const p = spawn(YTDLP, args, { stdio: ['ignore', 'ignore', 'pipe'] })
    let err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 240_000)
    p.stderr.on('data', (d) => { err = (err + d).slice(-500) })
    p.on('error', (e) => { clearTimeout(kill); fs.rmSync(dir, { recursive: true, force: true }); reject(e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      try {
        const f = fs.readdirSync(dir).find((n) => n.startsWith('media.') && !n.endsWith('.part'))
        if (code !== 0 || !f) throw new Error(err || 'yt-dlp failed')
        resolve({ buf: fs.readFileSync(path.join(dir, f)), ext: path.extname(f).slice(1).toLowerCase() })
      } catch (e) { reject(e) } finally { fs.rmSync(dir, { recursive: true, force: true }) }
    })
  })
}

const streamToBuffer = (s) => new Promise((res, rej) => { const c = []; s.on('data', (d) => c.push(d)); s.on('end', () => res(Buffer.concat(c))); s.on('error', rej) })

// returns { buf, ext } ; ext "m4a"/"mp4" is fine for WhatsApp (audio/mp4, video/mp4), webm audio is converted by the caller if needed
export async function ytFetch(url, kind, ytdl, maxMb = 49) {
  let first
  if (ytdlpReady()) {
    try { return await viaYtdlp(url, kind, maxMb) } catch (e) { first = e; console.log('[yt-dlp] ' + String(e.message).split('\n').pop()) }
  }
  if (ytdl) {
    const buf = await streamToBuffer(kind === 'video' ? ytdl(url, { filter: 'audioandvideo', quality: 'highest' }) : ytdl(url, { filter: 'audioonly', quality: 'highestaudio' }))
    return { buf, ext: kind === 'video' ? 'mp4' : 'm4a' }
  }
  throw first || new Error('no downloader')
}
