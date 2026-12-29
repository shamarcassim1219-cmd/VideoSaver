// Small look-ups used by the WhatsApp and the Telegram bot. All of them are free services that need no key.
import dns from 'node:dns'
import { msReady, msTranslate } from './ms-tr.js'

export const BOT_UA = 'ZanebotServer/1.0 (https://zanebot.online)'   // Wikipedia and others want to know who asks
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
/** JSON from a free service. Busy or no answer: asked once more. */
export async function look(url, opt = {}) {
  for (let i = 0; ; i++) {
    let wait = 700
    try {
      const r = await fetch(url, { ...opt, signal: AbortSignal.timeout(15_000), headers: { 'user-agent': BOT_UA, accept: 'application/json', ...opt.headers } })
      if (r.ok) return await r.json()
      const e = new Error('http ' + r.status)
      if (i || !(r.status === 429 || r.status >= 500)) { e.last = true; throw e }
      wait = Math.min(4, +r.headers.get('retry-after') || 1.5) * 1000
    } catch (e) { if (i || e.last) throw e }
    await sleep(wait)
  }
}

// One try, no waiting for a busy service: the next one is asked instead.
export async function fast(url, ms = 5000) {
  const r = await fetch(url, { signal: AbortSignal.timeout(ms), headers: { 'user-agent': BOT_UA, accept: 'application/json' } })
  if (!r.ok) { try { await r.body?.cancel() } catch {} ; throw new Error('http ' + r.status) }
  return r.json()
}
const TR = [
  async (q, lang, sl) => {
    const d = await fast(`https://translate.googleapis.com/translate_a/single?client=gtx&sl=${sl}&tl=${lang}&dt=t&q=${encodeURIComponent(q)}`)
    return { text: (d[0] || []).map((x) => x[0]).join(''), from: d[2] || '?' }
  },
  async (q, lang, sl) => {
    const d = await fast(`https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=${sl}&tl=${lang}&q=${encodeURIComponent(q)}`), x = d?.[0]
    return { text: Array.isArray(x) ? x[0] : x || '', from: Array.isArray(x) && x[1] || '?' }
  },
  (q, lang, sl) => msTranslate(q, lang, sl),
  async (q, lang, sl) => {   // takes short texts only
    if (q.length > 480) throw new Error('too long')
    const m = await fast(`https://api.mymemory.translated.net/get?langpair=${sl === 'auto' ? 'autodetect' : sl}%7C${lang}&q=${encodeURIComponent(q)}`)
    if (Number(m?.responseStatus) !== 200) throw new Error('no translation')
    return { text: m.responseData?.translatedText || '', from: m.responseData?.detectedLanguage || '?' }
  }
]
const sulk = [0, 0, 0, 0]   // a service that said no is asked last for a while
/** { text, from } - text in the language [to] ("si", "en", "ta" ...). When a service is slow the next one is asked beside it; the first answer counts. */
export function translate(text, to, from) {
  const lang = /^[a-z]{2,3}(-[a-z]{2,4})?$/i.test(to) ? to : 'en', sl = /^[a-z]{2}$/.test(from || '') ? from : 'auto', q = String(text).slice(0, 4000)
  const now = Date.now(), order = [0, 1, ...(msReady(q.length) ? [2] : []), 3].sort((a, b) => (sulk[a] > now) - (sulk[b] > now) || a - b)
  return new Promise((yes, no) => {
    let at = 0, open = 0, done = false, timer = null
    const next = () => {
      clearTimeout(timer)
      if (done) return
      if (at >= order.length) { if (!open) { done = true; no(new Error('no translation')) } return }
      const i = order[at++]
      open++
      timer = setTimeout(next, at === 1 ? 900 : 1500)
      TR[i](q, lang, sl).then((r) => {
        open--
        if (!r.text) return next()
        sulk[i] = 0
        if (!done) { done = true; clearTimeout(timer); yes(r) }
      }, (e) => {
        open--
        if (/^http (403|429|5)/.test(e?.message)) sulk[i] = Date.now() + 5 * 60_000
        next()
      })
    }
    next()
  })
}

const ZONES = Intl.supportedValuesOf('timeZone')
/** "Asia/Dubai", "dubai" or "new york" -> { tz, name }, or null. */
export async function placeZone(q) {
  const s = String(q || '').trim()
  if (!s) return { tz: 'Asia/Colombo', name: 'Sri Lanka' }
  if (/^(utc|gmt)$/i.test(s)) return { tz: 'UTC', name: 'UTC' }
  const key = s.toLowerCase().replace(/\s+/g, '_')
  const z = ZONES.find((x) => x.toLowerCase() === key) || ZONES.find((x) => x.toLowerCase().split('/').pop() === key)
  if (z) return { tz: z, name: z.split('/').pop().replace(/_/g, ' ') }
  try { new Intl.DateTimeFormat('en', { timeZone: s }); if (s.includes('/')) return { tz: s, name: s.split('/').pop().replace(/_/g, ' ') } } catch {}
  const p = (await look(`https://geocoding-api.open-meteo.com/v1/search?count=1&name=${encodeURIComponent(s.slice(0, 80))}`).catch(() => null))?.results?.[0]
  return p?.timezone ? { tz: p.timezone, name: [p.name, p.country].filter((x, i, a) => x && a.indexOf(x) === i).join(', ') } : null
}

const clean = (h) => String(h || '').replace(/<style[\s\S]*?<\/style>/g, '').replace(/<[^>]+>/g, '').replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#0?39;/g, "'").replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim()
/** What an English word means: [{ part, text, example }], up to three kinds. */
export async function meaning(word) {
  const d = await look(`https://en.wiktionary.org/api/rest_v1/page/definition/${encodeURIComponent(word.toLowerCase())}`)
  return (d.en || []).slice(0, 6).map((x) => {
    const one = x.definitions.map((y) => ({ text: clean(y.definition), example: clean(y.parsedExamples?.[0]?.example || y.examples?.[0]) })).find((y) => y.text)
    return one && { part: x.partOfSpeech, ...one }
  }).filter(Boolean).slice(0, 3)
}

/** The first of the pages [test] likes: { title, text, picture, about, url } from English Wikipedia. */
export async function wikiPage(search, test = () => true) {
  const j = await look(`https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&generator=search&gsrlimit=5&gsrsearch=${encodeURIComponent(search)}&prop=extracts%7Cpageimages%7Cdescription%7Cinfo&inprop=url&exintro=1&explaintext=1&exlimit=max&piprop=thumbnail&pithumbsize=640&pilicense=any`)
  const all = (j.query?.pages || []).sort((a, b) => a.index - b.index)
  const p = all.find((x) => x.extract && !/may refer to/.test(x.extract.slice(0, 200)) && test(x))
  return p ? { title: p.title, text: p.extract.trim(), about: p.description || '', picture: p.thumbnail?.source || '', url: p.fullurl || '' } : null
}

let lands = null, landsAt = 0
/** A country by name, short name or code, or null. */
export async function country(q) {
  if (!lands || Date.now() - landsAt > 7 * 86400_000) {
    lands = await look('https://raw.githubusercontent.com/mledoze/countries/master/dist/countries.json').catch((e) => { if (lands) return lands; throw e })
    landsAt = Date.now()
  }
  const s = q.trim().toLowerCase(), names = (x) => [x.name.common, x.name.official, x.cca2, x.cca3, ...(x.altSpellings || [])].map((n) => n.toLowerCase())
  const x = lands.find((l) => names(l).includes(s)) || (s.length > 2 && lands.find((l) => l.name.common.toLowerCase().includes(s)))
  if (!x) return null
  const people = await look(`https://api.worldbank.org/v2/country/${x.cca2}/indicator/SP.POP.TOTL?format=json&mrnev=1`).then((j) => j[1]?.[0]?.value, () => null)
  return {
    name: x.name.common, flag: x.flag || '', code: x.cca2.toLowerCase(), capital: (x.capital || []).join(', ') || '-', region: [x.subregion, x.region].filter((r, i, a) => r && a.indexOf(r) === i).join(', '), area: x.area, people,
    languages: Object.values(x.languages || {}).join(', ') || '-', money: Object.entries(x.currencies || {}).map(([k, v]) => `${v.name} (${k})`).join(', ') || '-', call: (x.idd?.root || '') + (x.idd?.suffixes?.length === 1 ? x.idd.suffixes[0] : '')
  }
}

/** An anime by name, or null. */
export async function anime(q) {
  const query = 'query($s:String){Page(perPage:1){media(search:$s,type:ANIME,isAdult:false){title{romaji english} seasonYear averageScore episodes status genres description(asHtml:false) coverImage{extraLarge}}}}'
  const j = await look('https://graphql.anilist.co', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ query, variables: { s: q.slice(0, 100) } }) })
  const x = j.data?.Page?.media?.[0]
  return x ? { title: x.title.english || x.title.romaji, year: x.seasonYear, score: x.averageScore ? x.averageScore / 10 : null, episodes: x.episodes, status: String(x.status || '').toLowerCase().replace(/_/g, ' '), genres: x.genres || [], text: clean(String(x.description || '').replace(/<br\s*\/?>/g, ' ')), picture: x.coverImage?.extraLarge || '' } : null
}

/** The address behind a name like google.com (an address is given back as it is). */
export async function ipOf(name) {
  const host = String(name).trim().toLowerCase().replace(/^https?:\/\//, '').replace(/[/?#].*$/, '')
  if (/^[\d.]+$/.test(host) || host.includes(':')) return host
  return (await dns.promises.lookup(host).catch(() => null))?.address || ''
}
