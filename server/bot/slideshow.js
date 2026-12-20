// TikTok photo post -> one mp4, the way TikTok plays it: photos change every few seconds, the sound plays to its end.
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { fetchFirst, fetchPhotos } from './social.js'

const W = 1080, H = 1920
const SLIDE = 3          // seconds per photo
const ONE_PHOTO = 10     // one photo and no sound
const MAX_SECONDS = 600

function run(cmd, args, ms) {
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] })
    let out = '', err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), ms)
    p.stdout.on('data', (d) => { out += d })
    p.stderr.on('data', (d) => { err = (err + d).slice(-400) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (c) => { clearTimeout(kill); c === 0 ? resolve(out) : reject(new Error(`${cmd}: ${err.trim().split('\n').pop() || 'stopped'}`)) })
  })
}
const ffmpeg = (args, ms) => run('ffmpeg', ['-hide_banner', '-nostdin', '-v', 'error', '-y', ...args], ms)

/** How long the video is: the whole sound, but never shorter than showing every photo once. */
export function planSeconds(photos, sound) {
  const once = photos === 1 ? (sound ? 0 : ONE_PHOTO) : photos * SLIDE
  return Math.min(MAX_SECONDS, Math.max(once, sound || 0, 1))
}

/** Makes dir/media.mp4. images: [[url, backup url, ...]], music: [url]. Returns { file, seconds }. */
export async function makeSlideshow(dir, images, music) {
  const [photos, audio] = await Promise.all([fetchPhotos(images), music.length ? fetchFirst(music, 'audio', 30).catch(() => null) : null])
  if (!photos.length) throw new Error('the photos could not be downloaded')
  if (music.length && !audio) throw new Error('the sound could not be downloaded')   // a silent video would look like a bug
  return renderSlideshow(dir, photos, audio)
}

/** Same, from photos and sound that are already downloaded: photos = [{buf, ext}], audio = {buf, ext} | null. Makes dir/media.mp4. */
export async function renderSlideshow(dir, photos, audio) {
  // each photo once on a 9:16 page, the empty parts filled with the same photo blurred
  for (const [i, p] of photos.entries()) {
    const raw = path.join(dir, `p${i}.${p.ext}`)
    fs.writeFileSync(raw, p.buf)
    await ffmpeg(['-i', raw, '-filter_complex',
      `[0:v]split[a][b];[a]scale=270:480:force_original_aspect_ratio=increase,crop=270:480,gblur=sigma=12,eq=brightness=-0.12,scale=${W}:${H}[bg];` +
      `[b]scale=${W}:${H}:force_original_aspect_ratio=decrease[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2,setsar=1,format=yuvj420p`,
      '-frames:v', '1', '-q:v', '2', path.join(dir, `s${i}.jpg`)], 30_000)
  }
  let sound = 0, snd = null
  if (audio) {
    snd = path.join(dir, 'sound.' + audio.ext)
    fs.writeFileSync(snd, audio.buf)
    sound = +(await run('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', snd], 20_000)).trim() || 0
  }
  const seconds = planSeconds(photos.length, sound)
  const list = []
  const each = photos.length === 1 ? seconds + 2 : SLIDE
  for (let t = 0, i = 0; t < seconds + each; t += each, i++) list.push(`file 's${i % photos.length}.jpg'`, `duration ${each}`)
  fs.writeFileSync(path.join(dir, 'list.txt'), list.join('\n') + '\n')
  const file = path.join(dir, 'media.mp4')
  await ffmpeg(['-f', 'concat', '-safe', '0', '-i', path.join(dir, 'list.txt'),
    ...(snd ? [...(sound < seconds ? ['-stream_loop', '-1'] : []), '-i', snd, '-map', '0:v', '-map', '1:a', '-c:a', 'aac', '-b:a', '192k', '-ar', '44100'] : []),
    '-t', seconds.toFixed(2), '-vf', 'fps=15,format=yuv420p', '-c:v', 'libx264', '-preset', 'veryfast', '-tune', 'stillimage', '-crf', '21', '-g', '45', '-threads', '2',
    '-movflags', '+faststart', file], 80_000)
  for (const n of fs.readdirSync(dir)) if (n !== 'media.mp4') fs.rmSync(path.join(dir, n), { force: true })
  return { file, seconds: Math.round(seconds) }
}
