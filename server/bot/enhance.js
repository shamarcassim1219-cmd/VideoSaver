// .hd / .enhance: makes a small or blurred photo clear with a trained model (Real-ESRGAN, see models/README.txt).
// A blurred photo holds less than its size says: first it is made as small as it can be without losing anything, and then the
// model draws it four times as big. That is what takes the blur away; making a blurred photo "sharper" at its own size does not.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { spawn } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
const PY = process.env.ENHANCE_PYTHON || (process.env.GALLERYDL_PATH ? path.join(path.dirname(process.env.GALLERYDL_PATH), 'python') : 'python3')
const FAST = path.join(HERE, 'models', 'general.onnx')
const BEST = process.env.ENHANCE_MODEL || path.join(HERE, '..', 'tools', 'models', 'x4plus.onnx')
const CUT = process.env.CUTOUT_MODEL || path.join(path.dirname(BEST), 'cutout.onnx')
const THREADS = Math.max(1, Math.min(4, os.cpus().length - 1))
const BEST_PIXELS = +process.env.ENHANCE_PIXELS || 110_000   // the big model takes about 10 seconds for this many on 4 processors
const FAST_PIXELS = 700_000
const MAX_OUT = 2560

function run(cmd, args, input, ms) {
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { stdio: ['pipe', 'pipe', 'pipe'] }), out = []
    let err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), ms)
    p.stdout.on('data', (d) => out.push(d))
    p.stderr.on('data', (d) => { err = (err + d).slice(-300) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (c) => { clearTimeout(kill); c === 0 ? resolve(Buffer.concat(out)) : reject(new Error(err.trim().split('\n').pop() || 'stopped')) })
    p.stdin.on('error', () => {})
    p.stdin.end(input)
  })
}
const ff = (args, input, ms = 40_000) => run('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', ...args], input, ms)

/** The photo as plain pixels: { w, h, data } (RGB). */
async function open(buf) {
  const sharp = (await import('sharp').catch(() => null))?.default
  if (sharp) {
    const { data, info } = await sharp(buf, { limitInputPixels: 60_000_000 }).rotate().flatten({ background: '#ffffff' }).resize({ width: MAX_OUT, height: MAX_OUT, fit: 'inside', withoutEnlargement: true }).toColourspace('srgb').removeAlpha().raw().toBuffer({ resolveWithObject: true })
    return { w: info.width, h: info.height, data }
  }
  const ppm = await ff(['-i', 'pipe:0', '-frames:v', '1', '-vf', `scale='min(iw,${MAX_OUT})':'min(ih,${MAX_OUT})':force_original_aspect_ratio=decrease`, '-pix_fmt', 'rgb24', '-c:v', 'ppm', '-f', 'image2pipe', 'pipe:1'], buf)
  const m = /^P6\s(\d+)\s(\d+)\s255\s/.exec(ppm.subarray(0, 40).toString('latin1'))
  if (!m) throw new Error('not a photo')
  return { w: +m[1], h: +m[2], data: ppm.subarray(m[0].length) }
}
const scale = (im, w, h, flags) => ff(['-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${im.w}x${im.h}`, '-i', 'pipe:0', '-vf', `scale=${w}:${h}:flags=${flags}`, '-pix_fmt', 'rgb24', '-f', 'rawvideo', 'pipe:1'], im.data)

/** How many times smaller the photo can be without losing anything that is really in it (1 = it is sharp). */
export async function blurOf(im) {
  const g = (d) => { const o = new Float32Array(im.w * im.h); for (let i = 0; i < o.length; i++) o[i] = d[i * 3] * 0.3 + d[i * 3 + 1] * 0.59 + d[i * 3 + 2] * 0.11; return o }
  const a = g(im.data)
  let best = 1
  for (const d of [1.5, 2, 2.5, 3]) {   // never smaller than a third: small faces would turn into other faces
    const w = Math.max(16, Math.round(im.w / d)), h = Math.max(16, Math.round(im.h / d))
    const b = g(await scale({ w, h, data: await scale(im, w, h, 'area') }, im.w, im.h, 'bicubic'))
    // the difference, square by square (16 x 16): the parts that lose most decide, an empty wall says nothing
    const loss = []
    for (let y = 0; y + 16 <= im.h; y += 16) {
      for (let x = 0; x + 16 <= im.w; x += 16) {
        let s = 0
        for (let j = y; j < y + 16; j++) for (let i = x, k = j * im.w + x; i < x + 16; i++, k++) { const v = a[k] - b[k]; s += v * v }
        loss.push(Math.sqrt(s / 256))
      }
    }
    if (!loss.length) break
    loss.sort((p, q) => p - q)
    const v = loss[Math.floor(loss.length * 0.94)]
    if (process.env.ENHANCE_DEBUG) console.log('blur', d, v.toFixed(2))
    if (v > 5) break
    best = d
  }
  return best
}

let line = Promise.resolve(), waiting = 0
/** One photo at a time: more people wait in a line (busy after 6). */
function queue(fn) {
  if (waiting >= 6) return Promise.reject(new Error('busy'))
  waiting++
  const job = line.then(fn).finally(() => { waiting-- })
  line = job.catch(() => {})
  return job
}
/** A clear JPEG of the photo. */
export const enhance = (buf) => queue(() => work(buf))
export const canCut = () => fs.existsSync(CUT)
/** The photo without its background: a PNG that can be seen through. */
export const cutout = (buf) => queue(async () => {
  const im = await open(buf)
  if (im.w < 8 || im.h < 8) throw new Error('too small')
  const mask = await run('nice', ['-n', '12', PY, path.join(HERE, 'enhance.py'), 'cut', CUT, String(THREADS)], await scale(im, 320, 320, 'area'), 60_000)
  const a = await ff(['-f', 'rawvideo', '-pix_fmt', 'gray', '-s', '320x320', '-i', 'pipe:0', '-vf', `scale=${im.w}:${im.h}:flags=bicubic`, '-pix_fmt', 'gray', '-f', 'rawvideo', 'pipe:1'], mask)
  const n = im.w * im.h, px = Buffer.allocUnsafe(n * 4)
  let seen = 0
  for (let i = 0, j = 0, k = 0; i < n; i++, j += 3, k += 4) { px[k] = im.data[j]; px[k + 1] = im.data[j + 1]; px[k + 2] = im.data[j + 2]; px[k + 3] = a[i]; if (a[i] > 127) seen++ }
  if (seen < n * 0.005) throw new Error('nothing found')
  return ff(['-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', `${im.w}x${im.h}`, '-i', 'pipe:0', '-frames:v', '1', '-c:v', 'png', '-f', 'image2pipe', 'pipe:1'], px)
})
async function work(buf) {
  const im = await open(buf)
  if (im.w < 8 || im.h < 8) throw new Error('too small')
  const best = fs.existsSync(BEST), px = im.w * im.h
  const d = await blurOf(im)
  // a photo that is sharp and big keeps its own detail: the small model cleans it without shrinking it first
  const big = !best || px / (d * d) > BEST_PIXELS * 1.35
  const by = Math.max(d, Math.sqrt(px / (big ? FAST_PIXELS : BEST_PIXELS)), 1)
  const w = Math.max(8, Math.round(im.w / by)), h = Math.max(8, Math.round(im.h / by))
  const small = by > 1.01 ? await scale(im, w, h, 'area') : im.data
  const out = await run('nice', ['-n', '12', PY, path.join(HERE, 'enhance.py'), big ? FAST : BEST, String(w), String(h), String(THREADS)], small, 150_000)
  const k = Math.min(1, MAX_OUT / (Math.max(w, h) * 4))
  return ff(['-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${w * 4}x${h * 4}`, '-i', 'pipe:0', '-vf', `scale=${Math.round((w * 4 * k) / 2) * 2}:${Math.round((h * 4 * k) / 2) * 2}:flags=lanczos,eq=saturation=1.05`,
    '-frames:v', '1', '-c:v', 'mjpeg', '-q:v', '2', '-pix_fmt', 'yuvj444p', '-f', 'image2pipe', 'pipe:1'], out)
}
