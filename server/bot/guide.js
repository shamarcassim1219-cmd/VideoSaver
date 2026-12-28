// =====================================================================
//  The "How to install" video on zanebot.online/iphone. It is chosen, cut and cropped in Shamar; the work itself is done here by
//  ffmpeg. The original stays, so it can be cut again without sending it a second time.
//  Data: <data dir>/guide/  guide.json, src (the original), strip.jpg (12 small pictures of it, for the cutter), <id>-hi.mp4, <id>-lo.mp4, <id>.jpg
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'

const MAX = 700 * 1024 * 1024, CHUNK = 8 * 1024 * 1024, MAX_SECS = 45 * 60
let dir = '', st = { video: null, src: null, on: true }
let job = null            // { pct, error } while (and after) a video is made
let child = null, sending = false
const f = (n) => path.join(dir, n)
const save = () => { fs.writeFileSync(f('guide.json.tmp'), JSON.stringify(st), { mode: 0o600 }); fs.renameSync(f('guide.json.tmp'), f('guide.json')) }
const gone = (n) => { try { fs.unlinkSync(f(n)) } catch {} }

export function initGuide(dataDir) {
  dir = path.join(dataDir, 'guide')
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  try { st = { ...st, ...JSON.parse(fs.readFileSync(f('guide.json'), 'utf8')) } } catch { /* first run */ }
  if (st.src && !fs.existsSync(f('src'))) st.src = null
  sweep()
}
/** Files of a video that is not shown any more, and what a broken start left behind. */
function sweep() {
  const keep = new Set(['guide.json', ...(st.src ? ['src', 'strip.jpg'] : []), ...(st.video ? st.video.files.map((x) => x.n).concat(st.video.cover) : [])])
  try { for (const n of fs.readdirSync(dir)) if (!keep.has(n) && !(n === 'up' && Date.now() - fs.statSync(f(n)).mtimeMs < 86400_000)) gone(n) } catch {}
}

const run = (cmd, args, onLine, ms, main = false) => new Promise((ok, no) => {
  const p = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] })
  if (main) child = p
  let out = '', err = ''
  p.stdout.on('data', (d) => { d = String(d); if (onLine) onLine(d); else out += d })
  p.stderr.on('data', (d) => { err = (err + d).slice(-600) })
  const t = setTimeout(() => p.kill('SIGKILL'), ms)
  p.on('error', (e) => { clearTimeout(t); no(e) })
  p.on('close', (c) => { clearTimeout(t); if (child === p) child = null; c === 0 ? ok(out) : no(new Error(err.trim().split('\n').at(-1) || 'ffmpeg ' + c)) })
})
/** Only real videos: the kind is read from the first bytes and told to ffmpeg, so a list file can never open other files. */
function kindOf(file) {
  const b = Buffer.alloc(16), h = fs.openSync(file, 'r')
  try { fs.readSync(h, b, 0, 16, 0) } finally { fs.closeSync(h) }
  return b.toString('latin1', 4, 8) === 'ftyp' ? 'mov' : b.readUInt32BE(0) === 0x1a45dfa3 ? 'matroska' : ''
}
async function look(file) {
  const kind = kindOf(file)
  if (!kind) return null
  const j = JSON.parse(await run('ffprobe', ['-v', 'error', '-protocol_whitelist', 'file', '-f', kind, '-show_entries', 'format=duration:stream=codec_type,width,height,duration:stream_side_data=rotation:stream_tags=rotate', '-of', 'json', file], null, 30_000))
  const v = (j.streams || []).find((s) => s.codec_type === 'video'), secs = +j.format?.duration || +v?.duration || 0
  if (!v || !v.width || !(secs > 0.5)) return null
  const turn = Math.abs(Math.round(+(v.side_data_list?.find((x) => x.rotation != null)?.rotation ?? v.tags?.rotate ?? 0))) % 180 === 90
  return { kind, w: turn ? v.height : v.width, h: turn ? v.width : v.height, secs: Math.round(secs * 100) / 100, sound: (j.streams || []).some((s) => s.codec_type === 'audio'), size: fs.statSync(file).size }
}

/** 12 small pictures in a row, from the whole length: what the cutter in Shamar shows. */
async function strip(src) {
  const out = f('strip.jpg.tmp.jpg')
  try {
    await run('nice', ['-n', '15', 'ffmpeg', '-hide_banner', '-nostdin', '-v', 'error', '-y', '-protocol_whitelist', 'file,pipe', ...(src.secs > 90 ? ['-skip_frame', 'nokey'] : []), '-f', src.kind, '-i', f('src'), '-frames:v', '1', '-map', '0:v:0', '-vf', `fps=${(12 / src.secs).toFixed(6)}:start_time=0,scale=-2:120,tile=12x1`, '-q:v', '5', out], () => {}, 10 * 60_000)
    fs.renameSync(out, f('strip.jpg'))
  } catch (e) { console.log('[guide] strip: ' + String(e?.message).slice(0, 120)); gone('strip.jpg.tmp.jpg') }
}
const num = (v, lo, hi, d) => { const n = +v; return v != null && v !== '' && Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : d }
/** What Shamar chose, made safe. The crop is in parts of the picture (0 to 1), after turning. */
export function editOf(e, src) {
  e = e && typeof e === 'object' ? e : {}
  const from = num(e.from, 0, Math.max(0, src.secs - 0.5), 0), to = num(e.to, from + 0.5, src.secs, src.secs)
  const turn = [0, 90, 180, 270].includes(+e.turn) ? +e.turn : 0
  const x = num(e.crop?.x, 0, 0.95, 0), y = num(e.crop?.y, 0, 0.95, 0), w = num(e.crop?.w, 0.05, 1 - x, 1 - x), h = num(e.crop?.h, 0.05, 1 - y, 1 - y)
  return { from, to, turn, mute: e.mute === true, cover: num(e.cover, from, Math.max(from, to - 0.1), Math.min(to - 0.1, from + 1)), crop: { x, y, w, h } }
}
const picture = (e, side) => [
  ...(e.turn === 90 ? ['transpose=1'] : e.turn === 270 ? ['transpose=2'] : e.turn === 180 ? ['hflip', 'vflip'] : []),
  ...(e.crop.w < 0.999 || e.crop.h < 0.999 ? [`crop=iw*${e.crop.w.toFixed(5)}:ih*${e.crop.h.toFixed(5)}:iw*${e.crop.x.toFixed(5)}:ih*${e.crop.y.toFixed(5)}`] : []),
  `scale='if(gte(iw,ih),min(${side},iw),-2)':'if(gte(iw,ih),-2,min(${side},ih))'`, 'scale=trunc(iw/2)*2:trunc(ih/2)*2', 'setsar=1', 'format=yuv420p'
].join(',')

async function make(edit, title) {
  const src = st.src, e = editOf(edit, src), id = crypto.randomBytes(6).toString('hex'), secs = e.to - e.from
  job = { pct: 0, error: '' }
  const base = ['-n', '15', 'ffmpeg', '-hide_banner', '-nostdin', '-v', 'error', '-y', '-protocol_whitelist', 'file,pipe', '-f', src.kind]
  try {
    const files = []
    // clear, and a small one for slow internet
    for (const [q, side, crf, rate, sound, from, part] of [['hi', 1920, 23, '3500k', '128k', 0, 75], ['lo', 854, 27, '700k', '64k', 75, 24]]) {
      const n = `${id}-${q}.mp4`
      await run('nice', [...base, '-ss', e.from.toFixed(3), '-t', secs.toFixed(3), '-i', f('src'), '-map', '0:v:0', ...(e.mute || !src.sound ? [] : ['-map', '0:a:0?']), '-map_metadata', '-1', '-sn', '-dn', '-vf', picture(e, side), '-fpsmax', '30',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', String(crf), '-maxrate', rate, '-bufsize', '6M', '-g', '60', '-threads', '3', ...(e.mute || !src.sound ? ['-an'] : ['-c:a', 'aac', '-b:a', sound, '-ac', '2']),
        '-movflags', '+faststart', '-progress', 'pipe:1', f(n)],
      (l) => { const m = /out_time_us=(\d+)/.exec(l); if (m && job) job.pct = Math.min(99, Math.round(from + part * Math.min(1, +m[1] / 1e6 / secs))) }, 3 * 3600_000, true)
      const p = await look(f(n))
      if (!p) throw new Error('empty')
      files.push({ n, q: Math.min(p.w, p.h), w: p.w, h: p.h, size: p.size, secs: p.secs })
    }
    await run('nice', [...base, '-ss', e.cover.toFixed(3), '-i', f('src'), '-frames:v', '1', '-map_metadata', '-1', '-vf', picture(e, 1280), '-q:v', '4', f(id + '.jpg')], () => {}, 60_000)
    st.video = { id, title, w: files[0].w, h: files[0].h, secs: files[0].secs, files: files.map(({ n, q, size }) => ({ n, q, size })), cover: id + '.jpg', edit: e, at: Date.now() }
    st.on = true
    save()
    job = null
  } catch (x) {
    console.log('[guide] ' + String(x?.message || x).slice(0, 200))
    job = { pct: 0, error: 'This video could not be made. Try another one.' }
  }
  sweep()
}

/** For the website: the video, or nothing. */
const shownAs = (base) => ({
    id: st.video.id, title: st.video.title, w: st.video.w, h: st.video.h, secs: st.video.secs, cover: `${base}/guide/${st.video.cover}`,
    files: st.video.files.map((x) => ({ q: x.q, url: `${base}/guide/${x.n}`, size: x.size }))
})
export const guidePublic = (base) => ({ ok: true, video: st.on && st.video ? shownAs(base) : null })

/** Sends a file from the disk; players ask for parts of it. */
function sendFile(req, res, file, mime, cache) {
  let size = 0
  try { size = fs.statSync(file).size } catch { res.writeHead(404); return res.end() }
  const m = /^bytes=(\d*)-(\d*)$/.exec(String(req.headers.range || ''))
  let from = 0, to = size - 1, code = 200
  if (m && (m[1] || m[2])) {
    from = m[1] ? +m[1] : Math.max(0, size - +m[2]); to = m[1] && m[2] ? Math.min(+m[2], size - 1) : size - 1
    if (from > to || from >= size) { res.writeHead(416, { 'Content-Range': `bytes */${size}` }); return res.end() }
    code = 206
  }
  res.writeHead(code, { 'Content-Type': mime, 'Content-Length': to - from + 1, 'Accept-Ranges': 'bytes', 'Cache-Control': cache, 'X-Content-Type-Options': 'nosniff', 'Cross-Origin-Resource-Policy': 'cross-origin', ...(code === 206 ? { 'Content-Range': `bytes ${from}-${to}/${size}` } : {}) })
  if (req.method === 'HEAD') return res.end()
  const s = fs.createReadStream(file, { start: from, end: to })
  s.on('error', () => res.destroy())
  res.on('close', () => s.destroy())
  s.pipe(res)
}
/** /guide/<file>: only the files of the video that is shown now. */
export function guideFile(req, res, url) {
  const n = url.pathname.slice('/guide/'.length), v = st.on && st.video
  if (!['GET', 'HEAD'].includes(req.method) || !v || ![v.cover, ...v.files.map((x) => x.n)].includes(n)) { res.writeHead(404, { 'Cache-Control': 'no-store' }); return res.end() }
  return sendFile(req, res, f(n), n.endsWith('.jpg') ? 'image/jpeg' : 'video/mp4', 'public, max-age=604800, immutable')
}

const state = (base) => ({ ok: true, on: st.on, video: st.video ? { ...shownAs(base), edit:   // also while it is switched off: Shamar shows it then too
     st.video.edit, at: st.video.at } : null, src: st.src, job })
export async function guideAdmin(req, res, url, { send, readBody, readFile, base }) {
  const p = url.pathname
  if (p === '/admin/guide/src') return st.src ? sendFile(req, res, f('src'), st.src.kind === 'mov' ? 'video/mp4' : 'video/webm', 'private, no-store') : send(res, 404, { error: 'not_found' })
  if (p === '/admin/guide/strip') return sendFile(req, res, f('strip.jpg'), 'image/jpeg', 'private, no-store')
  if (p === '/admin/guide/upload') {   // the original, piece by piece: after a lost line it goes on from where it was
    if (req.method !== 'POST') return send(res, 405, { error: 'method' })
    if (job && !job.error) return send(res, 409, { error: 'busy', message: 'A video is being made. Wait until it is ready.' })
    if (sending) return send(res, 409, { error: 'busy', message: 'Another part is still coming in. Try again.' })
    sending = true
    try {
      const from = Math.max(0, Math.floor(+url.searchParams.get('from') || 0)), part = await readFile(req, CHUNK)
      if (from === 0) fs.writeFileSync(f('up'), '', { mode: 0o600 })
      let size = 0
      try { size = fs.statSync(f('up')).size } catch {}
      if (from !== size) return send(res, 200, { ok: true, size })
      if (!part.length) return send(res, 400, { error: 'empty', message: 'The line broke. Trying again.' })
      if (size + part.length > MAX) { gone('up'); return send(res, 413, { error: 'too_big', message: 'The video is too big (700 MB at most).' }) }
      fs.appendFileSync(f('up'), part)
      return send(res, 200, { ok: true, size: size + part.length })
    } finally { sending = false }
  }
  if (req.method !== 'POST') return send(res, 200, state(base))
  const b = await readBody(req, 20_000), act = String(b.act || '')
  if (act === 'uploaded') {
    let v = null
    try { if (fs.statSync(f('up')).size !== +b.size) return send(res, 400, { error: 'size', message: 'The video did not arrive completely. Send it again.' }); v = await look(f('up')) } catch { v = null }
    if (!v || v.secs > MAX_SECS) { gone('up'); return send(res, 400, { error: 'bad_file', message: v ? 'The video is too long.' : 'This file is not a video that can be used.' }) }
    fs.renameSync(f('up'), f('src')); st.src = { ...v, id: crypto.randomBytes(4).toString('hex') }; save()
    gone('strip.jpg'); strip(st.src)
  } else if (act === 'make') {
    if (!st.src) return send(res, 400, { error: 'no_video', message: 'Choose a video first.' })
    if (job && !job.error) return send(res, 409, { error: 'busy', message: 'A video is being made. Wait until it is ready.' })
    make(b.edit, String(b.title || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, 100))
  } else if (act === 'title') { if (st.video) { st.video.title = String(b.title || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, 100); save() } }
  else if (act === 'on') { st.on = b.on !== false; save() }
  else if (act === 'stop') { child?.kill('SIGKILL') }
  else if (act === 'delete') { child?.kill('SIGKILL'); st = { video: null, src: null, on: true }; job = null; save(); sweep() }
  else return send(res, 400, { error: 'bad_act' })
  return send(res, 200, state(base))
}
