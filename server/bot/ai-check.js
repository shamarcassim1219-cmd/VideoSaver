// "vps.sh ai": asks Gemini one short question with the server's key and says what came back. Never prints the key.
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
