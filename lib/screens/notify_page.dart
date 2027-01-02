import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import '../core/wa_push.dart';

/// Settings > Notifications: everything on or off, and which kinds. Off = nothing comes.
class NotifyPage extends StatefulWidget {
  const NotifyPage({super.key});
  @override
  State<NotifyPage> createState() => _NotifyPageState();
}

class _NotifyPageState extends State<NotifyPage> with WidgetsBindingObserver {
  ({bool battery, bool start}) _awake = (battery: false, start: false);

  Future<void> _look() async {
    final a = await WaPush.awake();
    if (mounted) setState(() => _awake = a);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _look(); // back from the phone's own page
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool? _show; // online for others while a chat is open; null = not known yet

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
    if (BotApi.I.linked) {
      BotApi.I.chatOnline().then((v) {
        if (mounted) setState(() => _show = v);
      }).catchError((_) {});
    }
  }

  bool _testing = false;
  Future<void> _test() async {
    if (_testing) return;
    _testing = true;
    final r = await WaPush.I.test();
    _testing = false;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tx('Test notification')),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final x in r)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Icon(x.ok ? Icons.check_circle_rounded : Icons.error_rounded, size: 20, color: x.ok ? VC.green : const Color(0xFFFF453A)),
                const SizedBox(width: 10),
                Expanded(child: Text(x.why.isEmpty ? x.name : '${x.name}: ${x.why}', style: TextStyle(fontSize: 15, color: VC.text))),
              ]),
            ),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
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
              if (p.on && (_awake.battery || _awake.start)) ...[
                const SizedBox(height: 14),
                _group([
                  if (_awake.battery) _open(Icons.battery_saver_rounded, tx('Notifications without delay'), WaPush.askBattery),
                  if (_awake.start) _open(Icons.rocket_launch_rounded, tx('Allow auto start'), WaPush.openStart),
                ]),
              ],
              if (p.on) ...[
                const SizedBox(height: 14),
                _group([_open(Icons.notifications_active_rounded, tx('Test notification'), _test)]),
              ],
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

  Widget _open(IconData icon, String title, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 14, 4),
            child: Row(children: [
              AppIcon(icon, VC.icon, size: 38),
              const SizedBox(width: 13),
              Expanded(child: Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: VC.text))),
              Icon(Icons.chevron_right_rounded, color: VC.chevron),
            ]),
          ),
        ),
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

/// Once on each phone: messages come late when the phone puts the app to sleep. One button, then the phone's own question.
Future<void> askAwake(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (!BotApi.I.linked || !WaPush.I.on || (p.getBool('askedAwake') ?? false) || !(await WaPush.awake()).battery || !context.mounted) return;
  if (ModalRoute.of(context)?.isCurrent == false) return; // something else is open: the next start
  await p.setBool('askedAwake', true);
  if (!context.mounted) return;
  await cardSheet<void>(
    context,
    (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Center(child: AppIcon(Icons.notifications_active_rounded, Colors.white, size: 76, fill: true)),
      const SizedBox(height: 16),
      SheetTitle(tx('Notifications without delay')),
      const SizedBox(height: 6),
      Text(tx('Allow Zonara to work when the phone sleeps.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: VC.sub)),
      BigButton(tx('Allow'), () {
        Navigator.pop(c);
        WaPush.askBattery();
      }),
    ]),
  );
}
