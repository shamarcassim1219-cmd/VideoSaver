import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/plan_badge.dart';
import '../core/theme.dart';

/// Free days on a special day (New Year's night, ...). Shamar sets the time, the days, the reason and the look; the gift falls from the
/// top at that moment while the app is open, or the next time it is opened. It is there until it is claimed or over.
class DropGift {
  DropGift._();
  static final I = DropGift._();

  /// What can be claimed now (also a row in Settings).
  final now = ValueNotifier<Map<String, dynamic>?>(null);
  Timer? _at;
  String _shown = ''; // it falls once for each id; the server gives a new one every 30 minutes until it is claimed
  DateTime _shownAt = DateTime(2000);
  bool _open = false;

  /// Every minute while the app is open: a gift that is still not claimed comes again after 30 minutes.
  Future<void> again(BuildContext Function() ctx, bool Function() alive) async {
    if (now.value == null || _open || DateTime.now().difference(_shownAt) < const Duration(minutes: 30)) return;
    _shownAt = DateTime.now().subtract(const Duration(minutes: 25)); // something else is open, or no net: looked at again in 5
    await check(ctx, alive);
  }

  Future<void> check(BuildContext Function() ctx, bool Function() alive) async {
    if (!AccountApi.I.loggedIn) return;
    try {
      final r = await BotApi.I.dropStatus();
      now.value = (r['drop'] as Map?)?.cast<String, dynamic>();
      // the next one starts within a day: be there at that very second (by the clock of the server)
      final next = ((r['next'] as num?) ?? 0).toInt(), t = ((r['now'] as num?) ?? 0).toInt();
      _at?.cancel();
      if (next > t && t > 0) _at = Timer(Duration(milliseconds: next - t + 400), () => alive() ? check(ctx, alive) : null);
    } catch (_) {
      return;
    }
    final d = now.value;
    if (d == null || _open || _shown == '${d['id']}' || !alive()) return;
    final c = ctx();
    if (!c.mounted || !(ModalRoute.of(c)?.isCurrent ?? true)) return; // something else is open: the next look shows it
    _shown = '${d['id']}';
    _shownAt = DateTime.now();
    await show(c, d);
  }

  void stop() => _at?.cancel();

  Future<void> show(BuildContext c, Map<String, dynamic> d) async {
    _open = true;
    await showGeneralDialog<void>(
      context: c,
      barrierDismissible: false,
      barrierLabel: 'gift',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, __, ___) => DropPage(d),
      transitionBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    );
    _open = false;
  }
}

class DropPage extends StatefulWidget {
  final Map<String, dynamic> d;
  const DropPage(this.d, {super.key});
  @override
  State<DropPage> createState() => _DropPageState();
}

class _DropPageState extends State<DropPage> with TickerProviderStateMixin {
  late final _sky = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
  late final _fall = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  late final _words = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _lid = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  int _phase = 0; // 0 there, 1 asking the server, 2 claimed
  String _err = '';
  DateTime? _until;

  int get _days => ((widget.d['days'] as num?) ?? 1).toInt();
  String get _look => '${widget.d['look'] ?? 'party'}';

  @override
  void initState() {
    super.initState();
    _fall.forward().then((_) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _words.forward();
    });
  }

  @override
  void dispose() {
    for (final a in [_sky, _fall, _words, _lid]) {
      a.dispose();
    }
    super.dispose();
  }

  Future<void> _claim() async {
    if (_phase != 0) return;
    setState(() {
      _phase = 1;
      _err = '';
    });
    try {
      final r = await BotApi.I.dropClaim('${widget.d['id']}');
      if (!mounted) return;
      final p = r['plan'] as Map?, u = ((p?['until'] as num?) ?? 0).toInt(), n = ((p?['now'] as num?) ?? 0).toInt();
      setState(() {
        _phase = 2;
        if (u > n && widget.d['what'] == 'all') _until = DateTime.now().add(Duration(milliseconds: u - n));
      });
      DropGift.I.now.value = null;
      HapticFeedback.heavyImpact();
      _lid.forward();
      BotApi.I.refreshDevicePro();
      AccountApi.I.refreshMe().catchError((_) {});
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code == 'already_claimed' || e.code == 'season_over') DropGift.I.now.value = null;
      setState(() {
        _phase = 0;
        _err = e.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = 0;
          _err = tx('Something went wrong. Try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final what = '${widget.d['what']}', text = '${widget.d['text'] ?? ''}';
    final size = MediaQuery.sizeOf(context), small = size.height < 640;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barsFor(true, const Color(0xFF0B0A12)),
      child: Material(
        color: const Color(0xFF0B0A12),
        child: Stack(fit: StackFit.expand, children: [
          RepaintBoundary(child: AnimatedBuilder(animation: _sky, builder: (_, __) => CustomPaint(painter: DropSky(_sky.value, _look)))),
          SafeArea(
            child: LayoutBuilder(
              builder: (_, b) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: b.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(26, 52, 26, 24),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedBuilder(
                        animation: Listenable.merge([_fall, _lid, _sky]),
                        builder: (_, __) {
                          final f = _fall.value, y = -(size.height * .8) * (1 - Curves.bounceOut.transform(f));
                          final swing = math.sin(_sky.value * math.pi * 2 * 6) * (f < 1 ? .1 * (1 - f) : _phase == 2 ? 0 : .025);
                          final up = Curves.easeOutBack.transform(_lid.value.clamp(0, 1).toDouble());
                          return SizedBox(
                            height: small ? 170 : 220,
                            child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                              if (_phase == 2) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Rays(_lid.value, _sky.value)))),
                              Transform.translate(
                                offset: Offset(0, y + (_phase == 2 ? 34 * up : 0)),
                                child: Transform.rotate(angle: swing, alignment: Alignment.bottomCenter, child: CustomPaint(size: Size.square((small ? 150 : 190) - (_phase == 2 ? 40 * up : 0)), painter: _Box(_lid.value))),
                              ),
                              if (_phase == 2) Transform.translate(offset: Offset(0, -46 * up), child: Transform.scale(scale: up, child: Column(mainAxisSize: MainAxisSize.min, children: [Text('+$_days', style: const TextStyle(fontSize: 62, height: 1, letterSpacing: -2, fontWeight: FontWeight.w800, color: Color(0xFFFFE9B8)))]))),
                            ]),
                          );
                        },
                      ),
                      const SizedBox(height: 26),
                      FadeTransition(
                        opacity: _words,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, .12), end: Offset.zero).animate(CurvedAnimation(parent: _words, curve: Curves.easeOutCubic)),
                          child: Column(children: [
                            Text(_phase == 2 ? tx('It is yours!') : '${widget.d['title']}', textAlign: TextAlign.center, style: TextStyle(fontSize: small ? 26 : 31, height: 1.15, letterSpacing: -.6, fontWeight: FontWeight.w800, color: const Color(0xFFFFF4DC))),
                            if (_phase != 2 && text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, height: 1.5, color: Color(0xFFD9CFC0)))),
                            if (_phase == 2 && _until != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tx('Open until {d}', {'d': '${_until!.day}/${_until!.month}/${_until!.year}'}), style: const TextStyle(fontSize: 15.5, color: Color(0xFFD9CFC0)))),
                            const SizedBox(height: 20),
                            Container(
                              padding: const EdgeInsets.fromLTRB(20, 13, 20, 13),
                              decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0x33FFFFFF))),
                              child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
                                Text(_days == 1 ? tx('1 day free') : tx('{n} days free', {'n': '$_days'}), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white)),
                                PlanBadge(premium: what == 'all', size: 26),
                                if (what != 'all') Text(what == 'wa' ? 'WhatsApp' : 'Telegram', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFFD9CFC0))),
                              ]),
                            ),
                            if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_err, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFB4AB)))),
                            const SizedBox(height: 26),
                            DecoratedBox(
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: const LinearGradient(colors: [Color(0xFFFFE9B8), Color(0xFFE8B54A)]), boxShadow: const [BoxShadow(color: Color(0x73E8B54A), blurRadius: 26, offset: Offset(0, 6))]),
                              child: SizedBox(
                                width: double.infinity,
                                height: 58,
                                child: TextButton(
                                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF3A2606), shape: const StadiumBorder()),
                                  onPressed: _phase == 1 ? null : _phase == 2 ? () => Navigator.of(context).pop() : _claim,
                                  child: _phase == 1
                                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.6, color: Color(0xFF3A2606)))
                                      : Text(_phase == 2 ? tx('Start') : tx('Claim now'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          if (_phase == 0) SafeArea(child: Align(alignment: Alignment.topRight, child: Padding(padding: const EdgeInsets.all(8), child: IconButton(tooltip: tx('Later'), onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 27))))),
        ]),
      ),
    );
  }
}

/// The night behind the gift: fireworks, confetti, hearts or snow. [t] goes round and round (0 to 1).
class DropSky extends CustomPainter {
  final double t;
  final String look;
  DropSky(this.t, this.look);
  static final _r = math.Random(7);
  static final _stars = List.generate(70, (_) => (_r.nextDouble(), _r.nextDouble(), .5 + _r.nextDouble() * 1.3, _r.nextDouble()));
  static final _bits = List.generate(60, (_) => (_r.nextDouble(), _r.nextDouble(), .6 + _r.nextDouble() * .8, _r.nextInt(5)));
  static const _c = [Color(0xFFFFD369), Color(0xFFFF6F61), Color(0xFF7BE0AD), Color(0xFF72B5FF), Color(0xFFE59BFF)];

  @override
  void paint(Canvas canvas, Size s) {
    final top = switch (look) { 'love' => const Color(0xFF3B1029), 'snow' => const Color(0xFF12263F), 'party' => const Color(0xFF2A1745), _ => const Color(0xFF16133A) };
    canvas.drawRect(Offset.zero & s, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, const Color(0xFF0B0A12)]).createShader(Offset.zero & s));
    final p = Paint();
    for (final x in _stars) {
      final a = .25 + .55 * (.5 + .5 * math.sin((t * 5 + x.$4) * math.pi * 2));
      canvas.drawCircle(Offset(x.$1 * s.width, x.$2 * s.height * .8), x.$3, p..color = Colors.white.withAlpha((a * 255).round()));
    }
    if (look == 'newyear') return _fire(canvas, s);
    for (final (i, x) in _bits.indexed) {
      final y = ((x.$2 + t * (1 + i % 3)) % 1.0) * (s.height + 60) - 30, dx = x.$1 * s.width + math.sin((t * 4 + x.$2) * math.pi * 2) * 16;
      canvas.save();
      canvas.translate(dx, y);
      if (look == 'snow') {
        canvas.drawCircle(Offset.zero, 1.6 + 2.2 * (x.$3 - .5), p..color = Colors.white.withAlpha(190));
      } else if (look == 'love') {
        final h = 13.0 * x.$3;
        canvas.rotate(math.sin((t * 3 + x.$2) * math.pi * 2) * .3);
        canvas.drawPath(
            Path()
              ..moveTo(0, h * .35)
              ..cubicTo(-h, -h * .35, -h * .45, -h, 0, -h * .4)
              ..cubicTo(h * .45, -h, h, -h * .35, 0, h * .35),
            p..color = (i.isEven ? const Color(0xFFFF6F91) : const Color(0xFFFFB3C7)).withAlpha(210));
      } else {
        canvas.rotate((t * 9 + x.$2) * math.pi * 2);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 10 * x.$3, height: 5.5 * x.$3), const Radius.circular(1.5)), p..color = _c[x.$4].withAlpha(225));
      }
      canvas.restore();
    }
  }

  /// Rockets that go up and burst, one after the other.
  void _fire(Canvas canvas, Size s) {
    const n = 7;
    final p = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < n * 2; i++) {
      final life = (t * 4 + i / (n * 2)) % 1.0, round = (t * 4 + i / (n * 2)).floor(), r = math.Random(i * 31 + round * 101);
      final x = s.width * (.12 + .76 * r.nextDouble()), y = s.height * (.08 + .34 * r.nextDouble()), c = _c[r.nextInt(5)];
      if (life < .28) {
        final u = Curves.easeOut.transform(life / .28), at = Offset(x, s.height - (s.height - y) * u);
        canvas.drawLine(at, at + Offset(0, 26 * (1 - u) + 5), p..color = const Color(0xFFFFE9B8).withAlpha(200)..strokeWidth = 2.4);
        continue;
      }
      final u = (life - .28) / .72, e = Curves.easeOutCubic.transform(u), big = 60.0 + 70 * r.nextDouble(), fade = (1 - u) * (1 - u), rays = 22;
      for (var ring = 0; ring < 2; ring++) {
        for (var k = 0; k < rays; k++) {
          final an = (k + ring * .5) / rays * math.pi * 2, d = big * e * (ring == 0 ? 1 : .6), at = Offset(x + math.cos(an) * d, y + math.sin(an) * d + 40 * u * u);
          canvas.drawLine(at, at - Offset(math.cos(an), math.sin(an)) * (9 * (1 - u)), p..color = (ring == 0 ? c : const Color(0xFFFFF4DC)).withAlpha((fade * 255).round())..strokeWidth = 2.6 * (1 - u) + .6);
        }
      }
      if (u < .15) canvas.drawCircle(Offset(x, y), 26 * (1 - u / .15), p..color = Colors.white.withAlpha((120 * (1 - u / .15)).round()));
    }
  }

  @override
  bool shouldRepaint(DropSky old) => old.t != t;
}

/// The light that comes out of the open box.
class _Rays extends CustomPainter {
  final double o, t;
  _Rays(this.o, this.t);
  @override
  void paint(Canvas canvas, Size s) {
    if (o <= 0) return;
    final c = Offset(s.width / 2, s.height * .52), reach = 190.0 * Curves.easeOut.transform(o);
    canvas.drawCircle(c, reach, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFE9B8).withAlpha((130 * o).round()), const Color(0x00FFE9B8)]).createShader(Rect.fromCircle(center: c, radius: math.max(1, reach))));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * math.pi * 2);
    final p = Paint()..color = const Color(0xFFFFE9B8).withAlpha((34 * o).round());
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * math.pi * 2;
      canvas.drawPath(
          Path()
            ..lineTo(math.cos(a - .09) * reach, math.sin(a - .09) * reach)
            ..lineTo(math.cos(a + .09) * reach, math.sin(a + .09) * reach)
            ..close(),
          p);
    }
    canvas.restore();
    // what flies out once
    if (o < 1) {
      final r = math.Random(3), e = Curves.easeOut.transform(o);
      for (var i = 0; i < 40; i++) {
        final a = -math.pi / 2 + (r.nextDouble() - .5) * 2.6, d = (90 + 170 * r.nextDouble()) * e;
        canvas.drawCircle(c + Offset(math.cos(a) * d, math.sin(a) * d + 150 * o * o), 2 + 3 * r.nextDouble(), Paint()..color = DropSky._c[i % 5].withAlpha((255 * (1 - o)).round()));
      }
    }
  }

  @override
  bool shouldRepaint(_Rays old) => old.o != o || old.t != t;
}

/// A dark box with a gold ribbon; [open] throws the lid off.
class _Box extends CustomPainter {
  final double open;
  _Box(this.open);
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    Shader g(Rect r, List<Color> c) => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c).createShader(r);
    const gold = [Color(0xFFFFF0C4), Color(0xFFE8B54A), Color(0xFFB97F1D)], red = [Color(0xFFD8374A), Color(0xFF8E1530)];
    canvas.drawOval(Rect.fromCenter(center: Offset(w * .5, h * .97), width: w * .86, height: h * .08), Paint()..color = const Color(0x66000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    final box = Rect.fromLTRB(w * .13, h * .42, w * .87, h * .96);
    canvas.drawRRect(RRect.fromRectAndCorners(box, bottomLeft: Radius.circular(w * .06), bottomRight: Radius.circular(w * .06)), Paint()..shader = g(box, red));
    canvas.drawRect(Rect.fromLTRB(w * .13, h * .42, w * .87, h * .49), Paint()..color = const Color(0x40000000));
    final band = Rect.fromLTRB(w * .43, h * .42, w * .57, h * .96);
    canvas.drawRect(band, Paint()..shader = g(band, gold));
    final t = Curves.easeOut.transform(open.clamp(0, 1).toDouble());
    if (t >= 1) return;
    canvas.save();
    canvas.translate(w * (.5 + .62 * t), h * (.42 - .95 * t + .75 * t * t));
    canvas.rotate(t * 1.5);
    canvas.translate(-w * .5, -h * .42);
    if (t > 0) canvas.saveLayer(Rect.fromLTWH(-w, -h, w * 3, h * 3), Paint()..color = Colors.white.withAlpha((255 * (1 - t)).round()));
    final lid = Rect.fromLTRB(w * .07, h * .30, w * .93, h * .45), lb = Rect.fromLTRB(w * .42, h * .30, w * .58, h * .45);
    canvas.drawRRect(RRect.fromRectAndRadius(lid, Radius.circular(w * .035)), Paint()..shader = g(lid, const [Color(0xFFEF5265), Color(0xFFA81C39)]));
    canvas.drawRect(lb, Paint()..shader = g(lb, gold));
    for (final d in const [-1.0, 1.0]) {
      final loop = Path()
        ..moveTo(w * .5, h * .295)
        ..cubicTo(w * (.5 + d * .10), h * .01, w * (.5 + d * .42), h * .03, w * (.5 + d * .33), h * .20)
        ..cubicTo(w * (.5 + d * .28), h * .29, w * (.5 + d * .12), h * .305, w * .5, h * .295)
        ..close();
      canvas.drawPath(loop, Paint()..shader = g(Rect.fromLTWH(w * (d < 0 ? .1 : .5), 0, w * .4, h * .3), gold));
      canvas.drawPath(
          Path()
            ..moveTo(w * (.5 + d * .07), h * .262)
            ..cubicTo(w * (.5 + d * .13), h * .11, w * (.5 + d * .30), h * .10, w * (.5 + d * .26), h * .19)
            ..cubicTo(w * (.5 + d * .22), h * .245, w * (.5 + d * .13), h * .265, w * (.5 + d * .07), h * .262)
            ..close(),
          Paint()..color = const Color(0x8C7A4E0C));
    }
    final knot = Rect.fromCenter(center: Offset(w * .5, h * .27), width: w * .12, height: h * .10);
    canvas.drawRRect(RRect.fromRectAndRadius(knot, Radius.circular(w * .035)), Paint()..shader = g(knot, const [Color(0xFFFFF6DA), Color(0xFFE0A93C)]));
    if (t > 0) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Box old) => old.open != open;
}
