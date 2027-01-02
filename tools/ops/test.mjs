// Tries the caretaker on real machines (GitHub's own, thrown away afterwards): this one is the old VPS, two containers are new ones.
import http from 'node:http'; import fs from 'node:fs'; import { execFileSync, spawnSync } from 'node:child_process'
const sh = (c, ok = true) => { const r = spawnSync('bash', ['-c', c], { encoding: 'utf8', maxBuffer: 1e8 }); if (ok && r.status) throw new Error(c.slice(0, 100) + '\n' + r.stdout.slice(-1500) + r.stderr.slice(-1500)); return (r.stdout + (ok ? '' : r.stderr)).trim() }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
let bad = 0, n = 0; const ok = (c, w) => { n++; if (!c) bad++; console.log((c ? 'ok   ' : 'FAIL ') + w) }
const KEY = /ADMIN_KEY=(.*)/.exec(fs.readFileSync('/etc/ms-bot.env', 'utf8'))[1], PIN = '482915', PW = 'Test-Pass.123'
const api = async (p, body, base = 'http://127.0.0.1:3000') => { try { const r = await fetch(base + '/admin/ops' + p, { method: body ? 'POST' : 'GET', headers: { 'x-admin-key': KEY, 'content-type': 'application/json' }, body: body && JSON.stringify(body), signal: AbortSignal.timeout(70_000) }); return { c: r.status, j: await r.json() } } catch (e) { return { c: 0, j: {} } } }
const wait = async (min = 40, base) => { await sleep(2500); for (const end = Date.now() + min * 60_000; Date.now() < end; await sleep(4000)) { const s = (await api('', null, base)).j; if (s.job?.done && !s.busy) return s.job } return { step: 'never ended' } }
// R2 wants parts of one size: what goes to the storage passes here first, and a wrong size is refused like there
const sizes = {}
http.createServer((q, r) => { const c = []; q.on('data', (d) => c.push(d)); q.on('end', () => {
  const body = Buffer.concat(c), u = new URL(q.url, 'http://x'), id = u.searchParams.get('uploadId'), refuse = () => { r.writeHead(400); r.end('<Error><Code>InvalidPart</Code><Message>All non-trailing parts must have the same length.</Message></Error>') }
  if (q.method === 'PUT' && id) (sizes[id] ||= []).push(body.length)
  if (q.method === 'POST' && id && sizes[id].slice(0, -1).some((x) => x !== sizes[id][0])) return refuse()
  const to = http.request({ host: '127.0.0.1', port: 9100, path: q.url, method: q.method, headers: q.headers }, (x) => { r.writeHead(x.statusCode, x.headers); x.pipe(r) }); to.on('error', () => { r.writeHead(502); r.end() }); to.end(body) }) }).listen(9101, '0.0.0.0')
// ---- a pretend GitHub: three commits
const REPO = process.cwd(), T = '/tmp/gh'; fs.mkdirSync(T, { recursive: true })
const make = (sha, change) => { sh(`rm -rf ${T}/r && mkdir -p ${T}/r && cp -r ${REPO}/server ${T}/r/server && rm -rf ${T}/r/server/bot/node_modules && ${change} && tar -czf ${T}/${sha}.tgz -C ${T} r`) }
const S1 = '1'.repeat(40), S2 = '2'.repeat(40), S3 = '3'.repeat(40); let head = S1
make(S1, `echo '// new one' >> ${T}/r/server/bot/config.js`); make(S2, `sed -i '1i process.exit(3)' ${T}/r/server/bot/config.js`); make(S3, `echo ' ' >> ${T}/r/server/bot/package.json && echo '// again' >> ${T}/r/server/vps/ops.js`)
const S4 = '4'.repeat(40), GK = 'github_pat_' + 'k'.repeat(40); let gone = false
make(S4, `echo '// closed one' >> ${T}/r/server/bot/config.js`)
http.createServer((q, r) => { if (q.url.includes('/zonara-server/')) { if (gone || q.headers.authorization !== 'Bearer ' + GK) { r.writeHead(401); return r.end('{}') } if (q.url.includes('/commits/')) return r.end(JSON.stringify({ sha: S4, commit: { message: 'closed' } })); return r.end(fs.readFileSync(`${T}/${S4}.tgz`)) }
  if (q.url.includes('/commits/')) { r.end(JSON.stringify({ sha: head, commit: { message: 'Test ' + head[0] } })) } else { const f = `${T}/${q.url.split('/').pop()}.tgz`; fs.existsSync(f) ? r.end(fs.readFileSync(f)) : (r.statusCode = 404, r.end()) } }).listen(9000, '0.0.0.0')
try {
  let s = (await api('')).j; ok(s.ready && s.pin && s.bot && s.tunnel && s.update?.ready, 'status ' + JSON.stringify(s).slice(0, 400))
  ok((await fetch('http://127.0.0.1:3000/admin/ops')).status === 401, 'needs the admin key')
  ok((await api('/update', {})).c === 409 && (await api('/update', { pin: '111111' })).j.message.includes('PIN'), 'needs the PIN')
  ok((await api('/exec', { pin: PIN })).c === 404, 'nothing else can be asked')
  // update
  const ino = sh('stat -c %i /opt/ms-bot/app/server.js')
  ok((await api('/update', { pin: PIN })).c === 200, 'update starts'); ok((await api('/restart', {})).c === 409, 'one thing at a time')
  let j = await wait(); ok(j.ok && sh('tail -1 /opt/ms-bot/app/config.js') === '// new one' && !sh('tail -1 /opt/ms-bot/app.prev/config.js').includes('new one') && sh('stat -c %i /opt/ms-bot/app.prev/server.js') === ino, 'update: ' + j.step + ' ' + (j.detail || ''))
  head = S2; await api('?look=1'); await api('/update', { pin: PIN }); j = await wait(); ok(!j.ok && j.step.includes('පරණ එක') && sh('tail -1 /opt/ms-bot/app/config.js') === '// new one' && (await api('')).j.bot, 'broken update goes back: ' + j.step + ' | ' + (j.detail || '').slice(-200))
  head = S3; await api('?look=1'); await api('/update', { pin: PIN }); j = await wait(); await sleep(6000); ok(j.ok && sh('tail -1 /opt/ms-ops/ops.js') === '// again' && fs.existsSync('/opt/ms-bot/app/node_modules/pino') && (await api('')).j.ready, 'update with packages and a new caretaker: ' + j.step + ' ' + (j.detail || '').slice(-600))
  await api('/restart', {}); j = await wait(); ok(j.ok, 'restart: ' + j.step)
  // keys
  ok((await api('/key', { pin: PIN, name: 'resend', value: 'nope' })).c === 409 && (await api('/key', { pin: PIN, name: 'ADMIN_KEY', value: 'x'.repeat(30) })).c === 404 && (await api('/key', { pin: PIN, name: 'resend', value: 're_aaaaaaaaaaaaaaaaaaaa\nADMIN_KEY=x' })).c === 409, 'bad keys are refused')
  await api('/key', { pin: PIN, name: 'resend', value: 're_SECRETSECRETSECRET123' }); j = await wait(); s = (await api('')).j; ok(j.ok && s.keys.resend && !JSON.stringify(s).includes('SECRETSECRET') && fs.readFileSync('/etc/ms-bot.env', 'utf8').includes('re_SECRETSECRETSECRET123') && (fs.statSync('/etc/ms-bot.env').mode & 0o777) === 0o600, 'key saved, never shown')
  // the code from the closed repo, with a key that can read it
  ok((await api('/key', { pin: PIN, name: 'github', value: 'hello' })).c === 409 && (await api('/key', { pin: PIN, name: 'github', value: 'github_pat_' + 'w'.repeat(40) })).c === 409 && !(await api('')).j.closed, 'a wrong GitHub key changes nothing')
  ok((await api('/key', { pin: PIN, name: 'github', value: GK })).c === 200 && (s = (await api('?look=1')).j).closed && s.keys.github && !JSON.stringify(s).includes(GK) && !fs.readFileSync('/etc/ms-bot.env', 'utf8').includes(GK), 'the GitHub key is taken, and the bot does not see it')
  await api('/update', { pin: PIN }); j = await wait(); ok(j.ok && sh('tail -1 /opt/ms-bot/app/config.js') === '// closed one', 'update from the closed repo: ' + j.step)
  await sleep(7000)   // the caretaker itself was renewed
  gone = true; await api('/update', { pin: PIN }); j = await wait(); ok(!j.ok && j.step.includes('GitHub') && (await api('')).j.bot, 'an old GitHub key is told, the bots go on: ' + j.step); gone = false
  // backup
  const R2 = { endpoint: 'http://127.0.0.1:9101', bucket: 'zanebot-backup', key: 'minioadminkey', secret: 'minioadminsecret1234567890' }, BP = 'backup pass 1'
  sh('install -d -o msbot -g msbot /opt/ms-bot/data/sessions/94711111111/mcache && echo hello > /opt/ms-bot/data/marker.json && head -c 60000000 /dev/urandom > /opt/ms-bot/data/big.bin && echo no > /opt/ms-bot/data/sessions/94711111111/mcache/x && chown -R msbot:msbot /opt/ms-bot/data')
  let r = await api('/backup/set', { pin: PIN, ...R2, secret: 'wrongwrongwrongwrongwrong', password: BP }); ok(r.c === 409, 'wrong R2 key: ' + r.j.message)
  r = await api('/backup/set', { pin: PIN, ...R2, password: BP }); ok(r.c === 200, 'backup set ' + JSON.stringify(r.j)); j = await wait(); s = (await api('')).j; ok(j.ok && s.backup.on && s.backup.size > 59e6 && s.backup.list.length === 1, 'backup: ' + j.step + ' ' + (j.detail || ''))
  for (let i = 0; i < 8; i++) { await api('/backup', {}); j = await wait() } s = (await api('')).j; ok(s.backup.list.length === 7, 'seven are kept: ' + s.backup.list.length)
  // an extra server that only runs bots
  const C = sh("docker inspect -f '{{.NetworkSettings.IPAddress}}' newc"), inC = (c, o) => sh(`docker exec newc bash -c '${c}'`, o), nodes = async () => (await (await fetch('http://127.0.0.1:3000/admin/nodes', { headers: { 'x-admin-key': KEY } })).json()).nodes
  await api('/node/add', { pin: PIN, ip: C, password: 'wrong', name: 'Big' }); j = await wait(); ok(!j.ok && j.step.includes('Password') && !fs.readdirSync('/var/lib/ms-ops/nodes').length, 'extra server, wrong password: ' + j.step)
  await api('/node/add', { pin: PIN, ip: C, password: PW, name: 'Big' }); j = await wait(); ok(j.ok, 'extra server added: ' + j.step + ' ' + (j.detail || ''))
  let N = await nodes(); ok(N.length === 1 && N[0].up && N[0].ram && N[0].name === 'Big', 'it answers: ' + JSON.stringify(N))
  ok(!fs.readFileSync('/var/lib/ms-ops/state.json', 'utf8').includes(PW), 'its password is kept nowhere'); { const e = inC('cat /etc/ms-bot.env'); ok(!/ADMIN_KEY|APK_SIG/.test(e) && /DATA_KEY=/.test(e) && /YTDLP_PATH=/.test(e), 'only what the bots need: ' + e.replace(/=.*/g, '').split('\n').join(' ')) }
  ok(inC('ss -ltnH | grep 8790') .includes('127.0.0.1:8790') && !inC('systemctl is-active ms-bot', false).startsWith('active'), 'open only on itself')
  ok((await api('/node/add', { pin: PIN, ip: C, password: PW })).c === 200 && !(j = await wait()).ok, 'not twice: ' + j.step); ok((await api('/check', { pin: PIN, ip: C, password: PW })).c === 409, 'no move while it is there')
  inC('systemctl stop ms-node'); await sleep(20000); ok(!(await nodes())[0].up, 'stopped: seen'); inC('systemctl start ms-node'); await sleep(15000); ok((await nodes())[0].up, 'started: seen')
  sh('systemctl restart ms-bot'); await sleep(20000); ok((await nodes())[0].up, 'after a restart here'); sh('docker restart newc'); await sleep(40000); N = await nodes(); ok(N[0].up, 'after a restart there: ' + JSON.stringify(N) + sh('systemctl status "ms-link-*" --no-pager -n 5', false).slice(-600))
  head = '4'.repeat(40); make(head, `echo '// four' >> ${T}/r/server/bot/config.js`); await api('/update', { pin: PIN }); j = await wait(); ok(j.ok && inC('tail -1 /opt/ms-bot/app/config.js') === '// four' && inC('systemctl is-active ms-node') === 'active', 'update reaches it: ' + j.step)
  await sleep(8000); await api('/node/remove', { pin: PIN, id: (await nodes())[0].id }); j = await wait(); ok(j.ok && (await nodes()).length === 0 && !inC('ls /opt/ms-bot/data /etc/ms-bot.env', false).includes('sessions') && !inC('cat /root/.ssh/authorized_keys', false).includes('zanora') && !sh('ls /etc/systemd/system').includes('ms-link'), 'taken out: ' + j.step + ' ' + (j.detail || ''))
  // move
  const A = sh("docker inspect -f '{{.NetworkSettings.IPAddress}}' newa"), B = sh("docker inspect -f '{{.NetworkSettings.IPAddress}}' newb"), inA = (c, o) => sh(`docker exec newa bash -c '${c}'`, o)
  await api('/check', { pin: PIN, ip: A, password: 'wrong' }); j = await wait(); ok(!j.ok && j.step.includes('Password'), 'wrong password: ' + j.step)
  ok((await api('/move', { pin: PIN, ip: A })).c === 409, 'no move without a check')
  await api('/check', { pin: PIN, ip: A, password: PW }); j = await wait(); ok(j.ok && j.facts?.ram > 0, 'check: ' + j.step + ' ' + (j.detail || '') + JSON.stringify(j.facts || {}))
  ok(!fs.readFileSync('/var/lib/ms-ops/state.json', 'utf8').includes(PW) && !sh('journalctl -u ms-ops -u ms-bot --no-pager', false).includes(PW), 'the password is kept nowhere')
  inA('mkdir -p /etc/systemd/system/ms-bot.service.d && printf "[Service]\\nExecStart=\\nExecStart=/bin/false\\n" > /etc/systemd/system/ms-bot.service.d/x.conf')
  await api('/move', { pin: PIN, ip: A }); j = await wait(70); ok(!j.ok && j.step.includes('පරණ එක ආයෙත් on') && (await api('')).j.bot && (await api('')).j.tunnel && inA('systemctl is-active ms-bot cloudflared', false).split('\n').every((x) => x !== 'active') && !inA('cat /root/.ssh/authorized_keys', false).includes('zanebot-move'), 'a move that fails comes back: ' + j.step + ' | ' + (j.detail || '').slice(-700))
  inA('rm -rf /etc/systemd/system/ms-bot.service.d; systemctl daemon-reload')
  await api('/check', { pin: PIN, ip: A, password: PW }); j = await wait(); ok(j.ok, 'check again: ' + j.step)
  const env0 = sh('cat /etc/ms-bot.env'), sum = (x) => x('cd /opt/ms-bot/data && cat marker.json && sha256sum big.bin && ls sessions')
  const d0 = sum(sh); await api('/move', { pin: PIN, ip: A })
  let at = 0; for (let i = 0; i < 900 && !at; i++) { await sleep(4000); if (fs.existsSync('/etc/ms-ops.moved')) at = 1; else if (/"done":true/.test(fs.readFileSync('/var/lib/ms-ops/state.json', 'utf8')) && i > 5) break }
  await sleep(8000)
  ok(at && sh('systemctl is-active ms-bot cloudflared', false).split('\n').every((x) => x !== 'active') && sh('systemctl is-enabled ms-bot cloudflared', false).split('\n').every((x) => x !== 'enabled'), 'moved, the old one is off: ' + sh('cat /var/lib/ms-ops/state.json').slice(0, 900))
  ok(inA('systemctl is-active ms-bot cloudflared ms-ops', false) === 'active\nactive\nactive' && inA('systemctl is-enabled ms-bot cloudflared ms-ops', false) === 'enabled\nenabled\nenabled', 'the new one is on')
  ok(sum(inA) === d0 && inA('cat /etc/ms-bot.env') === env0 && inA('systemctl list-timers --all', false).includes('ms-move-guard') === false && !inA('cat /root/.ssh/authorized_keys', false).includes('zanebot-move'), 'everything came along')
  sh(`docker exec newa bash -c 'curl -s -H "x-admin-key: ${KEY}" http://127.0.0.1:3000/admin/ops' > /tmp/s.json`); s = JSON.parse(fs.readFileSync('/tmp/s.json', 'utf8')); ok(s.ready && s.pin && s.job?.kind === 'move' && s.job.ok && s.backup.on, 'the Server page works there: ' + JSON.stringify(s.job))
  // the old one died: a new one from the backup
  const inB = (c, o) => sh(`docker exec newb bash -c '${c}'`, o)
  sh('docker exec newb mkdir -p /opt/ms-bot/app /root/v && docker cp ' + REPO + '/server/bot/. newb:/opt/ms-bot/app/ && docker cp ' + REPO + '/server/vps/. newb:/root/')
  inB('rm -rf /opt/ms-bot/app/node_modules; bash /root/setup.sh > /root/s.log 2>&1 || { tail -20 /root/s.log; exit 1; }'); inB('bash /root/ops-install.sh')
  const gw = sh("docker inspect -f '{{.NetworkSettings.Gateway}}' newb"), give = (pw) => spawnSync('docker', ['exec', '-i', '-e', 'OPS_TEST=1', 'newb', 'node', '/opt/ms-ops/ops.js', 'restore'], { input: [`http://${gw}:9100`, R2.bucket, R2.key, R2.secret, pw].join('\n'), encoding: 'utf8' })
  const w = give('not the password'); ok(w.status === 1 && !inB('ls /opt/ms-bot/data', false).includes('marker'), 'wrong backup password changes nothing: ' + w.stderr.trim())
  const g = give(BP); ok(g.status === 0 && sum(inB).startsWith(d0.split('\nsess')[0].split('\n').slice(0, 2).join('\n')) && inB('cat /etc/ms-bot.env') === env0 && inB('systemctl is-active ms-bot') === 'active' && !inB('ls /opt/ms-bot/data/sessions/94711111111', false).includes('mcache'), 'restore: ' + g.stdout.trim().slice(-300) + g.stderr.slice(-600))
  // PIN guesses
  const inOld = (b) => new Promise((r) => { const q = http.request({ socketPath: '/run/ms-ops/ops.sock', path: '/update', method: 'POST' }, (x) => { let t = ''; x.on('data', (d) => { t += d }); x.on('end', () => r(t)) }); q.end(JSON.stringify(b)) })
  for (let i = 0; i < 5; i++) await inOld({ pin: '00000' + i }); ok((await inOld({ pin: PIN })).includes('විනාඩි'), 'five wrong PINs lock it')
} catch (e) { bad++; console.log('CRASH ' + e.stack) }
console.log(`OPS ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
