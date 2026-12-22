// Video call tool: plays a video picked in the app as the camera + sound of a WhatsApp video call.
// Limits (server side, so a changed app cannot get around them):
//   only your own number or people who have written to you, one call per bot, a few calls at once on the server,
//   1 to 5 minutes per call (set by the admin), 60 s between calls, 10 calls a day.
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import crypto from 'node:crypto'

const GAP_MS = 60_000, DAILY = 10
const MAX_AT_ONCE = Number(process.env.VCALL_MAX || 2)
let running = 0

export const VCALL_TEXT = {
  bad_number: 'Enter the number with its country code, like 94711234567.',
  not_known: 'You can only call your own number or someone who has sent you a message.',
  no_video: 'Pick a video first (up to 30 MB).',
  busy: 'A video call is already running.',
  server_busy: 'The server is busy with other calls. Try again in a minute.',
  too_soon: 'Wait one minute between calls.',
  daily_limit: 'You have used all 10 video calls for today.',
  bad_time: 'Pick a time between now and 30 days ahead.',
  too_many: 'You can have 3 scheduled calls at a time.',
  no_library: 'Video calling is not installed on the server yet.',
  not_running: 'Your bot is not running right now.'
}
const fail = (code) => { throw new Error(code) }

export function createVideoCall ({ sock, online, off, settings, save, allowed, dir, shut }) {
  let current = null   // { call, stopped }

  const stop = () => {
    if (!current) return { stopped: false }
    current.stopped = true
    current.call?.end()
    return { stopped: true }
  }

  const note = (to, ok, why = '') => {
    settings.vcallHistory = [{ to, at: Date.now(), ok, why }, ...(settings.vcallHistory || [])].slice(0, 20); save()
  }
  const decode = (video) => {
    const buf = Buffer.from(String(video || ''), 'base64')
    if (buf.length < 1000 || buf.length > 30 * 1024 * 1024 || buf.toString('latin1', 4, 8) !== 'ftyp') fail('no_video')
    return buf
  }

  const start = async (number, video, mins = 1) => {
    const maxMs = Math.min(5, Math.max(1, mins)) * 60_000
    if (off() || !online() || !sock()) fail('not_running')
    if (!/^\d{9,15}$/.test(number)) fail('bad_number')
    if (!allowed(`${number}@s.whatsapp.net`)) fail('not_known')
    // mp4 / mov / 3gp files carry "ftyp" at byte 4; nothing else is handed to ffmpeg
    const buf = decode(video)
    if (current) fail('busy')
    if (running >= MAX_AT_ONCE) fail('server_busy')
    const now = Date.now()
    const log = (settings.vcallLog || []).filter((t) => now - t < 24 * 60 * 60_000)
    if (log.length && now - log[log.length - 1] < GAP_MS) fail('too_soon')
    if (log.length >= DAILY) fail('daily_limit')

    const job = current = { call: null, stopped: false }
    running++
    const file = path.join(os.tmpdir(), `vcall-${crypto.randomUUID()}.mp4`)
    let client = null
    const cleanup = async () => {
      try { client?.disconnect() } catch {}   // leaves the bot's own connection open
      await fs.unlink(file).catch(() => {})
      running--
      current = null
    }
    try {
      const lib = await import('baileys-caller').catch(() => fail('no_library'))
      await fs.writeFile(file, buf, { mode: 0o600 })
      client = await lib.makeVoipClient(sock())
      if (job.stopped) { await cleanup(); return { ringing: false } }
      job.call = await client.call(number, { isVideo: true, videoSource: file, audioSource: file, durationMs: maxMs })
      settings.vcallLog = [...log, now]; save()
      if (job.stopped) job.call.end()
      // safety net in case the library never reports the end
      const guard = setTimeout(() => job.call.end(), maxMs + 5000)
      job.call.waitForEnd().finally(() => { clearTimeout(guard); cleanup() })
      note(number, true)
      return { ringing: true, maxMinutes: maxMs / 60_000 }
    } catch (e) {
      await cleanup()
      throw e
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
    const buf = decode(video)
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
  const list = () => ({ jobs: jobs(), history: settings.vcallHistory || [] })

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
  const dispose = () => { clearInterval(timer); stop() }

  return { start, stop, schedule, cancel, list, tick, watch, dispose }
}
