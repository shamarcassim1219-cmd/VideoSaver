import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/lang.dart';
import '../core/plan_badge.dart';
import '../core/theme.dart';
import '../screens/pay_parts.dart';

/// A plan was turned on: the crown (Premium) or the diamond (Pro) lands, a ring goes out from it, paper flies, and light turns behind.
class PlanParty extends StatefulWidget {
  final bool premium;
  final String title, sub, button;
  final VoidCallback onDone;
  const PlanParty({super.key, required this.premium, required this.title, required this.sub, required this.button, required this.onDone});
  @override
  State<PlanParty> createState() => _PlanPartyState();
}

class _PlanPartyState extends State<PlanParty> with TickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(seconds: 16));
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
      return;
    }
    _in.forward();
    _turn.repeat();
    // felt when it lands, and when the ring goes out
    Future.delayed(const Duration(milliseconds: 420), () => mounted ? HapticFeedback.heavyImpact() : null);
    Future.delayed(const Duration(milliseconds: 640), () => mounted ? HapticFeedback.lightImpact() : null);
  }

  @override
  void dispose() {
    _in.dispose();
    _turn.dispose();
    super.dispose();
  }

  double _part(double from, double to, Curve c) => c.transform(((_in.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final p = widget.premium;
    return AnimatedBuilder(
      animation: Listenable.merge([_in, _turn]),
      builder: (context, _) {
        final land = _part(0, .26, Curves.elasticOut), seen = _part(0, .07, Curves.easeOut), words = _part(.2, .36, Curves.easeOutCubic), low = _part(.3, .46, Curves.easeOutCubic);
        final breathe = 1 + .025 * math.sin(_turn.value * 2 * math.pi * 5);
        return Stack(children: [
          Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _Party(p, _in.value, _turn.value, VC.dark)))),
          Column(children: [
            const Spacer(flex: 5),
            Opacity(
              opacity: seen,
              child: Transform.scale(
                scale: (.2 + .8 * land) * breathe,
                child: Transform.rotate(angle: (1 - land) * -.5, child: PlanIcon(premium: p, size: p ? 158 : 142, shine: (_turn.value * 7) % 1)),
              ),
            ),
            const SizedBox(height: 54),
            Opacity(
              opacity: words,
              child: Transform.translate(
                offset: Offset(0, 26 * (1 - words)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  child: Column(children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text(widget.title, style: TextStyle(fontSize: 40, height: 1.15, letterSpacing: -1.2, fontWeight: FontWeight.w800, color: VC.text))),
                    const SizedBox(height: 12),
                    if (widget.sub.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), color: (p ? const Color(0xFFE2A32B) : const Color(0xFF6F9BFF)).withAlpha(VC.dark ? 46 : 54)),
                        child: Text(widget.sub, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p ? (VC.dark ? const Color(0xFFF2C76A) : const Color(0xFF7A5206)) : (VC.dark ? const Color(0xFFB9D0FF) : const Color(0xFF23488F)))),
                      ),
                  ]),
                ),
              ),
            ),
            const Spacer(flex: 6),
            SafeArea(
              top: false,
              child: Opacity(
                opacity: low,
                child: Transform.translate(offset: Offset(0, 30 * (1 - low)), child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 18), child: PlanButton(widget.button.isEmpty ? tr('done') : widget.button, gold: p, onPressed: widget.onDone))),
              ),
            ),
          ]),
        ]);
      },
    );
  }
}

class _Party extends CustomPainter {
  final bool gold, dark;
  final double t, turn; // t: 0 to 1 once; turn: round and round
  _Party(this.gold, this.t, this.turn, this.dark);

  static const _n = 74;

  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height * .345), main = gold ? const Color(0xFFE9B64B) : const Color(0xFF6F9BFF), pale = gold ? const Color(0xFFFFF3CF) : const Color(0xFFDCE8FF);
    final on = Curves.easeOut.transform(((t - .05) / .2).clamp(0.0, 1.0)), far = s.height * .62;
    // the glow
    canvas.drawCircle(c, far * .72, Paint()..shader = RadialGradient(colors: [main.withAlpha(((dark ? 120 : 90) * on).round()), main.withAlpha(0)]).createShader(Rect.fromCircle(center: c, radius: far * .72)));
    // light that turns
    final ray = Paint()..shader = RadialGradient(colors: [pale.withAlpha(((dark ? 62 : 110) * on).round()), pale.withAlpha(0)]).createShader(Rect.fromCircle(center: c, radius: far));
    for (var i = 0; i < 12; i++) {
      final a = (i / 12 + turn) * 2 * math.pi, w = (i.isEven ? .11 : .06) * on;
      canvas.drawPath(Path()..addPolygon([c, c + Offset(math.cos(a - w), math.sin(a - w)) * far, c + Offset(math.cos(a + w), math.sin(a + w)) * far], true), ray);
    }
    // two rings go out when it lands
    for (final (from, wide) in const [(.1, 9.0), (.17, 4.0)]) {
      final k = ((t - from) / .24).clamp(0.0, 1.0);
      if (k <= 0 || k >= 1) continue;
      canvas.drawCircle(
          c,
          60 + 250 * Curves.easeOutCubic.transform(k),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = wide * (1 - k)
            ..color = pale.withAlpha((220 * (1 - k)).round()));
    }
    // paper: thrown out of the middle, then it falls and turns
    final colors = gold ? const [Color(0xFFFFE39A), Color(0xFFE2A32B), Color(0xFFFFF7DC), Color(0xFFFF8F6B)] : const [Color(0xFF8FB4FF), Color(0xFF3F6FE8), Color(0xFFF7FAFF), Color(0xFF7BE0D0)];
    final k = ((t - .1) / .9).clamp(0.0, 1.0);
    if (k > 0 && k < 1) {
      for (var i = 0; i < _n; i++) {
        double r(int q) => ((math.sin(i * 127.1 + q * 311.7) * 43758.5453) % 1).abs();
        final a = r(1) * 2 * math.pi, v = 130 + r(2) * 260, go = 1 - math.pow(1 - k, 4).toDouble();
        final at = c + Offset(math.cos(a) * v * go, math.sin(a) * v * go * .9 + 620 * k * k * (.55 + r(3) * .6)) + Offset(math.sin(k * 9 + i) * 9, 0);
        final w = 6 + r(4) * 6, flat = math.cos(k * (12 + r(5) * 14) + i).abs();
        canvas.save();
        canvas.translate(at.dx, at.dy);
        canvas.rotate(r(6) * 6 + k * (r(7) - .5) * 14);
        final paint = Paint()..color = colors[i % 4].withAlpha((255 * (k > .75 ? (1 - k) * 4 : 1)).round());
        i % 3 == 0 ? canvas.drawCircle(Offset.zero, w * .42, paint) : canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: w * 1.5 * (.25 + .75 * flat)), const Radius.circular(1.6)), paint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_Party old) => old.t != t || old.turn != turn || old.gold != gold || old.dark != dark;
}
