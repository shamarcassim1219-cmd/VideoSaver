import 'package:flutter/material.dart';

import '../core/christmas.dart';

import '../core/account_api.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../widgets/otp_panel.dart';
import '../core/lang.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

enum _Step { email, otp, newPassword, done }

/// Forgot password: email -> OTP code -> new password. Capped at 3 self-service uses per
/// account (server-enforced) — after that the app tells the user to contact Help Center.
/// [onDone], when given, takes the user straight into the app once the reset is done (the
/// server already gave us a fresh session in [AccountApi.forgotReset]) — no second login/OTP
/// step needed. Left null for the Settings > change-password entry point, which has its own flow.
class ForgotPasswordScreen extends StatefulWidget {
  final VoidCallback? onDone;
  const ForgotPasswordScreen({super.key, this.onDone});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  _Step _step = _Step.email;
  final _email = TextEditingController();
  final _pw = TextEditingController();
  String _resetToken = '';
  bool _busy = false;
  bool _obscure = true;
  String? _err;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (email.isEmpty) return _toast(context, tx('Enter your email.'));
    setState(() { _busy = true; _err = null; });
    try {
      await AccountApi.I.forgotStart(email);
      if (mounted) setState(() => _step = _Step.otp);
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Throws [AccountError] when the code is wrong: OtpPanel shows it.
  Future<void> _verify(String code) async {
    _resetToken = await AccountApi.I.forgotVerify(_email.text.trim(), code);
    if (mounted) setState(() { _err = null; _step = _Step.newPassword; });
  }

  Future<void> _reset() async {
    final pw = _pw.text;
    if (pw.length < 6) return _toast(context, tx('New password must be at least 6 characters.'));
    setState(() { _busy = true; _err = null; });
    try {
      await AccountApi.I.forgotReset(_email.text.trim(), _resetToken, pw);
      if (mounted) setState(() => _step = _Step.done);
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String label, {bool obscure = false, TextInputType? type, Widget? suffix}) => TextField(
        controller: c,
        obscureText: obscure,
        keyboardType: type,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: suffix,
          filled: true,
          fillColor: VC.card,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      );

  Widget _errBox() => _err == null
      ? const SizedBox.shrink()
      : Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10, bottom: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
          child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5)),
        );

  Widget _body() {
    switch (_step) {
      case _Step.email:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tx('Enter the email on your account. We will send a 6-digit code to it.'), style: TextStyle(color: VC.sub)),
          const SizedBox(height: 16),
          _field(_email, tx('Email'), type: TextInputType.emailAddress),
          _errBox(),
          const SizedBox(height: 16),
          GreenButton(tx('Send code'), busy: _busy, onPressed: _sendCode),
        ]);
      case _Step.otp:
        return OtpPanel(
          email: _email.text.trim(),
          button: tx('Verify code'),
          onVerify: _verify,
          onResend: () => AccountApi.I.forgotStart(_email.text.trim()),
        );
      case _Step.newPassword:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tx('Choose a new password.'), style: TextStyle(color: VC.sub)),
          const SizedBox(height: 16),
          _field(_pw, tx('New password'), obscure: _obscure,
              suffix: IconButton(
                icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: VC.sub),
                onPressed: () => setState(() => _obscure = !_obscure),
              )),
          _errBox(),
          const SizedBox(height: 16),
          GreenButton(tx('Reset password'), busy: _busy, onPressed: _reset),
        ]);
      case _Step.done:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          IconBubble(Icons.check_circle_rounded, size: 72, bg: VC.greenSoft, fg: VC.green),
          const SizedBox(height: 16),
          Text(tx('Password reset'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: VC.text)),
          const SizedBox(height: 8),
          Text(tx('You are logged in with your new password.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
          const SizedBox(height: 20),
          GreenButton(tx('Done'), onPressed: () {
            // A fresh session was already saved (forgotReset above) — go straight into the app
            // when we have that callback, instead of landing back on the login screen and
            // forcing a second login + OTP for a password the user just finished proving.
            if (widget.onDone != null) {
              Navigator.of(context).popUntil((r) => r.isFirst);
              widget.onDone!();
            } else {
              Navigator.of(context).pop();
            }
          }),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) => SnowOver(
        child: Scaffold(
        backgroundColor: VC.bg,
        appBar: AppBar(backgroundColor: VC.bg, elevation: 0, title: Text(tx('Reset password'))),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: AppLogo(size: 56)),
              const SizedBox(height: 20),
              _body(),
            ]),
          ),
        ),
      ));
}
