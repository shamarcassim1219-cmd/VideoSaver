import 'package:flutter/material.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../core/wa_push.dart';

/// Settings > Notifications: everything on or off, and which kinds. Off = nothing comes.
class NotifyPage extends StatefulWidget {
  const NotifyPage({super.key});
  @override
  State<NotifyPage> createState() => _NotifyPageState();
}

class _NotifyPageState extends State<NotifyPage> {
  bool? _show; // online for others while a chat is open; null = not known yet

  @override
  void initState() {
    super.initState();
    if (BotApi.I.linked) {
      BotApi.I.chatOnline().then((v) {
        if (mounted) setState(() => _show = v);
      }).catchError((_) {});
    }
  }

  Future<void> _online(bool v) async {
    final was = _show;
    setState(() => _show = v);
    try {
      await BotApi.I.chatOnline(v);
    } catch (e) {
      if (!mounted) return;
      setState(() => _show = was);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e is BotError ? e.message : tr('retry'))));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('notifications'))),
        body: ListenableBuilder(
          listenable: WaPush.I,
          builder: (context, _) {
            final p = WaPush.I;
            return ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 24), children: [
              _group([_row(Icons.notifications_rounded, tr('notifications'), p.on, (v) => p.set(on: v))]),
              const SizedBox(height: 14),
              // switched off above: these stand there grey
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: p.on ? 1 : .4,
                child: IgnorePointer(
                  ignoring: !p.on,
                  child: _group([
                    _row(Icons.chat_bubble_rounded, tx('Messages'), p.msg, (v) => p.set(msg: v)),
                    _row(Icons.group_rounded, tx('Groups'), p.grp, (v) => p.set(grp: v)),
                    _row(Icons.short_text_rounded, tx('Show message text'), p.txt, (v) => p.set(txt: v)),
                    _row(Icons.circle_notifications_rounded, tx('Online alerts'), p.onl, (v) => p.set(onl: v)),
                  ]),
                ),
              ),
              if (_show != null) ...[
                const SizedBox(height: 14),
                _group([_row(Icons.visibility_rounded, tx('Show me online in chats'), _show!, _online)]),
              ],
            ]);
          },
        ),
      );

  Widget _group(List<Widget> rows) => VCard(
        padding: EdgeInsets.zero,
        radius: 28,
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[if (i > 0) Divider(height: .6, thickness: .6, indent: 67, color: VC.rowLine), r],
        ]),
      );

  Widget _row(IconData icon, String title, bool on, ValueChanged<bool> set) => MergeSemantics(
        child: InkWell(
          onTap: () => set(!on),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 14, 4),
              child: Row(children: [
                AppIcon(icon, VC.icon, size: 38),
                const SizedBox(width: 13),
                Expanded(child: Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: VC.text))),
                Switch(value: on, onChanged: set),
              ]),
            ),
          ),
        ),
      );
}
