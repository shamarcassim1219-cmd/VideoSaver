import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'native.dart';

/// iPhone only (on Android everything here does nothing).
///
/// An .ipa has no APK signature, so the bot server knows an iPhone by a key that never leaves the phone's keychain:
/// a request signed with that key gets a ticket for some hours, and every other request carries the ticket.
class IosGate {
  static String _ticket = '';
  static DateTime _renew = DateTime.fromMillisecondsSinceEpoch(0);
  static Future<void>? _running;

  static Map<String, String> get headers => _ticket.isEmpty ? const {} : {'x-ios': _ticket};

  static String _nonce() {
    final r = Random.secure();
    return List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Makes sure there is a good ticket. Never throws: without a ticket the server answers with its own message.
  static Future<void> ensure({bool force = false}) {
    if (!isIos || (!force && _ticket.isNotEmpty && DateTime.now().isBefore(_renew))) return Future.value();
    return _running ??= _hello().whenComplete(() => _running = null);
  }

  static Future<void> _hello() async {
    var skew = 0; // the server's clock minus the phone's
    for (var i = 0; i < 2; i++) {
      try {
        final at = DateTime.now().millisecondsSinceEpoch + skew, nonce = _nonce();
        final s = await Native.iosSign('zanebot-ios|$at|$nonce');
        final r = await http
            .post(Uri.parse('${Config.botServer}/api/ios/hello'),
                headers: const {'Content-Type': 'application/json'}, body: jsonEncode({'pub': s['pub'], 'sig': s['sig'], 'at': at, 'nonce': nonce}))
            .timeout(const Duration(seconds: 15));
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        if (j['ticket'] is String) {
          _ticket = j['ticket'] as String;
          // by the phone's own running time, so a wrong clock does not matter
          final left = (j['until'] as num).toInt() - (j['now'] as num).toInt();
          _renew = DateTime.now().add(Duration(milliseconds: left ~/ 2));
          return;
        }
        if (j['error'] != 'clock' || j['now'] is! num) return;
        skew = (j['now'] as num).toInt() - DateTime.now().millisecondsSinceEpoch;
      } catch (_) {
        return;
      }
    }
  }

  /// {on, message, minBuild}: set in Shamar > Bots.
  static Future<Map<String, dynamic>?> config() async {
    try {
      final r = await http.get(Uri.parse('${Config.botServer}/api/ios/config')).timeout(const Duration(seconds: 12));
      return r.statusCode == 200 ? jsonDecode(r.body) as Map<String, dynamic> : null;
    } catch (_) {
      return null;
    }
  }

  /// Google login in Apple's own login window. Returns the Google ID token, or null when the person closed the window.
  /// The answer comes back through zanebot.online/app, which hands it to this app.
  static Future<String?> google() async {
    final state = 'ios-${_nonce()}', nonce = _nonce();
    final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': Config.googleClientId,
      'redirect_uri': 'https://zanebot.online/app',
      'response_type': 'id_token',
      'scope': 'openid email',
      'prompt': 'select_account',
      'state': state,
      'nonce': nonce,
    });
    final back = await Native.iosLogin(url.toString());
    if (back.isEmpty) return null;
    final q = Uri.parse(back).queryParameters;
    final token = q['id_token'] ?? '';
    if (q['state'] != state || token.split('.').length != 3) throw Exception(q['error'] ?? 'no answer');
    final body = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1])))) as Map;
    if (body['nonce'] != nonce) throw Exception('wrong answer');
    return token;
  }
}
