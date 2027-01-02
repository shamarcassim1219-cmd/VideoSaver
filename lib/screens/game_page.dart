import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/game_mode.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/pill_nav.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'game_access.dart';
import 'howto_page.dart' show HowToVideo;
import 'game_practice.dart';
import 'game_tools.dart';

/// Game Mode: how the phone is, the games, and the way to the tools.
class GamePage extends StatefulWidget {
  final bool access; // straight to the Shizuku page
  const GamePage({super.key, this.access = false});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  Map<String, dynamic> _v = const {};
  List<Map>? _games;
  int _ping = -1;
  Timer? _t;
  int _tick = 0;

  Map<String, dynamic>? _howTo; // the video from Shamar for this page

  @override
  void initState() {
    super.initState();
    BotApi.I.howTo().then((l) {
      final v = l.where((x) => x['game'] == true).firstOrNull;
      if (mounted && v != null) setState(() => _howTo = v);
    }).catchError((_) {});
    WidgetsBinding.instance.addObserver(this);
    GameMode.start();
    _look();
    _load();
    _t = Timer.periodic(const Duration(seconds: 2), (_) => _look());
    if (widget.access) WidgetsBinding.instance.addPostFrameCallback((_) => _go(const GameAccessPage()));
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
    final st = WidgetsBinding.instance.lifecycleState;
    if (st != null && st != AppLifecycleState.resumed) return;
    try {
      final v = await GameMode.view();
      if (mounted) setState(() => _v = v);
    } catch (_) {}
    if (_tick++ % 4 == 0) {
      final p = await GameMode.ping();
      if (mounted) setState(() => _ping = p);
    }
  }

  Future<void> _load() async {
    final l = await GameMode.games();
    if (mounted) setState(() => _games = l);
  }

  Future<void> _go(Widget w) async {
    await Navigator.of(context).push(smoothRoute(w));
    await _look();
  }

  String get _on => '${_v['on'] ?? ''}';

  Future<void> _play(Map g) async {
    HapticFeedback.mediumImpact();
    if (_v['overlay'] != true) {
      final yes = await cardSheet<bool>(
        context,
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const GameDemo('open'),
          const SizedBox(height: 16),
          SheetTitle(tx('Show tools over the game')),
          const SizedBox(height: 6),
          Text(tx('Find Zonara in the list and switch it on. Only needed once.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: VC.sub)),
          if (((_v['sdk'] as num?) ?? 34) >= 35)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(tx('Is the switch grey? Open App info, tap the three dots and "Allow restricted settings".'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: VC.sub)),
            ),
          BigButton(tx('Open settings'), () => Navigator.pop(c, true)),
        ]),
      );
      if (yes == true) await GameMode.open('overlay');
      return;
    }
    final ok = await GameMode.play('${g['id']}');
    if (!ok && mounted) _say(tx('This game could not be opened.'));
  }

  void _say(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _add() async {
    final id = await Navigator.of(context).push<String>(smoothRoute(const _AddGame()));
    if (id == null) return;
    await GameMode.add(id);
    await _load();
  }

  Future<void> _hold(Map g) async {
    HapticFeedback.selectionClick();
    final yes = await cardSheet<bool>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: _icon(g, 72)),
        const SizedBox(height: 14),
        SheetTitle('${g['name']}'),
        BigButton(tx('Remove from the list'), () => Navigator.pop(c, true), danger: true),
      ]),
    );
    if (yes != true) return;
    await GameMode.remove('${g['id']}');
    await _load();
  }

  static Widget _icon(Map g, double s) => ClipRRect(
        borderRadius: BorderRadius.circular(s * .29),
        child: g['icon'] is Uint8List ? Image.memory(g['icon'] as Uint8List, width: s, height: s, gaplessPlayback: true, errorBuilder: (_, __, ___) => AppIcon(Icons.sports_esports_rounded, VC.icon, size: s)) : AppIcon(Icons.sports_esports_rounded, VC.icon, size: s),
      );

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tx('Game Mode')), actions: [
            if (_howTo != null)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton.icon(onPressed: () => _go(HowToVideo(video: _howTo!)), icon: const Icon(Icons.play_circle_fill_rounded, size: 22), label: Text(tx('How to use'))),
              ),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
            _phone(),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: _big(Icons.grid_view_rounded, tx('Tools'), () => _go(GameTools(shizuku: _v['shizuku'] == 'ready', set: (_v['set'] as Map?) ?? const {})))),
              const SizedBox(width: 12),
              Expanded(child: _big(Icons.adjust_rounded, tx('Practice'), () => _go(const GamePractice()))),
            ]),
            if (_v.isNotEmpty && _v['shizuku'] != 'ready') ...[const SizedBox(height: 12), _access()],
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 22, 6, 4),
              child: Text(tx('My games'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: VC.text)),
            ),
            if (_games == null)
              Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: VC.green)))
            else ...[
              for (final g in _games!) _game(g),
              _addRow(),
            ],
            if (GameMode.sessions(_v).isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
                child: Text(tx('Last games'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: VC.text)),
              ),
              for (final s in GameMode.sessions(_v).take(5)) _last(s),
            ],
          ]),
        ),
      );

  Widget _phone() {
    final temp = (_v['temp'] as num?)?.toDouble() ?? 0, bat = (_v['battery'] as num?)?.toInt() ?? 0, free = (_v['free'] as num?)?.toInt() ?? 0;
    final word = temp >= 43 ? tx('Too hot') : temp >= 39 ? tx('Warm') : bat > 0 && bat < 15 ? tx('Battery is low') : tx('Ready');
    Widget n(String a, String b) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(a, maxLines: 1, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -.5, color: VC.onCard))),
            FittedBox(fit: BoxFit.scaleDown, child: Text(b, maxLines: 1, style: const TextStyle(fontSize: 13, color: VC.onCardSub))),
          ]),
        );
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 14, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_on.isEmpty ? tx('Your phone') : tx('A game is open'), style: const TextStyle(fontSize: 14, color: VC.onCardSub)),
          Row(children: [
            Expanded(child: Text(word, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 31, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -1, color: VC.onCard))),
            if (_on.isNotEmpty)
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: VC.onCard, foregroundColor: Look.pearl, shape: const StadiumBorder()),
                onPressed: () async {
                  await GameMode.end();
                  await Future<void>.delayed(const Duration(milliseconds: 300));
                  await _look();
                },
                child: Text(tx('End')),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [n('${temp.round()}°', tx('Heat')), const SizedBox(width: 8), n('$bat%', tx('Battery')), const SizedBox(width: 8), n(_ping < 0 ? '-' : '$_ping ms', tx('Ping')), const SizedBox(width: 8), n('${(free / 1024).toStringAsFixed(1)} GB', tx('Free RAM'))]),
        ]),
      ),
    );
  }

  Widget _big(IconData i, String t, VoidCallback f) => VCard(
        padding: EdgeInsets.zero,
        radius: 26,
        child: InkWell(
          onTap: f,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(children: [AppIcon(i, VC.icon, size: 42), const SizedBox(width: 11), Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(t, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: VC.text))))]),
          ),
        ),
      );

  Widget _access() => VCard(
        padding: EdgeInsets.zero,
        radius: 26,
        child: InkWell(
          onTap: () => _go(const GameAccessPage()),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
            child: Row(children: [
              AppIcon(Icons.lock_open_rounded, VC.icon, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tx('Open all tools'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: VC.text)),
                  Text(tx('Macro, FPS and more. Set up Shizuku once.'), style: TextStyle(fontSize: 13.5, height: 1.3, color: VC.sub)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: VC.chevron),
            ]),
          ),
        ),
      );

  Widget _game(Map g) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: VCard(
          padding: EdgeInsets.zero,
          radius: 26,
          child: InkWell(
            onTap: () => _play(g),
            onLongPress: () => _hold(g),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              child: Row(children: [
                _icon(g, 50),
                const SizedBox(width: 13),
                Expanded(child: Text('${g['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: VC.text))),
                const SizedBox(width: 8),
                ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    decoration: ShapeDecoration(shape: const StadiumBorder(), gradient: VC.fillG),
                    child: Text(_on == g['id'] ? tx('Open') : tx('Play'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: VC.on)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _addRow() => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: _add,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), border: Border.all(color: VC.line)),
            child: Row(children: [AppIcon(Icons.add_rounded, VC.icon, size: 46), const SizedBox(width: 13), Text(tx('Add a game'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: VC.text))]),
          ),
        ),
      );

  Widget _last(Map s) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: VCard(
          padding: EdgeInsets.zero,
          radius: 22,
          child: InkWell(
            onTap: () => _go(GameReport(s)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
              child: Row(children: [
                Expanded(child: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: VC.text))),
                Text(GameReport.time((s['ms'] as num).toInt()), style: TextStyle(fontSize: 14, color: VC.sub)),
                Icon(Icons.chevron_right_rounded, color: VC.chevron),
              ]),
            ),
          ),
        ),
      );
}

/// Every app of the phone, the games first.
class _AddGame extends StatefulWidget {
  const _AddGame();
  @override
  State<_AddGame> createState() => _AddGameState();
}

class _AddGameState extends State<_AddGame> {
  List<Map>? _l;
  String _q = '';

  @override
  void initState() {
    super.initState();
    GameMode.games(all: true).then((l) {
      if (mounted) setState(() => _l = l);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = _l?.where((g) => '${g['name']}'.toLowerCase().contains(_q)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Add a game'))),
      body: l == null
          ? Center(child: CircularProgressIndicator(color: VC.green))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
              itemCount: l.length + 1,
              itemBuilder: (_, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                    child: TextField(onChanged: (v) => setState(() => _q = v.trim().toLowerCase()), decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tx('Search'), filled: true, fillColor: VC.soft, border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none))),
                  );
                }
                final g = l[i - 1];
                return ListTile(
                  minTileHeight: 64,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  leading: _GamePageState._icon(g, 46),
                  title: Text('${g['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: VC.text)),
                  trailing: Icon(Icons.add_circle_rounded, color: VC.green),
                  onTap: () => Navigator.pop(context, '${g['id']}'),
                );
              },
            ),
    );
  }
}

/// How a game went.
class GameReport extends StatelessWidget {
  final Map s;
  const GameReport(this.s, {super.key});

  static String time(int ms) {
    final m = ms ~/ 60000;
    return m < 1 ? '${ms ~/ 1000} s' : m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
  }

  @override
  Widget build(BuildContext context) {
    final temps = [for (final t in (s['temps'] as List? ?? const [])) (t as num).toDouble()], top = (s['top'] as num?)?.toDouble() ?? 0;
    final ping = (s['ping'] as num?)?.toInt() ?? -1, fps = (s['fps'] as num?)?.toInt() ?? -1, used = (s['battery'] as num?)?.toInt() ?? 0, min = ((s['ms'] as num) / 60000);
    final nets = [for (final n in (s['nets'] as List? ?? const [])) (n as num).toInt()], lost = (s['lost'] as num?)?.toInt() ?? -1, stuck = (s['stuck'] as num?)?.toInt() ?? 0;
    final most = nets.fold(120, (a, b) => b > a ? b : a);
    final low = temps.isEmpty ? 0.0 : temps.reduce((a, b) => a < b ? a : b) - 2, high = top + 1;
    Widget box(String t, String v) => Expanded(child: VCard(padding: const EdgeInsets.fromLTRB(16, 14, 12, 14), radius: 24, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: TextStyle(fontSize: 13.5, color: VC.sub)), FittedBox(child: Text(v, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5, color: VC.text)))])));
    final tip = top >= 43
        ? tx('The phone got very hot. Lower the graphics, and take the cover off while you play.')
        : min > 5 && used / min > .7
            ? tx('The battery went down fast. A lower refresh rate helps.')
            : ping > 120 || lost >= 5 || stuck > 0
                ? tx('The line was slow. Try Wi-Fi, or another place.')
                : tx('Everything was fine.');
    return Scaffold(
      appBar: AppBar(title: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
        Center(child: Text(time((s['ms'] as num).toInt()), style: TextStyle(fontSize: 46, fontWeight: FontWeight.w700, letterSpacing: -2, color: VC.text))),
        const SizedBox(height: 14),
        if (temps.length > 1)
          VCard(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 18),
            radius: 28,
            child: Column(children: [
              Row(children: [Expanded(child: Text(tx('Heat'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: VC.text))), Text(tx('highest {n}°', {'n': '${top.round()}'}), style: TextStyle(fontSize: 14, color: VC.sub))]),
              const SizedBox(height: 14),
              SizedBox(
                height: 96,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final t in temps) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: FractionallySizedBox(heightFactor: ((t - low) / (high - low)).clamp(.08, 1.0), child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), color: t >= 43 ? const Color(0xFFE0805F) : VC.greenDark)))))
                ]),
              ),
            ]),
          ),
        if (nets.length > 1) ...[
          const SizedBox(height: 12),
          VCard(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 18),
            radius: 28,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text(tx('Network'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: VC.text))), Text(tx('highest {n} ms', {'n': '${nets.fold(0, (a, b) => b > a ? b : a)}'}), style: TextStyle(fontSize: 14, color: VC.sub))]),
              const SizedBox(height: 14),
              SizedBox(
                height: 76,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final n in nets) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1.2), child: FractionallySizedBox(heightFactor: n < 0 ? 1 : (n / most).clamp(.06, 1.0), child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: n < 0 ? const Color(0xFFE0705F) : VC.green))))),
                ]),
              ),
              const SizedBox(height: 12),
              Text('${tx('Lost answers')}: ${lost < 0 ? '-' : '$lost%'}   ·   ${stuck == 0 ? tx('Never stuck') : tx('Stuck: {n}', {'n': '$stuck'})}', style: TextStyle(fontSize: 14, color: VC.sub)),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [box(tx('Battery used'), '$used%'), const SizedBox(width: 12), box(tx('Ping'), ping < 0 ? '-' : '$ping ms')]),
        const SizedBox(height: 12),
        Row(children: [box('FPS', fps < 0 ? '-' : '$fps'), const SizedBox(width: 12), box(tx('Recordings'), '${s['videos'] ?? 0}')]),
        const SizedBox(height: 12),
        VCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          radius: 24,
          child: Row(children: [AppIcon(Icons.lightbulb_rounded, VC.icon, size: 40), const SizedBox(width: 13), Expanded(child: Text(tip, style: TextStyle(fontSize: 15, height: 1.35, color: VC.text)))]),
        ),
      ]),
    );
  }
}
