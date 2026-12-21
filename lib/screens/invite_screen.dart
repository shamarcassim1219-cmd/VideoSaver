import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Settings > Invite friends: share your link; when a friend links a bot you get a Telegram key.
class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key});
  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  Map<String, dynamic>? _d;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await BotApi.I.inviteMe();
      if (mounted) setState(() => _d = d);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  String get _text => tr('inviteShareText', {'link': (_d?['link'] ?? '').toString()});

  Widget _stat(String v, String label, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text(v, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c)),
            Text(label, style: TextStyle(fontSize: 11.5, color: VC.sub)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final hoursN = ((d?['hours'] ?? 12) as num).toInt();
    final wa = d?['type'] == 'whatsapp';
    // 48 hours or more that is a whole number of days is shown as days
    final dur = (hoursN >= 48 && hoursN % 24 == 0) ? tr('durDays', {'n': '${hoursN ~/ 24}'}) : tr('durHours', {'n': '$hoursN'});
    final hours = hoursN.toString();
    final keys = ((d?['keys'] as List?) ?? []).cast<Map>();
    return LangBuilder(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(tr('invite'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
        body: d == null
            ? Center(
                child: _err != null
                    ? Text(_err!, style: TextStyle(color: VC.sub))
                    : CircularProgressIndicator(color: VC.green))
            : d['enabled'] != true
                ? Center(child: Padding(padding: const EdgeInsets.all(28), child: Text(tr('inviteOff'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))))
                : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(colors: [Color(0xFF203429), Color(0xFF1B7F5A)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(color: wa ? const Color(0xFF25D366) : const Color(0xFF229ED9), borderRadius: BorderRadius.circular(14)),
                            child: Icon(wa ? Icons.chat_rounded : Icons.send_rounded, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(tr(wa ? 'inviteTitleWa' : 'inviteTitleTg', {'t': dur}), style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800)),
                              Text(tr('inviteSub'), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                            ]),
                          ),
                        ]),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                          decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white54)),
                          child: Row(children: [
                            Expanded(
                              child: Text(d['link'].toString(),
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF1B7F5A)),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: d['link'].toString()));
                                _toast(tr('copied'));
                              },
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: Text(tr('copy')),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), minimumSize: const Size.fromHeight(46)),
                              onPressed: () => launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(_text)}'), mode: LaunchMode.externalApplication),
                              child: Text(tr('shareWa'), style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: Colors.white.withAlpha(40), minimumSize: const Size.fromHeight(46)),
                              onPressed: () => const MethodChannel('zane/media').invokeMethod('shareText', {'text': _text}),
                              child: Text(tr('shareMore'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      _stat('${d['joined'] ?? 0}', tr('invJoined'), VC.text),
                      const SizedBox(width: 8),
                      _stat('${d['linked'] ?? 0}', tr('invLinked'), VC.green),
                      const SizedBox(width: 8),
                      _stat('${keys.length}', tr('invKeys'), const Color(0xFF229ED9)),
                    ]),
                    const SizedBox(height: 16),
                    SectionLabel(tr('invYourKeys')),
                    if (keys.isEmpty)
                      VCard(child: Text(tr('invNoKeys'), style: TextStyle(color: VC.sub)))
                    else
                      Container(
                        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
                        child: Column(children: [
                          for (var i = 0; i < keys.length; i++) ...[
                            if (i > 0) Divider(height: 1, indent: 60, color: VC.rowLine),
                            Opacity(
                              opacity: keys[i]['used'] == true ? 0.5 : 1,
                              child: ListTile(
                                leading: Container(
                                  width: 36,
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(11)),
                                  child: const Text('🔑'),
                                ),
                                title: keys[i]['kind'] == 'wa'
                                    ? Text('+${keys[i]['hours']}h WhatsApp', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))
                                    : Text(keys[i]['key'].toString(), style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 14)),
                                subtitle: Text(
                                  keys[i]['kind'] == 'wa'
                                      ? tr(keys[i]['used'] == true ? 'invWaAdded' : 'invWaPending')
                                      : keys[i]['used'] == true
                                      ? tr('invUsed')
                                      : tr('invKeyInfo', {'h': '${keys[i]['hours']}', 'from': (keys[i]['from'] ?? '').toString()}),
                                  style: TextStyle(fontSize: 12, color: VC.sub),
                                ),
                                trailing: keys[i]['used'] == true || keys[i]['kind'] == 'wa'
                                    ? null
                                    : IconButton(
                                        icon: Icon(Icons.copy_rounded, color: VC.green),
                                        onPressed: () {
                                          Clipboard.setData(ClipboardData(text: keys[i]['key'].toString()));
                                          _toast(tr('copied'));
                                        },
                                      ),
                              ),
                            ),
                          ],
                        ]),
                      ),
                    const SizedBox(height: 14),
                    VCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('howItWorks'), style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text(wa ? tr('inviteHowWa', {'t': dur}) : tr('inviteHow', {'h': hours}), style: TextStyle(color: VC.sub, fontSize: 13, height: 1.5)),
                        const SizedBox(height: 8),
                        Text(tr('inviteOnce'), style: TextStyle(color: VC.sub, fontSize: 13, height: 1.5)),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}
