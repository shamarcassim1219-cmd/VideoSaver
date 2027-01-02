import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/lang.dart';
import '../core/pill_nav.dart';
import '../core/plan_badge.dart';
import '../core/smooth_route.dart';
import '../core/steady.dart';
import '../core/theme.dart';
import '../core/wa_push.dart';
import 'buy_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// SteadyNet: keeps the mobile internet awake (free), and makes a stuck line new again (Pro).
class SteadyPage extends StatefulWidget {
  const SteadyPage({super.key});
  @override
  State<SteadyPage> createState() => _SteadyPageState();
}

class _SteadyPageState extends State<SteadyPage> with WidgetsBindingObserver {
  Map<String, dynamic> _v = const {};
  Timer? _t;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Steady.tellPro().whenComplete(_look);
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
      final v = await Steady.view();
      if (mounted) setState(() => _v = v);
    } catch (_) {}
  }

  bool get _on => _v['on'] == true;
  int get _speed => (_v['speed'] as num?)?.toInt() ?? 5;

  Future<void> _set(Map<String, Object> m) async {
    HapticFeedback.selectionClick();
    await Steady.set(m);
    await _look();
  }

  /// Once, before it is switched on for the first time: it costs battery. False = not now.
  Future<bool> _battery() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('steadyBattery') ?? false) return true;
    if (!mounted) return false;
    final yes = await cardSheet<bool>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Center(child: AppIcon(Icons.battery_alert_rounded, Colors.white, size: 76, fill: true)),
        const SizedBox(height: 16),
        SheetTitle(tx('Uses more battery')),
        const SizedBox(height: 6),
        Text(tx('SteadyNet works all the time, also with the screen off. It rests when the battery is below 20%.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: VC.sub)),
        BigButton(tx('Turn on'), () => Navigator.pop(c, true)),
      ]),
    );
    if (yes != true) return false;
    await p.setBool('steadyBattery', true);
    // without this Android stops everything in its deep sleep
    if ((await WaPush.awake()).battery) await WaPush.askBattery();
    return true;
  }

  Future<void> _power() async {
    HapticFeedback.mediumImpact();
    if (!Steady.isApple && !_on && !await _battery()) return;
    if (!mounted) return;
    setState(() => _v = {..._v, 'on': !_on});
    await (_v['on'] == true ? Steady.start() : Steady.stop());
    await _look();
  }

  /// True = Pro is here. Else the packages open.
  Future<bool> _pro() async {
    if (Steady.pro) return true;
    await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const BuyScreen()));
    await Steady.tellPro();
    return false;
  }

  /// True = Airplane mode may be switched. Else the guide opens.
  Future<bool> _touch() async {
    if (_v['touch'] == true) return true;
    await Navigator.of(context).push(smoothRoute(const SteadyTouchPage()));
    await _look();
    return _v['touch'] == true;
  }

  Future<void> _refresh() async {
    if (Steady.isApple) {
      await Navigator.of(context).push(smoothRoute(const SteadyShortcutPage()));
      return;
    }
    if (!await _pro() || !await _touch()) return;
    if (!await Steady.refresh() && mounted) _toast(context, tx('Not now. Unlock the phone, end the call and try again.'));
    await _look();
  }

  Future<void> _auto(bool v) async {
    if (v && (!await _pro() || !await _touch())) return;
    await _set({'auto': v});
    if (v && !_on) await _power();
  }

  Future<void> _tile() async {
    if (((_v['sdk'] as num?) ?? 0) >= 33) {
      await Steady.tile();
    } else {
      _toast(context, tx('Pull down the top panel, tap the pencil and add SteadyNet.'));
    }
  }

  Future<void> _address() async {
    final c = TextEditingController(text: '${_v['address'] ?? ''}');
    final t = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tx('Own address')),
        content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.url, decoration: InputDecoration(hintText: tx('Like game.example.com'))),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('cancel'))), TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK'))],
      ),
    );
    if (t == null) return;
    if (!await Steady.set({'address': t}) && mounted) _toast(context, tx('This is not an address.'));
    await _look();
  }

  (String, Color) get _state => switch (_v['state']) {
        'wifi' => (tx('On Wi-Fi: resting'), VC.sub),
        'battery' => (tx('Battery is low: resting'), VC.sub),
        'stuck' => (tx('The net is stuck'), VC.red),
        'refresh' => (tx('Refreshing the net'), VC.green),
        'none' => (tx('No signal'), VC.red),
        'live' => (tx('Net is on'), VC.green),
        _ => (tx(Steady.isApple ? 'Works while Zonara is open' : 'Keeps your mobile data awake'), VC.sub),
      };

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('SteadyNet')),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 2, 20, 28), children: [
            _top(),
            const SizedBox(height: 18),
            _speeds(),
            const SizedBox(height: 14),
            if (Steady.isApple)
              _group([
                _row(Icons.flight_rounded, tx('Refresh now'), onTap: _refresh),
                _row(Icons.receipt_long_rounded, tx('Log'), onTap: () => Navigator.of(context).push(smoothRoute(const SteadyLog()))),
              ])
            else ...[
              _proPart(),
              const SizedBox(height: 14),
              _group([
                _row(Icons.dns_rounded, tx('Own address'), sub: '${_v['address'] ?? ''}', onTap: _address),
                if (_v['tile'] != true) _row(Icons.widgets_rounded, tx('Button in the top panel'), onTap: _tile),
                _row(Icons.receipt_long_rounded, tx('Log'), onTap: () => Navigator.of(context).push(smoothRoute(const SteadyLog()))),
              ]),
            ],
          ]),
        ),
      );

  Widget _top() {
    final (text, color) = _state;
    final ping = (_v['ping'] as num?)?.toInt() ?? -1;
    final live = _on && _v['state'] == 'live' && ping >= 0, bad = _on && (_v['state'] == 'stuck' || _v['state'] == 'none');
    return Column(children: [
      SizedBox(
        height: 236,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(child: _Waves(on: live || _v['state'] == 'refresh', color: bad ? VC.red : VC.green)),
          Semantics(
            button: true,
            toggled: _on,
            label: 'SteadyNet',
            child: GestureDetector(
              onTap: _power,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                width: 156,
                height: 156,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: _on ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: VC.fill) : null,
                  color: _on ? null : VC.card,
                  border: _on ? null : Border.all(color: VC.rowLine, width: 1.5),
                  boxShadow: _on ? [BoxShadow(color: (bad ? VC.red : VC.green).withAlpha(80), blurRadius: 40, spreadRadius: 2)] : null,
                ),
                child: live
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('$ping', style: TextStyle(fontSize: 50, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -1.8, color: VC.on, fontFeatures: const [FontFeature.tabularFigures()])),
                        Text('ms', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: VC.on)),
                      ])
                    : Icon(Icons.power_settings_new_rounded, size: 62, color: _on ? VC.on : VC.icon),
              ),
            ),
          ),
        ]),
      ),
      Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: color)),
      const SizedBox(height: 16),
      VCard(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
        radius: 28,
        child: Row(children: [
          if (!Steady.isApple) SizedBox(width: 86, child: _flow(Icons.arrow_downward_rounded, tx('Download'), _v['down'])),
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: SizedBox(height: 52, child: CustomPaint(painter: _Bars([for (final x in (_v['pings'] as List? ?? const [])) (x as num).toInt()], VC.green, VC.red, VC.rowLine))))),
          if (!Steady.isApple) SizedBox(width: 86, child: _flow(Icons.arrow_upward_rounded, tx('Upload'), _v['up'])),
        ]),
      ),
    ]);
  }

  /// What Pro does here, as four tiles. Without Pro: one button that opens the packages; with it: no lock anywhere.
  Widget _proPart() {
    final pro = Steady.pro, auto = pro && _v['auto'] == true;
    final days = [for (final d in (_v['days'] as List? ?? const [])) ((d as Map)['stuck'] as num? ?? 0).toInt()];
    Widget two(Widget a, Widget b) => IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: VC.dark ? const Color(0x66BFD4EA) : const Color(0x99A9BDD3), width: 1.2),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: VC.dark ? const [Color(0xFF26303C), Color(0xFF1A1B20)] : const [Color(0xFFE9F1FA), Color(0xFFFBFCFE)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            Expanded(child: Text(tx(pro ? 'Your Pro net' : 'A net that wakes itself'), style: TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -.3, color: VC.text))),
            const SizedBox(width: 10),
            const PlanBadge(premium: false, size: 25),
          ]),
        ),
        const SizedBox(height: 14),
        two(
          _ProTile(Icons.flight_rounded, tx('Refresh now'), pro, _refresh),
          _ProTile(Icons.autorenew_rounded, tx('Auto refresh'), pro, () => _auto(!auto), on: auto, sub: pro ? tx(auto ? 'On' : 'Off') : ''),
        ),
        const SizedBox(height: 10),
        two(
          _ProTile(Icons.sports_esports_rounded, tx('Game mode'), pro, () async {
            if (await _pro() && mounted) await Navigator.of(context).push(smoothRoute(const SteadyGames()));
          }),
          _ProTile(Icons.insights_rounded, tx('Last 7 days'), pro, () async {
            if (await _pro() && mounted) await Navigator.of(context).push(smoothRoute(SteadyReport(_v)));
          }, bars: pro ? days : const []),
        ),
        if (!pro) ...[
          const SizedBox(height: 14),
          SizedBox(
            height: 54,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(27), gradient: const LinearGradient(colors: [Color(0xFFF4F9FF), Color(0xFFBCD3EC)]), boxShadow: const [BoxShadow(color: Color(0x337FA9D6), blurRadius: 22, offset: Offset(0, 6))]),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(27),
                  onTap: _pro,
                  child: Center(child: Text(tx('Get Pro'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF17283B)))),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  /// How fast it goes right now.
  Widget _flow(IconData icon, String name, Object? v) {
    final b = (v as num?)?.toDouble() ?? 0, mb = b >= 1000 * 1000;
    final n = mb ? (b / 1000000).toStringAsFixed(b >= 10000000 ? 0 : 1) : '${(b / 1000).round()}';
    return Semantics(
      label: '$name $n ${mb ? 'MB/s' : 'KB/s'}',
      excludeSemantics: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 22, color: VC.icon),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, child: Text(n, maxLines: 1, style: TextStyle(fontSize: 23, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -.5, color: VC.text, fontFeatures: const [FontFeature.tabularFigures()]))),
        Text(mb ? 'MB/s' : 'KB/s', maxLines: 1, style: TextStyle(fontSize: 12.5, color: VC.sub)),
      ]),
    );
  }

  Widget _speeds() => Container(
        height: 50,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(25)),
        child: Row(children: [
          for (final (n, t) in [if (!Steady.isApple) (0, tx('Smart')), (2, tx('Turbo')), (5, '5s'), (10, '10s'), (15, '15s'), (30, '30s')])
            Expanded(
              flex: n < 5 ? 4 : 3,
              child: Semantics(
                button: true,
                selected: _speed == n,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    if (n == 0 && !await _pro()) return;
                    await _set({'speed': n});
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _speed == n ? VC.green : Colors.transparent, borderRadius: BorderRadius.circular(21)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (n == 0 && !Steady.pro) Padding(padding: const EdgeInsets.only(right: 3), child: Icon(Icons.lock_rounded, size: 13, color: VC.sub)),
                        Text(t, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _speed == n ? VC.on : VC.text)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _group(List<Widget> rows) => VCard(
        padding: EdgeInsets.zero,
        radius: 28,
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[if (i > 0) Divider(height: .6, thickness: .6, indent: 67, color: VC.rowLine), r],
        ]),
      );

  Widget _row(IconData icon, String title, {String sub = '', VoidCallback? onTap}) => MergeSemantics(
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 14, 6),
              child: Row(children: [
                AppIcon(icon, VC.icon, size: 38),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: VC.text)),
                    if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: VC.sub)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: VC.chevron),
              ]),
            ),
          ),
        ),
      );
}

/// One thing that Pro does: with a lock until it is there.
class _ProTile extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final bool open, on;
  final List<int> bars;
  final VoidCallback onTap;
  const _ProTile(this.icon, this.title, this.open, this.onTap, {this.on = false, this.sub = '', this.bars = const []});
  @override
  Widget build(BuildContext context) {
    final top = bars.fold(1, math.max), ink = on ? VC.on : VC.text;
    return Semantics(
      button: true,
      toggled: sub.isEmpty ? null : on,
      child: Material(
        color: on ? VC.green : (VC.dark ? const Color(0x14FFFFFF) : const Color(0xCCFFFFFF)),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 14, 13, 13),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Icon(icon, size: 27, color: on ? VC.on : VC.icon),
                const Spacer(),
                if (!open) Icon(Icons.lock_rounded, size: 17, color: VC.sub),
                for (final b in bars) Container(width: 5, height: 5 + 19 * b / top, margin: const EdgeInsets.only(left: 3), decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(3))),
              ]),
              const SizedBox(height: 14),
              Text(title, style: TextStyle(fontSize: 15.5, height: 1.2, fontWeight: FontWeight.w700, color: ink)),
              if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 13, color: on ? VC.on : VC.sub)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Rings around the button; they go out from it while the net is kept awake.
class _Waves extends StatefulWidget {
  final bool on;
  final Color color;
  const _Waves({required this.on, required this.color});
  @override
  State<_Waves> createState() => _WavesState();
}

class _WavesState extends State<_Waves> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600), value: .35);

  void _go() => widget.on && !MediaQuery.disableAnimationsOf(context) ? (_c.isAnimating ? null : _c.repeat()) : _c.stop();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _go();
  }

  @override
  void didUpdateWidget(_Waves old) {
    super.didUpdateWidget(old);
    _go();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _WavePaint(_c, widget.on, widget.color)));
}

class _WavePaint extends CustomPainter {
  final Animation<double> t;
  final bool on;
  final Color color;
  _WavePaint(this.t, this.on, this.color) : super(repaint: t);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), p = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 3; i++) {
      final x = on ? (t.value + i / 3) % 1 : (i + 1) / 3.4;
      canvas.drawCircle(c, 78 + 38 * x, p..strokeWidth = on ? 2.4 - 1.4 * x : 1.2..color = color.withAlpha(((on ? 150 : 46) * (1 - x)).round()));
    }
  }

  @override
  bool shouldRepaint(_WavePaint old) => old.on != on || old.color != color;
}

/// The last answers: a bar each, a red one where nothing came.
class _Bars extends CustomPainter {
  final List<int> l;
  final Color on, bad, none;
  const _Bars(this.l, this.on, this.bad, this.none);
  @override
  void paint(Canvas canvas, Size size) {
    const n = 40;
    // one slow answer must not make all the others look like nothing
    final good = l.where((x) => x >= 0).toList()..sort();
    final w = size.width / n, top = math.max(120, good.isEmpty ? 0 : good[good.length ~/ 2] * 2);
    for (var i = 0; i < n; i++) {
      final k = i - (n - l.length), v = k < 0 ? 0 : l[k], h = v < 0 ? size.height : math.min(size.height, math.max(4.0, size.height * v / top));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(i * w + 1, size.height - h, math.max(1, w - 2), h), const Radius.circular(3)), Paint()..color = k < 0 ? none : v < 0 ? bad : on);
    }
  }

  @override
  bool shouldRepaint(_Bars old) => true;
}

/// How Airplane mode is allowed, step by step. Closes by itself when it is done.
class SteadyTouchPage extends StatefulWidget {
  const SteadyTouchPage({super.key});
  @override
  State<SteadyTouchPage> createState() => _SteadyTouchPageState();
}

class _SteadyTouchPageState extends State<SteadyTouchPage> {
  Timer? _t;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _look();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _look());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final v = await Steady.view();
      if (!mounted || _done) return;
      if (v['touch'] == true && ModalRoute.of(context)?.isCurrent == true) {
        _done = true;
        _toast(context, tx('Ready'));
        Navigator.of(context).pop();
      }
    } catch (_) {}
  }

  Widget _step(int n, String t, String button, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: VCard(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          radius: 28,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 30, height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: Text('$n', style: TextStyle(fontWeight: FontWeight.w700, color: VC.on))),
              const SizedBox(width: 12),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: Text(t, style: TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w500, color: VC.text)))),
            ]),
            BigButton(button, f),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Allow Airplane mode'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 28), children: [
          Text(tx('Choose Zonara as the digital assistant app. Then it can switch Airplane mode on and off. It does not listen to you.'), style: TextStyle(fontSize: 16, height: 1.4, color: VC.sub)),
          _step(1, tx('Tap Digital assistant app and choose Zonara'), tx('Open settings'), Steady.touch),
          _step(2, tx('Or do it yourself: Airplane mode on, 3 seconds, off'), tx('Airplane mode'), Steady.hand),
          Padding(padding: const EdgeInsets.fromLTRB(6, 16, 6, 0), child: Text(tx('Google Assistant or Gemini no longer opens with the button of the phone.'), style: TextStyle(fontSize: 14, height: 1.4, color: VC.sub))),
        ]),
      );
}

/// iPhone: no app may switch Airplane mode. The own Shortcuts app may, so this shows how it is made once, and starts it.
class SteadyShortcutPage extends StatelessWidget {
  const SteadyShortcutPage({super.key});

  Future<void> _open(BuildContext c, String u) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && c.mounted) _toast(c, tx('The Shortcuts app is not on this iPhone.'));
  }

  Widget _step(int n, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 30, height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: Text('$n', style: TextStyle(fontWeight: FontWeight.w700, color: VC.on))),
          const SizedBox(width: 12),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: Text(t, style: TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w500, color: VC.text)))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Refresh now'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 28), children: [
          BigButton(tx('Refresh now'), () => _open(context, 'shortcuts://run-shortcut?name=Zonara')),
          const SizedBox(height: 18),
          Text(tx('Make it once'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: VC.text)),
          const SizedBox(height: 8),
          VCard(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            radius: 28,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _step(1, tx('Open Shortcuts and tap +')),
              _step(2, tx('Add: Set Airplane Mode, On')),
              _step(3, tx('Add: Wait, 3 seconds')),
              _step(4, tx('Add: Set Airplane Mode, Off')),
              _step(5, tx('Name it Zonara')),
              BigButton(tx('Open Shortcuts'), () => _open(context, 'shortcuts://')),
            ]),
          ),
        ]),
      );
}

/// The games of this phone. A tap starts one, and the net stays wide awake until you are back.
class SteadyGames extends StatefulWidget {
  const SteadyGames({super.key});
  @override
  State<SteadyGames> createState() => _SteadyGamesState();
}

class _SteadyGamesState extends State<SteadyGames> {
  List<Map>? _l;

  @override
  void initState() {
    super.initState();
    Steady.games().then((l) => l, onError: (_) => const <Map>[]).then((l) {
      if (mounted) setState(() => _l = l);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Game mode'))),
      body: l == null
          ? Center(child: CircularProgressIndicator(color: VC.green))
          : l.isEmpty
              ? Center(child: Text(tx('No games on this phone.'), style: TextStyle(fontSize: 16, color: VC.sub)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 28),
                  itemCount: l.length,
                  itemBuilder: (_, i) => ListTile(
                    minTileHeight: 66,
                    leading: ClipRRect(borderRadius: BorderRadius.circular(13), child: l[i]['icon'] is Uint8List ? Image.memory(l[i]['icon'] as Uint8List, width: 46, height: 46, gaplessPlayback: true) : const SizedBox(width: 46, height: 46)),
                    title: Text('${l[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: VC.text)),
                    trailing: Icon(Icons.play_circle_fill_rounded, size: 34, color: VC.green),
                    onTap: () => Steady.play('${l[i]['id']}'),
                  ),
                ),
    );
  }
}

/// How often the net was stuck, and how often it came back.
class SteadyReport extends StatelessWidget {
  final Map<String, dynamic> v;
  const SteadyReport(this.v, {super.key});

  @override
  Widget build(BuildContext context) {
    final days = [for (final d in (v['days'] as List? ?? const [])) (d as Map)].reversed.toList();
    int sum(String k) => days.fold(0, (a, d) => a + ((d[k] as num?)?.toInt() ?? 0));
    String avg(int s, int n) => n == 0 ? '-' : '${s ~/ n} ms';
    int fixed(Map d) => ((d['self'] as num?)?.toInt() ?? 0) + ((d['fixed'] as num?)?.toInt() ?? 0);
    Widget box(String t, String n) => Expanded(
          child: VCard(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
            radius: 26,
            child: Column(children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(n, maxLines: 1, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6, color: VC.text))),
              FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: TextStyle(fontSize: 13.5, color: VC.sub))),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tx('Last 7 days'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 28), children: [
        Row(children: [box(tx('Stuck'), '${sum('stuck')}'), const SizedBox(width: 10), box(tx('Fixed'), '${days.fold(0, (a, d) => a + fixed(d))}'), const SizedBox(width: 10), box(tx('Average'), avg(sum('sum'), sum('n')))]),
        const SizedBox(height: 14),
        for (final d in days)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
            child: Row(children: [
              Expanded(child: Text('${d['d']}', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: VC.text))),
              Text('${d['stuck']} / ${fixed(d)}', style: TextStyle(fontSize: 15, color: VC.sub)),
              SizedBox(width: 84, child: Text(avg((d['sum'] as num).toInt(), (d['n'] as num).toInt()), textAlign: TextAlign.right, style: TextStyle(fontSize: 15, color: VC.sub))),
            ]),
          ),
      ]),
    );
  }
}

/// What came back, the newest first.
class SteadyLog extends StatefulWidget {
  const SteadyLog({super.key});
  @override
  State<SteadyLog> createState() => _SteadyLogState();
}

class _SteadyLogState extends State<SteadyLog> {
  List<Map> _l = const [];
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _look();
    _t = Timer.periodic(const Duration(seconds: 2), (_) => _look());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final v = await Steady.view();
      if (mounted) setState(() => _l = [for (final x in (v['log'] as List? ?? const [])) x as Map]);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Log'))),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
          itemCount: _l.length,
          itemBuilder: (_, i) {
            final t = DateTime.fromMillisecondsSinceEpoch((_l[i]['at'] as num).toInt()), s = '${_l[i]['t']}';
            String two(int x) => '$x'.padLeft(2, '0');
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Text('${two(t.hour)}:${two(t.minute)}:${two(t.second)}', style: TextStyle(fontSize: 15, color: VC.sub, fontFeatures: const [FontFeature.tabularFigures()])),
                const Spacer(),
                Text(s, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: s == '-' || s == 'stuck' || s.endsWith('failed') ? VC.red : VC.text)),
              ]),
            );
          },
        ),
      );
}
