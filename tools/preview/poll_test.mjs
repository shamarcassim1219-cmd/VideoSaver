// The question "what should come next" (plans.js): one vote each, no numbers for the app, all of them for Shamar.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'poll-')); process.env.SESSIONS_DIR = path.join(dir, 's'); process.env.PLANS_FILE = path.join(dir, 'plans.json')
let bad = 0, n = 0
const ok = (v, w) => { n++; if (!v) { bad++; console.log('FAIL', w) } }
const P = await import('./plans.js')
const a = P.accId('a@x.test'), b = P.accId('b@x.test'), c = P.accId('c@x.test'), d = P.accId('d@x.test')
ok(P.pollStatus('').poll === null, 'nobody logged in: nothing')
const p = P.pollStatus(a, 'ph1', 'a@x.test').poll
ok(p && p.options.length === 3 && p.options[0].text === 'V2Ray' && p.options[0].icon === 'vpn' && p.other, 'the first one is there ' + JSON.stringify(p))
ok(!JSON.stringify(P.pollStatus(a)).includes('votes'), 'no numbers for the app')
ok(P.pollVote(p.id, 'o0', '', '').error === 'need_login', 'login needed')
ok(P.pollVote(p.id, 'o9', '', a).error === 'bad_vote', 'an answer that is not there')
ok(P.pollVote(p.id, 'other', '  ', a).error === 'bad_text', 'an empty idea')
ok(P.pollVote('nope', 'o0', '', a).error === 'poll_over', 'a poll that is not there')
ok(P.pollVote(p.id, 'o0', 'x', a, 'ph1', 'a@x.test').ok, 'a vote')
ok(P.pollStatus(a).poll === null && P.pollStatus(b, 'ph1').poll === null, 'not asked again, nor another account on that phone')
ok(P.pollVote(p.id, 'o1', '', a).had && P.pollVote(p.id, 'o1', '', b, 'ph1').had, 'never two votes')
ok(P.pollVote(p.id, 'other', '  Bigger\n text  ', b, 'ph2').ok, 'an own idea')
P.addDays ? P.claimNumber('94711234567', c) : 0; P.addDays('94711234567', 30)
ok(P.pollVote(p.id, 'o0', '', c, 'ph3').ok, 'a Pro vote')
let r = P.pollAdmin(null).polls[0]
ok(r.votes === 3 && r.pro === 1 && r.live, 'counted ' + JSON.stringify(r))
ok(r.options[0].text === 'V2Ray' && r.options[0].n === 2 && r.options.reduce((x, o) => x + o.n, 0) === 3, 'the winner is first')
ok(r.ideas.length === 1 && r.ideas[0].text === 'Bigger text' && !JSON.stringify(r).includes(a), 'ideas, without accounts')
ok(P.pollAdmin({ q: '', options: ['a', 'b'], days: 3 }).error && P.pollAdmin({ q: 'x', options: ['a', 'a'], days: 3 }).error && P.pollAdmin({ q: 'x', options: ['a', 'b'], days: 0 }).error && P.pollAdmin({ q: 'x', options: 'ab', days: 2 }).error, 'bad ones are refused')
r = P.pollAdmin({ q: 'Next?', options: ['Music', ' Games ', ''], days: 2, other: false })
ok(r.polls.length === 2 && r.polls[0].live && !r.polls[1].live && r.polls[1].votes === 3, 'a new one stops the old one, its numbers stay')
const q = P.pollStatus(a, 'ph1', 'a@x.test').poll
ok(q?.id.split('~')[0] === r.polls[0].id && q.options.length === 2 && q.other === false, 'asked anew')
ok(P.pollVote(p.id, 'o0', '', d).error === 'poll_over', 'the old one takes no vote')
ok(P.pollVote(q.id, 'other', 'hey', d).error === 'bad_vote', 'no own idea there')
ok(P.pollStatus(a, '', '', Date.now() + 3 * 86400_000).poll === null, 'over by itself')
{ const T = Date.now(), H = 3600_000, i1 = P.pollStatus(d, '', '', T).poll.id, i2 = P.pollStatus(d, '', '', T + 3 * H).poll.id
  ok(i1 !== i2 && P.pollStatus(d, '', '', T).poll.id === i1, 'asked again three hours later, not at once')
  ok(P.pollVote(i1, P.pollStatus(d).poll.options[0].k, '', d).ok && P.pollStatus(d, '', '', T + 9 * H).poll === null, 'answered with the older name: never asked again') }
P.pollAdmin({ stop: q.id.split('~')[0] }); ok(P.pollStatus(a).poll === null, 'stopped')
P.pollAdmin({ remove: p.id.split('~')[0] }); P.pollAdmin({ remove: q.id.split('~')[0] }); ok(P.pollAdmin(null).polls.length === 0 && P.pollStatus(a).poll === null, 'all deleted: it does not come back')
console.log(`POLL ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`)
process.exit(bad ? 1 : 0)
