import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/packages.dart';
import '../core/theme.dart';
import '../music/music.dart';
import 'buy_screen.dart';

/// Once for each phone, right after a bot was linked. Never for somebody who has Pro.
Future<void> showProOnce(BuildContext context) async {
  if (hasPro) return;
  final p = await SharedPreferences.getInstance();
  if (p.getBool('proPageSeen') == true || !context.mounted) return;
  await p.setBool('proPageSeen', true);
  if (context.mounted) await openPro(context);
}

bool get hasPro => BotApi.I.proCached || AccountApi.I.isPro;

/// true = a package was bought.
Future<bool> openPro(BuildContext context, {String? feature}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => ProPage(feature: feature))) == true;

/// What is free and what Pro adds. Which tool stands where comes from Shamar (Bot tools), never from here.
class ProPage extends StatefulWidget {
  final String? feature; // opened from this locked tool
  const ProPage({super.key, this.feature});
  @override
  State<ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<ProPage> {
  bool _how = false;

  @override
  void initState() {
    super.initState();
    if (!BotApi.I.linked) return;
    BotApi.I.status().then((s) {
      if (s['proTools'] == null || !mounted) return;
      setState(() {
        proTools = ((s['proTools'] as List?) ?? []).map((e) => '$e').toSet();
        toolsOff = ((s['toolsOff'] as List?) ?? []).map((e) => '$e').toSet();
      });
    }).catchError((_) {}); // the last known list stays
  }

  Future<void> _buy() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BuyScreen(feature: widget.feature)));
    if (ok == true && mounted) Navigator.of(context).pop(true);
  }

  /// The lines of the tools that are ([pro]) or are not Pro.
  List<Widget> _tools(bool pro) {
    // iOS gives no app the sound of a call
    bool has(String k) => proTools.contains(k) == pro && !toolsOff.contains(k) && !(isIos && k == 'callrec');
    final chats = has('chats'), more = [for (final k in proKnown) if (has(k) && !const {'chats', 'statuses', 'voice', 'vcall'}.contains(k)) k];
    return [
      if (chats) ...[
        _line(Icons.chat_bubble_rounded, tx('Chats in the app')),
        _line(Icons.check_rounded, tx('No double tick'), how: true),
        _line(Icons.visibility_off_rounded, tx('Read without blue ticks')),
        _line(Icons.delete_rounded, tx('Deleted messages')),
      ],
      if (has('statuses')) _line(Icons.donut_large_rounded, tx('See and save statuses')),
      if (has('voice')) _line(Icons.record_voice_over_rounded, tx('Voice changer')),
      if (has('vcall')) _line(Icons.video_call_rounded, tx('Video call')),
      // one or two by name, more as a number
      if (more.length < 3) for (final k in more) _line(Icons.handyman_rounded, featureName(k)) else _line(Icons.handyman_rounded, tx('{n} more tools', {'n': '${more.length}'})),
    ];
  }

  Widget _line(IconData i, String t, {bool how = false}) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Icon(i, size: 21, color: VC.icon),
        const SizedBox(width: 13),
        Expanded(child: Text(t, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: VC.text))),
        if (how) Icon(_how ? Icons.expand_less_rounded : Icons.info_outline_rounded, size: 19, color: VC.sub),
      ]),
    );
    if (!how) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _how = !_how),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        row,
        if (_how)
          Padding(
            padding: const EdgeInsets.fromLTRB(34, 0, 8, 8),
            child: Text(tx(isIos ? 'Keep the data of WhatsApp off on this phone.' : 'Keep the data of WhatsApp off on this phone. With a VPN: Force stop WhatsApp.'), style: TextStyle(fontSize: 13.5, height: 1.45, color: VC.sub)),
          ),
      ]),
    );
  }

  Widget _card(String title, List<Widget> rows, {bool pro = false}) => Container(
        padding: const EdgeInsets.fromLTRB(18, 15, 18, 10),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(26), border: pro ? Border.all(color: VC.green, width: 1.4) : null),
        child: Material(
          type: MaterialType.transparency,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pro ? VC.green : VC.sub)),
            const SizedBox(height: 4),
            ...rows,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(leading: const CloseButton()),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: [
                  const Center(child: PlatformLogo('wa', size: 64)),
                  const SizedBox(height: 12),
                  Text(tx('The WhatsApp bot is free'), textAlign: TextAlign.center, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text)),
                  const SizedBox(height: 18),
                  _card(tx('Free'), [
                    _line(Icons.link_rounded, tx('Link your number')),
                    _line(Icons.terminal_rounded, tx('Bot commands')),
                    if (Music.here) _line(Icons.music_note_rounded, 'Zonara Music'),
                    ..._tools(false),
                  ]),
                  const SizedBox(height: 12),
                  _card('Pro', _tools(true), pro: true),
                ]),
              ),
              if (!hasPro) Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 14), child: GreenButton(tx('Get Pro'), onPressed: _buy)),
            ]),
          ),
        ),
      );
}
