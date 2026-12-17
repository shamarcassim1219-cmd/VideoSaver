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
