// node wapushtest.mjs : checks wapush.js without WhatsApp
import assert from 'node:assert/strict'
import { createPush } from './wapush.js'
const phones = {}, chats = new Map(), wakes = [], quiet = new Set()
let t = 1_700_000_000_000
const G = '1@g.us', A = '9471@s.whatsapp.net'
const p = createPush({ phones: () => phones, save() {}, chats: () => chats.values(), name: (j) => (j === G ? 'Friends' : 'Nimal'), quiet: (j) => quiet.has(j), wake: (d, q) => wakes.push(d + (q ? ':q' : '')) }, { gap: 40, now: () => t })
const add = (jid, m) => { const c = chats.get(jid) || { jid, unread: 0, at: 0, msgs: [] }; c.msgs.push({ fromMe: false, kind: 'text', at: t, id: String(c.msgs.length), ...m }); c.unread++; c.at = t; chats.set(jid, c); p.message(jid, t) }
add(A, { text: 'nobody listens' }); assert.equal(wakes.length, 0)
const key = p.set('phone-one'); assert.match(key, /^[a-f0-9]{48}$/); assert.equal(p.set('phone-one'), key)
assert.ok(p.ok('phone-one', key)); assert.ok(!p.ok('phone-one', 'x')); assert.ok(!p.ok('phone-two', key)); assert.ok(!p.ok('__proto__', key))
add(A, { text: 'hi' }); add(A, { text: 'there' }); add(A, { kind: 'audio', text: '🎤 Voice', secs: 65 }); assert.deepEqual(wakes, ['phone-one'])
t += 50; await new Promise((r) => setTimeout(r, 70)); assert.equal(wakes.length, 2)
let i = p.items('phone-one'); assert.equal(i.length, 1); assert.equal(i[0].n, 4); assert.deepEqual(i[0].msgs.map((m) => m.text), ['nobody listens', 'hi', 'there', '🎤 Voice message (1:05)'])
p.set('phone-one', { txt: false }); i = p.items('phone-one'); assert.equal(i[0].msgs[0].text, '4 new messages')
p.set('phone-one', { grp: false }); t += 100; wakes.length = 0; add(G, { text: 'x', who: 'Kamal' }); assert.equal(wakes.length, 0); assert.equal(p.items('phone-one').length, 1)
p.set('phone-one'); i = p.items('phone-one'); assert.equal(i.find((c) => c.group).msgs[0].who, 'Kamal')
quiet.add(A); t += 100; add(A, { text: 'muted' }); assert.equal(wakes.length, 0); assert.equal(p.items('phone-one').length, 1); quiet.delete(A)
chats.get(A).unread = 0; p.read(A); assert.deepEqual(wakes, ['phone-one:q']); p.read(A); assert.equal(wakes.length, 1)
t += 100; wakes.length = 0; p.message(A, t - 3600_000); assert.equal(wakes.length, 0)
assert.ok(p.alert(A, 'Nimal', '🟢 Online now')); assert.ok(p.items('phone-one').some((x) => x.alert && x.title === 'Nimal'))
p.set('phone-one', { onl: false }); assert.ok(!p.alert(A, 'Nimal', 'x')); assert.ok(!p.items('phone-one').some((x) => x.alert))
for (let k = 0; k < 9; k++) { t++; p.set('many-phones-' + k) } assert.equal(Object.keys(phones).length, 6)
{
  // a message right after a quiet one goes out loud and at once; a phone that does not ask is woken again, one that asked is not
  const ph = {}, w = [], c = new Map(), q = createPush({ phones: () => ph, save() {}, chats: () => c.values(), name: (j) => j, quiet: () => false, wake: (d, quiet, again) => w.push(`${quiet ? 'q' : 'loud'}${again}`) }, { gap: 1000, again: [30, 60] })
  q.set('phone-abc', { token: 'a'.repeat(150) }); assert.equal(ph['phone-abc'].token.length, 150)
  q.message(A, Date.now()); q.asked('phone-abc'); q.read(A); q.message(G, Date.now()); assert.deepEqual(w, ['loud0', 'q0'])
  await new Promise((r) => setTimeout(r, 1150)); assert.deepEqual(w, ['loud0', 'q0', 'loud0', 'loud1', 'loud2']); q.stop()
}
{
  // the account on a phone is kept for the plan check, and the way of a message can be read back
  const ph = {}, c = new Map(), hush = new Set(), q = createPush({ phones: () => ph, save() {}, chats: () => c.values(), name: (j) => j, quiet: (j) => hush.has(j), why: () => 'muted', wake: async () => false }, { gap: 0, again: [] })
  q.set('phone-abc', { acc: 'acc-abcdef' }); assert.equal(q.acc('phone-abc'), 'acc-abcdef')
  q.set('phone-xyz', { acc: 'someone' }); assert.equal(q.acc('phone-xyz'), '')
  assert.deepEqual(q.state('phone-abc'), { msg: 0, left: null, woke: 0, sent: null, asked: 0 })
  q.message(A, Date.now()); await new Promise((r) => setTimeout(r, 5))
  let s = q.state('phone-abc'); assert.ok(s.msg && s.woke); assert.equal(s.sent, false)
  q.asked('phone-abc'); assert.ok(q.state('phone-abc').asked >= s.woke)
  hush.add(G); q.message(G, Date.now()); assert.equal(q.state('phone-abc').left.why, 'muted'); q.stop()
}
p.off('many-phones-8'); assert.ok(!p.ok('many-phones-8', key)); p.stop()
console.log('wapush ok')
