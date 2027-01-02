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

/// "Today", "Yesterday" or "21 Dec 2026".
String walletDay(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms), n = DateTime.now();
  final back = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inHours;
  return back < 12 ? tx('Today') : back < 36 ? tx('Yesterday') : '${d.day} ${_months[d.month - 1]} ${d.year}';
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
      ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card)),
          child: Stack(children: [
            // two soft rings, like on a bank card
            for (final (r, x, y) in const [(150.0, -46.0, -58.0), (96.0, 54.0, -40.0)])
              Positioned(right: x, top: y, child: Container(width: r, height: r, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x1F221C14), width: 18)))),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('walletBalance'), style: const TextStyle(color: VC.onCardSub, fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(walletMoney(_bal, _cur), style: const TextStyle(color: VC.onCard, fontSize: 46, height: 1.1, letterSpacing: -1.6, fontWeight: FontWeight.w800))),
                const SizedBox(height: 26),
                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: VC.onCard, disabledBackgroundColor: VC.onCardSub, foregroundColor: const Color(0xFFF5EADA), disabledForegroundColor: const Color(0xFFF5EADA), shape: const StadiumBorder()),
                    onPressed: pending ? null : () => _topUp(),
                    icon: const Icon(Icons.add_rounded),
                    label: FittedBox(child: Text(tx('Add money'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
      if (!pending)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            for (final (i, a) in const [500, 1000, 2000].indexed) ...[
              if (i > 0) const SizedBox(width: 9),
              Expanded(
                child: Material(
                  color: VC.card,
                  shape: StadiumBorder(side: BorderSide(color: VC.line)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('add-$a'),
                    onTap: () => _topUp(a.toDouble()),
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6), child: FittedBox(fit: BoxFit.scaleDown, child: Text('+ ${walletMoney(a, _cur)}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: VC.text)))),
                  ),
                ),
              ),
            ],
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
        for (final day in _byDay(hist)) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 8, 6, 8), child: Text(walletDay(((day.first['at'] as num?) ?? 0).toInt()), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: VC.sub))),
          VCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < day.length; i++) ...[
                if (i > 0) Divider(height: 1, indent: 64, color: VC.rowLine),
                _histRow(day[i]),
              ],
            ]),
          ),
        ],
    ]);
  }

  /// The history, one list for each day.
  List<List<Map<String, dynamic>>> _byDay(List<Map<String, dynamic>> l) {
    final out = <List<Map<String, dynamic>>>[];
    String? last;
    for (final h in l) {
      final d = walletDay(((h['at'] as num?) ?? 0).toInt());
      if (d != last) out.add([]);
      last = d;
      out.last.add(h);
    }
    return out;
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
      walletWhen(((h['at'] as num?) ?? 0).toInt()).split(', ').last,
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
  double get _bal => ((_w?['balance'] as num?) ?? 0).toDouble();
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
          appBar: AppBar(title: Text(tx('Add money'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: _w == null
              ? Center(child: _err != null ? Text(_err!, style: TextStyle(color: VC.red)) : CircularProgressIndicator(color: VC.green))
              : Column(children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
                      const SizedBox(height: 8),
                      Center(
                        child: IntrinsicWidth(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 90),
                            child: TextField(
                        controller: _amount,
                        textAlign: TextAlign.left,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(fontSize: 54, height: 1.1, letterSpacing: -2, fontWeight: FontWeight.w800, color: VC.text),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: '0',
                          hintStyle: TextStyle(color: VC.chevron),
                          prefixText: '$_cur ',
                          prefixStyle: TextStyle(fontSize: 22, letterSpacing: 0, color: VC.sub, fontWeight: FontWeight.w700),
                        ),
                      ),
                          ),
                        ),
                      ),
                      Text('${tx('Wallet after this')}: ${walletMoney(_bal + (double.tryParse(_amount.text) ?? 0), _cur)}', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: VC.sub)),
                      const SizedBox(height: 18),
                      Row(children: [
                        for (final (i, a) in const [500, 1000, 2000, 5000].indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: Material(
                              color: _amount.text == '$a' ? VC.green : VC.card,
                              shape: StadiumBorder(side: BorderSide(color: _amount.text == '$a' ? VC.green : VC.line)),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => setState(() => _amount.text = '$a'),
                                child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(walletMoney(a, '').trim(), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _amount.text == '$a' ? VC.on : VC.text))),
                              ),
                            ),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 24),
                      SectionLabel(tr('payMethod')),
                      if (_methods.isNotEmpty) ...[
                        PayTiles(ways: [for (var i = 0; i < _methods.length; i++) (i, payIcon('${_methods[i]['kind'] ?? ''}'), '${_methods[i]['name']}')], at: _method, onTap: (i) => setState(() => _method = i)),
                        const SizedBox(height: 14),
                        PayForm(method: _methods[_method], ref: _ref, slip: _slip, onSlip: _pickSlip),
                      ],
                      if (_methods.isEmpty) Text(tr('notAvailableNow'), style: TextStyle(color: VC.sub)),
                    ]),
                  ),
                  if (_methods.isNotEmpty)
                    SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 12), child: GreenButton(tx('I have paid'), busy: _sending, onPressed: _submit))),
                ]),
        ),
      );
}
