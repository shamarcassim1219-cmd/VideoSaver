// The stickers a user keeps: favourites and the user's own packs, on disk in one folder.
// A file is `sv-<md5 of the picture>`; box.json says which packs there are and which files are only in a pack (no favourite).
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'

const ID = /^sv-[a-f0-9]{32}$/
export const MAX_KEPT = 200, MAX_PACKS = 30

/** What a sticker says about its pack (WhatsApp writes it as JSON in the picture's EXIF). -> {id, name, by} */
export function packOf(buf) {
  const none = { id: '', name: '', by: '' }
  try {
    if (buf.toString('latin1', 0, 4) !== 'RIFF' || buf.toString('latin1', 8, 12) !== 'WEBP') return none
    for (let i = 12; i + 8 <= buf.length;) {
      const len = buf.readUInt32LE(i + 4)
      if (buf.toString('latin1', i, i + 4) === 'EXIF') {
        const t = buf.subarray(i + 8, Math.min(buf.length, i + 8 + len))
        const a = t.indexOf('{'), b = t.lastIndexOf('}')
        if (a < 0 || b < a) return none
        const j = JSON.parse(t.toString('utf8', a, b + 1))
        const s = (v, n) => (typeof v === 'string' ? v.trim().slice(0, n) : '')
        return { id: s(j['sticker-pack-id'], 200), name: s(j['sticker-pack-name'], 80), by: s(j['sticker-pack-publisher'], 80) }
      }
      i += 8 + len + (len & 1)
    }
  } catch {}
  return none
}

export const stickerName = (buf) => 'sv-' + crypto.createHash('md5').update(buf).digest('hex')

export function stickerBox(dir) {
  const f = (n) => path.join(dir, n), boxFile = f('box.json')
  const has = (id) => ID.test(String(id)) && fs.existsSync(f(id))
  const all = () => {
    try { return fs.readdirSync(dir).filter((n) => ID.test(n)).map((n) => ({ n, t: fs.statSync(f(n)).mtimeMs })).sort((a, b) => b.t - a.t).map((x) => x.n) } catch { return [] }
  }
  const read = () => {
    let j = {}
    try { j = JSON.parse(fs.readFileSync(boxFile, 'utf8')) || {} } catch {}
    return { packs: Array.isArray(j.packs) ? j.packs : [], only: Array.isArray(j.only) ? j.only : [] }
  }
  const write = (b) => {
    fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
    const t = boxFile + '.tmp'
    fs.writeFileSync(t, JSON.stringify(b), { mode: 0o600 }); fs.renameSync(t, boxFile)
  }
  const wipe = (id) => { for (const e of ['', '.mime', '_snd', '_snd.mime']) { try { fs.unlinkSync(f(id + e)) } catch {} } }
  /** Files that are no favourite and in no pack any more go. */
  const tidy = (b) => {
    const used = new Set(b.packs.flatMap((p) => p.s))
    for (const id of b.only) if (!used.has(id)) wipe(id)
    b.only = b.only.filter((id) => used.has(id))
    return b
  }
  const packs = () => read().packs.map((p) => ({ id: p.id, name: p.name, s: p.s.filter(has) }))
  const label = (v) => String(v || '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, 40)
  return {
    has, all, packs,
    favs: () => { const o = new Set(read().only); return all().filter((n) => !o.has(n)) },
    isFav: (id) => has(id) && !read().only.includes(id),
    /** Keeps a picture (with its sound). fav = as a favourite; without it, it is there only for a pack. */
    put(buf, snd, fav = true) {
      const id = stickerName(buf), was = has(id)
      if (!was) {
        if (all().length >= MAX_KEPT) throw new Error('full')
        fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
        fs.writeFileSync(f(id + '.mime'), 'image/webp'); fs.writeFileSync(f(id), buf)
      }
      if (snd?.buf) { fs.writeFileSync(f(id + '_snd.mime'), snd.mime); fs.writeFileSync(f(id + '_snd'), snd.buf) }
      const b = read(), only = b.only.includes(id)
      if (fav && only) write({ ...b, only: b.only.filter((x) => x !== id) })
      if (!fav && !was) write({ ...b, only: [...b.only, id] })
      return id
    },
    /** No favourite any more; it stays when one of the packs has it. */
    unfav(id) {
      if (!ID.test(String(id))) return false
      const b = read()
      if (b.packs.some((p) => p.s.includes(id))) { if (!b.only.includes(id)) write({ ...b, only: [...b.only, id] }) } else wipe(id)
      return true
    },
    newPack(name) {
      const b = read(), n = label(name)
      if (!n) throw new Error('no_name')
      if (b.packs.length >= MAX_PACKS) throw new Error('many_packs')
      const id = 'p' + crypto.randomBytes(5).toString('hex')
      b.packs.push({ id, name: n, s: [] }); write(b)
      return id
    },
    edit(op, pack, v) {
      const b = read(), p = b.packs.find((x) => x.id === pack)
      if (!p) throw new Error('no_pack')
      if (op === 'name') { const n = label(v); if (!n) throw new Error('no_name'); p.name = n } else if (op === 'drop') b.packs = b.packs.filter((x) => x !== p)
      else if (op === 'add') { if (!has(v)) throw new Error('gone'); if (!p.s.includes(v)) p.s.unshift(v) } else if (op === 'take') p.s = p.s.filter((x) => x !== v)
      else throw new Error('bad_op')
      write(tidy(b))
    },
  }
}
