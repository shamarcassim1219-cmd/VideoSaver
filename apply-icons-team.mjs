#!/usr/bin/env node
// 4.0.128: official icons + PRO label on the Bots tiles, no "+" when the plan ended, team name -> "Local Team".
// Run from the repo root:   node apply-icons-team.mjs     (or: node apply-icons-team.mjs /path/to/repo)
// Checks every place first and changes nothing if one is not found. Safe to run twice.
import fs from 'node:fs'
import path from 'node:path'

const ROOT = path.resolve(process.argv[2] || '.')
const NEW_FILES = {"CHANGES-4.0.128.md":"# 4.0.128 (server + app) - Bots tiles, brand icons, team name\n\n- Bots page: official WhatsApp, Telegram and Discord icons (font_awesome_flutter) on the tiles, the bot card and the link form;\n  all three tiles carry the PRO label.\n- Plan ended: the green \"+\" on the bot card is hidden (the \"Buy a plan\" card is the way back).\n- The team name \"ZENTRIX TEAM\" is now \"Local Team\" everywhere: app screens and strings (English, Sinhala, Singlish), splash,\n  settings, support chat, push notification channel names, server messages, sticker pack author, README.\n- Not changed: the admin app (separate repo) and any text that only lives on the server host (e.g. config saved in files).\n- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.\n"}
const EDITS = [{"type":"replace","file":"pubspec.yaml","find":"  image_picker: ^1.1.2\n","replace":"  image_picker: ^1.1.2\n  font_awesome_flutter: ^10.7.0\n","marker":"font_awesome_flutter:"},{"type":"regex","file":"pubspec.yaml","re":"version: 4\\.0\\.\\d+\\+\\d+","replace":"version: 4.0.128+532","marker":"version: 4.0.128+532"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"import 'package:flutter/services.dart';\n","replace":"import 'package:flutter/services.dart';\nimport 'package:font_awesome_flutter/font_awesome_flutter.dart' show FontAwesomeIcons;\n","marker":"font_awesome_flutter.dart"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"  final bool locked;\n  final VoidCallback onTap;\n","replace":"  final bool locked;\n  final bool pro;\n  final VoidCallback onTap;\n","marker":"  final bool pro;\n"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"required this.onTap, this.locked = false});","replace":"required this.onTap, this.locked = false, this.pro = false});","marker":"this.pro = false"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"                      if (widget.locked)\n","replace":"                      if (widget.locked || widget.pro)\n","marker":"widget.locked || widget.pro"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"icon: Icons.chat_rounded,\n            title: 'WhatsApp',","replace":"icon: FontAwesomeIcons.whatsapp,\n            pro: true,\n            title: 'WhatsApp',","marker":"FontAwesomeIcons.whatsapp,\n            pro: true"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"icon: Icons.send_rounded,\n            title: 'Telegram',","replace":"icon: FontAwesomeIcons.telegram,\n            pro: true,\n            title: 'Telegram',","marker":"FontAwesomeIcons.telegram"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"icon: Icons.sports_esports_rounded,\n            title: 'Discord',","replace":"icon: FontAwesomeIcons.discord,\n            pro: true,\n            title: 'Discord',","marker":"FontAwesomeIcons.discord"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"child: const Icon(Icons.chat_rounded, color: Colors.white),\n","replace":"child: const Icon(FontAwesomeIcons.whatsapp, color: Colors.white),\n","marker":"const Icon(FontAwesomeIcons.whatsapp, color: Colors.white),"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"child: const Icon(Icons.chat_rounded, color: Colors.white, size: 26),","replace":"child: const Icon(FontAwesomeIcons.whatsapp, color: Colors.white, size: 26),","marker":"FontAwesomeIcons.whatsapp, color: Colors.white, size: 26"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"          const SizedBox(width: 8),\n          Material(\n            color: VC.green,\n","replace":"          if (active) const SizedBox(width: 8),\n          if (active)\n          Material(\n            color: VC.green,\n","marker":"if (active) const SizedBox(width: 8),"},{"type":"global","from":"ZENTRIX TEAM","to":"Local Team"}]
const count = (t, s) => t.split(s).length - 1

// text files the team-name change walks through
const DIRS = ['lib', 'server', 'android/app/src'], FILES = ['README.md', 'pubspec.yaml'], EXT = /\.(js|mjs|dart|kt|md|yaml|json|html|xml|txt)$/
function walk(dir, out) {
  let list = []
  try { list = fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true }) } catch { return }
  for (const d of list) {
    if (d.name === 'node_modules' || d.name === '.git') continue
    const rel = dir + '/' + d.name
    if (d.isDirectory()) walk(rel, out)
    else if (EXT.test(d.name) && d.name !== 'package-lock.json') out.push(rel)
  }
}

const texts = {}, problems = []
for (const e of EDITS) {
  if (e.type === 'global' || e.file in texts) continue
  try { texts[e.file] = fs.readFileSync(path.join(ROOT, e.file), 'utf8') } catch { texts[e.file] = null; problems.push('missing file: ' + e.file) }
}
if (!problems.length) {
  for (const e of EDITS) {
    if (e.type === 'global') continue
    const t = texts[e.file]
    if (t.includes(e.marker)) { e.skip = true; continue }
    if (e.type === 'replace' && count(t, e.find) !== 1) problems.push(e.file + ': expected 1 place for: ' + e.find.trim().slice(0, 70))
    if (e.type === 'regex' && !new RegExp(e.re).test(t)) problems.push(e.file + ': not found: ' + e.re)
  }
}
if (problems.length) { console.log('NOT APPLIED (nothing was changed):\n - ' + problems.join('\n - ')); process.exit(1) }

for (const [f, c] of Object.entries(NEW_FILES)) { fs.writeFileSync(path.join(ROOT, f), c); console.log('wrote  ' + f) }
for (const e of EDITS) {
  if (e.type === 'global') {
    const all = []; for (const d of DIRS) walk(d, all); all.push(...FILES.filter((f) => fs.existsSync(path.join(ROOT, f))))
    let n = 0, files = 0
    for (const f of all) {
      const t = texts[f] ?? fs.readFileSync(path.join(ROOT, f), 'utf8')
      const k = count(t, e.from)
      if (!k) continue
      texts[f] = t.split(e.from).join(e.to); n += k; files++
    }
    console.log('renamed ' + JSON.stringify(e.from) + ' -> ' + JSON.stringify(e.to) + ': ' + n + ' places in ' + files + ' files')
    continue
  }
  if (e.skip) { console.log('already done: ' + e.file); continue }
  texts[e.file] = e.type === 'regex' ? texts[e.file].replace(new RegExp(e.re), () => e.replace) : texts[e.file].replace(e.find, () => e.replace)
  console.log('edited ' + e.file)
}
for (const [f, t] of Object.entries(texts)) fs.writeFileSync(path.join(ROOT, f), t)
console.log('\nDone. Now: git add -A && git commit -m "4.0.128 icons + Local Team" && git push')
