// =====================================================================
//  Zanebot: Spy tools (secret message, hidden message in a photo, self-destruct message, prank) and the bulk sender.
//  Everything here works only on what the user types or picks. Passwords and texts are never saved or logged.
// =====================================================================
import crypto from 'node:crypto'
import { promisify } from 'node:util'
import { ffRun } from './imgtool.js'

const scrypt = promisify(crypto.scrypt)
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const fail = (code) => { throw new Error(code) }

// ---------------- secret message: AES-256-GCM, key from the password with scrypt ----------------
const TAG = 'ZS1.'
const N = { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 }
export async function lockText(text, password) {
  const t = String(text || ''), pw = String(password || '')
  if (!t.trim()) fail('empty')
  if (t.length > 4000) fail('too_long')
  if (pw.length < 4) fail('short_password')
  const salt = crypto.randomBytes(16), iv = crypto.randomBytes(12)
  const c = crypto.createCipheriv('aes-256-gcm', await scrypt(pw, salt, 32, N), iv)
  const ct = Buffer.concat([c.update(t, 'utf8'), c.final()])
  return TAG + Buffer.concat([salt, iv, c.getAuthTag(), ct]).toString('base64url')
}
export async function unlockText(code, password) {
  const m = /ZS1\.([A-Za-z0-9_-]{60,})/.exec(String(code || '').replace(/\s+/g, ''))
  if (!m) fail('not_secret')
  const b = Buffer.from(m[1], 'base64url')
  try {
    const d = crypto.createDecipheriv('aes-256-gcm', await scrypt(String(password || ''), b.subarray(0, 16), 32, N), b.subarray(16, 28))
    d.setAuthTag(b.subarray(28, 44))
    return Buffer.concat([d.update(b.subarray(44)), d.final()]).toString('utf8')
  } catch { fail('wrong_password') }
}

// ---------------- hidden message in a photo: the lowest bit of every colour. Lives only in the exact PNG file. ----------------
const MARK = Buffer.from('ZNH1')
const SIDE = 1200   // a PNG of this size always fits in one app request
async function pixels(photo, shrink) {
  if (!photo?.length || photo.length > 9_000_000) fail('bad_photo')
  let ppm
  try {
    ppm = await ffRun(['-i', 'pipe:0', ...(shrink ? ['-vf', `scale='min(iw,${SIDE})':'min(ih,${SIDE})':force_original_aspect_ratio=decrease`] : []),
      '-frames:v', '1', '-pix_fmt', 'rgb24', '-c:v', 'ppm', '-f', 'image2pipe', 'pipe:1'], photo)
  } catch { fail('bad_photo') }
  const h = /^P6\s(\d+)\s(\d+)\s255\s/.exec(ppm.subarray(0, 40).toString('latin1'))
  if (!h) fail('bad_photo')
  return { head: ppm.subarray(0, h[0].length), px: ppm.subarray(h[0].length) }
}
export function writeBits(px, payload) {
  const len = Buffer.alloc(4); len.writeUInt32BE(payload.length)
  const all = Buffer.concat([MARK, len, payload])
  if (all.length * 8 > px.length) fail('photo_small')
  for (let i = 0; i < all.length * 8; i++) px[i] = (px[i] & 0xfe) | ((all[i >> 3] >> (7 - (i & 7))) & 1)
  return px
}
export function readBits(px) {
  const take = (from, n) => {
    const out = Buffer.alloc(n)
    for (let i = 0; i < n * 8; i++) out[i >> 3] |= (px[from * 8 + i] & 1) << (7 - (i & 7))
    return out
  }
  if (px.length < 64 || !take(0, 4).equals(MARK)) return null
  const n = take(4, 4).readUInt32BE(0)
  return n > 0 && (n + 8) * 8 <= px.length ? take(8, n) : null
}
export async function hideInPhoto(photo, text, password = '') {
  const t = String(text || '').trim()
  if (!t) fail('empty')
  const body = password ? await lockText(t, password) : t.slice(0, 4000)
  const { head, px } = await pixels(photo, true)
  writeBits(px, Buffer.from(body, 'utf8'))
  return ffRun(['-c:v', 'ppm', '-f', 'image2pipe', '-i', 'pipe:0', '-frames:v', '1', '-c:v', 'png', '-pix_fmt', 'rgb24', '-f', 'image2pipe', 'pipe:1'], Buffer.concat([head, px]))
}
/** { text } or { locked: true } when it needs a password. */
export async function readFromPhoto(photo, password = '') {
  const b = readBits((await pixels(photo, false)).px)
  if (!b) fail('nothing_hidden')
  const t = b.toString('utf8')
  if (!t.startsWith(TAG)) return { text: t }
  if (!password) return { locked: true }
  return { text: await unlockText(t, password) }
}

export const SPY_TEXT = {
  empty: 'Write a message first.', too_long: 'The message is too long (4000 letters at most).', short_password: 'The password needs 4 letters or more.',
  not_secret: 'This is not a Zanebot secret text. Copy the whole text, it starts with ZS1.', wrong_password: 'The password is wrong, or the text was changed.',
  bad_photo: 'This photo could not be read.', photo_small: 'This photo is too small for this message. Pick a bigger one.',
  nothing_hidden: 'No hidden message was found. The photo must be sent as a document (file); WhatsApp changes normal photos and the message is lost.',
  not_running: 'Your bot is not running right now.', no_chat: 'Choose a chat.', bad_time: 'Choose 5 seconds to 24 hours.', busy: 'One is already running. Wait until it is done.',
  too_many: 'That is enough for now. Try again later.', no_people: 'Choose at least one person.', no_friend: 'The prank only works with people you already chat with.', day_limit: 'You reached today\'s limit for bulk messages.', send_failed: 'WhatsApp could not send this message. Please try again.',
}

// ---------------- the parts that send ----------------
export const BULK_RUN = 50, BULK_DAY = 100, BULK_GAP = 8000, BULK_WAIT = 1000   // the 5 seconds with the Cancel button are counted in the app, before this starts
export const PRANK_END = '😂 Just kidding! Nothing was hacked.\nThis was a prank with Zanebot.'
const PRANK = ['💻 Hacking your phone...', '📡 Connecting... 12%', '🔓 Opening files... 47%', '📂 Copying photos... 83%', '⚠️ Almost done... 99%']

/** One per bot. c = { sock(), online(), off(), settings, save, send(jid, text) -> message id, drop(jid, id), people(), knows(jid), nameOf(jid), step } */
export function createSpy(c) {
  const { settings, save } = c
  const step = c.step || 1   // a test runs faster
  const need = () => { if (!c.sock() || !c.online() || c.off()) fail('not_running') }

  // ---- self-destruct: kept in the settings, so a restart of the server does not forget to delete ----
  let checking = false
  const sweep = async () => {
    if (checking || !settings.boom?.length || !c.sock() || !c.online()) return
    checking = true
    try {
      for (const x of settings.boom.filter((y) => y.at <= Date.now())) {
        let ok = true
        await c.drop(x.jid, x.id).catch(() => { ok = false })
        x.tries = (x.tries || 0) + 1
        if (ok || x.tries >= 5) settings.boom = settings.boom.filter((y) => y !== x); else x.at = Date.now() + 15_000
        save()
      }
    } finally { checking = false }
  }
  let tick = 0
  const timer = setInterval(() => {
    sweep().catch(() => {})
    if (++tick % 5 === 0 && settings.prankOpen && !pranking) endPrank().catch(() => {})
  }, 1000)
  timer.unref?.()
  const boom = async (jid, text, secs) => {
    need()
    const s = Math.floor(+secs)
    if (!jid) fail('no_chat')
    if (!String(text || '').trim()) fail('empty')
    if (!(s >= 5 && s <= 86400)) fail('bad_time')
    if ((settings.boom?.length || 0) >= 50) fail('too_many')
    const id = await c.send(jid, `💣 ${String(text).trim().slice(0, 3500)}\n\n⏳ ${s >= 3600 ? +(s / 3600).toFixed(1) + ' h' : s >= 60 ? +(s / 60).toFixed(1) + ' min' : s + ' s'}`)
    settings.boom = [...(settings.boom || []), { jid, id, at: Date.now() + s * 1000 }]
    save()
    return { at: Date.now() + s * 1000 }
  }

  // ---- prank: the last line always says that it was a joke ----
  let pranking = false, pranks = [], ending = false
  const endPrank = async () => {
    const x = settings.prankOpen
    if (!x || ending || !c.sock() || !c.online()) return
    ending = true
    try {
      // the prank message itself turns into the last line. A second message only when that is not possible: WhatsApp
      // takes no edit after 15 minutes (the server was off in between), or it refused this one. They are always told.
      let told = false
      if (Date.now() - (x.at || 0) < 14 * 60_000) try { await c.sock().sendMessage(x.jid, { text: PRANK_END, edit: x.key }); told = true } catch { /* told below */ }
      if (!told) await c.sock().sendMessage(x.jid, { text: PRANK_END })
      delete settings.prankOpen
      save()
    } finally { ending = false }
  }
  const prank = async (jid) => {
    need()
    if (!jid) fail('no_chat')
    if (!c.knows(jid)) fail('no_friend')
    if (pranking || settings.prankOpen) fail('busy')
    pranks = pranks.filter((t) => Date.now() - t < 3600_000)
    if (pranks.length >= 5) fail('too_many')
    pranking = true
    pranks.push(Date.now())
    let sent
    try { sent = await c.sock().sendMessage(jid, { text: PRANK[0] }) } catch { pranking = false; fail('send_failed') }
    // written down first: if the server restarts or WhatsApp drops now, sweep() still sends the last line
    settings.prankOpen = { jid, key: sent.key, at: Date.now() }
    save()
    ;(async () => {
      try { for (const t of PRANK.slice(1)) { await sleep(1800 * step); await c.sock().sendMessage(jid, { text: t, edit: sent.key }) } } catch { /* the end still comes */ }
      await sleep(1800 * step)
      await endPrank().catch(() => {})
      pranking = false
    })()
    return {}
  }

  // ---- bulk: only people who wrote to this number before, a few at a time, one by one ----
  let job = null
  const today = () => new Date(Date.now() + 330 * 60_000).toISOString().slice(0, 10)
  const usedToday = () => (settings.bulkDay?.d === today() ? settings.bulkDay.n : 0)
  const people = (groups) => c.people(groups)
  const pub = () => ({ limit: BULK_RUN, left: Math.max(0, BULK_DAY - usedToday()), job: job && { state: job.state, total: job.list.length, sent: job.sent, failed: job.failed, now: job.now, startAt: job.startAt, time: Date.now() } })
  const bulkStart = (jids, text) => {
    need()
    const t = String(text || '').trim().slice(0, 2000)
    if (!t) fail('empty')
    if (job && ['wait', 'run'].includes(job.state)) fail('busy')
    const ok = new Set(people().map((p) => p.jid))
    const list = [...new Set((Array.isArray(jids) ? jids : []).map(String))].filter((j) => ok.has(j)).slice(0, BULK_RUN)
    if (!list.length) fail('no_people')
    if (list.length > BULK_DAY - usedToday()) fail('day_limit')
    const j = job = { state: 'wait', list, sent: 0, failed: 0, now: '', startAt: Date.now() + BULK_WAIT * step }
    ;(async () => {
      await sleep(BULK_WAIT * step)
      if (j.state !== 'wait') return
      j.state = 'run'
      let bad = 0
      for (const jid of list) {
        if (j.state !== 'run') return
        if (!c.sock() || !c.online() || c.off() || c.blocked?.()) { j.state = 'stopped'; return }
        j.now = c.nameOf(jid)
        try {
          await c.sock().sendPresenceUpdate('composing', jid).catch(() => {})
          await sleep(Math.min(6000, 1000 + t.length * 40) * step)
          if (j.state !== 'run') { await c.sock().sendPresenceUpdate('paused', jid).catch(() => {}); return }
          await c.send(jid, t)
          j.sent++; bad = 0
          settings.bulkDay = { d: today(), n: usedToday() + 1 }
          save()
        } catch { j.failed++; if (++bad >= 3) { j.state = 'stopped'; return } }   // WhatsApp refuses: do not go on
        await sleep(BULK_GAP * step)
      }
      if (j.state === 'run') { j.state = 'done'; j.now = '' }
    })().catch(() => { j.state = 'stopped' })
    return pub()
  }
  const bulkCancel = () => { if (job && ['wait', 'run'].includes(job.state)) job.state = 'cancelled'; return pub() }

  return { boom, prank, bulkStart, bulkCancel, bulkInfo: () => ({ ...pub(), people: people() }), bulkState: pub, people, sweep, stop: () => { clearInterval(timer); bulkCancel() } }
}
