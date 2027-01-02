// node statusaudtest.mjs : who gets a status
import assert from 'node:assert/strict'
import { audienceOf, privacyOf } from './statusaud.js'
const a = '9471@s.whatsapp.net', b = '9472@s.whatsapp.net', c = '55@lid'
const m = new Map([[a, { name: 'A', lid: '11@lid' }], [b, { name: 'B' }], [c, { name: 'C' }], ['9473@s.whatsapp.net', { notify: 'only wrote' }], ['9474@s.whatsapp.net', { name: 'gone', removed: true }], ['1@g.us', { name: 'group' }]])
assert.deepEqual(audienceOf(m, null), [a, b, c])
assert.deepEqual(audienceOf(m, privacyOf({ mode: 2, userJid: [a] })), [a, b, c])
assert.deepEqual(audienceOf(m, privacyOf({ mode: 1, userJid: [b] })), [a, c])
assert.deepEqual(audienceOf(m, privacyOf({ mode: 1, userJid: ['11@lid'] })), [b, c])   // hidden by the other id
assert.deepEqual(audienceOf(m, privacyOf({ mode: 0, userJid: [b] })), [b])
assert.deepEqual(audienceOf(m, privacyOf({ mode: 4, customLists: [{ isSelected: true, userJid: [a] }, { userJid: [b] }] })), [a])
assert.deepEqual(audienceOf(m, privacyOf({ mode: 0, userJid: [] })), [])
console.log('statusaud ok')
