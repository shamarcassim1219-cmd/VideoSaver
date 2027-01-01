import 'package:flutter/foundation.dart';

import 'account_api.dart';
import 'chat_keep.dart';

/// Words that were typed in a chat and not sent. They stay on this phone (encrypted, with the account) and the chat stands on top with them.
/// A chat is "<whose> <chat>": the WhatsApp number and its chat, or "com" and the channel.
class Drafts {
  static const _page = 'drafts';
  static Map<String, (String, int)> _d = {};
  static String _for = '';
  static final Map<String, (String, int)> _mem = {}; // locked chats: only while the app runs
  static final tick = ValueNotifier<int>(0);

  /// Reads them once for the account that is logged in.
  static Future<void> load() async {
    final acc = AccountApi.I.email;
    if (acc.isEmpty || acc == _for) return;
    final r = await PageKeep.get(_page);
    if (acc != AccountApi.I.email || acc == _for) return;
    final now = _for.isEmpty ? _d : const <String, (String, int)>{}; // typed while they were read
    _d = {
      for (final e in (r ?? const {}).entries)
        if (e.value is List && (e.value as List).length == 2) e.key: ('${(e.value as List)[0]}', ((e.value as List)[1] as num).toInt()),
      ...now,
    };
    if (_for.isNotEmpty) _mem.clear();
    _for = acc;
    tick.value++;
  }

  static (String, int)? _get(String who, String chat) => _mem['$who $chat'] ?? _d['$who $chat'];
  static String of(String who, String chat) => _get(who, chat)?.$1 ?? '';
  static int at(String who, String chat) => _get(who, chat)?.$2 ?? 0;

  /// [disk] false = a locked chat.
  static void set(String who, String chat, String text, {bool disk = true}) {
    final k = '$who $chat', m = disk ? _d : _mem, t = text.trim().isEmpty ? '' : text;
    if ((m[k]?.$1 ?? '') == t) return;
    if (t.isEmpty) {
      m.remove(k);
    } else {
      m[k] = (t.length > 8000 ? t.substring(0, 8000) : t, DateTime.now().millisecondsSinceEpoch);
      if (m.length > 200) m.remove((m.entries.toList()..sort((a, b) => a.value.$2.compareTo(b.value.$2))).first.key);
    }
    tick.value++;
    if (!disk) return;
    // never before the old ones were read: they would be lost
    _for.isNotEmpty && _for == AccountApi.I.email ? _write() : load().then((_) => _write());
  }

  static void _write() {
    if (_for.isNotEmpty) PageKeep.put(_page, {for (final e in _d.entries) e.key: [e.value.$1, e.value.$2]}, acc: _for);
  }

  /// The chats with a draft go to the place of the time when it was typed, the others keep their order.
  static List<T> sort<T>(List<T> l, String who, String Function(T) chat, int Function(T) when) {
    final mine = [for (final x in l) if (at(who, chat(x)) > when(x)) x];
    if (mine.isEmpty) return l;
    mine.sort((a, b) => at(who, chat(a)).compareTo(at(who, chat(b))));
    final out = [for (final x in l) if (!mine.contains(x)) x];
    for (final x in mine) {
      final t = at(who, chat(x)), i = out.indexWhere((o) => when(o) < t && !mine.contains(o) || mine.contains(o));
      out.insert(i < 0 ? out.length : i, x);
    }
    return out;
  }

  /// Logged out: what is kept on the phone goes too.
  static void forget() {
    _d = {};
    _mem.clear();
    _for = '';
  }
}
