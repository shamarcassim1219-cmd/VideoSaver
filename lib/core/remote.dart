import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'native.dart';

/// Settings the admin sets in MS Admin: app stop, parts turned off, ads, banned phone, oldest allowed version.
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
      ads = (j['ads'] as Map?)?.cast<String, dynamic>() ?? {};
      loaded = true;
      notifyListeners();
    } catch (_) {
      // offline or server error: keep what we had
    }
  }

  /// Checks again every 2 minutes while the app is open.
  void startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => refresh());
  }

  void stopPolling() {
    _timer?.cancel();
    _timer = null;
  }
}
