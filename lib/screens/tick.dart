import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/lang.dart';

/// The blue tick of the official account.
class ZenTick extends StatelessWidget {
  final double size;
  const ZenTick({super.key, this.size = 18});
  @override
  Widget build(BuildContext context) => Semantics(label: tx('Official account'), child: CustomPaint(size: Size.square(size), painter: const _TickPainter()));
}

class _TickPainter extends CustomPainter {
  const _TickPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.scale(k, k);
    final wave = Path();
    for (var i = 0; i <= 180; i++) {
      final t = i * math.pi / 90, r = 10.4 + 1.6 * math.cos(8 * t), x = 12 + r * math.cos(t), y = 12 + r * math.sin(t);
      i == 0 ? wave.moveTo(x, y) : wave.lineTo(x, y);
    }
    canvas.drawPath(wave..close(), Paint()..color = const Color(0xFF20D5EC));
    canvas.drawPath(
      Path()
        ..moveTo(7, 12.4)
        ..lineTo(10.4, 15.8)
        ..lineTo(17, 8.6),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => false;
}
