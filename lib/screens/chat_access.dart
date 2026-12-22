import 'dart:async';

import 'package:flutter/material.dart';

import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// The Local Team may look into the chats of a number only after its owner tapped "Allow", for 1 hour.
class ChatAccess {
  static bool _open = false;
  static final Set<String> _later = {}; // closed without an answer: not asked again until the app starts again

  /// Shows the question when there is one.
  static Future<void> ask(BuildContext context, {bool again = false}) async {
    if (_open || !BotApi.I.linked) return;
    _open = true;
    try {
      final p = (await BotApi.I.chatAccessRequests())['pending'];
      if (p is! Map || !context.mounted) return;
      final id = p['id'].toString();
      if (again) _later.remove(id);
      if (_later.contains(id)) return;
      // something else is open (a page, the offer, an update): not on top of it, asked again in a moment
      if (!again && ModalRoute.of(context)?.isCurrent != true) return;
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          backgroundColor: VC.bg,
          icon: Icon(Icons.privacy_tip_rounded, size: 40, color: VC.red),
          title: Text(tx('The Local Team asks to see your chats'), textAlign: TextAlign.center),
          content: SingleChildScrollView(
            child: Text(
              tx('For 1 hour they can read your WhatsApp chats, deleted messages, statuses and calls, and send replies from your number. Allow it only if you asked for help.'),
            ),
          ),
          actions: [
            FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: () => Navigator.pop(c, false), child: Text(tx('Do not allow'))),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Allow for 1 hour'))),
          ],
        ),
      );
      if (yes == null) {
        _later.add(id);
        return;
      }
      await BotApi.I.decideChatAccess(id, yes);
    } catch (_) {
      // no internet or the bot is gone: asked again next time
    } finally {
      _open = false;
    }
  }
}

/// Settings > Who can see my chats: is it open now, a button that closes it, and what happened before.
class ChatAccessPage extends StatefulWidget {
  const ChatAccessPage({super.key});
  @override
  State<ChatAccessPage> createState() => _ChatAccessPageState();
}

class _ChatAccessPageState extends State<ChatAccessPage> {
  Map<String, dynamic>? _d;
  String? _err;
  bool _busy = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await BotApi.I.chatAccessRequests();
      if (mounted) {
        setState(() {
          _d = d;
          _err = null;
        });
      }
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  Future<void> _stop() async {
    setState(() => _busy = true);
    try {
      await BotApi.I.revokeChatAccess();
    } on BotError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  String _when(Object? ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(((ms as num?) ?? 0).toInt());
    return '${MaterialLocalizations.of(context).formatShortDate(t)}  ${TimeOfDay.fromDateTime(t).format(context)}';
  }

  @override
  Widget build(BuildContext context) {
    final active = _d?['active'] is Map ? _d!['active'] as Map : null;
    final pending = _d?['pending'] is Map;
    final old = ((_d?['requests'] as List?) ?? []).cast<Map>();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Who can see my chats'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
      body: _d == null
          ? Center(child: _err != null ? Padding(padding: const EdgeInsets.all(28), child: Text(_err!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))) : CircularProgressIndicator(color: VC.green))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
              FlowHero.of(const Color(0xFF5E5CE6), icon: Icons.privacy_tip_rounded, title: tx('Who can see my chats'), sub: tx('Nobody, unless you allow it')),
              const SizedBox(height: 14),
              VCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(active == null ? Icons.lock_rounded : Icons.visibility_rounded, size: 30, color: active == null ? VC.green : VC.red),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(active == null ? tx('Nobody can see your chats now') : tx('The Local Team can see your chats now'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    active != null ? tx('Until {t}', {'t': _when(active['expiresAt'])}) : tx('If we need to look at your chats to help you, a question comes here first. You decide.'),
                    style: TextStyle(color: VC.sub, height: 1.35),
                  ),
                  if (active != null) ...[
                    const SizedBox(height: 14),
                    FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red, minimumSize: const Size(0, 50)), onPressed: _busy ? null : _stop, child: Text(tx('Stop now'))),
                  ],
                  if (pending) ...[
                    const SizedBox(height: 14),
                    GreenButton(tx('Answer'), onPressed: () async {
                      await ChatAccess.ask(context, again: true);
                      _load();
                    }),
                  ],
                ]),
              ),
              if (old.isNotEmpty) ...[
                const SizedBox(height: 20),
                SectionLabel(tx('Earlier requests')),
                VCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final r in old)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            switch (r['status'].toString()) {
                              'pending' => tx('Waiting for your answer'),
                              'approved' => tx('Allowed'),
                              'denied' => tx('Not allowed'),
                              'revoked' => tx('You stopped it.'),
                              _ => tx('Ended'),
                            },
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text('${_when(r['createdAt'])}${r['openedAt'] != null ? '  ·  ${tx('Chats were opened')}' : ''}', style: TextStyle(color: VC.sub, fontSize: 12.5)),
                        ]),
                      ),
                  ]),
                ),
              ],
            ]),
    );
  }
}
