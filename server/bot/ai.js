// Zanebot AI: questions and photo reading (Gemini). Used by the .ai command and by the app's AI page.
// The key stays on this server (GEMINI_API_KEY in /etc/ms-bot.env); without it the tool is off everywhere.
// Every question costs money, so there is a daily limit per number and one for the whole server.
import fs from 'node:fs'
import path from 'node:path'

const KEY = () => process.env.GEMINI_API_KEY || ''
const MODEL = () => (process.env.GEMINI_MODEL || 'gemini-3.8-flash').replace(/[^\w.-]/g, '')
const lim = (name, d) => { const v = Number(process.env[name]); return Number.isFinite(v) && process.env[name] !== '' && process.env[name] != null ? v : d }
export const AI_FREE = () => lim('AI_FREE_DAY', 5)
export const AI_PRO = () => lim('AI_PRO_DAY', 50)
const AI_ALL = () => lim('AI_TOTAL_DAY', 1000)

const FILE = path.join(path.resolve(process.env.SESSIONS_DIR || './sessions'), '..', 'ai-usage.json')
const today = () => new Date(Date.now() + 5.5 * 3600_000).toISOString().slice(0, 10)   // the day changes at midnight in Sri Lanka
let use = { day: '', all: 0, n: {} }
try { const u = JSON.parse(fs.readFileSync(FILE, 'utf8')); if (u && typeof u.n === 'object' && u.n) use = { day: String(u.day), all: Number(u.all) || 0, n: u.n } } catch {}
const roll = () => { if (use.day !== today()) use = { day: today(), all: 0, n: {} } }
const save = () => { try { fs.writeFileSync(FILE, JSON.stringify(use), { mode: 0o600 }) } catch {} }

export const aiReady = () => !!KEY()
export const aiLeft = (n, pro) => { roll(); return Math.max(0, (pro ? AI_PRO() : AI_FREE()) - (use.n[n] || 0)) }

const SYSTEM = 'You are the assistant inside Zanebot, a WhatsApp bot app. Answer in the language and script the person writes in ' +
  '(Sinhala, Singlish, Tamil, Tanglish or English). Be correct, friendly and short: this is read on a phone. Use *single stars* for bold, no tables and no headings. ' +
  'If you are not sure, say so. You cannot do anything in the app or in WhatsApp yourself, so never say that you did.'

export const AI_ERRORS = {
  off: 'AI is not switched on yet.',
  empty: 'Type a question or add a photo.',
  bad_photo: 'That photo cannot be read. Use a JPG, PNG or WebP under 5 MB.',
  limit: 'You have used all your AI questions for today. Come back tomorrow.',
  busy: 'AI is busy right now. Try again in a little while.',
  wait: 'Wait for the last answer first.',
  refused: 'AI cannot answer that one.'
}
const err = (code) => Object.assign(new Error(code), { ai: code })

const typeOf = (b) => b[0] === 0xff && b[1] === 0xd8 ? 'image/jpeg' : b.slice(0, 4).toString('hex') === '89504e47' ? 'image/png'
  : b.slice(0, 4).toString() === 'RIFF' && b.slice(8, 12).toString() === 'WEBP' ? 'image/webp' : ''

const running = new Set()

/** One question. n = the number it is counted on, history = [{ me: true|false, text }] (oldest first), image = Buffer. */
export async function askAi({ n, pro, text, image, history }) {
  if (!aiReady()) throw err('off')
  const q = String(text || '').trim().slice(0, 4000)
  if (!q && !image) throw err('empty')
  let mime = ''
  if (image) { mime = typeOf(image); if (!mime || image.length > 5_000_000) throw err('bad_photo') }
  if (aiLeft(n, pro) <= 0) throw err('limit')
  if (use.all >= AI_ALL()) throw err('busy')
  if (running.has(n)) throw err('wait')

  // roles have to take turns and start with the person: anything else in the history is dropped
  const contents = []
  for (const h of (Array.isArray(history) ? history : []).slice(-10)) {
    const t = String(h?.text || '').trim().slice(0, 2000), role = h?.me === true ? 'user' : 'model'
    if (!t || (contents.length ? contents[contents.length - 1].role === role : role !== 'user')) continue
    contents.push({ role, parts: [{ text: t }] })
  }
  if (contents.length && contents[contents.length - 1].role === 'user') contents.pop()
  contents.push({ role: 'user', parts: [...(image ? [{ inline_data: { mime_type: mime, data: image.toString('base64') } }] : []), { text: q || 'What is in this photo?' }] })

  // counted before the call, given back if it fails: many requests at once cannot get past the limit
  running.add(n)
  const day = use.day
  use.n[n] = (use.n[n] || 0) + 1; use.all++
  const back = () => { if (use.day === day) { use.n[n] = Math.max(0, (use.n[n] || 0) - 1); use.all = Math.max(0, use.all - 1) } }
  try {
    let r, j
    try {
      r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${MODEL()}:generateContent`, {
        method: 'POST', signal: AbortSignal.timeout(50_000),
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': KEY() },   // in a header: never in a URL or a log
        body: JSON.stringify({ system_instruction: { parts: [{ text: SYSTEM }] }, contents, store: false, generationConfig: { maxOutputTokens: 4096 } })
      })
      j = await r.json()
    } catch (e) { console.log('[ai] ' + (e?.name || 'error')); throw err('busy') }
    if (!r.ok) { console.log(`[ai] ${r.status} ${String(j?.error?.status || '')}`); throw err('busy') }
    const out = (j?.candidates?.[0]?.content?.parts || []).filter((p) => !p.thought).map((p) => p.text || '').join('').replace(/\*\*(.+?)\*\*/g, '*$1*').trim()
    if (!out) throw err('refused')
    return { text: out.slice(0, 8000), left: aiLeft(n, pro) }
  } catch (e) {
    if (e.ai !== 'refused') back()
    throw e
  } finally { running.delete(n); save() }
}
