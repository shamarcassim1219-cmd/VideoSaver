// Number Checker — offline, privacy-safe facts about a phone NUMBER (never about the person who owns it):
// its country, likely carrier and line type, plus how many Zanebot users have reported it as a scam number.
// The WhatsApp business lookup lives in bot.js (session.numInfo); this file is pure data + the scam store.
import path from 'node:path'
import { writeSecure, readSecure } from './vault.js'

const digits = (s) => String(s || '').replace(/[^0-9]/g, '')

// ---- country by calling code (longest match wins) ----
// Not every country on earth, but every common one; an unlisted code just comes back as "unknown country".
const DIAL = {
  '1': 'United States / Canada', '7': 'Russia / Kazakhstan',
  '20': 'Egypt', '27': 'South Africa', '30': 'Greece', '31': 'Netherlands', '32': 'Belgium', '33': 'France',
  '34': 'Spain', '36': 'Hungary', '39': 'Italy', '40': 'Romania', '41': 'Switzerland', '43': 'Austria',
  '44': 'United Kingdom', '45': 'Denmark', '46': 'Sweden', '47': 'Norway', '48': 'Poland', '49': 'Germany',
  '51': 'Peru', '52': 'Mexico', '53': 'Cuba', '54': 'Argentina', '55': 'Brazil', '56': 'Chile', '57': 'Colombia',
  '58': 'Venezuela', '60': 'Malaysia', '61': 'Australia', '62': 'Indonesia', '63': 'Philippines', '64': 'New Zealand',
  '65': 'Singapore', '66': 'Thailand', '81': 'Japan', '82': 'South Korea', '84': 'Vietnam', '86': 'China',
  '90': 'Turkey', '91': 'India', '92': 'Pakistan', '93': 'Afghanistan', '94': 'Sri Lanka', '95': 'Myanmar',
  '98': 'Iran', '211': 'South Sudan', '212': 'Morocco', '213': 'Algeria', '216': 'Tunisia', '218': 'Libya',
  '220': 'Gambia', '221': 'Senegal', '233': 'Ghana', '234': 'Nigeria', '249': 'Sudan', '250': 'Rwanda',
  '251': 'Ethiopia', '254': 'Kenya', '255': 'Tanzania', '256': 'Uganda', '260': 'Zambia', '263': 'Zimbabwe',
  '264': 'Namibia', '27': 'South Africa', '297': 'Aruba', '350': 'Gibraltar', '351': 'Portugal', '352': 'Luxembourg',
  '353': 'Ireland', '354': 'Iceland', '355': 'Albania', '356': 'Malta', '357': 'Cyprus', '358': 'Finland',
  '359': 'Bulgaria', '370': 'Lithuania', '371': 'Latvia', '372': 'Estonia', '374': 'Armenia', '375': 'Belarus',
  '376': 'Andorra', '377': 'Monaco', '380': 'Ukraine', '381': 'Serbia', '385': 'Croatia', '386': 'Slovenia',
  '387': 'Bosnia', '389': 'North Macedonia', '420': 'Czechia', '421': 'Slovakia', '423': 'Liechtenstein',
  '500': 'Falkland Islands', '501': 'Belize', '502': 'Guatemala', '503': 'El Salvador', '504': 'Honduras',
  '505': 'Nicaragua', '506': 'Costa Rica', '507': 'Panama', '509': 'Haiti', '590': 'Guadeloupe', '591': 'Bolivia',
  '592': 'Guyana', '593': 'Ecuador', '595': 'Paraguay', '598': 'Uruguay', '670': 'Timor-Leste', '673': 'Brunei',
  '674': 'Nauru', '675': 'Papua New Guinea', '676': 'Tonga', '677': 'Solomon Islands', '679': 'Fiji',
  '680': 'Palau', '685': 'Samoa', '852': 'Hong Kong', '853': 'Macau', '855': 'Cambodia', '856': 'Laos',
  '870': 'Satellite', '880': 'Bangladesh', '886': 'Taiwan', '960': 'Maldives', '961': 'Lebanon', '962': 'Jordan',
  '963': 'Syria', '964': 'Iraq', '965': 'Kuwait', '966': 'Saudi Arabia', '967': 'Yemen', '968': 'Oman',
  '970': 'Palestine', '971': 'United Arab Emirates', '972': 'Israel', '973': 'Bahrain', '974': 'Qatar',
  '975': 'Bhutan', '976': 'Mongolia', '977': 'Nepal', '992': 'Tajikistan', '993': 'Turkmenistan',
  '994': 'Azerbaijan', '995': 'Georgia', '996': 'Kyrgyzstan', '998': 'Uzbekistan',
}
function countryFor(d) {
  for (let len = 4; len >= 1; len--) {
    const code = d.slice(0, len)
    if (DIAL[code]) return { dial: code, name: DIAL[code] }
  }
  return null
}

// ---- Sri Lanka line type + likely carrier (number portability means "likely", not certain) ----
// The national prefix is 0; internationally it is 94 + the 2-digit series.
const LK_MOBILE = { '70': 'Mobitel', '71': 'Mobitel', '72': 'Hutch', '74': 'Dialog', '75': 'Airtel', '76': 'Dialog', '77': 'Dialog', '78': 'Hutch' }
function lkDetails(nat) {
  // nat = national number without the leading 0 (e.g. 771234567)
  if (/^7[0-9]\d{7}$/.test(nat)) {
    const series = nat.slice(0, 2)
    return { line: 'mobile', carrier: LK_MOBILE[series] || null }
  }
  if (/^\d{9}$/.test(nat)) return { line: 'fixed', carrier: null }   // 011…, 081…, etc. landlines
  return { line: 'unknown', carrier: null }
}

/** Parse a raw number string into country / carrier / line type. Local 07X / 0XX is treated as Sri Lanka. */
export function parseNumber(raw) {
  let d = digits(raw)
  if (!d) return { valid: false, e164: '', country: null, line: 'unknown', carrier: null }
  // local Sri Lanka: 0XXXXXXXXX (10 digits) -> 94 + the part after the 0
  if (/^0\d{9}$/.test(d)) d = '94' + d.slice(1)
  const valid = d.length >= 8 && d.length <= 15
  const country = countryFor(d)
  let line = 'unknown', carrier = null
  if (country?.dial === '94') {
    const nat = d.slice(2)   // after 94
    const det = lkDetails(nat)
    line = det.line; carrier = det.carrier
  }
  return { valid, e164: '+' + d, country: country ? { name: country.name, dial: country.dial } : null, line, carrier }
}

// ---- scam reports (one count per reporting phone, so one person cannot inflate it) ----
const FILE = process.env.NUMINFO_FILE || path.join(path.resolve(process.env.SESSIONS_DIR || './sessions'), '..', 'vidro-numreports.json')
let db = readSecure(FILE, { reports: {} })
if (!db || typeof db !== 'object') db = { reports: {} }
if (!db.reports) db.reports = {}
const save = () => { try { writeSecure(FILE, db) } catch (e) { console.log('numinfo save: ' + (e?.name || 'Error')) } }

const key = (n) => digits(n).slice(-12)   // match a number regardless of how its country code was typed

/** How many different phones have reported this number, and the most recent reason given. */
export function scamOf(number) {
  const r = db.reports[key(number)]
  if (!r) return { reports: 0, lastReason: '' }
  const reporters = Object.keys(r.by || {})
  const last = reporters.map((d) => r.by[d]).sort((a, b) => (b.at || 0) - (a.at || 0))[0]
  return { reports: reporters.length, lastReason: last?.reason || '' }
}

/** A reporter (by device id) flags a number as a scam. One report per device per number; re-reporting just updates it. */
export function reportScam(number, reporterDevice, reason) {
  const k = key(number)
  if (k.length < 8 || !reporterDevice) return { error: 'bad', message: 'Could not file this report.' }
  const r = db.reports[k] || { by: {} }
  r.by[String(reporterDevice).slice(0, 80)] = { at: Date.now(), reason: String(reason || '').slice(0, 120) }
  // keep the store from growing without bound: at most 200 reporters remembered per number
  const ids = Object.keys(r.by)
  if (ids.length > 200) for (const id of ids.sort((a, b) => (r.by[a].at || 0) - (r.by[b].at || 0)).slice(0, ids.length - 200)) delete r.by[id]
  db.reports[k] = r
  save()
  return { ok: true, reports: Object.keys(r.by).length }
}

/** A simple, explainable risk label from the facts we have (never a guess about the person). */
export function riskOf({ scamReports = 0, onWa = null, business = false, verified = false, foreign = false }) {
  const reasons = []
  let score = 0
  if (scamReports >= 5) { score += 3; reasons.push(`Reported as a scam by ${scamReports} people`) }
  else if (scamReports >= 1) { score += 2; reasons.push(`Reported as a scam by ${scamReports} ${scamReports === 1 ? 'person' : 'people'}`) }
  if (onWa === false) { score += 1; reasons.push('Not registered on WhatsApp') }
  if (foreign) { score += 1; reasons.push('Foreign number') }
  if (business && verified) { score -= 2; reasons.push('Verified WhatsApp Business') }
  const level = score >= 3 ? 'high' : score >= 1 ? 'medium' : 'low'
  return { level, reasons }
}
