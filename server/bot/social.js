// TikTok posts (videos AND photo slideshows) for the app and both bots.
// yt-dlp only gives the sound of a photo post, so the pictures are read here, from several places in turn:
//   tikwm -> TikTok's own player / embed / web page -> gallery-dl (if installed)
import { spawn } from 'node:child_process'
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const YTDLP = process.env.YTDLP_PATH || 'yt-dlp'
const GALLERYDL = process.env.GALLERYDL_PATH || 'gallery-dl'
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
export const SOCIAL_RE = /https?:\/\/(?:[a-z0-9-]+\.)*(?:tiktok\.com|instagram\.com|facebook\.com|fb\.watch|fb\.com)\/[^\s]+/i
export const isTikTok = (u) => { try { return /(^|\.)tiktok\.com$/.test(new URL(u).hostname.toLowerCase()) } catch { return false } }

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const get = (url, opt = {}, ms = 15_000) => fetch(url, { ...opt, signal: AbortSignal.timeout(ms), headers: { 'user-agent': UA, 'accept-language': 'en-US,en;q=0.9', ...opt.headers } })
const https = (u) => typeof u === 'string' && /^https:\/\//.test(u)
const numOr = (v) => (v !== null && v !== '' && Number.isFinite(+v) ? +v : null)

// ---------- which post is it? (vm. / vt. short links hide the id and that it is a photo post) ----------
const ID_RE = /\/(photo|video|v)\/(\d{8,25})/
export async function resolveTikTok(url) {
  let u = url
  for (let i = 0; i < 6; i++) {
    let plain = u
    try { plain = decodeURIComponent(u) } catch {}   // a login page carries the post address encoded
    const m = ID_RE.exec(plain)
    if (m) return { id: m[2], photo: m[1] === 'photo', url: ID_RE.test(u) ? u : `https://www.tiktok.com/@_/${m[1]}/${m[2]}` }
    let next
    try {
      const r = await get(u, { redirect: 'manual' }, 10_000)
      next = r.headers.get('location')
      r.body?.cancel().catch(() => {})
    } catch { break }
    if (!next) break
    next = new URL(next, u).toString()
    if (!isTikTok(next)) break
    u = next
  }
  return { id: null, photo: false, url }
}

// ---------- source 1: tikwm (free API: one request a second, so calls wait in a line) ----------
let line = Promise.resolve()
let lastCall = 0
const inLine = (fn) => {
  const job = line.then(async () => {
    await sleep(Math.max(0, lastCall + 1200 - Date.now()))
    try { return await fn() } finally { lastCall = Date.now() }
  })
  line = job.catch(() => {})
  return job
}
const tikAbs = (u) => (typeof u === 'string' && u.startsWith('/') ? 'https://www.tikwm.com' + u : u)
async function tikwm(url) {
  let j
  for (let i = 0; i < 3; i++) {
    j = await inLine(async () => (await get('https://www.tikwm.com/api/?hd=1&url=' + encodeURIComponent(url))).json())
    if (j?.code === 0 && j.data) break
    if (!/limit|second|frequen/i.test(j?.msg || '')) break   // only "too fast" is worth another try
  }
  if (j?.code !== 0 || !j.data) throw new Error(j?.msg || 'tikwm failed')
  const d = j.data
  const images = (d.images || []).map(tikAbs).filter(https).map((u) => [u])
  return {
    title: d.title || '', by: d.author?.nickname || d.author?.unique_id || '', thumb: tikAbs(d.cover) || '', views: numOr(d.play_count), likes: numOr(d.digg_count),
    duration: images.length ? 0 : +d.duration || 0, images,
    video: images.length ? [] : [tikAbs(d.hdplay), tikAbs(d.play)].filter(https),
    music: [tikAbs(d.music), tikAbs(d.music_info?.play), images.length ? tikAbs(d.play) : null].filter(https), musicTitle: d.music_info?.title || ''
  }
}

// ---------- source 2: TikTok's own pages. The layout differs per page, so the photo list is searched for ----------
const linksOf = (x) => {
  if (!x || typeof x !== 'object') return []
  const l = x.urlList || x.url_list || x.UrlList
  if (Array.isArray(l)) return l.filter(https)
  for (const k of ['imageURL', 'display_image', 'displayImage', 'owner_watermark_image']) { const r = linksOf(x[k]); if (r.length) return r }
  return []
}
function walk(o, fn, depth = 0) {
  if (!o || typeof o !== 'object' || depth > 14) return undefined
  const hit = fn(o)
  if (hit !== undefined) return hit
  for (const v of Object.values(o)) { const r = walk(v, fn, depth + 1); if (r !== undefined) return r }
  return undefined
}
export function photosFrom(json, id) {
  // the post itself first: a web page can also carry other (suggested) posts
  const item = walk(json, (o) => (String(o.id ?? o.id_str ?? o.aweme_id ?? '') === id && (o.imagePost || o.imagePostInfo || o.image_post_info) ? o : undefined)) || null
  const box = item || json
  const post = walk(box, (o) => o.imagePostInfo || o.image_post_info || o.imagePost || undefined)
  const images = (post?.displayImages || post?.images || []).map(linksOf).filter((l) => l.length)
  if (!images.length) return null
  // the embed page keeps the author and the sound next to the post, not inside it
  const find = (fn) => walk(box, fn) ?? walk(json, fn)
  const str = (...keys) => find((o) => { for (const k of keys) if (typeof o[k] === 'string' && o[k]) return o[k]; return undefined }) || ''
  const music = find((o) => {
    for (const k of ['playUrl', 'play_url']) {
      const v = o[k]
      const l = Array.isArray(v) ? v : typeof v === 'string' ? [v] : linksOf(v)
      if (l.some(https)) return l.filter(https)
    }
    return undefined
  }) || []
  return { title: str('desc', 'text', 'title'), by: str('nickname', 'nickName', 'uniqueId', 'unique_id'), thumb: images[0][0], views: null, likes: null, duration: 0, images, video: [], music, musicTitle: '' }
}
async function viaTikTok(id) {
  const tag = /<script[^>]+id="(?:__UNIVERSAL_DATA_FOR_REHYDRATION__|__FRONTITY_CONNECT_STATE__|SIGI_STATE)"[^>]*>([\s\S]*?)<\/script>/g
  for (const u of [`https://www.tiktok.com/player/api/v1/items?item_ids=${id}&language=en&aid=1284`,
    `https://www.tiktok.com/embed/v2/${id}`, `https://www.tiktok.com/@_/photo/${id}`, `https://www.tiktok.com/@_/video/${id}`]) {
    try {
      const t = await (await get(u, { headers: { referer: 'https://www.tiktok.com/' } }, 8_000)).text()
      const parts = t.trimStart().startsWith('{') ? [t] : [...t.matchAll(tag)].map((m) => m[1])
      for (const p of parts) { const r = photosFrom(JSON.parse(p), id); if (r) return r }
    } catch {}
  }
  throw new Error('no photos on the TikTok page')
}

// ---------- source 3: gallery-dl ----------
function viaGallery(id) {
  return new Promise((resolve, reject) => {
    const p = spawn(GALLERYDL, ['--config-ignore', '-o', 'videos=false', '-g', `https://www.tiktok.com/@_/photo/${id}`], { stdio: ['ignore', 'pipe', 'pipe'] })
    let out = '', err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 25_000)
    p.stdout.on('data', (d) => { out += d })
    p.stderr.on('data', (d) => { err = (err + d).slice(-300) })
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', () => {
      clearTimeout(kill)
      const images = []
      const music = []
      for (const raw of out.split('\n')) {
        const alt = /^\s*\|/.test(raw)                       // "| url" = another address of the picture above
        const u = raw.replace(/^\s*\|\s*/, '').trim()
        if (!https(u)) continue
        if (/mime_type=audio|\.(mp3|m4a)(\?|$)|\/music\//i.test(u)) { music.push(u); continue }
        if (alt && images.length) images[images.length - 1].push(u)
        else images.push([u])
      }
      if (!images.length) return reject(new Error(err.trim().split('\n').pop() || 'gallery-dl found nothing'))
      resolve({ title: '', by: '', thumb: images[0][0], views: null, likes: null, duration: 0, images, video: [], music, musicTitle: '' })
    })
  })
}

/** quick = tikwm only. Gives { title, by, thumb, views, likes, images: [[url, backup url, ...]], video: [url], music: [url] } ; throws when nothing works. */
export async function tiktokPost(url, at = null, quick = false) {
  at = at || await resolveTikTok(url)
  const errors = []
  const tries = [() => tikwm(at.id ? `https://www.tiktok.com/@_/${at.photo ? 'photo' : 'video'}/${at.id}` : url),
    ...(at.url !== url || at.id ? [() => tikwm(url)] : [])]
  if (at.id && !quick) tries.push(() => viaTikTok(at.id), () => viaGallery(at.id))
  for (const t of tries) {
    try {
      const r = await t()
      if (r.images.length || (r.video.length && !at.photo)) return r
      errors.push('no photos in the answer')
    } catch (e) { errors.push(String(e.message).slice(0, 120)) }
  }
  console.log('[tiktok] ' + errors.join(' | '))
  throw new Error('TikTok post could not be read: ' + (errors[0] || ''))
}

// ---------- getting the files ----------
/** What the bytes really are (TikTok often says jpeg for something else). */
export function sniff(b) {
  const a = b.subarray(0, 16).toString('latin1')
  if (b[0] === 0xff && b[1] === 0xd8) return { kind: 'image', mime: 'image/jpeg', ext: 'jpg' }
  if (a.startsWith('\x89PNG')) return { kind: 'image', mime: 'image/png', ext: 'png' }
  if (a.startsWith('RIFF') && a.slice(8, 12) === 'WEBP') return { kind: 'image', mime: 'image/webp', ext: 'webp' }
  if (a.slice(4, 8) === 'ftyp') {
    if (/heic|heix|mif1|msf1|avif/.test(a.slice(8, 12))) return { kind: 'heif', mime: 'image/heic', ext: 'heic' }
    if (/M4A/.test(a.slice(8, 12))) return { kind: 'audio', mime: 'audio/mp4', ext: 'm4a' }
    return { kind: 'video', mime: 'video/mp4', ext: 'mp4' }
  }
  if (a.startsWith('ID3') || (b[0] === 0xff && (b[1] & 0xe0) === 0xe0)) return { kind: 'audio', mime: 'audio/mpeg', ext: 'mp3' }
  return null
}

/** Tries each address until one gives a real file. kind: 'image' | 'audio' | 'video'. */
export async function fetchFirst(urls, kind, maxMb = 49) {
  let last = new Error('no address')
  for (const u of urls) {
    for (const headers of [{ referer: 'https://www.tiktok.com/' }, {}]) {
      try {
        const r = await get(u, { headers }, kind === 'video' ? 120_000 : 30_000)
        if (!r.ok) { r.body?.cancel().catch(() => {}); throw new Error('HTTP ' + r.status) }
        const chunks = []
        let n = 0
        for await (const c of r.body) { n += c.length; if (n > maxMb * 1024 * 1024) throw new Error('too big'); chunks.push(c) }
        const buf = Buffer.concat(chunks)
        const t = sniff(buf)
        if (kind === 'audio' && t?.kind === 'video') return { buf, mime: 'audio/mp4', ext: 'm4a' }   // sound in an mp4 box
        if (t?.kind !== kind) throw new Error('not a ' + kind)
        return { buf, mime: t.mime, ext: t.ext }
      } catch (e) { last = e; if (/too big/.test(e.message)) break }
    }
  }
  throw last
}

const toJpeg = (buf) => new Promise((resolve, reject) => {
  const p = spawn('ffmpeg', ['-hide_banner', '-v', 'error', '-i', 'pipe:0', '-frames:v', '1', '-q:v', '2', '-f', 'mjpeg', 'pipe:1'], { stdio: ['pipe', 'pipe', 'ignore'] })
  const out = []
  const kill = setTimeout(() => p.kill('SIGKILL'), 30_000)
  p.stdout.on('data', (d) => out.push(d))
  p.on('error', (e) => { clearTimeout(kill); reject(e) })
  p.on('close', (c) => { clearTimeout(kill); c === 0 && out.length ? resolve(Buffer.concat(out)) : reject(new Error('ffmpeg')) })
  p.stdin.on('error', () => {})
  p.stdin.end(buf)
})
/** One slide as jpg / png (chat apps do not take webp as a photo). */
export async function fetchPhoto(urls) {
  const f = await fetchFirst(urls, 'image', 20)
  return f.ext === 'webp' ? { buf: await toJpeg(f.buf), mime: 'image/jpeg', ext: 'jpg' } : f
}

/** All slides, three at a time, in order. A slide that fails is left out. */
export async function fetchPhotos(images) {
  const out = new Array(images.length).fill(null)
  let n = 0
  await Promise.all([0, 1, 2].map(async () => {
    while (n < images.length) { const i = n++; out[i] = await fetchPhoto(images[i]).catch((e) => { console.log(`[tiktok] photo ${i + 1}: ${e.message}`); return null }) }
  }))
  return out.filter(Boolean)
}

/** Address yt-dlp understands: it does not know /photo/ links. */
export const ytdlpUrl = (url) => (isTikTok(url) ? url.replace(/\/photo\/(\d+)/, '/video/$1') : url)

function viaYtdlp(url, maxMb) {
  return new Promise((resolve, reject) => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'dl-'))
    const done = (fn, v) => { fs.rmSync(dir, { recursive: true, force: true }); fn(v) }
    const p = spawn(YTDLP, ['-f', `b[ext=mp4][filesize<${maxMb}M]/bv*[ext=mp4][filesize<${maxMb - 6}M]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b`, '--merge-output-format', 'mp4',
      '--no-playlist', '--force-ipv4', '--max-filesize', `${maxMb}M`, '-o', path.join(dir, 'media.%(ext)s'), '--', url], { stdio: ['ignore', 'ignore', 'pipe'] })
    let err = ''
    const kill = setTimeout(() => p.kill('SIGKILL'), 150_000)
    p.stderr.on('data', (d) => { err = (err + d).slice(-600) })
    p.on('error', (e) => { clearTimeout(kill); done(reject, e) })
    p.on('close', (code) => {
      clearTimeout(kill)
      try {
        const f = fs.readdirSync(dir).find((n) => /^media\.\w+$/.test(n) && !/\.(part|ytdl)$/.test(n))
        if (code !== 0 || !f) throw new Error(err.split('\n').filter(Boolean).pop() || 'too big')
        const buf = fs.readFileSync(path.join(dir, f))
        if (buf.length > maxMb * 1024 * 1024) throw new Error('too big')
        done(resolve, { buf, ext: path.extname(f).slice(1).toLowerCase() })
      } catch (e) { done(reject, e) }
    })
  })
}

async function photoResult(post) {
  const photos = await fetchPhotos(post.images.slice(0, 35))
  if (!photos.length) throw new Error('the photos could not be downloaded')
  const audio = post.music.length ? await fetchFirst(post.music, 'audio', 20).catch(() => null) : null
  return { title: post.title, photos, total: post.images.length, video: null, audio: audio && { ...audio, title: post.musicTitle || 'TikTok sound' } }
}

/** For the bots: link -> { title, photos: [{buf,mime,ext}], total, video: {buf} | null, audio: {buf,mime,ext,title} | null }. */
export async function getSocial(url, maxMb = 49) {
  const at = isTikTok(url) ? await resolveTikTok(url) : null
  if (at) {
    // a known photo post: every way there is. A video: one quick try, yt-dlp is next
    const post = await tiktokPost(url, at, !at.photo).catch((e) => { if (at.photo) throw e; return null })
    if (post?.images.length) return photoResult(post)
    if (post?.video.length) {
      try { return { title: post.title, photos: [], video: await fetchFirst(post.video, 'video', maxMb), audio: null } } catch {}
    }
  }
  let f = null, err = null
  try { f = await viaYtdlp(ytdlpUrl(at?.url || url), maxMb) } catch (e) { err = e }
  if (at && (!f || /^(mp3|m4a|opus|ogg)$/.test(f.ext)) && !/too big/.test(err?.message || '')) {   // only the sound: a photo post behind a /video/ link
    const post = await tiktokPost(url, at).catch(() => null)
    if (post?.images.length) return photoResult(post)
    throw err || new Error('photo post: only the sound was found')
  }
  if (!f) throw err
  const t = sniff(f.buf)
  if (t?.kind === 'image') return { title: '', photos: [{ buf: f.buf, mime: t.mime, ext: t.ext }], total: 1, video: null, audio: null }
  return { title: '', photos: [], video: { buf: f.buf }, audio: null }
}

// ---------- slides for the app, sent through this server: the phone never meets TikTok's 403 or an expired address ----------
const albums = new Map()   // id -> { at, images }
const KEEP_MS = 40 * 60_000
export function album(images) {
  const id = crypto.randomBytes(12).toString('hex')
  albums.set(id, { at: Date.now(), images })
  if (albums.size > 1000) albums.delete(albums.keys().next().value)
  return id
}
export const ALBUM_RE = /^\/api\/dl\/img\/([a-f0-9]{24})\/(\d{1,2})\.jpg$/
export async function albumPhoto(pathname) {
  const m = ALBUM_RE.exec(pathname)
  const a = m && albums.get(m[1])
  const urls = a?.images[+m[2] - 1]
  return urls ? fetchPhoto(urls) : null
}
setInterval(() => { for (const [id, a] of albums) if (Date.now() - a.at > KEEP_MS) albums.delete(id) }, 60_000).unref()
