// Runs after "npm install" (postinstall). Baileys answers every received message with a "delivered" receipt, which shows the
// sender a grey double tick even while the owner's phone is off. This changes that one call: a received message is only acked
// (the protocol "got it" for this device, so WhatsApp does not send it again), and the double tick comes when the phone itself
// gets it. WA_NO_DELIVERY=0 on the server brings the receipts back.
// Safe to run again and again; if Baileys changes and the code is not found it says so, and the checks show it (preview.yml).
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const dir = path.dirname(fileURLToPath(import.meta.url))
const file = path.join(dir, 'node_modules', '@whiskeysockets', 'baileys', 'lib', 'Socket', 'messages-recv.js')
export function patch(src) {
  if (src.includes('WA_NO_DELIVERY')) return { src, state: 'already' }
  // 7.2 and newer wrap the call in answerDecrypted(node, () => ...)
  const re = /(await answerDecrypted\(node, \(\) => )sendReceipt\(msg\.key\.remoteJid, participant, \[msg\.key\.id\], type,/g
  if ((src.match(re) || []).length !== 1 || !/const sendMessageAck = async \(node/.test(src) || !/\bisJidStatusBroadcast\b/.test(src)) return { src, state: 'missing' }
  const cond = `(process.env.WA_NO_DELIVERY !== '0' && (!type || type === 'inactive') && !isJidStatusBroadcast(msg.key.remoteJid)) ? sendMessageAck(node) : `
  const out = src.replace(re, (m, head) => m.replace(head, () => head + cond))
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
    .replace(/const VOIP_READY_TIMEOUT_MS = [\d_]+;/, 'const VOIP_READY_TIMEOUT_MS = 500;')
    // an answered video call starts many threads at once; with none left the engine waits for one for ever
    .replace('const PTHREAD_POOL_SIZE = 20;', 'const PTHREAD_POOL_SIZE = 32;')
    // the engine's own notes, for the log of the last call
    .replace(/(?<!ZANE_LOG \*\/ )callbacks\.onLog\?\.\(mapped, msg\);/g, '/* ZANE_LOG */ (globalThis.zaneLog ?? callbacks.onLog)?.(mapped, msg);')
}
/** The line for picture and sound of a call goes over WhatsApp's relays. Two mistakes in the library left it at "connecting" for ever:
 *  - it took the first login it was given even when WebRTC refuses it (too long, empty, a line break in it);
 *  - after one refused try the relay stayed marked "connecting", so the right login that came a moment later was never used. */
/** The status privacy of the owner ("My contacts except...") comes with the synced settings, and Baileys drops it. */
export function patchPrivacy(src) {
  if (src.includes('ZANE_STATUS_PRIVACY')) return { src, state: 'already' }
  const at = src.indexOf('processSyncAction = (')
  const m = at < 0 ? null : /\}\s*=\s*syncAction;/.exec(src.slice(at))
  if (!m) return { src, state: 'missing' }
  const cut = at + m.index + m[0].length
  return { src: src.slice(0, cut) + "\n    if (action?.statusPrivacy) ev.emit('status.privacy', action.statusPrivacy); /* ZANE_STATUS_PRIVACY */" + src.slice(cut), state: 'patched' }
}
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
/** Picture and sound of a call (three files of the library). Found by letting two of WhatsApp's engines call each other:
 *  - the engine was told its own address without the device number, so it signed picture and sound as somebody else and the phone threw all of it away;
 *  - pictures went to every helper thread, all of them busy: none was ever read and the memory filled by a gigabyte a second.
 *    WhatsApp Web starts one thread for them, so does this now;
 *  - the picture format was named wrong (NV12 is 0 here);
 *  - the engine cuts every picture to a wide one. An upright video is sent lying down with the mark "turn me", as phone cameras do. */
const ROOM = 'scale=${this.lying.w}:${this.lying.h}:force_original_aspect_ratio=decrease:force_divisible_by=2,'
export function patchPictures ({ engine, index, feeder }) {
  // the first version of this patch filled the whole picture; a tall phone cut off its sides
  if ([engine, index, feeder].every((x) => x.includes('ZANE_VIDEO'))) return { engine, index, feeder: feeder.replace('? `scale=${this.height}:${this.width}:force_original_aspect_ratio=decrease,', '? `' + ROOM) }
  const a = engine.indexOf('    sendVideoFrame = (frame'), b = engine.indexOf('    sendAudioData = (data, ptr)')
  const me = 'this._engine.initVoipStack(selfDeviceJid, selfPnJid, selfBareLid);'
  const send = 'this._engine.sendVideoFrame(frame, w, h, rate, VIDEO_FORMAT_I420, 0, useDesktopCapture);'
  const size = ['const width = config?.width ?? 640;', 'const height = config?.height ?? 480;', 'const fps = config?.fps ?? 24;']
  const pix = "'-pix_fmt', 'yuv420p'", idle = '    get queuedFrames() {'
  const vf = "'-vf', `scale=${this.width}:${this.height}:force_original_aspect_ratio=decrease,pad=${this.width}:${this.height}:(ow-iw)/2:(oh-ih)/2,fps=${this.fps}`"
  const once = (src, x) => src.split(x).length === 2
  if (a < 0 || b < a || ![me, send, ...size].every((x) => once(index, x)) || ![pix, idle, vf].every((x) => once(feeder, x))) return null
  return {
    engine: engine.slice(0, a) + `    /* ZANE_VIDEO */
    #videoThread = null;
    #videoPort = () => {
        if (this.#videoThread) return this.#videoThread.port;
        const m = this.#instance;
        if (typeof m?.startJsWorkerThread !== "function") return null;
        const thread = m.startJsWorkerThread(), port = m.PThread?.pthreads?.[m.getJsWorkerPThreadId(thread)] ?? null;
        globalThis.zaneLog?.("log", "picture thread " + (port ? "ready" : "missing"));
        this.#videoThread = { thread, port };
        return port;
    };
    sendVideoFrame = (frame, width, height, fps, format = 0, orientation = 0, useDesktopCapture = false) => {
        if (!frame?.byteLength || !width || !height) return false;
        const port = this.#videoPort();
        if (!port) return false;
        const copy = frame.buffer.slice(frame.byteOffset, frame.byteOffset + frame.byteLength);
        port.postMessage({ type: "jsWorkerCmd", jsWorkerCmd: "pushRawVideoFrame", useDesktopCapture, frameBuffer: copy, width, height, fps, format, orientation, timestamp: Date.now() }, [copy]);
        return true;
    };
    releaseVideoFrameBuffer = () => {
        try { this.#videoThread?.port?.postMessage({ type: "jsWorkerCmd", jsWorkerCmd: "releaseRawVideoFrameBuffer" }); } catch { }
    };
` + engine.slice(b),
    index: index
      .replace(me, 'this._engine.initVoipStack(selfDeviceJid, selfPnJid, this._signaling._getCallCreatorDeviceJid() || selfBareLid); /* ZANE_VIDEO */')
      // 1 = upright as it is, 2 = to be turned to the right by the phone
      .replace(send, 'this._engine.sendVideoFrame(frame, w, h, rate, VIDEO_FORMAT_I420, this._videoFeeder?.lying ? 2 : 1, useDesktopCapture);')
      .replace(size[0], 'const width = 640;')
      .replace(size[1], 'const height = 360;   // the engine makes it smaller by itself when the line is slow')
      .replace(size[2], 'const fps = 15;   // the engine takes no more than this'),
    feeder: feeder.replace(pix, "'-pix_fmt', 'nv12'")
      .replace(vf, "'-vf', this.lying // ZANE_VIDEO: an upright video, laid on its left side\n                ? `" + ROOM + "pad=${this.height}:${this.width}:(ow-iw)/2:(oh-ih)/2,fps=${this.fps},transpose=2`\n                : " + vf.slice("'-vf', ".length))
      .replace(idle, `    /** Plays this next, at once; what waits of the old source is dropped. */
    turnTo(source, lying) {
        this._stopSource();
        this._playlist = []; this._queue = []; this._pendingParts = []; this._pendingBytes = 0; this._buffering = true;
        this.lying = lying;
        this.enqueue(source);
    }
` + idle)
  }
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
      const files = { engine, index: path.join(path.dirname(engine), 'index.js'), feeder: path.join(path.dirname(engine), 'video-feeder.js') }
      const was = Object.fromEntries(Object.entries(files).map(([k, f]) => [k, fs.readFileSync(f, 'utf8')])), now = patchPictures(was)
      if (now) for (const [k, f] of Object.entries(files)) if (now[k] !== was[k]) fs.writeFileSync(f, now[k])
      console.log(`[video-call] picture and sound ${now ? 'ready' : 'have changed in the library, left alone'}`)
      console.log(`[video-call] media line ${r1 ? 'ready' : 'has changed in the library, left alone'}`)
    } else console.log('[video-call] library is not installed')
  } catch (e) { console.log(`[video-call] patch skipped: ${e.message}`) }
  try {
    const r = patch(fs.readFileSync(file, 'utf8'))
    if (r.state === 'patched') fs.writeFileSync(file, r.src)
    console.log(`[patch-baileys] ${r.state === 'patched' ? 'no double tick before the phone has it' : r.state === 'already' ? 'already patched' : 'delivery-receipt code not found, left alone'}`)
  } catch (e) { console.log(`[patch-baileys] skipped: ${e.message}`) }
  try {
    const utils = path.join(dir, 'node_modules', '@whiskeysockets', 'baileys', 'lib', 'Utils', 'chat-utils.js')
    const r = patchPrivacy(fs.readFileSync(utils, 'utf8'))
    if (r.state === 'patched') fs.writeFileSync(utils, r.src)
    console.log(`[patch-baileys] status privacy ${r.state === 'missing' ? 'not found in the library, statuses stay with the people who write' : 'is read'}`)
  } catch (e) { console.log(`[patch-baileys] status privacy skipped: ${e.message}`) }
}
