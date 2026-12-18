import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/nav.dart';
import '../core/theme.dart';

/// Opening animation: glowing logo pops in with rings spreading out, the letters Z-A-N-E-B-O-T
/// fly in one by one, a light sweeps across the name, then the tagline fades in.
/// It only paints; Gate decides when to leave it (see main.dart).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  static const _name = 'ZANEBOT';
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
          final tag = _span(0.78, 1.0);
          return Stack(children: [
            // soft green glow + floating dots
            Positioned.fill(
              child: CustomPaint(painter: _BgPainter(_loop.value, VC.green, VC.dark)),
            ),
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 260,
                  height: 190,
                  child: Stack(alignment: Alignment.center, children: [
                    CustomPaint(size: const Size(260, 190), painter: _RingPainter(_loop.value, VC.green, logoFade)),
                    Opacity(
                      opacity: logoFade,
                      child: Transform.scale(
                        scale: 0.2 + 0.8 * logoIn,
                        child: Transform.rotate(
                          angle: (1 - logoIn) * -0.9,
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
                // the name, letter by letter, then a light sweep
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
                  opacity: tag,
                  child: Transform.translate(
                    offset: Offset(0, 10 * (1 - tag)),
                    child: Text('YOUR SMART WHATSAPP BOT',
                        style: TextStyle(color: VC.sub, fontSize: 11.5, letterSpacing: 3.2, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(height: 26),
                Opacity(
                  opacity: tag,
                  child: SizedBox(
                    width: 120,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        color: VC.green,
                        backgroundColor: VC.green.withAlpha(40),
                      ),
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
                child: Text('Made by ZEN TEAM', textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 11, letterSpacing: 1.2)),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _letter(int i) {
    final a = 0.30 + i * 0.065;
    final v = _span(a, a + 0.26, Curves.easeOutBack);
    final o = _span(a, a + 0.18);
    return Opacity(
      opacity: o,
      child: Transform.translate(
        offset: Offset(0, 26 * (1 - v)),
        child: Transform.scale(
          scale: 0.6 + 0.4 * v,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text(_name[i], style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, height: 1.1)),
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

/// Three rings spreading out from the logo.
class _RingPainter extends CustomPainter {
  final double t;
  final Color color;
  final double fade;
  _RingPainter(this.t, this.color, this.fade);
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    for (var k = 0; k < 3; k++) {
      final p = (t + k / 3) % 1.0;
      final r = 58 + p * 78;
      final a = ((1 - p) * 90 * fade).round().clamp(0, 255);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withAlpha(a),
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.t != t || o.fade != fade;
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
