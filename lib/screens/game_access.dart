import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/game_mode.dart';
import '../core/lang.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import 'game_tools.dart' show GameDemo;

/// Shizuku, one step after the other. The page sees by itself when a step is done.
class GameAccessPage extends StatefulWidget {
  const GameAccessPage({super.key});
  @override
  State<GameAccessPage> createState() => _GameAccessPageState();
}

class _GameAccessPageState extends State<GameAccessPage> with WidgetsBindingObserver {
  Map<String, dynamic> _v = const {};
  Timer? _t;
  int _was = -1;
  final _said = <int>{}; // steps the person says are done, on phones that do not tell
  bool _had = false; // wireless debugging was on already

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _look());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _look();
  }

  Future<void> _look() async {
    try {
      final v = await GameMode.view();
      if (!mounted) return;
      setState(() => _v = v);
      if (v['wireless'] == true) _had = true;
      if (_was >= 0 && _at > _was) HapticFeedback.mediumImpact();
      _was = _at;
    } catch (_) {}
  }

  String get _s => '${_v['shizuku'] ?? 'none'}';
  bool get _runs => _s == 'ask' || _s == 'ready';

  /// The step that is next: 0 install, 1 developer, 2 wireless, 3 start, 4 allow, 5 done.
  int get _at => _s == 'ready'
      ? 5
      : _runs
          ? 4
          : _s == 'none'
              ? 0
              : _v['dev'] != true && !_said.contains(1)
                  ? 1
                  : _v['wireless'] != true && !_said.contains(2)
                      ? 2
                      : 3;

  /// What stands in the way of this step, and the button that helps.
  List<(String, String, String)> _blocks(int i) {
    final brand = '${_v['brand'] ?? ''}', xiaomi = const ['xiaomi', 'redmi', 'poco'].any(brand.contains);
    return [
      if (i == 2 && _v['wifi'] == false) (tx('You are not on Wi-Fi. Without it Android switches Wireless debugging off at once. The hotspot of another phone works too.'), tx('Connect to Wi-Fi'), 'wifi'),
      if (i == 2 && _v['wifi'] != false && _had) (tx('It switched itself off again. That happens when the Wi-Fi changes. Turn it on once more.'), '', ''),
      if (i == 2 && brand.contains('samsung')) (tx('Samsung: if it cannot be switched on, turn off Auto Blocker in Security and privacy.'), tx('Open Security'), 'safety'),
      if (i == 2 && xiaomi) (tx('Xiaomi: also turn on "USB debugging" and "USB debugging (Security settings)". Macros need it.'), '', ''),
      if (i == 3 && _v['vpn'] == true) (tx('A VPN is on. Turn it off until Shizuku has started.'), '', ''),
    ];
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final old = ((_v['sdk'] as num?) ?? 34) < 30;
        final steps = [
          ('g_install', tx('Install Shizuku'), tx('A free app from the Play Store. It lets Zonara use some settings of Android, only as long as you allow it.'), tx('Open Play Store'), () => GameMode.open('store')),
          ('g_dev', tx('Turn on Developer options'), tx('In About phone, tap "Build number" 7 times. On some phones it is under "Software information".'), tx('Open About phone'), () => GameMode.open('about')),
          ('g_wifi', tx('Turn on Wireless debugging'), old ? tx('This phone has Android 10 or older. Shizuku can only be started with a computer there. Its own page shows how.') : tx('In Developer options switch on "Wireless debugging". When Android asks, tick "Always allow" and tap Allow.'), old ? tx('Open Shizuku') : tx('Open settings'), () => GameMode.open(old ? 'shizuku' : 'dev')),
          ('g_pair', tx('Start Shizuku'), tx('In Shizuku tap Pairing. In Wireless debugging tap "Pair device with pairing code" and write the 6 numbers into the Shizuku notification. Then go back to Shizuku and tap Start.'), tx('Open Shizuku'), () => GameMode.open('shizuku')),
          ('g_allow', tx('Allow Zonara'), tx('Shizuku asks once. Choose "Allow all the time".'), tx('Allow'), GameMode.ask),
        ];
        final at = _at;
        return Scaffold(
          appBar: AppBar(title: Text(tx('Open all tools'))),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 2, 20, 28), children: [
            if (at == 5) ...[
              const SizedBox(height: 30),
              const Center(child: AppIcon(Icons.check_rounded, Colors.white, size: 92, fill: true)),
              const SizedBox(height: 20),
              SheetTitle(tx('All tools are open')),
              const SizedBox(height: 6),
              Text(tx('When the phone was restarted, open Shizuku and tap Start again.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: VC.sub)),
              const SizedBox(height: 10),
              BigButton(tx('Done'), () => Navigator.of(context).pop()),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: Text(tx('Needed once, about 3 minutes. Zonara sees by itself when a step is done.'), style: TextStyle(fontSize: 15.5, height: 1.4, color: VC.sub)),
              ),
              for (final (i, s) in steps.indexed) _step(i, at, s.$1, s.$2, s.$3, s.$4, s.$5),
            ],
          ]),
        );
      });

  Widget _step(int i, int at, String demo, String title, String text, String button, Future<bool> Function() f) {
    final done = i < at || (i == 1 && _v['dev'] == true), now = i == at;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: VCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          radius: 26,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: done || now ? VC.green : VC.soft),
                child: done ? Icon(Icons.check_rounded, size: 20, color: VC.on) : Text('${i + 1}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: now ? VC.on : VC.sub)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: now ? VC.text : VC.sub))),
            ]),
            if (now) ...[
              const SizedBox(height: 14),
              GameDemo(demo),
              const SizedBox(height: 14),
              Text(text, style: TextStyle(fontSize: 15.5, height: 1.42, color: VC.text)),
              for (final (note, help, where) in _blocks(i))
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(18)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(note, style: TextStyle(fontSize: 14.5, height: 1.42, color: VC.text)),
                    if (help.isNotEmpty)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => GameMode.open(where),
                        child: Padding(padding: const EdgeInsets.only(top: 10, bottom: 2), child: Text(help, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: VC.green))),
                      ),
                  ]),
                ),
              BigButton(button, () => f()),
              if ((i == 1 || i == 2) && ((_v['sdk'] as num?) ?? 34) >= 30) BigButton(tx('It is already on'), () => setState(() => _said.add(i)), soft: true),
              if (i == 3) BigButton(tx('Open Wireless debugging'), () => GameMode.open('dev'), soft: true),
            ],
          ]),
        ),
      ),
    );
  }
}
