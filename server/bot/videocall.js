// Video call tool: plays a video picked in the app as the camera + sound of a WhatsApp video call.
// Limits (server side, so a changed app cannot get around them):
//   only your own number or people who have written to you, one call per bot, a few calls at once on the server,
//   1 to 5 minutes per call (set by the admin), 60 s between calls, 10 calls a day.
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'
import { callRunning, callsRest } from './watchdog.js'
import { callLibrary } from './callproc.js'
import { createRequire } from 'node:module'

const here = createRequire(import.meta.url)
/** The library and its media part must be installed; the call itself runs in a process of its own. */
const ownProcess = async () => { for (const m of ['baileys-caller', '@roamhq/wrtc']) try { here.resolve(m) } catch (e) { if (e.code === 'MODULE_NOT_FOUND') throw e } return callLibrary() }

const GAP_MS = 60_000, DAILY = 10
// One call at a time on the whole server: the library hands the events of every call to the newest one,
// so two calls at once would get each other's picture and sound.
const MAX_AT_ONCE = 1
let preparing = Promise.resolve()
const RING_MS = 60_000
let running = 0, warm = 0

const FFMPEG = process.env.FFMPEG_PATH || 'ffmpeg'
const ffmpeg = (args, ms = 180_000) => new Promise((resolve, reject) => {
  const p = spawn(FFMPEG, ['-hide_banner', '-loglevel', 'error', '-nostdin', '-y', ...args], { stdio: ['ignore', 'ignore', 'pipe'] })
  let err = ''
  const t = setTimeout(() => p.kill('SIGKILL'), ms)
  p.stderr.on('data', (d) => { err = (err + d).slice(-600) })
  p.on('error', (e) => { clearTimeout(t); reject(e) })
  p.on('close', (c) => { clearTimeout(t); c === 0 ? resolve() : reject(new Error('ffmpeg: ' + err.trim().split('\n')[0])) })
})
/** Makes the picked video light and even: same speed all through, clear and loud sound, and a silent sound track when it has none
 *  (the call ends when the sound ends, so a video without one was cut off at once). Also its first picture, shown until it starts. */
export async function prepareVideo (src, out, poster, seconds, start = 0) {
  const from = start > 0 ? ['-ss', String(start)] : []
  const video = ['-vf', "scale=640:640:force_original_aspect_ratio=decrease:force_divisible_by=2,fps=15,format=yuv420p", '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '23', '-g', '30']
  const tail = ['-c:a', 'aac', '-b:a', '96k', '-ar', '48000', '-ac', '1', '-shortest', '-t', String(seconds), '-movflags', '+faststart', out]
  try {
    await ffmpeg([...from, '-i', src, '-map', '0:v:0', '-map', '0:a:0', ...video, '-af', 'aresample=async=1:first_pts=0,loudnorm=I=-14:TP=-1.5:LRA=11,apad', ...tail])
  } catch (e) {
    if (!/matches no streams/i.test(e.message)) throw e
    await ffmpeg([...from, '-i', src, '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=mono', '-map', '0:v:0', '-map', '1:a:0', ...video, ...tail])
  }
  await ffmpeg(['-i', out, '-frames:v', '1', '-q:v', '3', poster])
  return lengthOf(out)
}
/** Length in ms (0 = not known). */
const lengthOf = (f) => new Promise((resolve) => {
  const p = spawn(FFMPEG, ['-hide_banner', '-nostdin', '-i', f], { stdio: ['ignore', 'ignore', 'pipe'] })
  let t = ''
  p.stderr.on('data', (d) => { t += d })
  p.on('error', () => resolve(0))
  p.on('close', () => { const m = /Duration: (\d+):(\d+):([\d.]+)/.exec(t); resolve(m ? Math.round((+m[1] * 3600 + +m[2] * 60 + +m[3]) * 1000) : 0) })
})

export const VCALL_TEXT = {
  bad_number: 'Enter the number with its country code, like 94711234567.',
  not_known: 'You can only call your own number or someone who has sent you a message.',
  no_video: 'Pick a video first (up to 30 MB).',
  gone: 'Pick the video again.',
  busy: 'A video call is already running.',
  server_busy: 'The server is busy with other calls. Try again in a minute.',
  too_soon: 'Wait one minute between calls.',
  daily_limit: 'You have used all 10 video calls for today.',
  bad_time: 'Pick a time between now and 30 days ahead.',
  too_many: 'You can have 3 scheduled calls at a time.',
  no_library: 'Video calling is not installed on the server yet.',
  resting: 'Video calls are paused for a short time. Try again later.',
  not_running: 'Your bot is not running right now.',
  no_answer: 'The call was not answered.',
  bad_file: 'This video cannot be played. Pick another one.',
  failed: 'The call did not go through. Try again.'
}
/** The engine's notes of one call, short enough to read: lines that say the same (but for the numbers) once, with how often. */
export function digest (lines) {
  const seen = new Map()
  for (const l of lines) {
    const key = l.replace(/^[\d.]+ /, '').replace(/\[\d+\]/, '').replace(/PULSE .*/, 'P' + Math.floor(parseFloat(l) / 3)).replace(/[\d.]+/g, '0')
    const e = seen.get(key)
    if (e) e.n++; else seen.set(key, { l: l.replace(/\[\d+\] */, ''), n: 1 })
  }
  return [...seen.values()].map((e) => e.l + (e.n > 1 ? ` (x${e.n})` : '')).join('\n') + '\n'
}
const fail = (code) => { throw new Error(code) }

export function createVideoCall ({ web = async () => true, sock, online, off, settings, save, allowed, dir, shut, library = ownProcess, playDelay = 400 }) {
  let current = null   // { call, stopped, state: preparing | ringing | playing, to }
  let last = null      // how the newest call ended: { to, at, ok, why }

  const stop = () => {
    if (!current) return { stopped: false }
    current.stopped = true
    current.call?.end()
    return { stopped: true }
  }

  const note = (to, ok, why = '') => {
    last = { to, at: Date.now(), ok, why }
    settings.vcallHistory = [{ to, at: Date.now(), ok, why }, ...(settings.vcallHistory || [])].slice(0, 20); save()
  }
  // The app sends the video as soon as it is picked: it waits here, made ready, and "Send" only names it.
  let kept = null   // { id, src, file, ready, at }
  const KEEP_MS = 30 * 60_000
  const forget = (k) => { if (k) k.ready.finally(() => Promise.all([k.src, k.file, k.poster].map((f) => fs.unlink(f).catch(() => {})))) }
  /** cut: { start, len } in seconds, the part to play when the app could not cut it out itself. */
  const keep = async (video, mins = 1, cut = {}) => {
    const buf = decode(video)
    web().then((ok) => ok && warmUp()).catch(() => {})   // a call will follow: the line and the engine are made ready meanwhile
    const start = Math.max(0, Math.min(3600, Number(cut.start) || 0)), max = Math.min(5, Math.max(1, mins)) * 60
    const len = Number(cut.len) > 0 ? Math.max(1, Math.min(max, Number(cut.len))) : max
    const id = crypto.randomBytes(9).toString('hex'), base = path.join(os.tmpdir(), `vkeep-${id}`)
    const k = { id, src: base + '.src', file: base + '.mp4', poster: base + '.jpg', at: Date.now() }
    await fs.writeFile(k.src, buf, { mode: 0o600 })
    if (!await lengthOf(k.src)) { await fs.unlink(k.src).catch(() => {}); fail('bad_file') }
    // one at a time on the whole server; null = it can not be played
    k.ready = preparing = preparing.then(() => prepareVideo(k.src, k.file, k.poster, len, start)).catch((e) => { console.log(`[video-call] ${e.message}`); return null })
    const old = kept
    kept = k
    if (old && old !== current?.kept) forget(old)
    setTimeout(() => { if (kept === k) { kept = null; if (current?.kept !== k) forget(k) } }, KEEP_MS).unref?.()
    return { id }
  }
  // One engine on the whole server may stand ready for the call that follows a picked video, for two and a half minutes.
  let ready = null   // { sock, wait, client, sink, over, timer }
  const release = (r) => { if (r.over) return false; r.over = true; warm--; clearTimeout(r.timer); if (ready === r) ready = null; return true }
  const letGo = (r) => { if (release(r)) r.wait.then((c) => c.disconnect(), () => {}) }
  const warmUp = async () => {
    if (ready || current || running || warm || callsRest() || off() || shut()) return
    const s = sock()
    if (!s || !online()) return
    warm++
    const r = ready = { sock: s, over: false, sink: null }
    r.wait = library().then((lib) => lib.makeVoipClient(s, { logger: (...a) => r.sink?.(...a) })).then((c) => { r.client = c; return c })
    r.wait.catch(() => letGo(r))
    r.timer = setTimeout(() => letGo(r), 150_000); r.timer.unref?.()
  }
  /** The waiting engine, when it still belongs to the connection the bot has now. */
  const takeReady = () => {
    const r = ready
    if (!r) return null
    if (r.sock !== sock() || (r.client && r.client.alive?.() === false)) { letGo(r); return null }
    release(r)
    return r
  }
  const keptOf = (id) => (kept && kept.id === String(id) ? kept : fail('gone'))

  const decode = (video) => {
    const buf = Buffer.isBuffer(video) ? video : Buffer.from(String(video || ''), 'base64')
    if (buf.length < 1000 || buf.length > 30 * 1024 * 1024 || buf.toString('latin1', 4, 8) !== 'ftyp') fail('no_video')
    return buf
  }

  /** video: the file (base64), or { id } of one that keep() has. */
  const start = async (number, video, mins = 1) => {
    const maxMs = Math.min(5, Math.max(1, mins)) * 60_000
    if (off() || !online() || !sock()) fail('not_running')
    if (callsRest()) fail('resting')
    if (!/^\d{9,15}$/.test(number)) fail('bad_number')
    if (!allowed(`${number}@s.whatsapp.net`)) fail('not_known')
    // mp4 / mov / 3gp files carry "ftyp" at byte 4; nothing else is handed to ffmpeg
    const have = video?.id ? keptOf(video.id) : null, buf = have ? null : decode(video)
    if (current) fail('busy')
    if (running >= MAX_AT_ONCE) fail('server_busy')
    const now = Date.now()
    const log = (settings.vcallLog || []).filter((t) => now - t < 24 * 60 * 60_000)
    if (log.length && now - log[log.length - 1] < GAP_MS) fail('too_soon')
    if (log.length >= DAILY) fail('daily_limit')

    const lib = await library().catch((e) => { console.log(`[video-call] library: ${e?.message || e}`); fail('no_library') })
    if (current) fail('busy')
    if (running >= MAX_AT_ONCE) fail('server_busy')

    const job = current = { call: null, stopped: false, state: 'preparing', to: number, kept: have }
    running++
    callRunning(true)
    settings.vcallLog = [...log, now]; save()
    // the app gets its answer now and asks how the call is going: preparing, ringing and playing can take minutes
    run(job, lib, number, buf, maxMs).catch((e) => console.log(`[video-call] ${e?.message || e}`))
    return { ringing: true, maxMinutes: maxMs / 60_000 }
  }

  const run = async (job, lib, number, buf, maxMs) => {
    const base = path.join(os.tmpdir(), `vcall-${crypto.randomUUID()}`)
    const src = base + '.src', file = job.kept ? job.kept.file : base + '.mp4', poster = base + '.jpg'
    const t0 = Date.now()
    // times of the main steps, one line in the log for every call: it shows where a slow or silent call stopped
    const steps = [], step = (x) => steps.push(`${x} ${((Date.now() - t0) / 1000).toFixed(1)}s`)
    // what WhatsApp and the media line said, each change once: call states, answers, relay connections, errors (no names or numbers)
    const media = [], book = []
    let pulse = ''
    const remark = (x) => { if (!media.includes(x) && media.length < 40) media.push(x) }
    const logger = (...a) => {
      if (a[0] === '[ENGINE NOTES]') { if (book.length < 6000) book.push(...a[1]); return }
      if (a[0] === '[PULSE]') { if (a[1] !== 'off' || a[2] !== 'off') pulse = `sound ${a[1]}, picture ${a[2]}`; return }
      const tag = String(a[0]).replace(/[[\]]/g, ''), o = a.find((x) => x && typeof x === 'object')
      if (tag === 'RTC CALL STATE') remark(`state${a[1]}@${((Date.now() - t0) / 1000).toFixed(1)}`)
      else if (tag === 'RTC INCOMING CALL STANZA') remark(`got-${o?.tag}`)
      else if (/RELAY (CONN|ICE) STATE|RELAY DC/.test(tag)) remark(`${tag.replace('RTC RELAY ', '').toLowerCase()} ${a[2] ?? ''}`.trim())
      else if (/ERROR|WARNING|MISMATCH/.test(tag)) remark(`${tag}: ${a.slice(1).filter((x) => typeof x === 'string').join(' ').replace(/\d{5,}/g, '#').slice(0, 240)}`)
    }
    let client = null, why = 'failed', played = false, timers = [], bot, keys, keysSet
    try {
      if (buf) {
        await fs.writeFile(src, buf, { mode: 0o600 })
        if (!await lengthOf(src)) fail('bad_file')
      }
      let badFile = false
      if (job.stopped) return note(number, false, 'stopped')
      // the engine starts while the bot changes its connection
      const later = web().then((ok) => { step('connected'); bot = sock(); keys = bot?.authState?.keys; keysSet = keys?.set; return ok && online() && bot ? bot : fail('not_running') })
      const first = sock(), waiting = takeReady()
      if (waiting) {
        waiting.sink = logger
        client = await waiting.wait.catch(() => null)
        if (await later !== waiting.sock || !client || client.alive?.() === false) { try { client?.disconnect() } catch {} client = null }
      }
      client ||= await (first && !waiting ? lib.makeVoipClient(first, { logger, later }) : later.then((x) => lib.makeVoipClient(x, { logger })))
      await later
      step('engine')
      if (job.stopped) return note(number, false, 'stopped')
      // While it rings nothing of the video is used up: only a black picture and silence are sent.
      const call = job.call = await client.call(number, { isVideo: true, videoSource: 'black', audioSource: 'silence', audioStartDelayMs: 0, durationMs: 0, endWhenQueueEmpty: false })
      job.state = 'ringing'; step('ringing')
      // the video is made ready WHILE it rings, so the phone rings at once
      const ready = (job.kept ? job.kept.ready.then((ms) => ms ?? fail('bad_file')) : prepareVideo(src, file, poster, Math.round(maxMs / 1000))).then((ms) => { step('video ready'); return ms })
        .catch((e) => { console.log(`[video-call] ${e.message}`); badFile = true; job.call?.end(); return 0 })
      if (job.stopped || badFile) call.end()
      timers.push(setTimeout(() => { if (!played) call.end() }, RING_MS))
      const ACTIVE = lib.CallState?.Active ?? 6
      const watcher = setInterval(() => {
        if (played || call.state !== ACTIVE) return
        played = true
        clearInterval(watcher)
        step('answered')
        // answered: a moment for the line to open, then picture and sound start together from the beginning
        timers.push(setTimeout(async () => {
          const length = await ready
          if (badFile || job.stopped) return
          job.state = 'playing'; step('playing')
          if (call.startVideo) call.startVideo(file)
          else {
          call._audioSource = call._videoSource = file   // if the line drops and comes back, it is this video again
          call.play(file)
          call.playVideo(file)
          // pictures of the ringing time that still wait in the line would hold the video back behind its sound
          const v = call._videoFeeder
          if (v) { v._queue = []; v._pendingParts = []; v._pendingBytes = 0 }
          }
          // the library does not always notice the end of the sound, so the call ends by the length of the video
          timers.push(setTimeout(() => call.end(), Math.min(maxMs, length || maxMs) + 1500))
        }, playDelay))
      }, 100)
      timers.push(watcher)
      const reason = await call.waitForEnd()
      const net = client._relay?.getStats?.()
      step(`ended(${reason})`)
      if (net) remark(`packets sent ${net.sentPackets} received ${net.receivedPackets}`)
      await ready   // its files are removed below
      if (badFile) { played = false; why = 'bad_file'; return note(number, false, why) }
      if (/STUCK|engine_exit/.test(String(reason))) played = false
      if (!played && !job.stopped) why = /error|failed|STUCK|engine_exit/.test(String(reason)) ? 'failed' : 'no_answer'
      note(number, played, played ? '' : job.stopped ? 'stopped' : why)
      if (!played && why === 'failed') console.log(`[video-call] ended (${reason})`)
    } catch (e) {
      note(number, false, VCALL_TEXT[e?.message] ? e.message : 'failed')
      if (!VCALL_TEXT[e?.message]) console.log(`[video-call] ${e?.message || e}`)
    } finally {
      console.log(`[video-call] steps: ${steps.join(', ')} | ${media.join(' ; ')}${pulse ? ' | ' + pulse : ''}`)
      if (book.length && dir) {
        const put = (name, lines) => fs.writeFile(path.join(dir, '..', '..', name), digest(lines), { mode: 0o600 }).catch(() => {})
        put('vcall-last.log', book)
        // the part that matters when picture or sound is missing: from just before the answer
        const at = parseFloat(book.find((l) => /PULSE .*"state":[56]/.test(l)) || '0')
        put('vcall-short.log', book.filter((l) => parseFloat(l) >= at - 3))
      }
      for (const t of timers) { clearTimeout(t); clearInterval(t) }
      try { client?.disconnect() } catch {}   // leaves the bot's own connection open
      if (keys && keysSet) keys.set = keysSet  // the library wraps this for each call
      if (job.kept) { if (kept !== job.kept) forget(job.kept) }   // else it stays for the next call
      else await Promise.all([src, file, poster].map((f) => fs.unlink(f).catch(() => {})))
      running--
      callRunning(false)
      current = null
    }
  }

  // ---- scheduled calls (kept in the bot's own folder, so they survive a restart) ----
  const MAX_JOBS = 3, LATE_MS = 10 * 60_000
  const jobs = () => settings.vcallJobs || []
  const fileOf = (id) => path.join(dir, `vcall-${id}.mp4`)
  const drop = async (id) => {
    settings.vcallJobs = jobs().filter((x) => x.id !== id); save()
    await fs.unlink(fileOf(id)).catch(() => {})
  }

  const schedule = async (number, video, at, mins) => {
    if (!/^\d{9,15}$/.test(number)) fail('bad_number')
    if (!allowed(`${number}@s.whatsapp.net`)) fail('not_known')
    if (!Number.isFinite(at) || at < Date.now() + 30_000 || at > Date.now() + 30 * 24 * 60 * 60_000) fail('bad_time')
    // the made-ready one: it is small and already cut
    const k = video?.id ? keptOf(video.id) : null
    if (k && await k.ready == null) fail('bad_file')
    const buf = k ? await fs.readFile(k.file) : decode(video)
    if (jobs().length >= MAX_JOBS) fail('too_many')
    const id = crypto.randomBytes(6).toString('hex')
    await fs.writeFile(fileOf(id), buf, { mode: 0o600 })
    settings.vcallJobs = [...jobs(), { id, to: number, at, mins }]; save()
    return { id }
  }

  const cancel = async (id) => {
    if (jobs().some((x) => x.id === id)) await drop(id)
    return list()
  }
  const list = (maxMinutes) => ({ maxMinutes, jobs: jobs(), history: settings.vcallHistory || [], call: current ? { to: current.to, state: current.state } : null, last: last && { ...last, message: last.why ? (VCALL_TEXT[last.why] || '') : '' } })

  let ticking = false
  const tick = async (maxMins) => {
    if (ticking) return
    ticking = true
    try {
      for (const job of jobs().filter((x) => x.at <= Date.now())) {
        const late = Date.now() - job.at > LATE_MS
        try {
          // plan ended / tool turned off since it was scheduled: do not call
          if (shut()) fail('tool_off')
          if (late) fail('missed')
          const video = (await fs.readFile(fileOf(job.id))).toString('base64')
          await start(job.to, video, Math.min(job.mins, maxMins()))
          await drop(job.id)
        } catch (e) {
          // these can pass by themselves: try again on the next tick, for up to 10 minutes
          if (!late && ['busy', 'server_busy', 'too_soon', 'not_running'].includes(e.message)) continue
          note(job.to, false, e.message)
          await drop(job.id)
        }
      }
    } finally { ticking = false }
  }
  let timer = null
  const watch = (maxMins) => { clearInterval(timer); timer = setInterval(() => tick(maxMins).catch(() => {}), 20_000) }
  const dispose = () => { clearInterval(timer); stop(); if (ready) letGo(ready); if (kept) { const k = kept; kept = null; if (current?.kept !== k) forget(k) } }

  return { start, keep, stop, schedule, cancel, list, tick, watch, dispose }
}
