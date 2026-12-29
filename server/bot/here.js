// Who has the Zonara app open right now, for Shamar. Only in memory: nothing is written down.
// The app says so itself once a minute while it is on the screen, and once when it is left. Apps before 1.4.6 do not: for them any request counts.
const seen = new Map()          // account -> { at, chats, beat }
const BEAT = 130_000, ASKED = 90_000
// what a phone also asks while the app is closed or only plays music
const QUIET = /^\/api\/(here|wapush|zenpush|push|dl|music|runner|reward|invite)(\/|$)/
const CHATS = /^\/api\/(chats?|statuses|status)(\/|$)/

export function hereSaw(acc, path) {
  if (!acc || QUIET.test(path)) return
  const e = seen.get(acc) || { at: 0, chats: 0, beat: 0 }, t = Date.now()
  if (t - e.beat > 86400_000) e.at = t
  if (CHATS.test(path)) e.chats = t
  seen.set(acc, e)
  if (seen.size > 5000) for (const [k, v] of seen) if (t - Math.max(v.at, v.chats) > 86400_000) seen.delete(k)
}
export function hereBeat(acc, off) {
  if (!acc) return
  seen.set(acc, { chats: 0, ...seen.get(acc), at: off ? 0 : Date.now(), beat: Date.now() })
}
/** 0 = not in the app, 1 = in the app, 2 = reading the WhatsApp chats in it. */
export function hereNow(acc) {
  const e = acc && seen.get(acc), t = Date.now()
  if (!e || t - e.at > (e.at - e.beat < 1000 ? BEAT : ASKED)) return 0
  return t - e.chats < ASKED ? 2 : 1
}
export const hereCount = () => [...seen.keys()].filter(hereNow).length
export const hereReset = () => seen.clear()
