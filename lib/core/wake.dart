import 'package:flutter/foundation.dart';

/// The app came back to the front, or the phone has another line now (Wi-Fi, a VPN, Airplane mode off again): requests that are still
/// waiting on the old one get no answer any more. Whoever keeps one open asks again at once.
class Wake {
  Wake._();
  static final tick = ValueNotifier<int>(0);
  static DateTime _at = DateTime(2000);
  static void now() {
    final t = DateTime.now();
    if (t.difference(_at).inMilliseconds < 1200) return;
    _at = t;
    tick.value++;
  }
}
