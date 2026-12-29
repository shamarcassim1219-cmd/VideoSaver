// A chat in two languages: what the user writes (Sinhala, Tamil, or the same in English letters) goes out in the
// language of the other person, and what comes in is shown in the user's own. Free look-ups only, no AI.
import { look, translate } from './helpers.js'

export const LANGS = ['en', 'ar', 'si', 'ta', 'hi', 'ko', 'ja', 'zh-CN', 'ms', 'id', 'tl', 'th', 'vi', 'ne', 'bn', 'ur', 'ml', 'te', 'dv', 'it', 'fr', 'de', 'es', 'pt', 'ru', 'pl', 'ro', 'el', 'tr', 'iw', 'fa', 'nl', 'sv', 'no']
const MINE = ['si', 'ta', 'en']
const words = (s) => new Set(s.split(' '))
// words that are Sinhala when they are written with English letters, also when English has the same letters
const SI = words('mama mata mage man oya oyata oyage oyaa eya eyaa eyata eyage api apita ape umba umbata uba bn ban machan machn mchn eka ekak ekk eke ekata eken meka meke mekata araka oka oke ona one oni nam ne na naha nehe nane neda da ada heta iye dan den daen passe kalin kohomada kohmd mokada mokakda monawada mkk mkd kawda kauda kohe koheda kawadada kiyada kiyala kiyanna kiwwa kyla karanna krnna karala krla karanawa krnwa karana puluwan puluwanda plwn plwnd bari ba bae enna enne enawa ynna yanna yanawa giya awa aawa denna denawa dunna gannawa ganna gatta innawa inna inne hitiya tiyenawa thiyenawa tiyena thiyena tibba hari harida hodai honda hondai godak tikak tika wage nisa ekka saha hama hamadama danne nehe thama thawa tawa wadi adu lassanai adarei suba ayubowan istuti bohoma karunakara samawenna mokut mukut kawuruth ohoma mehema ehema ehenam inn nathuwa nethuwa nathnam')
const EN = words('a an the i you he she it we they him her us them my your his its our their this that these those is am are was were be been being do does did done have has had will would can could should may might must not no yes ok okay and or but if so because when where what who why how which than then there here to of in on at for from with about by as into over after before up down out off again more most some any all every very too just only now today tomorrow yesterday morning night day days week month year time hour minutes good bad new old big small long please thanks thank sorry hello hi hey dear sir madam boss work job office salary money pay paid payment price bank send sent give get got take make made go going gone come coming came see look call called phone number message email photo video file link car bus taxi house home room food water hospital doctor school company meeting leave visa passport ticket flight airport contract problem help need want know think say said tell told ask wait late early ready finish finished start stop open close buy sell order free cheap love like happy friend brother sister mother father family man woman people name address place city country right left first last next same other another busy update whatsapp facebook google online app website password account card cash bill total half full')

/** Words with English letters that are not English: "mama heta enne na". */
export function isRoman(text, mine) {
  if (mine === 'en' || /[\u0D80-\u0DFF\u0B80-\u0BFF]/.test(text)) return false
  const w = String(text).toLowerCase().replace(/https?:\S+|[@#]\S+/g, ' ').match(/[a-z']+/g) || []
  if (!w.length || w.join('').length < String(text).replace(/https?:\S+|[^\p{L}]/gu, '').length * 0.6) return false
  const own = mine === 'si' ? w.filter((x) => SI.has(x) && !EN.has(x)).length : 0, en = w.filter((x) => EN.has(x)).length
  return own / w.length >= 0.25 || en / w.length < 0.4
}

/** The same words in Sinhala or Tamil letters. English words, links, names and numbers stay as they are. */
export async function toScript(text, mine) {
  const parts = String(text).split(/(\s+)/), runs = []
  let run = null
  parts.forEach((p, i) => {
    const m = /^([a-z']+)([^a-z]*)$/i.exec(p), w = m?.[1].toLowerCase()
    const native = m && !(EN.has(w) && !(mine === 'si' && SI.has(w)))
    if (native) {
      if (!run || run.text.length > 160) runs.push(run = { from: i, to: i, text: '' })
      run.to = i; run.text = parts.slice(run.from, i + 1).join('')
      if (m[2] || /\n/.test(parts[i + 1] || '')) run = null
    } else if (p.trim()) run = null
  })
  for (const r of runs) {
    const tail = /[^a-z']*$/i.exec(r.text)[0], core = r.text.slice(0, r.text.length - tail.length).toLowerCase()
    const d = await look(`https://inputtools.google.com/request?text=${encodeURIComponent(core)}&itc=${mine}-t-i0-und&num=1&cp=0&cs=1&ie=utf-8&oe=utf-8`)
    const out = d?.[0] === 'SUCCESS' ? (d[1] || []).map((x) => x?.[1]?.[0] || x?.[0] || '').join(' ').trim() : ''
    if (!out) throw new Error('no letters')
    parts[r.from] = out + tail
    for (let i = r.from + 1; i <= r.to; i++) parts[i] = ''
  }
  return parts.join('')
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
const slot = async () => { if (busy < 5) { busy++; return } await new Promise((r) => line.push(r)) }
const free = () => { const n = line.shift(); n ? n() : busy-- }

/** { text, read } - read = the same in the user's letters when it was typed with English letters. '' = nothing to translate. */
export async function turn(text, to, mine, out) {
  const t = String(text).trim(), k = `${to}|${mine}|${out ? 1 : 0}|${t}`
  if (!/\p{L}/u.test(t.replace(/https?:\S+/g, ''))) return { text: '' }
  if (kept.has(k)) { const v = kept.get(k); kept.delete(k); kept.set(k, v); return v }
  await slot()
  try {
    let src = t, read = ''
    if (out && isRoman(t, mine)) { src = read = await toScript(t, mine) }
    const from = read ? mine : undefined, got = []
    let lang = ''
    if (from !== to) for (const p of pieces(src)) { const d = await translate(p, to, from); lang = lang || d.from; got.push(d.text) }
    let done = from === to ? src : got.join(src.includes('\n') ? '\n' : ' ').trim()
    if (!done) throw new Error('empty')
    if (!out && (lang === to || done.toLowerCase() === t.toLowerCase())) done = ''   // it is in the user's language already
    const v = { text: done, ...(read ? { read } : {}) }
    kept.set(k, v); if (kept.size > 4000) kept.delete(kept.keys().next().value)
    return v
  } finally { free() }
}

/** POST /api/chat/tr { to, mine, out, texts: [..] } -> { list: [{ text, read } | null] }; null = did not work. */
export async function trRoute(body, who) {
  const to = String(body.to || ''), mine = MINE.includes(body.mine) ? body.mine : 'si'
  const texts = (Array.isArray(body.texts) ? body.texts : []).slice(0, 20).map((x) => String(x ?? '').slice(0, 4000))
  if (!LANGS.includes(to) || !texts.length) return [400, { error: 'bad_language', message: 'Choose a language.' }]
  const now = Date.now(), a = (asks.get(who) || []).filter((x) => x > now - 3_600_000)
  if (a.length + texts.length > 900 || a.filter((x) => x > now - 60_000).length + texts.length > 120) return [429, { error: 'too_many', message: 'Too many translations. Wait a moment.' }]
  for (let i = 0; i < texts.length; i++) a.push(now)
  asks.set(who, a); if (asks.size > 5000) asks.delete(asks.keys().next().value)
  const list = await Promise.all(texts.map((t) => turn(t, to, mine, body.out === true).catch(() => null)))
  return [200, { ok: true, list }]
}
