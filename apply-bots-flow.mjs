#!/usr/bin/env node
// Bots page flow (4.0.127): tiles first, the WhatsApp tile opens number -> I agree -> pairing code.  Run from the repo root:
//   node apply-bots-flow.mjs            (or: node apply-bots-flow.mjs /path/to/repo)
// Checks every place first and changes nothing if one is not found. Safe to run twice.
import fs from 'node:fs'
import path from 'node:path'

const ROOT = path.resolve(process.argv[2] || '.')
const NEW_FILES = {"CHANGES-4.0.127.md":"# 4.0.127 (app only) - Bots page flow\n\n- The Bots page now always opens on the big tiles (WhatsApp, Telegram, Discord), also when no number is linked and after\n  \"Bot unlinked\". The old tab picker with the number form on top is gone.\n- Tap the WhatsApp tile -> enter the number -> tick \"I agree\" (Terms & Conditions link is there) -> \"Get pairing code\" ->\n  the code screen -> when WhatsApp is linked, the bot card with the tiles shows, as before.\n- A back arrow (and the phone's back button) on the number form goes back to the tiles.\n- The Dart changes were reviewed by reading only (no Flutter SDK here), please build once.\n"}
const EDITS = [{"type":"range","file":"lib/screens/bots_screen.dart","from":"Widget _notAvailableCard(String name) => Container(","to":"void _toast(BuildContext c, String m)","replace":"","marker":"/// The three big tiles"},{"type":"range","file":"lib/screens/bots_screen.dart","from":"  // Add-bot entry: WhatsApp (0) or Telegram (1)","to":"  bool _resetting = false;","replace":"  // Not linked yet: false = the big WhatsApp / Telegram / Discord tiles, true = the number + \"I agree\" + pairing-code form.\n  bool _showLink = false;\n","marker":"/// The three big tiles"},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"          _err = st == 'expired' ? tr('pairExpired') : null;\n","replace":"          _err = st == 'expired' ? tr('pairExpired') : null;\n          _showLink = st == 'expired';\n","marker":"_showLink = st =="},{"type":"replace","file":"lib/screens/bots_screen.dart","find":"      setState(() => _code = r['code']?.toString());\n","replace":"      setState(() {\n        _code = r['code']?.toString();\n        _showLink = false;\n      });\n","marker":"_showLink = false;\n      });"},{"type":"range","file":"lib/screens/bots_screen.dart","from":"  @override\n  Widget build(BuildContext context) => LangBuilder(","to":"  /// Pro for the linked bot:","replace":"  @override\n  Widget build(BuildContext context) => LangBuilder(\n        builder: (context) => PopScope(\n          // on the number form, the phone's back button goes back to the tiles instead of leaving the app\n          canPop: BotApi.I.linked || !_showLink,\n          onPopInvokedWithResult: (didPop, _) {\n            if (!didPop) setState(() => _showLink = false);\n          },\n          child: SafeArea(\n            child: RefreshIndicator(\n              onRefresh: _refresh,\n              child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [\n                Row(children: [\n                  Expanded(child: Text(tr('tabBots'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800))),\n                  const ThemeModeToggle(),\n                ]),\n                const SizedBox(height: 16),\n                if (!BotApi.I.linked) ...(_showLink ? _addBotView() : _tiles()) else if (_code != null && _st?['status'] != 'connected') ..._codeView() else ..._statusView(),\n              ]),\n            ),\n          ),\n        ),\n      );\n\n","marker":"canPop: BotApi.I.linked || !_showLink"},{"type":"range","file":"lib/screens/bots_screen.dart","from":"  /// The not-yet-linked entry point:","to":"  List<Widget> _linkView() {","replace":"  /// Not linked yet, after tapping the WhatsApp tile: number, \"I agree\", terms, then the pairing code.\n  List<Widget> _addBotView() => [\n        Align(\n          alignment: Alignment.centerLeft,\n          child: TextButton.icon(\n            onPressed: () => setState(() {\n              _showLink = false;\n              _err = null;\n              _errCode = null;\n            }),\n            icon: const Icon(Icons.arrow_back_rounded, size: 18),\n            label: Text(tr('tabBots')),\n          ),\n        ),\n        const SizedBox(height: 4),\n        ..._linkView(),\n      ];\n\n","marker":"/// Not linked yet, after tapping the WhatsApp tile"},{"type":"range","file":"lib/screens/bots_screen.dart","from":"      // Two big tiles: WhatsApp and Telegram","to":"  Future<void> _openPage(Widget page) async {","replace":"      ..._tiles(),\n    ];\n  }\n\n  /// The three big tiles (WhatsApp, Telegram, Discord). Before a number is linked, the WhatsApp tile opens the number form.\n  List<Widget> _tiles() {\n    final linked = BotApi.I.linked;\n    return [\n      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [\n        Expanded(\n          child: _BotTile(\n            index: 0,\n            icon: Icons.chat_rounded,\n            title: 'WhatsApp',\n            sub: linked ? 'Settings, chats, commands and tools' : tr('linkTitle'),\n            colors: const [Color(0xFF1FA67A), Color(0xFF0E6B52)],\n            onTap: () {\n              if (linked) {\n                _openPage(const WhatsAppManagePage());\n              } else {\n                setState(() => _showLink = true);\n              }\n            },\n          ),\n        ),\n        const SizedBox(width: 12),\n        Expanded(\n          child: _BotTile(\n            index: 1,\n            icon: Icons.send_rounded,\n            title: 'Telegram',\n            sub: BotApi.I.tgLinked ? 'Settings, chats and commands' : tr('tgAddTitle'),\n            colors: const [Color(0xFF37B3EB), Color(0xFF1B78B5)],\n            locked: !_pro,\n            onTap: () => _notAvailable(context, 'Telegram'),\n          ),\n        ),\n      ]),\n      const SizedBox(height: 12),\n      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [\n        Expanded(\n          child: _BotTile(\n            index: 2,\n            icon: Icons.sports_esports_rounded,\n            title: 'Discord',\n            sub: 'Add the bot to your server',\n            colors: const [Color(0xFF6D78F5), Color(0xFF3B45C4)],\n            onTap: () => _notAvailable(context, 'Discord'),\n          ),\n        ),\n        const SizedBox(width: 12),\n        const Expanded(child: SizedBox.shrink()),\n      ]),\n    ];\n  }\n\n","marker":"/// The three big tiles"},{"type":"regex","file":"pubspec.yaml","re":"version: 4\\.0\\.\\d+\\+\\d+","replace":"version: 4.0.127+531","marker":"version: 4.0.127+531"}]

const count = (t, s) => t.split(s).length - 1
const texts = {}, problems = []
for (const e of EDITS) {
  if (!(e.file in texts)) { try { texts[e.file] = fs.readFileSync(path.join(ROOT, e.file), 'utf8') } catch { texts[e.file] = null; problems.push('missing file: ' + e.file) } }
}
if (!problems.length) {
  for (const e of EDITS) {
    const t = texts[e.file]
    if (t.includes(e.marker)) { e.skip = true; continue }
    if (e.type === 'replace' && count(t, e.find) !== 1) problems.push(e.file + ': expected 1 place for: ' + e.find.trim().slice(0, 60))
    if (e.type === 'regex' && !new RegExp(e.re).test(t)) problems.push(e.file + ': not found: ' + e.re)
    if (e.type === 'range') {
      const a = t.indexOf(e.from)
      if (count(t, e.from) !== 1) problems.push(e.file + ': start not found once: ' + e.from.trim().slice(0, 60))
      else if (t.indexOf(e.to, a + e.from.length) < 0) problems.push(e.file + ': end not found: ' + e.to.trim().slice(0, 60))
    }
  }
}
if (problems.length) { console.log('NOT APPLIED (nothing was changed):\n - ' + problems.join('\n - ')); process.exit(1) }

for (const [f, c] of Object.entries(NEW_FILES)) { fs.writeFileSync(path.join(ROOT, f), c); console.log('wrote  ' + f) }
for (const e of EDITS) {
  if (e.skip) { console.log('already done: ' + e.file); continue }
  let t = texts[e.file]
  if (e.type === 'replace') t = t.replace(e.find, () => e.replace)
  else if (e.type === 'regex') t = t.replace(new RegExp(e.re), () => e.replace)
  else { const a = t.indexOf(e.from); const b = t.indexOf(e.to, a + e.from.length); t = t.slice(0, a) + e.replace + t.slice(b) }
  texts[e.file] = t
  console.log('edited ' + e.file)
}
for (const [f, t] of Object.entries(texts)) fs.writeFileSync(path.join(ROOT, f), t)
console.log('\nDone. Now: git add -A && git commit -m "4.0.127 Bots page flow" && git push')
