import 'dart:async';

import 'package:flutter/material.dart';

import '../core/z_logo.dart';
import '../core/christmas.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/account_api.dart';
import '../core/config.dart';
import '../core/ios_gate.dart';
import '../core/native.dart';
import '../core/nav.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'forgot_password_screen.dart';
import 'login_wait_screen.dart';
import 'signup_otp_screen.dart';
import '../core/lang.dart';

// Keep this in step with pubspec.yaml's version name on every bump.

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// First screen: logo on top, email + password, "Forgot password?", "Continue with Google",
/// and a toggle at the bottom between "Log in" and "Create account".
class AuthScreen extends StatefulWidget {
  final VoidCallback onDone;
  const AuthScreen({super.key, required this.onDone});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false; // false = log in, true = create account
  bool _busy = false;
  bool _googleBusy = false;
  bool _obscure = true;
  String? _err;
  Timer? _ask;
  String _asked = ''; // the email [_has] is about
  ({bool exists, bool google})? _has;

  /// The email is typed: does it have an account?
  void _typed(String v) {
    _ask?.cancel();
    final e = v.trim().toLowerCase();
    if (_has != null && e != _asked) setState(() => _has = null);
    if (e == _asked && _has != null || !RegExp(r'^[^\s@]+@[^\s@]+\.[a-z]{2,}$').hasMatch(e)) return;
    _ask = Timer(const Duration(milliseconds: 600), () async {
      final r = await AccountApi.I.exists(e);
      if (!mounted || r == null || _email.text.trim().toLowerCase() != e) return;
      setState(() {
        _asked = e;
        _has = r;
      });
    });
  }

  /// Small line under the email: green when it fits the page, with a way to the other page when it does not.
  Widget _emailNote() {
    final h = _has;
    if (h == null) return const SizedBox(width: double.infinity);
    final fits = h.exists != _creating;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(children: [
        Icon(h.exists ? Icons.check_circle_rounded : Icons.person_off_rounded, size: 18, color: fits ? VC.green : const Color(0xFFD08A1D)),
        const SizedBox(width: 8),
        Expanded(child: Text(h.exists ? tx(h.google && !_creating ? 'This is a Google account' : 'This email has an account') : _creating ? tx('This email is free') : tx('No account with this email'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: VC.text))),
        if (!fits)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _creating = !_creating;
              _err = null;
            }),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: Text(_creating ? tx('Log in') : tx('Create account'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: VC.green))),
          ),
      ]),
    );
  }

  @override
  void initState() {
    super.initState();
    if (loginNote.isNotEmpty) {
      _err = tx(loginNote); // why this phone was logged out
      loginNote = '';
    }
    final w = AccountApi.I.openWait;
    if (w != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _waitFor(w));
    } else if (_err == null) {
      _offer();
    }
  }

  /// Another device has to accept (or the link in the email): a page of its own, which comes back with the reason when it did not work.
  Future<void> _waitFor(LoginWait w) async {
    if (!mounted) return;
    final why = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => LoginWaitScreen(wait: w, onDone: widget.onDone)));
    if (mounted) setState(() => _err = why == null ? null : tx(why));
  }

  @override
  void dispose() {
    _ask?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pw = _password.text;
    if (email.isEmpty || pw.isEmpty) return _toast(context, tx('Enter your email and password.'));
    setState(() { _busy = true; _err = null; });
    try {
      if (_creating) {
        // nothing is created yet: a 6-digit code goes to this email, and the account is
        // actually made only once that code is verified (see SignupOtpScreen).
        await AccountApi.I.signupStart(email, pw);
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SignupOtpScreen(email: email, onDone: widget.onDone),
          ));
        }
      } else {
        // password is right -> a 6-digit code is emailed; the session starts only after the code is entered
        await AccountApi.I.loginStart(email, pw);
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SignupOtpScreen(email: email, onDone: widget.onDone, forLogin: true, onWait: _waitFor),
          ));
        }
      }
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = tx(e.message));
    } catch (_) {
      if (mounted) setState(() => _err = tx('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static Future<void>? _ready; // the plugin is started once
  static bool _offered = false; // the sheet came up by itself: once while the app runs

  /// The accounts of the phone in a sheet from below. Null = the person closed it, or there is nothing to choose.
  Future<GoogleSignInAccount?> _pickGoogle(bool byItself) async {
    final g = GoogleSignIn.instance;
    await (_ready ??= g.initialize(serverClientId: Config.googleClientId));
    final t = DateTime.now();
    try {
      final acc = await g.attemptLightweightAuthentication(reportAllExceptions: true);
      if (acc != null) return acc;
    } on GoogleSignInException catch (e) {
      // closed by the person. Google also answers so at once, without showing anything, when it was closed a few times before.
      if (e.code == GoogleSignInExceptionCode.canceled && DateTime.now().difference(t).inMilliseconds > 900) return null;
    }
    if (byItself) return null;
    // no account on the phone yet, or the sheet does not come: Google's own page
    try {
      return await g.authenticate(scopeHint: const ['email']);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  /// The sheet comes up by itself when the log in page opens.
  Future<void> _offer() async {
    if (isIos || _offered || AccountApi.quietLogin || Config.googleClientId.isEmpty) return;
    _offered = true;
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted || _busy || _googleBusy || _email.text.isNotEmpty || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    await _google(byItself: true);
  }

  Future<void> _google({bool byItself = false}) async {
    setState(() { _googleBusy = true; _err = null; });
    try {
      if (isIos) {
        final token = await IosGate.google();
        if (token == null) return; // closed the window (finally switches the button back on)
        final trial = await AccountApi.I.loginWithGoogle(token);
        if (trial && mounted) _toast(context, tx('🎉 1 day of Pro activated on this account — enjoy!'));
        widget.onDone();
        return;
      }
      final acc = await _pickGoogle(byItself);
      if (acc == null) return; // closed (finally switches the button back on)
      final idToken = acc.authentication.idToken;
      if (idToken == null) throw AccountError('no_token', tx("Couldn't get a Google sign-in token. Try again."));
      final trial = await AccountApi.I.loginWithGoogle(idToken);
      if (trial && mounted) _toast(context, tx('🎉 1 day of Pro activated on this account — enjoy!'));
      // onDone swaps the route through the global navKey, so it is safe even if this screen is already gone
      widget.onDone();
    } on LoginWait catch (w) {
      _waitFor(w);
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = tx(e.message));
    } catch (e) {
      // Show the real error code so the cause is visible (ApiException: 10 = SHA-1 / package not registered
      // in Google Cloud, 12500 = consent screen / support email, 7 = network, 12501 = cancelled).
      if (mounted && !byItself) setState(() => _err = '${tx('Google sign-in failed')}: ${e.toString().split('\n').first}');
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  InputDecoration _dec(String label, IconData icon, {Widget? suffix}) {
    OutlineInputBorder b(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: VC.green),
      suffixIcon: suffix,
      filled: true,
      fillColor: VC.card,
      border: b(VC.line),
      enabledBorder: b(VC.line),
      focusedBorder: b(VC.green, 1.6),
    );
  }

  /// Dark pill button (Green Hero style).
  Widget _pill(String label, {required bool busy, required VoidCallback? onPressed}) => SizedBox(
        height: 56,
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: VC.dark ? VC.green : VC.logo,
            foregroundColor: VC.dark ? VC.bg : Colors.white,
            shape: const StadiumBorder(),
            textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
          ),
          onPressed: busy ? null : onPressed,
          child: busy
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: VC.dark ? VC.bg : Colors.white))
              : Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) => SnowOver(
        child: Scaffold(
        body: Container(
          alignment: Alignment.topCenter,
          child: SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 30, 28, 18),
                child: Stack(children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      const ZTile(size: 76),
                      const SizedBox(height: 18),
                      Text(Config.appName, style: TextStyle(color: VC.text, fontSize: 38, fontWeight: FontWeight.w700, letterSpacing: -1)),
                      Text(_creating ? tx('Create your account') : tx('Log in to continue'), style: TextStyle(color: VC.sub, fontSize: 16.5)),
                    ]),
                  ),
                ]),
              ),
              Expanded(
                child: SizedBox(
                  width: double.infinity,
                  child: Column(children: [
                    Expanded(child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
                    child: Column(children: [
                      const Align(alignment: Alignment.centerRight, child: ThemeModeToggle()),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        onChanged: _typed,
                        decoration: _dec(tx('Email'), Icons.email_rounded),
                      ),
                      AnimatedSize(duration: const Duration(milliseconds: 220), alignment: Alignment.topCenter, child: _emailNote()),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        obscureText: _obscure,
                        decoration: _dec(tx('Password'), Icons.lock_rounded,
                            suffix: IconButton(
                              icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: VC.sub),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            )),
                      ),
                      if (!_creating)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(onDone: widget.onDone))),
                            child: Text(tx('Forgot password?')),
                          ),
                        ),
                      if (_err != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 6, bottom: 6),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(14)),
                          child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5)),
                        ),
                      const SizedBox(height: 12),
                      _pill(_creating ? tx('Create account') : tx('Log in'), busy: _busy, onPressed: _submit),
                      const SizedBox(height: 16),
                      Row(children: [
                        Expanded(child: Divider(color: VC.line)),
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('or', style: TextStyle(color: VC.sub, fontSize: 12.5))),
                        Expanded(child: Divider(color: VC.line)),
                      ]),
                      const SizedBox(height: 16),
                      // only Google's own "G" in a small round button; screen readers still say what it does
                      Semantics(
                        button: true,
                        label: tx('Continue with Google'),
                        excludeSemantics: true,
                        child: Material(
                          color: Colors.white,
                          shape: CircleBorder(side: BorderSide(color: VC.line)),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _googleBusy ? null : () => _google(),
                            child: SizedBox(
                              width: 54,
                              height: 54,
                              child: Center(
                                child: _googleBusy
                                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))
                                    : Image.asset('assets/google.png', width: 26, height: 26),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      TextButton(
                        onPressed: () => setState(() { _creating = !_creating; _err = null; }),
                        child: Text(_creating ? tx('Already have an account? Log in') : tx("Don't have an account? Create one")),
                      ),
                    ]),
                  )),
                    // app version, small and quiet at the very bottom
                    Padding(
                      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewPadding.bottom + 12, top: 4),
                      child: Text('v${Config.appVersion}',
                          style: TextStyle(color: VC.sub.withAlpha(150), fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: 0.6)),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ));
}
