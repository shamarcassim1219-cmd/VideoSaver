// Zanebot video downloader: the app sends a TikTok / Instagram / Facebook link, the server gets the video with yt-dlp
// and the app downloads the file from /api/dl/file/<id>. Files are kept for 20 minutes, then deleted.
import { spawn } from 'node:child_process'
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { isTikTok, resolveTikTok, tiktokPost, fetchFirst, ytdlpUrl, resolveFacebook, album, albumPhoto, ALBUM_RE } from './social.js'
import { makeSlideshow } from './slideshow.js'
import { sendFcmTopic } from './fcm.js'

const YTDLP = process.env.YTDLP_PATH || 'yt-dlp'
const MAX_MB = +(process.env.DL_MAX_MB || 300)
const KEEP_MS = 20 * 60_000
const JOB_KEEP_MS = 6 * 3600_000   // a download the VPS made while the app was closed waits this long for the phone to collect it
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
const jobs = new Map()  // id -> { device, state: running|done|failed, file, title, ... }  (VPS-side downloads)
const hits = new Map()  // ip -> times
// A mobile network or a VPN puts hundreds of people behind ONE address: each phone has its own number of tries, the address a much higher one.
const DL_EACH = 30, DL_IP = Number(process.env.DL_IP_LIMIT) || 600
const phoneOf = (b) => String(b?.device || b?.did || '').slice(0, 80)
function limited(ip, who = '') {
  const now = Date.now()
  const over = (key, max) => {
    const list = (hits.get(key) || []).filter((t) => now - t < 10 * 60_000)
    list.push(now); hits.set(key, list.slice(-(max + 1)))
    return list.length > max
  }
  const mine = who ? over(`${ip}|${who}`, DL_EACH) : false
  return over(ip, who ? DL_IP : 20) || mine
}
setInterval(() => {
  const now = Date.now()
  for (const [id, f] of files) if (now - f.at > (f.job ? JOB_KEEP_MS : KEEP_MS)) { files.delete(id); fs.rmSync(f.dir, { recursive: true, force: true }) }
  for (const [id, j] of jobs) if (now - j.at > JOB_KEEP_MS) jobs.delete(id)
  for (const [ip, l] of hits) if (!l.some((t) => now - t < 10 * 60_000)) hits.delete(ip)
  for (const [u, c] of infoCache) if (now - c.at > KEEP_MS) infoCache.delete(u)
  for (const [u, c] of streamCache) if (now - c.at > 10 * 60_000) streamCache.delete(u)
}, 60_000).unref()

async function fetchVideo(url, opt) {
  const page = isTikTok(url) ? url : await resolveFacebook(url)
  return new Promise((resolve, reject) => {
    const dir = fs.mkdtempSync(path.join(ROOT, 'v-'))
    const args = ['--no-playlist', '--no-simulate', '--print', '%(title).90s', '--print', '%(thumbnail)s', '--print', '%(duration)s', '--print', '%(uploader).60s', '--max-filesize', `${MAX_MB}M`, '--force-ipv4',
      ...(!opt ? ['-f', 'bv*[ext=mp4][height<=1080]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b', '--merge-output-format', 'mp4']
        : opt.id === 'mp3' ? ['-f', 'ba/b', '-x', '--audio-format', 'mp3', '--audio-quality', '2']
        : opt.kind === 'audio' ? ['-f', opt.id]
        : ['-f', opt.needsAudio ? `${opt.id}+ba/${opt.id}` : opt.id, '--merge-output-format', 'mp4']),
      '-o', path.join(dir, 'media.%(ext)s'), '--', ytdlpUrl(page)]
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


// ---- link info: title, cover, stats and the qualities to choose from (nothing is downloaded yet) ----
const infoCache = new Map() // url -> { at, info, formats: Map(id -> option) }
function runJson(url) {
  return new Promise((resolve, reject) => {
    const p = spawn(YTDLP, ['-J', '--no-playlist', '--force-ipv4', '--', url], { stdio: ['ignore', 'pipe', 'pipe'] })
    let out = '', err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 60_000)
    p.stdout.on('data', (d) => { out += d; if (out.length > 30e6) p.kill('SIGKILL') })
    p.stderr.on('data', (d) => { err = (err + d).slice(-600) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      try { if (code !== 0) throw new Error(err.split('\n').filter(Boolean).pop() || 'yt-dlp failed'); resolve(JSON.parse(out)) } catch (e) { reject(e) }
    })
  })
}

const has = (c) => c && c !== 'none'
const isAvc = (f) => /avc|h264/i.test(f.vcodec || '') || /h264/i.test(f.format_id || '')
function sizeOf(f, dur) { return Math.round(f.filesize || f.filesize_approx || ((f.tbr || 0) * 125 * (dur || 0))) || 0 }

// TikTok slideshow / photo posts: each slide is a "format" with no video and no audio codec, just a picture.
const IMG_EXT = /^(jpe?g|png|webp)$/i
function imgExt(f) {
  if (f.ext) return String(f.ext).toLowerCase()
  try { return new URL(f.url).pathname.split('.').pop().toLowerCase() } catch { return '' }
}

export function buildOptions(j) {
  const dur = j.duration || 0
  const fmts = (j.formats || []).filter((f) => f.format_id && /^[\w.\-]{1,64}$/.test(f.format_id) && (f.protocol || 'https').startsWith('http'))
  const audios = fmts.filter((f) => !has(f.vcodec) && has(f.acodec))
  const bestAudio = audios.sort((a, b) => (b.abr || b.tbr || 0) - (a.abr || a.tbr || 0))[0]
  const videos = fmts.filter((f) => has(f.vcodec) && (f.height || f.width))
  const res = (f) => (f.width && f.height ? Math.min(f.width, f.height) : f.height || f.width || 0)
  const wm = (f) => /download|watermark/i.test(`${f.format_id} ${f.format_note || ''}`)
  // best one per height: playable everywhere (h264, mp4) first, then the bigger bitrate
  const rank = (f) => (isAvc(f) ? 2 : 0) + (f.ext === 'mp4' ? 1 : 0)
  const per = new Map()
  for (const f of videos) {
    const key = wm(f) ? 'wm' : String(res(f))
    const cur = per.get(key)
    if (!cur || rank(f) > rank(cur) || (rank(f) === rank(cur) && (f.tbr || 0) > (cur.tbr || 0))) per.set(key, f)
  }
  const clean = [...per.entries()].filter(([k]) => k !== 'wm').map(([, f]) => f).sort((a, b) => res(b) - res(a)).slice(0, 4)
  const video = clean.map((f) => {
    const needsAudio = !has(f.acodec)
    const h = res(f)
    const nw = j.extractor_key === 'TikTok' ? ' (No watermark)' : ''
    // single-file (video+audio) format: its CDN link can be fetched by the phone itself (see /api/dl/link). Never sent to the app in /info.
    const direct = !needsAudio && /^https:\/\//.test(f.url || '') ? { direct: f.url, dext: /^[a-z0-9]{2,4}$/i.test(f.ext || '') ? String(f.ext).toLowerCase() : 'mp4' } : {}
    return { id: f.format_id, kind: 'video', ext: 'mp4', height: h, needsAudio, ...direct,
      label: `${h >= 720 ? 'HD' : 'SD'} Video${h ? ' ' + h + 'p' : ''}${nw}`,
      size: sizeOf(f, dur) + (needsAudio && bestAudio ? sizeOf(bestAudio, dur) : 0) }
  })
  const w = per.get('wm')
  if (w) video.push({ id: w.format_id, kind: 'video', ext: 'mp4', height: res(w), needsAudio: !has(w.acodec), label: 'Video (With watermark)', size: sizeOf(w, dur) })
  const anyAudio = bestAudio || videos.some((f) => has(f.acodec))
  const audio = anyAudio ? [{ id: 'mp3', kind: 'audio', ext: 'mp3', label: 'Audio (MP3)', size: Math.round(dur * 16000) },
    ...(bestAudio && bestAudio.ext === 'm4a' ? [{ id: bestAudio.format_id, kind: 'audio', ext: 'm4a', label: 'Audio (M4A, best)', size: sizeOf(bestAudio, dur) }] : [])] : []
  const thumbs = (j.thumbnails || []).filter((t) => /^https:\/\//.test(t.url || ''))
  const cover = j.thumbnail && /^https:\/\//.test(j.thumbnail) ? j.thumbnail : (thumbs.sort((a, b) => (b.width || 0) - (a.width || 0))[0]?.url || '')
  const num = (v) => (Number.isFinite(v) ? v : null)
  // photo post (TikTok slideshow, IG/FB single photo): the slide pictures, in order, as direct https links
  const images = fmts.filter((f) => !has(f.vcodec) && !has(f.acodec) && IMG_EXT.test(imgExt(f)) && /^https:\/\//.test(f.url || '')).map((f) => f.url)
  return {
    title: String(j.title || j.description || 'video').slice(0, 120), by: String(j.uploader || j.channel || j.creator || '').slice(0, 60),
    thumb: cover, duration: Math.round(dur) || 0, views: num(j.view_count), likes: num(j.like_count),
    video, audio, images,
  }
}

// A TikTok post read by social.js, in the shape the app knows. Options with "src" are fetched directly, without yt-dlp.
function fromPost(p) {
  const base = { title: String(p.title || (p.images.length ? 'TikTok photos' : 'TikTok video')).slice(0, 120), by: String(p.by || '').slice(0, 60), thumb: /^https:/.test(p.thumb || '') ? p.thumb : '',
    duration: Math.round(p.duration) || 0, views: p.views, likes: p.likes }
  if (p.images.length) {
    return { ...base, video: [{ id: 'slideshow', kind: 'video', ext: 'mp4', height: 1920, needsAudio: false, label: 'HD Video (photos + sound)', size: 0 }], audio: p.music.length ? [{ id: 'sound', kind: 'audio', ext: 'mp3', label: 'Audio', size: 0, src: p.music }] : [], images: p.images }
  }
  return { ...base, images: [], audio: p.music.length ? [{ id: 'sound', kind: 'audio', ext: 'mp3', label: 'Audio', size: 0, src: p.music }] : [],
    video: [{ id: 'direct', kind: 'video', ext: 'mp4', height: 0, needsAudio: false, label: 'Video (No watermark)', size: 0, src: p.video }] }
}

async function getInfo(url) {
  const c = infoCache.get(url)
  if (c && Date.now() - c.at < KEEP_MS) return c
  let info = null, firstErr = null
  const page = isTikTok(url) ? url : await resolveFacebook(url)   // Facebook share links (the cache stays keyed by the link as sent)
  const at = isTikTok(url) ? await resolveTikTok(url) : null   // short links: find out if it is a photo post
  if (!at || !at.photo) {
    try { info = buildOptions(await runJson(ytdlpUrl(at ? at.url : page))) } catch (e) { firstErr = e }
  }
  // photo post, or yt-dlp found no video (it only gives the sound of a photo post) or failed
  if (at && (!info || !info.video.length)) {
    const ytImages = info && info.images.length ? info : null
    try { info = fromPost(await tiktokPost(url, at)) } catch (e) { info = ytImages; firstErr = firstErr || e }
  }
  if (!info) throw firstErr || new Error('no formats')
  if (!info.video.length && !info.audio.length && !info.images.length) throw new Error('no formats')
  if (at && info.images.length) {   // the slides go through this server (see album in social.js)
    const lists = info.images.map((i) => (Array.isArray(i) ? i : [i]))
    info = { ...info, images: lists.map((l) => l[0]), slides: lists, album: album(lists), thumb: info.thumb || lists[0][0] }
  }
  const entry = { at: Date.now(), info, formats: new Map([...info.video, ...info.audio].map((o) => [o.id, o])) }
  infoCache.set(url, entry)
  if (infoCache.size > 500) infoCache.delete(infoCache.keys().next().value)
  return entry
}

// This server's own https address, as the phone sees it ('' when it can't be told)
function publicBase(req) {
  const host = String(req.headers.host || '')
  return (process.env.PUBLIC_URL || (/^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$/i.test(host) ? 'https://' + host : '')).replace(/\/$/, '')
}

// Photo post as a video. Made once: "Watch" and "Download" share the file while it is kept.
const shows = new Map()   // link -> promise of a file id
let making = 0
const makeQueue = []
async function slideshowId(link, info) {
  const old = shows.get(link)
  if (old) {
    const id = await old
    const f = files.get(id)
    if (f && fs.existsSync(f.file)) { f.at = Date.now(); return id }
    shows.delete(link)
  }
  const job = (async () => {
    if (making >= 2) await new Promise((r) => makeQueue.push(r))   // the place is handed over
    else making++
    const dir = fs.mkdtempSync(path.join(ROOT, 'v-'))
    try {
      const t0 = Date.now()
      const v = await makeSlideshow(dir, info.slides, info.audio[0]?.src || [])
      const id = crypto.randomBytes(12).toString('hex')
      files.set(id, { dir, file: v.file, title: info.title, thumb: info.thumb, duration: v.seconds, by: info.by, ext: 'mp4', size: fs.statSync(v.file).size, at: Date.now() })
      console.log(`[dl] slideshow: ${info.slides.length} photos, ${v.seconds}s, made in ${((Date.now() - t0) / 1000).toFixed(1)}s`)
      return id
    } catch (e) { fs.rmSync(dir, { recursive: true, force: true }); throw e } finally { const next = makeQueue.shift(); if (next) next(); else making-- }
  })()
  shows.set(link, job)
  if (shows.size > 300) shows.delete(shows.keys().next().value)
  job.catch(() => shows.delete(link))
  return job
}

// The answer for the app: server-only fields out, slides as addresses on this server.
function publicInfo(info, req) {
  const { album: id, slides, ...rest } = info
  const strip = (l) => l.map(({ src, direct, dext, ...o }) => o)
  const base = publicBase(req)
  return { ...rest, video: strip(info.video), audio: strip(info.audio),
    images: id && base ? info.images.map((_, i) => `${base}/api/dl/img/${id}/${i + 1}.jpg`) : info.images }
}

async function fetchDirect(info, opt) {
  const f = await fetchFirst(opt.src, opt.kind, MAX_MB)
  const dir = fs.mkdtempSync(path.join(ROOT, 'v-'))
  const file = path.join(dir, 'media.' + f.ext)
  fs.writeFileSync(file, f.buf)
  return { dir, file, title: info.title, thumb: info.thumb, duration: info.duration, by: info.by, ext: f.ext, size: f.buf.length }
}

const MIME = { mp4: 'video/mp4', webm: 'video/webm', mkv: 'video/x-matroska', mov: 'video/quicktime', jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', m4a: 'audio/mp4', mp3: 'audio/mpeg' }

// In-app playback: one direct, single-file stream URL (video+audio together), so the app can
// play it right away without waiting for a full download. yt-dlp just prints the CDN link, nothing is saved.
const streamCache = new Map() // url -> { at, link }
function getStreamUrl(url) {
  const c = streamCache.get(url)
  if (c && Date.now() - c.at < 10 * 60_000) return Promise.resolve(c.link)
  return new Promise((resolve, reject) => {
    const p = spawn(YTDLP, ['-f', 'best[ext=mp4][acodec!=none][vcodec!=none]/best[acodec!=none][vcodec!=none]/best',
      '-g', '--no-playlist', '--force-ipv4', '--', ytdlpUrl(url)], { stdio: ['ignore', 'pipe', 'pipe'] })
    let out = '', err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 30_000)
    p.stdout.on('data', (d) => { out += d })
    p.stderr.on('data', (d) => { err = (err + d).slice(-400) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      const link = out.trim().split('\n').filter(Boolean)[0] // one line: a single progressive (video+audio) stream
      if (code !== 0 || !link || !/^https:\/\//.test(link)) return reject(new Error(err.split('\n').filter(Boolean).pop() || 'yt-dlp failed'))
      streamCache.set(url, { at: Date.now(), link })
      resolve(link)
    })
  })
}


// ---- VPS downloads: the app only hands over the link, the VPS does everything (even while the app is closed) ----
async function runJob(job, link, format) {
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
  while (running >= MAX_RUNNING && Date.now() - job.at < 10 * 60_000) await sleep(2000)
  if (running >= MAX_RUNNING) { job.state = 'failed'; return }
  running++
  try {
    let opt = null, info = null
    if (format) {
      const e = await getInfo(link)
      info = e.info
      opt = e.formats.get(String(format))
      if (!opt) throw new Error('bad_format')
    }
    let id, v
    if (opt && opt.id === 'slideshow') {
      id = await slideshowId(link, info)
      v = files.get(id)
      if (!v) throw new Error('no_slideshow')
      v.job = true; v.at = Date.now()
    } else {
      v = opt && opt.src ? await fetchDirect(info, opt) : await fetchVideo(link, opt)
      id = crypto.randomBytes(12).toString('hex')
      files.set(id, { ...v, at: Date.now(), job: true })
    }
    Object.assign(job, { state: 'done', file: id, title: v.title, thumb: v.thumb, duration: v.duration, by: v.by, ext: v.ext, size: v.size, mime: MIME[v.ext] || 'application/octet-stream' })
    console.log(`[dl-job] ${new URL(link).hostname} ${(v.size / 1e6).toFixed(1)}MB`)
    try { Promise.resolve(sendFcmTopic(`dev_${job.device}`, { type: 'notice', title: 'Zanora', body: 'Your video is ready. Open Zanora to save it.', open: 'downloads', at: String(Date.now()) })).catch(() => {}) } catch {}
  } catch (e) {
    job.state = 'failed'
    console.log('[dl-job] failed: ' + (e?.name || 'Error'))
  } finally { running-- }
}

/** Handles /api/dl, /api/dl/stream and /api/dl/file/<id>. Returns true when it answered. */
export async function dlRoute(req, res, url, body, ip, send) {
  const p = url.pathname
  if (ALBUM_RE.test(p)) {
    const f = await albumPhoto(p).catch((e) => { console.log('[dl] slide failed: '  + (e?.name || 'Error')); return null })
    if (!f) return send(res, 404, { error: 'gone', message: 'This photo expired. Open the link again.' }), true
    res.writeHead(200, { 'Content-Type': f.mime, 'Content-Length': f.buf.length, 'Cache-Control': 'private, max-age=1800' })
    res.end(req.method === 'HEAD' ? undefined : f.buf)
    return true
  }
  if (p === '/api/dl/job') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const link = allowedUrl(body.url)
    if (!link) return send(res, 400, { error: 'bad_link', message: 'Paste a TikTok, Instagram or Facebook link.' }), true
    const device = String(body.device || body.did || '').slice(0, 80)
    if (!device) return send(res, 400, { error: 'no_device' }), true
    if (limited(ip, phoneOf(body))) return send(res, 429, { error: 'too_many', message: 'Too many downloads. Wait a few minutes and try again.' }), true
    let mine = 0
    for (const j of jobs.values()) if (j.device === device && j.state === 'running') mine++
    if (mine >= 5) return send(res, 429, { error: 'too_many', message: 'You already have 5 downloads running. Wait for one to finish.' }), true
    const id = crypto.randomBytes(12).toString('hex')
    const job = { id, device, state: 'running', at: Date.now() }
    jobs.set(id, job)
    send(res, 200, { ok: true, job: id })
    runJob(job, link, body.format ? String(body.format) : '').catch(() => { job.state = 'failed' })
    return true
  }
  if (p === '/api/dl/job/status') {
    const device = String(body.device || body.did || '').slice(0, 80)
    const ids = Array.isArray(body.ids) ? body.ids.slice(0, 20).map(String) : []
    const out = ids.map((id) => {
      const j = jobs.get(id)
      if (!j || j.device !== device) return { id, state: 'gone' }
      if (j.state === 'done') {
        const f = files.get(j.file)
        if (!f || !fs.existsSync(f.file)) return { id, state: 'gone' }
        return { id, state: 'done', file: j.file, title: j.title, thumb: j.thumb, duration: j.duration, by: j.by, ext: j.ext, size: j.size, mime: j.mime }
      }
      return { id, state: j.state }
    })
    return send(res, 200, { ok: true, jobs: out }), true
  }
  if (p === '/api/dl/stream') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const link = allowedUrl(body.url)
    if (!link) return send(res, 400, { error: 'bad_link', message: 'Paste a TikTok, Instagram or Facebook link.' }), true
    if (limited(ip, phoneOf(body))) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    try {
      // photo post: play the video made from the photos and the sound
      const known = infoCache.get(link)?.info || (isTikTok(link) && (await resolveTikTok(link)).photo ? (await getInfo(link)).info : null)
      const base = publicBase(req)
      const streamUrl = known?.slides && base ? `${base}/api/dl/file/${await slideshowId(link, known)}` : await getStreamUrl(link)
      return send(res, 200, { ok: true, url: streamUrl }), true
    } catch (e) {
      console.log('[dl] stream failed: ' + (e?.name || 'Error'))
      return send(res, 422, { error: 'dl_failed', message: "Couldn't open this video here. It may be private or deleted." }), true
    }
  }
  if (p === '/api/dl/info') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const link = allowedUrl(body.url)
    if (!link) return send(res, 400, { error: 'bad_link', message: 'Paste a TikTok, Instagram or Facebook link.' }), true
    if (limited(ip, phoneOf(body))) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    try {
      const e = await getInfo(link)
      return send(res, 200, { ok: true, ...publicInfo(e.info, req) }), true
    } catch (e) {
      console.log('[dl] info failed: ' + (e?.name || 'Error'))
      return send(res, 422, { error: 'dl_failed', message: "Couldn't open this post. It may be private or deleted. If not, try again in a minute." }), true
    }
  }
  // The phone downloads the file itself from the CDN (its own data and CPU); the server only finds the link.
  // Off unless DL_DIRECT=1. Anything unusual answers ok:false and the app uses the normal /api/dl path instead.
  if (p === '/api/dl/link') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    if (process.env.DL_DIRECT !== '1') return send(res, 200, { ok: false, reason: 'off' }), true
    const link = allowedUrl(body.url)
    if (!link || !body.format) return send(res, 200, { ok: false, reason: 'bad' }), true
    if (limited(ip, phoneOf(body))) return send(res, 429, { error: 'too_many', message: 'Too many tries. Wait a few minutes and try again.' }), true
    try {
      const e = await getInfo(link)
      const opt = e.formats.get(String(body.format))
      if (!opt || opt.kind !== 'video' || opt.id === 'slideshow') return send(res, 200, { ok: false, reason: 'not_direct' }), true
      const u = opt.src || opt.direct
      if (typeof u !== 'string' || !/^https:\/\//.test(u)) return send(res, 200, { ok: false, reason: 'not_direct' }), true
      const ext = opt.src ? 'mp4' : (opt.dext || 'mp4')
      return send(res, 200, { ok: true, url: u, ext, mime: MIME[ext] || 'video/mp4', size: opt.size || 0 }), true
    } catch (e) {
      return send(res, 200, { ok: false, reason: 'error' }), true
    }
  }
  if (p === '/api/dl') {
    if (req.method !== 'POST') return send(res, 405, { error: 'method' }), true
    const link = allowedUrl(body.url)
    if (!link) return send(res, 400, { error: 'bad_link', message: 'Paste a TikTok, Instagram or Facebook link.' }), true
    if (limited(ip, phoneOf(body))) return send(res, 429, { error: 'too_many', message: 'Too many downloads. Wait a few minutes and try again.' }), true
    if (running >= MAX_RUNNING) return send(res, 503, { error: 'busy', message: 'The server is busy. Try again in a minute.' }), true
    running++
    try {
      let opt = null, info = null
      if (body.format) {
        const e = await getInfo(link)
        info = e.info
        opt = e.formats.get(String(body.format))
        if (!opt) return send(res, 400, { error: 'bad_format', message: 'Pick a quality again.' }), true
      }
      if (opt && opt.id === 'slideshow') {
        const id = await slideshowId(link, info)
        const f = files.get(id)
        return send(res, 200, { ok: true, id, title: f.title, thumb: f.thumb, duration: f.duration, by: f.by, ext: f.ext, size: f.size, mime: MIME.mp4 }), true
      }
      const v = opt && opt.src ? await fetchDirect(info, opt) : await fetchVideo(link, opt)
      const id = crypto.randomBytes(12).toString('hex')
      files.set(id, { ...v, at: Date.now() })
      console.log(`[dl] ${new URL(link).hostname} ${(v.size / 1e6).toFixed(1)}MB`)
      return send(res, 200, { ok: true, id, title: v.title, thumb: v.thumb, duration: v.duration, by: v.by, ext: v.ext, size: v.size, mime: MIME[v.ext] || 'application/octet-stream' }), true
    } catch (e) {
      console.log('[dl] failed: ' + (e?.name || 'Error'))
      return send(res, 422, { error: 'dl_failed', message: "Couldn't download this video. It may be private or deleted." }), true
    } finally { running-- }
  }
  const m = /^\/api\/dl\/file\/([a-f0-9]{24})$/.exec(p)
  if (m) {
    const f = files.get(m[1])
    if (!f || !fs.existsSync(f.file)) return send(res, 404, { error: 'gone', message: 'This download expired. Try again.' }), true
    const type = MIME[f.ext] || 'application/octet-stream'
    if (url.searchParams.get('save')) res.setHeader('Content-Disposition', `attachment; filename="zanebot-${m[1].slice(0, 6)}.${f.ext}"`)   // web app: save instead of play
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

// ---- keep yt-dlp up to date: TikTok / Instagram change often and old versions stop working ----
function runCmd(cmd, args, ms = 120_000) {
  return new Promise((resolve) => {
    let out = ''
    let p
    try { p = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] }) } catch { return resolve({ code: -1, out: '' }) }
    const kill = setTimeout(() => p.kill('SIGKILL'), ms)
    p.stdout.on('data', (d) => { out = (out + d).slice(-1500) })
    p.stderr.on('data', (d) => { out = (out + d).slice(-1500) })
    p.on('error', () => { clearTimeout(kill); resolve({ code: -1, out }) })
    p.on('close', (code) => { clearTimeout(kill); resolve({ code, out }) })
  })
}
export async function updateYtdlp() {
  const before = (await runCmd(YTDLP, ['--version'], 30_000)).out.trim().split('\n').pop()
  let r = await runCmd(YTDLP, ['-U'])
  // installed with pip / a package manager: yt-dlp cannot update itself, so ask pip
  if (r.code !== 0 || /pip|package manager|cannot update/i.test(r.out)) {
    const py = process.env.PYTHON_PATH || 'python3'
    r = await runCmd(py, ['-m', 'pip', 'install', '-U', '--break-system-packages', 'yt-dlp'])
    if (r.code !== 0) r = await runCmd(py, ['-m', 'pip', 'install', '-U', 'yt-dlp'])
  }
  const after = (await runCmd(YTDLP, ['--version'], 30_000)).out.trim().split('\n').pop()
  console.log(`[yt-dlp] update check: ${before || '?'} -> ${after || '?'}`)
  const gpy = process.env.GALLERYDL_PATH && path.join(path.dirname(process.env.GALLERYDL_PATH), 'python')   // gallery-dl in its own venv
  if (gpy && fs.existsSync(gpy)) await runCmd(gpy, ['-m', 'pip', 'install', '-q', '-U', 'gallery-dl'])
}
if (process.env.YTDLP_AUTOUPDATE !== '0') {
  setTimeout(() => updateYtdlp().catch(() => {}), 20_000).unref()           // shortly after start
  setInterval(() => updateYtdlp().catch(() => {}), 12 * 3600_000).unref()   // then twice a day
}
