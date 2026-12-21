import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/theme.dart';
import '../core/lang.dart';

const _resendWait = 60; // seconds, same as the server

/// Email code step, used by sign-up, log in and forgot password: six boxes, the verify button and "Resend code".
/// The code is checked by itself when the sixth digit is in. After 5 wrong codes the server locks the email for a few
/// minutes: the boxes close, the time left is shown, and then a new code can be requested.
class OtpPanel extends StatefulWidget {
  final String email;
  final String button;

  /// Both throw [AccountError] when the server says no.
  final Future<void> Function(String code) onVerify;
  final Future<void> Function() onResend;
  const OtpPanel({super.key, required this.email, required this.button, required this.onVerify, required this.onResend});

  @override
  State<OtpPanel> createState() => _OtpPanelState();
}

class _OtpPanelState extends State<OtpPanel> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  bool _locked = false; // too many wrong codes: only a new code helps
  String? _err;
  DateTime _resendAt = DateTime.now().add(const Duration(seconds: _resendWait));
  Timer? _timer;

  // from the clock, not by counting ticks: stays right when the app was in the background (reading the email)
  int get _left {
    final ms = _resendAt.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_redraw);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _redraw());
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    _code.dispose();
    super.dispose();
  }

  void _wait(int seconds) => _resendAt = DateTime.now().add(Duration(seconds: seconds));

  void _fail(AccountError e) {
    if (!mounted) return;
    setState(() {
      _err = e.message;
      if (e.code == 'locked') {
        _locked = true;
        _wait(e.wait);
      } else if (e.code == 'wait') {
        _wait(e.wait);
      }
      if (e.code == 'locked' || e.code == 'bad_code' || e.code == 'expired') _code.clear();
    });
    if (_locked) {
      _focus.unfocus();
    }
  }

  Future<void> _verify() async {
    if (_busy || _locked) return;
    if (_code.text.length != 6) {
      setState(() => _err = tx('Enter all 6 digits.'));
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await widget.onVerify(_code.text);
    } on AccountError catch (e) {
      _fail(e);
    } catch (_) {
      _fail(AccountError('app', tx('Something went wrong. Try again.')));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_err != null && !_locked) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _focus.requestFocus();
          });
        }
      }
    }
  }

  Future<void> _resend() async {
    if (_left > 0 || _busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await widget.onResend();
      if (!mounted) return;
      setState(() {
        _locked = false;
        _code.clear();
        _wait(_resendWait);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tx('A new code was sent.'))));
    } on AccountError catch (e) {
      _fail(e);
    } catch (_) {
      _fail(AccountError('app', tx('Something went wrong. Try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _box(int i) {
    final t = _code.text;
    final current = _focus.hasFocus && !_locked && i == (t.length > 5 ? 5 : t.length);
    final Color edge = _err != null ? VC.red : (current ? VC.green : VC.line);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      height: 58,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _locked ? VC.segment : VC.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: edge, width: current ? 2 : 1.3),
      ),
      child: Text(i < t.length ? t[i] : '', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: VC.text)),
    );
  }

  /// Six boxes are only the picture; one see-through text field on top takes the typing, so paste,
  /// backspace and the keyboard's code suggestion all work.
  Widget _boxes() => Semantics(
        label: tx('6-digit code'),
        child: SizedBox(
          height: 58,
          child: Stack(children: [
            ExcludeSemantics(
              child: Row(children: [
                for (var i = 0; i < 6; i++) ...[
                  if (i > 0) SizedBox(width: i == 3 ? 16 : 8),
                  Expanded(child: _box(i)),
                ],
              ]),
            ),
            Positioned.fill(
              child: TextField(
                controller: _code,
                focusNode: _focus,
                autofocus: true,
                readOnly: _busy || _locked,
                expands: true,
                maxLines: null,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                showCursor: false,
                style: const TextStyle(color: Colors.transparent, fontSize: 24),
                decoration: const InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (v) {
                  setState(() => _err = null);
                  if (v.length == 6) _verify();
                },
              ),
            ),
          ]),
        ),
      );

  String _clock(int s) => s < 60 ? '${s}s' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final left = _left;
    final message = !_locked
        ? _err
        : left > 0
            ? tx('Too many wrong codes. You can get a new code in {t}.', {'t': _clock(left)})
            : tx('You can get a new code now.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tx('Enter the 6-digit code sent to {email}.', {'email': widget.email}), style: TextStyle(color: VC.sub)),
      const SizedBox(height: 18),
      _boxes(),
      if (message != null)
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
          child: Text(message, style: TextStyle(color: VC.red, fontSize: 13.5)),
        ),
      const SizedBox(height: 18),
      if (_locked)
        GreenButton(tx('Get a new code'), busy: _busy, onPressed: left > 0 ? null : _resend)
      else ...[
        GreenButton(widget.button, busy: _busy, onPressed: _verify),
        const SizedBox(height: 10),
        Center(
          child: TextButton(
            onPressed: (left > 0 || _busy) ? null : _resend,
            child: Text(left > 0 ? tx('Resend code ({t})', {'t': _clock(left)}) : tx('Resend code')),
          ),
        ),
      ],
    ]);
  }
}
