// Voice changer: a recording in, the same recording in another voice out. Made-up voices only, never a copy of a real person.
// Nothing is kept. (The live call will use the same settings.)
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { run } from './chatvideo.js'

const pitch = (x) => `asetrate=${Math.round(48000 * x)},aresample=48000,atempo=${(1 / x).toFixed(4)}`
export const VOICES = {
  girl: ['Girl', `highpass=f=120,${pitch(1.34)},equalizer=f=3200:t=q:w=1.2:g=3`],
  boy: ['Boy', `${pitch(1.14)},equalizer=f=2200:t=q:w=1.2:g=2`],
  uncle: ['Uncle', `${pitch(0.82)},equalizer=f=160:t=q:w=1:g=4`],
  kid: ['Kid', `highpass=f=180,${pitch(1.58)}`],
  giant: ['Giant', `${pitch(0.64)},equalizer=f=110:t=q:w=1:g=5`],
  robot: ['Robot', "afftfilt=real='hypot(re,im)*sin(0)':imag='hypot(re,im)*cos(0)':win_size=512:overlap=0.75"]
}
export const VOICE_MAX_SECS = 30
let running = 0
export async function changeVoice(input, voice) {
  const v = Object.hasOwn(VOICES, voice) ? VOICES[voice] : null
  if (!v || !Buffer.isBuffer(input) || input.length < 100 || input.length > 4_000_000) throw new Error('bad')
  if (running >= 3) throw new Error('busy')
  running++
  let dir = ''
  try {
    dir = await fs.mkdtemp(path.join(os.tmpdir(), 'voicefx-'))
    const src = path.join(dir, 'in'), out = path.join(dir, 'out.m4a')
    await fs.writeFile(src, input)
    await run(['-t', String(VOICE_MAX_SECS), '-i', src, '-vn', '-ac', '1', '-af', `aresample=48000,${v[1]},alimiter=limit=0.95`, '-c:a', 'aac', '-b:a', '96k', out], 40_000)
    return await fs.readFile(out)
  } finally {
    running--
    if (dir) await fs.rm(dir, { recursive: true, force: true }).catch(() => {})
  }
}

/** A recording as Telegram wants its voice messages (ogg / opus). */
export async function toOgg(input) {
  if (!Buffer.isBuffer(input) || input.length < 100 || input.length > 12_000_000) throw new Error('bad')
  if (running >= 6) throw new Error('busy')
  running++
  let dir = ''
  try {
    dir = await fs.mkdtemp(path.join(os.tmpdir(), 'voicefx-'))
    const src = path.join(dir, 'in'), out = path.join(dir, 'out.ogg')
    await fs.writeFile(src, input)
    await run(['-t', '600', '-i', src, '-vn', '-ac', '1', '-ar', '48000', '-c:a', 'libopus', '-b:a', '32k', '-application', 'voip', out], 60_000)
    return await fs.readFile(out)
  } finally {
    running--
    if (dir) await fs.rm(dir, { recursive: true, force: true }).catch(() => {})
  }
}
