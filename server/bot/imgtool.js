// Image tools without the "sharp" package (it cannot be installed on Termux / Android).
// A small stand-in with the same calls the bot uses (resize, webp, png, jpeg, sharpen, blur, ...), run by ffmpeg.
// Install once on the server:  pkg install ffmpeg
// Fast path: one ffmpeg process, image goes in and out through pipes (no temp files), huge photos are shrunk first.
import { isText } from './safemedia.js'
import { spawn, spawnSync } from 'node:child_process'

let ok = null
export const ffmpegReady = () => {
  if (ok === null) { try { ok = spawnSync('ffmpeg', ['-version'], { stdio: 'ignore' }).status === 0 } catch { ok = false } }
  return ok
}

const MAX_SIDE = 2560   // bigger photos are shrunk first (phone CPU)

function runPipe(args, input) {
  return new Promise((resolve, reject) => {
    if (isText(input)) return reject(new Error('bad file'))
    const p = spawn('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', '-threads', '4', ...args], { stdio: ['pipe', 'pipe', 'pipe'] })
    const out = []
    let err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 60_000)
    p.stdout.on('data', (d) => out.push(d))
    p.stderr.on('data', (d) => { err = (err + d).slice(-300) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      const buf = Buffer.concat(out)
      code === 0 && buf.length ? resolve(buf) : reject(new Error('ffmpeg: ' + err))
    })
    p.stdin.on('error', () => {})
    p.stdin.end(input)
  })
}

// width from the file header (PNG / JPEG / WEBP) so no extra process is needed
function widthOf(b) {
  try {
    if (b.slice(1, 4).toString() === 'PNG') return b.readUInt32BE(16)
    if (b[0] === 0xff && b[1] === 0xd8) {
      let i = 2
      while (i < b.length - 9) {
        if (b[i] !== 0xff) { i++; continue }
        const m = b[i + 1]
        if (m >= 0xc0 && m <= 0xcf && m !== 0xc4 && m !== 0xc8 && m !== 0xcc) return b.readUInt16BE(i + 7)
        i += 2 + b.readUInt16BE(i + 2)
      }
    }
    if (b.slice(0, 4).toString() === 'RIFF' && b.slice(8, 12).toString() === 'WEBP') {
      const t = b.slice(12, 16).toString()
      if (t === 'VP8X') return 1 + b.readUIntLE(24, 3)
      if (t === 'VP8L') return 1 + (b.readUInt16LE(21) & 0x3fff)
      if (t === 'VP8 ') return b.readUInt16LE(26) & 0x3fff
    }
  } catch {}
  return 1000
}

class Img {
  constructor(buf) { this.buf = buf; this.vf = []; this.fmt = 'png'; this.q = 2 }
  resize(a, b) {
    if (typeof a === 'object') this.vf.push(`scale=${Math.min(a.width || 1000, 3000)}:-2:flags=bilinear`)
    else this.vf.push(`scale=${a}:${b}:force_original_aspect_ratio=decrease:flags=bilinear`, `pad=${a}:${b}:(ow-iw)/2:(oh-ih)/2:color=black@0.0`, 'format=rgba')
    return this
  }
  sharpen() { this.vf.push('unsharp=5:5:1.0:5:5:0.0'); return this }
  modulate(o = {}) { if (o.saturation) this.vf.push(`eq=saturation=${o.saturation}`); return this }
  blur(n = 10) { this.vf.push(`gblur=sigma=${n}:steps=1`); return this }
  negate() { this.vf.push('negate'); return this }
  grayscale() { this.vf.push('hue=s=0'); return this }
  webp() { this.fmt = 'webp'; return this }
  png() { this.fmt = 'png'; return this }
  jpeg(o = {}) { this.fmt = 'jpg'; this.q = o.quality >= 90 ? 3 : 6; return this }
  async metadata() { return { width: widthOf(this.buf) } }
  async toBuffer() {
    const w = widthOf(this.buf)
    const vf = []
    if (w > MAX_SIDE) vf.push(`scale=${MAX_SIDE}:-2:flags=bilinear`)   // shrink huge photos before the other steps
    vf.push(...this.vf)
    const args = ['-i', 'pipe:0']
    if (vf.length) args.push('-vf', vf.join(','))
    args.push('-frames:v', '1')
    if (this.fmt === 'webp') args.push('-c:v', 'libwebp', '-lossless', '0', '-q:v', '70', '-compression_level', '2', '-f', 'webp')
    else if (this.fmt === 'jpg') args.push('-c:v', 'mjpeg', '-q:v', String(this.q), '-pix_fmt', 'yuvj420p', '-f', 'image2pipe')
    else args.push('-c:v', 'png', '-compression_level', '3', '-f', 'image2pipe')
    args.push('pipe:1')
    return runPipe(args, this.buf)
  }
}

export const ffmpegSharp = (buf) => new Img(buf)

// Generic helpers for the menu / photo editor (wa-hub.js)
export const ffRun = (args, input) => runPipe(args, input)
/** One ffmpeg video-filter chain over a photo. fmt: 'jpg' | 'png' */
export function ffImage(buf, vf, fmt = 'jpg') {
  const args = ['-i', 'pipe:0', '-vf', `scale='min(iw,${MAX_SIDE})':-2:flags=bilinear,${vf}`, '-frames:v', '1']
  if (fmt === 'png') args.push('-c:v', 'png', '-f', 'image2pipe', 'pipe:1')
  else args.push('-c:v', 'mjpeg', '-q:v', '2', '-pix_fmt', 'yuvj420p', '-f', 'image2pipe', 'pipe:1')
  return runPipe(args, buf)
}
