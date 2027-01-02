// Game Mode managed in Shamar (gamemode.js): what is free, Pro or off, and that it is kept.
import fs from 'node:fs'
const dir = fs.mkdtempSync('/tmp/game-')
const G = await import('../../server/bot/gamemode.js')
let n = 0, bad = 0
const ok = (c, t) => { n++; if (!c) { bad++; console.log('BAD ' + t) } }
G.initGame(dir)
ok(G.gameState().on && G.gameState().tools.data === 'pro' && G.gameState().tools.macro === 'free' && G.gameState().tools.net === 'free', 'what a new server has')
ok(G.gameAdmin(null).tools.every((t) => t.key && t.title && t.how), 'the admin sees every tool')
ok(G.gameAdmin({ tools: { macro: 'off', data: 'free' } }).ok && G.gameState().tools.macro === 'off' && G.gameState().tools.data === 'free', 'changed')
ok(G.gameAdmin({ tools: { macro: 'no' } }).error === 'bad' && G.gameState().tools.macro === 'off', 'a wrong word changes nothing')
ok(G.gameAdmin({ tools: { hack: 'free' } }).error === 'bad' && !('hack' in G.gameState().tools), 'a tool nobody knows is refused')
ok(G.gameAdmin({ tools: { constructor: 'free' } }).error === 'bad', 'no names of the language itself')
ok(G.gameAdmin({ on: false }).on === false && G.gameState().tools.macro === 'off', 'off for everybody, the rest stays')
G.initGame(dir); ok(G.gameState().on === false && G.gameState().tools.macro === 'off', 'kept after a restart')
fs.writeFileSync(dir + '/gamemode.json', '{broken'); G.initGame(dir); ok(G.gameState(), 'a broken file does not stop the server')
console.log(`GAME RULES ${bad ? 'FAILED' : 'PASSED'}: ${n} checks, ${bad} bad`); process.exit(bad ? 1 : 0)
