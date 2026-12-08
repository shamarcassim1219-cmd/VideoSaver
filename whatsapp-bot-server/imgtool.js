// Image tools without the "sharp" package (it cannot be installed on Termux / Android).
// A small stand-in with the same calls the bot uses (resize, webp, png, jpeg, sharpen, blur, ...), run by ffmpeg.
// Install once on the server:  pkg install ffmpeg
import { spawn, spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

export const ffmpegReady = () => {
  try { return spawnSync('ffmpeg', ['-version'], { stdio: 'ignore' }).status === 0 } catch { return false }
}

const run = (cmd, args) => new Promise((resolve, reject) => {
  const p = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] })
  let out = '', err = ''
  p.stdout.on('data', (d) => { out += d })
  p.stderr.on('data', (d) => { err += d })
  p.on('error', reject)
  p.on('close', (code) => code === 0 ? resolve(out) : reject(new Error('ffmpeg: ' + err.slice(-300))))
})

class Img {
  constructor(buf) { this.buf = buf; this.vf = []; this.fmt = 'png'; this.q = 2 }
  resize(a, b, o) {
    if (typeof a === 'object') this.vf.push(`scale=${Math.min(a.width || 1000, 4096)}:-2:flags=lanczos`)
    else this.vf.push(`scale=${a}:${b}:force_original_aspect_ratio=decrease`, `pad=${a}:${b}:(ow-iw)/2:(oh-ih)/2:color=black@0.0`, 'format=rgba')
    return this
  }
  sharpen() { this.vf.push('unsharp=5:5:1.0:5:5:0.0'); return this }
  modulate(o = {}) { if (o.saturation) this.vf.push(`eq=saturation=${o.saturation}`); return this }
  blur(n = 10) { this.vf.push(`gblur=sigma=${n}`); return this }
  negate() { this.vf.push('negate'); return this }
  grayscale() { this.vf.push('hue=s=0'); return this }
  webp() { this.fmt = 'webp'; return this }
  png() { this.fmt = 'png'; return this }
  jpeg(o = {}) { this.fmt = 'jpg'; this.q = o.quality >= 90 ? 2 : 5; return this }
  async metadata() {
    const f = tmp('in')
    fs.writeFileSync(f, this.buf)
    try {
      const w = await run('ffprobe', ['-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width', '-of', 'csv=p=0', f])
      return { width: parseInt(w, 10) || 1000 }
    } catch { return { width: 1000 } } finally { fs.rmSync(f, { force: true }) }
  }
  async toBuffer() {
    const fin = tmp('in'), fout = tmp('out') + '.' + this.fmt
    fs.writeFileSync(fin, this.buf)
    try {
      const args = ['-y', '-v', 'error', '-i', fin]
      if (this.vf.length) args.push('-vf', this.vf.join(','))
      if (this.fmt === 'webp') args.push('-c:v', 'libwebp', '-lossless', '0', '-q:v', '80')
      else if (this.fmt === 'jpg') args.push('-q:v', String(this.q))
      args.push('-frames:v', '1', fout)
      await run('ffmpeg', args)
      return fs.readFileSync(fout)
    } finally { fs.rmSync(fin, { force: true }); fs.rmSync(fout, { force: true }) }
  }
}

const tmp = (n) => path.join(os.tmpdir(), `vidro_${n}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`)
export const ffmpegSharp = (buf) => new Img(buf)
