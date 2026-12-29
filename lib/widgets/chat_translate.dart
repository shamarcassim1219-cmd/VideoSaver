import 'package:flutter/material.dart';

import '../core/chat_lang.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Choosing the two languages of a chat. Gives (other, own, on), or null when nothing changed.
Future<(String, String, bool)?> pickChatLang(BuildContext context, String jid) {
  var (to, mine) = ChatLang.last(jid);
  var on = ChatLang.of(jid) != null;
  final find = TextEditingController();
  final first = !on;
  return showModalBottomSheet<(String, String, bool)>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final q = find.text.trim().toLowerCase();
      final l = [for (final x in chatLangs) if (x.$1 != mine && (q.isEmpty || x.$2.toLowerCase().contains(q))) x];
      Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VC.sub)));
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * .72,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 14, 0),
              child: Row(children: [
                Expanded(child: Text(tx('Translate this chat'), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
                if (!first) Switch(value: on, onChanged: (v) => Navigator.pop(c, (to, mine, v))),
              ]),
            ),
            head(tx('My language')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
                for (final (i, x) in const [('si', 'සිංහල'), ('ta', 'தமிழ்'), ('en', 'English')].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Material(
                      color: mine == x.$1 ? VC.green : VC.soft,
                      borderRadius: BorderRadius.circular(23),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(23),
                        onTap: () => set(() {
                          mine = x.$1;
                          if (to == mine) to = mine == 'en' ? 'si' : 'en';
                        }),
                        child: SizedBox(height: 46, child: Center(child: Text(x.$2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: mine == x.$1 ? VC.on : VC.text)))),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
            head(tx('Their language')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: find,
                onChanged: (_) => set(() {}),
                decoration: InputDecoration(hintText: tx('Search'), filled: true, fillColor: VC.soft, isDense: true, prefixIcon: const Icon(Icons.search_rounded), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 20), children: [
                for (final x in l)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Material(
                      color: on && to == x.$1 ? VC.greenSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        leading: CircleAvatar(radius: 19, backgroundColor: VC.greenSoft, child: Text(x.$1.substring(0, 2).toUpperCase(), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VC.green))),
                        title: Text(x.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                        trailing: on && to == x.$1 ? Icon(Icons.check_rounded, color: VC.green) : null,
                        onTap: () => Navigator.pop(c, (x.$1, mine, true)),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      );
    }),
  );
}

/// How each typed word was read; a wrong one can be written again and is remembered. True = something changed.
Future<bool> fixWords(BuildContext context, List<(String, String)> pairs) async {
  final seen = <String>{}, list = [for (final p in pairs) if (seen.add(p.$1)) p];
  final boxes = [for (final p in list) TextEditingController(text: p.$2)];
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(c).bottom + MediaQuery.paddingOf(c).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tx('Correct a word'), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(tx('It is remembered for the next time.'), style: TextStyle(color: VC.sub)),
        const SizedBox(height: 12),
        Flexible(
          child: ListView(shrinkWrap: true, children: [
            for (final (i, p) in list.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(flex: 2, child: Text(p.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 15))),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: boxes[i],
                      decoration: InputDecoration(filled: true, fillColor: VC.soft, isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none)),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()), onPressed: () => Navigator.pop(c, true), child: Text(tx('Save'))),
      ]),
    ),
  );
  if (ok != true) return false;
  var any = false;
  for (final (i, p) in list.indexed) {
    final v = boxes[i].text.trim();
    if (v != p.$2) {
      any = true;
      await ChatLang.correct(p.$1, v);
    }
  }
  return any;
}
