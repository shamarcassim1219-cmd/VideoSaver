import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'buy_screen.dart';
import 'freefire_screen.dart' show usdtMoney;
import 'transfer_screen.dart';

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
  Future<void> refresh() async {
    try {
      final w = await BotApi.I.wallet();
      value = walletMoney((w['balance'] as num?) ?? 0, (w['currency'] ?? 'Rs.').toString());
    } catch (_) {}
  }
}

/// Settings > Wallet: the balance, Top up, turning Pro on again from the wallet, and the whole history (newest first, date and time).
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});
  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  Map<String, dynamic>? _w;
  String? _err;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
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
    try {
      final w = await BotApi.I.wallet();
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

  Future<void> _turnOn() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuyScreen()));
    if (ok == true) await BotApi.I.refreshDevicePro();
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
      FlowHero.of(VC.green,
        icon: Icons.account_balance_wallet_rounded,
        title: walletMoney(_bal, _cur),
        sub: tr('walletBalance'),
        child: Row(children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: VC.greenDark, padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: pending ? null : () => _topUp(),
                  icon: const Icon(Icons.add_rounded),
                  label: FittedBox(child: Text(tr('walletTopUp'), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 46,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70), padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TransferScreen()));
                    _load();
                  },
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: FittedBox(child: Text(tx('Transfer'), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              ),
            ),
          ]),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: VC.card,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _turnOn,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const IconBubble(Icons.workspace_premium_rounded, size: 42, bg: Color(0x22E08A00), fg: Color(0xFFE08A00)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tx('Buy package'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(tx('WhatsApp, Telegram, Discord and tools'), style: TextStyle(fontSize: 12.5, color: VC.sub)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: VC.chevron),
              ]),
            ),
          ),
        ),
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
      'ffmove' => (Icons.swap_horiz_rounded, const Color(0xFFFF6B1A)),
      'ffbuy' => (Icons.local_fire_department_rounded, const Color(0xFFD93A0B)), // Freefire box: its own icon/color, not the Pro-plan crown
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

/// Top up: amount, pay to the Local Team's account, reference + slip. The money lands in the wallet after it is checked.
/// Pops true when the top-up was sent.
class TopUpScreen extends StatefulWidget {
  final double? amount;
  /// LKR for 1 USDT. When set, the money goes straight to the Mini Wallet (Freefire) and never to the main one.
  final double miniRate;
  const TopUpScreen({super.key, this.amount, this.miniRate = 0});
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
        _method = 0;
      });
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  bool get _mini => widget.miniRate > 0;
  static const _fire = Color(0xFFE8590C);
  double get _usdt => ((double.tryParse(_amount.text.trim()) ?? 0) / widget.miniRate * 10000).floorToDouble() / 10000;
  String get _cur => (_w?['currency'] ?? 'Rs.').toString();
  double get _min => ((_w?['minTopup'] as num?) ?? 100).toDouble();
  double get _max => ((_w?['maxTopup'] as num?) ?? 100000).toDouble();
  Map<String, dynamic>? get _m => _methods.isEmpty ? null : _methods[_method];
  bool get _needSlip => _m == null || _m!['needSlip'] != false;

  Future<void> _pickSlip() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 2400, imageQuality: 75);
    if (x == null) return;
    final b = await x.readAsBytes();
    if (mounted) setState(() => _slip = b);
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
      await BotApi.I.walletTopup(amt, ref, _slip == null ? '' : base64Encode(_slip!), method: _methods.isEmpty ? '' : _methods[_method]['id'].toString(), mini: _mini);
      if (mounted) Navigator.of(context).pop(true);
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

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
          tooltip: tx('Copy'),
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

  IconData _kindIcon(String k) => switch (k) {
        'bank' => Icons.account_balance_rounded,
        'cash' => Icons.payments_rounded,
        'crypto' => Icons.currency_bitcoin_rounded,
        'wallet' => Icons.account_balance_wallet_rounded,
        _ => Icons.credit_card_rounded,
      };

  InputDecoration _dec(String hint, IconData icon) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: VC.card,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
      );

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(_mini ? tx('Mini Wallet top-up') : tr('walletTopUpTitle'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: _w == null
              ? Center(child: _err != null ? Text(_err!, style: TextStyle(color: VC.red)) : CircularProgressIndicator(color: VC.green))
              : ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
                  if (_mini)
                    FlowHero.of(_fire,
                        icon: Icons.local_fire_department_rounded, title: tx('Mini Wallet top-up'), sub: tx('This money goes to your Mini Wallet only, not to the main wallet.'))
                  else
                    FlowHero.of(VC.green, icon: Icons.add_card_rounded, title: tr('walletTopUpTitle'), sub: tx('Pay, send the slip, and the money comes to your wallet.')),
                  const SizedBox(height: 16),
                  SectionLabel(tr('walletAmount')),
                  TextField(
                    controller: _amount,
                    onChanged: _mini ? (_) => setState(() {}) : null,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    decoration: _dec('$_cur ${_min.toInt()}+', Icons.payments_rounded),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final a in const [500, 1000, 2000, 5000])
                      ActionChip(label: Text('$a', style: const TextStyle(fontWeight: FontWeight.w700)), onPressed: () => setState(() => _amount.text = '$a')),
                  ]),
                  if (_mini) ...[
                    const SizedBox(height: 12),
                    VCard(
                      child: Column(children: [
                        Row(children: [
                          Expanded(child: Text(tx('You receive'), style: TextStyle(color: VC.sub))),
                          Text(usdtMoney(_usdt), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        ]),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(child: Text(tx('Rate'), style: TextStyle(color: VC.sub))),
                          Text('1 USDT = ${walletMoney(widget.miniRate, _cur)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                      ]),
                    ),
                  ],
                  if (_methods.length > 1) ...[
                    const SizedBox(height: 14),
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
                  const SizedBox(height: 14),
                  SectionLabel(tr('payTo')),
                  VCard(
                    padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
                    child: Column(children: [
                      if (_m != null) ...[
                        for (final f in ((_m!['fields'] as List?) ?? []).whereType<Map>())
                          _copyRow((f['label'] ?? '').toString().isEmpty ? _m!['name'].toString() : f['label'].toString(), (f['value'] ?? '').toString()),
                        if ((_m!['note'] ?? '').toString().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(0, 6, 10, 6),
                            child: Text(_m!['note'].toString(), style: TextStyle(fontSize: 13, color: VC.sub)),
                          ),
                      ] else
                        Padding(padding: const EdgeInsets.all(8), child: Text(tr('notAvailableNow'), style: TextStyle(color: VC.sub))),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  SectionLabel(tr('refNo')),
                  TextField(
                    controller: _ref,
                    textCapitalization: TextCapitalization.characters,
                    keyboardType: TextInputType.visiblePassword,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9 \-_./]'))],
                    decoration: _dec(tr('refHint'), Icons.tag_rounded),
                  ),
                  if (_needSlip) ...[
                    const SizedBox(height: 14),
                    SectionLabel(tr('slip')),
                    Material(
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
                              : ClipRRect(borderRadius: BorderRadius.circular(15), child: Image.memory(_slip!, fit: BoxFit.cover, width: double.infinity, height: 260)),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  GreenButton(tr('walletSend'), busy: _sending, onPressed: _submit),
                ]),
        ),
      );
}
