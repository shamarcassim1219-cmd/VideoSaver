import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';
import 'config.dart';
import 'ios_gate.dart';
import 'native.dart';
import 'session.dart';

class AccountError implements Exception {
  final String code;
  final String message;

  /// Seconds to wait before a new code can be requested (codes 'locked' and 'wait'), otherwise 0.
  final int wait;
  AccountError(this.code, this.message, {this.wait = 0});
  @override
  String toString() => message;
}

/// The password (or Google) was right, but another device is logged in: it has to accept first, or the link in the email.
class LoginWait implements Exception {
  final String poll; // the secret this phone asks with
  final bool byEmail; // false = waiting for the other device
  final int left; // seconds until this step ends
  final int againIn; // seconds until the email may be sent again
  final String email; // hidden letters: ni••••@gmail.com
  final bool failed; // the email could not be sent
  const LoginWait({required this.poll, required this.byEmail, required this.left, this.againIn = 0, this.email = '', this.failed = false});
  static LoginWait of(Map<String, dynamic> j, String poll) => LoginWait(
        poll: poll,
        byEmail: j['wait'] == 'email',
        left: ((j['left'] as num?) ?? 0).toInt(),
        againIn: ((j['againIn'] as num?) ?? 0).toInt(),
        email: (j['email'] ?? '').toString(),
        failed: j['emailFailed'] == true,
      );
}

/// Email/password + Google account: separate from the WhatsApp bot number in bot_api.dart.
class AccountApi {
  AccountApi._();
  /// Logged out by hand: the accounts of the phone do not come up by themselves right after it.
  static bool quietLogin = false;
  static final AccountApi I = AccountApi._();

  late SharedPreferences _p;
  String _sig = '';

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    try { _sig = await Native.sigHash(); } catch (_) { _sig = ''; }
  }

  String get token => _p.getString('accountToken') ?? '';
  String get email => _p.getString('accountEmail') ?? '';
  String get tier => _p.getString('accountTier') ?? ''; // '', 'pro', 'premium'
  String get provider => _p.getString('accountProvider') ?? 'password';
  bool get loggedIn => token.isNotEmpty && email.isNotEmpty;
  bool get isPro => tier.isNotEmpty; // 'pro' or 'premium' (includes an active signup trial)

  /// Which device this is, for the window on the other one. "ask" = this app has the waiting page and that window.
  Future<Map<String, dynamic>> _me() async {
    var name = '';
    try {
      name = await Native.deviceName();
    } catch (_) {}
    return {'ask': 1, 'name': name};
  }

  // ---- log in on one device at a time ----
  static const _waitKey = 'loginWait';

  /// How the log in stands now. null = this phone is in. Throws [AccountError] 'declined', 'denied_today' or 'gone'.
  Future<LoginWait?> waitLogin(LoginWait w, {bool again = false}) async {
    final d = await _call('/api/account/login/wait', body: {'poll': w.poll, if (again) 'again': true}, mailOk: true).onError<AccountError>((e, st) async {
      if (const ['declined', 'denied_today', 'gone'].contains(e.code)) await _p.remove(_waitKey);
      throw e;
    });
    if ((d['accountToken'] ?? '').toString().isNotEmpty) {
      await _saveSession(d);
      return null;
    }
    return LoginWait.of(d, w.poll);
  }

  Future<void> cancelLogin(LoginWait w) async {
    await _p.remove(_waitKey);
    try {
      await _call('/api/account/login/cancel', body: {'poll': w.poll});
    } catch (_) {}
  }

  /// The phone closed the app while the person was in the email app: the log in goes on where it was.
  LoginWait? get openWait {
    final v = (_p.getString(_waitKey) ?? '').split('|');
    final at = v.length == 2 ? int.tryParse(v[1]) ?? 0 : 0;
    if (loggedIn || DateTime.now().millisecondsSinceEpoch - at > 18 * 60000) return null;
    return LoginWait(poll: v[0], byEmail: true, left: 900, againIn: 60, email: '…');
  }

  /// {id, label} of a device that wants to log in with this account now, null = nobody.
  Future<Map<String, dynamic>?> asks() async => ((await _call('/api/account/asks', body: await _me()))['ask'] as Map?)?.cast<String, dynamic>();
  Future<void> answerAsk(String id, bool yes) => _call('/api/account/answer', body: {'id': id, 'yes': yes});

  Future<void> _saveSession(Map<String, dynamic> d) async {
    if (d['wait'] is String) {
      final w = LoginWait.of(d, (d['poll'] ?? '').toString());
      await _p.setString(_waitKey, '${w.poll}|${DateTime.now().millisecondsSinceEpoch}');
      throw w;
    }
    await _p.remove(_waitKey);
    final acc = (d['account'] as Map?) ?? {};
    final mail = (acc['email'] ?? '').toString();
    if (email.isNotEmpty && email != mail) await BotApi.I.forgetAccount();
    await _p.setString('accountToken', (d['accountToken'] ?? '').toString());
    await _p.setString('accountEmail', (acc['email'] ?? '').toString());
    await _p.setString('accountTier', (acc['tier'] ?? '').toString());
    await _p.setString('accountProvider', (acc['provider'] ?? 'password').toString());
    await BotApi.I.refreshDevicePro(); // the Pro time and the number of this account, before the first page opens
  }

  Future<void> logout() async {
    await _p.remove('accountToken');
    await _p.remove('accountEmail');
    await _p.remove('accountTier');
    await _p.remove('accountProvider');
    // Pro, the wallet and the linked bots belong to the account: this phone has none of them now
    await BotApi.I.forgetAccount();
  }

  /// Log out on the SERVER first. Only when the server answers OK is the phone's own session cleared,
  /// so "logged out" always means logged out everywhere. Throws [AccountError] (and keeps the session)
  /// when the server can't be reached.
  /// A linked bot has to be unlinked first: the server refuses with the code 'bot_linked'.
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
        if (_sig.isNotEmpty) 'x-sig': _sig,
        ...IosGate.headers,
        if (token.isNotEmpty) 'x-account-token': token,
      };

  Future<Map<String, dynamic>> _call(String path, {Map<String, dynamic>? body, bool again = false, bool mailOk = false}) async {
    await IosGate.ensure();
    final http.Response r;
    // every account call carries this phone's id, so a Pro notice can reach this phone even with no WhatsApp number linked
    if (body != null && !body.containsKey('device')) {
      try {
        body = {...body, 'device': await Native.deviceId()};
      } catch (_) {}
    }
    try {
      final u = Uri.parse('${Config.botServer}$path');
      r = await (body == null ? http.get(u, headers: _headers) : http.post(u, headers: _headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw AccountError('net', 'Something went wrong. Please try again.');
    }
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      throw AccountError('server', 'Server error (${r.statusCode}). Please try again in a moment.');
    }
    if (j['error'] == 'ios_ticket' && !again) {
      await IosGate.ensure(force: true);
      return _call(path, body: body, again: true, mailOk: mailOk);
    }
    serverSaid(j);
    if (j['error'] != null) throw AccountError(j['error'].toString(), (j['message'] ?? 'Something went wrong. Try again.').toString(), wait: ((j['wait'] as num?) ?? 0).toInt());
    // The server answers ok:true here even when it could not actually email the code (so a working
    // email, once configured, degrading doesn't just silently strand the user on "check your email").
    if (j['emailFailed'] == true && !mailOk && j['wait'] == null) {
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
  /// Is there an account with this email? null = could not find out.
  Future<({bool exists, bool google})?> exists(String email) async {
    try {
      final d = await _call('/api/account/exists', body: {'email': email, 'device': await Native.deviceId()});
      return (exists: d['exists'] == true, google: d['google'] == true);
    } catch (_) {
      return null;
    }
  }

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
    final d = await _call('/api/account/signup/verify', body: {'email': email, 'code': code, ...await _me()});
    await _saveSession(d);
    return d['trial'] == true;
  }

  /// Step 1 of log in: checks the password and emails a 6-digit code. No session is saved yet.
  Future<void> loginStart(String email, String password) =>
      _me().then((me) => _call('/api/account/login/start', body: {'email': email, 'password': password, ...me}));

  Future<void> loginResend(String email) => _call('/api/account/login/resend', body: {'email': email});

  /// Step 2 of log in: the emailed code gives the session.
  Future<void> loginVerify(String email, String code) async {
    final d = await _call('/api/account/login/verify', body: {'email': email, 'code': code, ...await _me()});
    await _saveSession(d);
  }

  /// [idToken] is the Google ID token from google_sign_in. Server verifies it against GOOGLE_CLIENT_ID.
  /// Returns true if this device just got its one-time free 1-day Pro trial (new account only).
  Future<bool> loginWithGoogle(String idToken) async {
    final d = await _call('/api/account/google', body: {
      'idToken': idToken,
      ...await _me(),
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

  // ---- forgot password (OTP) ----
  Future<void> forgotStart(String email) => _call('/api/account/forgot/start', body: {'email': email});
  Future<String> forgotVerify(String email, String code) async {
    final d = await _call('/api/account/forgot/verify', body: {'email': email, 'code': code});
    return (d['resetToken'] ?? '').toString();
  }

  Future<void> forgotReset(String email, String resetToken, String newPassword) async {
    final d = await _call('/api/account/forgot/reset', body: {'email': email, 'resetToken': resetToken, 'newPassword': newPassword, ...await _me()});
    await _saveSession(d);
  }
}
