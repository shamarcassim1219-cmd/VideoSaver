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
  // every step by itself: a server that has an older version of this patch gets only what is new
  if (!src.includes('ZANE_NEWEST_CALL')) {
    const old = /if \(!WasmEngine\.#globalCallbacksRegistered\)\s*this\.#registerGlobalCallbacks\(\);/
    if (!old.test(src)) return ''
    src = src.replace(old, 'WasmEngine.#globalCallbackListeners.clear(); /* ZANE_NEWEST_CALL */\n        this.#registerGlobalCallbacks();\n' +
      '        WasmEngine.registerGlobalCallbackListener("onVoipReady", () => this.#voipReadyResolver?.());')
  }
  return src
    // it waited 15 s before every call for a sign that never came; the engine is ready long before
    .replace('const VOIP_READY_TIMEOUT_MS = 15_000;', 'const VOIP_READY_TIMEOUT_MS = 2_500;')
    // an answered video call starts many threads at once; with none left the engine waits for one for ever
    .replace('const PTHREAD_POOL_SIZE = 20;', 'const PTHREAD_POOL_SIZE = 32;')
    // the engine's own notes, for the log of the last call
    .replace(/(?<!ZANE_LOG \*\/ )callbacks\.onLog\?\.\(mapped, msg\);/g, '/* ZANE_LOG */ (globalThis.zaneLog ?? callbacks.onLog)?.(mapped, msg);')
}
/** The line for picture and sound of a call goes over WhatsApp's relays. Two mistakes in the library left it at "connecting" for ever:
 *  - it took the first login it was given even when WebRTC refuses it (too long, empty, a line break in it);
 *  - after one refused try the relay stayed marked "connecting", so the right login that came a moment later was never used. */
export function patchRelay(src) {
  if (src.includes('ZANE_RELAY')) return src
  const cred = 'answerSdp = replaceIceCredentials(answerSdp, info.authToken ?? info.token, info.key);'
  const quit = 'if (connection.state === "open" || connection.state === "connecting") {'
  const miss = 'this._log("[RTC RELAY ENSURE CONNECTION ERROR]", connection.info?.id, err?.message || err);'
  const head = 'const buildRemoteRelayAnswer = '
  if (![cred, quit, miss, head].every((x) => src.split(x).length === 2)) return ''
  return src
    .replace(head, () => `/* ZANE_RELAY */
const iceClean = (x) => String(x ?? "").replace(/\\s+/g, "");
const iceOk = (x, min) => x.length >= min && x.length <= 256 && /^[A-Za-z0-9+\\/=_#-]+$/.test(x);
const iceUser = info => { const all = [info.authToken, info.token].map(iceClean); return all.find(x => iceOk(x, 4)) ?? ""; };
const iceShape = x => { const c = String(x ?? ""); return x == null ? "none" : c.length + (/[^A-Za-z0-9+\\/=]/.test(c) ? " odd:" + [...new Set(c.replace(/[A-Za-z0-9+\\/=]/g, ""))].slice(0, 5).map(z => z.charCodeAt(0)).join(",") : ""); };
const iceKeyOf = info => iceUser(info) + "|" + iceClean(info.key);
` + head)
    .replace(cred, 'answerSdp = replaceIceCredentials(answerSdp, iceUser(info), iceClean(info.key));')
    .replace(quit, () => `if (!iceUser(info) || !iceOk(iceClean(info.key), 22)) {
                this._log("[RTC RELAY LOGIN WARNING]", "auth " + iceShape(info.authToken), "token " + iceShape(info.token), "key " + iceShape(info.key));
                return;   // packets wait in the buffer until the relay list brings a usable login
            }
            if (connection.refused === iceKeyOf(info)) return;
            ` + quit)
    .replace(miss, () => miss + `
                connection.refused = iceKeyOf(info);
                connection.state = "failed";
                if (connection.connectionTimeout) { clearTimeout(connection.connectionTimeout); connection.connectionTimeout = null; }
                this._closePeerObjects(connection);
                this._log("[RTC RELAY LOGIN ERROR]", "auth " + iceShape(info.authToken), "token " + iceShape(info.token), "key " + iceShape(info.key));`)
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
      const relay = path.join(dir, 'node_modules', 'baileys-caller', 'dist', 'relay-transport.js')
      const r0 = fs.readFileSync(relay, 'utf8'), r1 = patchRelay(r0)
      if (r1 && r1 !== r0) fs.writeFileSync(relay, r1)
      console.log(`[video-call] media line ${r1 ? 'ready' : 'has changed in the library, left alone'}`)
    } else console.log('[video-call] library is not installed')
  } catch (e) { console.log(`[video-call] patch skipped: ${e.message}`) }
  try {
    const r = patch(fs.readFileSync(file, 'utf8'))
    if (r.state === 'patched') fs.writeFileSync(file, r.src)
    console.log(`[patch-baileys] ${r.state === 'patched' ? 'patched (set WA_NO_DELIVERY=1 to use it)' : r.state === 'already' ? 'already patched' : 'delivery-receipt code not found, left alone'}`)
  } catch (e) { console.log(`[patch-baileys] skipped: ${e.message}`) }
}
