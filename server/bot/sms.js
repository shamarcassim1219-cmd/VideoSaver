// SMS to one person from Shamar, through Text.lk. The key and the sender name are typed in Shamar and kept here encrypted; the key never goes
// back to any phone.  Docs: text.lk/docs/sms-api-endpoints
import path from 'node:path'
import { readSecure, writeSecure } from './vault.js'

const API = process.env.TEXTLK_URL || 'https://app.text.lk/api/v3'
let file = '', send = null, db = { key: '', sender: '', log: [] }
export function initSms({ dataDir, send: s }) { file = path.join(dataDir, 'sms.json'); send = s; db = { ...db, ...readSecure(file, {}) } }
const save = () => writeSecure(file, db)

/** 0771234567, +94 77 123 4567, 94771234567 -> 94771234567; '' = no mobile number of Sri Lanka. */
export function smsNumber(v) {
  const d = String(v || '').replace(/\D/g, '').replace(/^00/, ''), n = /^0?7\d{8}$/.test(d) ? '94' + d.replace(/^0/, '') : d
  return /^947\d{8}$/.test(n) ? n : ''
}
/** How many SMS a text costs: 160 letters, or 70 with Sinhala, Tamil or emoji in it. */
export function smsParts(t) {
  const n = [...t].reduce((a, c) => a + c.length, 0), plain = /^[\n\r -~£¥èéùìòÇØøÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉÄÖÑÜ§¿äöñüà¤¡]*$/.test(t) && !/`/.test(t)
  const wide = plain ? n + (t.match(/[\^{}\\[\]~|]/g) || []).length : n
  return plain ? (wide <= 160 ? 1 : Math.ceil(wide / 153)) : wide <= 70 ? 1 : Math.ceil(wide / 67)
}
async function ask(method, where, body) {
  let r
  try {
    r = await fetch(API + where, { method, signal: AbortSignal.timeout(20_000), headers: { Authorization: `Bearer ${db.key}`, Accept: 'application/json', ...(body ? { 'Content-Type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined })
  } catch (e) { throw new Error(e?.name === 'TimeoutError' ? 'Text.lk did not answer. The SMS may have gone: look at the list on text.lk before sending it again.' : 'Text.lk cannot be reached right now.') }
  const j = await r.json().catch(() => null)
  if (!r.ok || j?.status !== 'success') throw new Error(r.status === 401 ? 'Text.lk refused the key. Check it.' : String(j?.message || `Text.lk answered ${r.status}`).slice(0, 200))
  return j.data
}
async function state() {
  let balance = '', problem = ''
  if (db.key) try { const d = await ask('GET', '/balance'); balance = String(d?.remaining_balance ?? d?.remaining_unit ?? '').slice(0, 40) } catch (e) { problem = e.message }
  return { ok: true, ready: !!(db.key && db.sender), hasKey: !!db.key, sender: db.sender, balance, problem, log: db.log.slice(0, 50) }
}
let busy = false
/** /admin/sms*: the admin key was checked already. */
export async function smsAdmin(req, res, url, body) {
  const bad = (message, code = 400) => send(res, code, { error: 'sms', message })
  if (url.pathname === '/admin/sms') {
    if (req.method === 'POST') {
      const sender = String(body.sender ?? db.sender).trim(), key = String(body.key || '').trim()
      if (!/^[A-Za-z0-9 ._-]{3,11}$/.test(sender) && !/^94\d{9}$/.test(sender)) return bad('The name is 3 to 11 letters or numbers, the same as on text.lk.')
      if (key && !/^[\x21-\x7e]{10,200}$/.test(key)) return bad('That is not a Text.lk key.')
      if (key) db.key = key
      db.sender = sender
      save()
    }
    return send(res, 200, await state())
  }
  if (url.pathname === '/admin/sms/off' && req.method === 'POST') { db.key = ''; save(); return send(res, 200, await state()) }
  if (url.pathname !== '/admin/sms/send') return send(res, 404, { error: 'not_found' })
  if (req.method !== 'POST') return send(res, 405, { error: 'method' })
  if (!db.key || !db.sender) return bad('Add the Text.lk key and the name first.')
  const to = smsNumber(body.to), text = String(body.text || '').replace(/\r/g, '').trim()
  if (!to) return bad('Write a mobile number of Sri Lanka, like 0771234567.')
  if (!text) return bad('Write the message.')
  if (text.length > 600) return bad('The message is too long.')
  if (busy) return bad('One SMS is on its way. Wait a moment.', 409)
  // pressed twice: the same words to the same number go once a minute
  if (db.log.some((x) => x.ok && x.to === to && x.text === text && Date.now() - x.at < 60_000)) return bad('This SMS was sent just now.', 409)
  busy = true
  try {
    let why = ''
    try { await ask('POST', '/sms/send', { recipient: to, sender_id: db.sender, type: 'plain', message: text }) } catch (e) { why = e.message }
    db.log = [{ at: Date.now(), to, text, parts: smsParts(text), ok: !why, ...(why ? { why } : {}) }, ...db.log].slice(0, 200)
    save()
    return why ? bad(why, 502) : send(res, 200, await state())
  } finally { busy = false }
}
