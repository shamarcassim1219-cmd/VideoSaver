// Helpers for timed things (scheduled status, busy mode times, reminders)
// Times are read in Sri Lanka time (UTC+5:30). Change with env BOT_TZ_OFFSET_MIN (minutes).
const OFFSET = Number(process.env.BOT_TZ_OFFSET_MIN ?? 330)

const localParts = (ms) => { const d = new Date(ms + OFFSET * 60_000); return { h: d.getUTCHours(), m: d.getUTCMinutes() } }
export const nowMinutes = () => { const { h, m } = localParts(Date.now()); return h * 60 + m }
export const fmtAt = (ms) => { const d = new Date(ms + OFFSET * 60_000); const p = (n) => String(n).padStart(2, '0'); return `${p(d.getUTCMonth() + 1)}-${p(d.getUTCDate())} ${p(d.getUTCHours())}:${p(d.getUTCMinutes())}` }

// "21:30", "9.30pm", "+30m", "+2h", "30m", "2h"  ->  epoch ms (next time it happens) or null
export function parseWhen(s) {
  s = String(s || '').trim().toLowerCase()
  let m = s.match(/^\+?(\d{1,4})\s*(m|min|h|hr)$/)
  if (m) return Date.now() + Number(m[1]) * (m[2].startsWith('h') ? 3_600_000 : 60_000)
  m = s.match(/^(\d{1,2})[:.](\d{2})\s*(am|pm)?$/) || s.match(/^(\d{1,2})()\s*(am|pm)$/)
  if (!m) return null
  let h = Number(m[1]), mi = Number(m[2] || 0)
  if (m[3] === 'pm' && h < 12) h += 12
  if (m[3] === 'am' && h === 12) h = 0
  if (h > 23 || mi > 59) return null
  const { h: ch, m: cm } = localParts(Date.now())
  let diff = (h * 60 + mi) - (ch * 60 + cm)
  if (diff <= 0) diff += 24 * 60
  const base = Date.now() - (Date.now() % 60_000)
  return base + diff * 60_000
}

// "22:00" -> minutes of the day, or null
export function parseClock(s) {
  const m = String(s || '').trim().toLowerCase().match(/^(\d{1,2})[:.](\d{2})\s*(am|pm)?$/) || String(s || '').trim().toLowerCase().match(/^(\d{1,2})()\s*(am|pm)$/)
  if (!m) return null
  let h = Number(m[1]); const mi = Number(m[2] || 0)
  if (m[3] === 'pm' && h < 12) h += 12
  if (m[3] === 'am' && h === 12) h = 0
  return h > 23 || mi > 59 ? null : h * 60 + mi
}
export const fmtClock = (min) => `${String(Math.floor(min / 60)).padStart(2, '0')}:${String(min % 60).padStart(2, '0')}`
export const inWindow = (from, to, now = nowMinutes()) => from <= to ? now >= from && now < to : now >= from || now < to
export const digits = (s) => String(s || '').replace(/\D/g, '')
