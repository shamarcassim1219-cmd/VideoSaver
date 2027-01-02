import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'bot_api.dart';
import 'native.dart';
import 'plan_badge.dart';
import 'remote.dart';
import 'steady_ios.dart';
import 'wake.dart';

/// SteadyNet on the phone itself: Steady.kt keeps the mobile internet awake, this only asks and tells it.
class Steady {
  Steady._();
  static const _ch = MethodChannel('zane/steady');
  static bool get here => !Remote.I.isOff('steady');

  /// The iPhone's own, smaller one (steady_ios.dart). Can be set for the pictures.
  @visibleForTesting
  static bool ios = isIos;
  static bool get isApple => ios;
  @visibleForTesting
  static bool? proTest;
  /// Everybody who pays: Pro (one app) as well as Premium.
  static bool get pro => proTest ?? planKind.isNotEmpty;

  /// The phone has another line now.
  static void listen() {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'net') Wake.now();
    });
    if (ios) SteadyIos.I.load();
  }

  static Future<Map<String, dynamic>> view() async => ios ? await SteadyIos.I.view() : (await _ch.invokeMapMethod<String, dynamic>('view')) ?? const {};
  static Future<bool> set(Map<String, Object> m) async => ios ? await SteadyIos.I.speed(m['speed'] as int? ?? 5) : (await _ch.invokeMethod<bool>('set', m)) ?? false;
  static Future<bool> _go(String m, [Map<String, Object>? a]) async => (await _ch.invokeMethod<bool>(m, a)) ?? false;
  static Future<bool> start() => ios ? SteadyIos.I.power(true) : _go('start');
  static Future<bool> stop() => ios ? SteadyIos.I.power(false) : _go('stop');
  static Future<bool> refresh() => _go('refresh');
  static Future<bool> touch() => _go('touch');
  static Future<bool> hand() => _go('hand');
  static Future<bool> tile() => _go('tile');
  static Future<bool> play(String id) => _go('play', {'id': id});
  static Future<List<Map>> games() async => (await _ch.invokeListMethod<Map>('games')) ?? const [];

  /// The phone's side works without the pages, so it is told whether this account has Pro and until when.
  static Future<void> tellPro() async {
    if (ios) return;
    try {
      await set({'pro': pro, 'proUntil': pro ? BotApi.I.planUntil?.millisecondsSinceEpoch ?? 0 : 0});
    } catch (_) {}
  }
}
