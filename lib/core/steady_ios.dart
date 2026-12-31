import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SteadyNet on the iPhone. Apple stops an app that is not open, so this keeps the line awake only while Zonara is in front:
/// a very small connection every few seconds, and how long the answer took.
class SteadyIos {
  SteadyIos._();
  static final I = SteadyIos._();
  static const _ch = MethodChannel('zane/steady');

  @visibleForTesting
  static Future<int> Function()? fake;

  bool _on = false, _ready = false, _busy = false;
  int _speed = 5, _bad = 0;
  String _line = '';
  Timer? _t;
  final _pings = <int>[];
  final _log = <Map<String, Object>>[];

  Future<void> load() async {
    if (_ready) return;
    final p = await SharedPreferences.getInstance();
    if (_ready) return;
    _ready = true;
    _speed = p.getInt('steadyIosSpeed') ?? 5;
    _on = p.getBool('steadyIos') ?? false;
    _plan();
  }

  Future<Map<String, dynamic>> view() async {
    await load();
    final last = _pings.lastOrNull ?? -1;
    return {
      'on': _on, 'speed': _speed, 'ping': last, 'pings': [..._pings], 'log': [..._log.reversed],
      'state': !_on ? 'off' : _line == 'wifi' ? 'wifi' : _line == 'none' ? 'none' : _bad >= 2 ? 'stuck' : last >= 0 ? 'live' : '',
    };
  }

  Future<bool> power(bool on) async {
    await load();
    _on = on;
    _bad = 0;
    _pings.clear();
    (await SharedPreferences.getInstance()).setBool('steadyIos', on);
    _plan();
    if (on) unawaited(_go());
    return true;
  }

  Future<bool> speed(int s) async {
    await load();
    _speed = s;
    (await SharedPreferences.getInstance()).setInt('steadyIosSpeed', s);
    _plan();
    return true;
  }

  void _plan() {
    _t?.cancel();
    _t = _on ? Timer.periodic(Duration(seconds: _speed.clamp(2, 30)), (_) => _go()) : null;
  }

  @visibleForTesting
  void reset() {
    _t?.cancel();
    _t = null;
    _on = _ready = _busy = false;
    _speed = 5;
    _bad = 0;
    _line = '';
    _pings.clear();
    _log.clear();
  }

  Future<void> _go() async {
    final life = WidgetsBinding.instance.lifecycleState;
    if (_busy || !_on || life != null && life != AppLifecycleState.resumed) return;
    _busy = true;
    try {
      try {
        _line = await _ch.invokeMethod<String>('line') ?? '';
      } catch (_) {}
      if (_line == 'wifi' || _line == 'none') {
        _bad = 0;
        return;
      }
      final ms = await (fake ?? _ask)();
      if (!_on) return;
      final was = _bad;
      _bad = ms < 0 ? _bad + 1 : 0;
      _pings.add(ms);
      if (_pings.length > 40) _pings.removeAt(0);
      _note(ms < 0 ? '-' : '$ms ms');
      if (_bad == 2 && was == 1) _note('stuck');
    } finally {
      _busy = false;
    }
  }

  void _note(String t) {
    _log.add({'at': DateTime.now().millisecondsSinceEpoch, 't': t});
    if (_log.length > 120) _log.removeAt(0);
  }

  /// Milliseconds until the other side answered; -1 = no answer.
  static Future<int> _ask() async {
    for (final a in const ['1.1.1.1', '8.8.8.8']) {
      final w = Stopwatch()..start();
      try {
        (await Socket.connect(a, 443, timeout: const Duration(seconds: 3))).destroy();
        return w.elapsedMilliseconds;
      } catch (_) {}
    }
    return -1;
  }
}
