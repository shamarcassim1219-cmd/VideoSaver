import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';
import 'config.dart';
import 'native.dart';

/// Notifications of WhatsApp messages and online alerts on this phone. The switches live here; the server is told which kinds this
/// phone wants and gives it a key, and the native side does the rest (WaNotify.kt, ZaneNative.swift).
class WaPush extends ChangeNotifier {
  WaPush._();
  static final I = WaPush._();
  static const _ch = MethodChannel('zane/media');

  /// Settings > Notifications: off = nothing at all.
  bool on = true;
  bool msg = true, grp = true, txt = true, onl = true;
  bool _ready = false, _busy = false, _again = false;
  Timer? _retry;

  Future<void> _load() async {
    if (_ready) return;
    final p = await SharedPreferences.getInstance();
    msg = p.getBool('ntMsg') ?? true;
    grp = p.getBool('ntGrp') ?? true;
    txt = p.getBool('ntTxt') ?? true;
    onl = p.getBool('ntOnl') ?? true;
    try {
      on = await _ch.invokeMethod<bool>('notifGet') ?? true;
    } catch (_) {}
    _ready = true;
    notifyListeners();
  }

  Future<void> set({bool? on, bool? msg, bool? grp, bool? txt, bool? onl}) async {
    await _load();
    this.msg = msg ?? this.msg;
    this.grp = grp ?? this.grp;
    this.txt = txt ?? this.txt;
    this.onl = onl ?? this.onl;
    if (on != null) this.on = on;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool('ntMsg', this.msg);
    await p.setBool('ntGrp', this.grp);
    await p.setBool('ntTxt', this.txt);
    await p.setBool('ntOnl', this.onl);
    if (on != null) {
      try {
        await _ch.invokeMethod('notifSet', {'on': on});
      } catch (_) {}
    }
    await sync();
  }

  Future<void> _native(String n, String key) async {
    try {
      await _ch.invokeMethod('waSetup', {'n': n, 'key': key, 'device': await Native.deviceId(), 'server': Config.botServer});
    } catch (_) {}
  }

  /// The server and the phone get to know what is wanted. Asked often, done only when something changed (and twice a day).
  Future<void> sync() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    _retry?.cancel();
    try {
      await _load();
      final p = await SharedPreferences.getInstance(), n = BotApi.I.linked ? BotApi.I.number : '', want = on && (msg || grp || onl);
      // this phone's address at Google: a new one is told to the server at once
      final token = want && n.isNotEmpty ? await _ch.invokeMethod<String>('fcmToken').timeout(const Duration(seconds: 8)).catchError((_) => '') ?? '' : '';
      final now = n.isEmpty ? '' : want ? '$n $msg $grp $txt $onl ${token.hashCode}' : '$n off', was = p.getString('waPush') ?? '';
      final old = DateTime.now().millisecondsSinceEpoch - (p.getInt('waPushAt') ?? 0) > 12 * 3600000;
      // the server takes the key away when this phone was logged out: then a new one is needed, also when nothing changed here
      final has = !want || n.isEmpty || (await _ch.invokeMethod<bool>('waHas', {'n': n}).catchError((_) => true) ?? true);
      if (now == was && has && (!old || now.isEmpty || !want)) return;
      if (n.isEmpty) {
        await _native('', ''); // logged out or unlinked: the key on this phone is thrown away
      } else if (!want) {
        await _native('', '');
        await BotApi.I.pushPhone({'on': false});
      } else {
        final r = await BotApi.I.pushPhone({'msg': msg, 'grp': grp, 'txt': txt, 'onl': onl, if (token.isNotEmpty) 'token2': token});
        await _native(n, (r['key'] ?? '').toString());
      }
      await p.setString('waPush', now);
      await p.setInt('waPushAt', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      _retry = Timer(const Duration(seconds: 40), sync); // the bot is just starting, or no connection
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        unawaited(sync());
      }
    }
  }

  /// battery: the phone may put the app to sleep, so messages come late; start: this brand has its own list too.
  static Future<({bool battery, bool start})> awake() async {
    try {
      final m = await _ch.invokeMapMethod<String, bool>('awake');
      return (battery: m?['battery'] == true, start: m?['start'] == true);
    } catch (_) {
      return (battery: false, start: false); // an iPhone
    }
  }

  static Future<void> askBattery() async => _ch.invokeMethod<void>('awakeBattery').catchError((_) {});
  static Future<void> openStart() async => _ch.invokeMethod<void>('awakeStart').catchError((_) {});

  /// The chat on the screen gives no notification, and what stood there for it goes away.
  static void here(String jid) => _ch.invokeMethod('waHere', {'chat': jid}).catchError((_) => null);
}
