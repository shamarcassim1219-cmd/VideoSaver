// Free Fire player + guild lookup in one place (read only), used by the Freefire box before an order is paid.
// Garena has no public API; the data comes from a third-party service. Settings in /etc/ms-bot.env (all optional):
//   FF_INFO_URL, FF_INFO_KEY   player lookup by UID
//   FF_GUILD_URL   guild lookup by guild ID. {id} is filled in; {region} tries every region of FF_GUILD_REGIONS (sg,ind,br); {key} = the key
//   FF_GUILD_KEY   the key, also sent in the FF_GUILD_HEADER header (default x-api-key)
// Without FF_GUILD_URL our own guild list is used (ffguilds.json): every player lookup also tells which guild the player is in, so
// the list fills by itself, and a guild that is not in it yet is added by giving the UID of one member once.
// Test on the server:  node ffinfo.js <player uid> <guild id>
import fs from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

const DEF = 'https://info-api.raadvai.workers.dev/info'
const TTL = 5 * 60_000
const cache = new Map()

const STALE = 24 * 3600_000   // when the service is down or its limit is reached, an answer of the last day is still good enough
let pauseUntil = 0            // the service said "too many requests": leave it alone for a while

async function ask(base, uid, region, fresh) {
  const key = `${base}|${region}|${uid}`, hit = cache.get(key)
  if (hit && !fresh && Date.now() - hit.at < TTL) return hit.j
  try { return await askNow(base, uid, region, key) } catch (e) {
    if (hit?.j && Date.now() - hit.at < STALE) return hit.j
    throw e
  }
}

async function askNow(base, uid, region, key) {
  if (Date.now() < pauseUntil) throw new Error('lookup paused (429)')
  const headers = process.env.FF_INFO_KEY ? { 'x-api-key': process.env.FF_INFO_KEY } : {}
  const r = await fetch(`${base}?uid=${uid}${region ? `&region=${region}` : ''}`, { headers, signal: AbortSignal.timeout(20_000) })
  if (r.status === 429) pauseUntil = Date.now() + Math.min(600, Math.max(30, +r.headers.get('retry-after') || 60)) * 1000
  if (!r.ok && r.status !== 404) throw new Error('lookup down: ' + r.status) // blocked or down is not "no such player"
  const j = r.ok ? await r.json() : null
  if (cache.size > 500) cache.clear()
  cache.set(key, { at: Date.now(), j })
  return j
}

// ---- our own guild list: guild id -> { name, level, members, capacity, leader, region, at } ----
let listFile = '', guilds = {}
export function initGuilds(dir) {
  listFile = path.join(dir, 'ffguilds.json')
  try { guilds = JSON.parse(fs.readFileSync(listFile, 'utf8')) } catch { guilds = {} }
}
function learnGuild(j) {
  const g = j?.guild, id = text(g?.guild_id, 20)
  if (!/^\d{5,14}$/.test(id)) return ''
  if (!listFile) return id
  const name = text(g.guild_name) || guilds[id]?.name || ''   // the service often has no name (null): the rest is still useful
  const [members, capacity] = String(g.members_formatted || '').split('/').map((x) => parseInt(x, 10) || 0)
  const row = { name, level: +g.guild_level || 0, members: +g.member_count || members || 0, capacity: +g.capacity || capacity || 0, leader: text(g.leader), region: text(j.identity?.region, 8) }
  const { at, ...old } = guilds[id] || {}
  if (JSON.stringify(old) !== JSON.stringify(row)) {
    guilds[id] = { ...row, at: Date.now() }
    const ids = Object.keys(guilds)
    if (ids.length > 20_000) for (const k of ids.sort((a, b) => guilds[a].at - guilds[b].at).slice(0, 1000)) delete guilds[k]
    try { fs.writeFileSync(listFile + '.tmp', JSON.stringify(guilds)); fs.renameSync(listFile + '.tmp', listFile) } catch (e) { console.log('[ff] guild list not saved:', e.code) }
  }
  return id
}

const text = (v, n = 60) => (v == null || typeof v === 'object' ? '' : String(v).slice(0, n))
const pick = (o, ...keys) => { for (const k of keys) if (o?.[k] != null && o[k] !== '') return o[k]; return undefined }

/** { name, uid, region, level, likes, guild, ... } or null when there is no such player. */
export async function lookupPlayer(uid, region = '', fresh = false) {
  const base = process.env.FF_INFO_URL || DEF
  const j = await ask(base, uid, region, fresh)
  if (!j || j.status !== 'success' || !j.identity?.name) return null
  const guildId = learnGuild(j)
  const mode = (m = {}) => ({ matches: +m.matches_played || 0, wins: +m.wins || 0, kills: +m.kills || 0, kd: +m.kd_ratio || 0 })
  return {
    name: text(j.identity.name), uid, region: text(j.identity.region || region),
    level: +j.profile?.level || 0, likes: +j.profile?.likes || 0, lastLogin: text(j.profile?.last_login),
    guild: text(j.guild?.guild_name), guildId,
    brPoints: +j.rank_info?.br_points || 0, csPoints: +j.rank_info?.cs_points || 0,
    solo: mode(j.battle_statistics?.solo), duo: mode(j.battle_statistics?.duo), squad: mode(j.battle_statistics?.squad)
  }
}

/** A guild by its own ID: { id, name, level, members, capacity, leader }. null = no such guild. Throws when it cannot be checked. */
export async function lookupGuild(id) {
  const tpl = process.env.FF_GUILD_URL || ''
  const known = () => { if (!guilds[id]) return null; const { at, ...g } = guilds[id]; return { id, ...g } }
  if (!tpl && known()) return known()
  if (!/^https?:\/\//.test(tpl) || !tpl.includes('{id}')) throw new Error('FF_GUILD_URL is not set')
  const hit = cache.get('guild|' + id)
  if (hit && Date.now() - hit.at < TTL) return hit.j
  const headers = { accept: 'application/json', 'user-agent': 'ZanebotServer/1.0' }
  if (process.env.FF_GUILD_KEY) headers[process.env.FF_GUILD_HEADER || 'x-api-key'] = process.env.FF_GUILD_KEY
  const regions = tpl.includes('{region}') ? (process.env.FF_GUILD_REGIONS || 'sg,ind,br').split(',').map((x) => x.trim()).filter(Boolean) : ['']
  let found = null, down = ''
  for (const region of regions) {
    try {
      const url = tpl.replaceAll('{id}', id).replaceAll('{region}', region).replaceAll('{key}', encodeURIComponent(process.env.FF_GUILD_KEY || ''))
      const r = await fetch(url, { headers, signal: AbortSignal.timeout(12_000) })
      if (r.status === 400 || r.status === 404) continue       // not in this region
      if (!r.ok) { down = 'answer ' + r.status; continue }     // wrong key, limit reached, service down
      found = readGuild(await r.json(), id)
      if (found) break
    } catch (e) { down = e?.name || 'error' }
  }
  if (!found && known()) return known()
  if (!found && down) throw new Error('guild lookup down: ' + down)
  cache.set('guild|' + id, { at: Date.now(), j: found })
  return found
}

function readGuild(j, id) {
  const g = [j, j?.data, j?.guild, j?.guild_info, j?.clan, j?.clanInfo, j?.clanBasicInfo, j?.data?.guild].find((x) => pick(x, 'clanName', 'clan_name', 'guild_name', 'guildName', 'name'))
  if (!g) return null
  const got = text(pick(g, 'clanId', 'clan_id', 'guild_id', 'guildId', 'id'), 20)
  if (got && got !== id) return null
  const d = j.guild_details || {}
  const leader = pick(g, 'leader', 'leader_name', 'captain', 'captainName')
  return {
    id, name: text(pick(g, 'clanName', 'clan_name', 'guild_name', 'guildName', 'name')), region: text(pick(g, 'region') || '', 8),
    level: +pick(g, 'clanLevel', 'clan_level', 'guild_level', 'guildLevel', 'level') || 0,
    members: +pick(g, 'memberNum', 'member_num', 'members_count', 'member_count') || +d.total_members || 0,
    capacity: +pick(g, 'capacity', 'max_members') || 0,
    leader: text(leader && typeof leader === 'object' ? pick(leader, 'nickname', 'name') : leader)
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [, , uid, gid] = process.argv
  if (process.env.SESSIONS_DIR) initGuilds(path.resolve(process.env.SESSIONS_DIR, '..'))
  if (uid) try { console.log('player', await lookupPlayer(uid)) } catch (e) { console.log('player FAILED:', e.message) }
  if (gid) try { console.log('guild', await lookupGuild(gid)) } catch (e) { console.log('guild FAILED:', e.message) }
}
