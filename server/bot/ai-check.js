// "vps.sh ai": asks the AI service one short question with the server's key and says what came back. Never prints a key.
const cf = process.env.CF_AI_TOKEN || ''
if (cf) {
  console.log(`Cloudflare token: ${cf.length} characters`)
  const url = `https://api.cloudflare.com/client/v4/accounts/${process.env.CF_ACCOUNT_ID || 'e4ea771a8aa4a41ccfe087adb81e1c5e'}/ai/run/${process.env.CF_AI_MODEL || '@cf/google/gemma-4-26b-a4b-it'}`
  let good = false
  try {
    const t = Date.now()
    const r = await fetch(url, { method: 'POST', signal: AbortSignal.timeout(60_000), headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${cf}` },
      body: JSON.stringify({ messages: [{ role: 'user', content: 'Reply with OK only.' }], max_tokens: 20, chat_template_kwargs: { enable_thinking: false } }) })
    const j = await r.json().catch(() => ({}))
    good = r.ok
    console.log(r.ok ? `Cloudflare: WORKS (${((Date.now() - t) / 1000).toFixed(1)} s)` : `Cloudflare: ${r.status} ${(j.errors || []).map((e) => `${e.code} ${e.message}`).join('; ').split(cf).join('<token>').slice(0, 300)}`)
  } catch (e) { console.log(`Cloudflare: no answer (${String(e?.message || e).split(cf).join('<token>').slice(0, 120)})`) }
  console.log(good ? 'The AI helper can answer.' : 'The AI helper cannot answer with this token.')
  process.exit(good ? 0 : 1)
}
const key = process.env.GEMINI_API_KEY || ''
if (!key) { console.log('No GEMINI_API_KEY on this server.'); process.exit(1) }
console.log(`Key: starts with "${key.slice(0, 3)}", ${key.length} characters${/^[\w.-]+$/.test(key) ? '' : ', has characters that do not belong in a key'}`)
const hide = (t) => String(t).split(key).join('<key>')
let ok = false
for (const model of [...new Set([process.env.GEMINI_MODEL || 'gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite'])]) {
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model.replace(/[^\w.-]/g, '')}:generateContent`, {
      method: 'POST', signal: AbortSignal.timeout(30_000), headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
      body: JSON.stringify({ contents: [{ role: 'user', parts: [{ text: 'Reply with OK only.' }] }] })
    })
    const j = await r.json().catch(() => ({}))
    if (r.ok) { ok = true; console.log(`${model}: WORKS`) } else {
      const why = (j.error?.details || []).map((d) => d.reason).filter(Boolean).join(', ')
      console.log(`${model}: ${r.status} ${j.error?.status || ''} ${why}\n   ${hide(j.error?.message || '').replace(/\s+/g, ' ').slice(0, 300)}`)
    }
  } catch (e) { console.log(`${model}: no answer (${hide(e?.message || e).slice(0, 120)})`) }
}
console.log(ok ? 'The AI helper can answer.' : 'The AI helper cannot answer with this key.')
