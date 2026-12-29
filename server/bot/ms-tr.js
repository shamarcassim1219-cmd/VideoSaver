// Microsoft Translator, asked when the free look-ups do not answer. The key is written in Shamar, kept encrypted and
// never sent back. It stops by itself before the free part of the month is used up, so that it can never cost money.
import path from 'node:path'
import { readSecure, writeSecure } from './vault.js'

export const FREE = 1_900_000   // letters a month; the free plan has 2,000,000
let file = '', cfg = { key: '', region: '', month: '', used: 0, bad: '' }, timer = null
const month = () => new Date().toISOString().slice(0, 7)
const turn = () => { if (cfg.month !== month()) { cfg.month = month(); cfg.used = 0 } }
const keep = () => { clearTimeout(timer); timer = null; if (file) try { writeSecure(file, cfg) } catch {} }
export function initMsTr(dir) { file = path.join(dir, 'ms-translator.json'); cfg = { ...cfg, ...readSecure(file, {}) }; process.once('exit', () => { if (timer) keep() }) }
export const msReady = (n = 0) => { turn(); return !!cfg.key && !cfg.bad && cfg.used + n <= FREE }

const CODE = { 'zh-CN': 'zh-Hans', iw: 'he', tl: 'fil', no: 'nb' }, BACK = Object.fromEntries(Object.entries(CODE).map(([a, b]) => [b, a]))
async function ask(key, region, q, to, from) {
  const u = `https://api.cognitive.microsofttranslator.com/translate?api-version=3.0&to=${CODE[to] || to}${from && from !== 'auto' ? `&from=${CODE[from] || from}` : ''}`
  const r = await fetch(u, { method: 'POST', signal: AbortSignal.timeout(6000), body: JSON.stringify([{ Text: q }]),
    headers: { 'content-type': 'application/json', 'ocp-apim-subscription-key': key, ...(region ? { 'ocp-apim-subscription-region': region } : {}) } })
  if (!r.ok) { try { await r.body?.cancel() } catch {} ; throw new Error('http ' + r.status) }
  const d = (await r.json())?.[0], l = d?.detectedLanguage?.language
  return { text: d?.translations?.[0]?.text || '', from: BACK[l] || l || from || '?' }
}
export async function msTranslate(q, to, from) {
  if (!msReady(q.length)) throw new Error('off')
  cfg.used += q.length   // counted before it is asked: rather too much than too little
  if (!timer) { timer = setTimeout(keep, 20_000); timer.unref?.() }
  try { return await ask(cfg.key, cfg.region, q, to, from) } catch (e) {
    if (/^http 40[13]/.test(e.message)) { cfg.bad = 'The key does not work any more.'; keep() }
    throw e
  }
}
/** Admin: { key, region } saves after a try with one word; { remove: true } takes it away. */
export async function msAdmin(body) {
  if (body?.remove) { cfg = { ...cfg, key: '', region: '', bad: '' }; keep() } else if (body) {
    const key = String(body.key || '').trim() || cfg.key, region = String(body.region || '').trim().toLowerCase().replace(/\s+/g, '')
    if (!/^[A-Za-z0-9]{20,128}$/.test(key)) return { error: 'bad_key', message: 'Copy KEY 1 from Azure and paste it here.' }
    if (region && !/^[a-z0-9]{2,40}$/.test(region)) return { error: 'bad_region', message: 'The region is one word, like southeastasia.' }
    try { if (!(await ask(key, region, 'Good morning', 'si', 'en')).text) throw new Error('empty') } catch (e) {
      return { error: 'bad_key', message: /^http 40[13]/.test(e.message) ? 'Azure did not accept it. Check the key and the region.' : 'Azure did not answer. Please try again.' }
    }
    turn(); cfg = { ...cfg, key, region, bad: '' }; keep()
  }
  turn()
  return { ok: true, keySet: !!cfg.key, region: cfg.region, used: cfg.used, free: FREE, bad: cfg.bad }
}
