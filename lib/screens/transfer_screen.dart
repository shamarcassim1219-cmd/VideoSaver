import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'freefire_screen.dart' show usdtMoney;
import 'wallet_screen.dart';

/// Moves money between the two wallets like an exchange app does: From, To, amount with Max, what arrives, Confirm.
/// Main wallet (LKR) <-> Mini Wallet (USDT); the round arrow in the middle turns the direction. Pops true when money was moved.
class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key});
  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  static const _gold = Color(0xFFF0B90B);
  final _amount = TextEditingController();
  Map<String, dynamic>? _d;
  String? _err;
  bool _busy = false, _moved = false;

  double _n(String k) => ((_d?[k] as num?) ?? 0).toDouble();
  double get _bal => _n('balance');
  double get _mini => _n('ffBalance');
  double get _rate => _n('rate');
  String get _cur => (_d?['currency'] ?? 'Rs.').toString();
  bool _back = false; // false: main -> mini (typed in LKR), true: mini -> main (typed in USDT)
  int _turns = 0;
  double get _give => double.tryParse(_amount.text.trim()) ?? 0;
  double get _have => _back ? _mini : _bal;
  /// Cut, not rounded, the same way the server does it.
  double get _get {
    if (_rate <= 0) return 0;
    return _back ? (_give * _rate * 100 + 1e-6).floorToDouble() / 100 : (_give / _rate * 10000 + 1e-6).floorToDouble() / 10000;
  }

  String _from(num v) => _back ? usdtMoney(v) : walletMoney(v, _cur);
  String _to(num v) => _back ? walletMoney(v, _cur) : usdtMoney(v);

  void _swap() {
    if (_busy) return;
    if (_d?['topups'] is! List) {
      // the server is not updated yet: it knows only one direction
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('This is temporarily unavailable. Please try again later.'))));
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _back = !_back;
      _turns++;
      _amount.clear();
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await BotApi.I.ffInfo();
      if (mounted) {
        setState(() {
          _d = d;
          _err = null;
        });
      }
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  void _setPart(double part) {
    // never more than the balance: the rest is cut, not rounded up
    final p = _back ? 10000 : 100;
    final v = (_have * part * p + 1e-6).floorToDouble() / p;
    setState(() => _amount.text = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(_back ? 4 : 2).replaceFirst(RegExp(r'0+$'), ''));
  }

  Future<void> _confirm() async {
    final give = _give, back = _back;
    if (_busy || give <= 0 || give > _have) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final r = await BotApi.I.ffTransfer(give, toMain: back);
      final got = ((r['got'] as num?) ?? _get).toDouble();
      _moved = true;
      _amount.clear();
      WalletInfo.I.refresh();
      final text = '${_from(give)}  →  ${_to(got)}';
      await _load();
      if (mounted) await _done(text);
    } on BotError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _done(String text) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: VC.solid,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutBack,
                builder: (_, v, child) => Transform.scale(scale: v, child: child),
                child: IconBubble(Icons.check_circle_rounded, size: 72, bg: VC.greenSoft, fg: VC.green),
              ),
              const SizedBox(height: 14),
              Text(tx('Transfer done'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(text, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontWeight: FontWeight.w700)),
              const SizedBox(height: 20),
              GreenButton(tr('done'), onPressed: () => Navigator.pop(c)),
            ]),
          ),
        ),
      );

  Widget _side(String label, String name, String balance, IconData icon, Color color) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          SizedBox(width: 46, child: Text(label, style: TextStyle(color: VC.sub, fontSize: 13))),
          IconBubble(icon, size: 38, bg: color.withAlpha(34), fg: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              Text(balance, style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(width: 56),
        ]),
      );

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) Navigator.of(context).pop(_moved);
          },
          child: Scaffold(
            appBar: AppBar(title: Text(tx('Transfer'), style: const TextStyle(fontWeight: FontWeight.w700))),
            body: _d == null
                ? Center(
                    child: _err == null
                        ? CircularProgressIndicator(color: VC.green)
                        : Column(mainAxisSize: MainAxisSize.min, children: [
                            Padding(padding: const EdgeInsets.all(20), child: Text(_err!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
                            OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
                          ]),
                  )
                : _body(),
          ),
        ),
      );

  Widget _body() {
    final give = _give, over = give > _have;
    final main = (tx('Main wallet'), walletMoney(_bal, _cur), Icons.account_balance_wallet_rounded, VC.green);
    final mini = (tx('Mini Wallet'), usdtMoney(_mini), Icons.local_fire_department_rounded, const Color(0xFFFF6B1A));
    final from = _back ? mini : main, to = _back ? main : mini;
    final log = ((_d!['ffLog'] as List?) ?? []).whereType<Map>().toList();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
      FlowHero.of(_gold, icon: Icons.swap_horiz_rounded, title: tx('Transfer'), sub: _back ? tx('From the Mini Wallet to the main wallet.') : tx('From the main wallet to the Mini Wallet.')),
      const SizedBox(height: 14),
      VCard(
        padding: EdgeInsets.zero,
        child: Stack(alignment: Alignment.centerRight, children: [
          Column(children: [
            _side(tx('From'), from.$1, from.$2, from.$3, from.$4),
            Divider(height: 1, indent: 62, color: VC.rowLine),
            _side(tx('To'), to.$1, to.$2, to.$3, to.$4),
          ]),
          // tap to turn the direction
          Positioned(
            right: 14,
            child: Semantics(
              button: true,
              label: tx('Change the direction'),
              child: Material(
                color: _gold,
                shape: const CircleBorder(),
                elevation: 3,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _swap,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: AnimatedRotation(
                      turns: _turns / 2,
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      child: const Icon(Icons.swap_vert_rounded, size: 26, color: Color(0xFF1E1A08)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 6),
      Center(child: Text(tx('Tap the round arrow to change the direction.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 12))),
      const SizedBox(height: 18),
      SectionLabel(tx('Amount')),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        decoration: BoxDecoration(
          color: VC.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: over ? VC.red : VC.line, width: over ? 1.5 : 1),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(_back ? r'^\d*\.?\d{0,4}' : r'^\d*\.?\d{0,2}'))],
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              decoration: const InputDecoration(hintText: '0', border: InputBorder.none, filled: false),
            ),
          ),
          Text(_back ? 'USDT' : _cur, style: TextStyle(color: VC.sub, fontWeight: FontWeight.w700)),
          TextButton(onPressed: () => _setPart(1), child: const Text('MAX', style: TextStyle(color: _gold, fontWeight: FontWeight.w800))),
        ]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: Text(over ? tx('Not enough balance') : '${tx('Available')}: ${_from(_have)}',
              style: TextStyle(fontSize: 12.5, color: over ? VC.red : VC.sub, fontWeight: FontWeight.w600)),
        ),
        for (final p in const [25, 50, 75])
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _setPart(p / 100),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(8)),
                child: Text('$p%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 16),
      VCard(
        child: Column(children: [
          Row(children: [
            Expanded(child: Text(tx('You receive'), style: TextStyle(color: VC.sub))),
            Text(_to(_get), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(tx('Rate'), style: TextStyle(color: VC.sub))),
            Text('1 USDT = ${walletMoney(_rate, _cur)}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      if (_have <= 0)
        GreenButton(tx('Top up'), onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _back ? TopUpScreen(miniRate: _rate) : const TopUpScreen()));
          _load();
        })
      else
        GreenButton(tx('Confirm transfer'), busy: _busy, onPressed: give > 0 && _get > 0 && !over && _rate > 0 ? _confirm : null),
      if (log.isNotEmpty) ...[
        const SizedBox(height: 22),
        SectionLabel(tx('Mini Wallet history')),
        VCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < log.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 16, color: VC.rowLine),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((log[i]['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(walletWhen(((log[i]['at'] as num?) ?? 0).toInt()), style: TextStyle(fontSize: 12, color: VC.sub)),
                    ]),
                  ),
                  Text('${((log[i]['amount'] as num?) ?? 0) > 0 ? '+' : ''}${usdtMoney((log[i]['amount'] as num?) ?? 0)}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: ((log[i]['amount'] as num?) ?? 0) < 0 ? VC.red : VC.green)),
                ]),
              ),
            ],
          ]),
        ),
      ],
    ]);
  }
}
