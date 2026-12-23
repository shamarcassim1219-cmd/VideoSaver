import 'dart:async';

import 'package:flutter/material.dart';

import '../core/account_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// While the app is open: does another device want to log in with this account? Then a small window with Accept / Decline.
class LoginAsks {
  LoginAsks._();
  static final LoginAsks I = LoginAsks._();
  Timer? _t;
  String _open = '', _done = '';
  NavigatorState? _nav;
  bool _busy = false;

  void start(NavigatorState nav) {
    _nav = nav;
    _t?.cancel();
    _t = Timer.periodic(const Duration(seconds: 8), (_) => look());
    look();
  }

  void stop() {
    _t?.cancel();
    _t = null;
  }

  Future<void> look() async {
    if (_busy || !AccountApi.I.loggedIn) return;
    _busy = true;
    try {
      final a = await AccountApi.I.asks();
      final id = (a?['id'] ?? '').toString(), nav = _nav;
      if (nav == null || !nav.mounted) return;
      if (_open.isNotEmpty && id != _open) nav.pop(); // answered by the email link, or given up: the window goes away
      if (id.isEmpty || id == _done || id == _open || _t == null) return;
      _open = id;
      unawaited(showDialog<bool>(context: nav.context, barrierDismissible: false, builder: (_) => LoginAskBox(device: (a?['label'] ?? '').toString())).then((yes) async {
        _open = '';
        if (yes == null) return;
        _done = id;
        try {
          await AccountApi.I.answerAsk(id, yes);
          await look(); // after Accept this phone is logged out at once
        } on AccountError catch (e) {
          if (nav.mounted && e.code != 'bad_token') ScaffoldMessenger.of(nav.context).showSnackBar(SnackBar(content: Text(tx(e.message))));
        }
      }));
    } catch (_) {
      // no internet: asked again in 8 seconds
    } finally {
      _busy = false;
    }
  }
}

class LoginAskBox extends StatefulWidget {
  final String device;
  const LoginAskBox({super.key, required this.device});
  @override
  State<LoginAskBox> createState() => _LoginAskBoxState();
}

class _LoginAskBoxState extends State<LoginAskBox> {
  bool _why = false;

  Widget _button(String t, Color bg, Color fg, bool v) => Expanded(
        child: SizedBox(
          height: 46,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: bg, foregroundColor: fg, padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => Navigator.of(context).pop(v),
            child: Text(t, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: VC.dialog,
          insetPadding: const EdgeInsets.symmetric(horizontal: 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 310),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: tx('Another device is logging in')),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _why = !_why),
                        child: Semantics(
                          button: true,
                          label: tx('If you accept, you are logged out here.'),
                          excludeSemantics: true,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Container(
                              width: 18,
                              height: 18,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.sub.withAlpha(140))),
                              child: Text('?', style: TextStyle(color: VC.sub, fontSize: 11, height: 1.1, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                if (widget.device.isNotEmpty) Text(widget.device, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 14)),
                AnimatedSize(
                  duration: const Duration(milliseconds: 160),
                  child: _why
                      ? Padding(padding: const EdgeInsets.only(top: 8), child: Text(tx('If you accept, you are logged out here.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 12.5)))
                      : const SizedBox(width: double.infinity),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  _button(tx('Decline'), VC.red.withAlpha(34), VC.red, false),
                  const SizedBox(width: 10),
                  _button(tx('Accept'), VC.green, VC.dark ? VC.bg : Colors.white, true),
                ]),
              ]),
            ),
          ),
        ),
      );
}
