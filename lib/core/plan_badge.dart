import 'package:flutter/material.dart';

import 'account_api.dart';
import 'bot_api.dart';

/// What this account has: 'premium' = WhatsApp and Telegram, 'pro' = one of the two, '' = neither.
String get planKind => BotApi.I.proCached || AccountApi.I.isPro ? 'premium' : BotApi.I.packs.isNotEmpty ? 'pro' : '';

/// PREMIUM: gold with a crown, and a light that runs over it. PRO: a quiet one with a star.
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
    final move = widget.premium && !MediaQuery.disableAnimationsOf(context);
    if (move && _a == null) _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat();
  }

  @override
  void dispose() {
    _a?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.size, p = widget.premium;
    const ink = Color(0xFF3A2606);
    final fg = p ? ink : const Color(0xFFD3BD9B);
    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      p ? CustomPaint(size: Size(h * .62, h * .5), painter: _Crown(ink)) : Icon(Icons.star_rounded, size: h * .62, color: fg),
      SizedBox(width: h * .2),
      Text(p ? 'PREMIUM' : 'PRO', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: h * .46, height: 1, letterSpacing: p ? .8 : .5, fontWeight: FontWeight.w800, color: fg)),
    ]);
    Widget body(double t) => Container(
          height: h,
          padding: EdgeInsets.symmetric(horizontal: h * .42),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(h / 2),
            color: p ? null : const Color(0xFF2E2A23),
            border: p ? null : Border.all(color: const Color(0xFF6B5C44)),
            gradient: !p
                ? null
                : LinearGradient(
                    begin: Alignment(-3 + 6 * t, -1),
                    end: Alignment(-1 + 6 * t, 1),
                    colors: const [Color(0xFFF0BE4C), Color(0xFFFFF4CF), Color(0xFFE2A32B)],
                  ),
            boxShadow: p ? const [BoxShadow(color: Color(0x66E2A32B), blurRadius: 12, offset: Offset(0, 2))] : null,
          ),
          child: row,
        );
    final a = _a;
    return Semantics(label: p ? 'Premium' : 'Pro', excludeSemantics: true, child: a == null ? body(.4) : RepaintBoundary(child: AnimatedBuilder(animation: a, builder: (_, __) => body(Curves.easeInOut.transform((a.value * 2).clamp(0, 1).toDouble())))));
  }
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
