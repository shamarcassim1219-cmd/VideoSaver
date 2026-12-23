import 'package:flutter/material.dart';

import '../core/christmas.dart';

import '../core/account_api.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../widgets/otp_panel.dart';
import 'auth_screen.dart';
import '../core/lang.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Shown right after "Create account": a 6-digit code was emailed to [email] (see
/// /api/account/signup/start on the server). Entering it here is what actually creates the
/// account (see /api/account/signup/verify) — nothing is created until this step succeeds.
class SignupOtpScreen extends StatefulWidget {
  final String email;
  final VoidCallback onDone;
  /// true = this is the second step of Log in (not Create account)
  final bool forLogin;
  /// The code was right, but another device is logged in: the log in page opens the waiting page.
  final void Function(LoginWait w)? onWait;
  const SignupOtpScreen({super.key, required this.email, required this.onDone, this.forLogin = false, this.onWait});
  @override
  State<SignupOtpScreen> createState() => _SignupOtpScreenState();
}

class _SignupOtpScreenState extends State<SignupOtpScreen> {
  /// Throws [AccountError] when the code is wrong: OtpPanel shows it.
  Future<void> _verify(String code) async {
    if (widget.forLogin) {
      try {
        await AccountApi.I.loginVerify(widget.email, code);
      } on LoginWait catch (w) {
        if (mounted) Navigator.of(context).pop();
        widget.onWait?.call(w);
        return;
      }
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
    // revoke the token on the server too (it used to stay valid there, only the phone forgot it)
    try { await AccountApi.I.logoutServer(); } catch (_) { await AccountApi.I.logout(); }
    if (mounted) {
      _toast(context, trial
          ? tx('🎉 Account created! 1 day of Pro activated — log in to continue.')
          : tx('Account created successfully! Please log in.'));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => AuthScreen(onDone: widget.onDone)),
        (r) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) => SnowOver(
        child: Scaffold(
        backgroundColor: VC.bg,
        appBar: AppBar(backgroundColor: VC.bg, elevation: 0, title: Text(tx('Verify your email'))),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: AppLogo(size: 56)),
              const SizedBox(height: 20),
              OtpPanel(
                email: widget.email,
                button: widget.forLogin ? tx('Verify & log in') : tx('Verify & create account'),
                onVerify: _verify,
                onResend: () => widget.forLogin ? AccountApi.I.loginResend(widget.email) : AccountApi.I.signupResend(widget.email),
              ),
            ]),
          ),
        ),
      ));
}
