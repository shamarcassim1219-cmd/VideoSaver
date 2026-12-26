// The "Server" page of Shamar: hands a request to the caretaker of this machine (server/vps/ops.js, root) through its socket.
// Nothing is decided or kept here, and nothing of a request is written into the log (it can hold a PIN or a password).
import http from 'node:http'

const SOCK = process.env.OPS_SOCK || '/run/ms-ops/ops.sock'
const PATHS = new Set(['/restart', '/update', '/key', '/backup', '/backup/set', '/check', '/move', '/node/add', '/node/remove'])
export function askOps(path, body = {}) {
  return new Promise((resolve) => {
    const data = JSON.stringify(body)
    const r = http.request({ socketPath: SOCK, path, method: 'POST', timeout: 60_000, headers: { 'content-type': 'application/json', 'content-length': Buffer.byteLength(data) } }, (res) => {
      let t = ''
      res.on('data', (d) => { t += d })
      res.on('end', () => { try { resolve({ code: res.statusCode, body: JSON.parse(t) }) } catch { resolve({ code: 502, body: null }) } })
      res.on('error', () => resolve({ code: 502, body: null }))
    })
    r.on('timeout', () => r.destroy())
    r.on('error', (e) => resolve({ code: e.code === 'ENOENT' || e.code === 'EACCES' ? 404 : 503, body: null }))
    r.end(data)
  })
}
export async function opsAdmin(req, res, url, body, send) {
  const p = url.pathname.slice('/admin/ops'.length)
  if (p === '' && !body) {
    const a = await askOps('/status', { look: url.searchParams.get('look') === '1' })
    return a.body ? send(res, a.code, a.body) : send(res, 200, { ok: true, ready: false })
  }
  if (!body || !PATHS.has(p)) return send(res, 404, { error: 'not_found' })
  const a = await askOps(p, body)
  return a.body ? send(res, a.code, a.body) : send(res, 503, { error: 'ops', message: 'Server එකේ caretaker එකට connect වෙන්න බෑ. ටිකකින් ආයෙත් බලන්න.' })
}
/** The daily backup did not work: the admin is told once for each time. */
export function watchOps(tell) {
  let told = 0
  setInterval(async () => {
    const b = (await askOps('/status').catch(() => null))?.body?.backup
    if (!b || b.ok || !b.tried || b.tried === told) return
    if (told || Date.now() - b.tried < 20 * 60_000) tell('Backup එක හරිගියේ නෑ: ' + String(b.error).slice(0, 100))
    told = b.tried
  }, 10 * 60_000).unref()
}
