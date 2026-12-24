import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'wallet_screen.dart';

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

/// "Choose your days": minus / plus (1 to [max]), the price moves along, paid from the wallet.
class DaysCard extends StatefulWidget {
  const DaysCard({super.key, required this.what, required this.title, required this.sub, required this.perDay, required this.max, required this.balance, required this.currency, required this.onBought, required this.onTopUp, this.percent = 0, this.promo = ''});
  final int percent; // discount of the promo code in use
  final String promo;
  final String what, title, sub, currency;
  final double perDay, balance;
  final int max;
  final ValueChanged<Map<String, dynamic>> onBought;
  final ValueChanged<double> onTopUp;
  @override
  State<DaysCard> createState() => _DaysCardState();
}

class _DaysCardState extends State<DaysCard> {
  late int _days = widget.max < 7 ? widget.max : 7;
  bool _busy = false;

  double get _full => (widget.perDay * _days * 100).round() / 100;
  double get _price => priceAfter(_full, widget.percent);

  Future<void> _buy() async {
    final a = walletMoney(_price, widget.currency), days = _days, price = _price;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.dialog,
        content: Text(tx('Pay {a} from your wallet for {p}, {n} days?', {'a': a, 'p': widget.title, 'n': '$days'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('payFromWallet', {'a': a}))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await BotApi.I.walletBuyDays(widget.what, days, price, promo: widget.promo);
      if (mounted) widget.onBought(r);
    } on BotError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tx(e.message))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final short = _price - widget.balance;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: VC.green.withAlpha(110), width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(widget.sub, style: TextStyle(color: VC.sub, fontSize: 13.5)),
        const SizedBox(height: 14),
        DaysPicker(days: _days, min: 1, max: widget.max, onChanged: _busy ? null : (d) => setState(() => _days = d)),
        const SizedBox(height: 2),
        PriceTag(now: walletMoney(_price, widget.currency), old: walletMoney(_full, widget.currency), percent: _price < _full ? widget.percent : 0, size: 22, center: true),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: Colors.white, shape: const StadiumBorder()),
            onPressed: _busy ? null : (short > 0.0001 ? () => widget.onTopUp(short) : _buy),
            child: _busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(short > 0.0001 ? tr('walletNeedMore', {'a': walletMoney(short, widget.currency)}) : tr('payFromWallet', {'a': walletMoney(_price, widget.currency)}),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
          ),
        ),
      ]),
    );
  }
}
