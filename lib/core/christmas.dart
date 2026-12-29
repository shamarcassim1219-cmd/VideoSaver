import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'native.dart';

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
            painter: _SnowPainter(_c, _flakes, dark || widget.white ? Colors.white : const Color(0xFF8FB0CF), few || isIos ? 8 : _flakes.length),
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
      p.color = color.withAlpha((70 + 80 * f.alpha).round()); // soft: words under it stay easy to read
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

  /// Pages that must be seen without snow (the photo editor: it looked as if it was drawn on the photo) count themselves in here.
  static final clear = ValueNotifier<int>(0);

  @override
  Widget build(BuildContext context) => Stack(textDirection: TextDirection.ltr, children: [
        Positioned.fill(child: child),
        if (isChristmasTime) Positioned.fill(child: ValueListenableBuilder<int>(valueListenable: clear, builder: (_, n, __) => n > 0 ? const SizedBox() : const SnowFall())),
      ]);
}

/// For the State of a page for reading (messages): no snow falls over its words while it is open.
mixin NoSnow<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => SnowLayer.clear.value++);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => SnowLayer.clear.value--);
    super.dispose();
  }
}

/// A small Santa hat, drawn with paths (no image file). Its heavy tip hangs over to the other side and swings slowly,
/// as if it is about to fall off.
class SantaHat extends StatefulWidget {
  final double width;
  const SantaHat({super.key, required this.width});
  @override
  State<SantaHat> createState() => _SantaHatState();
}

class _SantaHatState extends State<SantaHat> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final a = _c.value * 2 * math.pi;
            // the tip swings, the whole hat only gives way a little, a moment later
            return Transform.rotate(
              angle: math.sin(a - 0.7) * 0.025,
              alignment: Alignment.bottomCenter,
              child: SizedBox(width: widget.width, height: widget.width * 0.95, child: CustomPaint(painter: _HatPainter(math.sin(a) * 0.13 + math.sin(2 * a) * 0.03))),
            );
          },
        ),
      );
}

class _HatPainter extends CustomPainter {
  final double swing;
  _HatPainter(this.swing);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    Paint fill(Color c) => Paint()
      ..color = c
      ..isAntiAlias = true;
    // the tip turns around the top of the hat
    final cx = 0.50 * w, cy = 0.10 * h, cs = math.cos(swing), sn = math.sin(swing);
    Offset turn(double x, double y) => Offset(cx + (x * w - cx) * cs - (y * h - cy) * sn, cy + (x * w - cx) * sn + (y * h - cy) * cs);
    final tip = turn(-0.10, 0.66), outer = turn(0.02, 0.04), inner = turn(0.16, 0.34);
    final body = Path()
      ..moveTo(w * 0.94, h * 0.80)
      ..cubicTo(w * 0.96, h * 0.40, w * 0.84, h * 0.02, cx, h * 0.03)
      ..quadraticBezierTo(outer.dx, outer.dy, tip.dx - w * 0.045, tip.dy)
      ..lineTo(tip.dx + w * 0.06, tip.dy + h * 0.02)
      ..quadraticBezierTo(inner.dx, inner.dy, w * 0.33, h * 0.34)
      ..quadraticBezierTo(w * 0.14, h * 0.52, w * 0.10, h * 0.80)
      ..close();
    canvas.drawPath(body, fill(const Color(0xFFD62F2F)));
    // the shadow where it folds over
    final fold = Path()
      ..moveTo(w * 0.33, h * 0.34)
      ..quadraticBezierTo(w * 0.44, h * 0.24, w * 0.60, h * 0.26)
      ..quadraticBezierTo(w * 0.42, h * 0.34, w * 0.24, h * 0.56)
      ..quadraticBezierTo(w * 0.27, h * 0.42, w * 0.33, h * 0.34)
      ..close();
    canvas.drawPath(fold, fill(const Color(0xFFA81F1F)));
    final light = Path()
      ..moveTo(w * 0.70, h * 0.80)
      ..cubicTo(w * 0.78, h * 0.50, w * 0.72, h * 0.20, w * 0.58, h * 0.10)
      ..cubicTo(w * 0.84, h * 0.20, w * 0.90, h * 0.50, w * 0.88, h * 0.80)
      ..close();
    canvas.drawPath(light, fill(const Color(0xFFE85050)));
    final edge = Paint()
      ..color = const Color(0x22000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, w * 0.014)
      ..isAntiAlias = true;
    final brim = RRect.fromRectAndRadius(Rect.fromLTWH(0, h * 0.72, w, h * 0.27), Radius.circular(h * 0.13));
    canvas.drawRRect(brim, fill(Colors.white));
    canvas.drawRRect(brim, edge);
    final ball = Offset(tip.dx, tip.dy + h * 0.05);
    canvas.drawCircle(ball, w * 0.14, fill(Colors.white));
    canvas.drawCircle(ball, w * 0.14, edge);
  }

  @override
  bool shouldRepaint(_HatPainter old) => old.swing != swing;
}
