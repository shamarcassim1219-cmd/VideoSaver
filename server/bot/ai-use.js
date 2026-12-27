// How much of the AI helper's day is used, for Shamar. Cloudflare gives 10,000 "neurons" a day for free and starts again at 00:00 UTC (5:30 in
// Sri Lanka). Cloudflare's own number is shown when the key may read it, else what this server counted from the answers.
import fs from 'node:fs'

const LIMIT = 10_000, KEEP = 14
// neurons for a million tokens (in, out): developers.cloudflare.com/workers-ai/platform/pricing
const RATE = { '@cf/google/gemma-4-26b-a4b-it': [9091, 27273] }
let file = '', days = {}, cache = null
export const utcDay = (t = Date.now()) => new Date(t).toISOString().slice(0, 10)

export function initAiUse(path) {
  file = path
  try { days = JSON.parse(fs.readFileSync(file, 'utf8')) } catch { days = {} }
}
/** After every answer. usage: { prompt_tokens, completion_tokens } */
export function noteAi(model, usage) {
  const d = (days[utcDay()] ||= { n: 0, neurons: 0 }), r = RATE[model] || [9091, 27273]
  d.n++
  d.neurons += ((Number(usage?.prompt_tokens) || 0) * r[0] + (Number(usage?.completion_tokens) || 0) * r[1]) / 1e6
  for (const k of Object.keys(days).sort().slice(0, -KEEP)) delete days[k]
  if (file) try { fs.writeFileSync(file + '.tmp', JSON.stringify(days)); fs.renameSync(file + '.tmp', file) } catch { /* shown again after the next answer */ }
}
async function fromCloudflare(token, account) {
  const query = 'query($a:String!,$d:Date!){viewer{accounts(filter:{accountTag:$a}){aiInferenceAdaptiveGroups(limit:200,filter:{date_geq:$d}){count sum{totalNeurons} dimensions{date}}}}}'
  const r = await fetch('https://api.cloudflare.com/client/v4/graphql', {
    method: 'POST', signal: AbortSignal.timeout(8000), headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ query, variables: { a: account, d: utcDay(Date.now() - 6 * 86400_000) } })
  })
  const l = (await r.json())?.data?.viewer?.accounts?.[0]?.aiInferenceAdaptiveGroups
  if (!Array.isArray(l)) return null
  const out = {}
  for (const g of l) { const d = (out[g.dimensions.date] ||= { n: 0, neurons: 0 }); d.n += g.count; d.neurons += g.sum.totalNeurons }
  return out
}
/** { used, limit, left, percent, answers, answersLeft, resetAt, exact } */
export async function aiUse({ token = '', account = '' } = {}) {
  if (token && (!cache || Date.now() - cache.at > 60_000)) {
    let d = null
    try { d = await fromCloudflare(token, account) } catch { /* the own count then */ }
    cache = { at: Date.now(), days: d }
  }
  const all = cache?.days || days, today = all[utcDay()] || { n: 0, neurons: 0 }
  const sum = Object.values(all).reduce((a, d) => ({ n: a.n + d.n, neurons: a.neurons + d.neurons }), { n: 0, neurons: 0 })
  const each = sum.n ? sum.neurons / sum.n : 100, used = Math.round(today.neurons), left = Math.max(0, LIMIT - used)
  return { used, limit: LIMIT, left, percent: Math.min(100, Math.round(used / LIMIT * 100)), answers: today.n, answersLeft: Math.floor(left / Math.max(1, each)), resetAt: Date.parse(utcDay(Date.now() + 86400_000)), exact: !!cache?.days }
}
