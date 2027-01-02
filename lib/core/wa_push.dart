import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_api.dart';
import 'bot_api.dart';
import 'config.dart';
import 'lang.dart';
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
      final p = await SharedPreferences.getInstance(), want = on && (msg || grp || onl);
      // every number of this phone; the one on the screen is told last
      final all = BotApi.I.waList..sort((a, b) => (a.id == BotApi.I.number ? 1 : 0) - (b.id == BotApi.I.number ? 1 : 0));
      final had = p.getStringList('waPushN') ?? const <String>[];
      // this phone's address at Google: a new one is told to the server at once
      final token = want && all.isNotEmpty ? await _ch.invokeMethod<String>('fcmToken').timeout(const Duration(seconds: 8)).catchError((_) => '') ?? '' : '';
      final now = all.isEmpty ? '' : want ? '${all.map((a) => a.id).join(',')} ${BotApi.I.number} $msg $grp $txt $onl ${token.hashCode}' : '${all.map((a) => a.id).join(',')} off', was = p.getString('waPush') ?? '';
      final old = DateTime.now().millisecondsSinceEpoch - (p.getInt('waPushAt') ?? 0) > 12 * 3600000;
      // the server takes the key away when this phone was logged out: then a new one is needed, also when nothing changed here
      var has = true;
      if (want) {
        for (final a in all) {
          has = has && (await _ch.invokeMethod<bool>('waHas', {'n': a.id}).catchError((_) => true) ?? true);
        }
      }
      if (now == was && has && (!old || now.isEmpty || !want)) return;
      if (all.isEmpty) {
        await _native('', ''); // logged out or unlinked: the keys on this phone are thrown away
      } else if (!want) {
        await _native('', '');
        for (final a in all) {
          await BotApi.I.pushPhoneFor(a, {'on': false});
        }
      } else {
        // an account that left the phone
        for (final n in had) {
          if (!all.any((a) => a.id == n)) await _native(n, '');
        }
        Object? failed;
        for (final a in all) {
          try {
            final r = await BotApi.I.pushPhoneFor(a, {'msg': msg, 'grp': grp, 'txt': txt, 'onl': onl, if (token.isNotEmpty) 'token2': token});
            await _native(a.id, (r['key'] ?? '').toString());
          } catch (e) {
            failed = e; // one account that is not ready does not hold the others back
          }
        }
        if (failed != null) throw failed;
      }
      await p.setStringList('waPushN', [for (final a in all) a.id]);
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

  /// Settings > Notifications > Test: gives every number its key anew, then a test push goes to this phone.
  /// One line for each step, true = it worked.
  Future<List<({String name, bool ok, String why})>> test() async {
    final out = <({String name, bool ok, String why})>[];
    String said(Object e) => e is BotError ? e.message : e is AccountError ? e.message : tx('Something went wrong. Please try again.');
    for (final a in BotApi.I.waList) {
      try {
        final r = await BotApi.I.pushPhoneFor(a, {'msg': msg, 'grp': grp, 'txt': txt, 'onl': onl});
        final key = (r['key'] ?? '').toString();
        await _native(a.id, key);
        final way = r['way'];
        final has = await _ch.invokeMethod<bool>('waHas', {'n': a.id}).catchError((_) => false) ?? false;
        out.add((name: '+${a.id}', ok: has, why: has ? '' : 'no key'));
        if (way is Map) out.addAll(steps(way));
      } catch (e) {
        out.add((name: '+${a.id}', ok: false, why: said(e)));
      }
    }
    try {
      await AccountApi.I.pushTest();
      out.add((name: tx('Test sent'), ok: true, why: ''));
    } catch (e) {
      out.add((name: tx('Test sent'), ok: false, why: said(e)));
    }
    final p = await SharedPreferences.getInstance();
    await p.remove('waPush'); // told again in full, with this phone's address
    unawaited(sync());
    return out;
  }

  /// The way of the last new message to this phone, as the server saw it: where the first cross stands, it stopped there.
  static List<({String name, bool ok, String why})> steps(Map way) {
    int asInt(Object? v) => v is int ? v : v is num ? v.toInt() : 0;
    final now = asInt(way['now']), msg = asInt(way['msg']), woke = asInt(way['woke']), asked = asInt(way['asked']), left = way['left'];
    String ago(int at) {
      if (at <= 0) return tx('not yet');
      final s = (now - at) ~/ 1000;
      return s < 60 ? '${s}s' : s < 3600 ? '${s ~/ 60}m' : '${s ~/ 3600}h';
    }

    final why = left is Map && asInt(left['at']) > msg
        ? switch ('${left['why']}') { 'plan' => tx('plan'), 'muted' => tx('muted'), 'archived' => tx('archived'), 'locked' => tx('locked'), _ => '' }
        : '';
    return [
      (name: tx('Plan allows it'), ok: way['open'] == true, why: ''),
      (name: tx('Bot got a message'), ok: msg > 0 && why.isEmpty, why: why.isEmpty ? ago(msg) : why),
      (name: tx('Signal sent to phone'), ok: woke > 0 && way['sent'] != false, why: ago(woke)),
      (name: tx('Phone asked for it'), ok: asked > 0 && asked >= woke, why: ago(asked)),
    ];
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
  /// A page that closes only takes its own chat away: the same chat may be open anew already (from a notification).
  static Object? _who;
  static void gone(Object page) {
    if (_who == page) here('', null);
  }

  static void here(String jid, Object? page) {
    _who = page;
    _ch.invokeMethod('waHere', {'chat': jid}).catchError((_) => null);
  }
}
