// Game Mode of the Android app, managed in Shamar: on or off for everybody, and each tool Free, Pro or Off.
// The tools run on the phone itself; the app reads this list (public, nothing private in it) and keeps the last one it got.
import fs from 'node:fs'
import path from 'node:path'

// key, name in Shamar, what it is until Shamar changes it
export const GAME_TOOLS = [
  ['stats', 'Numbers (FPS, ping, heat)', 'free'], ['record', 'Record', 'free'], ['shot', 'Screenshot', 'free'], ['macro', 'Macro', 'free'], ['combo', 'Combo', 'free'],
  ['cross', 'Crosshair', 'free'], ['zoom', 'Magnifier', 'free'], ['silence', 'Silence', 'free'], ['clean', 'Clean RAM', 'free'], ['sound', 'Sound', 'free'],
  ['hz', 'Refresh rate', 'free'], ['size', 'Screen size', 'free'], ['dns', 'DNS', 'free'], ['rest', 'Break time', 'free'], ['heat', 'Heat alert', 'free'],
  ['net', 'Steady network', 'free'], ['data', 'Background data off', 'pro'], ['wifi', 'Wi-Fi low latency', 'pro'], ['stuck', 'Network refresh', 'pro'],
]
const HOW = ['free', 'pro', 'off']
let file = '', db = { on: true, tools: {} }

export function initGame(dir) {
  file = path.join(dir, 'gamemode.json')
  try { const j = JSON.parse(fs.readFileSync(file, 'utf8')); db = { on: j.on !== false, tools: j.tools && typeof j.tools === 'object' ? j.tools : {} } } catch { /* first run */ }
}
const how = (k, first) => HOW.includes(db.tools[k]) ? db.tools[k] : first
export const gameState = () => ({ on: db.on, tools: Object.fromEntries(GAME_TOOLS.map(([k, , f]) => [k, how(k, f)])) })

export function gameAdmin(b) {
  if (b) {
    const next = { on: typeof b.on === 'boolean' ? b.on : db.on, tools: { ...db.tools } }
    if (b.tools != null) {
      if (typeof b.tools !== 'object' || Array.isArray(b.tools)) return { error: 'bad', message: 'Choose Free, Pro or Off.' }
      for (const [k, v] of Object.entries(b.tools)) {
        if (!GAME_TOOLS.some((t) => t[0] === k) || !HOW.includes(v)) return { error: 'bad', message: 'Choose Free, Pro or Off.' }
        next.tools[k] = v
      }
    }
    try { if (file) { fs.writeFileSync(file + '.tmp', JSON.stringify(next)); fs.renameSync(file + '.tmp', file) } } catch { return { error: 'save', message: 'It could not be saved. Try again.' } }
    db = next
  }
  return { ok: true, on: db.on, tools: GAME_TOOLS.map(([key, title, f]) => ({ key, title, how: how(key, f) })) }
}
