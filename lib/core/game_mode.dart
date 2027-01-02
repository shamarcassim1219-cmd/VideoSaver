import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';
import 'lang.dart';
import 'native.dart';
import 'remote.dart';
import 'steady.dart';

/// Game Mode on the phone itself: GameService.kt shows the tools over a game, this only asks and tells it. Android only.
class GameMode {
  GameMode._();
  static const _ch = MethodChannel('zane/game');
  static bool get here => !isIos && _on && !Remote.I.isOff('game');

  // ---- what the admin chose in Shamar (Game Mode): on for everybody, and each tool free, pro or off. The last answer is kept.
  static bool _on = true;
  static Map<String, String> _rules = const {'data': 'pro', 'wifi': 'pro', 'stuck': 'pro'};
  static String rule(String tool) => _rules[tool] ?? 'free';
  static bool isOff(String tool) => rule(tool) == 'off';
  static bool needsPro(String tool) => rule(tool) == 'pro' && !Steady.pro;
  static DateTime? _asked;

  static void take(Map j) {
    _on = j['on'] != false;
    _rules = {for (final e in ((j['tools'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};
  }

  static Future<void> rules({bool now = false}) async {
    if (isIos) return;
    final first = _asked == null;
    if (!now && !first && DateTime.now().difference(_asked!) < const Duration(minutes: 5)) return;
    _asked = DateTime.now();
    final p = await SharedPreferences.getInstance();
    final was = p.getString('gameRules');
    if (first && was != null) {
      try {
        take(jsonDecode(was) as Map);
      } catch (_) {}
    }
    try {
      final j = await BotApi.I.game().timeout(const Duration(seconds: 12));
      if (j['tools'] is! Map) return;
      take(j);
      final text = jsonEncode({'on': j['on'], 'tools': j['tools']});
      if (text != was) await p.setString('gameRules', text);
    } catch (_) {} // no internet, or an older server: what was known stays
    await _go('rules', {'rules': jsonEncode(_rules)});
    Remote.I.poke();
  }

  static Future<Map<String, dynamic>> view() async => (await _ch.invokeMapMethod<String, dynamic>('view')) ?? const {};
  static Future<bool> _go(String m, [Map<String, Object>? a]) async {
    try {
      return (await _ch.invokeMethod<bool>(m, a)) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> set(String k, Object v) => _go('set', {k: v});
  static Future<bool> open(String what) => _go('open', {'what': what});
  static Future<bool> play(String id) => _go('play', {'id': id});
  static Future<bool> end() => _go('end');
  static Future<bool> ask() => _go('ask');
  static Future<bool> add(String id) => _go('add', {'id': id});
  static Future<bool> remove(String id) => _go('remove', {'id': id});
  static Future<bool> drop(String id) => _go('drop', {'id': id});

  /// The words over the game follow the language of the app. And what a game that ended badly left behind goes back.
  static Future<void> start() async {
    await _go('lang', {'lang': Lang.I.code});
    await _go('repair');
  }

  /// The apps that go on with their mobile data while the others wait.
  static Future<List<String>> stay([List<String>? ids]) async {
    try {
      return (await _ch.invokeListMethod<String>('stay', {if (ids != null) 'ids': ids})) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<int> ping() async {
    try {
      return (await _ch.invokeMethod<int>('ping')) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  static Future<List<Map>> games({bool all = false}) async {
    try {
      return (await _ch.invokeListMethod<Map>('games', {'all': all})) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<Map>> macros() async {
    try {
      return (jsonDecode(await _ch.invokeMethod<String>('macros') ?? '[]') as List).cast<Map>();
    } catch (_) {
      return const [];
    }
  }

  static List<Map> sessions(Map v) {
    try {
      return (jsonDecode('${v['sessions'] ?? '[]'}') as List).cast<Map>().reversed.toList();
    } catch (_) {
      return const [];
    }
  }
}
