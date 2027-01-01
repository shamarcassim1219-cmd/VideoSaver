import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'account_api.dart';
import 'drafts.dart';

/// The chats kept on this phone (encrypted, see ChatStore.kt), so a chat stands there the moment it is opened and only what is
/// new has to come from the server. Messages that the server does not have any more stay here.
class ChatKeep {
  static const _ch = MethodChannel('ms/update');
  static const max = 3000; // messages of one chat
  static final Map<String, Map> _m = {}; // the last chats that were open
  static final Map<String, Timer> _late = {};

  /// The tools of this account are locked: nothing stays readable, but nothing is lost either.
  static bool shut = false;

  static String _h(String s) => sha256.convert(utf8.encode(s)).toString().substring(0, 40);
  static String _key(String acc, String chat) => '$acc $chat';

  /// What is in the memory already.
  static Map? now(String acc, String chat) => shut ? null : _m[_key(acc, chat)];

  static Future<Map?> get(String acc, String chat) async {
    if (shut) return null;
    final k = _key(acc, chat), had = _m[k];
    if (had != null || acc.isEmpty) return had;
    try {
      final t = await _ch.invokeMethod<String>('keep', {'what': 'get', 'acc': _h(acc), 'chat': _h(chat)});
      if (t == null || t.isEmpty) return null;
      // a long chat is read beside the screen, so that nothing stutters
      final r = t.length > 200000 ? await compute(_read, t) : _read(t);
      return _m[k] ??= r;
    } catch (_) {
      return null;
    }
  }

  static Map _read(String t) => jsonDecode(t) as Map;
  static String _write(Map m) => jsonEncode(m);

  /// [disk] false = only in the memory (locked chats).
  static void put(String acc, String chat, Map r, {bool disk = true}) {
    final k = _key(acc, chat);
    _m.remove(k);
    _m[k] = r;
    if (_m.length > 40) _m.remove(_m.keys.first);
    if (!disk || acc.isEmpty) return;
    // many small changes in a row are written once
    _late[k]?.cancel();
    _late[k] = Timer(const Duration(milliseconds: 1500), () async {
      _late.remove(k);
      try {
        final l = (r['msgs'] as List?) ?? const [];
        final t = l.length > 300 ? await compute(_write, r) : _write(r);
        if (_gone.contains(k) || _gone.contains(acc)) return;
        await _ch.invokeMethod('keep', {'what': 'put', 'acc': _h(acc), 'chat': _h(chat), 'text': t});
      } catch (_) {}
    });
  }

  static final Set<String> _gone = {}; // dropped while it was being written

  /// One chat, a whole account (no [chat]), or everything (no [acc]).
  static Future<void> drop([String acc = '', String chat = '']) async {
    if (acc.isEmpty) {
      PageKeep._m.clear();
      Drafts.forget();
    }
    final k = _key(acc, chat);
    bool mine(String x) => acc.isEmpty || (chat.isEmpty ? x.startsWith('$acc ') : x == k);
    _m.removeWhere((x, _) => mine(x));
    for (final x in _late.keys.where(mine).toList()) {
      _late.remove(x)?.cancel();
    }
    final g = chat.isEmpty ? acc : k;
    _gone.add(g);
    Timer(const Duration(seconds: 3), () => _gone.remove(g));
    try {
      await _ch.invokeMethod('keep', {'what': 'drop', 'acc': acc.isEmpty ? '' : _h(acc), 'chat': chat.isEmpty ? '' : _h(chat)});
    } catch (_) {}
  }

  static int _at(Map m) => ((m['at'] as num?) ?? 0).toInt();

  /// The newest part comes from the server and is right (ticks, edits, deleted ones); what is older than that stays from here.
  static List<Map> join(List<Map> had, List<Map> fresh) {
    if (fresh.isEmpty) return had;
    if (had.isEmpty) return fresh;
    final from = _at(fresh.first), ids = {for (final m in fresh) m['id']};
    final old = [for (final m in had) if (_at(m) <= from && !ids.contains(m['id'])) m];
    final all = [...old, ...fresh];
    return all.length > max ? all.sublist(all.length - max) : all;
  }

  /// true = between what is kept and what came there can be messages that nobody has shown yet.
  static bool gap(List<Map> had, List<Map> fresh) {
    if (had.isEmpty || fresh.isEmpty) return false;
    final ids = {for (final m in had) m['id']};
    return !fresh.any((m) => ids.contains(m['id']));
  }

  @visibleForTesting
  static void forget() {
    _m.clear();
    PageKeep._m.clear();
    shut = false;
  }
}

/// What a page showed the last time (the wallet, the packages, the help chat), kept on this phone in the same encrypted place.
/// The page stands there at once with it, and the server's answer takes its place. It belongs to one account and goes with the log out.
class PageKeep {
  static final Map<String, Map> _m = {};
  static String get _acc => AccountApi.I.email;

  static Future<Map<String, dynamic>?> get(String page) async {
    final acc = _acc, k = '$acc $page';
    if (acc.isEmpty) return null;
    var r = _m[k];
    if (r == null) {
      try {
        final t = await ChatKeep._ch.invokeMethod<String>('keep', {'what': 'get', 'acc': ChatKeep._h('page $acc'), 'chat': ChatKeep._h(page)});
        if (t == null || t.isEmpty || acc != _acc) return null;
        r = _m[k] ??= jsonDecode(t) as Map;
      } catch (_) {
        return null;
      }
    }
    return r.cast<String, dynamic>();
  }

  /// Pages whose name starts so are read again from the server the next time.
  static void drop(Iterable<String> pages) {
    final acc = _acc;
    for (final p in pages) {
      _m.remove('$acc $p');
      if (acc.isNotEmpty) ChatKeep._ch.invokeMethod('keep', {'what': 'drop', 'acc': ChatKeep._h('page $acc'), 'chat': ChatKeep._h(p)}).catchError((_) => null);
    }
  }

  /// [acc] = who was logged in when the server was asked: an answer that comes after the log out is not kept.
  static void put(String page, Map r, {required String acc}) {
    if (acc.isEmpty || acc != _acc) return;
    try {
      final t = jsonEncode(r), had = _m['$acc $page'];
      if (had != null && jsonEncode(had) == t) return; // nothing new to write
      _m['$acc $page'] = r;
      ChatKeep._ch.invokeMethod('keep', {'what': 'put', 'acc': ChatKeep._h('page $acc'), 'chat': ChatKeep._h(page), 'text': t}).catchError((_) => null);
    } catch (_) {}
  }
}
