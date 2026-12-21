import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/nav.dart';
import '../core/theme.dart';
import '../core/lang.dart';

/// Opening animation: the logo spins in inside a glowing scanner ring with comets orbiting it,
/// the name ZANEBOT "decodes" letter by letter (random characters settle into the real ones),
/// a light sweeps across it, then the tagline is typed out. It only paints; Gate decides when to
/// leave it (see main.dart).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  static const _name = 'ZANEBOT';
  static const _tagline = 'YOUR SMART BOT';
  static const _chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789#@%&';
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..forward();
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  double _span(double a, double b, [Curve c = Curves.easeOutCubic]) =>
      c.transform(((_intro.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VC.bg,
      body: AnimatedBuilder(
        animation: Listenable.merge([_intro, _loop]),
        builder: (context, _) {
          final logoIn = _span(0.0, 0.35, Curves.elasticOut);
          final logoFade = _span(0.0, 0.18);
          final tag = _span(0.80, 1.0);
          final breathe = 1 + 0.025 * math.sin(_loop.value * 2 * math.pi) * logoFade;
          final typed = (_tagline.length * _span(0.78, 0.97, Curves.linear)).floor();
          return Stack(children: [
            Positioned.fill(child: CustomPaint(painter: _BgPainter(_loop.value, VC.green, VC.dark))),
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 260,
                  height: 190,
                  child: Stack(alignment: Alignment.center, children: [
                    CustomPaint(size: const Size(260, 190), painter: _OrbitPainter(_loop.value, VC.green, logoFade)),
                    Opacity(
                      opacity: logoFade,
                      child: Transform.scale(
                        scale: (0.2 + 0.8 * logoIn) * breathe,
                        child: Transform.rotate(
                          angle: (1 - logoIn) * -1.6,
                          child: Container(
                            decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                              BoxShadow(
                                color: VC.green.withAlpha((90 + 70 * math.sin(_loop.value * 2 * math.pi)).round().clamp(0, 255)),
                                blurRadius: 36,
                                spreadRadius: 4,
                              ),
                            ]),
                            child: const AppLogo(size: 104),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 6),
                ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (r) => LinearGradient(
                    colors: [VC.text, VC.green, VC.text],
                    stops: const [0.38, 0.5, 0.62],
                    transform: _Slide(-1 + 2 * _loop.value),
                  ).createShader(r),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < _name.length; i++) _letter(i),
                  ]),
                ),
                const SizedBox(height: 14),
                Opacity(
                  opacity: _span(0.76, 0.84),
                  child: RichText(
                    text: TextSpan(
                      style: TextStyle(color: VC.sub, fontSize: 11.5, letterSpacing: 3.2, fontWeight: FontWeight.w600),
                      children: [
                        TextSpan(text: _tagline.substring(0, typed)),
                        TextSpan(text: _tagline.substring(typed), style: const TextStyle(color: Colors.transparent)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                Opacity(
                  opacity: tag,
                  child: SizedBox(
                    width: 120,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(minHeight: 3, color: VC.green, backgroundColor: VC.green.withAlpha(40)),
                    ),
                  ),
                ),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 34,
              child: Opacity(
                opacity: tag,
                child: Text(tx('Made by Local Team'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 11, letterSpacing: 1.2)),
              ),
            ),
          ]);
        },
      ),
    );
  }

  /// One letter: invisible, then random characters flicker (green-ish, half see-through), then it locks
  /// onto the real letter with a small pop.
  Widget _letter(int i) {
    final s = 0.20 + i * 0.065;
    final e = s + 0.26;
    final p = ((_intro.value - s) / (e - s)).clamp(0.0, 1.0);
    final done = p >= 1.0;
    final frame = (_intro.value * 60).floor();
    final ch = done ? _name[i] : _chars[(frame * 7 + i * 13) % _chars.length];
    final rise = Curves.easeOutCubic.transform(p);
    final pop = done ? 1 + 0.2 * math.sin(((_intro.value - e) / 0.14).clamp(0.0, 1.0) * math.pi) : 0.85 + 0.15 * rise;
    final o = done ? 1.0 : (Curves.easeOut.transform((p * 3).clamp(0.0, 1.0)) * 0.55);
    return Opacity(
      opacity: o,
      child: Transform.translate(
        offset: Offset(0, 18 * (1 - rise)),
        child: Transform.scale(
          scale: pop,
          child: SizedBox(
            width: 33,
            child: Text(ch, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, height: 1.1)),
          ),
        ),
      ),
    );
  }
}

class _Slide extends GradientTransform {
  final double p;
  const _Slide(this.p);
  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(bounds.width * p, 0, 0);
}

/// Around the logo: expanding rings, a spinning scanner arc (and a thinner one the other way),
/// and three comets on a tilted orbit.
class _OrbitPainter extends CustomPainter {
  final double t;
  final Color color;
  final double fade;
  _OrbitPainter(this.t, this.color, this.fade);
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    // expanding rings
    for (var k = 0; k < 3; k++) {
      final p = (t + k / 3) % 1.0;
      canvas.drawCircle(
        c,
        64 + p * 72,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = color.withAlpha(((1 - p) * 70 * fade).round().clamp(0, 255)),
      );
    }
    // scanner arcs
    final a1 = t * 4 * math.pi;
    final r1 = Rect.fromCircle(center: c, radius: 66);
    canvas.drawArc(
      r1,
      a1,
      2.0,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: 2.0,
          colors: [color.withAlpha(0), color.withAlpha((230 * fade).round().clamp(0, 255))],
          transform: GradientRotation(a1),
        ).createShader(r1),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: 74),
      -t * 2 * math.pi,
      1.0,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = color.withAlpha((120 * fade).round().clamp(0, 255)),
    );
    // comets on a tilted ellipse
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.35);
    for (var k = 0; k < 3; k++) {
      final head = t * 2 * math.pi + k * 2 * math.pi / 3;
      for (var j = 0; j < 12; j++) {
        final a = head - j * 0.09;
        final f = 1 - j / 12;
        canvas.drawCircle(
          Offset(100 * math.cos(a), 38 * math.sin(a)),
          3.2 * f + 0.4,
          Paint()..color = color.withAlpha((200 * f * f * fade).round().clamp(0, 255)),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter o) => o.t != t || o.fade != fade;
}

/// Soft glow in the middle and a few dots drifting upwards.
class _BgPainter extends CustomPainter {
  final double t;
  final Color color;
  final bool dark;
  _BgPainter(this.t, this.color, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.42);
    canvas.drawCircle(
      center,
      size.width * 0.75,
      Paint()
        ..shader = RadialGradient(colors: [color.withAlpha(dark ? 46 : 36), color.withAlpha(0)]).createShader(Rect.fromCircle(center: center, radius: size.width * 0.75)),
    );
    for (var i = 0; i < 16; i++) {
      final seed = (i * 0.6180339) % 1.0;
      final p = (t + seed) % 1.0;
      final x = size.width * ((i * 0.37 + 0.11) % 1.0) + math.sin((p + i) * 2 * math.pi) * 10;
      final y = size.height * (1.05 - p * 1.1);
      final a = (math.sin(p * math.pi) * (dark ? 110 : 80)).round().clamp(0, 255);
      canvas.drawCircle(Offset(x, y), 1.6 + (i % 3) * 0.8, Paint()..color = color.withAlpha(a));
    }
  }

  @override
  bool shouldRepaint(_BgPainter o) => o.t != t;
}
