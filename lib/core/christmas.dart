import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Christmas decorations (Santa hat on the bot logo + falling snow on the Bots tab).
/// On only in December, so they disappear by themselves after 31 December (the phone's date decides).
bool get isChristmasTime => DateTime.now().month == 12;

/// Light falling snow. One animation, about 26 flakes drawn in a single paint call, no network, no images,
/// so it stays smooth on slow phones. It stops while the tab is hidden or the phone asks for no animations.
class SnowFall extends StatefulWidget {
  const SnowFall({super.key});
  @override
  State<SnowFall> createState() => _SnowFallState();
}

class _SnowFallState extends State<SnowFall> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 18))..repeat();
  static final _flakes = _make();

  static List<_Flake> _make() {
    final r = math.Random(24);
    return List.generate(26, (_) => _Flake(r.nextDouble(), r.nextDouble(), 1 + r.nextInt(3), 1 + r.nextInt(3), r.nextDouble() * 12 + 6, 1.2 + r.nextDouble() * 2.2, r.nextDouble()));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isChristmasTime || MediaQuery.of(context).disableAnimations) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _SnowPainter(_c, _flakes, dark ? Colors.white : const Color(0xFF8FB0CF)),
        ),
      ),
    );
  }
}

class _Flake {
  final double x, phase;
  final int fall, sway; // whole turns per loop, so the loop has no jump
  final double swayPx, radius, alpha;
  const _Flake(this.x, this.phase, this.fall, this.sway, this.swayPx, this.radius, this.alpha);
}

class _SnowPainter extends CustomPainter {
  final Animation<double> t;
  final List<_Flake> flakes;
  final Color color;
  _SnowPainter(this.t, this.flakes, this.color) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    for (final f in flakes) {
      final y = ((f.phase + t.value * f.fall) % 1.0) * (size.height + 20) - 10;
      final x = f.x * size.width + math.sin((t.value * f.sway + f.phase) * 2 * math.pi) * f.swayPx;
      p.color = color.withAlpha((120 + 120 * f.alpha).round());
      canvas.drawCircle(Offset(x, y), f.radius, p);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter old) => old.color != color;
}

/// A small Santa hat, drawn with paths (no image file).
class SantaHat extends StatelessWidget {
  final double width;
  const SantaHat({super.key, required this.width});

  @override
  Widget build(BuildContext context) => SizedBox(width: width, height: width * 0.8, child: CustomPaint(painter: _HatPainter()));
}

class _HatPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final body = Path()
      ..moveTo(w * 0.04, h * 0.84)
      ..quadraticBezierTo(w * 0.1, h * 0.12, w * 0.74, h * 0.16)
      ..quadraticBezierTo(w * 0.9, h * 0.5, w * 0.98, h * 0.84)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xFFD62F2F)..isAntiAlias = true);
    // a lighter fold on the hat
    final fold = Path()
      ..moveTo(w * 0.42, h * 0.84)
      ..quadraticBezierTo(w * 0.42, h * 0.3, w * 0.7, h * 0.2)
      ..quadraticBezierTo(w * 0.62, h * 0.5, w * 0.7, h * 0.84)
      ..close();
    canvas.drawPath(fold, Paint()..color = const Color(0xFFE85050)..isAntiAlias = true);
    final white = Paint()..color = Colors.white..isAntiAlias = true;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, h * 0.72, w, h * 0.28), Radius.circular(h * 0.14)), white);
    canvas.drawCircle(Offset(w * 0.76, h * 0.14), h * 0.15, white);
  }

  @override
  bool shouldRepaint(_HatPainter old) => false;
}
