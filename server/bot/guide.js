// =====================================================================
//  Videos that are chosen, cut and cropped in Shamar. Two places use it, each with its own folder:
//    guide   the one "How to install" video on zanebot.online/iphone
//    howto   the list under Settings > How to use in the app: every video has a title, a text and its own thumbnail
//  The work itself is done here by ffmpeg. The original of the "How to install" video stays, so it can be cut again without
//  sending it a second time; in the list one is cut again from its clear file.
//  Data: <data dir>/guide/ and <data dir>/howto/  guide.json, src (the original), strip.jpg (12 small pictures of it, for the cutter), <id>-hi.mp4, <id>-lo.mp4, <id>.jpg
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'

const MAX = 700 * 1024 * 1024, CHUNK = 8 * 1024 * 1024, MAX_SECS = 45 * 60
const line = (t, most) => String(t || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, most)
const words = (t, most) => String(t || '').replace(/\r/g, '').replace(/[\u0000-\u0009\u000b-\u001f]/g, ' ').replace(/\n{3,}/g, '\n\n').trim().slice(0, most)
const run = (cmd, args, onLine, ms, main = null) => new Promise((ok, no) => {
  const p = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] })
  main?.(p)
  let out = '', err = ''
  p.stdout.on('data', (d) => { d = String(d); if (onLine) onLine(d); else out += d })
  p.stderr.on('data', (d) => { err = (err + d).slice(-600) })
  const t = setTimeout(() => p.kill('SIGKILL'), ms)
  p.on('error', (e) => { clearTimeout(t); no(e) })
  p.on('close', (c) => { clearTimeout(t); main?.(null); c === 0 ? ok(out) : no(new Error(err.trim().split('\n').at(-1) || 'ffmpeg ' + c)) })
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

/** One place for videos. [many] = a list (How to use), otherwise one video (How to install). */
function studio(name, many = false) {
  let dir = '', st = { video: null, list: [], src: null, on: true }
  let job = null            // { pct, error, id } while (and after) a video is made
  let child = null, sending = false, work = ''   // work: the name of the files that are being made now
  const f = (n) => path.join(dir, n), DB = 'guide.json', MOST = 60
  const save = () => { fs.writeFileSync(f(DB + '.tmp'), JSON.stringify(st), { mode: 0o600 }); fs.renameSync(f(DB + '.tmp'), f(DB)) }
  const gone = (n) => { try { fs.unlinkSync(f(n)) } catch {} }
  const all = () => (many ? st.list : st.video ? [st.video] : [])
  const main = (p) => { child = p }
  const code = () => crypto.randomBytes(6).toString('hex')
  const fresh = new Set()   // files that are being written at this moment: the broom leaves them
  const busy = () => !!job && !job.error

  function init(dataDir) {
    dir = path.join(dataDir, name)
    fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
    try { st = { ...st, ...JSON.parse(fs.readFileSync(f(DB), 'utf8')) } } catch { /* first run */ }
    if (!Array.isArray(st.list)) st.list = []
    if (st.src && !fs.existsSync(f('src'))) st.src = null
    sweep()
  }
  /** Files of a video that is not shown any more, and what a broken start left behind. */
  function sweep() {
    const keep = new Set([DB, ...(st.src ? ['src', 'strip.jpg', 'strip.jpg.tmp.jpg'] : []), ...all().flatMap((v) => [...v.files.map((x) => x.n), v.cover])])
    try { for (const n of fs.readdirSync(dir)) if (!keep.has(n) && !fresh.has(n) && !(work && n.startsWith(work)) && !(n === 'up' && Date.now() - fs.statSync(f(n)).mtimeMs < 86400_000)) gone(n) } catch {}
  }

  /** 12 small pictures in a row, from the whole length: what the cutter in Shamar shows. */
  async function strip(src) {
    const out = f('strip.jpg.tmp.jpg')
    try {
      await run('nice', ['-n', '15', 'ffmpeg', '-hide_banner', '-nostdin', '-v', 'error', '-y', '-protocol_whitelist', 'file,pipe', ...(src.secs > 90 ? ['-skip_frame', 'nokey'] : []), '-f', src.kind, '-i', f('src'), '-frames:v', '1', '-map', '0:v:0', '-vf', `fps=${(12 / src.secs).toFixed(6)}:start_time=0,scale=-2:120,tile=12x1`, '-q:v', '5', out], () => {}, 10 * 60_000)
      if (st.src?.id === src.id) fs.renameSync(out, f('strip.jpg')); else gone('strip.jpg.tmp.jpg')
    } catch (e) { console.log(`[${name}] strip: ` + String(e?.message).slice(0, 120)); gone('strip.jpg.tmp.jpg') }
  }
  /** One picture out of a video, as its thumbnail. */
  const still = async (file, kind, sec, e, out) => run('nice', ['-n', '15', 'ffmpeg', '-hide_banner', '-nostdin', '-v', 'error', '-y', '-protocol_whitelist', 'file,pipe', '-f', kind, '-ss', sec.toFixed(3), '-i', f(file), '-frames:v', '1', '-map_metadata', '-1', '-vf', picture(e, 1280), '-q:v', '4', f(out)], () => {}, 60_000)
  const PLAIN = { turn: 0, crop: { x: 0, y: 0, w: 1, h: 1 } }
  /** An own photo as the thumbnail. It is made new here, so that only a real picture can come out. */
  async function own(b64, out) {
    const img = Buffer.from(String(b64), 'base64'), tmp = code() + '.tmp'
    const kind = img.length < 12 ? '' : img.readUInt16BE(0) === 0xffd8 ? 'jpeg_pipe' : img.readUInt32BE(0) === 0x89504e47 ? 'png_pipe' : img.toString('latin1', 8, 12) === 'WEBP' ? 'webp_pipe' : ''
    if (!kind) throw new Error('not a picture')
    fresh.add(tmp)
    fs.writeFileSync(f(tmp), img, { mode: 0o600 })
    try { await run('nice', ['-n', '15', 'ffmpeg', '-hide_banner', '-nostdin', '-v', 'error', '-y', '-protocol_whitelist', 'file,pipe', '-max_pixels', '60000000', '-f', kind, '-i', f(tmp), '-frames:v', '1', '-map_metadata', '-1', '-vf', picture(PLAIN, 1280), '-q:v', '4', f(out)], () => {}, 60_000) } finally { gone(tmp); fresh.delete(tmp) }
  }

  async function make(edit, title, text = '', old = '', photo = '', keep = false) {
    const src = st.src, e = editOf(edit, src), id = code(), secs = e.to - e.from
    job = { pct: 0, error: '', id: old }; work = id
    const base = ['-n', '15', 'ffmpeg', '-hide_banner', '-nostdin', '-v', 'error', '-y', '-protocol_whitelist', 'file,pipe', '-f', src.kind]
    try {
      const files = []
      // clear, and a small one for slow internet
      for (const [q, side, crf, rate, sound, from, part] of [['hi', 1920, 23, '3500k', '128k', 0, 75], ['lo', 854, 27, '700k', '64k', 75, 24]]) {
        const n = `${id}-${q}.mp4`
        await run('nice', [...base, '-ss', e.from.toFixed(3), '-t', secs.toFixed(3), '-i', f('src'), '-map', '0:v:0', ...(e.mute || !src.sound ? [] : ['-map', '0:a:0?']), '-map_metadata', '-1', '-sn', '-dn', '-vf', picture(e, side), '-fpsmax', '30',
          '-c:v', 'libx264', '-preset', 'veryfast', '-crf', String(crf), '-maxrate', rate, '-bufsize', '6M', '-g', '60', '-threads', '3', ...(e.mute || !src.sound ? ['-an'] : ['-c:a', 'aac', '-b:a', sound, '-ac', '2']),
          '-movflags', '+faststart', '-progress', 'pipe:1', f(n)],
        (l) => { const m = /out_time_us=(\d+)/.exec(l); if (m && job) job.pct = Math.min(99, Math.round(from + part * Math.min(1, +m[1] / 1e6 / secs))) }, 3 * 3600_000, main)
        const p = await look(f(n))
        if (!p) throw new Error('empty')
        files.push({ n, q: Math.min(p.w, p.h), w: p.w, h: p.h, size: p.size, secs: p.secs })
      }
      let done = false
      if (photo) try { await own(photo, id + '.jpg'); done = true } catch { /* then a moment of the video */ }
      if (!done) await still('src', src.kind, e.cover, e, id + '.jpg')
      const v = { id, title, w: files[0].w, h: files[0].h, secs: files[0].secs, files: files.map(({ n, q, size }) => ({ n, q, size })), cover: id + '.jpg', edit: e, at: Date.now() }
      if (!many) { st.video = v; st.on = true } else {
        // an existing one keeps its place and whether it is shown; if it was deleted meanwhile, the new files are thrown away too
        const i = st.list.findIndex((x) => x.id === old), was = st.list[i]
        if (was) {
          st.list[i] = { ...v, id: was.id, text, on: was.on, ...(was.game ? { game: true } : {}) }
          if (keep) st.list[i].cover = was.cover      // only cut again: its thumbnail stays
        }
        else if (!old) st.list.push({ ...v, text, on: true })
        st.src = null      // finished: the original is big and is not needed any more
      }
      save()
      job = null
    } catch (x) {
      console.log(`[${name}] ` + String(x?.message || x).slice(0, 200))
      job = { pct: 0, error: 'This video could not be made. Try another one.', id: old }
    }
    work = ''
    sweep()
  }

  /** For the website and the app: a video with its addresses. */
  const shownAs = (v, base) => ({
    id: v.id, title: v.title, ...(many ? { text: v.text || '', ...(v.game ? { game: true } : {}) } : {}), w: v.w, h: v.h, secs: v.secs, cover: `${base}/${name}/${v.cover}`,
    files: v.files.map((x) => ({ q: x.q, url: `${base}/${name}/${x.n}`, size: x.size }))
  })
  const shown = () => (many ? st.list.filter((v) => v.on !== false) : st.on && st.video ? [st.video] : [])
  const open = (base) => (many ? { ok: true, videos: shown().map((v) => shownAs(v, base)) } : { ok: true, video: shown()[0] ? shownAs(st.video, base) : null })

  /** /guide/<file> and /howto/<file>: only the files of what is shown now. */
  function file(req, res, url) {
    const n = url.pathname.slice(name.length + 2)
    if (!['GET', 'HEAD'].includes(req.method) || !shown().some((v) => v.cover === n || v.files.some((x) => x.n === n))) { res.writeHead(404, { 'Cache-Control': 'no-store' }); return res.end() }
    return sendFile(req, res, f(n), n.endsWith('.jpg') ? 'image/jpeg' : 'video/mp4', 'public, max-age=604800, immutable')
  }

  // also what is switched off: Shamar shows it then too
  const state = (base) => ({
    ok: true, src: st.src, job, ...(many ? { list: st.list.map((v) => ({ ...shownAs(v, base), on: v.on !== false, at: v.at })) }
      : { on: st.on, video: st.video ? { ...shownAs(st.video, base), edit: st.video.edit, at: st.video.at } : null })
  })
  const TITLE = 100, TEXT = 1000
  async function admin(req, res, url, { send, readBody, readFile, base }) {
    const p = url.pathname.slice('/admin/'.length + name.length)
    if (p === '/src') return st.src ? sendFile(req, res, f('src'), st.src.kind === 'mov' ? 'video/mp4' : 'video/webm', 'private, no-store') : send(res, 404, { error: 'not_found' })
    if (p === '/strip') return sendFile(req, res, f('strip.jpg'), 'image/jpeg', 'private, no-store')
    if (p === '/file') {      // a file of the list, also one that is switched off
      const n = String(url.searchParams.get('n') || '')
      return all().some((v) => v.cover === n || v.files.some((x) => x.n === n)) ? sendFile(req, res, f(n), n.endsWith('.jpg') ? 'image/jpeg' : 'video/mp4', 'private, max-age=86400') : send(res, 404, { error: 'not_found' })
    }
    if (p === '/upload') {   // the original, piece by piece: after a lost line it goes on from where it was
      if (req.method !== 'POST') return send(res, 405, { error: 'method' })
      if (busy()) return send(res, 409, { error: 'busy', message: 'A video is being made. Wait until it is ready.' })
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
    if (p !== '') return send(res, 404, { error: 'not_found' })
    if (req.method !== 'POST') return send(res, 200, state(base))
    const b = await readBody(req, many ? 5_000_000 : 20_000), act = String(b.act || '')
    const one = many ? st.list.find((v) => v.id === String(b.id || '')) : null
    if (many && ['edit', 'on', 'delete', 'move', 'cover', 'take', 'game'].includes(act) && !one) return send(res, 404, { error: 'not_found', message: 'This video is not here any more.' })
    if (act === 'uploaded') {
      let v = null
      try { if (fs.statSync(f('up')).size !== +b.size) return send(res, 400, { error: 'size', message: 'The video did not arrive completely. Send it again.' }); v = await look(f('up')) } catch { v = null }
      if (!v || v.secs > MAX_SECS) { gone('up'); return send(res, 400, { error: 'bad_file', message: v ? 'The video is too long.' : 'This file is not a video that can be used.' }) }
      fs.renameSync(f('up'), f('src')); st.src = { ...v, id: crypto.randomBytes(4).toString('hex') }; save()
      job = null; gone('strip.jpg'); strip(st.src)
    } else if (act === 'make') {
      if (!st.src) return send(res, 400, { error: 'no_video', message: 'Choose a video first.' })
      if (busy()) return send(res, 409, { error: 'busy', message: 'A video is being made. Wait until it is ready.' })
      if (many && !one && st.list.length >= MOST) return send(res, 400, { error: 'full', message: `There are ${MOST} videos. Delete one first.` })
      if (many && !line(b.title, TITLE)) return send(res, 400, { error: 'title', message: 'Write a title.' })
      make(b.edit, line(b.title, TITLE), words(b.text, TEXT), one?.id || '', many ? b.image : '', b.keep === true)
    } else if (act === 'stop') { child?.kill('SIGKILL') }
    else if (many && act === 'edit') {
      if (!line(b.title, TITLE)) return send(res, 400, { error: 'title', message: 'Write a title.' })
      one.title = line(b.title, TITLE); one.text = words(b.text, TEXT); save()
    } else if (many && act === 'on') { one.on = b.on !== false; save() }
    else if (many && act === 'game') { if (b.game === true) one.game = true; else delete one.game; save() }   // also on the Game Mode page
    else if (many && act === 'move') {
      const from = st.list.indexOf(one), to = Math.round(num(b.to, 0, st.list.length - 1, from))
      st.list.splice(from, 1); st.list.splice(to, 0, one); save()
    } else if (many && act === 'delete') { st.list = st.list.filter((v) => v !== one); save(); sweep() }
    else if (many && act === 'take') {       // cut or crop one again: it is worked on from its clear file
      if (busy() || sending) return send(res, 409, { error: 'busy', message: 'A video is being made. Wait until it is ready.' })
      fs.copyFileSync(f(one.files[0].n), f('src.tmp')); fs.renameSync(f('src.tmp'), f('src'))
      const v = await look(f('src'))
      if (!v) return send(res, 400, { error: 'bad_file', message: 'This file is not a video that can be used.' })
      st.src = { ...v, id: crypto.randomBytes(4).toString('hex') }; save(); job = null; gone('strip.jpg'); strip(st.src)
    } else if (many && act === 'cover') {    // another thumbnail: an own photo, or a moment of the video
      const n = code() + '.jpg'
      try {
        fresh.add(n)
        if (b.image) await own(b.image, n)
        else await still(one.files[0].n, 'mov', num(b.sec, 0, Math.max(0, one.secs - 0.1), 0), PLAIN, n)
        if (!fs.statSync(f(n)).size) throw new Error('empty')
      } catch { fresh.delete(n); gone(n); return send(res, 400, { error: 'bad_file', message: 'This picture could not be used. Try another one.' }) }
      fresh.delete(n)
      const old = one.cover
      if (!st.list.includes(one)) { gone(n); return send(res, 404, { error: 'not_found', message: 'This video is not here any more.' }) }
      one.cover = n; save(); gone(old)
    } else if (!many && act === 'title') { if (st.video) { st.video.title = line(b.title, TITLE); save() } }
    else if (!many && act === 'on') { st.on = b.on !== false; save() }
    else if (!many && act === 'delete') { child?.kill('SIGKILL'); st = { video: null, list: [], src: null, on: true }; job = null; save(); sweep() }
    else return send(res, 400, { error: 'bad_act' })
    return send(res, 200, state(base))
  }
  return { init, open, file, admin }
}

const guide = studio('guide'), howto = studio('howto', true)
export const initGuide = (dataDir) => { guide.init(dataDir); howto.init(dataDir) }
export const guidePublic = guide.open, guideFile = guide.file, guideAdmin = guide.admin
export const howtoList = howto.open, howtoFile = howto.file, howtoAdmin = howto.admin
