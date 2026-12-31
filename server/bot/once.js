// A message the app sends again because no answer came (the net was gone for a moment) must not arrive twice. Every message carries a name
// (cid): the first request with it does the work, a later one waits for the same answer.
const KEEP = 15 * 60_000, MOST = 5000
const seen = new Map()   // key -> { at, done: Promise<[code, body]> }
/** null: do the work, and tell [give] what came of it. Else the promise of the answer that the first one got ([code, body]). */
export function once(key) {
  const now = Date.now()
  for (const [k, v] of seen) { if (now - v.at < KEEP && seen.size <= MOST) break; seen.delete(k) }
  const had = seen.get(key)
  if (had) return { had: had.done }
  let end
  const it = { at: now, done: new Promise((r) => { end = r }) }
  seen.set(key, it)
  return { give: (code, body) => { if (code !== 200 && seen.get(key) === it) seen.delete(key); end([code, body]) } }   // it did not go: the next try is a new one
}
