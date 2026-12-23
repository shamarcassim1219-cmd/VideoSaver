// If the server stops answering (its main thread is stuck, for example inside the video call engine), every bot and the app are
// down until somebody restarts it. A small helper thread watches for that: no sign of life for STUCK_S seconds = it ends the
// process, and systemd starts it again (Restart=always). It counts ticks, not the clock, so a paused machine is no false alarm.
import fs from 'node:fs'
import path from 'node:path'
import { Worker } from 'node:worker_threads'

const STUCK_S = Math.max(5, +process.env.STUCK_SECONDS || 40)
const REST_MS = 30 * 60_000
const life = new Int32Array(new SharedArrayBuffer(8))   // [0] ticks of the main thread, [1] a video call is running
let file = '', rest = 0

export function startWatchdog (dataDir) {
  file = path.join(dataDir, 'stuck.json')
  try {
    const last = JSON.parse(fs.readFileSync(file, 'utf8'))
    if (last.call) rest = last.at + REST_MS
    console.log(`[watchdog] the server was stuck at ${new Date(last.at).toISOString()}${last.call ? ' during a video call: calls rest for 30 minutes' : ''}`)
    fs.renameSync(file, file + '.old')
  } catch {}
  setInterval(() => Atomics.add(life, 0, 1), 1000).unref()
  const w = new Worker(`
    const { workerData: d } = require('node:worker_threads'), fs = require('node:fs')
    let last = Atomics.load(d.life, 0), quiet = 0
    setInterval(() => {
      const now = Atomics.load(d.life, 0)
      quiet = now === last ? quiet + 1 : 0
      last = now
      if (quiet < d.limit) return
      const call = Atomics.load(d.life, 1) > 0
      try { fs.writeFileSync(d.file, JSON.stringify({ at: Date.now(), call })) } catch {}
      try { fs.writeSync(2, '[watchdog] no sign of life for ' + d.limit + ' s' + (call ? ' (during a video call)' : '') + ': restarting\\n') } catch {}
      process.kill(process.pid, 'SIGKILL')
    }, 1000)`, { eval: true, workerData: { life, limit: STUCK_S, file } })
  w.on('error', (e) => console.log(`[watchdog] ${e?.message || e}`))
  w.unref()
}
/** videocall.js: a call begins (true) or is over (false). */
export const callRunning = (on) => { on ? Atomics.add(life, 1, 1) : Atomics.sub(life, 1, 1) }
/** After a call that blocked the whole server no new one starts for a while. */
export const callsRest = () => Date.now() < rest
