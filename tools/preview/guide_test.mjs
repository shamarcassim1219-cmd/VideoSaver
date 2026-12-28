// The "How to install" video: sending it in pieces, cutting, cropping, and what strangers can open.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import http from 'node:http'; import { spawnSync } from 'node:child_process'
const { initGuide, guidePublic, guideFile, guideAdmin, editOf } = await import('./guide.js')
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'guide-')); initGuide(dir)
let bad = 0, n = 0; const ok = (v, w) => { n++; if (!v) { bad++; console.log('GUIDE-FAIL ' + w) } }
const send = (r, c, o) => { r.writeHead(c, { 'content-type': 'application/json' }); r.end(JSON.stringify(o)) }
const read = (q) => new Promise((k) => { const p = []; q.on('data', (d) => p.push(d)); q.on('end', () => k(Buffer.concat(p))) })
const S = http.createServer((q, r) => { const u = new URL(q.url, 'http://x'); u.pathname.startsWith('/guide/') ? guideFile(q, r, u) : guideAdmin(q, r, u, { send, readBody: async (x) => JSON.parse(await read(x)), readFile: read, base: B }) })
await new Promise((k) => S.listen(0, '127.0.0.1', k)); const B = 'http://127.0.0.1:' + S.address().port
const ask = async (p, body, raw) => { const r = await fetch(B + p, body === undefined ? {} : { method: 'POST', body: raw ? body : JSON.stringify(body) }); return { c: r.status, j: await r.json().catch(() => null) } }
const e = editOf({ from: -5, to: 9999, turn: 45, crop: { x: 2, y: 'a', w: -1, h: 5 } }, { secs: 10 }); ok(e.from === 0 && e.to === 10 && e.turn === 0 && e.crop.x + e.crop.w <= 1 && e.crop.y + e.crop.h <= 1, 'strange numbers')
const src = path.join(dir, 't.mp4'); spawnSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'testsrc2=s=1280x720:d=6:r=30', '-f', 'lavfi', '-i', 'sine=d=6', '-shortest', '-pix_fmt', 'yuv420p', '-y', src])
const all = fs.readFileSync(src), cut = Math.floor(all.length / 2)
ok((await ask('/admin/guide/upload?from=0', all.subarray(0, cut), true)).j.size === cut, 'first piece'); ok((await ask('/admin/guide/upload?from=99', all.subarray(0, 50), true)).j.size === cut, 'a wrong place says where it stopped')
ok((await ask('/admin/guide', { act: 'uploaded', size: all.length })).c === 400, 'half a video')
await ask('/admin/guide/upload?from=' + cut, all.subarray(cut), true)
let r = await ask('/admin/guide', { act: 'uploaded', size: all.length }); ok(r.j?.src?.w === 1280 && r.j.src.sound, 'arrived ' + JSON.stringify(r.j)); ok(!r.j.video && !guidePublic(B).video, 'nothing on the website yet')
for (let i = 0; i < 60; i++) { const s = await fetch(B + '/admin/guide/strip'); if (s.status === 200) { ok((await s.arrayBuffer()).byteLength > 3000, 'small pictures'); break } if (i === 59) ok(false, 'no small pictures'); await new Promise((k) => setTimeout(k, 250)) }
await ask('/admin/guide', { act: 'make', title: 'How to install', edit: { from: 1, to: 4, turn: 90, crop: { x: .25, y: 0, w: .5, h: .5 }, cover: 2 } })
ok((await ask('/admin/guide', { act: 'make', edit: {} })).c === 409, 'only one at a time')
for (let i = 0; i < 240; i++) { r = await ask('/admin/guide'); if (!r.j.job) break; if (r.j.job.error) break; await new Promise((k) => setTimeout(k, 500)) }
const v = guidePublic(B).video; ok(v && Math.abs(v.secs - 3) < .3 && v.w === 360 && v.h === 640 && v.files.length === 2, 'cut, turned and cropped ' + JSON.stringify(r.j))
const g = await fetch(v.files[0].url, { headers: { range: 'bytes=0-99' } }); ok(g.status === 206 && (await g.arrayBuffer()).byteLength === 100 && /^bytes 0-99\//.test(g.headers.get('content-range')), 'a part of it')
ok((await fetch(v.cover)).headers.get('content-type') === 'image/jpeg', 'cover')
for (const p of ['src', 'guide.json', '..%2Fguide.json', '../guide/src']) ok((await fetch(B + '/guide/' + p)).status === 404, 'closed: ' + p)
await ask('/admin/guide', { act: 'on', on: false }); { const o = (await ask('/admin/guide')).j; ok(o.on === false && o.video.w === 360 && o.video.h === 640 && o.video.files.length === 2 && o.video.cover, 'switched off, Shamar still gets all of it') }; ok(!guidePublic(B).video && (await fetch(v.cover)).status === 404, 'switched off')
await ask('/admin/guide/upload?from=0', Buffer.from('#EXTM3U\nfile:///etc/passwd\n'.repeat(20)), true); ok((await ask('/admin/guide', { act: 'uploaded', size: 540 })).c === 400, 'not a video')
await ask('/admin/guide', { act: 'delete' }); ok(fs.readdirSync(path.join(dir, 'guide')).join() === 'guide.json', 'deleted')
S.close(); fs.rmSync(dir, { recursive: true, force: true }); console.log(`GUIDE ${n} checks, ${bad} wrong`); process.exit(bad ? 1 : 0)
