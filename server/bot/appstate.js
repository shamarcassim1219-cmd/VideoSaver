// "Stop the app" from Shamar (Control) also pauses every bot command (WhatsApp + Telegram).
// Read from the license Worker's public /api/config every minute; when it cannot be reached, the last answer is kept.
const WORKER = (process.env.LICENSE_SERVER || 'https://vidro-license.shamarcassim05.workers.dev').replace(/\/+$/, '')
let state = { stop: false, msg: '' }

async function poll() {
  try {
    const r = await fetch(WORKER + '/api/config', { signal: AbortSignal.timeout(10_000) })
    if (!r.ok) return
    const j = await r.json()
    state = { stop: j.stop === true, msg: String(j.stop_msg || '').slice(0, 300) }
  } catch { /* keep the last answer */ }
}
poll()
setInterval(poll, 60_000).unref()

export const appStopped = () => state.stop

// one "paused" reply per chat every 10 minutes, so a paused bot does not spam
const told = new Map()
export function pausedText(chat) {
  const now = Date.now()
  if (now - (told.get(chat) || 0) < 10 * 60_000) return ''
  told.set(chat, now)
  if (told.size > 5000) told.clear()
  return '⏸️ ' + (state.msg || 'Zanebot is paused by the ZENTRIX TEAM right now. Please try again later.')
}
