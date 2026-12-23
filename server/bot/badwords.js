// The words .antibadword takes away. Whole words only, so that ordinary words with the same letters inside stay.
// Every group can add its own: .badword add <word>
const WORDS = ['fuck', 'fucker', 'fucking', 'fucked', 'motherfucker', 'shit', 'bullshit', 'bitch', 'asshole', 'bastard', 'cunt', 'dickhead', 'whore', 'slut', 'nigger', 'faggot',
  'huttha', 'huththa', 'hutto', 'huththo', 'hutta', 'pakaya', 'pakayo', 'ponnaya', 'ponnayo', 'kariya', 'wesi', 'vesi', 'besi', 'හුත්ත', 'හුත්තා', 'හුත්තො', 'හුත්තෝ', 'පකයා', 'පකයෝ', 'පොන්නයා', 'වේසි', 'වේස', 'කැරියා', 'කැරි',
  'punda', 'pundai', 'thevidiya', 'thevdiya', 'otha', 'புண்டை', 'தேவடியா', 'ஓத்தா']
const words = (t) => String(t).toLowerCase().replace(/([a-z])\1{2,}/g, '$1').match(/[\p{L}\p{M}\p{N}]+/gu) || []   // "shiiiit" is "shit"
const BASE = new Set(WORDS.flatMap(words))
/** Is one of the words, or one of the group's [own] words, in [text]? */
export const hasBadWord = (text, own = []) => {
  const list = words(text), mine = new Set(own.flatMap(words))
  return list.some((w) => BASE.has(w) || mine.has(w))
}
/** ".badword add x", ".badword del x", ".badword": changes [own] and gives { own, text }. */
export function badWordCommand(args, own = [], p = '.') {
  const how = (args[0] || '').toLowerCase(), w = words(args.slice(1).join(' ')).slice(0, 10)
  if (how === 'add' && w.length) {
    const next = [...new Set([...own, ...w])].slice(0, 200)
    return { own: next, text: `✅ Added: ${w.join(', ')}\nThis group has ${next.length} own words. The filter works while ${p}antibadword is on.` }
  }
  if (['del', 'remove'].includes(how) && w.length) return { own: own.filter((x) => !w.includes(x)), text: `✅ Removed: ${w.join(', ')}` }
  return { own, text: `🤬 Words added in this group: ${own.length ? own.join(', ') : '(none)'}\n\n${p}badword add <word>\n${p}badword del <word>\n${p}antibadword on / off\n\nThe usual bad words in English, Sinhala and Tamil are always on the list.` }
}
