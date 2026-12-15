import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/account_api.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'forgot_password_screen.dart';
import 'signup_otp_screen.dart';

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

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pw = _password.text;
    if (email.isEmpty || pw.isEmpty) return _toast(context, 'Enter your email and password.');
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
            builder: (_) => SignupOtpScreen(email: email, onDone: widget.onDone, forLogin: true),
          ));
        }
      }
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted) setState(() => _err = 'Something went wrong. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    setState(() { _googleBusy = true; _err = null; });
    try {
      final g = GoogleSignIn(
        scopes: ['email'],
        serverClientId: '961476612985-o54uvugbjr0br0r349qujg0pgposv0qe.apps.googleusercontent.com',
      );
      final acc = await g.signIn();
      if (acc == null) { setState(() => _googleBusy = false); return; } // user cancelled
      final auth = await acc.authentication;
      final idToken = auth.idToken;
      if (idToken == null) throw AccountError('no_token', "Couldn't get a Google sign-in token. Try again.");
      final trial = await AccountApi.I.loginWithGoogle(idToken);
      if (trial && mounted) _toast(context, '🎉 1 day of Pro activated on this account — enjoy!');
      widget.onDone();
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (e) {
      // Show the real error code so the cause is visible (ApiException: 10 = SHA-1 / package not registered
      // in Google Cloud, 12500 = consent screen / support email, 7 = network, 12501 = cancelled).
      if (mounted) setState(() => _err = "Google sign-in failed: ${e.toString().split('\n').first}");
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: VC.bg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(height: 4),
                const Align(alignment: Alignment.topRight, child: ThemeModeToggle()),
                const SizedBox(height: 10),
                const AppLogo(size: 72),
                const SizedBox(height: 14),
                Text('Zanebot', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: VC.text)),
                const SizedBox(height: 4),
                Text(_creating ? 'Create your account' : 'Log in to continue', style: TextStyle(color: VC.sub, fontSize: 13.5)),
                const SizedBox(height: 28),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.email_rounded, color: VC.green),
                    filled: true,
                    fillColor: VC.card,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: Icon(Icons.lock_rounded, color: VC.green),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: VC.sub),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                    filled: true,
                    fillColor: VC.card,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                if (!_creating)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ForgotPasswordScreen())),
                      child: const Text('Forgot password?'),
                    ),
                  ),
                if (_err != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 6, bottom: 6),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
                    child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5)),
                  ),
                const SizedBox(height: 14),
                GreenButton(_creating ? 'Create account' : 'Log in', busy: _busy, onPressed: _submit),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Divider(color: VC.line)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('or', style: TextStyle(color: VC.sub, fontSize: 12.5))),
                  Expanded(child: Divider(color: VC.line)),
                ]),
                const SizedBox(height: 14),
                SizedBox(
                  height: 54,
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _googleBusy ? null : _google,
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: VC.line),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      backgroundColor: VC.card,
                    ),
                    icon: _googleBusy
                        ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))
                        : const Icon(Icons.g_mobiledata_rounded, size: 28, color: Color(0xFF4285F4)),
                    label: Text('Continue with Google', style: TextStyle(color: VC.text, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(height: 22),
                TextButton(
                  onPressed: () => setState(() { _creating = !_creating; _err = null; }),
                  child: Text(_creating ? 'Already have an account? Log in' : "Don't have an account? Create one"),
                ),
              ]),
            ),
          ),
        ),
      );
}
