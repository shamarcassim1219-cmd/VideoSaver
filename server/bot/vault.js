// Encrypted JSON files (AES-256-GCM) for the data of linked users: chats, contacts, calls, statuses.
// Key: DATA_KEY env (recommended), otherwise a random key file kept NEXT TO (not inside) the sessions folder.
// Old plain-JSON files are still read, and are encrypted the next time they are saved.
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

const PREFIX = 'ENC1:'
let key = null

function getKey() {
  if (key) return key
  if (process.env.DATA_KEY) {
    key = crypto.scryptSync(String(process.env.DATA_KEY), 'vidro-data-v1', 32)
    return key
  }
  const sessions = process.env.SESSIONS_DIR || './sessions'
  const file = process.env.DATA_KEY_FILE || path.join(path.resolve(sessions), '..', '.vidro-datakey')
  try {
    key = Buffer.from(fs.readFileSync(file, 'utf8').trim(), 'hex')
    if (key.length !== 32) throw new Error('bad key file')
  } catch {
    key = crypto.randomBytes(32)
    try { fs.writeFileSync(file, key.toString('hex'), { mode: 0o600 }) } catch (e) { console.log('⚠️  Could not save the data key file: ' + e.message) }
    console.log('⚠️  DATA_KEY is not set. A random key was saved in ' + file + ' - keep it with your backups, or set DATA_KEY.')
  }
  return key
}

export function writeSecure(file, obj) {
  const iv = crypto.randomBytes(12)
  const c = crypto.createCipheriv('aes-256-gcm', getKey(), iv)
  const ct = Buffer.concat([c.update(JSON.stringify(obj), 'utf8'), c.final()])
  // write to a temp file then rename: a crash mid-write used to leave a half file that readSecure() read as "empty"
  const tmp = file + '.tmp'
  fs.writeFileSync(tmp, PREFIX + Buffer.concat([iv, c.getAuthTag(), ct]).toString('base64'), { mode: 0o600 })
  fs.renameSync(tmp, file)
}

export function readSecure(file, fallback) {
  try {
    const raw = fs.readFileSync(file, 'utf8')
    if (!raw.startsWith(PREFIX)) return JSON.parse(raw)          // old plain file
    const b = Buffer.from(raw.slice(PREFIX.length), 'base64')
    const d = crypto.createDecipheriv('aes-256-gcm', getKey(), b.subarray(0, 12))
    d.setAuthTag(b.subarray(12, 28))
    return JSON.parse(Buffer.concat([d.update(b.subarray(28)), d.final()]).toString('utf8'))
  } catch { return fallback }
}
