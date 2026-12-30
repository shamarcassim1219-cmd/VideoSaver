// Wrong logins, counted so that guessing is stopped and an app that only repeats itself is not.
import crypto from 'node:crypto'

const WINDOW = 10 * 60_000

export function createFails() {
  const hits = new Map(), seen = new Map()
  const count = (key) => {
    const now = Date.now(), list = (hits.get(key) || []).filter((t) => now - t < WINDOW)
    hits.set(key, list)
    if (hits.size > 5000) for (const [k, v] of hits) if (!v.length || now - v[v.length - 1] > WINDOW) hits.delete(k)
    return list.length
  }
  /** One wrong answer for `keys`. `cred` = what was sent: the same one again is no new try (nobody learns anything from it). */
  const add = (keys, cred = '') => {
    const now = Date.now()
    if (cred) {
      const k = keys[0] + '|' + cred
      if (now - (seen.get(k) || 0) < WINDOW) return
      if (seen.size >= 20_000) seen.delete(seen.keys().next().value)
      seen.set(k, now)
    }
    for (const key of keys) { const l = hits.get(key) || []; l.push(now); hits.set(key, l) }
  }
  return { count, add }
}

/** A fingerprint of everything in a request that says who is asking: body first, as the server reads it, then the headers. */
export function credOf(body, headers) {
  const parts = ['number', 'token', 'key', 'password', 'code', 'accountToken', 'tgToken', 'appToken', 'id'].map((k) => String(body?.[k] ?? ''))
  for (const h of ['x-number', 'x-token', 'x-account-token', 'x-tg-token']) parts.push(String(headers?.[h] || ''))
  return crypto.createHash('sha256').update(JSON.stringify(parts)).digest('hex').slice(0, 24)
}
