import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';
import 'config.dart';
import 'native.dart';

class AccountError implements Exception {
  final String code;
  final String message;

  /// Seconds to wait before a new code can be requested (codes 'locked' and 'wait'), otherwise 0.
  final int wait;
  AccountError(this.code, this.message, {this.wait = 0});
  @override
  String toString() => message;
}

/// Email/password + Google account: separate from the WhatsApp bot number in bot_api.dart.
class AccountApi {
  AccountApi._();
  static final AccountApi I = AccountApi._();

  late SharedPreferences _p;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
  }

  String get token => _p.getString('accountToken') ?? '';
  String get email => _p.getString('accountEmail') ?? '';
  String get tier => _p.getString('accountTier') ?? ''; // '', 'pro', 'premium'
  String get provider => _p.getString('accountProvider') ?? 'password';
  bool get loggedIn => token.isNotEmpty && email.isNotEmpty;
  bool get isPro => tier.isNotEmpty; // 'pro' or 'premium' (includes an active signup trial)

  Future<void> _saveSession(Map<String, dynamic> d) async {
    final acc = (d['account'] as Map?) ?? {};
    await _p.setString('accountToken', (d['accountToken'] ?? '').toString());
    await _p.setString('accountEmail', (acc['email'] ?? '').toString());
    await _p.setString('accountTier', (acc['tier'] ?? '').toString());
    await _p.setString('accountProvider', (acc['provider'] ?? 'password').toString());
  }

  Future<void> logout() async {
    await _p.remove('accountToken');
    await _p.remove('accountEmail');
    await _p.remove('accountTier');
    await _p.remove('accountProvider');
  }

  /// Log out on the SERVER first. Only when the server answers OK is the phone's own session cleared,
  /// so "logged out" always means logged out everywhere. Throws [AccountError] (and keeps the session)
  /// when the server can't be reached.
  Future<void> logoutServer() async {
    if (token.isNotEmpty) {
      await _call('/api/account/logout', body: {});
    }
    await logout();
  }

  /// Sends one test push to this phone through the server + Firebase. Throws [AccountError] with a plain reason.
  Future<void> pushTest() async {
    await _call('/api/push/test', body: {'device': await Native.deviceId()});
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'x-app-key': Config.botAppKey,
        if (token.isNotEmpty) 'x-account-token': token,
      };

  Future<Map<String, dynamic>> _call(String path, {Map<String, dynamic>? body}) async {
    final http.Response r;
    try {
      final u = Uri.parse('${Config.botServer}$path');
      r = await (body == null ? http.get(u, headers: _headers) : http.post(u, headers: _headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw AccountError('net', 'No internet, or the server is not reachable. Try again.');
    }
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      throw AccountError('server', 'Server error (${r.statusCode}). Please try again in a moment.');
    }
    if (j['error'] != null) throw AccountError(j['error'].toString(), (j['message'] ?? 'Something went wrong. Try again.').toString(), wait: ((j['wait'] as num?) ?? 0).toInt());
    // The server answers ok:true here even when it could not actually email the code (so a working
    // email, once configured, degrading doesn't just silently strand the user on "check your email").
    if (j['emailFailed'] == true) {
      throw AccountError('email_failed', (j['message'] ?? 'Could not send the email right now. Try again in a moment.').toString());
    }
    return j;
  }

  /// Returns true if the new account was just given its one-time free 1-day Pro trial.
  Future<bool> register(String email, String password) async {
    final d = await _call('/api/account/register', body: {
      'email': email,
      'password': password,
      'device': await Native.deviceId(),
      'number': BotApi.I.number,
    });
    await _saveSession(d);
    return d['trial'] == true;
  }

  // ---- sign-up with a 6-digit email code (the "Create account" flow) ----
  /// Sends the signup OTP. Does NOT create the account yet or save a session — call
  /// [signupVerify] with the code the user receives to actually create it.
  Future<void> signupStart(String email, String password) async {
    await _call('/api/account/signup/start', body: {
      'email': email,
      'password': password,
      'device': await Native.deviceId(),
      'number': BotApi.I.number,
    });
  }

  Future<void> signupResend(String email) => _call('/api/account/signup/resend', body: {'email': email});

  /// Verifies the code and actually creates the account. Returns true if the one-time free
  /// 1-day Pro trial was granted.
  Future<bool> signupVerify(String email, String code) async {
    final d = await _call('/api/account/signup/verify', body: {'email': email, 'code': code});
    await _saveSession(d);
    return d['trial'] == true;
  }

  /// Step 1 of log in: checks the password and emails a 6-digit code. No session is saved yet.
  Future<void> loginStart(String email, String password) =>
      _call('/api/account/login/start', body: {'email': email, 'password': password});

  Future<void> loginResend(String email) => _call('/api/account/login/resend', body: {'email': email});

  /// Step 2 of log in: the emailed code gives the session.
  Future<void> loginVerify(String email, String code) async {
    final d = await _call('/api/account/login/verify', body: {'email': email, 'code': code});
    await _saveSession(d);
  }

  /// [idToken] is the Google ID token from google_sign_in. Server verifies it against GOOGLE_CLIENT_ID.
  /// Returns true if this device just got its one-time free 1-day Pro trial (new account only).
  Future<bool> loginWithGoogle(String idToken) async {
    final d = await _call('/api/account/google', body: {
      'idToken': idToken,
      'device': await Native.deviceId(),
      'number': BotApi.I.number,
    });
    await _saveSession(d);
    return d['trial'] == true;
  }

  Future<void> refreshMe() async {
    final Map<String, dynamic> d;
    try {
      d = await _call('/api/account/me', body: {});
    } on AccountError catch (e) {
      if (e.code == 'bad_token') await _p.setString('accountTier', ''); // account gone or logged out: never keep an old "pro"
      rethrow;
    }
    final acc = (d['account'] as Map?) ?? {};
    await _p.setString('accountTier', (acc['tier'] ?? '').toString());
  }

  Future<void> changePassword(String oldPassword, String newPassword) =>
      _call('/api/account/change-password', body: {'oldPassword': oldPassword, 'newPassword': newPassword});

  /// Deletes the account on the SERVER first; the phone only forgets the session once the server says it is deleted.
  /// Password accounts send the password, Google accounts send [confirm] = the typed word DELETE.
  /// Throws [AccountError] (wrong password, network...) and then NOTHING was deleted.
  Future<void> deleteAccount({String password = '', String confirm = ''}) async {
    final d = await _call('/api/account/delete', body: {'password': password, 'confirm': confirm});
    if (d['deleted'] != true) throw AccountError('not_deleted', 'The account was not deleted. Try again.');
    await logout();
  }

  // ---- session idle expiry ----
  /// The login lasts only while the app is used: away from the app (closed or in the background) for longer than
  /// this and the next open starts at the log in screen.
  static const idleLimit = Duration(minutes: 1);
  int get _lastActive => _p.getInt('accountLastActive') ?? 0;

  /// "The app is being used right now": called every few seconds while it is on screen, and when it goes to the background.
  Future<void> touch() => _p.setInt('accountLastActive', DateTime.now().millisecondsSinceEpoch);

  /// If the person was away longer than [idleLimit], ends the session (phone first, then the server in the
  /// background) and returns true: the caller must show the log in screen.
  Future<bool> expireIfIdle() async {
    if (!loggedIn) return false;
    final last = _lastActive;
    if (last == 0) { await touch(); return false; } // first run of this build: start the clock
    if (DateTime.now().millisecondsSinceEpoch - last <= idleLimit.inMilliseconds) return false;
    final t = token;
    await logout();
    _revoke(t); // not awaited: the person must not wait for the network
    return true;
  }

  Future<void> _revoke(String t) async {
    if (t.isEmpty) return;
    try {
      await http
          .post(Uri.parse('${Config.botServer}/api/account/logout'),
              headers: {'Content-Type': 'application/json', 'x-app-key': Config.botAppKey, 'x-account-token': t}, body: '{}')
          .timeout(const Duration(seconds: 10));
    } catch (_) {/* offline: the phone already forgot it */}
  }

  // ---- forgot password (OTP) ----
  Future<void> forgotStart(String email) => _call('/api/account/forgot/start', body: {'email': email});
  Future<String> forgotVerify(String email, String code) async {
    final d = await _call('/api/account/forgot/verify', body: {'email': email, 'code': code});
    return (d['resetToken'] ?? '').toString();
  }

  Future<void> forgotReset(String email, String resetToken, String newPassword) async {
    final d = await _call('/api/account/forgot/reset', body: {'email': email, 'resetToken': resetToken, 'newPassword': newPassword});
    await _saveSession(d);
  }
}
