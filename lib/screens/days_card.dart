import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/lang.dart';
import '../core/theme.dart';

/// The price after a discount, with the same rounding as the server (which decides the real price).
double priceAfter(double amount, int percent) {
  if (percent <= 0 || amount <= 0) return amount;
  final v = amount * (100 - percent) / 100;
  return amount >= 100 ? v.roundToDouble().clamp(1, double.infinity).toDouble() : ((v * 100).round() / 100).clamp(.01, double.infinity).toDouble();
}

/// The new price, and beside it the old one crossed out with the percent.
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.now, this.old = '', this.percent = 0, this.color, this.size = 20, this.center = false});
  final String now, old;
  final int percent;
  final Color? color;
  final double size;
  final bool center;
  @override
  Widget build(BuildContext context) => Wrap(
        alignment: center ? WrapAlignment.center : WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: [
          if (percent > 0) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: VC.red, borderRadius: BorderRadius.circular(8)),
              child: Text('-$percent%', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
            ),
            Text(old, style: TextStyle(fontSize: size * .74, color: VC.sub, fontWeight: FontWeight.w600, decoration: TextDecoration.lineThrough, decorationColor: VC.red, decorationThickness: 2)),
          ],
          Text(now, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color ?? VC.green)),
        ],
      );
}

/// Minus / plus and a slider for a number of days.
class DaysPicker extends StatelessWidget {
  const DaysPicker({super.key, required this.days, required this.min, required this.max, required this.onChanged});
  final int days, min, max;
  final ValueChanged<int>? onChanged; // null = locked

  void _set(int d) {
    final v = d.clamp(min, max).toInt();
    if (v == days) return;
    HapticFeedback.selectionClick();
    onChanged!(v);
  }

  Widget _round(IconData i, String tip, VoidCallback? f) => IconButton.filled(
        tooltip: tip,
        style: IconButton.styleFrom(backgroundColor: VC.greenSoft, foregroundColor: VC.green, disabledBackgroundColor: VC.soft, fixedSize: const Size(50, 50)),
        onPressed: f,
        icon: Icon(i, size: 26),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _round(Icons.remove_rounded, tx('Less'), onChanged == null || days <= min ? null : () => _set(days - 1)),
          Column(children: [
            Text('$days', style: const TextStyle(fontSize: 38, height: 1.05, fontWeight: FontWeight.w800)),
            Text(tx('days'), style: TextStyle(color: VC.sub)),
          ]),
          _round(Icons.add_rounded, tx('More'), onChanged == null || days >= max ? null : () => _set(days + 1)),
        ]),
        if (max > min)
          Slider(value: days.toDouble(), min: min.toDouble(), max: max.toDouble(), divisions: max - min, activeColor: VC.green, onChanged: onChanged == null ? null : (v) => _set(v.round())),
      ]);
}
