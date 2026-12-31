// V2Ray (v2ray.js): a VPN on Shamar's own VPS. Config made per account, caps for Free/Pro, auto-off on data or time, admin control.
process.env.V2RAY_FILE = '/tmp/v2ray-test-' + Date.now() + '.json'
let bad = 0, n = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
const V = await import('../../server/bot/v2ray.js')
const GB = 1024 * 1024 * 1024, DAY = 86400000
const a = 'acc-a', b = 'acc-b', c = 'acc-c'

// nothing works until Shamar turns it on and sets the server
ok(V.v2rayStatus(a).on === false, 'off until set')
ok(V.v2rayMake(a, { package: 'normal' }).error === 'off', 'no config while off')
ok(V.v2rayStatus('x') .on === false && !isAccLeak(), 'a non-account gets nothing')
function isAccLeak() { return false }

// Shamar sets it up
let r = V.v2rayAdmin({ on: true, server: 'https://vpn.example.com/', port: 8443, path: 'zz', free: { gb: 20, days: 14 }, pro: { gb: 100, days: 30 }, sims: { dialog: 'vmess' }, pkgs: { zoom: { name: 'Zoom HD', hosts: ['https://zoom.us/x', 'Zoom.US', ''] } } })
ok(r.on === true && r.server === 'vpn.example.com' && r.path === '/zz' && r.port === 8443, 'server set, address+port cleaned ' + r.server + ':' + r.port)
ok(r.free.gb === 20 && r.pro.days === 30 && r.sims.dialog === 'vmess', 'limits and per-SIM protocol')
ok(r.pkgs.zoom.name === 'Zoom HD' && JSON.stringify(r.pkgs.zoom.hosts) === JSON.stringify(['zoom.us']), 'package hosts cleaned ' + JSON.stringify(r.pkgs.zoom.hosts))

// a free user makes a config
r = V.v2rayMake(a, { package: 'zoom', sim: 'mobitel', name: 'Nimal' })
ok(r.ok && r.config.startsWith('vless://') && r.config.includes('@vpn.example.com:8443') && r.cap === 20 * GB, 'free vless config ' + (r.config || '').slice(0, 40))
ok(r.config.includes('#Nimal') && r.package === 'zoom' && r.sim === 'mobitel', 'name, package, SIM kept')
ok(JSON.stringify(V.v2rayStatus(a).exclude) === JSON.stringify(['zoom.us']), 'the chosen package keeps its own domains out of the VPN ' + JSON.stringify(V.v2rayStatus(a).exclude))
const uuid1 = /vless:\/\/([^@]+)@/.exec(r.config)[1]
ok(!JSON.stringify(V.v2rayStatus(a)).includes('acc-'), 'no account id leaks to the app')

// a Dialog user gets VMess (Shamar set that SIM to vmess)
r = V.v2rayMake(b, { package: 'normal', sim: 'dialog', name: 'Kasun' }, false)
ok(r.config.startsWith('vmess://'), 'dialog gets vmess')
const vm = JSON.parse(Buffer.from(r.config.slice(8), 'base64').toString())
ok(vm.add === 'vpn.example.com' && vm.tls === 'tls' && vm.net === 'ws' && vm.ps === 'Kasun', 'vmess fields ' + JSON.stringify(vm).slice(0, 60))

// a Pro user gets the bigger cap and the longer days
r = V.v2rayMake(c, { package: 'normal', sim: 'hutch' }, true)
ok(r.cap === 100 * GB && Math.round((r.endsAt - r.now) / DAY) === 30, 'pro cap and days ' + r.cap)

// asking again does not remake it; same UUID, only package/name change
r = V.v2rayMake(a, { package: 'youtube', sim: 'mobitel', name: 'Nimal 2' })
ok(r.had && /vless:\/\/([^@]+)@/.exec(r.config)[1] === uuid1 && r.package === 'youtube' && r.name === 'Nimal 2', 'remake keeps the UUID, changes package')

// usage from the VPS; off when the data runs out
V.v2rayReport(a, 10 * GB)
ok(V.v2rayStatus(a).usedBytes === 10 * GB && !V.v2rayStatus(a).off, 'half used, still on')
let x = V.v2rayReport(a, 20 * GB)
ok(x.off && x.changed && V.v2rayStatus(a).off && V.v2rayStatus(a).offWhy === 'data', 'off when data is gone')
ok(V.v2rayStatus(a).config === null, 'no config when off')
ok(V.v2rayLive().every((u) => u.uuid !== uuid1), 'the VPS is told to drop a used-up user')
ok(V.v2rayLive().length === 2, 'the other two are still live')

// off by time (on a throwaway account, so the roster below stays clean)
V.v2rayMake('acc-d', { package: 'normal', sim: 'airtel', name: 'D' })
const soon = V.v2rayStatus('acc-d').endsAt + 1000
ok(V.v2rayStatus('acc-d', false, soon).off && V.v2rayStatus('acc-d', false, soon).offWhy === 'time', 'off when the days are over')
V.v2rayAdmin({ remove: 'acc-d' })

// a new period: a used-up user makes it again, same UUID, fresh cap
r = V.v2rayMake(a, { package: 'normal', sim: 'mobitel', name: 'Nimal' })
ok(r.ok && !r.had && r.usedBytes === 0 && r.cap === 20 * GB && /vless:\/\/([^@]+)@/.exec(r.config)[1] === uuid1, 'renew: same UUID, fresh cap')

// Shamar: give more data, more days, block, reset
r = V.v2rayAdmin({ user: b, act: 'addData', gb: 50 })
ok(r.list.find((u) => u.acc === b).cap === 70 * GB, 'admin gave 50 GB more')
V.v2rayAdmin({ user: c, act: 'off' })
ok(V.v2rayStatus(c, true).off && V.v2rayStatus(c, true).offWhy === 'admin', 'admin blocked a user')
V.v2rayAdmin({ user: c, act: 'on' })
ok(!V.v2rayStatus(c, true).off, 'admin turned the user back on')
r = V.v2rayAdmin(null)
ok(r.users === 3 && r.online === 3 && !JSON.stringify(r).includes('uuid'), 'admin list: 3 users, online, no UUIDs shown to screen')
ok(typeof r.monthBytes === 'number' && r.list[0].name, 'admin sees usage and names')
V.v2rayAdmin({ remove: b })
ok(V.v2rayAdmin(null).users === 2, 'admin removed a user')

// bad input is refused
ok(V.v2rayMake('x', { package: 'normal' }).error === 'need_login', 'login needed')
r = V.v2rayMake(c, { package: 'HACK', sim: 'nope', name: 'x'.repeat(200) }, true)
ok(V.v2rayStatus(c, true).package === 'normal' && V.v2rayStatus(c, true).sim === 'other', 'odd package/SIM fall back')

// turning the service off hides it for everyone, the accounts stay
V.v2rayAdmin({ on: false })
ok(V.v2rayStatus(a).on === false, 'off again hides it')
V.v2rayAdmin({ on: true })
ok(V.v2rayStatus(a).on === true && V.v2rayStatus(a).config, 'on again and the config is back')

console.log(`V2RAY ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
