// Encrypted JSON files (AES-256-GCM) for the data of linked users: chats, contacts, calls, statuses,
// and (see wa-authstate.js) the WhatsApp session/credential files themselves.
// Key: DATA_KEY env, required - see requireDataKey() below.
// Old plain-JSON files are still read, and are encrypted the next time they are saved.
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

const PREFIX = 'ENC1:'
let key = null

// Servers set up before DATA_KEY became required keep their key (32 random bytes, hex) in this file.
// It is used as it is (no scrypt), so data already saved with it stays readable. A new key is never made.
function fileKey() {
  const sessions = process.env.SESSIONS_DIR || './sessions'
  const file = process.env.DATA_KEY_FILE || path.join(path.resolve(sessions), '..', '.vidro-datakey')
  try {
    const k = Buffer.from(fs.readFileSync(file, 'utf8').trim(), 'hex')
    return k.length === 32 ? k : null
  } catch { return null }
}

function deriveKey() {
  if (!process.env.DATA_KEY) return fileKey()
  return crypto.scryptSync(String(process.env.DATA_KEY), 'vidro-data-v1', 32)
}

function getKey() {
  if (key) return key
  // requireDataKey() (called from server startup) is what should normally catch this; this is
  // the last-resort guard for any code path that reaches an encrypt/decrypt before that runs.
  key = deriveKey()
  if (!key) {
    throw new Error('DATA_KEY is not set. Linked-account data and WhatsApp session files are encrypted ' +
      'with it; without it, the server refuses to start rather than silently generate a new key that ' +
      'cannot decrypt data from a previous run. Set DATA_KEY in /etc/ms-bot.env and keep it with your backups.')
  }
  return key
}

/**
 * Call once at server startup (before any session/account data is touched). Fails loudly (and is
 * meant to stop the process) in two cases that used to fail silently and destructively:
 *   - DATA_KEY is not set at all: previously a random key was generated and saved next to the
 *     sessions folder on every run that was missing one, so a config/volume slip could hand out a
 *     fresh key; writes under it then quietly made everything encrypted under the old key
 *     unreadable (readSecure() falls back to `fallback` on a decrypt failure, and callers that
 *     fall back to an empty object and then save end up overwriting the old ciphertext for good).
 *   - DATA_KEY is set but does not match the key data on disk was last encrypted with (a copy-paste
 *     mistake, wrong secret store, etc.): without a check, this looked identical to "no data yet"
 *     and the first write would permanently overwrite the real (still-encrypted, still-recoverable)
 *     data with blank state under the new key.
 * A small known-plaintext marker file next to the sessions folder lets this be detected up front.
 */
export function requireDataKey() {
  if (!deriveKey()) {
    console.error('FATAL: DATA_KEY is not set. Set it in /etc/ms-bot.env and keep a backup of it - ' +
      'without it, linked WhatsApp sessions and account data cannot be decrypted.')
    process.exit(1)
  }
  const sessions = process.env.SESSIONS_DIR || './sessions'
  const checkFile = process.env.DATA_KEY_CHECK_FILE || path.join(path.resolve(sessions), '..', '.vidro-key-check')
  const marker = 'vidro-data-v1-key-check'
  key = deriveKey()
  fs.mkdirSync(path.dirname(checkFile), { recursive: true })
  const existing = readSecure(checkFile, null)
  if (existing === null && fs.existsSync(checkFile)) {
    console.error(`FATAL: DATA_KEY does not match the key this server's data was last encrypted with ` +
      `(the check file at ${checkFile} failed to decrypt). Using it anyway would overwrite existing ` +
      `encrypted data with blank data on first write. Restore the correct DATA_KEY, or delete ` +
      `${checkFile} only if you are intentionally starting over with no old data to keep.`)
    process.exit(1)
  }
  if (existing !== marker) writeSecure(checkFile, marker)
}

// `replacer`/`reviver` let a caller round-trip values JSON can't represent on its own (Baileys'
// auth state stores Buffers, so the WhatsApp session store below passes its own BufferJSON pair).
// Plain callers (accounts.js, plans.js, ...) pass neither and get ordinary JSON.stringify/parse.
export function writeSecure(file, obj, { replacer } = {}) {
  const iv = crypto.randomBytes(12)
  const c = crypto.createCipheriv('aes-256-gcm', getKey(), iv)
  const json = replacer ? JSON.stringify(obj, replacer) : JSON.stringify(obj)
  const ct = Buffer.concat([c.update(json, 'utf8'), c.final()])
  // write to a temp file then rename: a crash mid-write used to leave a half file that readSecure() read as "empty"
  const tmp = file + '.tmp'
  fs.writeFileSync(tmp, PREFIX + Buffer.concat([iv, c.getAuthTag(), ct]).toString('base64'), { mode: 0o600 })
  fs.renameSync(tmp, file)
}

export function readSecure(file, fallback, { reviver } = {}) {
  try {
    const raw = fs.readFileSync(file, 'utf8')
    if (!raw.startsWith(PREFIX)) return reviver ? JSON.parse(raw, reviver) : JSON.parse(raw)   // old plain file
    const b = Buffer.from(raw.slice(PREFIX.length), 'base64')
    const d = crypto.createDecipheriv('aes-256-gcm', getKey(), b.subarray(0, 12))
    d.setAuthTag(b.subarray(12, 28))
    const text = Buffer.concat([d.update(b.subarray(28)), d.final()]).toString('utf8')
    return reviver ? JSON.parse(text, reviver) : JSON.parse(text)
  } catch { return fallback }
}

/** True if `file` exists and is one of our encrypted (ENC1:) files, as opposed to a legacy plain-JSON file. */
export function isSecureFile(file) {
  try { return fs.readFileSync(file, 'utf8').startsWith(PREFIX) } catch { return false }
}
