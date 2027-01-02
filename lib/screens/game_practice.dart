import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';

/// Practice without a game: aim, and a test of the touch screen.
class GamePractice extends StatelessWidget {
  const GamePractice({super.key});

  Widget _row(BuildContext c, IconData i, String t, String s, Widget w) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: VCard(
          padding: EdgeInsets.zero,
          radius: 26,
          child: InkWell(
            onTap: () => Navigator.of(c).push(smoothRoute(w)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
              child: Row(children: [
                AppIcon(i, VC.icon, size: 48),
                const SizedBox(width: 13),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: VC.text)), Text(s, style: TextStyle(fontSize: 14, height: 1.3, color: VC.sub))])),
                Icon(Icons.chevron_right_rounded, color: VC.chevron),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Practice'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
          _row(context, Icons.adjust_rounded, tx('Quick aim'), tx('Hit the circles as fast as you can, 30 seconds.'), const AimPage(track: false)),
          _row(context, Icons.timeline_rounded, tx('Follow'), tx('Keep your finger on the moving circle, 30 seconds.'), const AimPage(track: true)),
          _row(context, Icons.grid_on_rounded, tx('Touch test'), tx('Find places of the screen that do not feel your finger.'), const TouchTest()),
        ]),
      );
}

class AimPage extends StatefulWidget {
  final bool track;
  const AimPage({super.key, required this.track});
  @override
  State<AimPage> createState() => _AimPageState();
}

class _AimPageState extends State<AimPage> with SingleTickerProviderStateMixin {
  static const _len = 30.0;
  late final Ticker _tk = createTicker(_tick);
  final _r = math.Random();
  Offset _o = const Offset(.5, .5);
  Offset? _finger;
  double _left = 0, _last = 0, _born = 0, _speed = 0, _held = 0;
  int _hits = 0, _miss = 0, _best = 0;
  bool _run = false, _over = false;
  Size _size = Size.zero;
  String get _key => widget.track ? 'aimTrack' : 'aimQuick';
  double get _rad => widget.track ? 38 : 31;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _best = p.getInt(_key) ?? 0);
    });
  }

  @override
  void dispose() {
    _tk.dispose();
    super.dispose();
  }

  Offset get _px => Offset(_rad + _o.dx * (_size.width - _rad * 2), _rad + _o.dy * (_size.height - _rad * 2));

  void _start() {
    HapticFeedback.mediumImpact();
    setState(() {
      _run = true;
      _over = false;
      _hits = _miss = 0;
      _speed = _held = _last = 0;
      _left = _len;
      _born = 0;
      _o = const Offset(.5, .5);
    });
    _tk
      ..stop()
      ..start();
  }

  void _tick(Duration d) {
    final t = d.inMicroseconds / 1e6, dt = (t - _last).clamp(0.0, .1);
    _last = t;
    _left = _len - t;
    if (widget.track) {
      _o = Offset(.5 + .44 * math.sin(t * .9) * math.cos(t * .37), .5 + .44 * math.sin(t * 1.17 + 1));
      if (_finger != null && (_finger! - _px).distance <= _rad * 1.15) _held += dt;
    }
    if (_left <= 0) {
      _end();
    } else {
      setState(() {});
    }
  }

  int get _score => widget.track ? (_held / _len * 100).round() : _hits;

  Future<void> _end() async {
    _tk.stop();
    HapticFeedback.heavyImpact();
    final s = _score, p = await SharedPreferences.getInstance();
    if (s > (p.getInt(_key) ?? 0)) await p.setInt(_key, s);
    if (mounted) {
      setState(() {
        _run = false;
        _over = true;
        _best = math.max(_best, s);
      });
    }
  }

  void _down(Offset o) {
    _finger = o;
    if (!_run || widget.track) return;
    if ((o - _px).distance <= _rad * 1.2) {
      HapticFeedback.selectionClick();
      setState(() {
        _hits++;
        _speed += _last - _born;
        _born = _last;
        Offset n;
        do {
          n = Offset(_r.nextDouble(), _r.nextDouble());
        } while ((n - _o).distance < .25);
        _o = n;
      });
    } else {
      setState(() => _miss++);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget box(String t, String v) => Expanded(child: VCard(padding: const EdgeInsets.fromLTRB(14, 11, 8, 11), radius: 22, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, maxLines: 1, style: TextStyle(fontSize: 13, color: VC.sub)), FittedBox(child: Text(v, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: VC.text)))])));
    final on = widget.track && _finger != null && (_finger! - _px).distance <= _rad * 1.15;
    return Scaffold(
      appBar: AppBar(title: Text(widget.track ? tx('Follow') : tx('Quick aim'))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Column(children: [
            Expanded(
              child: VCard(
                padding: EdgeInsets.zero,
                radius: 30,
                child: LayoutBuilder(builder: (_, b) {
                  _size = b.biggest;
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) => _down(e.localPosition),
                    onPointerMove: (e) => _finger = e.localPosition,
                    onPointerUp: (_) => _finger = null,
                    child: SizedBox.expand(
                      child: _run
                          ? Stack(children: [
                              Positioned(
                                left: _px.dx - _rad,
                                top: _px.dy - _rad,
                                child: Container(width: _rad * 2, height: _rad * 2, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, gradient: VC.fillG), child: Container(width: _rad * .7, height: _rad * .7, decoration: BoxDecoration(shape: BoxShape.circle, color: on ? const Color(0xFF5FBF7A) : const Color(0xFFE0805F)))),
                              ),
                              Positioned(right: 16, top: 12, child: Text(_left.ceil().toString(), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: VC.sub))),
                            ])
                          : Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  if (_over) Text(widget.track ? '$_score%' : '$_score', style: TextStyle(fontSize: 64, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -3, color: VC.text)) else AppIcon(widget.track ? Icons.timeline_rounded : Icons.adjust_rounded, VC.icon, size: 86),
                                  const SizedBox(height: 10),
                                  Text(_over ? (_score >= _best && _score > 0 ? tx('Your best!') : tx('Good. Once more?')) : (widget.track ? tx('Keep your finger on the circle.') : tx('Tap every circle.')), textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: VC.sub)),
                                ]),
                              ),
                            ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              if (!widget.track) ...[box(tx('Hits'), '$_hits'), const SizedBox(width: 8), box(tx('Missed'), '$_miss'), const SizedBox(width: 8), box(tx('Speed'), _hits == 0 ? '-' : '${(_speed / _hits * 1000).round()} ms'), const SizedBox(width: 8)] else ...[box(tx('On it'), '${(_held / _len * 100).round()}%'), const SizedBox(width: 8)],
              box(tx('Best'), widget.track ? '$_best%' : '$_best'),
            ]),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: FillButton(onPressed: _run ? null : _start, child: Text(_over ? tx('Again') : tx('Start')))),
          ]),
        ),
      ),
    );
  }
}

/// The whole screen is rubbed with a finger: a field that stays dark does not feel it.
class TouchTest extends StatefulWidget {
  const TouchTest({super.key});
  @override
  State<TouchTest> createState() => _TouchTestState();
}

class _TouchTestState extends State<TouchTest> {
  static const _nx = 9, _ny = 18;
  final _done = <int>{};
  final _f = <int, Offset>{};
  int _most = 0;
  bool _tip = true;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    _t?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _at(PointerEvent e, Size s) {
    _f[e.pointer] = e.localPosition;
    _most = math.max(_most, _f.length);
    final x = (e.localPosition.dx / s.width * _nx).floor(), y = (e.localPosition.dy / s.height * _ny).floor();
    if (x >= 0 && x < _nx && y >= 0 && y < _ny) _done.add(y * _nx + x);
    setState(() => _tip = false);
  }

  @override
  Widget build(BuildContext context) {
    final all = _done.length == _nx * _ny;
    return Scaffold(
      backgroundColor: const Color(0xFF0E0E0F),
      body: LayoutBuilder(builder: (_, b) {
        final s = b.biggest;
        return Stack(children: [
          Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _at(e, s),
            onPointerMove: (e) => _at(e, s),
            onPointerUp: (e) => setState(() => _f.remove(e.pointer)),
            onPointerCancel: (e) => setState(() => _f.remove(e.pointer)),
            child: RawGestureDetector(
              // the page does not slide away while the screen is rubbed
              gestures: {EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {})},
              child: CustomPaint(size: s, painter: _Cells({..._done}, [..._f.values])),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 34,
            child: Center(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
                decoration: BoxDecoration(color: const Color(0xF0252528), borderRadius: BorderRadius.circular(30)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: s.width - 140),
                    child: Text(
                      _tip ? tx('Rub the whole screen with your finger') : all ? tx('Every place works. Fingers at once: {n}', {'n': '$_most'}) : '${(_done.length * 100 / (_nx * _ny)).floor()}%   ·   ${tx('Fingers at once: {n}', {'n': '$_most'})}',
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                ]),
              ),
            ),
          ),
        ]);
      }),
    );
  }
}

class _Cells extends CustomPainter {
  final Set<int> done;
  final List<Offset> f;
  const _Cells(this.done, this.f);
  @override
  void paint(Canvas c, Size s) {
    final w = s.width / _TouchTestState._nx, h = s.height / _TouchTestState._ny;
    final on = Paint()..color = const Color(0xFFCDB994), off = Paint()..color = const Color(0xFF1E1E21);
    for (var i = 0; i < _TouchTestState._nx * _TouchTestState._ny; i++) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(i % _TouchTestState._nx * w + 1.5, i ~/ _TouchTestState._nx * h + 1.5, w - 3, h - 3), const Radius.circular(7)), done.contains(i) ? on : off);
    }
    for (final o in f) {
      c.drawCircle(o, 34, Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_Cells o) => true;
}
