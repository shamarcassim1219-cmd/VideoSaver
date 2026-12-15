import 'dart:async';

import 'package:flutter/material.dart';

import '../core/account_api.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'auth_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

const _resendWait = 60; // seconds

/// Shown right after "Create account": a 6-digit code was emailed to [email] (see
/// /api/account/signup/start on the server). Entering it here is what actually creates the
/// account (see /api/account/signup/verify) — nothing is created until this step succeeds.
class SignupOtpScreen extends StatefulWidget {
  final String email;
  final VoidCallback onDone;
  /// true = this is the second step of Log in (not Create account)
  final bool forLogin;
  const SignupOtpScreen({super.key, required this.email, required this.onDone, this.forLogin = false});
  @override
  State<SignupOtpScreen> createState() => _SignupOtpScreenState();
}

class _SignupOtpScreenState extends State<SignupOtpScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _err;
  int _resendIn = _resendWait;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _resendIn = _resendWait);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_resendIn <= 1) {
        t.cancel();
        setState(() => _resendIn = 0);
      } else {
        setState(() => _resendIn--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _resend() async {
    if (_resendIn > 0 || _busy) return;
    setState(() { _busy = true; _err = null; });
    try {
      await (widget.forLogin ? AccountApi.I.loginResend(widget.email) : AccountApi.I.signupResend(widget.email));
      if (mounted) _toast(context, 'Code sent again.');
      _startCountdown();
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length < 4) return _toast(context, 'Enter the code from your email.');
    setState(() { _busy = true; _err = null; });
    try {
      if (widget.forLogin) {
        await AccountApi.I.loginVerify(widget.email, code);
        if (mounted) {
          // back to the root, then into the app
          Navigator.of(context).popUntil((r) => r.isFirst);
          widget.onDone();
        }
        return;
      }
      final trial = await AccountApi.I.signupVerify(widget.email, code);
      // The account now exists, but we don't auto-enter the app with it — send the user back
      // to a fresh Login screen so they log in with the account they just created.
      await AccountApi.I.logout();
      if (mounted) {
        _toast(context, trial
            ? '🎉 Account created! 1 day of Pro activated — log in to continue.'
            : 'Account created successfully! Please log in.');
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => AuthScreen(onDone: widget.onDone)),
          (r) => false,
        );
      }
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: VC.bg,
        appBar: AppBar(backgroundColor: VC.bg, elevation: 0, title: const Text('Verify your email')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: AppLogo(size: 56)),
              const SizedBox(height: 20),
              Text('Enter the 6-digit code sent to ${widget.email}.', style: TextStyle(color: VC.sub)),
              const SizedBox(height: 16),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Code',
                  filled: true,
                  fillColor: VC.card,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              if (_err != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 10, bottom: 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
                  child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5)),
                ),
              const SizedBox(height: 16),
              GreenButton(widget.forLogin ? 'Verify & log in' : 'Verify & create account', busy: _busy, onPressed: _verify),
              const SizedBox(height: 10),
              Center(
                child: TextButton(
                  onPressed: (_resendIn > 0 || _busy) ? null : _resend,
                  child: Text(_resendIn > 0 ? 'Resend code (${_resendIn}s)' : 'Resend code'),
                ),
              ),
            ]),
          ),
        ),
      );
}
