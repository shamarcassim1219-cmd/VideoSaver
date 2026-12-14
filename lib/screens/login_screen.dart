import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/license.dart';
import '../core/links.dart';
import '../core/nav.dart';
import '../core/remote.dart';
import '../core/theme.dart';
import 'shell.dart';

class LoginScreen extends StatefulWidget {
  final bool expired;
  const LoginScreen({super.key, this.expired = false});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _ctl = TextEditingController();
  bool _busy = false;
  String? _error;
  String _req = '';

  @override
  void initState() {
    super.initState();
    final lic = License.I;
    _ctl.text = lic.savedKey;
    _error = widget.expired ? tr('keyExpired') : (lic.lastMessage.isNotEmpty ? lic.lastMessage : null);
    _req = lic.lastRequest;
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final k = License.extractKey(t) ?? License.extractRecovery(t) ?? t.trim();
    setState(() => _ctl.text = k);
  }

  Future<void> _activate() async {
    final text = _ctl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = tr('pasteKeyErr'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await License.I.activate(License.extractRecovery(text) ?? License.extractKey(text) ?? text);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case ActivateOk():
        navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Shell()), (_) => false);
      case ActivateRejected(:final message, :final code, :final req):
        setState(() {
          _error = switch (code) {
            'empty' => tr('pasteKeyErr'),
            'server' || 'sig' => tr('serverErr'),
            'app' => tr('appError'),
            _ => message, // the license server's own reason (expired, revoked, ...)
          };
          _req = req;
        });
      case ActivateNetworkError(:final online):
        setState(() => _error = online ? tr('serverErr') : tr('noNetErr'));
    }
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) => Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            children: [
              const Center(child: AppLogo(size: 84)),
              const SizedBox(height: 14),
              const Text(Config.appName, textAlign: TextAlign.center, style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(tr('enterKey'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: VC.sub)),
              const SizedBox(height: 40),
              SectionLabel(tr('licenseKey')),
              Container(
                height: 56,
                padding: const EdgeInsets.only(left: 14, right: 8),
                decoration: BoxDecoration(
                  color: VC.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _error != null ? VC.red : VC.line),
                ),
                child: Row(children: [
                  const Icon(Icons.key_rounded, color: VC.sub, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _ctl,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => _activate(),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 1),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: 'VID-XXXX-XXXX-XXXX-XXXX',
                        hintStyle: TextStyle(color: VC.chevron, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _paste,
                    style: TextButton.styleFrom(
                      backgroundColor: VC.soft,
                      foregroundColor: VC.green,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                    ),
                    child: Text(tr('paste'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ]),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: VC.red, fontSize: 14)),
              ],
              if (_req.isNotEmpty) ...[
                const SizedBox(height: 10),
                VCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Expanded(
                      child: Text(tr('requestCode', {'req': _req}),
                          style: const TextStyle(fontSize: 13, color: VC.sub)),
                    ),
                    IconButton(
                      tooltip: 'Copy request code',
                      icon: const Icon(Icons.copy_rounded, color: VC.green),
                      onPressed: () => Clipboard.setData(ClipboardData(text: _req)),
                    ),
                  ]),
                ),
              ],
              const SizedBox(height: 16),
              GreenButton(tr('activate'), busy: _busy, onPressed: _activate),
              const SizedBox(height: 28),
              VCard(
                padding: EdgeInsets.zero,
                radius: 16,
                child: Column(children: [
                  if (!Remote.I.isOff('free')) ...[
                    _row(Icons.play_circle_outline_rounded, tr('freeTrial'), tr('freeTrialSub'), () {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('freeTrialSoon'))));
                    }),
                    const Divider(height: 1, indent: 64, color: VC.rowLine),
                  ],
                  _row(Icons.chat_rounded, tr('buyKey'), tr('buyKeySub'),
                      () => openWhatsApp('Hi, I want a ${Config.appName} license key.')),
                ]),
              ),
              const SizedBox(height: 32),
              Text(tr('madeBy', {'team': Config.madeBy}),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: VC.sub)),
            ],
          ),
        ),
      ));

  Widget _row(IconData icon, String title, String sub, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            IconBubble(icon, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Text(sub, style: const TextStyle(fontSize: 13, color: VC.sub)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: VC.chevron),
          ]),
        ),
      );
}
