// The web app (zanebot.online/app) draws its Tools page from this file, so a change here shows up on the web
// at once, with no change to the website. A new tool = one entry in WEB_TOOLS (its paths are opened by themselves).
// A tool that is in TOOL_LIST (plans.js) but not here is still listed on the web, marked "Android app only".
import { spawn } from 'node:child_process'

const CHAT = { name: 'jid', type: 'person', label: 'Chat' }
export const WEB_TOOLS = {
  vcall: { group: 'Calls', icon: '📹', parts: [
    { form: '/api/videocall', button: 'Call now', done: 'Calling...', note: 'Only your own number or people who have sent you a message. Calls end with the video or at the time limit.', fields: [
      { name: 'to', type: 'tel', label: 'Number', need: true }, { name: 'video', type: 'file', accept: 'video/*', max: 30, label: 'Video (up to 30 MB)', need: true },
      { name: 'at', type: 'datetime', label: 'Schedule for later (leave empty to call now)' }] },
    { form: '/api/videocall', fixed: { stop: true }, button: 'End call', done: 'Call ended.', fields: [] },
    { list: '/api/videocall', body: { list: true }, key: 'jobs', title: 'Scheduled calls', head: 'to', at: 'at', remove: { path: '/api/videocall', name: 'cancel', value: 'id' } },
    { list: '/api/videocall', body: { list: true }, key: 'history', title: 'Call history', head: 'to', at: 'at', sub: 'why' }] },
  calls: { group: 'Calls', icon: '📞', parts: [{ list: '/api/calls', key: 'calls', title: 'Calls', head: 'name', sub: 'state', at: 'at' }] },
  chats: { group: 'Chats and messages', icon: '💬', screen: 'chats', parts: [] },
  locked: { group: 'Chats and messages', icon: '🔒', screen: 'locked', parts: [] },
  bulk: { group: 'Chats and messages', icon: '📣', parts: [
    { form: '/api/bulk', button: 'Send', done: 'Sending one by one. You can close this page.', note: 'Only people who have written to you.', fields: [
      { name: 'jids', type: 'people', source: '/api/bulk', label: 'People', need: true }, { name: 'text', type: 'area', label: 'Message', need: true }] },
    { form: '/api/bulk', fixed: { cancel: true }, button: 'Stop sending', done: 'Stopped.', fields: [] }] },
  schedule: { group: 'Chats and messages', icon: '⏰', parts: [
    { form: '/api/schedule', button: 'Schedule', done: 'Scheduled.', fields: [
      { name: 'to', type: 'tel', label: 'Number', need: true }, { name: 'text', type: 'area', label: 'Message', need: true }, { name: 'at', type: 'datetime', label: 'Time', need: true }] },
    { list: '/api/tools', key: 'schedules', title: 'Scheduled messages', head: 'to', sub: 'text', at: 'at', remove: { path: '/api/schedule', name: 'delete', value: 'id' } }] },
  replies: { group: 'Chats and messages', icon: '🌙', parts: [
    { form: '/api/tools', load: '/api/tools', button: 'Save', done: 'Saved.', fields: [
      { name: 'busy', type: 'bool', label: 'Busy mode' }, { name: 'busyForward', type: 'bool', label: 'Send me what I missed' },
      { name: 'busyText', type: 'area', label: 'Busy message' }, { name: 'busyWindow', type: 'window', label: 'Every day, from / to' },
      { name: 'replies', type: 'pairs', label: 'Auto replies, one per line: word = answer' }] }] },
  spy: { group: 'Spy tools', icon: '🔐', parts: [
    { form: '/api/spy/lock', title: 'Lock a message', button: 'Lock', result: 'text', fields: [
      { name: 'text', type: 'area', label: 'Message', need: true }, { name: 'password', type: 'password', label: 'Password (4 letters or more)', need: true }] },
    { form: '/api/spy/unlock', title: 'Open a secret text', button: 'Unlock', result: 'text', fields: [
      { name: 'text', type: 'area', label: 'Secret text', need: true }, { name: 'password', type: 'password', label: 'Password', need: true }] }] },
  stego: { group: 'Spy tools', icon: '🖼️', parts: [
    { form: '/api/stego/hide', title: 'Hide a message in a photo', button: 'Hide', result: 'photo', note: 'Send the photo as a document, or the message is lost.', fields: [
      { name: 'photo', type: 'photo', label: 'Photo', need: true }, { name: 'text', type: 'area', label: 'Message', need: true }, { name: 'password', type: 'password', label: 'Password (optional)' }] },
    { form: '/api/stego/read', title: 'Read a hidden message', button: 'Read', result: 'text', fields: [
      { name: 'photo', type: 'file', accept: 'image/*', max: 6, label: 'Photo file', need: true }, { name: 'password', type: 'password', label: 'Password (if it has one)' }] }] },
  boom: { group: 'Spy tools', icon: '💣', parts: [{ form: '/api/boom', button: 'Send', done: 'Sent. The bot deletes it when the time is over.', fields: [
    { ...CHAT, source: '/api/boom', need: true }, { name: 'text', type: 'area', label: 'Message', need: true },
    { name: 'secs', type: 'select', label: 'Delete after', options: [['10', '10 seconds'], ['30', '30 seconds'], ['60', '1 minute'], ['300', '5 minutes'], ['3600', '1 hour'], ['86400', '24 hours']] }] }] },
  prank: { group: 'Spy tools', icon: '😂', parts: [{ form: '/api/prank', button: 'Start the prank', done: 'Started. The last message says it was a joke.', fields: [{ ...CHAT, source: '/api/prank', need: true }] }] },
  password: { group: 'Spy tools', icon: '🔑', screen: 'password', parts: [] },
  statuses: { group: 'Activity', icon: '⭕', parts: [{ list: '/api/statuses', key: 'statuses', title: 'Statuses', head: 'name', sub: 'text', at: 'at', media: ['image', 'video', 'audio'] }] },
  deleted: { of: 'chats', title: 'Deleted messages', group: 'Activity', icon: '🗑️', parts: [{ list: '/api/deleted', key: 'deleted', title: 'Deleted messages', head: 'name', sub: 'text', at: 'at' }] },
  blocked: { group: 'Activity', icon: '🚫', parts: [{ list: '/api/blocked', key: 'blocked', title: 'Blocked contacts', head: 'name', at: 'since', remove: { path: '/api/blocked', name: 'unblock', value: 'jid', label: 'Unblock' } }] },
  report: { group: 'Activity', icon: '📊', screen: 'report', paths: ['/api/report'], parts: [] },
  numcheck: { group: 'Activity', icon: '🔎', parts: [
    { form: '/api/numinfo', button: 'Check', result: 'number', fields: [{ name: 'target', type: 'tel', label: 'Number with country code', need: true }] },
    { form: '/api/numinfo/report', title: 'Report a scam number', button: 'Report', done: 'Reported.', fields: [{ name: 'target', type: 'tel', label: 'Number', need: true }, { name: 'reason', type: 'text', label: 'What happened?' }] }] },
  soundsticker: { group: 'Sound', icon: '🔊', parts: [{ form: '/api/soundsticker', button: 'Make and send', done: 'Sent. Open the chat, long-press the sticker and add it to favourites.', note: 'Pick one sound: from the library, a file, or a TikTok link. With none, the sound of the video is used.', fields: [
    { name: 'media', type: 'media', accept: 'image/*,video/*', max: 10, label: 'Photo or video', need: true }, { name: 'sfx', type: 'select', source: '/api/soundsticker/sfx', sourceKey: 'sounds', label: 'Sound from the library' },
    { name: 'audio', type: 'file', accept: 'audio/*', max: 8, label: 'Sound file' }, { name: 'tiktok', type: 'text', label: 'TikTok link' }, { name: 'to', type: 'tel', label: 'Send to (empty = your own chat)' }] }] },
  meme: { group: 'Sound', icon: '🤣', parts: [{ form: '/api/meme', button: 'Send sticker', done: 'Sent.', fields: [
    { name: 'sticker', type: 'photo', label: 'Photo', need: true }, { name: 'audio', type: 'file', accept: 'audio/*', max: 2, label: 'Voice (optional)' }, { name: 'to', type: 'tel', label: 'Send to (empty = your own chat)' }] }] }
}
// listed by the packages, but not a page of its own in the app either
const HIDDEN = new Set(['callrem'])

const FIXED = ['info', 'web/tools', 'pair', 'status', 'settings', 'logout', 'language', 'wa/texts', 'tools', 'redeem', 'platforms',
  'chats', 'chat', 'chat/send', 'chat/send-media', 'chat/older', 'chat/edit', 'chat/delete', 'media',
  'dl', 'dl/info', 'pay/info', 'pay/submit', 'wallet', 'wallet/topup', 'wallet/buy', 'support/list', 'support/thread', 'support/new', 'support/send',
  'ff/info', 'ff/transfer', 'ff/player', 'ff/check', 'ff/status', 'ff/order',
  'tg/link', 'tg/status', 'tg/settings', 'tg/texts', 'tg/broadcast', 'tg/logout',
  'account/login/start', 'account/login/verify', 'account/signup/start', 'account/signup/verify', 'account/me', 'account/logout'].map((p) => '/api/' + p)
/** The only paths a browser may call. */
export const WEB_PATHS = new Set([...FIXED, ...Object.values(WEB_TOOLS).flatMap((t) => [...(t.paths || []), ...t.parts.flatMap((p) => [p.form, p.list, p.load, p.remove?.path, ...(p.fields || []).map((f) => f.source)])]).filter(Boolean)])

/** The Tools page: stateOf(key) gives 'open' | 'locked' | 'off'. */
export function webTools(list, stateOf) {
  const out = []
  for (const [key, title] of list) {
    if (HIDDEN.has(key)) continue
    const t = WEB_TOOLS[key]
    out.push(t ? { key, title, group: t.group, icon: t.icon, screen: t.screen || '', parts: t.parts, state: stateOf(key) } : { key, title, group: 'Android app only', icon: '🤖', screen: '', parts: [], state: 'android' })
  }
  for (const [key, t] of Object.entries(WEB_TOOLS)) if (t.of) out.push({ key, title: t.title, group: t.group, icon: t.icon, screen: t.screen || '', parts: t.parts, state: stateOf(t.of) })
  return out.sort((a, b) => (a.state === 'android') - (b.state === 'android'))
}

/** iPhone browsers cannot make .webp, so the sticker is made here. */
export function toWebp(buf) {
  return new Promise((resolve, reject) => {
    const p = spawn('ffmpeg', ['-hide_banner', '-v', 'error', '-i', 'pipe:0', '-frames:v', '1', '-vf', 'format=rgba,scale=512:512:force_original_aspect_ratio=decrease,pad=512:512:(ow-iw)/2:(oh-ih)/2:color=0x00000000', '-c:v', 'libwebp', '-q:v', '70', '-f', 'webp', 'pipe:1'], { stdio: ['pipe', 'pipe', 'ignore'] })
    const out = []
    const kill = setTimeout(() => p.kill('SIGKILL'), 30_000)
    p.stdout.on('data', (d) => out.push(d))
    p.on('error', (e) => { clearTimeout(kill); reject(e) })
    p.on('close', (c) => { clearTimeout(kill); c === 0 && out.length ? resolve(Buffer.concat(out)) : reject(new Error('bad_sticker')) })
    p.stdin.on('error', () => {})
    p.stdin.end(buf)
  })
}
