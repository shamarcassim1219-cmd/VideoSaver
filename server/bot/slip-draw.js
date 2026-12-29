// Draws the order slip of Zonara Seller as a picture. Its own program: the letters (Sinhala too) come from ./fonts, whatever the
// server has, and the setting for them must be there before the picture library starts. Input: JSON on stdin; output: JPEG.
import sharp from 'sharp'
const parts = []
for await (const d of process.stdin) parts.push(d)
const { shop, no, rows, total, labels, ok } = JSON.parse(Buffer.concat(parts).toString())
const esc = (s) => String(s).replace(/[\u0000-\u001f]/g, ' ').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])
const W = 760, P = 52, F = "Poppins, 'Noto Sans Sinhala', sans-serif"
/** Long words go to the next line, never out of the picture. */
function wrap(t, max) {
  const out = []; let l = ''
  for (let w of String(t).split(/\s+/)) {
    while (w.length > max) { if (l) { out.push(l); l = '' } out.push(w.slice(0, max)); w = w.slice(max) }
    if ((l + ' ' + w).trim().length > max) { out.push(l); l = w } else l = (l + ' ' + w).trim()
  }
  if (l) out.push(l)
  return out.slice(0, 6)
}
let y = 92, g = ''
const text = (x, yy, t, size, bold, end, fill = '#1A1814') => `<text x="${x}" y="${yy}" font-family="${F}" font-size="${size}" font-weight="${bold ? 700 : 500}" fill="${fill}"${end ? ' text-anchor="end"' : ''}>${esc(t)}</text>`
const line = () => { g += `<rect x="${P}" y="${y - 6}" width="${W - P * 2}" height="2" fill="#CFC8BA"/>`; y += 46 }
if (ok) { g += `<rect width="${W}" height="104" fill="#BFE3C6"/>` + text(P, 66, ok, 36, true, false, '#0F2A17') + `<path d="M${W - P - 44} 52 l14 14 l28 -30" fill="none" stroke="#0F2A17" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>`; y = 180 }
const name = wrap(shop, 20)
name.forEach((l, i) => { g += text(P, y + i * 46, l, 38, true) })
g += text(W - P, y, no, 26, true, true)
y += (name.length - 1) * 46 + 44
for (const r of rows) {
  if (!r) { line(); continue }
  const v = wrap(r[1], 30)
  g += text(P, y, r[0], 26, false, false, '#5E584E')
  v.forEach((l, i) => { g += text(W - P, y + i * 38, l, 27, true, true) })
  y += v.length * 38 + 14
}
y += 4; line()
g += text(P, y + 12, labels.total, 36, true) + text(W - P, y + 12, total, 40, true, true)
const H = y + 66
process.stdout.write(await sharp(Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}"><rect width="${W}" height="${H}" fill="#FAF7F0"/>${g}</svg>`)).jpeg({ quality: 88 }).toBuffer())
