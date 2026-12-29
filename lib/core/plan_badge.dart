import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'account_api.dart';
import 'bot_api.dart';

/// What this account has: 'premium' = WhatsApp and Telegram, 'pro' = one of the two, '' = neither.
String get planKind => BotApi.I.proCached || AccountApi.I.isPro ? 'premium' : BotApi.I.packs.isNotEmpty ? 'pro' : '';

/// PREMIUM: gold with a crown. PRO: platinum with a cut blue diamond that sparkles. A light runs over both.
class PlanBadge extends StatefulWidget {
  final bool premium;
  final double size; // the height
  const PlanBadge({super.key, required this.premium, this.size = 24});
  @override
  State<PlanBadge> createState() => _PlanBadgeState();
}

class _PlanBadgeState extends State<PlanBadge> with SingleTickerProviderStateMixin {
  AnimationController? _a;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context) && _a == null) _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat();
  }

  @override
  void dispose() {
    _a?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.size, p = widget.premium;
    final ink = p ? const Color(0xFF3A2606) : const Color(0xFF17233F);
    final word = Text(p ? 'PREMIUM' : 'PRO', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: h * .47, height: 1, letterSpacing: p ? .8 : 1.1, fontWeight: FontWeight.w800, color: ink));
    // t: the light on its way over the badge (0 to 1), k: the whole round, for the sparkle
    Widget body(double t, double k) => Container(
          height: h,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(h / 2),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: p ? const [Color(0xFFFFE39A), Color(0xFFF2C04D), Color(0xFFDC9A1F)] : const [Color(0xFFF7FAFF), Color(0xFFC9D7F3), Color(0xFF9DB4E6)],
            ),
            boxShadow: [BoxShadow(color: p ? const Color(0x66E2A32B) : const Color(0x737FA2FF), blurRadius: 12, offset: const Offset(0, 2))],
          ),
          foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(h / 2), border: Border.all(color: p ? const Color(0xB3FFF1C4) : Colors.white, width: 1)),
          // the light that runs over it, under the word
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(h / 2),
              gradient: LinearGradient(begin: Alignment(-3 + 6 * t, -1), end: Alignment(-1 + 6 * t, 1), colors: const [Color(0x00FFFFFF), Color(0xD9FFFFFF), Color(0x00FFFFFF)]),
            ),
            child: Padding(
              padding: EdgeInsets.only(left: h * (p ? .42 : .34), right: h * .42),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
            CustomPaint(size: p ? Size(h * .62, h * .5) : Size(h * .64, h * .54), painter: p ? _Crown(ink) : _Gem(k)),
            SizedBox(width: h * .22),
            word,
          ]),
            ),
          ),
        );
    final a = _a;
    return Semantics(
        label: p ? 'Premium' : 'Pro',
        excludeSemantics: true,
        child: a == null ? body(.4, .25) : RepaintBoundary(child: AnimatedBuilder(animation: a, builder: (_, __) => body(Curves.easeInOut.transform((a.value * 2).clamp(0, 1).toDouble()), a.value))));
  }
}

/// A cut diamond with its sides in different blues, and a small star that shines up on its corner.
class _Gem extends CustomPainter {
  final double k;
  _Gem(this.k);

  @override
  void paint(Canvas canvas, Size s) {
    Offset o(double x, double y) => Offset(x * s.width, y * s.height);
    final a = o(.22, 0), b = o(.5, 0), c = o(.78, 0), l = o(0, .36), r = o(1, .36), m1 = o(.33, .36), m2 = o(.67, .36), z = o(.5, 1);
    void side(List<Offset> q, int color) => canvas.drawPath(Path()..addPolygon(q, true), Paint()..color = Color(color));
    side([a, l, m1], 0xFF6FA0FF);
    side([a, b, m1], 0xFFB9D3FF);
    side([b, m1, m2], 0xFF86B1FF);
    side([b, c, m2], 0xFFA3C4FF);
    side([c, m2, r], 0xFF4C7DF0);
    side([l, m1, z], 0xFF3F6FE8);
    side([m1, m2, z], 0xFF6596FF);
    side([m2, r, z], 0xFF2447B8);
    // the sparkle: grows and goes twice in one round
    final g = math.sin(((k * 2) % 1) * math.pi), n = s.height * .42 * g, at = o(.9, .04);
    if (n < .4) return;
    final star = Path()..moveTo(at.dx, at.dy - n);
    for (final (x, y) in const [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)]) {
      star.quadraticBezierTo(at.dx, at.dy, at.dx + x * n, at.dy + y * n);
    }
    canvas.drawPath(star, Paint()..color = Colors.white);
    canvas.drawPath(
        star,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6
          ..color = const Color(0xFF5B8CFF));
  }

  @override
  bool shouldRepaint(_Gem old) => old.k != k;
}

class _Crown extends CustomPainter {
  final Color c;
  _Crown(this.c);
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height, p = Paint()..color = c;
    canvas.drawPath(
        Path()
          ..moveTo(w * .1, h * .82)
          ..lineTo(0, h * .22)
          ..lineTo(w * .28, h * .5)
          ..lineTo(w * .5, 0)
          ..lineTo(w * .72, h * .5)
          ..lineTo(w, h * .22)
          ..lineTo(w * .9, h * .82)
          ..close(),
        p);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .1, h * .88, w * .8, h * .12), const Radius.circular(1)), p);
  }

  @override
  bool shouldRepaint(_Crown old) => old.c != c;
}
