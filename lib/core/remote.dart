import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'account_api.dart';
import 'bot_api.dart';
import 'config.dart';
import 'ios_gate.dart';
import 'game_mode.dart';
import 'native.dart';
import 'nav.dart';
import '../screens/blocked_screen.dart';

/// Settings the admin sets in Shamar: app stop, parts turned off, ads, banned phone, oldest allowed version.
class Remote extends ChangeNotifier {
  Remote._();
  static final Remote I = Remote._();

  bool loaded = false;
  bool stop = false;
  String stopMsg = '';
  bool banned = false;
  int minVersion = 0;
  Set<String> toolsOff = {};
  Map<String, dynamic> ads = {};
  Timer? _timer;

  bool isOff(String tool) => toolsOff.contains(tool);

  /// Reads the settings. Keeps the last known ones when the server cannot be reached.
  Future<void> refresh() async {
    // the iPhone app has its own switch, message and oldest build (Android's version codes mean nothing here)
    final own = isIos ? await IosGate.config() : null;
    try {
      final dev = await Native.deviceId();
      final r = await http
          .get(Uri.parse('${Config.licenseServer}/api/config?device=${Uri.encodeQueryComponent(dev)}'))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      stop = j['stop'] == true;
      stopMsg = (j['stop_msg'] ?? '').toString();
      banned = j['banned'] == true;
      minVersion = (j['min_v'] as num?)?.toInt() ?? 0;
      toolsOff = ((j['tools_off'] as List?) ?? const []).map((e) => e.toString()).toSet();
      if (isIos) {
        minVersion = (own?['minBuild'] as num?)?.toInt() ?? 0;
        if (own?['on'] == false && !stop) {
          stop = true;
          stopMsg = (own?['message'] ?? '').toString();
        }
      }
      ads = (j['ads'] as Map?)?.cast<String, dynamic>() ?? {};
      loaded = true;
      if (stop && !appBlocked && _timer != null) blockApp(BlockKind.stopped, message: stopMsg);
      notifyListeners();
    } catch (_) {
      // offline or server error: keep what we had
    }
  }

  /// Another part changed what is shown.
  void poke() => notifyListeners();

  /// Checks again every minute while the app is open.
  void startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      refresh();
      GameMode.rules();
      _here();
    });
    _here();
    GameMode.rules();
  }

  void _here({bool off = false}) {
    if (AccountApi.I.loggedIn) BotApi.I.here(off: off).catchError((_) {});
  }

  void stopPolling() {
    if (_timer != null) _here(off: true);
    _timer?.cancel();
    _timer = null;
  }
}
