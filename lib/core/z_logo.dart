import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Zanora's sign: a tile of frosted glass with a Z, over four soft colours.
class ZTile extends StatelessWidget {
  final double size;
  const ZTile({super.key, this.size = 56});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * .25), boxShadow: [BoxShadow(color: Colors.black.withAlpha(30), blurRadius: size * .22, offset: Offset(0, size * .1))]),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * .25),
            child: CustomPaint(painter: const _Corners(), child: Center(child: ZLetter(size * .6))),
          ),
        ),
      );
}

/// The Z itself: it never grows with the phone's text size.
class ZLetter extends StatelessWidget {
  final double size;
  final Color color;
  const ZLetter(this.size, {super.key, this.color = const Color(0xFF111114)});
  @override
  Widget build(BuildContext context) => Text('Z', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size, height: 1, fontWeight: FontWeight.w800, color: color, decoration: TextDecoration.none));
}

class _Corners extends CustomPainter {
  const _Corners();
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = Colors.white);
    void at(double x, double y, Color c) {
      final o = Offset(s.width * x, s.height * y);
      canvas.drawCircle(o, s.width * .72, Paint()..shader = RadialGradient(colors: [c, c.withAlpha(0)]).createShader(Rect.fromCircle(center: o, radius: s.width * .72)));
    }

    at(.15, .8, const Color(0xFF7CC4FF));
    at(.85, .15, const Color(0xFFFFC37A));
    at(.9, .85, const Color(0xFFB3A4FF));
    at(.15, .15, const Color(0xFFFF9DBD));
  }

  @override
  bool shouldRepaint(_Corners o) => false;
}

/// The four big soft colours that turn behind the tile of the opening page. [t] 0..1 is one turn.
class Blobs extends CustomPainter {
  final Animation<double> t;
  Blobs(this.t) : super(repaint: t);
  static const _c = [Color(0xFFFF8FB4), Color(0xFF7CC0FF), Color(0xFFFFC574), Color(0xFFB09DFF)];
  @override
  void paint(Canvas canvas, Size s) {
    final m = s.center(Offset.zero), r = s.shortestSide * .42;
    for (var i = 0; i < 4; i++) {
      // each one goes round its own point, at its own pace, some the other way
      final a = i * math.pi / 2 + t.value * 2 * math.pi * (i.isEven ? 1 : -1), d = s.shortestSide * (.13 + i * .018);
      final o = m + Offset(math.cos(a) * d, math.sin(a) * d);
      canvas.drawCircle(o, r, Paint()..shader = RadialGradient(colors: [_c[i].withAlpha(VC.dark ? 170 : 215), _c[i].withAlpha(0)]).createShader(Rect.fromCircle(center: o, radius: r)));
    }
  }

  @override
  bool shouldRepaint(Blobs o) => false;
}
