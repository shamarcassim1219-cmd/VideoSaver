import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'native.dart';

/// The secret key of this phone. The phone id is only a name (it is shown in the app and sent to support); the bot server
/// opens the wallet, orders, payments, help chat, gifts, invites and rewards only for the id TOGETHER with this key.
/// Made once on the first start and kept in the app's private storage, so uninstalling removes it. After installing
/// again the server accepts the new key when the same email logs in, or after "Reset phone" in Shamar.
class DeviceKey {
  static String _id = '';
  static String _key = '';
  static Future<void>? _ready;

  static Future<void> init() => _ready ??= _load();

  static Future<void> _load() async {
    _id = await Native.deviceId();
    final p = await SharedPreferences.getInstance();
    var k = p.getString('deviceKey') ?? '';
    if (k.length != 64) {
      final r = Random.secure();
      k = List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await p.setString('deviceKey', k);
    }
    _key = k;
  }

  /// Only for requests to our own bot server.
  static Map<String, String> get headers => _id.isEmpty || _key.isEmpty ? const {} : {'x-device': _id, 'x-dev-key': _key};
}
