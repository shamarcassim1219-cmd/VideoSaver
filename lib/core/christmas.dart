import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Christmas decorations (Santa hat on the "B" of the Bots title + falling snow on the Bots tab and the login / sign up screens).
/// On only in December, so they disappear by themselves after 31 December (the phone's date decides).
bool get isChristmasTime => DateTime.now().month == 12;

/// true while the Bots tab is showing: only 8 of the flakes are drawn there (all of them on every other screen).
final ValueNotifier<bool> snowFewer = ValueNotifier(false);

/// Light falling snow. One animation, about 26 flakes drawn in a single paint call, no network, no images,
/// so it stays smooth on slow phones. It always plays in December, even when the phone has animations turned down.
class SnowFall extends StatefulWidget {
  /// true = always white flakes (for the green login screen), otherwise white in dark mode and light blue in light mode.
  final bool white;
  const SnowFall({super.key, this.white = false});
  @override
  State<SnowFall> createState() => _SnowFallState();
}

class _SnowFallState extends State<SnowFall> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 18))..repeat();
  static final _flakes = _make();

  static List<_Flake> _make() {
    final r = math.Random(24);
    return List.generate(
        26,
        (i) => _Flake(r.nextDouble(), r.nextDouble(), 1 + r.nextInt(3), 1 + r.nextInt(3), r.nextDouble() * 12 + 6,
            i % 4 == 0 ? 4.5 + r.nextDouble() * 2.5 : 1.2 + r.nextDouble() * 2.2, r.nextDouble(),
            crystal: i % 4 == 0)); // every 4th flake is a 6-arm snowflake, the rest are round dots
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Not switched off by the phone's "remove animations" / battery-saver setting any more: that hid the snow on many phones.
    if (!isChristmasTime) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: ValueListenableBuilder<bool>(
          valueListenable: snowFewer,
          builder: (_, few, __) => CustomPaint(
            size: Size.infinite,
            painter: _SnowPainter(_c, _flakes, dark || widget.white ? Colors.white : const Color(0xFF8FB0CF), few ? 8 : _flakes.length),
          ),
        ),
      ),
    );
  }
}

class _Flake {
  final double x, phase;
  final int fall, sway; // whole turns per loop, so the loop has no jump
  final double swayPx, radius, alpha;
  final bool crystal;
  const _Flake(this.x, this.phase, this.fall, this.sway, this.swayPx, this.radius, this.alpha, {this.crystal = false});
}

class _SnowPainter extends CustomPainter {
  final Animation<double> t;
  final List<_Flake> flakes;
  final Color color;
  final int count;
  _SnowPainter(this.t, this.flakes, this.color, this.count) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    for (final f in flakes.take(count)) {
      final y = ((f.phase + t.value * f.fall) % 1.0) * (size.height + 20) - 10;
      final x = f.x * size.width + math.sin((t.value * f.sway + f.phase) * 2 * math.pi) * f.swayPx;
      p.color = color.withAlpha((120 + 120 * f.alpha).round());
      if (f.crystal) {
        // 6-arm snowflake: three lines through the centre that turn slowly while it falls
        final line = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.1
          ..color = p.color;
        final spin = (t.value * f.fall + f.phase) * math.pi;
        for (var k = 0; k < 3; k++) {
          final a = spin + k * math.pi / 3;
          final dx = math.cos(a) * f.radius, dy = math.sin(a) * f.radius;
          canvas.drawLine(Offset(x - dx, y - dy), Offset(x + dx, y + dy), line);
        }
      } else {
        canvas.drawCircle(Offset(x, y), f.radius, p);
      }
    }
  }

  @override
  bool shouldRepaint(_SnowPainter old) => old.color != color || old.count != count;
}

/// Kept so older screens still compile: the snow is now drawn once over the whole app ([SnowLayer] in main.dart).
class SnowOver extends StatelessWidget {
  final Widget child;
  final bool white;
  const SnowOver({super.key, required this.child, this.white = false});

  @override
  Widget build(BuildContext context) => child;
}

/// The one snow layer over EVERY screen (all pages, sheets and dialogs). It ignores touches and draws nothing
/// after 31 December: the phone's date decides, so it ends by itself.
class SnowLayer extends StatelessWidget {
  final Widget child;
  const SnowLayer({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(textDirection: TextDirection.ltr, children: [
        Positioned.fill(child: child),
        if (isChristmasTime) const Positioned.fill(child: SnowFall()),
      ]);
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
