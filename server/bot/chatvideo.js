// Chat to video: the phone draws the pictures of the chat (so every letter and emoji looks right), this makes one MP4 of them
// with a soft "pop" for every message. Nothing is kept: the pictures and the video are deleted right away.
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { spawn } from 'node:child_process'

export const FRAME_W = 720, FRAME_H = 1280
const MAX_FRAMES = 90, MAX_STEPS = 400, MAX_MS = 60_000, MAX_POPS = 40
const FFMPEG = process.env.FFMPEG_PATH || 'ffmpeg'
export const CV_TEXT = {
  bad: 'The video could not be made. Pick the messages again.',
  long: 'That is too long. Pick fewer messages (up to 60 seconds).',
  busy: 'Another video is being made. Try again in a moment.',
  no_ffmpeg: 'Videos cannot be made right now. Try again later.'
}
const err = (c) => Object.assign(new Error(c), { cv: c })

export const run = (args, ms = 100_000) => new Promise((resolve, reject) => {
  const p = spawn(FFMPEG, ['-hide_banner', '-loglevel', 'error', '-nostdin', '-y', ...args], { stdio: ['ignore', 'ignore', 'pipe'] })
  let e = ''
  const t = setTimeout(() => p.kill('SIGKILL'), ms)
  p.stderr.on('data', (d) => { e = (e + d).slice(-400) })
  p.on('error', (x) => { clearTimeout(t); reject(x.code === 'ENOENT' ? err('no_ffmpeg') : x) })
  p.on('close', (c) => { clearTimeout(t); c === 0 ? resolve() : reject(new Error('ffmpeg ' + e.trim().split('\n')[0])) })
})

/** A PNG of exactly the agreed size: anything else (also a small file that unpacks into a huge picture) is refused. */
const okPng = (b) => b.length > 100 && b.length < 1_500_000 && b.slice(0, 8).toString('hex') === '89504e470d0a1a0a' && b.slice(12, 16).toString() === 'IHDR' && b.readUInt32BE(16) === FRAME_W && b.readUInt32BE(20) === FRAME_H

let running = 0
const busyFor = new Set()
/** frames = PNGs (base64), steps = [[frame, milliseconds, 0 | 1 = pop (theirs) | 2 = pop (mine)]]. Returns the MP4. */
export async function makeChatVideo({ who, frames, steps, sound = true }) {
  if (!Array.isArray(frames) || !frames.length || frames.length > MAX_FRAMES || !Array.isArray(steps) || !steps.length || steps.length > MAX_STEPS) throw err('bad')
  const clean = steps.map((s) => [Math.trunc(Number(s?.[0])), Math.round(Number(s?.[1])), Number(s?.[2]) || 0])
  if (clean.some(([f, ms]) => !(f >= 0 && f < frames.length) || !(ms >= 40 && ms <= 8000))) throw err('bad')
  const total = clean.reduce((a, s) => a + s[1], 0)
  if (total > MAX_MS) throw err('long')
  if (busyFor.has(who) || running >= 2) throw err('busy')
  busyFor.add(who); running++
  let dir = ''
  try {
    dir = await fs.mkdtemp(path.join(os.tmpdir(), 'chatvid-'))
    for (let i = 0; i < frames.length; i++) {
      const b = Buffer.from(String(frames[i] || ''), 'base64')
      if (!okPng(b)) throw err('bad')
      await fs.writeFile(path.join(dir, i + '.png'), b)
    }
    // the last picture is named twice: the concat reader ignores the length of the last entry
    const last = clean[clean.length - 1][0]
    await fs.writeFile(path.join(dir, 'list.txt'), 'ffconcat version 1.0\n' + clean.map(([f, ms]) => `file '${f}.png'\nduration ${(ms / 1000).toFixed(3)}\n`).join('') + `file '${last}.png'\n`)
    const pops = []
    let at = 0
    for (const [, ms, pop] of clean) { if (sound !== false && pop && pops.length < MAX_POPS) pops.push([at, pop === 2 ? 1 : 0]); at += ms }
    const secs = (total / 1000).toFixed(3)
    // two short soft tones: a lower one for theirs, a higher one for mine
    const tone = (hz) => `aevalsrc='0.5*sin(2*PI*(${hz}+${hz}*t*4)*t)*exp(-t*38)':d=0.18:s=48000`
    const args = ['-f', 'concat', '-safe', '0', '-i', path.join(dir, 'list.txt'), '-f', 'lavfi', '-t', secs, '-i', 'anullsrc=r=48000:cl=mono']
    let graph = '[0:v]fps=30,format=yuv420p,setsar=1[v]'
    pops.forEach(([t, mine], i) => { graph += `;${tone(mine ? 760 : 520)}[t${i}];[t${i}]adelay=${t}:all=1[p${i}]` })
    graph += pops.length ? `;[1:a]${pops.map((_, i) => `[p${i}]`).join('')}amix=inputs=${pops.length + 1}:duration=first:normalize=0,alimiter=limit=0.9[a]` : ';[1:a]anull[a]'
    const out = path.join(dir, 'out.mp4')
    await run([...args, '-filter_complex', graph, '-map', '[v]', '-map', '[a]', '-t', secs, '-c:v', 'libx264', '-preset', 'veryfast', '-tune', 'stillimage', '-crf', '20', '-c:a', 'aac', '-b:a', '96k', '-movflags', '+faststart', out])
    return await fs.readFile(out)
  } finally {
    busyFor.delete(who); running--
    if (dir) await fs.rm(dir, { recursive: true, force: true }).catch(() => {})
  }
}
