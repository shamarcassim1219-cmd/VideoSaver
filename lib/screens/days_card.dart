import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'wallet_screen.dart';

/// "Choose your days": minus / plus (1 to [max]), the price moves along, paid from the wallet.
class DaysCard extends StatefulWidget {
  const DaysCard({super.key, required this.what, required this.title, required this.sub, required this.perDay, required this.max, required this.balance, required this.currency, required this.onBought, required this.onTopUp});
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

  double get _price => (widget.perDay * _days * 100).round() / 100;

  void _set(int d) {
    final v = d.clamp(1, widget.max).toInt();
    if (v == _days) return;
    HapticFeedback.selectionClick();
    setState(() => _days = v);
  }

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
      final r = await BotApi.I.walletBuyDays(widget.what, days, price);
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

  Widget _round(IconData i, String tip, VoidCallback? f) => IconButton.filled(
        tooltip: tip,
        style: IconButton.styleFrom(backgroundColor: VC.greenSoft, foregroundColor: VC.green, disabledBackgroundColor: VC.soft, fixedSize: const Size(50, 50)),
        onPressed: f,
        icon: Icon(i, size: 26),
      );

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
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _round(Icons.remove_rounded, tx('Less'), _busy || _days <= 1 ? null : () => _set(_days - 1)),
          Column(children: [
            Text('$_days', style: const TextStyle(fontSize: 38, height: 1.05, fontWeight: FontWeight.w800)),
            Text(tx('days'), style: TextStyle(color: VC.sub)),
          ]),
          _round(Icons.add_rounded, tx('More'), _busy || _days >= widget.max ? null : () => _set(_days + 1)),
        ]),
        if (widget.max > 1)
          Slider(value: _days.toDouble(), min: 1, max: widget.max.toDouble(), divisions: widget.max - 1, activeColor: VC.green, onChanged: _busy ? null : (v) => _set(v.round())),
        const SizedBox(height: 6),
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
