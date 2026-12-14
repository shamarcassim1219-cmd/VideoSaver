import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'native.dart';

enum LicenseStatus { ok, none, expired, stale }

sealed class ActivateResult {
  const ActivateResult();
}

class ActivateOk extends ActivateResult {
  const ActivateOk();
}

class ActivateRejected extends ActivateResult {
  final String message;
  final String code;
  final String req;
  const ActivateRejected(this.message, {this.code = '', this.req = ''});
}

class ActivateNetworkError extends ActivateResult {
  final bool online;
  const ActivateNetworkError(this.online);
}

/// Same license rules as the old app: the server signs every answer, the app keeps the signed answer,
/// checks it again on every start, and never trusts a phone clock that was turned back.
class License extends ChangeNotifier {
  License._();
  static final License I = License._();

  static const _recheckEvery = Duration(minutes: 2);
  static const _offlineGrace = Duration(days: 3);
  static final _keyRe = RegExp(r'VID(?:-[A-Z0-9]{4}){4}');
  static final _recRe = RegExp(r'REC-[A-Z0-9]{4}-[A-Z0-9]{4}');
  static const _finalCodes = {'invalid', 'revoked', 'expired', 'devices', 'reset', 'banned'};

  late SharedPreferences _p;
  String _device = '';
  Timer? _ticker;
  Timer? _rechecker;

  /// Ticks once a second while the app is open, so the countdown on screen is live.
  final ValueNotifier<int> tick = ValueNotifier(0);

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    _device = await Native.deviceId();
  }

  // ---------- saved state ----------

  String get savedKey => _p.getString('key') ?? '';
  String? get _payload => _p.getString('payload');
  String? get _sig => _p.getString('sig');
  String get lastCode => _p.getString('lastCode') ?? '';
  String get lastMessage => _p.getString('lastMsg') ?? '';
  String get lastRequest => _p.getString('lastReq') ?? '';

  /// Time that cannot be wound back by changing the phone clock.
  int _now() {
    final t = max(DateTime.now().millisecondsSinceEpoch, _p.getInt('maxSeen') ?? 0);
    _p.setInt('maxSeen', t);
    return t;
  }

  int _nowNoWrite() => max(DateTime.now().millisecondsSinceEpoch, _p.getInt('maxSeen') ?? 0);

  Map<String, dynamic>? get _claims {
    final p = _payload;
    if (p == null) return null;
    try {
      return jsonDecode(p) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Expiry in ms: 0 = lifetime, -1 = no key.
  int get expiryMs {
    final c = _claims;
    if (c == null) return -1;
    return (c['exp'] as num?)?.toInt() ?? 0;
  }

  /// Verifies the saved answer again (signature, device, clock).
  Future<LicenseStatus> status() async {
    final payload = _payload, sig = _sig;
    if (payload == null || sig == null) return LicenseStatus.none;
    if (!await Native.verify(payload, sig, Config.licensePublicKey)) return LicenseStatus.none;
    final c = _claims;
    if (c == null || c['d'] != _device) return LicenseStatus.none;
    final t = _now();
    final exp = expiryMs;
    if (exp > 0 && t > exp) return LicenseStatus.expired;
    if (t - (_p.getInt('lastOk') ?? 0) > _offlineGrace.inMilliseconds) return LicenseStatus.stale;
    return LicenseStatus.ok;
  }

  /// Fast check for the timer: no signature check, only the clock.
  bool get expiredNow {
    final exp = expiryMs;
    return exp > 0 && _nowNoWrite() > exp;
  }

  Duration get timeLeft {
    final exp = expiryMs;
    if (exp <= 0) return Duration.zero;
    return Duration(milliseconds: max(0, exp - _nowNoWrite()));
  }

  bool get lifetime => expiryMs == 0;

  /// "2d 04:12:33", "00:05:09", "Lifetime", "Expired".
  String get timeLeftText {
    final exp = expiryMs;
    if (exp < 0) return 'No active key';
    if (exp == 0) return 'Lifetime';
    final s = timeLeft.inSeconds;
    if (s <= 0) return 'Expired';
    String two(int n) => n.toString().padLeft(2, '0');
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60, ss = s % 60;
    final hms = '${two(h)}:${two(m)}:${two(ss)}';
    return d >= 1 ? '${d}d $hms' : hms;
  }

  /// "21 Dec 2026, 14:30" or "" for lifetime / no key.
  String get expiryDateText {
    final exp = expiryMs;
    if (exp <= 0) return '';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final d = DateTime.fromMillisecondsSinceEpoch(exp);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.day} ${months[d.month - 1]} ${d.year}, ${two(d.hour)}:${two(d.minute)}';
  }

  /// How much of the key's time is used up, 0..1 (needs the start time "iat" in the answer; else 0).
  double get usedFraction {
    final c = _claims;
    final exp = expiryMs;
    final start = (c?['iat'] as num?)?.toInt() ?? (c?['t'] as num?)?.toInt() ?? 0;
    if (exp <= 0 || start <= 0 || exp <= start) return 0;
    return ((_nowNoWrite() - start) / (exp - start)).clamp(0.0, 1.0);
  }

  /// "VID-7K2P-••••-••••-41TZ"
  String get maskedKey {
    final k = savedKey;
    final parts = k.split('-');
    if (parts.length != 5) return k;
    return '${parts[0]}-${parts[1]}-••••-••••-${parts[4]}';
  }

  static String? extractKey(String text) => _keyRe.firstMatch(text.toUpperCase())?.group(0);
  static String? extractRecovery(String text) => _recRe.firstMatch(text.toUpperCase())?.group(0);

  // ---------- server ----------

  /// key == null re-checks the saved key. Tries a second time when a weak connection dropped.
  Future<ActivateResult> activate(String? key) async {
    final first = await _activateOnce(key);
    if (first is ActivateNetworkError && first.online) {
      await Future.delayed(const Duration(milliseconds: 1500));
      return _activateOnce(key);
    }
    return first;
  }

  Future<ActivateResult> _activateOnce(String? key) async {
    final recheck = key == null;
    final raw = (key ?? savedKey).trim().toUpperCase();
    if (raw.isEmpty) return const ActivateRejected('Paste your license key', code: 'empty');
    final rec = _recRe.firstMatch(raw)?.group(0);
    final k = rec != null ? '' : (_keyRe.firstMatch(raw)?.group(0) ?? raw);
    final nonce = _nonce();
    final body = <String, dynamic>{
      'device': _device,
      'device_name': await Native.deviceName(),
      'v': await Native.versionCode(),
      'a': await Native.sigHash(),
      'nonce': nonce,
      if (rec != null) 'recovery': rec else 'key': k,
      if (recheck) 'recheck': true,
    };
    try {
      final res = await http
          .post(Uri.parse('${Config.licenseServer}/api/activate'),
              headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      Map<String, dynamic> r;
      try {
        r = jsonDecode(res.body) as Map<String, dynamic>;
      } catch (_) {
        return const ActivateRejected('Server error. Please try again in a moment.', code: 'server');
      }
      if (r['ok'] == true) {
        final payload = r['payload'] as String;
        final sig = r['sig'] as String;
        final j = jsonDecode(payload) as Map<String, dynamic>;
        final serverKey = (j['k'] ?? '') as String;
        if (!await Native.verify(payload, sig, Config.licensePublicKey)) {
          return const ActivateRejected('Server error. Please try again in a moment.', code: 'sig');
        }
        if (j['n'] != nonce || j['d'] != _device || (rec == null && serverKey != k)) {
          return const ActivateRejected('Server error. Please try again in a moment.', code: 'sig');
        }
        final t = max(_now(), (j['t'] as num?)?.toInt() ?? 0);
        await _p.setString('key', serverKey);
        await _p.setString('payload', payload);
        await _p.setString('sig', sig);
        await _p.setInt('lastOk', t);
        await _p.setInt('maxSeen', t);
        for (final x in ['lastCode', 'lastMsg', 'lastReq']) {
          await _p.remove(x);
        }
        notifyListeners();
        return const ActivateOk();
      }
      final code = (r['code'] ?? '') as String;
      final msg = (r['error'] ?? 'Rejected') as String;
      final req = (r['req'] ?? '').toString();
      if (_finalCodes.contains(code)) {
        await _p.setString('lastCode', code);
        await _p.setString('lastMsg', msg);
        if (code == 'devices' && req.isNotEmpty) {
          await _p.setString('lastReq', req);
        } else {
          await _p.remove('lastReq');
        }
        if (rec == null) {
          await _p.setString('key', k);
          for (final x in ['payload', 'sig', 'lastOk']) {
            await _p.remove(x);
          }
        }
        notifyListeners();
      }
      return ActivateRejected(msg, code: code, req: req);
    } on SocketException {
      return ActivateNetworkError(await Native.isOnline());
    } on TimeoutException {
      return ActivateNetworkError(await Native.isOnline());
    } on http.ClientException {
      return ActivateNetworkError(await Native.isOnline());
    } catch (_) {
      return const ActivateRejected('App error. Please try again in a moment.', code: 'app');
    }
  }

  /// Removes the key from this phone. Returns true only when it really is gone.
  Future<bool> logout() async {
    try {
      for (final x in ['key', 'payload', 'sig', 'lastOk', 'lastCode', 'lastMsg', 'lastReq']) {
        await _p.remove(x);
      }
      stopWatching();
      notifyListeners();
      return savedKey.isEmpty && await status() == LicenseStatus.none;
    } catch (_) {
      return false;
    }
  }

  // ---------- while the app is open ----------

  /// [onLocked] runs when the key runs out ('expired') or the server says it is dead (its code).
  void startWatching(void Function(String code) onLocked) {
    stopWatching();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      tick.value++;
      if (expiredNow) {
        stopWatching();
        onLocked('expired');
      }
    });
    _rechecker = Timer.periodic(_recheckEvery, (_) async {
      final r = await activate(null);
      if (r is ActivateRejected && (_finalCodes.contains(r.code) || r.code == 'maintenance')) {
        stopWatching();
        onLocked(r.code);
      }
    });
  }

  void stopWatching() {
    _ticker?.cancel();
    _rechecker?.cancel();
    _ticker = null;
    _rechecker = null;
  }

  String _nonce() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}
