// Push notifications from the command line (tools/vps.sh fcmkey / notify):
//   node push.js check                        is the key right? (nothing is sent)
//   node push.js notify <base64 title> <base64 text>     a notification to everyone with the app
import { fcmCheck, sendFcmTopic } from './fcm.js'
const [cmd, a, b] = process.argv.slice(2)
const text = (s) => Buffer.from(s || '', 'base64').toString('utf8').trim()
try {
  await fcmCheck()
  console.log('OK: Google accepts the push key')
  if (cmd === 'notify') {
    if (!text(b)) throw new Error('no text')
    if (!await sendFcmTopic('msbot', { type: 'notice', title: text(a).slice(0, 80) || 'Zanebot', body: text(b).slice(0, 500), at: Date.now() })) throw new Error('Firebase refused the message')
    console.log('OK: sent to everyone')
  }
  process.exit(0)
} catch (e) { console.log('FAILED: '  + (e?.name || 'Error')); process.exit(1) }
