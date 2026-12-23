import 'dart:async';

import 'package:flutter/material.dart';

import '../core/account_api.dart';
import '../core/christmas.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Another device is logged in with this email: it has to press Accept. When nobody answers, a link goes to the email.
/// This page asks the server every 3 seconds how it stands and goes on by itself.
class LoginWaitScreen extends StatefulWidget {
  final LoginWait wait;
  final VoidCallback onDone;
  const LoginWaitScreen({super.key, required this.wait, required this.onDone});
  @override
  State<LoginWaitScreen> createState() => _LoginWaitScreenState();
}

class _LoginWaitScreenState extends State<LoginWaitScreen> with WidgetsBindingObserver {
  late LoginWait _w = widget.wait;
  late DateTime _until = DateTime.now().add(Duration(seconds: _w.left));
  late DateTime _again = DateTime.now().add(Duration(seconds: _w.againIn));
  Timer? _tick, _ask;
  bool _busy = false, _sending = false, _over = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
    _ask = Timer.periodic(const Duration(seconds: 3), (_) => _look());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _look(); // back from the email app
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _ask?.cancel();
    super.dispose();
  }

  Future<void> _look({bool again = false}) async {
    if (_busy || _over || !mounted) return;
    _busy = true;
    try {
      final next = await AccountApi.I.waitLogin(_w, again: again);
      if (!mounted || _over) return;
      if (next == null) {
        _over = true;
        Navigator.of(context).popUntil((r) => r.isFirst);
        widget.onDone();
        return;
      }
      setState(() {
        _w = next;
        _until = DateTime.now().add(Duration(seconds: next.left));
        _again = DateTime.now().add(Duration(seconds: next.againIn));
      });
    } on AccountError catch (e) {
      if (const ['declined', 'denied_today', 'gone'].contains(e.code) && mounted && !_over) {
        _over = true;
        Navigator.of(context).pop(e.message); // the log in page shows why
      } // anything else (no internet): asked again in 3 seconds
    } finally {
      _busy = false;
    }
  }

  static String _clock(DateTime t) {
    final s = t.difference(DateTime.now()).inSeconds.clamp(0, 5999);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final mail = _w.byEmail, left = _again.isAfter(DateTime.now());
    return PopScope(
      onPopInvoked: (did) {
        if (did && !_over) AccountApi.I.cancelLogin(_w);
      },
      child: SnowOver(
        child: Scaffold(
          backgroundColor: VC.bg,
          appBar: AppBar(backgroundColor: VC.bg, elevation: 0, title: Text(tx('Log in'))),
          body: SafeArea(
            // fills the page and stands in its middle; on a small phone with big letters it can be moved up and down
            child: LayoutBuilder(
              builder: (c, box) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 10, 28, 24),
                child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: double.infinity, minHeight: (box.maxHeight - 34).clamp(0.0, double.infinity)),
                child: IntrinsicHeight(child: Column(children: [
                const Spacer(),
                IconBubble(mail ? Icons.mark_email_unread_rounded : Icons.phonelink_lock_rounded, size: 92, bg: VC.card, fg: VC.green),
                const SizedBox(height: 22),
                Text(mail ? tx('Check your email') : tx('Waiting for your other device'),
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(
                  _w.failed
                      ? tx('The email could not be sent. Press Send again.')
                      : mail
                          ? tx('We sent a link to {email}. Open it and press Verify.', {'email': _w.email})
                          : tx('Press Accept on the device that is logged in.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: VC.sub, fontSize: 15, height: 1.4),
                ),
                const SizedBox(height: 22),
                Text(_clock(_until), style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                const Spacer(),
                if (mail)
                  GreenButton(left ? tx('Send again ({t})', {'t': _clock(_again)}) : tx('Send again'),
                      onPressed: left || _sending
                          ? null
                          : () async {
                              setState(() => _sending = true);
                              await _look(again: true);
                              if (mounted) setState(() => _sending = false);
                            }),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('cancel'))),
                ])),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
