// Encrypted replacement for Baileys' useMultiFileAuthState.
//
// useMultiFileAuthState() writes the entire WhatsApp login (creds.json: the account's own signal
// identity/registration; plus session-*.json, sender-key-*.json, app-state-sync-key-*.json, ...)
// as plain JSON files under the sessions folder. Anyone who can read that folder - a filesystem
// or backup-access compromise, a misconfigured shared host, a stray `tar` of the data dir - can
// copy it onto their own server and come up fully logged in as that WhatsApp number, with no
// password, OTP or admin key involved.
//
// This keeps the exact same on-disk layout and get/set/clear/list/listIds interface (so nothing
// else in the codebase, and no external tooling that walks the sessions folder by filename, needs
// to change) but encrypts every file's contents with vault.js (AES-256-GCM, keyed by DATA_KEY).
// A folder that was previously written by the real useMultiFileAuthState is read as plaintext and
// re-saved encrypted the next time each file is written (same transparent-upgrade behaviour as
// vault.js's own readSecure/writeSecure).
import { mkdir, readdir, stat, unlink } from 'node:fs/promises'
import { join } from 'node:path'
import { initAuthCreds, proto, BufferJSON } from '@whiskeysockets/baileys'
import { readSecure, writeSecure } from './vault.js'

// '/', '\\' and ':' aren't valid in every id this is used for either, so mangle them the same way
// Baileys does - this only has to match far enough that filenames stay stable across writes.
const fixFileName = (file) => file?.replace(/\//g, '__')?.replace(/\\/g, '__')?.replace(/:/g, '-')

const unlinkIgnoreMissing = async (path) => {
  try { await unlink(path) } catch (e) { if (e?.code !== 'ENOENT') throw e }
}

export const useEncryptedMultiFileAuthState = async (folder) => {
  const writeData = (data, file) => writeSecure(join(folder, fixFileName(file)), data, { replacer: BufferJSON.replacer })
  // `fallback: undefined` lets a missing/corrupt/undecryptable file read as "not present" rather
  // than throwing, matching the original implementation's ENOENT -> null behaviour; a value that
  // fails to decrypt under the current DATA_KEY looks the same as "never written" to this layer
  // (requireDataKey()'s startup check is what catches a wrong/rotated key before this runs).
  const readData = (file) => readSecure(join(folder, fixFileName(file)), null, { reviver: BufferJSON.reviver })

  const folderInfo = await stat(folder).catch(() => {})
  if (folderInfo) {
    if (!folderInfo.isDirectory()) throw new Error(`found something that is not a directory at ${folder}, either delete it or specify a different location`)
  } else {
    await mkdir(folder, { recursive: true })
  }

  const creds = readData('creds.json') || initAuthCreds()

  // Same id-mangling reversal as upstream: '--' only occurs (unambiguously) as the mangled '::' in
  // sender-key ids, and '__' only as the mangled '/' in app-state-sync-key ids (base64, no '_').
  function decodeIdForType(type, encodedId) {
    if (type === 'sender-key') return encodedId.replace(/--/g, '::')
    if (type === 'app-state-sync-key') return encodedId.replace(/__/g, '/')
    return encodedId
  }

  async function* iterateType(type) {
    const entries = await readdir(folder)
    const prefix = `${fixFileName(type)}-`
    const longerPrefixes = ['sender-key-memory'].filter((other) => other !== type && other.startsWith(`${type}-`)).map((o) => `${fixFileName(o)}-`)
    for (const filename of entries) {
      if (!filename.startsWith(prefix) || filename.endsWith('.tmp')) continue
      if (longerPrefixes.some((p) => filename.startsWith(p))) continue
      const encodedId = filename.slice(prefix.length)
      yield { id: decodeIdForType(type, encodedId), filename }
    }
  }

  return {
    state: {
      creds,
      keys: {
        get: async (type, ids) => {
          const data = {}
          for (const id of ids) {
            let value = readData(`${type}-${id}.json`)
            if (type === 'app-state-sync-key' && value) value = proto.Message.AppStateSyncKeyData.fromObject(value)
            if (value != null) data[id] = value
          }
          return data
        },
        set: async (data) => {
          for (const category in data) {
            for (const id in data[category]) {
              const value = data[category][id]
              const file = `${category}-${id}.json`
              if (value) writeData(value, file)
              else await unlinkIgnoreMissing(join(folder, fixFileName(file)) + '.tmp'), await unlinkIgnoreMissing(join(folder, fixFileName(file)))
            }
          }
        },
        clear: async () => {
          const entries = await readdir(folder).catch(() => [])
          await Promise.all(entries.filter((f) => f !== 'creds.json' && !f.endsWith('.tmp')).map((f) => unlinkIgnoreMissing(join(folder, f))))
        },
        list: async function* (type) {
          for await (const entry of iterateType(type)) {
            let value = readData(entry.filename)
            if (type === 'app-state-sync-key' && value) value = proto.Message.AppStateSyncKeyData.fromObject(value)
            if (value != null) yield [entry.id, value]
          }
        },
        listIds: async function* (type) {
          for await (const entry of iterateType(type)) yield entry.id
        }
      }
    },
    saveCreds: async () => writeData(creds, 'creds.json')
  }
}
