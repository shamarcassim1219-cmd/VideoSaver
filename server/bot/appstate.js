// The two switches in Shamar that stop things for everybody:
//  - "Stop the app" (Control): bot commands pause AND this server refuses every request of the apps and the web app, so a phone
//    with an old version, or one that never asked, is stopped too. Kept by the license Worker (public /api/config).
//  - "Website" : zanebot.online is closed. Kept here in site.json; the website asks /api/site.
import fs from 'node:fs'
import path from 'node:path'

const WORKER = (process.env.LICENSE_SERVER || 'https://vidro-license.shamarcassim05.workers.dev').replace(/\/+$/, '')
const EVERY = 10_000
let file = '', state = { stop: false, msg: '' }, site = { off: false, message: '' }

const write = () => {
  if (!file) return
  try { fs.writeFileSync(file + '.tmp', JSON.stringify({ site, state })); fs.renameSync(file + '.tmp', file) } catch (e) { console.log('[site] not saved: ' + (e?.code || 'Error')) }
}
/** Reads what was set before a restart, so a pause never ends by itself. */
export function initSite(dataDir) {
  file = path.join(dataDir, 'site.json')
  try { const j = JSON.parse(fs.readFileSync(file, 'utf8')); site = { ...site, ...j.site }; state = { ...state, ...j.state } } catch { /* first run */ }
  poll()
}
async function poll() {
  try {
    const r = await fetch(WORKER + '/api/config', { signal: AbortSignal.timeout(8000) })
    if (!r.ok) return
    const j = await r.json()
    if (typeof j.stop !== 'boolean') return
    const next = { stop: j.stop, msg: String(j.stop_msg || '').slice(0, 300) }
    if (next.stop !== state.stop || next.msg !== state.msg) { state = next; write() }
  } catch { /* keep the last answer */ }
}
setInterval(poll, EVERY).unref()

export const appStopped = () => state.stop
export const stopMessage = () => state.msg || 'Zanora is paused right now. Please try again later.'
export const siteState = () => ({ off: site.off, message: site.message || 'We will be back soon.' })
export function setSite(b) {
  if (b.off != null) site.off = b.off === true
  if (b.message != null) site.message = String(b.message).trim().slice(0, 300)
  write()
  return { ok: true, ...siteState() }
}

// one "paused" reply per chat every 10 minutes, so a paused bot does not spam
const told = new Map()
export function pausedText(chat) {
  const now = Date.now()
  if (now - (told.get(chat) || 0) < 10 * 60_000) return ''
  told.set(chat, now)
  if (told.size > 5000) told.clear()
  return '⏸️ ' + (state.msg || 'Zanora is paused by the Shamzzz team right now. Please try again later.')
}
