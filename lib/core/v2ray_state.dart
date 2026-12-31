import 'package:flutter/foundation.dart';

import 'bot_api.dart';
import 'native.dart';

/// Whether the V2Ray page shows on Home. It follows Shamar's master switch on the server (the admin V2Ray page): off = nobody sees it.
/// Asked once at start and again when the app comes back, so turning it on in the admin shows it to everyone without a new app version.
class V2RayState {
  static final ValueNotifier<bool> on = ValueNotifier<bool>(false);
  static Future<void> refresh() async {
    if (isIos) return;
    try {
      final r = await BotApi.I.v2ray();
      on.value = r['on'] == true;
    } catch (_) {}
  }
}
