// Keeps a small copy of a number's chats, saved photos and view-once files when the number is unlinked / re-linked,
// and gives them back when the SAME number links again (linking needs the pairing code on that WhatsApp, so only its
// owner gets them back). Nothing here is sent anywhere: it stays in the archive folder next to the sessions folder.
//   ARCHIVE_DIR      where the copies live (default: <sessions>/../archive)
//   ARCHIVE_DAYS     how long a copy is kept if the number never comes back (default 30; 0 = never keep one)
//   ARCHIVE_MSGS     messages kept per chat in a copy (default 200)
//   ARCHIVE_CHATS    chats kept in a copy (default 300)
//   ARCHIVE_MEDIA_MB saved photos / videos kept in a copy (default 150)
import fs from 'node:fs'
import path from 'node:path'
import { readSecure, writeSecure } from './vault.js'

const SESSIONS = process.env.SESSIONS_DIR || './sessions'
const ROOT = process.env.ARCHIVE_DIR || path.join(path.resolve(SESSIONS), '..', 'archive')
const DAYS = process.env.ARCHIVE_DAYS === undefined ? 30 : Number(process.env.ARCHIVE_DAYS)
const MSGS = +(process.env.ARCHIVE_MSGS || 200)
const CHATS = +(process.env.ARCHIVE_CHATS || 300)
const MEDIA_MB = +(process.env.ARCHIVE_MEDIA_MB || 150)

// plain data files (same names as in the session folder); chats.json is trimmed, the others are copied as they are
const FILES = ['chats.json', 'contacts.json', 'media.json', 'calls.json', 'statuses.json', 'blocklog.json']
const DIRS = ['viewonce', 'mcache']     // view-once files, and photos / voice / stickers saved from the chats
const safe = (n) => String(n).replace(/[^0-9A-Za-z_-]/g, '')
const adir = (n) => path.join(ROOT, safe(n))

export const archiveEnabled = () => DAYS > 0
export const hasArchive = (n) => { try { return fs.existsSync(path.join(adir(n), 'chats.json')) } catch { return false } }
export const archiveDir = adir

function dirSize(d) { let t = 0; try { for (const f of fs.readdirSync(d)) t += fs.statSync(path.join(d, f)).size } catch {} return t }

/** Copy what is worth keeping of session folder `dir` into the archive of number `n`. Never throws. */
export function archiveSession(dir, n) {
  if (!archiveEnabled() || !safe(n)) return false
  try {
    const src = path.join(dir, 'chats.json')
    if (!fs.existsSync(src)) return false            // nothing real to keep: do not replace an older copy with nothing
    const dst = adir(n)
    fs.mkdirSync(dst, { recursive: true, mode: 0o700 })
    // chats: newest CHATS chats, last MSGS messages of each (a "small" copy)
    const chats = readSecure(src, null)
    if (chats && typeof chats === 'object') {
      const list = Object.entries(chats).sort((a, b) => (b[1]?.at || 0) - (a[1]?.at || 0)).slice(0, CHATS)
      const out = {}
      for (const [j, c] of list) out[j] = { ...c, msgs: Array.isArray(c?.msgs) ? c.msgs.slice(-MSGS) : [] }
      writeSecure(path.join(dst, 'chats.json'), out)
    }
    for (const f of FILES) {
      if (f === 'chats.json') continue
      try { if (fs.existsSync(path.join(dir, f))) fs.copyFileSync(path.join(dir, f), path.join(dst, f)) } catch {}
    }
    for (const d of DIRS) {
      const from = path.join(dir, d)
      if (!fs.existsSync(from)) continue
      const to = path.join(dst, d)
      fs.mkdirSync(to, { recursive: true, mode: 0o700 })
      // newest first, until the size limit is reached (view-once files are always kept: they cannot be fetched again)
      const names = fs.readdirSync(from).filter((x) => !x.endsWith('.mime') && !x.endsWith('.json'))
        .map((x) => ({ x, st: fs.statSync(path.join(from, x)) })).sort((a, b) => b.st.mtimeMs - a.st.mtimeMs)
      let used = dirSize(to), cap = MEDIA_MB * 1048576
      for (const { x, st } of names) {
        if (fs.existsSync(path.join(to, x))) continue
        if (d !== 'viewonce' && used + st.size > cap) continue
        for (const ext of ['', '.mime', '.json']) { try { fs.copyFileSync(path.join(from, x + ext), path.join(to, x + ext)) } catch {} }
        used += st.size
      }
    }
    fs.writeFileSync(path.join(dst, '.at'), String(Date.now()))
    return true
  } catch (e) { console.log('[archive] not saved: ' + (e?.name || 'Error')); return false }
}

/** The archive's JSON files for number `n` (null when there is none). */
export function archiveJson(n, file, opts) {
  try { return readSecure(path.join(adir(n), file), null, opts) } catch { return null }
}
export function archiveRaw(n, file) { try { return fs.readFileSync(path.join(adir(n), file), 'utf8') } catch { return null } }

/** Give the archived view-once / saved-photo files back to session folder `dir` (only files that are not there yet). */
export function restoreFiles(dir, n) {
  try {
    for (const d of DIRS) {
      const from = path.join(adir(n), d)
      if (!fs.existsSync(from)) continue
      const to = path.join(dir, d)
      fs.mkdirSync(to, { recursive: true, mode: 0o700 })
      for (const x of fs.readdirSync(from)) if (!fs.existsSync(path.join(to, x))) { try { fs.copyFileSync(path.join(from, x), path.join(to, x)) } catch {} }
    }
  } catch (e) { console.log('[archive] restore failed: ' + (e?.name || 'Error')) }
}

/** After the data is back in the live folder the archive is not needed any more. */
export function dropArchive(n) { try { fs.rmSync(adir(n), { recursive: true, force: true }) } catch {} }

/** Old copies of numbers that never came back are deleted. */
export function pruneArchives() {
  try {
    if (!fs.existsSync(ROOT)) return
    for (const n of fs.readdirSync(ROOT)) {
      const p = path.join(ROOT, n)
      let at = 0
      try { at = Number(fs.readFileSync(path.join(p, '.at'), 'utf8')) } catch { at = fs.statSync(p).mtimeMs }
      if (!archiveEnabled() || Date.now() - at > DAYS * 86400_000) fs.rmSync(p, { recursive: true, force: true })
    }
  } catch {}
}

/** Remove a session folder but keep the copy first. */
export function wipeKeepingArchive(dir, n) {
  archiveSession(dir, n)
  fs.rmSync(dir, { recursive: true, force: true })
}
