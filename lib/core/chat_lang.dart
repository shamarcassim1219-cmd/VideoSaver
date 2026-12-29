import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';

/// The languages of the other side: code, name.
const chatLangs = <(String, String)>[
  ('en', 'English'), ('ar', 'Arabic'), ('si', 'Sinhala'), ('ta', 'Tamil'), ('hi', 'Hindi'), ('ko', 'Korean'), ('ja', 'Japanese'), ('zh-CN', 'Chinese'), ('ms', 'Malay'), ('ur', 'Urdu'), ('bn', 'Bengali'),
  ('ne', 'Nepali'), ('ml', 'Malayalam'), ('te', 'Telugu'), ('dv', 'Dhivehi'), ('th', 'Thai'), ('id', 'Indonesian'), ('tl', 'Filipino'), ('vi', 'Vietnamese'), ('iw', 'Hebrew'), ('fa', 'Persian'), ('tr', 'Turkish'),
  ('it', 'Italian'), ('fr', 'French'), ('de', 'German'), ('es', 'Spanish'), ('pt', 'Portuguese'), ('ru', 'Russian'), ('pl', 'Polish'), ('ro', 'Romanian'), ('el', 'Greek'), ('nl', 'Dutch'), ('sv', 'Swedish'), ('no', 'Norwegian'),
];
String chatLangName(String c) => chatLangs.firstWhere((l) => l.$1 == c, orElse: () => (c, c)).$2;

/// One translation: the text, how the typed words were read, and each typed word with what it became.
class Turned {
  final String text, read;
  final List<(String, String)> pairs;
  const Turned(this.text, [this.read = '', this.pairs = const []]);
}

/// A chat in two languages. Which chats, what was sent and the user's own words stay on this phone.
class ChatLang {
  static Map<String, dynamic> _chats = {}, _sent = {}, _fix = {};
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    try {
      final p = await SharedPreferences.getInstance();
      Map<String, dynamic> get(String k) => (jsonDecode(p.getString(k) ?? '{}') as Map).cast<String, dynamic>();
      _chats = get('chatLang');
      _sent = get('chatLangSent');
      _fix = get('chatLangFix');
    } catch (_) {}
    _ready = true;
  }

  static Future<void> _keep(String k, Map m) async {
    try {
      await (await SharedPreferences.getInstance()).setString(k, jsonEncode(m));
    } catch (_) {}
  }

  /// (language of the other person, own language); null = off.
  static (String, String)? of(String jid) {
    final v = _chats[jid];
    return v is List && v.length == 3 && v[2] == true ? ('${v[0]}', '${v[1]}') : null;
  }

  static (String, String) last(String jid) {
    final v = _chats[jid];
    return v is List && v.length == 3 ? ('${v[0]}', '${v[1]}') : ('en', 'si');
  }

  static Future<void> set(String jid, String to, String mine, bool on) {
    _chats[jid] = [to, mine, on];
    while (_chats.length > 300) {
      _chats.remove(_chats.keys.first);
    }
    return _keep('chatLang', _chats);
  }

  /// What the user had typed for a message that went out in the other language.
  static String typed(String sent) => '${_sent[sent.trim()] ?? ''}';
  static Future<void> remember(String sent, String typed) {
    if (sent.trim() == typed.trim()) return Future.value();
    _sent.remove(sent.trim());
    _sent[sent.trim()] = typed.trim();
    while (_sent.length > 400) {
      _sent.remove(_sent.keys.first);
    }
    return _keep('chatLangSent', _sent);
  }

  static Future<void> correct(String word, String right) {
    right.trim().isEmpty ? _fix.remove(word) : _fix[word] = right.trim();
    while (_fix.length > 400) {
      _fix.remove(_fix.keys.first);
    }
    return _keep('chatLangFix', _fix);
  }

  /// What the user writes, in the language of the other person.
  static Future<Turned> out(String text, String to, String mine) async {
    final r = await BotApi.I.chatTr([text], to: to, mine: mine, out: true, fix: _fix);
    final x = ((r['list'] as List?) ?? const []).firstOrNull;
    if (x is! Map) throw BotError('tr', 'no translation');
    return Turned('${x['text'] ?? ''}', '${x['read'] ?? ''}', [for (final p in (x['pairs'] as List?) ?? const []) if (p is List && p.length == 2) ('${p[0]}', '${p[1]}')]);
  }

  // ---- what comes in: asked together, only for messages that are on the screen ----
  static final Map<String, String> _in = {};
  static final Map<String, DateTime> _bad = {};
  static final Map<String, Set<String>> _want = {};
  static final ValueNotifier<int> tick = ValueNotifier(0);
  static Timer? _t;

  /// '' = the same language, null = not there yet.
  static String? inOf(String text, String mine) {
    final k = '$mine|$text', v = _in[k];
    if (v != null) return v;
    final b = _bad[k];
    if (b == null || DateTime.now().difference(b).inSeconds > 40) {
      (_want[mine] ??= {}).add(text);
      _t ??= Timer(const Duration(milliseconds: 250), _go);
    }
    return null;
  }

  static Future<void> _go() async {
    _t = null;
    final jobs = Map.of(_want);
    _want.clear();
    for (final j in jobs.entries) {
      final all = j.value.toList();
      for (var i = 0; i < all.length; i += 20) {
        final part = all.sublist(i, i + 20 > all.length ? all.length : i + 20);
        for (final t in part) {
          _bad['${j.key}|$t'] = DateTime.now(); // not asked again while it is on its way
        }
        try {
          final l = ((await BotApi.I.chatTr(part, to: j.key, mine: j.key))['list'] as List?) ?? const [];
          for (var n = 0; n < part.length && n < l.length; n++) {
            if (l[n] is Map) _in['${j.key}|${part[n]}'] = '${(l[n] as Map)['text'] ?? ''}';
          }
          while (_in.length > 3000) {
            _in.remove(_in.keys.first);
          }
          tick.value++;
        } catch (_) {}
      }
    }
    if (_bad.length > 3000) _bad.clear();
  }
}
