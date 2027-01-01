import 'dart:convert';

import 'package:flutter/services.dart';

import 'lang.dart';
import 'native.dart';
import 'remote.dart';

/// Game Mode on the phone itself: GameService.kt shows the tools over a game, this only asks and tells it. Android only.
class GameMode {
  GameMode._();
  static const _ch = MethodChannel('zane/game');
  static bool get here => !isIos && !Remote.I.isOff('game');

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
