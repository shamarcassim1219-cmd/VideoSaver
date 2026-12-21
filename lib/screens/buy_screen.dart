import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'wallet_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

enum _Step { loading, plans, pay, pending, approved, rejected }

/// Buy a bot plan: choose plan -> pay to the admin's account -> reference number + slip photo -> pending -> result.
class BuyScreen extends StatefulWidget {
  const BuyScreen({super.key});
  @override
  State<BuyScreen> createState() => _BuyScreenState();
}

class _BuyScreenState extends State<BuyScreen> {
  _Step _step = _Step.loading;
  List<Map<String, dynamic>> _offers = [];
  Map<String, dynamic> _bank = {};
  List<Map<String, dynamic>> _methods = []; // the ways to pay the admin added (bank transfer, cash, Binance ...)
  int _method = 0;
  Map<String, dynamic>? _last;
  int _offer = 0;
  final _ref = TextEditingController();
  Uint8List? _slip;
  bool _sending = false;
  String? _err;
  Timer? _poll;
  double _bal = 0;
  String _cur = 'Rs.';
  bool _paying = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _ref.dispose();
    super.dispose();
  }

  Future<void> _loadWallet() async {
    try {
      final w = await BotApi.I.wallet();
      _bal = ((w['balance'] as num?) ?? 0).toDouble();
      _cur = (w['currency'] ?? 'Rs.').toString();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// Price of plan #i as a number (the first number in its price text), 0 when it has none.
  double _amountOf(int i) => ((_offers[i]['amount'] as num?) ?? _num((_offers[i]['price'] ?? '').toString())).toDouble();
  static double _num(String t) => double.tryParse(RegExp(r'\d+(?:\.\d+)?').firstMatch(t.replaceAll(',', ''))?.group(0) ?? '') ?? 0;

  /// Pays the chosen plan from the wallet: Pro is on right away.
  Future<void> _payWallet() async {
    final o = _offers[_offer];
    final a = walletMoney(_amountOf(_offer), _cur);
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.card,
        content: Text(tr('payWalletConfirm', {'a': a, 'p': o['name'].toString()})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('payFromWallet', {'a': a}))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _paying = true);
    try {
      final r = await BotApi.I.walletBuy(_offer);
      _bal = ((r['balance'] as num?) ?? _bal).toDouble();
      _last = {'days': r['days'], 'wallet': true};
      await BotApi.I.refreshDevicePro();
      WalletInfo.I.refresh();
      if (mounted) setState(() => _step = _Step.approved);
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
      _loadWallet();
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  /// Not enough money: top up first (the missing amount is filled in), then come back here.
  Future<void> _topUpFirst(double need) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => TopUpScreen(amount: need)));
    if (ok == true && mounted) _toast(context, tr('walletTopUpSent'));
    _loadWallet();
  }

  Future<void> _load() async {
    _loadWallet();
    try {
      final d = await BotApi.I.payInfo();
      _offers = ((d['offers'] as List?) ?? []).cast<Map<String, dynamic>>();
      _bank = (d['bank'] as Map?)?.cast<String, dynamic>() ?? {};
      _methods = ((d['methods'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      if (_method >= _methods.length) _method = 0;
      _last = (d['last'] as Map?)?.cast<String, dynamic>();
      _err = null;
      if (_last?['status'] == 'pending') {
        _goPending();
      } else {
        _step = _Step.plans;
      }
    } on BotError catch (e) {
      _err = e.message;
      _step = _Step.plans;
    }
    if (mounted) setState(() {});
  }

  void _goPending() {
    _step = _Step.pending;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => _check());
  }

  Future<void> _check() async {
    try {
      final d = await BotApi.I.payStatus();
      final last = (d['last'] as Map?)?.cast<String, dynamic>();
      if (last == null || !mounted) return;
      setState(() {
        _last = last;
        if (last['status'] == 'approved') {
          _step = _Step.approved;
          _poll?.cancel();
        } else if (last['status'] == 'rejected') {
          _step = _Step.rejected;
          _poll?.cancel();
        }
      });
    } catch (_) {}
  }

  Future<void> _pickSlip() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 2400, imageQuality: 75);
    if (x == null) return;
    final b = await x.readAsBytes();
    if (mounted) setState(() => _slip = b);
  }

  Map<String, dynamic>? get _m => _methods.isEmpty ? null : _methods[_method];
  bool get _needSlip => _m == null || _m!['needSlip'] != false;

  IconData _kindIcon(String k) => switch (k) {
        'bank' => Icons.account_balance_rounded,
        'cash' => Icons.payments_rounded,
        'crypto' => Icons.currency_bitcoin_rounded,
        'wallet' => Icons.account_balance_wallet_rounded,
        _ => Icons.credit_card_rounded,
      };

  Future<void> _submit() async {
    final ref = _ref.text.trim();
    if (ref.length < 4) return _toast(context, tr('needRef'));
    if (_needSlip && _slip == null) return _toast(context, tr('needSlip'));
    setState(() => _sending = true);
    try {
      final d = await BotApi.I.paySubmit(_offer, ref, _slip == null ? '' : base64Encode(_slip!), method: _methods.isEmpty ? '' : _methods[_method]['id'].toString());
      _last = (d['last'] as Map?)?.cast<String, dynamic>();
      _ref.clear();
      _slip = null;
      _goPending();
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => PopScope(
          // after Pro was turned on, the phone's back button reports it too
          canPop: _step != _Step.approved,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) Navigator.of(context).pop(true);
          },
          child: Scaffold(
          appBar: AppBar(title: Text(tr('buyPlan'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: KeyedSubtree(key: ValueKey(_step), child: _body()),
          ),
        ),
        ),
      );

  Widget _body() => switch (_step) {
        _Step.loading => Center(child: CircularProgressIndicator(color: VC.green)),
        _Step.plans => _plans(),
        _Step.pay => _pay(),
        _Step.pending => _pending(),
        _Step.approved => _result(true),
        _Step.rejected => _result(false),
      };

  Widget _plans() => ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
        if (_err != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_err!, style: TextStyle(color: VC.red))),
        if (_last?['status'] == 'rejected')
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFF8E3E1), borderRadius: BorderRadius.circular(14)),
            child: Text(tr('lastRejected', {'reason': (_last!['reason'] ?? '').toString()}), style: TextStyle(color: VC.red)),
          ),
        SectionLabel(tr('choosePlan')),
        for (var i = 0; i < _offers.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: VC.card,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() {
                  _offer = i;
                  _step = _Step.pay;
                }),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(children: [
                    IconBubble(Icons.workspace_premium_rounded, size: 48, bg: VC.greenSoft, fg: VC.green),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text(_offers[i]['name'].toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                                color: (_offers[i]['tier'] ?? 'pro') == 'premium' ? const Color(0xFF5E5CE6) : VC.green,
                                borderRadius: BorderRadius.circular(8)),
                            child: Text((_offers[i]['tier'] ?? 'pro') == 'premium' ? 'PREMIUM' : 'PRO',
                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                          ),
                        ]),
                        Text(tr('nDays', {'n': '${_offers[i]['days']}'}), style: TextStyle(color: VC.sub)),
                      ]),
                    ),
                    Text((_offers[i]['price'] ?? '').toString(), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: VC.green)),
                    Icon(Icons.chevron_right_rounded, color: VC.chevron),
                  ]),
                ),
              ),
            ),
          ),
      ]);

  Widget _copyRow(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 12, color: VC.sub)),
            Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
        ),
        IconButton(
          tooltip: 'Copy',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.copy_rounded, size: 18, color: VC.green),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            _toast(context, tr('copied'));
          },
        ),
      ]),
    );
  }

  Widget _walletCard() {
    final price = _amountOf(_offer);
    final enough = _bal + 0.0001 >= price;
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.account_balance_wallet_rounded, color: VC.green),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('walletHave', {'a': walletMoney(_bal, _cur)}), style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 12),
        if (enough)
          GreenButton(tr('payFromWallet', {'a': walletMoney(price, _cur)}), busy: _paying, onPressed: _payWallet)
        else
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: VC.green),
            onPressed: () => _topUpFirst(price - _bal),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('walletNeedMore', {'a': walletMoney(price - _bal, _cur)})),
          ),
      ]),
    );
  }

  Widget _pay() {
    final o = _offers[_offer];
    return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
      VCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o['name'].toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              Text(tr('nDays', {'n': '${o['days']}'}), style: TextStyle(color: VC.sub)),
            ]),
          ),
          TextButton(onPressed: () => setState(() => _step = _Step.plans), child: Text(tr('choosePlan'))),
        ]),
      ),
      if (_amountOf(_offer) > 0) ...[
        const SizedBox(height: 12),
        _walletCard(),
        SectionLabel(tr('orPaySlip')),
      ],
      if (_methods.length > 1) ...[
        SectionLabel(tr('payMethod')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < _methods.length; i++)
            ChoiceChip(
              avatar: Icon(_kindIcon((_methods[i]['kind'] ?? '').toString()), size: 18, color: _method == i ? Colors.white : VC.green),
              label: Text(_methods[i]['name'].toString(), style: TextStyle(fontWeight: FontWeight.w700, color: _method == i ? Colors.white : null)),
              selected: _method == i,
              selectedColor: VC.green,
              showCheckmark: false,
              onSelected: (_) => setState(() => _method = i),
            ),
        ]),
      ],
      SectionLabel(tr('payTo')),
      VCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Column(children: [
          _copyRow(tr('amount'), (o['price'] ?? '').toString()),
          if (_m != null) ...[
            for (final f in ((_m!['fields'] as List?) ?? []).whereType<Map>())
              _copyRow((f['label'] ?? '').toString().isEmpty ? _m!['name'].toString() : f['label'].toString(), (f['value'] ?? '').toString()),
            if ((_m!['note'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 10, 6),
                child: Text(_m!['note'].toString(), style: TextStyle(fontSize: 13, color: VC.sub)),
              ),
          ] else ...[
            _copyRow(tr('accHolder'), (_bank['holder'] ?? '').toString()),
            _copyRow(tr('accNumber'), (_bank['account'] ?? '').toString()),
            _copyRow(tr('bankName'), (_bank['bank'] ?? '').toString()),
            _copyRow(tr('branch'), (_bank['branch'] ?? '').toString()),
            if ((_bank['note'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 10, 6),
                child: Text(_bank['note'].toString(), style: TextStyle(fontSize: 13, color: VC.sub)),
              ),
          ],
        ]),
      ),
      SectionLabel(tr('refNo')),
      TextField(
        controller: _ref,
        textCapitalization: TextCapitalization.characters,
        keyboardType: TextInputType.visiblePassword, // plain English keyboard (no Sinhala / Tamil letters)
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9 \-_./]'))],
        decoration: InputDecoration(
          hintText: tr('refHint'),
          filled: true,
          fillColor: VC.card,
          prefixIcon: const Icon(Icons.tag_rounded),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
        ),
      ),
      if (_needSlip) SectionLabel(tr('slip')),
      if (_needSlip) Material(
        color: VC.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _pickSlip,
          child: Container(
            height: _slip == null ? 120 : 260,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: VC.line)),
            child: _slip == null
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add_photo_alternate_rounded, size: 34, color: VC.green),
                    const SizedBox(height: 6),
                    Text(tr('addSlip'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ])
                : Stack(children: [
                    Positioned.fill(
                      child: ClipRRect(borderRadius: BorderRadius.circular(15), child: Image.memory(_slip!, fit: BoxFit.cover)),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                        child: Text(tr('changeSlip'), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                    ),
                  ]),
          ),
        ),
      ),
      const SizedBox(height: 20),
      GreenButton(tr('next'), busy: _sending, onPressed: _submit),
    ]);
  }

  Widget _pending() => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const _PendingSpinner(),
          const SizedBox(height: 28),
          Text(tr('checking'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(tr('checkingSub'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
          if (_last != null) ...[
            const SizedBox(height: 18),
            VCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(children: [
                Expanded(child: Text('${_last!['offer']} · ${tr('nDays', {'n': '${_last!['days']}'})}', style: const TextStyle(fontWeight: FontWeight.w700))),
                Text('${tr('refNo')}: ${_last!['ref']}', style: TextStyle(fontSize: 12.5, color: VC.sub)),
              ]),
            ),
          ],
        ]),
      );

  Widget _result(bool ok) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconBubble(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 96,
              bg: ok ? VC.greenSoft : const Color(0xFFF8E3E1), fg: ok ? VC.green : VC.red),
          const SizedBox(height: 22),
          Text(ok && _last?['wallet'] == true ? tr('proOnNow') : tr(ok ? 'approved' : 'rejected'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
            ok ? (_last?['wallet'] == true ? tr('proOnNowSub', {'n': '${_last?['days'] ?? ''}'}) : tr('approvedSub', {'days': '${_last?['days'] ?? ''}'})) : (_last?['reason'] ?? '').toString(),
            textAlign: TextAlign.center,
            style: TextStyle(color: VC.sub),
          ),
          const SizedBox(height: 28),
          if (ok)
            GreenButton(tr('done'), onPressed: () => Navigator.of(context).pop(true)) // true = Pro was turned on: the caller carries on
          else
            GreenButton(tr('submitAgain'), onPressed: () => setState(() => _step = _Step.plans)),
        ]),
      );
}

/// Turning rings while a payment waits for the admin.
class _PendingSpinner extends StatefulWidget {
  const _PendingSpinner();
  @override
  State<_PendingSpinner> createState() => _PendingSpinnerState();
}

class _PendingSpinnerState extends State<_PendingSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 120,
        height: 120,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Stack(alignment: Alignment.center, children: [
            // pulsing soft circle
            Transform.scale(
              scale: 0.85 + 0.15 * (1 - (2 * _c.value - 1).abs()),
              child: Container(width: 120, height: 120, decoration: BoxDecoration(color: VC.greenSoft, shape: BoxShape.circle)),
            ),
            // turning ring
            Transform.rotate(
              angle: _c.value * 6.283,
              child: SizedBox(width: 88, height: 88, child: CircularProgressIndicator(strokeWidth: 5, value: 0.7, color: VC.green)),
            ),
            Icon(Icons.hourglass_top_rounded, color: VC.green, size: 34),
          ]),
        ),
      );
}
