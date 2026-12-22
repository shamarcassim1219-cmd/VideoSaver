// Preview check: the call library installs, loads its network part and starts two calls one after the other (no real call is made).
import { pathToFileURL } from 'node:url'
import path from 'node:path'
const root = path.resolve('node_modules/baileys-caller/dist')
const lib = await import('baileys-caller')
console.log('library', typeof lib.makeVoipClient, 'network', typeof ((await import('@roamhq/wrtc')).default ?? {}).RTCPeerConnection)
const { WasmEngine } = await import(pathToFileURL(path.join(root, 'wasm-engine.js')).href)
for (const tag of [1, 2]) {
  const got = []
  const e = new WasmEngine({ callbacks: { onSignalingXmpp: (p, c, x) => got.push('offer ' + x?.length), onCallEvent: (t) => got.push('event ' + t), sendDataToRelay () {} } })
  const t = Date.now()
  await e.initialize(); e.initVoipStack('123456789:5@lid', '94711111111@s.whatsapp.net', '123456789@lid'); await e.waitForVoipStackReady()
  const ready = Date.now() - t
  const r = e.startCall({ peerJid: '987654321@lid', peerPn: '94722222222@s.whatsapp.net', peerList: ['987654321:0@lid'], callId: '00AABBCCDDEEFF00112233445566778' + tag, isVideo: true, isLidCall: true, isFromDialer: false })
  await new Promise((x) => setTimeout(x, 3000))
  console.log('call', tag, 'ready in', ready, 'ms, start', r, '|', got.join(', '))
  e.destroy()
}
process.exit()
