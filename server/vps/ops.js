// =====================================================================
//  The server's caretaker: what the "Server" page in Shamar does. Runs as root (service ms-ops), apart from the bot.
//  It only knows the actions below and never runs a command that comes from outside. The bot server (user msbot) reaches it through a
//  socket on this machine; what can do harm asks for the PIN, which only this program can check (/etc/ms-ops.json, root only).
//    node ops.js            the service
//    node ops.js pin        set the PIN (typed on standard input)
//    node ops.js restore    a new VPS after the old one died: gets the last backup (see tools/vps.sh restore)
// =====================================================================
import fs from 'node:fs'
import path from 'node:path'
import http from 'node:http'
import net from 'node:net'
import os from 'node:os'
import crypto from 'node:crypto'
import { spawn } from 'node:child_process'
import { pathToFileURL } from 'node:url'

const HOME = '/opt/ms-bot', APP = HOME + '/app', DATA = HOME + '/data', ENV = '/etc/ms-bot.env'
const CONF = '/etc/ms-ops.json', VAR = '/var/lib/ms-ops', STATE = VAR + '/state.json', MOVED = '/etc/ms-ops.moved', TRIAL = '/etc/ms-ops.trial', SOCK = '/run/ms-ops/ops.sock'
const REPO = process.env.OPS_REPO || 'shamarcassim1219-cmd/VideoSaver'
// the server's code lives in a private repo: read with a key that can only read it (Shamar > Server > Keys > GitHub)
const CLOSED = process.env.OPS_CLOSED || 'shamarcassim1219-cmd/zonara-server'
const GH = process.env.OPS_GH || 'https://api.github.com', DL = process.env.OPS_DL || 'https://codeload.github.com'
const GUARD_MIN = 15
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')) } catch { return d } }
const writeRoot = (f, t) => { fs.writeFileSync(f + '.tmp', t, { mode: 0o600 }); fs.renameSync(f + '.tmp', f) }
fs.mkdirSync(VAR, { recursive: true, mode: 0o700 })
let conf = { branch: 'server', ...readJson(CONF, {}) }, st = { job: null, commit: '', ...readJson(STATE, {}) }
const saveConf = () => writeRoot(CONF, JSON.stringify(conf)), saveState = () => writeRoot(STATE, JSON.stringify(st))

// ---------------- running things ----------------
/** A stop with a reason. si = what the owner reads, in simple words. */
class Stop extends Error { constructor(si, detail = '') { super(si); this.si = si; this.detail = detail } }
const secrets = new Set()
const envMap = () => Object.fromEntries((() => { try { return fs.readFileSync(ENV, 'utf8') } catch { return '' } })().split('\n').map((l) => /^([A-Z][A-Z0-9_]*)=(.*)$/.exec(l)).filter(Boolean).map((m) => [m[1], m[2]]))
/** Text for the "Copy" button: no key, password or PIN may be in it. */
function clean(t) {
  let s = String(t || '').replace(/\u001b\[[0-9;]*m/g, '')
  const hide = [...secrets, conf.backup?.secret, conf.backup?.key, conf.gh, ...Object.entries(envMap()).filter(([k, v]) => /KEY|SECRET|TOKEN|JSON|PASS/.test(k) && !v.startsWith('/')).map(([, v]) => v)]
  for (const x of hide) if (x && String(x).length > 5) s = s.split(x).join('***')
  return s.replace(/(--token[= ]+|Bearer )\S+/gi, '$1***').replace(/eyJ[\w-]{20,}[\w.=-]*/g, '***').slice(-2500)
}
/** Runs one program (never through a shell with outside words in it). user = as somebody who is not root. */
function run(cmd, args = [], { input = null, user = '', env = {}, minutes = 5, ok = [0], quiet = false } = {}) {
  if (user) { args = ['-u', user, '--', cmd, ...args]; cmd = 'runuser' }
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { env: { PATH: '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin', LANG: 'C.UTF-8', DEBIAN_FRONTEND: 'noninteractive', HOME: user ? HOME + '/.npm-home' : '/root', ...env }, cwd: '/' })
    let out = '', err = ''
    const t = setTimeout(() => { err += '\n(took too long)'; p.kill('SIGKILL') }, minutes * 60_000)
    p.stdout.on('data', (d) => { out = (out + d).slice(-60_000) })
    p.stderr.on('data', (d) => { err = (err + d).slice(-20_000) })
    p.on('error', (e) => { clearTimeout(t); reject(new Error(`${cmd}: ${e.code || e.message}`)) })
    p.on('close', (code) => { clearTimeout(t); if (ok.includes(code) || quiet) resolve({ code, out, err }); else reject(Object.assign(new Error(`${path.basename(cmd)} ended with ${code}`), { detail: (out.slice(-1500) + '\n' + err.slice(-1500)).trim(), code })) })
    p.stdin.on('error', () => {})
    p.stdin.end(input ?? '')
  })
}
const sh = (script, o) => run('bash', ['-c', 'set -euo pipefail\n' + script], o)   // only with fixed words
const port = () => +envMap().PORT || 3000
async function health(base = `http://127.0.0.1:${port()}`) {
  try { const r = await fetch(base + '/health', { signal: AbortSignal.timeout(5000) }); const j = await r.json(); return r.ok && j.ok === true ? j : null } catch { return null }
}
const prop = async (unit, p) => (await run('systemctl', ['show', unit, '-p', p, '--value'], { quiet: true })).out.trim()
/** The bot answers and stays up (it did not just start again). */
async function healthy(sec = 90) {
  for (const end = Date.now() + sec * 1000; Date.now() < end; await sleep(1500)) {
    if (!await health()) continue
    const pid = await prop('ms-bot', 'MainPID')
    await sleep(8000)
    if (await health() && pid === await prop('ms-bot', 'MainPID')) return true
  }
  return false
}
const botLog = async () => (await run('journalctl', ['-u', 'ms-bot', '--no-pager', '-n', '25', '-o', 'cat'], { quiet: true })).out

// ---------------- one job at a time ----------------
let working = false
const step = (si, pct) => { if (st.job) { st.job.step = si; if (pct !== undefined) st.job.pct = pct; saveState() } console.log('[ops] ' + (st.job?.kind || '') + ': ' + si) }
function start(kind, title, f) {
  if (working) throw new Stop('දැන් වෙන වැඩක් වෙනවා. ඒක ඉවර වුණාම ආයෙත් ඔබන්න.')
  if (fs.existsSync(MOVED)) throw new Stop('මේ server එක අලුත් එකකට මාරු කරලා.')
  working = true
  st.job = { id: crypto.randomBytes(6).toString('hex'), kind, title, at: Date.now(), step: 'පටන් ගන්නවා', pct: 0, done: false }
  saveState()
  const job = st.job
  f().then((r) => { job.ok = true; job.step = r || 'ඉවරයි' }, (e) => {
    job.ok = false
    job.step = e.si || 'වැඩේ හරිගියේ නෑ. Copy ඔබලා Claude ට දෙන්න.'
    job.detail = clean([e.si ? '' : e.message, e.detail].filter(Boolean).join('\n'))
    console.log(`[ops] ${kind} failed: ${clean(e.message)}`)
  }).finally(() => { job.done = true; job.end = Date.now(); job.pct = 100; working = false; if (kind === 'backup') st.backup = { ...st.backup, tried: job.end, ok: job.ok, error: job.ok ? '' : job.step }; saveState(); if (job.after) job.after() })
  return { ok: true, job: job.id }
}

// ---------------- PIN ----------------
const hashPin = (pin, salt) => crypto.scryptSync(String(pin), salt, 32, { N: 16384, r: 8, p: 1 }).toString('hex')
export function setPin(pin) {
  if (!/^\d{6,12}$/.test(pin)) throw new Stop('PIN එක ඉලක්කම් 6ක් හෝ ඊට වැඩි වෙන්න ඕන.')
  const salt = crypto.randomBytes(16).toString('hex')
  conf.pin = { salt, hash: hashPin(pin, salt) }; conf.fails = 0; conf.until = 0
  saveConf()
}
function needPin(pin) {
  if (!conf.pin) throw new Stop('PIN එකක් තාම දාලා නෑ.')
  if ((conf.until || 0) > Date.now()) throw new Stop(`වැරදි PIN වැඩියි. තව විනාඩි ${Math.ceil((conf.until - Date.now()) / 60_000)}කින් බලන්න.`)
  // counted before it is checked: many tries at the same time get no extra guesses
  conf.fails = (conf.fails || 0) + 1
  if (conf.fails % 5 === 0) conf.until = Date.now() + 15 * 60_000 * 2 ** Math.min(6, conf.fails / 5 - 1)
  saveConf()
  const a = Buffer.from(hashPin(/^\d{6,12}$/.test(String(pin || '')) ? pin : 'x', conf.pin.salt)), b = Buffer.from(conf.pin.hash)
  if (!crypto.timingSafeEqual(a, b)) throw new Stop('PIN එක වැරදියි.')
  conf.fails = 0; conf.until = 0
  saveConf()
}

// ---------------- status ----------------
const from = () => conf.gh ? CLOSED : REPO
const ghHead = (token = conf.gh) => ({ accept: 'application/vnd.github+json', 'user-agent': 'zanebot-ops', ...(token ? { authorization: 'Bearer ' + token } : {}) })
let newest = { at: 0, sha: '', text: '' }, refused = false
async function look(force = false) {
  if (!force && Date.now() - newest.at < 10 * 60_000) return newest
  newest.at = Date.now()
  try {
    const r = await fetch(`${GH}/repos/${from()}/commits/${conf.branch}`, { headers: ghHead(), signal: AbortSignal.timeout(10_000) })
    const j = await r.json()
    refused = !!conf.gh && [401, 403, 404].includes(r.status)
    if (r.ok && /^[0-9a-f]{40}$/.test(j.sha)) newest = { at: Date.now(), sha: j.sha, text: String(j.commit?.message || '').split('\n')[0].slice(0, 120) }
  } catch {}
  return newest
}
const KEYS = { resend: 'RESEND_API_KEY', brevo: 'EMAIL_API_KEY', gemini: 'GEMINI_API_KEY', firebase: 'FCM_SERVICE_ACCOUNT_JSON', youtube: 'YT_COOKIES' }
async function status() {
  const e = envMap(), h = await health(), n = newest.sha && newest.at ? (look(), newest) : await look(), disk = fs.statfsSync('/')
  const j = st.job && { ...st.job }
  if (j) delete j.after
  return {
    ok: true, ready: true, pin: !!conf.pin, busy: working, job: j, ip: Object.values(os.networkInterfaces()).flat().find((x) => x.family === 'IPv4' && !x.internal)?.address || '',
    bot: !!h, bots: h ? { wa: h.whatsapp, tg: h.telegram } : null, tunnel: await prop('cloudflared', 'ActiveState') === 'active',
    ram: [os.totalmem() - (+(/MemAvailable:\s+(\d+)/.exec(fs.readFileSync('/proc/meminfo', 'utf8'))?.[1] || 0) * 1024), os.totalmem()], disk: [(disk.blocks - disk.bavail) * disk.bsize, disk.blocks * disk.bsize], load: os.loadavg()[0] / os.cpus().length, up: os.uptime(),
    update: n.sha ? { ready: n.sha !== st.commit, text: n.text, now: st.commit.slice(0, 7), next: n.sha.slice(0, 7) } : null,
    nodes: (conf.nodes || []).length,
    keys: { ...Object.fromEntries(Object.entries(KEYS).map(([k, v]) => [k, !!e[v]])), github: !!conf.gh }, closed: !!conf.gh, refused,
    backup: { set: !!conf.backup, on: !!conf.backup?.on, last: st.backup?.last || 0, size: st.backup?.size || 0, tried: st.backup?.tried || 0, ok: st.backup?.ok !== false, error: st.backup?.error || '', list: st.backup?.list || [] },
  }
}

// ---------------- update ----------------
const same = (a, b) => { try { return fs.readFileSync(a).equals(fs.readFileSync(b)) } catch { return false } }
const asBot = (script, o = {}) => run('bash', ['-c', 'set -euo pipefail\numask 027\n' + script], { ...o, user: 'msbot' })
async function update() {
  step('අලුත් code එක බලනවා', 5)
  const n = await look(true)
  if (refused) throw new Stop('GitHub key එක වැඩ නෑ (කාලය ඉවර වෙන්න ඇති). Keys වල GitHub එකට අලුත් එකක් දාන්න.')
  if (!n.sha) throw new Stop('GitHub එකට connect වෙන්න බැරි වුණා. ටිකකින් ආයෙත් බලන්න.')
  if (n.sha === st.commit && await health()) return 'දැනටමත් අලුත්ම එක තියෙන්නේ'
  if (fs.statfsSync('/').bavail * fs.statfsSync('/').bsize < 1.5e9) throw new Stop('Server එකේ ඉඩ මදි. Copy ඔබලා Claude ට දෙන්න.', 'less than 1.5 GB free')
  const dl = VAR + '/dl'
  fs.rmSync(dl, { recursive: true, force: true }); fs.mkdirSync(dl, { mode: 0o700 })
  step('Download වෙනවා', 15)
  const r = await fetch(conf.gh ? `${GH}/repos/${CLOSED}/tarball/${n.sha}` : `${DL}/${REPO}/tar.gz/${n.sha}`, { headers: ghHead(), signal: AbortSignal.timeout(180_000) }).catch(() => null)
  if (!r?.ok) throw new Stop('Download එක හරිගියේ නෑ. ටිකකින් ආයෙත් බලන්න.', `http ${r?.status || 0}`)
  fs.writeFileSync(dl + '/c.tgz', Buffer.from(await r.arrayBuffer()))
  await run('tar', ['-xzf', dl + '/c.tgz', '-C', dl, '--strip-components=1', '--no-same-owner', '--wildcards', '*/server/bot', '*/server/vps'])
  if (!fs.existsSync(dl + '/server/bot/server.js') || !fs.existsSync(dl + '/server/vps/ops.js')) throw new Stop('Download වුණු code එක සම්පූර්ණ නෑ. ආයෙත් බලන්න.')
  // built next to the running one: the bots go on until the very end. Files are shared until they change, and all of it is done as msbot
  step('අලුත් එක හදනවා (bots දිගටම වැඩ)', 30)
  fs.mkdirSync(HOME + '/.npm-home', { recursive: true }); await run('chown', ['-h', 'msbot:msbot', HOME, HOME + '/.npm-home']); await run('chown', ['-R', '-h', 'msbot:msbot', APP])
  await asBot(`rm -rf ${APP}.new; cp -al ${APP} ${APP}.new`)
  const pack = VAR + '/code.tar'
  await run('tar', ['-cf', pack, '-C', dl + '/server/bot', '.'])
  await sh(`runuser -u msbot -- tar -xf - -C ${APP}.new --no-same-owner < ${pack}`)   // tar puts a new file in place of an old one: the running copy keeps its own
  const deps = ['package.json', 'package-lock.json', 'patch-baileys.mjs'].every((f) => same(`${APP}/${f}`, `${APP}.new/${f}`)) && fs.existsSync(APP + '/node_modules')
  if (!deps) {
    step('Packages දානවා, විනාඩි කීපයක් යයි', 45)
    await asBot(`cd ${APP}.new; npm ci --omit=dev --no-audit --fund=false || npm install --omit=dev --no-audit --fund=false`, { minutes: 20 })
    await asBot(`cd ${APP}.new; npm install --omit=dev --no-save --no-audit --fund=false`, { minutes: 15, quiet: true })
  }
  step('Check කරනවා', 70)
  await asBot(`cd ${APP}.new; for f in *.js; do node --check "$f"; done`)
  if (!same(dl + '/server/vps/media.sh', '/root/media.sh')) { fs.copyFileSync(dl + '/server/vps/media.sh', '/root/media.sh'); await run('bash', ['/root/media.sh'], { minutes: 20, quiet: true }) }
  step('මාරු කරනවා', 80)
  await swap()
  await run('systemctl', ['start', 'ms-bot'], { quiet: true })
  step('හරියට වැඩද බලනවා', 88)
  if (!await healthy()) {
    const log = await botLog()
    step('අලුත් එක වැඩ නෑ, පරණ එක ආයෙත් දානවා', 92)
    await swapBack()
    await run('systemctl', ['start', 'ms-bot'], { quiet: true })
    const back = await healthy()
    throw new Stop(back ? 'අලුත් එක වැඩ කළේ නෑ. පරණ එක ආයෙත් දැම්මා, bots වැඩ. Copy ඔබලා Claude ට දෙන්න.' : 'Server එක start වුණේ නෑ. Copy ඔබලා ඉක්මනට Claude ට දෙන්න.', log)
  }
  st.commit = n.sha
  if (!same(dl + '/server/vps/ops.js', '/opt/ms-ops/ops.js')) {
    await run('node', ['--check', dl + '/server/vps/ops.js'])
    fs.copyFileSync(dl + '/server/vps/ops.js', '/opt/ms-ops/ops.js.tmp'); fs.renameSync('/opt/ms-ops/ops.js.tmp', '/opt/ms-ops/ops.js')
    st.job.after = () => setTimeout(() => process.exit(0), 1500)   // systemd starts the new one
  }
  fs.copyFileSync(dl + '/server/vps/setup.sh', '/root/setup.sh')
  fs.rmSync(dl, { recursive: true, force: true }); fs.rmSync(pack, { force: true })
  saveState()
  const bad = await nodesUpdate()
  return bad.length ? `Update වුණා. ඒත් ${bad.join(', ')} update වුණේ නෑ, ඒකේ bots main එකට එනවා.` : 'Update වුණා, bots වැඩ'
}
async function swap() {
  await run('systemctl', ['stop', 'ms-bot'], { quiet: true })
  await asBot(`rm -rf ${APP}.prev; mv ${APP} ${APP}.prev; mv ${APP}.new ${APP}`)
}
async function swapBack() {
  await run('systemctl', ['stop', 'ms-bot'], { quiet: true })
  await asBot(`rm -rf ${APP}.bad; mv ${APP} ${APP}.bad; mv ${APP}.prev ${APP}; rm -rf ${APP}.bad`)
}
async function restart() {
  step('Restart වෙනවා', 30)
  await run('systemctl', ['restart', 'ms-bot'], { quiet: true })
  if (!await healthy()) throw new Stop('Server එක start වුණේ නෑ. Copy ඔබලා Claude ට දෙන්න.', await botLog())
  return 'Restart වුණා, bots වැඩ'
}

// ---------------- keys ----------------
const setEnv = (text, k, v) => text.split('\n').filter((l) => !l.startsWith(k + '=')).join('\n').replace(/\n*$/, '\n') + `${k}=${v}\n`
function keyValue(name, raw) {
  const v = String(raw || '').trim(), bad = new Stop('මේ key එක හරි නෑ වගේ. ආයෙත් copy කරලා බලන්න.')
  if (name === 'firebase') {
    let j; try { j = JSON.parse(v) } catch { throw bad }
    if (!j?.private_key || !j.client_email || !j.project_id) throw bad
    let old = null; try { old = JSON.parse(Buffer.from(envMap().FCM_SERVICE_ACCOUNT_JSON || '', 'base64').toString()) } catch {}
    if (old?.project_id && old.project_id !== j.project_id) throw new Stop('මේ key එක වෙන Firebase project එකක එකක්.')
    return Buffer.from(JSON.stringify(j)).toString('base64')
  }
  if (name === 'youtube') { if (!/youtube\.com/.test(v) || !/\t/.test(v) || v.length > 200_000) throw new Stop('මේක YouTube cookies file එකක් නෙවෙයි.'); return v }
  if (!/^[\w.+/=:-]{16,400}$/.test(v) || (name === 'resend' && !v.startsWith('re_')) || (name === 'brevo' && !/^x(keysib|smtpsib)-/.test(v))) throw bad
  return v
}
/** Kept apart from the bot's keys: the bot never sees it. Tried first, so a wrong one changes nothing. */
async function setGithub(raw) {
  const v = String(raw || '').trim()
  if (!/^(github_pat_\w{20,250}|ghp_\w{20,100})$/.test(v)) throw new Stop('මේ key එක හරි නෑ වගේ. github_pat_ වලින් පටන් ගන්න එකක් ඕන.')
  if (working) throw new Stop('දැන් වෙන වැඩක් වෙනවා. ඒක ඉවර වුණාම ආයෙත් ඔබන්න.')
  const r = await fetch(`${GH}/repos/${CLOSED}/commits/${conf.branch}`, { headers: ghHead(v), signal: AbortSignal.timeout(15_000) }).catch(() => null)
  if (!r) throw new Stop('GitHub එකට connect වෙන්න බැරි වුණා. ටිකකින් ආයෙත් බලන්න.')
  if (!r.ok) throw new Stop('මේ key එකට zonara-server repo එක කියවන්න බෑ. Key එක හදද්දී ඒ repo එක තෝරලා Contents: Read දෙන්න.', `http ${r.status}`)
  conf.gh = v; saveConf(); newest = { at: 0, sha: '', text: '' }; refused = false
  return { ok: true }
}
async function setKey(name, value) {
  const before = fs.readFileSync(ENV, 'utf8')
  secrets.add(value)
  try {
    step('Key එක දානවා', 20)
    if (name === 'youtube') {
      await run('bash', ['-c', `umask 077; cat > ${DATA}/yt-cookies.txt`], { user: 'msbot', input: value + '\n' })
      writeRoot(ENV, setEnv(before, 'YT_COOKIES', DATA + '/yt-cookies.txt'))
    } else writeRoot(ENV, setEnv(before, KEYS[name], value))
    step('Restart වෙනවා', 50)
    await run('systemctl', ['restart', 'ms-bot'], { quiet: true })
    if (await healthy()) return 'Key එක දැම්මා'
    const log = await botLog()
    writeRoot(ENV, before)
    await run('systemctl', ['restart', 'ms-bot'], { quiet: true })
    throw new Stop('ඒ key එකත් එක්ක server එක start වුණේ නෑ. පරණ එක ආයෙත් දැම්මා.', log)
  } finally { secrets.delete(value) }
}

// ---------------- backup: locked here, then kept at Cloudflare R2 ----------------
const MAGIC = Buffer.from('ZBK1'), CHUNK = 1 << 20
const dkey = (pw, salt) => crypto.scryptSync(pw, salt, 32, { N: 32768, r: 8, p: 1, maxmem: 128 << 20 })
const nonce = (pre, i) => { const b = Buffer.alloc(12); pre.copy(b); b.writeUInt32BE(i, 8); return b }
/** Pieces of 1 MB, each with its own seal; the last one is marked, so a cut or changed file never passes as whole. */
export async function* lock(src, key, salt) {
  const pre = crypto.randomBytes(8), head = Buffer.concat([MAGIC, salt, pre])
  yield head
  let buf = Buffer.alloc(0), i = 0
  const seal = (d, last) => { const c = crypto.createCipheriv('aes-256-gcm', key, nonce(pre, i++)); c.setAAD(Buffer.concat([head, Buffer.from([last ? 1 : 0])])); const e = Buffer.concat([c.update(d), c.final()]), n = Buffer.alloc(5); n.writeUInt32BE(d.length); n[4] = last ? 1 : 0; return Buffer.concat([n, e, c.getAuthTag()]) }
  for await (const d of src) { buf = Buffer.concat([buf, d]); while (buf.length > CHUNK) { yield seal(buf.subarray(0, CHUNK), false); buf = buf.subarray(CHUNK) } }
  yield seal(buf, true)
}
export async function* unlock(src, getKey) {
  let buf = Buffer.alloc(0), head = null, key, pre, i = 0, end = false
  for await (const d of src) {
    buf = Buffer.concat([buf, d])
    if (!head) { if (buf.length < 28) continue; head = Buffer.from(buf.subarray(0, 28)); if (!head.subarray(0, 4).equals(MAGIC)) throw new Stop('මේක Zanebot backup එකක් නෙවෙයි.'); key = getKey(head.subarray(4, 20)); pre = head.subarray(20); buf = buf.subarray(28) }
    while (buf.length >= 5) {
      const n = buf.readUInt32BE(0), last = buf[4]
      if (end || n > CHUNK) throw new Stop('Backup එක කැඩිලා.')
      if (buf.length < 5 + n + 16) break
      const c = crypto.createDecipheriv('aes-256-gcm', key, nonce(pre, i++)); c.setAAD(Buffer.concat([head, Buffer.from([last])])); c.setAuthTag(buf.subarray(5 + n, 21 + n))
      let out; try { out = Buffer.concat([c.update(buf.subarray(5, 5 + n)), c.final()]) } catch { throw new Stop('Backup password එක වැරදියි, නැත්නම් backup එක කැඩිලා.') }
      buf = buf.subarray(21 + n); end = last === 1
      yield out
    }
  }
  if (!end || buf.length) throw new Stop('Backup එක සම්පූර්ණ නෑ.')
}
/** Pieces of exactly n bytes, only the last one may be smaller: R2 refuses an upload whose parts differ. */
export async function* pieces(src, n) {
  let buf = [], len = 0
  for await (const d of src) {
    buf.push(d); len += d.length
    if (len < n) continue
    let all = Buffer.concat(buf)
    while (all.length >= n) { yield all.subarray(0, n); all = all.subarray(n) }
    buf = [all]; len = all.length
  }
  if (len) yield Buffer.concat(buf)
}
const hmac = (k, t) => crypto.createHmac('sha256', k).update(t).digest(), sha = (b) => crypto.createHash('sha256').update(b).digest('hex')
const enc = (s) => encodeURIComponent(s).replace(/[!'()*]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase())
/** One signed request to R2 (the S3 way). */
async function r2(b, method, key = '', query = {}, body = null, stream = false) {
  const u = new URL(b.endpoint), p = '/' + [b.bucket, ...key.split('/')].filter(Boolean).map(enc).join('/'), q = Object.entries(query).sort(([x], [y]) => (x < y ? -1 : 1)).map(([k, v]) => `${enc(k)}=${enc(String(v))}`).join('&')
  for (let i = 0; ; i++) {
    const at = new Date().toISOString().replace(/[-:]|\.\d+/g, ''), day = at.slice(0, 8), h = { host: u.host, 'x-amz-content-sha256': sha(body || ''), 'x-amz-date': at }, names = Object.keys(h).sort().join(';')
    const canon = [method, p, q, ...Object.keys(h).sort().map((k) => `${k}:${h[k]}`), '', names, h['x-amz-content-sha256']].join('\n'), scope = `${day}/auto/s3/aws4_request`
    const sig = hmac(hmac(hmac(hmac(hmac('AWS4' + b.secret, day), 'auto'), 's3'), 'aws4_request'), ['AWS4-HMAC-SHA256', at, scope, sha(canon)].join('\n')).toString('hex')
    delete h.host
    let r = null, why = ''
    try { r = await fetch(`${u.origin}${p}${q ? '?' + q : ''}`, { method, body, headers: { ...h, authorization: `AWS4-HMAC-SHA256 Credential=${b.key}/${scope}, SignedHeaders=${names}, Signature=${sig}` }, signal: AbortSignal.timeout(stream ? 3 * 3600_000 : 180_000) }) } catch (e) { why = e.cause?.code || e.name }
    if (r?.ok) return stream ? r : { text: method === 'HEAD' ? '' : await r.text(), headers: r.headers }
    if (i < 3 && (!r || r.status >= 500 || r.status === 429)) { await sleep(2000 * (i + 1)); continue }
    const t = r ? (await r.text().catch(() => '')).slice(0, 300) : why
    throw new Stop(!r ? 'Cloudflare R2 එකට connect වෙන්න බැරි වුණා.' : r.status === 403 || r.status === 401 ? 'R2 keys වැරදියි, නැත්නම් bucket එකට අවසර නෑ.' : r.status === 404 ? 'R2 bucket එක හොයාගන්න බෑ.' : 'R2 එකෙන් error එකක් ආවා.', `r2 ${method} ${r?.status || 0} ${t}`)
  }
}
const list = async (b) => [...(await r2(b, 'GET', '', { 'list-type': 2, prefix: 'zanebot/' })).text.matchAll(/<Contents>.*?<Key>([^<]+)<\/Key>.*?<Size>(\d+)<\/Size>.*?<\/Contents>/gs)].map((m) => ({ key: m[1], size: +m[2], at: Date.parse(/(\d{4}-\d\d-\d\d)T(\d\d)-(\d\d)-(\d\d)/.test(m[1]) ? m[1].replace(/.*(\d{4}-\d\d-\d\d)T(\d\d)-(\d\d)-(\d\d).*/, '$1T$2:$3:$4Z') : 0) })).sort((x, y) => (x.key < y.key ? 1 : -1))
const exists = (l) => l.filter((f) => fs.existsSync('/' + f))
/** Chat photos and videos that the bots only keep for a while are left out: they are big and come again. */
const LEAVE = ['opt/ms-bot/data/archive', 'opt/ms-bot/data/sessions/*/mcache', 'opt/ms-bot/data/sessions/*/viewonce', 'opt/ms-bot/data/guide/src', 'opt/ms-bot/data/guide/up', 'opt/ms-bot/data/howto/src', 'opt/ms-bot/data/howto/up', '*.tmp']
const TUNNEL = () => [...exists(['etc/cloudflared', 'root/.cloudflared']), ...fs.readdirSync('/etc/systemd/system').filter((f) => /^cloudflared[\w-]*\.(service|timer)$/.test(f)).map((f) => 'etc/systemd/system/' + f)]
async function backup() {
  const b = conf.backup
  if (!b) throw new Stop('Backup එක තාම set කරලා නෑ.')
  step('Data එකතු කරලා lock කරනවා', 10)
  const tar = spawn('tar', ['-czf', '-', '--ignore-failed-read', '--warning=no-file-changed', '--warning=no-file-removed', ...LEAVE.map((x) => '--exclude=' + x), '-C', '/', 'opt/ms-bot/data', ...exists(['etc/ms-bot.env', 'opt/ms-bot/app/sounds']), ...TUNNEL()], { stdio: ['ignore', 'pipe', 'pipe'] })
  let err = ''; tar.stderr.on('data', (d) => { err = (err + d).slice(-1500) })
  const code = new Promise((r) => tar.on('close', r))
  const key = `zanebot/${new Date().toISOString().slice(0, 19).replace(/:/g, '-')}.zbk`
  const up = /<UploadId>([^<]+)/.exec((await r2(b, 'POST', key, { uploads: '' })).text)?.[1]
  if (!up) { tar.kill(); throw new Stop('R2 එකෙන් error එකක් ආවා.', 'no upload id') }
  let size = 0, src = 0
  const parts = []
  try {
    const send = async (d) => { parts.push((await r2(b, 'PUT', key, { partNumber: parts.length + 1, uploadId: up }, d)).headers.get('etag')); size += d.length; step(`යවනවා: ${Math.round(size / 1e6)} MB`, Math.min(70, 15 + parts.length)) }
    const counted = (async function* () { for await (const d of tar.stdout) { src += d.length; yield d } })()
    for await (const d of pieces(lock(counted, Buffer.from(b.dkey, 'hex'), Buffer.from(b.salt, 'hex')), 16 << 20)) await send(d)
    const c = await code
    if (c > 1) throw new Stop('Data ටික එකතු කරගන්න බැරි වුණා.', err)
    await r2(b, 'POST', key, { uploadId: up }, `<CompleteMultipartUpload>${parts.map((e, i) => `<Part><PartNumber>${i + 1}</PartNumber><ETag>${e}</ETag></Part>`).join('')}</CompleteMultipartUpload>`)
  } catch (e) { tar.kill(); await r2(b, 'DELETE', key, { uploadId: up }).catch(() => {}); throw e }
  // read again from there and opened: a backup nobody could open is no backup
  step('Backup එක ඇරෙනවද බලනවා', 75)
  let got = 0
  try { for await (const d of unlock((await r2(b, 'GET', key, {}, null, true)).body, () => Buffer.from(b.dkey, 'hex'))) got += d.length } catch (e) { await r2(b, 'DELETE', key).catch(() => {}); throw e }
  if (got !== src) { await r2(b, 'DELETE', key).catch(() => {}); throw new Stop('Backup එක සම්පූර්ණ නෑ. ආයෙත් බලන්න.') }
  const all = await list(b)
  for (const x of all.slice(7)) await r2(b, 'DELETE', x.key)
  st.backup = { ...st.backup, last: Date.now(), size, list: all.slice(0, 7).map(({ at, size: s }) => ({ at, size: s })) }
  return 'Backup එක හරි'
}
function backupFrom(x) {
  const one = (v) => String(v || '').trim()
  const b = { endpoint: one(x.endpoint).replace(/\/+$/, ''), bucket: one(x.bucket) || 'zanebot-backup', key: one(x.key), secret: one(x.secret) }
  let u = null; try { u = new URL(b.endpoint) } catch {}
  // the link that Cloudflare shows may already end with the bucket's name
  if (u && u.pathname.length > 1) { b.bucket = u.pathname.slice(1).split('/')[0]; b.endpoint = u.origin }
  if (!u || (u.protocol !== 'https:' && process.env.OPS_TEST !== '1') || (!/\.r2\.cloudflarestorage\.com$/.test(u.hostname) && process.env.OPS_TEST !== '1')) throw new Stop('R2 link එක හරි නෑ. https:// වලින් පටන් අරන් r2.cloudflarestorage.com වලින් ඉවර වෙන්න ඕන.')
  if (!/^[a-z0-9.-]{3,63}$/.test(b.bucket) || !/^[\w-]{10,128}$/.test(b.key) || !/^[\w/+=-]{20,200}$/.test(b.secret)) throw new Stop('R2 keys හරි නෑ වගේ. ආයෙත් copy කරලා බලන්න.')
  return b
}
async function setBackup(x) {
  if (x.off) { if (conf.backup) { conf.backup.on = false; saveConf() } return { ok: true } }
  const b = backupFrom(x), pw = String(x.password || '')
  if (pw.length < 8) throw new Stop('Backup password එක අකුරු 8ක් හෝ ඊට වැඩි වෙන්න ඕන.')
  await list(b)   // the keys are tried before they are kept
  const salt = crypto.randomBytes(16)
  conf.backup = { ...b, salt: salt.toString('hex'), dkey: dkey(pw, salt).toString('hex'), on: true }
  saveConf()
  return start('backup', 'Backup', backup)
}
const colombo = () => new Date(Date.now() + 5.5 * 3600_000)
function daily() {
  if (working || !conf.backup?.on || fs.existsSync(MOVED)) return
  const day = colombo().toISOString().slice(0, 10), tried = st.backup?.tried || 0, last = st.backup?.last || 0
  if ((colombo().getUTCHours() === 3 && st.backup?.day !== day) || (Date.now() - last > 36 * 3600_000 && Date.now() - tried > 6 * 3600_000)) { st.backup = { ...st.backup, day }; try { start('backup', 'Backup', backup) } catch {} }
}
/** A new VPS, the old one is gone: setup.sh has run, nothing is on it yet. x: endpoint, bucket, key, secret, password. */
async function restore(x) {
  const b = backupFrom(x)
  if (await prop('ms-bot', 'ActiveState') === 'active') throw new Stop('මේ server එකේ bot එකක් දැනටමත් දුවනවා. මුකුත් වෙනස් කළේ නෑ.')
  const [one] = await list(b)
  if (!one) throw new Stop('R2 එකේ backup එකක් නෑ.')
  console.log(`Backup: ${one.key} (${Math.round(one.size / 1e6)} MB)`)
  let key, salt
  const tmp = VAR + '/restore.tgz', out = fs.createWriteStream(tmp, { mode: 0o600 })
  try {
    // the whole file is opened and checked before anything is put in place
    for await (const d of unlock((await r2(b, 'GET', one.key, {}, null, true)).body, (s) => { salt = Buffer.from(s); return (key = dkey(String(x.password || ''), s)) })) if (!out.write(d)) await new Promise((r) => out.once('drain', r))
    await new Promise((r, j) => out.end((e) => (e ? j(e) : r())))
    await run('tar', ['-xzf', tmp, '-C', '/'], { minutes: 60 })
  } finally { fs.rmSync(tmp, { force: true }) }
  conf.backup = { ...b, salt: salt.toString('hex'), dkey: key.toString('hex'), on: true }
  saveConf()
  // the lines to extra servers were on the old machine: every bot starts here (those servers have stopped by themselves)
  fs.rmSync(DATA + '/nodes.json', { force: true })
  await run('chown', ['-R', 'msbot:msbot', DATA])
  fs.chmodSync(ENV, 0o600)
  await run('systemctl', ['daemon-reload'])
  await run('systemctl', ['enable', '--now', 'ms-bot'])
  if (!await healthy()) throw new Stop('Data ආවා, ඒත් bot එක start වුණේ නෑ.', await botLog())
  if (TUNNEL().length) await run('systemctl', ['enable', '--now', 'cloudflared'], { quiet: true })
  console.log('Done: the bots run here now.')
}

// ---------------- to a new VPS ----------------
const MV = VAR + '/move', KNOWN = MV + '/known', KEYF = MV + '/key'
const SSHO = ['-o', 'UserKnownHostsFile=' + KNOWN, '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=8', '-o', 'LogLevel=ERROR']
const there = (ip, script, o = {}) => run('ssh', ['-i', KEYF, '-o', 'BatchMode=yes', ...SSHO, 'root@' + ip, 'bash -s'], { ...o, input: 'set -euo pipefail\n' + script + '\n' })
const sync = (ip, from, to, more = [], minutes = 120) => run('rsync', ['-a', '--delete', ...more, '-e', ['ssh', '-i', KEYF, '-o', 'BatchMode=yes', ...SSHO].join(' '), from, `root@${ip}:${to}`], { minutes, ok: [0, 24] })   // 24 = a file was gone before it was copied
const putFile = (ip, file, text, mode = '600') => run('ssh', ['-i', KEYF, '-o', 'BatchMode=yes', ...SSHO, 'root@' + ip, `umask 077; cat > ${file}.tmp && chmod ${mode} ${file}.tmp && mv ${file}.tmp ${file}`], { input: text })
let checked = null
/** Can the bots live there? The password is used once, to put a key of our own on it; it is never written down. */
async function check(ip, password) {
  if (net.isIP(ip) !== 4 || /^(0|127)\./.test(ip)) throw new Stop('IP එක හරි නෑ.')
  if (Object.values(os.networkInterfaces()).flat().some((x) => x.address === ip)) throw new Stop('මේක දැන් තියෙන VPS එකේම IP එක. අලුත් එකේ IP එක දාන්න.')
  if (!password || password.length > 200 || /[\r\n]/.test(password)) throw new Stop('Password එක දාන්න.')
  secrets.add(password); checked = null
  try {
    step('අලුත් VPS එකට login වෙනවා', 15)
    await sh('command -v sshpass rsync >/dev/null || { apt-get update -q; apt-get install -yq sshpass rsync; }', { minutes: 10 })
    fs.rmSync(MV, { recursive: true, force: true }); fs.mkdirSync(MV, { mode: 0o700 })
    await run('ssh-keygen', ['-q', '-t', 'ed25519', '-N', '', '-C', 'zanebot-move', '-f', KEYF])
    const r = await run('sshpass', ['-e', 'ssh', '-o', 'PubkeyAuthentication=no', '-o', 'NumberOfPasswordPrompts=1', ...SSHO, 'root@' + ip, 'umask 077; mkdir -p ~/.ssh; sed -i "/ zanebot-move$/d" ~/.ssh/authorized_keys 2>/dev/null; cat >> ~/.ssh/authorized_keys'], { env: { SSHPASS: password }, input: fs.readFileSync(KEYF + '.pub', 'utf8'), quiet: true, minutes: 2 })
    if (r.code === 5) throw new Stop('Password එක වැරදියි.')
    if (r.code) throw new Stop(/timed out|refused|No route/i.test(r.err) ? 'ඒ IP එකට connect වෙන්න බෑ. VPS එක on ද, IP එක හරිද බලන්න.' : /denied/i.test(r.err) ? 'Password එක වැරදියි, නැත්නම් root login වහලා.' : 'අලුත් VPS එකට login වෙන්න බැරි වුණා.', r.err)
    step('RAM, ඉඩ, Ubuntu බලනවා', 60)
    const p = Object.fromEntries((await there(ip, `. /etc/os-release; echo "os=$ID $VERSION_ID"; echo "arch=$(uname -m)"; echo "ram=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"; echo "cpu=$(nproc)"
echo "disk=$(df -Pm / | awk 'NR==2{print $4}')"; echo "id=$(cat /etc/machine-id)"; echo "sys=$(ps -p 1 -o comm=)"; echo "bot=$(systemctl is-active ms-bot 2>/dev/null || true)"; echo "moved=$([ -e ${MOVED} ] || [ -e ${TRIAL} ] && echo 1 || echo 0)"; echo "data=$([ -d ${DATA}/sessions ] && ls ${DATA}/sessions | wc -l || echo 0)"`)).out.trim().split('\n').map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]))
    const need = Math.round((+(await run('du', ['-sm', DATA], { quiet: true })).out.split('\t')[0] || 0) * 1.2 + (fs.existsSync(APP + '/sounds') ? +(await run('du', ['-sm', APP + '/sounds'], { quiet: true })).out.split('\t')[0] : 0) + 9000)
    if (p.id === fs.readFileSync('/etc/machine-id', 'utf8').trim()) throw new Stop('මේක දැන් තියෙන VPS එකමයි.')
    if (p.os !== 'ubuntu 24.04') throw new Stop(`අලුත් VPS එකට Ubuntu 24.04 දාන්න ඕන. දැන් තියෙන්නේ ${p.os}.`)
    if (p.arch !== os.machine()) throw new Stop('අලුත් VPS එකේ CPU වර්ගය වෙනස්. Intel/AMD (x86) එකක් ගන්න.')
    if (p.bot === 'active' || (+p.data && p.moved !== '1')) throw new Stop('ඒ VPS එකේ දැනටමත් bots තියෙනවා. හිස් එකක් ගන්න.')
    if (+p.ram < 1800) throw new Stop('අලුත් VPS එකේ RAM මදි.')
    if (+p.disk < need) throw new Stop(`අලුත් VPS එකේ ඉඩ මදි. ${Math.ceil(need / 1000)} GB ක් හිස් වෙන්න ඕන.`)
    checked = { ip, at: Date.now(), used: +p.moved }
    st.job.facts = { ip, ram: +p.ram, cpu: +p.cpu, disk: +p.disk, less: +p.ram * 1048576 < os.totalmem() * 0.9 }
    return 'අලුත් VPS එක හරි. දැන් Move ඔබන්න.'
  } catch (e) { await letGo(ip); throw e } finally { secrets.delete(password) }
}
/** Our key leaves the other VPS, and this one forgets it. */
async function letGo(ip) {
  if (fs.existsSync(KEYF)) await there(ip, 'sed -i "/ zanebot-move$/d" ~/.ssh/authorized_keys', { quiet: true, minutes: 1 }).catch(() => {})
  fs.rmSync(MV, { recursive: true, force: true }); checked = null
}
async function on() { await run('systemctl', ['enable', '--now', 'ms-bot'], { quiet: true }); if (TUNNEL().length) await run('systemctl', ['enable', '--now', 'cloudflared'], { quiet: true }) }
/** Never both at once: WhatsApp would log the bots out. The other one is off for sure (it said so, or its own timer stopped it), then this one runs. */
async function comeBack(ip) {
  step('පරණ එක ආයෙත් on කරනවා', 90)
  let off = !st.guard
  for (let i = 0; i < 4 && !off; i++) off = await there(ip, 'systemctl stop ms-bot cloudflared 2>/dev/null || true; systemctl stop ms-move-guard.timer 2>/dev/null || true; systemctl disable ms-bot cloudflared 2>/dev/null || true; ! systemctl is-active --quiet ms-bot', { minutes: 2 }).then(() => true, () => sleep(5000).then(() => false))
  if (!off) { step('අලුත් එක නවතිනකම් ඉන්නවා', 92); await sleep(Math.max(0, st.guard - Date.now()) + 60_000) }
  st.guard = 0; st.away = ''; saveState()
  await on()
  return healthy()
}
async function move(ip) {
  const env = envMap(), tunnel = TUNNEL(), pub = (env.PUBLIC_URL || (process.env.OPS_TEST === '1' ? '' : 'https://bot.zanebot.online')).replace(/\/+$/, '')
  const extra = Object.values(env).filter((v) => v.startsWith('/') && !v.startsWith(HOME + '/') && !v.startsWith('/usr/') && !v.startsWith('/dev/') && fs.existsSync(v))
  let stopped = false
  try {
    step('අලුත් VPS එක හදනවා, විනාඩි 10ක් විතර යයි (bots දිගටම වැඩ)', 8)
    await there(ip, `if [ -e ${MOVED} ]; then rm -rf ${HOME}/data.old; [ -d ${DATA} ] && mv ${DATA} ${HOME}/data.old; rm -f ${MOVED}; fi
for i in $(seq 1 60); do fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 && sleep 5 || break; done
touch ${TRIAL}   # a move that did not work out may be tried again on the same VPS
command -v rsync >/dev/null || { apt-get update -q; apt-get install -yq rsync; }; mkdir -p ${APP} ${DATA} /opt/ms-ops ${VAR}; chmod 700 ${VAR}`, { minutes: 15 })
    await sync(ip, APP + '/', APP + '/', ['--exclude=/node_modules'])
    for (const f of ['setup.sh', 'media.sh']) await putFile(ip, '/root/' + f, fs.readFileSync('/root/' + f, 'utf8'))
    await there(ip, 'bash /root/setup.sh > /root/setup.log 2>&1 || { tail -30 /root/setup.log; exit 1; }; systemctl disable ms-bot 2>/dev/null || true; systemctl stop ms-bot 2>/dev/null || true', { minutes: 45 })
    step('Data copy වෙනවා (bots දිගටම වැඩ)', 45)
    await sync(ip, DATA + '/', DATA + '/')
    step('පරණ එක නවත්තලා අන්තිම ටික copy කරනවා', 65)
    // from here this one stays off, also after a power cut, until comeBack() has made sure that the other one is off
    st.away = ip; st.guard = 0; saveState(); stopped = true
    await run('systemctl', ['disable', '--now', 'ms-bot'], { quiet: true, minutes: 3 })
    if (tunnel.length) await run('systemctl', ['disable', '--now', 'cloudflared'], { quiet: true })
    await sync(ip, DATA + '/', DATA + '/')
    for (const f of extra) await run('rsync', ['-aR', '-e', ['ssh', '-i', KEYF, '-o', 'BatchMode=yes', ...SSHO].join(' '), f, `root@${ip}:/`], { minutes: 30 })
    await putFile(ip, ENV, fs.readFileSync(ENV, 'utf8'))
    if (tunnel.length) { await run('tar', ['-cf', MV + '/t.tar', '-C', '/', ...tunnel]); await putFile(ip, '/root/t.tar', fs.readFileSync(MV + '/t.tar')); await there(ip, 'tar -xf /root/t.tar -C /; rm -f /root/t.tar') }
    if (fs.existsSync('/root/.ssh/authorized_keys')) await run('ssh', ['-i', KEYF, '-o', 'BatchMode=yes', ...SSHO, 'root@' + ip, 'cat >> ~/.ssh/authorized_keys'], { input: '\n' + fs.readFileSync('/root/.ssh/authorized_keys', 'utf8') })
    step('අලුත් එක on කරනවා', 78)
    st.guard = Date.now() + GUARD_MIN * 60_000 + 30_000; saveState()
    // when this one cannot be reached any more, the new one stops by itself: that makes it safe to start here again
    await there(ip, `chown -R msbot:msbot ${HOME}; systemctl daemon-reload; systemctl stop ms-move-guard.timer 2>/dev/null || true; systemctl reset-failed ms-move-guard.timer ms-move-guard.service 2>/dev/null || true
systemd-run --quiet --collect --unit=ms-move-guard --on-active=${GUARD_MIN * 60} systemctl stop ms-bot cloudflared
systemctl restart ms-bot; for i in $(seq 1 45); do sleep 2; curl -fsS -m 4 http://127.0.0.1:${port()}/health | grep -q '"ok":true' && exit 0; done; journalctl -u ms-bot --no-pager -n 25 -o cat; exit 1`, { minutes: 4 })
    if (tunnel.length) {
      await there(ip, 'systemctl restart cloudflared', { minutes: 2 })
      step('App එකට පේනවද බලනවා', 86)
      let seen = !pub
      for (let i = 0; i < 40 && !seen; i++) { await sleep(3000); seen = !!await health(pub) }
      if (!seen) throw new Stop('අලුත් එක on වුණා, ඒත් app එකට connect වුණේ නෑ.', 'tunnel')
    }
    step('ඉවර කරනවා', 94)
    const next = { ...st, away: '', guard: 0, moved: { from: true, at: Date.now() }, job: { ...st.job, step: 'මාරු වුණා. Bots දැන් අලුත් VPS එකේ.', ok: true, done: true, end: Date.now(), pct: 100 } }
    for (const [f, t] of [[CONF, JSON.stringify(conf)], [STATE, JSON.stringify(next)], ['/opt/ms-ops/ops.js', fs.readFileSync('/opt/ms-ops/ops.js', 'utf8')], ['/etc/systemd/system/ms-ops.service', fs.readFileSync('/etc/systemd/system/ms-ops.service', 'utf8')]]) await putFile(ip, f, t)
    await there(ip, `systemctl daemon-reload; systemctl enable ms-bot ms-ops ${tunnel.length ? 'cloudflared' : ''} 2>/dev/null; systemctl restart ms-ops; systemctl stop ms-move-guard.timer; rm -f ${TRIAL}; systemctl is-active --quiet ms-bot`, { minutes: 2 })
    stopped = false
    writeRoot(MOVED, JSON.stringify({ ip, at: Date.now() }))
    st.away = ''; st.guard = 0; saveState()
    return 'මාරු වුණා. Bots දැන් අලුත් VPS එකේ.'
  } catch (e) {
    if (stopped) {
      const ok = await comeBack(ip)
      throw new Stop((e.si || 'මාරු කරන එක හරිගියේ නෑ.') + (ok ? ' පරණ එක ආයෙත් on කළා, bots වැඩ.' : ' පරණ එක start වුණේ නෑ, ඉක්මනට Claude ට දෙන්න.'), e.detail || e.message)
    }
    throw new Stop((e.si || 'අලුත් VPS එක හදන්න බැරි වුණා.') + ' පරණ එකේ bots දිගටම වැඩ.', e.detail || e.message)
  } finally { await letGo(ip) }
}

// ---------------- extra servers: they only run bots ----------------
const ND = VAR + '/nodes', NPORT = 8790
const nid = (id) => (/^[a-f0-9]{8}$/.test(String(id)) && (conf.nodes || []).find((x) => x.id === id)) || null
/** ssh and rsync to one extra server, with its own key and its own known host. */
function line(nd) {
  const d = `${ND}/${nd.id}`, opt = ['-i', d + '/key', '-o', 'BatchMode=yes', '-o', 'UserKnownHostsFile=' + d + '/known', '-o', 'StrictHostKeyChecking=accept-new', '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=8', '-o', 'LogLevel=ERROR']
  return {
    d, opt,
    sh: (script, o = {}) => run('ssh', [...opt, 'root@' + nd.ip, 'bash -s'], { ...o, input: 'set -euo pipefail\n' + script + '\n' }),
    file: (f, text, mode = '600') => run('ssh', [...opt, 'root@' + nd.ip, `umask 077; cat > ${f}.tmp && chmod ${mode} ${f}.tmp && mv ${f}.tmp ${f}`], { input: text }),
    app: () => run('rsync', ['-a', '--delete', '--exclude=/node_modules', '-e', ['ssh', ...opt].join(' '), APP + '/', `root@${nd.ip}:${APP}/`], { minutes: 60, ok: [0, 24] }),
  }
}
/** The bot server hears of an extra server through a file that only this machine can write. */
async function tellBot(o) { await run('bash', ['-c', `umask 077; cat > ${DATA}/nodes-in.json.tmp && mv ${DATA}/nodes-in.json.tmp ${DATA}/nodes-in.json`], { user: 'msbot', input: JSON.stringify(o) }) }
async function botNodes() { try { const r = await fetch(`http://127.0.0.1:${port()}/admin/nodes`, { headers: { 'x-admin-key': envMap().ADMIN_KEY }, signal: AbortSignal.timeout(8000) }); return r.ok ? (await r.json()).nodes : null } catch { return null } }
const linkUnit = (id) => `ms-link-${id}.service`
/** What the bots there need of our settings, and nothing else: no admin key, no mail, push or payment keys. */
function nodeEnv(key) {
  const e = envMap(), out = { NODE_ENV: 'production', PORT: NPORT, NODE_KEY: key, SESSIONS_DIR: DATA + '/sessions', PLANS_FILE: DATA + '/plans.json' }
  for (const k of Object.keys(e)) if (/^(DATA_KEY|WA_|PRESENCE_|MEDIA_CACHE_MB|YTDLP|YT_|GALLERY|FFMPEG|LICENSE_SERVER|TTS_|ARCHIVE_(DAYS|MSGS|CHATS|MEDIA_MB)$)/.test(k)) out[k] = e[k]
  return Object.entries(out).map(([k, v]) => `${k}=${v}`).join('\n') + '\n'
}
const nodeUnit = (ram) => `[Unit]
Description=Zonara extra server (bots only)
After=network-online.target
Wants=network-online.target

[Service]
User=msbot
WorkingDirectory=${APP}
EnvironmentFile=${ENV}
ExecStart=/usr/bin/node --max-old-space-size=${Math.round(ram * 0.75)} worker.js
Restart=always
RestartSec=3
LimitNOFILE=65535
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=full

[Install]
WantedBy=multi-user.target
`
const nodeUp = (l) => l.sh(`for i in $(seq 1 40); do sleep 1.5; systemctl is-active --quiet ms-node && curl -s -o /dev/null -m 4 -w '%{http_code}' -X POST http://127.0.0.1:${NPORT}/beat | grep -q 401 && exit 0; done; journalctl -u ms-node --no-pager -n 25 -o cat; exit 1`, { minutes: 3 })
/** The password is used once, to put a key of our own on it; it is never written down. */
async function nodeAdd(ip, password, name) {
  if (net.isIP(ip) !== 4 || /^(0|127)\./.test(ip)) throw new Stop('IP එක හරි නෑ.')
  if (Object.values(os.networkInterfaces()).flat().some((x) => x.address === ip)) throw new Stop('මේක main server එකේම IP එක. අලුත් එකේ IP එක දාන්න.')
  if ((conf.nodes || []).some((x) => x.ip === ip)) throw new Stop('ඒ server එක දැනටමත් දාලා.')
  if (!password || password.length > 200 || /[\r\n]/.test(password)) throw new Stop('Password එක දාන්න.')
  secrets.add(password)
  const nd = { id: crypto.randomBytes(4).toString('hex'), name, ip, port: 0, at: Date.now() }, l = line(nd)
  let inside = false, unit = false
  try {
    step('අලුත් server එකට login වෙනවා', 5)
    await sh('command -v sshpass rsync >/dev/null || { apt-get update -q; apt-get install -yq sshpass rsync; }', { minutes: 10 })
    fs.mkdirSync(l.d, { recursive: true, mode: 0o700 })
    const mark = 'zanora-node-' + nd.id
    await run('ssh-keygen', ['-q', '-t', 'ed25519', '-N', '', '-C', mark, '-f', l.d + '/key'])
    const r = await run('sshpass', ['-e', 'ssh', '-o', 'PubkeyAuthentication=no', '-o', 'NumberOfPasswordPrompts=1', ...l.opt.slice(4), 'root@' + ip, 'umask 077; mkdir -p ~/.ssh; sed -i "/ zanora-node-[a-f0-9]*$/d" ~/.ssh/authorized_keys 2>/dev/null; cat >> ~/.ssh/authorized_keys'], { env: { SSHPASS: password }, input: fs.readFileSync(l.d + '/key.pub', 'utf8'), quiet: true, minutes: 2 })
    if (r.code === 5) throw new Stop('Password එක වැරදියි.')
    if (r.code) throw new Stop(/timed out|refused|No route/i.test(r.err) ? 'ඒ IP එකට connect වෙන්න බෑ. Server එක on ද, IP එක හරිද බලන්න.' : /denied/i.test(r.err) ? 'Password එක වැරදියි, නැත්නම් root login වහලා.' : 'අලුත් server එකට login වෙන්න බැරි වුණා.', r.err)
    inside = true
    step('RAM, ඉඩ, Ubuntu බලනවා', 10)
    const p = Object.fromEntries((await l.sh(`. /etc/os-release; echo "os=$ID $VERSION_ID"; echo "arch=$(uname -m)"; echo "ram=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"; echo "disk=$(df -Pm / | awk 'NR==2{print $4}')"; echo "id=$(cat /etc/machine-id)"; echo "bot=$(systemctl is-active ms-bot 2>/dev/null || true)"; echo "node=$(systemctl is-active ms-node 2>/dev/null || true)"; echo "data=$(ls ${DATA}/sessions 2>/dev/null | wc -l)"`)).out.trim().split('\n').map((x) => [x.slice(0, x.indexOf('=')), x.slice(x.indexOf('=') + 1)]))
    if (p.id === fs.readFileSync('/etc/machine-id', 'utf8').trim()) throw new Stop('මේක main server එකමයි.')
    if (p.os !== 'ubuntu 24.04') throw new Stop(`අලුත් server එකට Ubuntu 24.04 දාන්න ඕන. දැන් තියෙන්නේ ${p.os}.`)
    if (p.arch !== os.machine()) throw new Stop('අලුත් server එකේ CPU වර්ගය වෙනස්. Intel/AMD (x86) එකක් ගන්න.')
    if (p.bot === 'active' || p.node === 'active' || +p.data) throw new Stop('ඒ server එකේ දැනටමත් bots තියෙනවා. හිස් එකක් ගන්න.')
    if (+p.ram < 1800) throw new Stop('අලුත් server එකේ RAM මදි.')
    if (+p.disk < 9000) throw new Stop('අලුත් server එකේ ඉඩ මදි. 9 GB ක් හිස් වෙන්න ඕන.')
    step('අලුත් server එක හදනවා, විනාඩි 10ක් විතර යයි (bots දිගටම වැඩ)', 20)
    await l.sh(`for i in $(seq 1 60); do fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 && sleep 5 || break; done
command -v rsync >/dev/null || { apt-get update -q; apt-get install -yq rsync; }; systemctl disable --now ms-bot 2>/dev/null || true; rm -rf ${DATA}; mkdir -p ${APP} ${DATA}`, { minutes: 15 })
    await l.app()
    for (const f of ['setup.sh', 'media.sh']) await l.file('/root/' + f, fs.readFileSync('/root/' + f, 'utf8'))
    await l.sh('bash /root/setup.sh > /root/setup.log 2>&1 || { tail -30 /root/setup.log; exit 1; }; systemctl disable --now ms-bot 2>/dev/null || true; systemctl mask ms-bot 2>/dev/null || true; systemctl disable --now cloudflared 2>/dev/null || true', { minutes: 45 })
    step('Bots වලට ලෑස්ති කරනවා', 75)
    const key = crypto.randomBytes(32).toString('hex'), used = (conf.nodes || []).map((x) => x.port)
    secrets.add(key)
    nd.port = 18801; while (used.includes(nd.port)) nd.port++
    // the tools' own paths were found by setup.sh on that machine: they stay as it wrote them
    const mine = (await l.sh(`grep -E '^(YTDLP|YT_DLP|GALLERY|FFMPEG|PATH)[A-Z0-9_]*=' ${ENV} || true`)).out
    await l.file(ENV, nodeEnv(key).split('\n').filter((x) => !x || !mine.split('\n').some((m) => m && m.split('=')[0] === x.split('=')[0])).join('\n') + mine)
    if (fs.existsSync(DATA + '/.vidro-datakey')) await l.file(DATA + '/.vidro-datakey', fs.readFileSync(DATA + '/.vidro-datakey', 'utf8'))
    const yt = envMap().YT_COOKIES; if (yt && yt.startsWith(DATA + '/') && fs.existsSync(yt)) await l.file(yt, fs.readFileSync(yt, 'utf8'))
    await l.file('/etc/systemd/system/ms-node.service', nodeUnit(+p.ram), '644')
    await l.sh(`mkdir -p ${DATA}/sessions; chown -R msbot:msbot ${HOME}; systemctl daemon-reload; systemctl enable ms-node 2>/dev/null; systemctl restart ms-node`)
    await nodeUp(l)
    step('Server දෙක සම්බන්ධ කරනවා', 90)
    fs.writeFileSync('/etc/systemd/system/' + linkUnit(nd.id), `[Unit]\nDescription=Line to the extra server ${nd.id}\nAfter=network-online.target\nWants=network-online.target\nStartLimitIntervalSec=0\n\n[Service]\nExecStart=/usr/bin/ssh -N -i ${l.d}/key -o BatchMode=yes -o UserKnownHostsFile=${l.d}/known -o StrictHostKeyChecking=yes -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 -L 127.0.0.1:${nd.port}:127.0.0.1:${NPORT} root@${ip}\nRestart=always\nRestartSec=3\n\n[Install]\nWantedBy=multi-user.target\n`)
    unit = true
    await run('systemctl', ['daemon-reload']); await run('systemctl', ['enable', '--now', linkUnit(nd.id)], { quiet: true })
    let ok = false
    for (let i = 0; i < 20 && !ok; i++) { await sleep(1500); ok = (await fetch(`http://127.0.0.1:${nd.port}/beat`, { method: 'POST', signal: AbortSignal.timeout(4000) }).catch(() => null))?.status === 401 }
    if (!ok) throw new Stop('Server දෙක සම්බන්ධ වුණේ නෑ.', (await run('journalctl', ['-u', linkUnit(nd.id), '--no-pager', '-n', '10', '-o', 'cat'], { quiet: true })).out)
    conf.nodes = [...(conf.nodes || []), nd]; saveConf()
    await tellBot({ add: { id: nd.id, name, ip, port: nd.port, key } })
    for (let i = 0; i < 20; i++) { await sleep(1500); if ((await botNodes())?.some((x) => x.id === nd.id && x.up)) return 'Server එක දැම්මා. Bots දැන් එකින් එක ඒකට යනවා.' }
    throw new Stop('Bot server එක අලුත් එක ගත්තේ නෑ. මුලින් Update ඔබලා ආයෙත් දාන්න.')
  } catch (e) {
    if (unit) { await run('systemctl', ['disable', '--now', linkUnit(nd.id)], { quiet: true }); fs.rmSync('/etc/systemd/system/' + linkUnit(nd.id), { force: true }); await run('systemctl', ['daemon-reload'], { quiet: true }) }
    if (conf.nodes?.includes(nd)) { conf.nodes = conf.nodes.filter((x) => x !== nd); saveConf(); await tellBot({ id: nd.id, on: false, remove: true }).catch(() => {}) }
    if (inside) await l.sh('systemctl disable --now ms-node 2>/dev/null || true; sed -i "/ zanora-node-[a-f0-9]*$/d" ~/.ssh/authorized_keys', { quiet: true, minutes: 1 }).catch(() => {})
    fs.rmSync(l.d, { recursive: true, force: true })
    throw e.si ? e : new Stop('අලුත් server එක හදන්න බැරි වුණා. Main එකේ bots දිගටම වැඩ. Copy ඔබලා Claude ට දෙන්න.', e.detail || e.message)
  } finally { secrets.delete(password) }
}
/** In order: its bots come back first, then it is emptied. A dead one: its bots are here already. */
async function nodeRemove(nd) {
  step('Bots ආපහු ගන්නවා', 10)
  await tellBot({ id: nd.id, on: false })
  let was = -1, still = 0
  for (;;) {
    await sleep(4000)
    const x = (await botNodes())?.find((y) => y.id === nd.id)
    if (x === undefined && await health()) break
    if (!x) { if (++still > 60) throw new Stop('Bot server එක උත්තර දෙන්නේ නෑ. ටිකකින් ආයෙත් බලන්න.'); continue }
    if (!x.bots) break
    if (x.bots === was) { if (++still > 90) throw new Stop('Bots ආපහු ගන්න බැරි වුණා. ටිකකින් ආයෙත් බලන්න.') } else { still = 0; was = x.bots; step(`Bots ආපහු එනවා, තව ${x.bots}`, 40) }
  }
  step('අයින් කරනවා', 80)
  await tellBot({ id: nd.id, remove: true })
  const l = line(nd)
  await l.sh(`systemctl disable --now ms-node 2>/dev/null || true; rm -rf ${DATA} ${ENV}; sed -i "/ zanora-node-[a-f0-9]*$/d" ~/.ssh/authorized_keys`, { quiet: true, minutes: 3 }).catch(() => {})
  await run('systemctl', ['disable', '--now', linkUnit(nd.id)], { quiet: true })
  fs.rmSync('/etc/systemd/system/' + linkUnit(nd.id), { force: true }); await run('systemctl', ['daemon-reload'], { quiet: true })
  fs.rmSync(l.d, { recursive: true, force: true })
  conf.nodes = conf.nodes.filter((x) => x !== nd); saveConf()
  return 'Server එක අයින් කළා. Bots main එකේ.'
}
/** After an update of this server the extra ones get the same code. One that does not work is left out: its bots come here. */
async function nodesUpdate() {
  const bad = []
  for (const nd of conf.nodes || []) {
    const l = line(nd)
    step(`${nd.name} update කරනවා`, 95)
    try {
      const sum = `cat ${APP}/package.json ${APP}/package-lock.json ${APP}/patch-baileys.mjs 2>/dev/null | sha256sum`
      const before = (await l.sh(sum)).out
      await l.app()
      await l.file('/root/media.sh', fs.readFileSync('/root/media.sh', 'utf8'))
      if ((await l.sh(sum)).out !== before) await l.sh(`cd ${APP}; npm ci --omit=dev --no-audit --fund=false >/dev/null || npm install --omit=dev --no-audit --fund=false >/dev/null; npm install --omit=dev --no-save --no-audit --fund=false >/dev/null || true`, { minutes: 30 })
      await l.sh(`chown -R msbot:msbot ${APP}; systemctl restart ms-node`)
      await nodeUp(l)
    } catch (e) { bad.push(nd.name); console.log(`[ops] ${nd.name}: ${clean(e.message)}`) }
  }
  return bad
}

// ---------------- what may be asked ----------------
async function answer(p, x) {
  if (p === '/status') { if (x.look) newest.at = 0; return status() }
  if (p === '/restart') { if (Date.now() - (st.restarted || 0) < 60_000) throw new Stop('දැන් restart කළා විතරයි. විනාඩියක් ඉන්න.'); st.restarted = Date.now(); return start('restart', 'Restart', restart) }
  if (p === '/backup') return start('backup', 'Backup', backup)
  if (!['/update', '/key', '/backup/set', '/check', '/move', '/node/add', '/node/remove'].includes(p)) return null
  needPin(x.pin)
  if (p === '/update') return start('update', 'Update', update)
  if (p === '/key' && x.name === 'github') return setGithub(x.value)
  if (p === '/key') { if (!Object.hasOwn(KEYS, x.name)) return null; const v = keyValue(x.name, x.value); return start('key', 'Keys', () => setKey(x.name, v)) }
  if (p === '/backup/set') { if (working) throw new Stop('දැන් වෙන වැඩක් වෙනවා. ඒක ඉවර වුණාම ආයෙත් ඔබන්න.'); return setBackup(x) }
  const ip = String(x.ip || '').trim()
  if (p === '/node/add') return start('node', 'Extra server', () => nodeAdd(ip, String(x.password || ''), String(x.name || '').replace(/[^\p{L}\p{M}\p{N} ._-]/gu, '').trim().slice(0, 30) || `Server ${(conf.nodes || []).length + 2}`))
  if (p === '/node/remove') { const nd = nid(x.id); if (!nd) throw new Stop('ඒ server එක නෑ.'); return start('node', 'Extra server', () => nodeRemove(nd)) }
  if ((conf.nodes || []).length) throw new Stop('මුලින් extra servers අයින් කරන්න. ඊට පස්සේ main එක මාරු කරන්න පුළුවන්.')
  if (p === '/check') return start('check', 'Check', () => check(ip, String(x.password || '')))
  if (!checked || checked.ip !== ip || Date.now() - checked.at > 3600_000) throw new Stop('මුලින් Check ඔබන්න.')
  return start('move', 'Move server', () => move(ip))
}
function serve() {
  fs.mkdirSync(path.dirname(SOCK), { recursive: true }); fs.rmSync(SOCK, { force: true })
  const s = http.createServer((req, res) => {
    let t = '', big = false
    req.on('data', (d) => { t += d; if (t.length > 400_000) { big = true; req.destroy() } })
    req.on('end', async () => {
      if (big) return
      let c = 200, o
      try { const x = JSON.parse(t || '{}'); o = await answer(req.url, x && typeof x === 'object' ? x : {}); if (!o) { c = 404; o = { error: 'not_found' } } } catch (e) { c = 409; o = { error: 'ops', message: e.si || 'වැඩේ හරිගියේ නෑ.', detail: clean(e.detail || (e.si ? '' : e.message)) } }
      res.writeHead(c, { 'content-type': 'application/json' }); res.end(JSON.stringify(o))
    })
  })
  s.listen(SOCK, async () => { await run('chown', ['root:msbot', path.dirname(SOCK), SOCK]); fs.chmodSync(path.dirname(SOCK), 0o750); fs.chmodSync(SOCK, 0o660); console.log('[ops] ready') })
  setInterval(daily, 5 * 60_000)
}
/** This program was stopped in the middle of something. */
async function recover() {
  if (st.job && !st.job.done) { st.job = { ...st.job, done: true, ok: false, pct: 100, end: Date.now(), step: 'වැඩේ මැද්දේ server එක නැවතුණා. ආයෙත් බලන්න.' }; saveState() }
  if (st.away && !fs.existsSync(MOVED)) {
    working = true
    const ip = st.away
    // it is only certain that the other one is off when it says so, or when its own timer has run out
    if (st.guard) await comeBack(ip); else { st.away = ''; saveState(); await on() }
    await letGo(ip); working = false
  } else if (!fs.existsSync(APP) && fs.existsSync(APP + '.prev')) { await asBot(`mv ${APP}.prev ${APP}`); await run('systemctl', ['start', 'ms-bot'], { quiet: true }) }
}
const stdin = async () => { let t = ''; for await (const d of process.stdin) t += d; return t }
if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  const what = process.argv[2] || ''
  try {
    if (what === 'pin') { setPin((await stdin()).trim()); console.log('PIN saved.') }
    else if (what === 'commit') { st.commit = /^[0-9a-f]{40}$/.test(process.argv[3] || '') ? process.argv[3] : ''; saveState() }
    else if (what === 'restore') { const [endpoint, bucket, key, secret, password] = (await stdin()).split('\n'); await restore({ endpoint, bucket, key, secret, password }) }
    else { serve(); await recover() }
  } catch (e) { console.error('!! ' + (e.si || clean(e.message)) + (e.detail ? '\n' + clean(e.detail) : '')); process.exit(1) }
}
