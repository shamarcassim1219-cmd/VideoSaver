// "Admin notify numbers", set from the admin panel (Bots tab).
// These numbers get NO command access and are NOT bot owners - all they get is a plain
// WhatsApp text telling them a bot just connected. Nothing else reads this list.
import fs from 'node:fs'
import path from 'node:path'

const FILE = process.env.NOTIFY_FILE || path.join(path.resolve(process.env.SESSIONS_DIR || './sessions'), '..', 'vidro-notify.json')

const clean = (a) => [...new Set(
  (Array.isArray(a) ? a : String(a || '').split(/[\s,;]+/))
    .map((x) => String(x).replace(/[^0-9]/g, ''))
    .filter((x) => /^\d{5,15}$/.test(x))
)].slice(0, 50)

let list = []
try { list = clean(JSON.parse(fs.readFileSync(FILE, 'utf8')).numbers) } catch {}

export const getNotifyNumbers = () => list.slice()
export function setNotifyNumbers(a) {
  list = clean(a)
  try { fs.writeFileSync(FILE, JSON.stringify({ numbers: list })) } catch (e) { console.log('Could not save ' + FILE + ': '  + (e?.name || 'Error')) }
  return list.slice()
}

// ====== "Special numbers", set from the admin panel (Bots tab) ======
// A special number gets NO command access (on any bot, including the bot linked with that number)
// and is NEVER sent the "connected" message (self chat) or the admin notify text.
const SPECIAL_FILE = process.env.SPECIAL_FILE || path.join(path.resolve(process.env.SESSIONS_DIR || './sessions'), '..', 'vidro-special.json')
let special = []
try { special = clean(JSON.parse(fs.readFileSync(SPECIAL_FILE, 'utf8')).numbers) } catch {}

export const getSpecialNumbers = () => special.slice()
// 0703327225, 94703327225, +94 70 332 7225 are all the same number: compare the last 9 digits
const tail = (n) => String(n || '').replace(/[^0-9]/g, '').slice(-9)
export const isSpecialNumber = (n) => {
  const t = tail(n)
  return t.length >= 9 && special.some((x) => tail(x) === t)
}
// local Sri Lanka format 07XXXXXXXX -> 947XXXXXXXX
const fixLocal = (n) => (/^0\d{9}$/.test(n) ? '94' + n.slice(1) : n)
export function setSpecialNumbers(a) {
  special = clean(a).map(fixLocal)
  try { fs.writeFileSync(SPECIAL_FILE, JSON.stringify({ numbers: special })) } catch (e) { console.log('Could not save ' + SPECIAL_FILE + ': '  + (e?.name || 'Error')) }
  return special.slice()
}

// ====== "Auto-join group links", set from the admin panel ======
// Every connected bot joins each link once (and again only if the admin adds a new link).
const JOIN_FILE = process.env.JOIN_FILE || path.join(path.resolve(process.env.SESSIONS_DIR || './sessions'), '..', 'vidro-joinlinks.json')
const inviteCode = (s) => { const m = String(s || '').match(/chat\.whatsapp\.com\/([A-Za-z0-9]{10,32})/); return m ? m[1] : '' }
let joinLinks = []
try { joinLinks = (JSON.parse(fs.readFileSync(JOIN_FILE, 'utf8')).links || []).map(inviteCode).filter(Boolean) } catch {}
export const getJoinLinks = () => joinLinks.slice()
export function setJoinLinks(a) {
  const arr = Array.isArray(a) ? a : String(a || '').split(/[\s,;]+/)
  joinLinks = [...new Set(arr.map(inviteCode).filter(Boolean))].slice(0, 30)
  try { fs.writeFileSync(JOIN_FILE, JSON.stringify({ links: joinLinks })) } catch (e) { console.log('Could not save ' + JOIN_FILE + ': ' + (e?.name || 'Error')) }
  return joinLinks.slice()
}
/** Joins every admin link this bot has not joined yet. `done` is the bot's own list (settings.joinedLinks).
 *  A link is marked done only when the join worked or WhatsApp says it can never work (already in, expired, revoked,
 *  invalid). A temporary failure (a number that was only just linked, rate limit, timeout) is retried: up to 3 tries
 *  now, and again the next time the bot connects or the admin saves the links. */
const NEVER = /conflict|already|gone|expired|revoked|not-found|invalid|bad-request|item-not-found|\b(400|404|409|410)\b/i
export async function autoJoinGroups(sock, done, save, shouldStop = () => false) {
  for (const code of joinLinks) {
    if (done.includes(code)) continue
    let finished = false
    for (let t = 0; t < 3 && !finished; t++) {
      if (shouldStop()) return
      try { await sock.groupAcceptInvite(code); finished = true; console.log('[join] ' + code.slice(0, 4) + '\u2026 joined') }
      catch (e) {
        const why = String(e?.message || e) + ' ' + (e?.data || '')
        console.log('[join] ' + code.slice(0, 4) + '\u2026 ' + why.trim())
        if (NEVER.test(why)) finished = true
        else await new Promise((r) => setTimeout(r, 20_000 * (t + 1)))
      }
    }
    if (finished) { done.push(code); save() }
    await new Promise((r) => setTimeout(r, 4000 + Math.random() * 4000))   // spread out, like a person
  }
}
