// Checks downloads on the server:  tools/vps.sh test [TikTok link]
import { findSong, ytFetch } from './ytget.js'
import { resolveTikTok, getSocial } from './social.js'

const mb = (b) => (b.length / 1e6).toFixed(1) + ' MB'
const yts = (await import('yt-search').catch(() => null))?.default
try {
  const s = await findSong('adele hello', 'song', yts)
  console.log('Search:  ' + (s ? `OK  ${s.title} - ${s.artist}` : 'FAILED'))
  if (s) { const f = await ytFetch(s, 'song'); console.log(`Song:    OK  ${mb(f.buf)} from ${f.from}`) }
} catch (e) { console.log('Song:    FAILED  '  + (e?.name || 'Error')) }
const link = process.argv[2]
if (link) {
  try {
    console.log('TikTok:  ' + JSON.stringify(await resolveTikTok(link)))
    const r = await getSocial(link)
    console.log(`TikTok:  OK  photos ${r.photos.length}, video ${r.video ? mb(r.video.buf) : 'no'}, sound ${r.audio ? 'yes' : 'no'}`)
  } catch (e) { console.log('TikTok:  FAILED  '  + (e?.name || 'Error')) }
}
process.exit(0)
