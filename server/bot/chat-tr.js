// A chat in two languages: what the user writes (Sinhala, Tamil, or the same in English letters) goes out in the
// language of the other person, and what comes in is shown in the user's own. Free look-ups only, no AI.
import { fast, translate } from './helpers.js'
import { isBoth, isEnglish, sinhala } from './singlish.js'

export const LANGS = ['en', 'ar', 'si', 'ta', 'hi', 'ko', 'ja', 'zh-CN', 'ms', 'id', 'tl', 'th', 'vi', 'ne', 'bn', 'ur', 'ml', 'te', 'dv', 'it', 'fr', 'de', 'es', 'pt', 'ru', 'pl', 'ro', 'el', 'tr', 'iw', 'fa', 'nl', 'sv', 'no']
const MINE = ['si', 'ta', 'en']
const SCRIPT = /[\u0D80-\u0DFF\u0B80-\u0BFF]/

/** Is it Sinhala or Tamil in English letters? 'yes', 'no', or 'maybe' (then the free service says which language it is). */
export function roman(text, mine) {
  if (mine === 'en' || SCRIPT.test(text)) return 'no'
  const w = String(text).toLowerCase().replace(/https?:\S+|[@#]\S+/g, ' ').match(/[a-z']+/g) || []
  if (!w.length || w.join('').length < String(text).replace(/https?:\S+|[^\p{L}]/gu, '').length * 0.6) return 'no'
  const own = mine === 'si' ? w.filter((x) => sinhala(x) && !isBoth(x)).length : 0, en = w.filter((x) => isEnglish(x)).length
  if (own && (own / w.length >= 0.3 || own >= en)) return 'yes'
  if (en / w.length >= 0.5) return 'no'
  return own ? 'yes' : 'maybe'
}

/** The user's own corrections: { word: 'how it is right' }. */
export const cleanFix = (o) => Object.fromEntries(Object.entries(o && typeof o === 'object' && !Array.isArray(o) ? o : {}).slice(0, 400)
  .map(([k, v]) => [String(k).toLowerCase().slice(0, 40), String(v ?? '').trim().slice(0, 60)]).filter(([k, v]) => /^[a-z']+$/.test(k) && v))

/** The same words in Sinhala or Tamil letters, and each word with what it became. English words, links, names and numbers stay. */
export async function toScript(text, mine, fix = {}) {
  const parts = String(text).split(/(\s+)/), out = [...parts], runs = [], pairs = []
  let run = null, n = 0
  parts.forEach((p, i) => {
    if (!p.trim()) { if (/\n/.test(p)) run = null; return }
    n++
    const m = /^([^\p{L}\d@#]*)([a-z']+)([^a-z]*)$/iu.exec(p), w = m?.[2].toLowerCase()
    if (!m) { run = null; return }
    const own = Object.hasOwn(fix, w) ? (SCRIPT.test(fix[w]) || fix[w].toLowerCase() === w ? fix[w] : mine === 'si' ? sinhala(fix[w]) || fix[w] : fix[w]) : mine === 'si' ? sinhala(w) : ''
    if (own) { out[i] = m[1] + own + m[3]; pairs.push([w, own]); run = null; return }
    if (isEnglish(w) || (n > 1 && /^[A-Z]/.test(m[2])) || w.length < 2) { run = null; return }   // English, or a name
    if (!run || run.length > 12) runs.push(run = [])
    run.push({ i, w, m })
    if (m[3]) run = null
  })
  await Promise.all(runs.map(async (r) => {
    let got = []
    try {
      const d = await fast(`https://inputtools.google.com/request?text=${encodeURIComponent(r.map((x) => x.w).join(' '))}&itc=${mine}-t-i0-und&num=1&cp=0&cs=1&ie=utf-8&oe=utf-8`, 1500)   // not there in time: the word stays as it was typed
      if (d?.[0] === 'SUCCESS') got = (d[1] || []).map((x) => x?.[1]?.[0] || '').join(' ').trim().split(/\s+/).filter(Boolean)
    } catch {}
    if (!got.length) return   // the word stays as it was typed
    if (got.length === r.length) r.forEach((x, k) => { out[x.i] = x.m[1] + got[k] + x.m[3]; pairs.push([x.w, got[k]]) })
    else { r.forEach((x, k) => { out[x.i] = k ? '' : x.m[1] + got.join(' ') + r.at(-1).m[3] }) }
  }))
  return { text: out.join('').replace(/ {2,}/g, ' '), pairs }
}

// long texts in pieces, cut where a sentence ends
function pieces(t) {
  const out = []
  let s = t
  while (s.length > 700) {
    const c = s.slice(0, 700), i = Math.max(c.lastIndexOf('\n'), c.lastIndexOf('. ') + 1, c.lastIndexOf('? ') + 1), j = i > 200 ? i : c.lastIndexOf(' ') > 200 ? c.lastIndexOf(' ') : 700
    out.push(s.slice(0, j)); s = s.slice(j)
  }
  return [...out, s]
}

const kept = new Map(), asks = new Map()
let busy = 0
const line = []
const slot = async () => { if (busy < 10) { busy++; return } await new Promise((r) => line.push(r)) }
const free = () => { const n = line.shift(); n ? n() : busy-- }

/** { text, read, pairs } - read = the same in the user's letters when it was typed with English letters. text '' = nothing to translate. */
export async function turn(text, to, mine, out, fix = {}) {
  const t = String(text).trim(), used = Object.keys(fix).filter((w) => t.toLowerCase().includes(w)).map((w) => w + '=' + fix[w]).join(',')
  const k = `${to}|${mine}|${out ? 1 : 0}|${used}|${t}`
  if (!/\p{L}/u.test(t.replace(/https?:\S+/g, ''))) return { text: '' }
  if (kept.has(k)) { const v = kept.get(k); kept.delete(k); kept.set(k, v); return v }
  if (!out) await slot()   // what somebody is writing right now never waits behind old messages
  try {
    let src = t, read = '', pairs = [], first = null
    let how = out ? roman(t, mine) : 'no'
    if (how === 'maybe') {
      first = await translate(t.slice(0, 700), to).catch(() => null)
      how = first && first.from !== '?' && !String(first.from).startsWith(mine) && first.from === 'en' ? 'no' : 'yes'
    }
    if (how === 'yes') { const r = await toScript(t, mine, fix); if (SCRIPT.test(r.text)) { src = read = r.text; pairs = r.pairs } }
    const from = out && SCRIPT.test(src) ? mine : undefined, got = []
    let lang = ''
    if (from !== to) for (const p of pieces(src)) { const d = first && !read && p === t ? first : await translate(p, to, from); lang = lang || d.from; got.push(d.text) }
    let done = from === to ? src : got.join(src.includes('\n') ? '\n' : ' ').trim()
    if (!done) throw new Error('empty')
    if (!out && (lang === to || done.toLowerCase() === t.toLowerCase())) done = ''   // it is in the user's language already
    const v = { text: done, ...(read ? { read, pairs } : {}) }
    kept.set(k, v); if (kept.size > 4000) kept.delete(kept.keys().next().value)
    return v
  } finally { if (!out) free() }
}

/** POST /api/chat/tr { to, mine, out, texts: [..] } -> { list: [{ text, read } | null] }; null = did not work. */
export async function trRoute(body, who) {
  const to = String(body.to || ''), mine = MINE.includes(body.mine) ? body.mine : 'si', fix = cleanFix(body.fix)
  const texts = (Array.isArray(body.texts) ? body.texts : []).slice(0, 20).map((x) => String(x ?? '').slice(0, 4000))
  if (!LANGS.includes(to) || !texts.length) return [400, { error: 'bad_language', message: 'Choose a language.' }]
  const now = Date.now(), a = (asks.get(who) || []).filter((x) => x > now - 3_600_000)
  if (a.length + texts.length > 900 || a.filter((x) => x > now - 60_000).length + texts.length > 120) return [429, { error: 'too_many', message: 'Too many translations. Wait a moment.' }]
  for (let i = 0; i < texts.length; i++) a.push(now)
  asks.set(who, a); if (asks.size > 5000) asks.delete(asks.keys().next().value)
  const list = await Promise.all(texts.map((t) => turn(t, to, mine, body.out === true, fix).catch(() => null)))
  return [200, { ok: true, list }]
}
