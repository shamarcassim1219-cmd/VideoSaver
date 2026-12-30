import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/theme.dart';
import 'pay_parts.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// "Rs. 1,500" / "Rs. 1,500.50": thousands commas, decimals only when there are some.
String walletMoney(num v, String cur) {
  final neg = v < 0;
  final a = v.abs().toDouble();
  final whole = a.truncate().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final cents = ((a - a.truncate()) * 100).round();
  final s = cents == 0 ? whole : '$whole.${cents.toString().padLeft(2, '0')}';
  return '${neg ? '-' : ''}$cur $s';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "21 Dec 2026, 8:44 AM" in the phone's own time zone.
String walletWhen(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.day} ${_months[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// The balance shown on the Settings row; refreshed when Settings opens and when the wallet page closes.
class WalletInfo extends ValueNotifier<String> {
  WalletInfo._() : super('');
  static final I = WalletInfo._();
  String _of = ''; // whose money it is
  Future<void> refresh() async {
    final acc = AccountApi.I.email;
    if (_of != acc) value = '';
    _of = acc;
    // what it was the last time stands there until the server has answered
    if (value.isEmpty) {
      PageKeep.get('wallet').then((w) {
        if (w != null && value.isEmpty && AccountApi.I.email == acc) value = _text(w);
      });
    }
    try {
      final w = await BotApi.I.wallet();
      if (AccountApi.I.email != acc) return;
      value = _text(w);
      PageKeep.put('wallet', w, acc: acc);
    } catch (_) {}
  }

  static String _text(Map w) => walletMoney((w['balance'] as num?) ?? 0, (w['currency'] ?? 'Rs.').toString());
}

/// Settings > Wallet: the balance, Top up, and the whole history (newest first, date and time).
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});
  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  Map<String, dynamic>? _w;
  String? _err;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    PageKeep.get('wallet').then((w) {
      if (mounted && _w == null && w != null) setState(() => _w = w);
    });
    _load();
    // a top-up the Local Team approves shows up by itself
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    WalletInfo.I.refresh();
    super.dispose();
  }

  Future<void> _load() async {
    final acc = AccountApi.I.email;
    try {
      final w = await BotApi.I.wallet();
      PageKeep.put('wallet', w, acc: acc);
      if (!mounted) return;
      setState(() {
        _w = w;
        _err = null;
      });
    } on BotError catch (e) {
      if (mounted && _w == null) setState(() => _err = e.message);
    }
  }

  String get _cur => (_w?['currency'] ?? 'Rs.').toString();
  double get _bal => ((_w?['balance'] as num?) ?? 0).toDouble();
  Future<void> _topUp([double? amount]) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => TopUpScreen(amount: amount)));
    if (ok == true && mounted) {
      _toast(context, tr('walletTopUpSent'));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('wallet'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: _w == null
              ? (_err != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_err!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                          const SizedBox(height: 12),
                          OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
                        ]),
                      ),
                    )
                  : Center(child: CircularProgressIndicator(color: VC.green)))
              : RefreshIndicator(onRefresh: _load, child: _body()),
        ),
      );

  Widget _body() {
    final hist = ((_w!['history'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
    final pending = _w!['pendingTopup'] == true;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), physics: const AlwaysScrollableScrollPhysics(), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.account_balance_wallet_rounded, color: VC.onCardSub, size: 20),
            const SizedBox(width: 8),
            Text(tr('walletBalance'), style: const TextStyle(color: VC.onCardSub, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 8),
          Text(walletMoney(_bal, _cur), style: const TextStyle(color: VC.onCard, fontSize: 34, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: VC.onCard, foregroundColor: const Color(0xFFF5EADA), padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: pending ? null : () => _topUp(),
                  icon: const Icon(Icons.add_rounded),
                  label: FittedBox(child: Text(tr('walletTopUp'), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              ),
            ),
          ]),
        ]),
      ),
      if (pending)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: VCard(
            child: Row(children: [
              Icon(Icons.hourglass_top_rounded, color: VC.green),
              const SizedBox(width: 10),
              Expanded(child: Text(tr('walletPending'), style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      const SizedBox(height: 18),
      SectionLabel(tr('walletHistory')),
      if (hist.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(tr('walletNoHistory'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
        )
      else
        VCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < hist.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 62, color: VC.rowLine),
              _histRow(hist[i]),
            ],
          ]),
        ),
    ]);
  }

  Widget _histRow(Map<String, dynamic> h) {
    final type = (h['type'] ?? '').toString();
    final status = (h['status'] ?? 'done').toString();
    final amount = ((h['amount'] as num?) ?? 0).toDouble();
    final days = ((h['days'] as num?) ?? 0).toInt();
    final bal = h['balance'] as num?;
    final (icon, color) = switch (type) {
      'topup' => (Icons.add_circle_rounded, VC.green),
      'purchase' => (Icons.workspace_premium_rounded, const Color(0xFFE08A00)),
      'gift' => (Icons.card_giftcard_rounded, const Color(0xFF229ED9)),
      _ => (Icons.receipt_long_rounded, const Color(0xFF5E5CE6)),
    };
    final title = switch (type) {
      'topup' => tr('wTopup'),
      'gift' => tr('wGift'),
      _ => (h['title'] ?? '').toString(),
    };
    final right = amount != 0 ? '${amount > 0 ? '+' : ''}${walletMoney(amount, _cur)}' : (days > 0 ? '+${tr('wDays', {'n': '$days'})}' : '');
    final rightColor = status == 'rejected' ? VC.sub : (amount < 0 ? VC.red : VC.green);
    final sub = <String>[
      walletWhen(((h['at'] as num?) ?? 0).toInt()),
      if (type == 'purchase' && days > 0) tr('wDays', {'n': '$days'}),
      if (bal != null) tr('wBalanceAfter', {'b': walletMoney(bal, _cur)}),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconBubble(icon, size: 38, bg: color.withAlpha(30), fg: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(fontSize: 12, color: VC.sub)),
            if (status == 'pending' || status == 'rejected') ...[
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                    color: (status == 'pending' ? const Color(0xFF9A6700) : VC.red).withAlpha(28), borderRadius: BorderRadius.circular(8)),
                child: Text(status == 'pending' ? tr('wChecking') : tr('wRejected'),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: status == 'pending' ? const Color(0xFF9A6700) : VC.red)),
              ),
              if (status == 'rejected' && (h['reason'] ?? '').toString().isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 3), child: Text(h['reason'].toString(), style: TextStyle(fontSize: 12, color: VC.red))),
            ],
          ]),
        ),
        const SizedBox(width: 8),
        if (right.isNotEmpty)
          Text(right, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: rightColor)),
      ]),
    );
  }
}

/// Top up: amount, pay reference + slip. The money lands in the wallet after it is checked.
/// Pops true when the top-up was sent.
class TopUpScreen extends StatefulWidget {
  final double? amount;
  const TopUpScreen({super.key, this.amount});
  @override
  State<TopUpScreen> createState() => _TopUpScreenState();
}

class _TopUpScreenState extends State<TopUpScreen> {
  Map<String, dynamic>? _w;
  List<Map<String, dynamic>> _methods = [];
  int _method = 0;
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  Uint8List? _slip;
  bool _sending = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    if (widget.amount != null && widget.amount! > 0) {
      final a = widget.amount!;
      _amount.text = a == a.roundToDouble() ? a.toInt().toString() : a.toStringAsFixed(2);
    }
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final w = await BotApi.I.wallet();
      if (!mounted) return;
      setState(() {
        _w = w;
        _methods = ((w['methods'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
        _method = _method < _methods.length ? _method : 0;
      });
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  String get _cur => (_w?['currency'] ?? 'Rs.').toString();
  double get _min => ((_w?['minTopup'] as num?) ?? 100).toDouble();
  double get _max => ((_w?['maxTopup'] as num?) ?? 100000).toDouble();
  Map<String, dynamic>? get _m => _methods.isEmpty ? null : _methods[_method];
  bool get _needSlip => _m?['needSlip'] != false;

  Future<void> _pickSlip() async {
    final b = await pickSlip();
    if (b != null && mounted) setState(() => _slip = b);
  }

  Future<void> _submit() async {
    final amt = double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;
    if (amt < _min || amt > _max) {
      return _toast(context, tr('walletAmountBad', {'min': walletMoney(_min, _cur), 'max': walletMoney(_max, _cur)}));
    }
    final ref = _ref.text.trim();
    if (ref.length < 4) return _toast(context, tr('needRef'));
    if (_needSlip && _slip == null) return _toast(context, tr('needSlip'));
    setState(() => _sending = true);
    try {
      await BotApi.I.walletTopup(amt, ref, _slip == null ? '' : base64Encode(_slip!), method: _methods.isEmpty ? '' : _methods[_method]['id'].toString());
      if (mounted) Navigator.of(context).pop(true);
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('walletTopUpTitle'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: _w == null
              ? Center(child: _err != null ? Text(_err!, style: TextStyle(color: VC.red)) : CircularProgressIndicator(color: VC.green))
              : Column(children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
                      VCard(
                        child: Column(children: [
                          TextField(
                            controller: _amount,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(fontSize: 38, letterSpacing: -1, fontWeight: FontWeight.w800),
                            decoration: InputDecoration(border: InputBorder.none, hintText: '${_min.toInt()}+', prefixText: '$_cur ', prefixStyle: TextStyle(fontSize: 20, color: VC.sub, fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(height: 6),
                          Row(children: [
                            for (final a in const [500, 1000, 2000, 5000])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: Material(
                                    color: _amount.text == '$a' ? VC.green : VC.greenSoft,
                                    shape: const StadiumBorder(),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => setState(() => _amount.text = '$a'),
                                      child: Padding(padding: EdgeInsets.symmetric(vertical: 11), child: Text('$a', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: _amount.text == '$a' ? VC.on : VC.green))),
                                    ),
                                  ),
                                ),
                              ),
                          ]),
                        ]),
                      ),
                      const SizedBox(height: 18),
                      SectionLabel(tr('payMethod')),
                      for (var i = 0; i < _methods.length; i++)
                        PayWay(
                          icon: payIcon('${_methods[i]['kind'] ?? ''}'),
                          name: '${_methods[i]['name']}',
                          on: _method == i,
                          onTap: () => setState(() => _method = i),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            PayDetails(_methods[i]),
                            const SizedBox(height: 12),
                            RefField(_ref),
                            if (_methods[i]['needSlip'] != false) ...[const SizedBox(height: 10), SlipBox(slip: _slip, onTap: _pickSlip)],
                          ]),
                        ),
                      if (_methods.isEmpty) Text(tr('notAvailableNow'), style: TextStyle(color: VC.sub)),
                    ]),
                  ),
                  if (_methods.isNotEmpty)
                    SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 12), child: GreenButton(tx('I have paid'), busy: _sending, onPressed: _submit))),
                ]),
        ),
      );
}
