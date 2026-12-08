// Text to voice (Google TTS) with a saved default language, Sinhala auto-detect and voice-note output.
import { spawn, spawnSync } from 'node:child_process'

export const TTS_LANGS = {
  si: 'Sinhala', en: 'English', ta: 'Tamil', hi: 'Hindi', ar: 'Arabic', ur: 'Urdu', bn: 'Bengali', ml: 'Malayalam',
  te: 'Telugu', ja: 'Japanese', ko: 'Korean', zh: 'Chinese', fr: 'French', es: 'Spanish', de: 'German',
  it: 'Italian', pt: 'Portuguese', ru: 'Russian', id: 'Indonesian', th: 'Thai', tr: 'Turkish', ne: 'Nepali'
}
export const ttsLangList = (p) => Object.entries(TTS_LANGS).map(([k, v]) => `${k} - ${v}`).join('\n') + `\n\nUse: ${p}ttslang si`

// Script of the text decides the language when it is Sinhala or Tamil, whatever the default is
export function detectLang(text, fallback = 'en') {
  if (/[඀-෿]/.test(text)) return 'si'
  if (/[஀-௿]/.test(text)) return 'ta'
  return TTS_LANGS[fallback] ? fallback : 'en'
}

// ".tts si hello" / ".tts hello": returns { lang, text }
export function parseTts(args, saved) {
  const first = (args[0] || '').toLowerCase()
  if (args.length > 1 && TTS_LANGS[first]) return { lang: first, text: args.slice(1).join(' ') }
  const text = args.join(' ')
  return { lang: detectLang(text, saved), text }
}

// Long text is cut at sentence/space borders (Google accepts about 200 characters per request)
export function chunks(text, max = 190) {
  const out = []
  let rest = text.replace(/\s+/g, ' ').trim()
  while (rest.length > max) {
    let cut = Math.max(rest.lastIndexOf('. ', max), rest.lastIndexOf('? ', max), rest.lastIndexOf('! ', max), rest.lastIndexOf(', ', max), rest.lastIndexOf(' ', max))
    if (cut < 40) cut = max
    out.push(rest.slice(0, cut + 1).trim())
    rest = rest.slice(cut + 1).trim()
  }
  if (rest) out.push(rest)
  return out.slice(0, 6)
}

export async function speak(text, lang, getBuffer) {
  const parts = []
  for (const c of chunks(text)) {
    parts.push(await getBuffer(`https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob&tl=${lang}&q=${encodeURIComponent(c)}`, { headers: { 'User-Agent': 'Mozilla/5.0' } }))
  }
  return Buffer.concat(parts)
}

// mp3 -> ogg/opus so WhatsApp shows it as a real voice message (needs ffmpeg; returns null without it)
let ffOk = null
export function toVoice(mp3) {
  return new Promise((resolve) => {
    try {
      if (ffOk === null) ffOk = spawnSync('ffmpeg', ['-version'], { stdio: 'ignore' }).status === 0
      if (!ffOk) return resolve(null)
      const p = spawn('ffmpeg', ['-v', 'error', '-i', 'pipe:0', '-c:a', 'libopus', '-b:a', '32k', '-f', 'ogg', 'pipe:1'], { stdio: ['pipe', 'pipe', 'ignore'] })
      const out = []
      p.stdout.on('data', (d) => out.push(d))
      p.on('close', (c) => resolve(c === 0 && out.length ? Buffer.concat(out) : null))
      p.on('error', () => resolve(null))
      p.stdin.on('error', () => {})
      p.stdin.end(mp3)
    } catch { resolve(null) }
  })
}
