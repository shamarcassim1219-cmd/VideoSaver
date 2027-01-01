// What a link shows in a chat: the picture, the title and one line, like in WhatsApp.
// Only links that the owner writes are looked up here (WhatsApp does the same). A link somebody sent brings its own
// picture along: opening it by ourselves could use up a one-time link, or tell a stranger that it was read.
import { safeGet } from './social.js'

const LINK = /(?:https?:\/\/|www\.)[^\s]+/i
export const firstLink = (t) => (LINK.exec(String(t || ''))?.[0] || '').replace(/[)\]>.,;!?'"]+$/, '')

/** The code of a group invite link, or ''. */
export const inviteCode = (t) => /chat\.whatsapp\.com\/(?:invite\/)?([A-Za-z0-9_-]{10,40})/i.exec(String(t || ''))?.[1] || ''

const NAMED = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', hellip: '…', ndash: '–', mdash: '—', rsquo: '’', lsquo: '‘', ldquo: '“', rdquo: '”' }
const plain = (s, n) => String(s || '').replace(/&(?:#(\d{1,7})|#x([0-9a-f]{1,6})|([a-z]{2,8}));/gi, (all, d, h, w) => {
  if (w) return NAMED[w.toLowerCase()] ?? all
  const c = d ? +d : parseInt(h, 16)
  return c > 31 && c <= 0x10ffff && !(c >= 0xd800 && c <= 0xdfff) ? String.fromCodePoint(c) : ' '
}).replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, n)

/** The head of a page -> {title, description, image}. */
export function readHead(html, base) {
  const h = String(html || '').slice(0, 700_000), meta = {}
  for (const m of h.matchAll(/<meta\b[^>]{0,3000}>/gi)) {
    const a = {}
    for (const x of m[0].matchAll(/([a-z:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/gi)) a[x[1].toLowerCase()] = x[2] ?? x[3] ?? x[4] ?? ''
    const k = (a.property || a.name || '').toLowerCase()
    if (k && a.content && !(k in meta)) meta[k] = a.content
  }
  const title = plain(meta['og:title'] || meta['twitter:title'] || /<title[^>]*>([^<]{1,600})/i.exec(h)?.[1], 200)
  const description = plain(meta['og:description'] || meta['twitter:description'] || meta.description, 300)
  let image = ''
  try { const u = plain(meta['og:image:secure_url'] || meta['og:image'] || meta['twitter:image'] || meta['twitter:image:src'], 2000); if (u) image = new URL(u, base).toString() } catch {}
  return { title, description, image: /^https?:/.test(image) ? image : '' }
}

async function body(r, most) {
  const parts = []
  let n = 0
  for await (const c of r.body || []) { n += c.length; parts.push(c); if (n > most) break }
  return { buf: Buffer.concat(parts), over: n > most }
}

async function look(link, get) {
  const url = /^https?:/i.test(link) ? link : 'https://' + link
  const u = new URL(url), host = u.hostname.toLowerCase().replace(/^(www|m)\./, '')
  let out = null
  // YouTube and TikTok have an address that only tells the title and the picture
  const ask = /(^|\.)(youtube\.com|youtu\.be)$/.test(host) ? 'https://www.youtube.com/oembed?format=json&url=' : /(^|\.)tiktok\.com$/.test(host) ? 'https://www.tiktok.com/oembed?url=' : ''
  if (ask) {
    try {
      const r = await get(ask + encodeURIComponent(url), {}, 5000), j = r.ok ? JSON.parse((await body(r, 200_000)).buf.toString()) : null
      if (j?.title) out = { title: plain(j.title, 200), description: plain(j.author_name, 100), image: /^https:/.test(j.thumbnail_url) ? j.thumbnail_url : '' }
    } catch {}
  }
  if (!out) {
    const r = await get(url, { headers: { accept: 'text/html,*/*;q=0.5' } }, 6000)
    const type = r.headers.get('content-type') || ''
    if (!r.ok || !/html/i.test(type)) { r.body?.cancel?.().catch(() => {}); return null }
    const { buf } = await body(r, 700_000)
    let text
    try { text = new TextDecoder(/charset=["']?([\w-]+)/i.exec(type)?.[1] || 'utf-8').decode(buf) } catch { text = buf.toString() }
    out = readHead(text, r.url || url)
  }
  if (!out.title) return null
  let pic = null
  if (out.image) {
    try {
      const r = await get(out.image, { headers: { accept: 'image/*' } }, 5000)
      if (r.ok && /^image\/(?!svg)/i.test(r.headers.get('content-type') || '')) { const b = await body(r, 5_000_000); if (!b.over && b.buf.length > 100) pic = b.buf } else r.body?.cancel?.().catch(() => {})
    } catch {}
  }
  return { url, title: out.title, description: out.description, pic }
}

const kept = new Map()   // link -> {at, p}: the app asks while it is being written, and sending uses the same answer
let busy = 0
/** {url, title, description, pic: Buffer | null}, or null when the page says nothing. Never throws. */
export function linkInfo(link, get = safeGet) {
  const k = String(link || '').slice(0, 2000), now = Date.now(), had = kept.get(k)
  if (!k) return Promise.resolve(null)
  if (had && now - had.at < 10 * 60_000) return had.p
  if (busy >= 12) return Promise.resolve(null)
  busy++
  const p = look(k, get).catch(() => null).finally(() => { busy-- })
  kept.set(k, { at: now, p })
  p.then((x) => { if (!x) setTimeout(() => { if (kept.get(k)?.p === p) kept.delete(k) }, 30_000).unref?.() })
  while (kept.size > 60) kept.delete(kept.keys().next().value)
  return p
}
