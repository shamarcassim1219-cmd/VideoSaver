// The "How to install" video: sending it in pieces, cutting, cropping, and what strangers can open.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import http from 'node:http'; import { spawnSync } from 'node:child_process'
const { initGuide, guidePublic, guideFile, guideAdmin, howtoList, howtoFile, howtoAdmin, editOf } = await import('./guide.js')
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'guide-')); initGuide(dir)
let bad = 0, n = 0; const ok = (v, w) => { n++; if (!v) { bad++; console.log('GUIDE-FAIL ' + w) } }
const send = (r, c, o) => { r.writeHead(c, { 'content-type': 'application/json' }); r.end(JSON.stringify(o)) }
const read = (q) => new Promise((k) => { const p = []; q.on('data', (d) => p.push(d)); q.on('end', () => k(Buffer.concat(p))) })
const S = http.createServer((q, r) => { const u = new URL(q.url, 'http://x'); u.pathname.startsWith('/guide/') ? guideFile(q, r, u) : u.pathname.startsWith('/howto/') ? howtoFile(q, r, u) : (u.pathname.startsWith('/admin/howto') ? howtoAdmin : guideAdmin)(q, r, u, { send, readBody: async (x) => JSON.parse(await read(x)), readFile: read, base: B }) })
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
// ---- Settings > How to use: a list of videos with title, text and thumbnail ----
const red = () => { const p = path.join(dir, 'red.png'); spawnSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'color=red:s=900x500', '-frames:v', '1', '-y', p]); return p }
const H = '/admin/howto', act = (o) => ask(H, o), upH = async () => { await ask(H + '/upload?from=0', all, true); return act({ act: 'uploaded', size: all.length }) }
const wait = async () => { let x; for (let i = 0; i < 240; i++) { x = (await ask(H)).j; if (!x.job || x.job.error) break; await new Promise((k) => setTimeout(k, 400)) } return x }
ok((await act({ act: 'make', title: 'x' })).c === 400, 'nothing chosen yet'); ok(howtoList(B).videos.length === 0, 'empty list')
ok((await upH()).j?.src?.w === 1280, 'arrived in the list'); ok((await act({ act: 'make', title: '  ' })).c === 400, 'a title is needed')
await act({ act: 'make', title: 'Link\u0000 WhatsApp', text: 'Line 1\r\n\n\n\nLine\u0007 2', edit: { from: 0, to: 2 } }); ok((await upH()).c === 409 || (await act({ act: 'make', title: 'b' })).c === 409, 'one at a time')
r = await wait(); const A = r.list[0]; ok(r.list.length === 1 && A.title === 'Link  WhatsApp' && A.text === 'Line 1\n\nLine  2' && A.on && Math.abs(A.secs - 2) < .3 && r.src === null, 'first video ' + JSON.stringify(r))
await upH(); await act({ act: 'make', title: 'Second', text: '', edit: { from: 1, to: 3, crop: { x: 0, y: 0, w: .5, h: 1 } }, image: fs.readFileSync(red()).toString('base64') })
await act({ act: 'on', id: A.id, on: false }); ok(howtoList(B).videos.length === 0 && (await fetch(A.files[0].url)).status === 404 && (await fetch(`${B}${H}/file?n=${A.cover.split('/').pop()}`)).status === 200, 'hidden: closed for strangers, Shamar sees it')
r = await wait(); const C = r.list[1]; ok(r.list.length === 2 && C.w < C.h && howtoList(B).videos.map((x) => x.title).join() === 'Second', 'switching while another is made harms nothing ' + JSON.stringify(r.job))
{ const o = path.join(dir, 'o.jpg'); fs.writeFileSync(o, Buffer.from(await (await fetch(C.cover)).arrayBuffer())); const d = String(spawnSync('ffprobe', ['-v', 'error', '-show_entries', 'stream=width,height', '-of', 'csv=p=0', o]).stdout).trim(); ok(d === '900,500', 'own thumbnail with a new video ' + d) }
await act({ act: 'on', id: A.id, on: true }); await act({ act: 'move', id: C.id, to: 0 }); await act({ act: 'edit', id: A.id, title: 'New name', text: 'New text' })
{ const l = howtoList(B).videos; ok(l[0].id === C.id && l[1].title === 'New name' && l[1].text === 'New text' && !('on' in l[0]), 'order, title and text') }
{ const png = path.join(dir, 'p.png'); spawnSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'color=red:s=3000x1500', '-frames:v', '1', '-y', png])
  const before = A.cover, q = (await act({ act: 'cover', id: A.id, image: fs.readFileSync(png).toString('base64') })).j.list[1]
  ok(q.cover !== before && (await fetch(before)).status === 404 && (await fetch(q.cover)).headers.get('content-type') === 'image/jpeg', 'own thumbnail')
  ok((await act({ act: 'cover', id: A.id, image: Buffer.from('#EXTM3U\nfile:///etc/passwd\n').toString('base64') })).c === 400 && (await act({ act: 'cover', id: A.id, image: 'AA' })).c === 400 && (await fetch(q.cover)).status === 200, 'not a picture')
  const w = (await act({ act: 'cover', id: A.id, sec: 1.5 })).j.list[1]; ok(w.cover !== q.cover && (await fetch(w.cover)).status === 200, 'a moment of the video as thumbnail') }
ok((await act({ act: 'take', id: A.id })).j.src?.w === 1280, 'cut again'); const kept = howtoList(B).videos.find((x) => x.id === A.id).cover; await act({ act: 'make', id: A.id, title: 'New name', text: 'T', edit: { from: 0, to: 1 }, keep: true }); r = await wait()
ok(r.list[1].cover === kept && (await fetch(kept)).status === 200, 'cut again: the thumbnail stays')
ok(r.list.length === 2 && r.list[1].id === A.id && Math.abs(r.list[1].secs - 1) < .3 && (await fetch(A.files[0].url)).status === 404 && (await fetch(r.list[1].files[1].url)).status === 200, 'cut again: same place, new files ' + JSON.stringify(r.list[1]))
for (const p of ['guide.json', 'src', '..%2Fguide%2Fguide.json', 'strip.jpg']) ok((await fetch(B + '/howto/' + p)).status === 404 && (await fetch(`${B}${H}/file?n=${p}`)).status === 404, 'closed: howto ' + p)
ok((await act({ act: 'edit', id: 'nope', title: 'x' })).c === 404 && (await act({ act: 'title', title: 'x' })).c === 400, 'unknown video')
initGuide(dir); ok(howtoList(B).videos.length === 2, 'still there after a restart')
await act({ act: 'delete', id: A.id }); await act({ act: 'delete', id: C.id }); ok(fs.readdirSync(path.join(dir, 'howto')).join() === 'guide.json', 'all deleted ' + fs.readdirSync(path.join(dir, 'howto')))
S.close(); fs.rmSync(dir, { recursive: true, force: true }); console.log(`GUIDE ${n} checks, ${bad} wrong`); process.exit(bad ? 1 : 0)
