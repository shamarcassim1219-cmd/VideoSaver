import 'dart:async';

import 'package:flutter/material.dart';

import '../core/account_api.dart';
import '../core/nav.dart';
import '../core/theme.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

const _resendWait = 60; // seconds

enum _Step { email, otp, newPassword, done }

/// Forgot password: email -> OTP code -> new password. Capped at 3 self-service uses per
/// account (server-enforced) — after that the app tells the user to contact Help Center.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  _Step _step = _Step.email;
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _pw = TextEditingController();
  String _resetToken = '';
  bool _busy = false;
  String? _err;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _pw.dispose();
    super.dispose();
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

  Future<void> _sendCode() async {
    if (_resendIn > 0) return;
    final email = _email.text.trim();
    if (email.isEmpty) return _toast(context, 'Enter your email.');
    setState(() { _busy = true; _err = null; });
    try {
      await AccountApi.I.forgotStart(email);
      if (mounted) setState(() => _step = _Step.otp);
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
      _resetToken = await AccountApi.I.forgotVerify(_email.text.trim(), code);
      if (mounted) setState(() => _step = _Step.newPassword);
    } on AccountError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final pw = _pw.text;
    if (pw.length < 6) return _toast(context, 'New password must be at least 6 characters.');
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

  Widget _field(TextEditingController c, String label, {bool obscure = false, TextInputType? type}) => TextField(
        controller: c,
        obscureText: obscure,
        keyboardType: type,
        decoration: InputDecoration(
          labelText: label,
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
          Text('Enter the email on your account. We will send a 6-digit code to it.', style: TextStyle(color: VC.sub)),
          const SizedBox(height: 16),
          _field(_email, 'Email', type: TextInputType.emailAddress),
          _errBox(),
          const SizedBox(height: 16),
          GreenButton('Send code', busy: _busy, onPressed: _sendCode),
        ]);
      case _Step.otp:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Enter the 6-digit code sent to ${_email.text.trim()}.', style: TextStyle(color: VC.sub)),
          const SizedBox(height: 16),
          _field(_code, 'Code', type: TextInputType.number),
          _errBox(),
          const SizedBox(height: 16),
          GreenButton('Verify code', busy: _busy, onPressed: _verify),
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: (_resendIn > 0 || _busy) ? null : _sendCode,
              child: Text(_resendIn > 0 ? 'Resend code (${_resendIn}s)' : 'Resend code'),
            ),
          ),
        ]);
      case _Step.newPassword:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Choose a new password.', style: TextStyle(color: VC.sub)),
          const SizedBox(height: 16),
          _field(_pw, 'New password', obscure: true),
          _errBox(),
          const SizedBox(height: 16),
          GreenButton('Reset password', busy: _busy, onPressed: _reset),
        ]);
      case _Step.done:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          IconBubble(Icons.check_circle_rounded, size: 72, bg: VC.greenSoft, fg: VC.green),
          const SizedBox(height: 16),
          Text('Password reset', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: VC.text)),
          const SizedBox(height: 8),
          Text('You are logged in with your new password.', textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
          const SizedBox(height: 20),
          GreenButton('Done', onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst)),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: VC.bg,
        appBar: AppBar(backgroundColor: VC.bg, elevation: 0, title: const Text('Reset password')),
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
      );
}
