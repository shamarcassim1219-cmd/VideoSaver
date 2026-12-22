// Runs after "npm install" (postinstall). Baileys answers every received 1:1 message with a "delivered" receipt,
// which shows the sender a grey double tick even while the owner's phone is off. This changes that one call so that,
// when WA_NO_DELIVERY=1 is set on the server, a received 1:1 message is only acked (the protocol "got it" for this
// device, so WhatsApp does not redeliver it) and no receipt is sent. Without the variable nothing changes.
// Safe to run again and again; if Baileys changes and the code is not found it just says so and leaves it alone.
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const dir = path.dirname(fileURLToPath(import.meta.url))
const file = path.join(dir, 'node_modules', '@whiskeysockets', 'baileys', 'lib', 'Socket', 'messages-recv.js')
export function patch(src) {
  if (src.includes('WA_NO_DELIVERY')) return { src, state: 'already' }
  const re = /await sendReceipt\(msg\.key\.remoteJid, participant, \[msg\.key\.id\], type, ([\s\S]*?)\? 'status'\s*:\s*undefined\);/
  if (!re.test(src)) return { src, state: 'missing' }
  const out = src.replace(re, (m, cond) =>
    `await (process.env.WA_NO_DELIVERY === '1' && !msg.key.fromMe && category !== 'peer' && !isJidGroup(msg.key.remoteJid) && !isJidStatusBroadcast(msg.key.remoteJid)\n` +
    `                            ? sendMessageAck(node)\n` +
    `                            : sendReceipt(msg.key.remoteJid, participant, [msg.key.id], type, ${cond}? 'status' : undefined));`)
  return { src: out, state: 'patched' }
}
export function patchCaller(src) {
  if (src.includes('ZANE_NEWEST_CALL')) return src
  const old = /if \(!WasmEngine\.#globalCallbacksRegistered\)\s*this\.#registerGlobalCallbacks\(\);/
  const wait = 'const VOIP_READY_TIMEOUT_MS = 15_000;'
  if (!old.test(src)) return ''
  return src
    .replace(old, 'WasmEngine.#globalCallbackListeners.clear(); /* ZANE_NEWEST_CALL */\n        this.#registerGlobalCallbacks();\n' +
      '        WasmEngine.registerGlobalCallbackListener("onVoipReady", () => this.#voipReadyResolver?.());')
    // it waited 15 s before every call for a sign that never came; the engine is ready long before
    .replace(wait, 'const VOIP_READY_TIMEOUT_MS = 2_500;')
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  // Video call library: it ships its WASM as text parts that have to be decoded once
  const decode = path.join(dir, 'node_modules', 'baileys-caller', 'scripts', 'decode-voip-wasm.mjs')
  if (fs.existsSync(decode)) await import(pathToFileURL(decode).href).catch((e) => console.log(`[video-call] decode failed: ${e.message}`))
  // The library sends events of its helper threads only to the first call since the server started, and waits 15 s before it dials.
  const engine = path.join(dir, 'node_modules', 'baileys-caller', 'dist', 'wasm-engine.js')
  try {
    if (fs.existsSync(engine)) {
      const src = fs.readFileSync(engine, 'utf8'), out = patchCaller(src)
      if (out && out !== src) fs.writeFileSync(engine, out)
      console.log(`[video-call] ${out ? 'ready' : 'the library has changed, later calls may stay silent'}`)
    } else console.log('[video-call] library is not installed')
  } catch (e) { console.log(`[video-call] patch skipped: ${e.message}`) }
  try {
    const r = patch(fs.readFileSync(file, 'utf8'))
    if (r.state === 'patched') fs.writeFileSync(file, r.src)
    console.log(`[patch-baileys] ${r.state === 'patched' ? 'patched (set WA_NO_DELIVERY=1 to use it)' : r.state === 'already' ? 'already patched' : 'delivery-receipt code not found, left alone'}`)
  } catch (e) { console.log(`[patch-baileys] skipped: ${e.message}`) }
}
