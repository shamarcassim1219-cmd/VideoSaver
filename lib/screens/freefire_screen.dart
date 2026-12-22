import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/christmas.dart';
import '../core/flow.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'transfer_screen.dart';
import 'wallet_screen.dart';
import '../core/lang.dart';

const _fireA = Color(0xFFFF8A1F);
const _fireB = Color(0xFFD93A0B);

/// The same four steps on every Freefire page: choose, ID, pay, delivered.
Widget _steps(int at) => FlowSteps([tx('Service'), tx('Player ID'), tx('Pay'), tx('Delivered')], at, color: _fireB);

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

IconData _svcIcon(String k) => k == 'guild' ? Icons.shield_rounded : k == 'like' ? Icons.thumb_up_rounded : Icons.trending_up_rounded;

String _svcSub(String k) => k == 'guild'
    ? tx('Deploy bots to farm your guild\'s glory')
    : k == 'like'
        ? tx('Send likes to a player')
        : tx('Raise a player\'s level');

String _num(num v) => v.toInt().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Freefire box: Guild Glory, Like Bot and Level Up Bot. The user pays from the wallet and the order is delivered
/// automatically by the reseller API on the server. No Pro is needed.
class FreefireScreen extends StatefulWidget {
  const FreefireScreen({super.key});
  @override
  State<FreefireScreen> createState() => _FreefireScreenState();
}

class _FreefireScreenState extends State<FreefireScreen> {
  Map<String, dynamic>? _d;
  String? _err;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 12), (_) {
      if (_orders.any((o) => o['status'] == 'processing')) _load();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    WalletInfo.I.refresh();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await BotApi.I.ffInfo();
      if (!mounted) return;
      setState(() {
        _d = d;
        _err = null;
      });
    } on BotError catch (e) {
      if (mounted && _d == null) setState(() => _err = e.message);
    }
  }

  String get _cur => (_d?['currency'] ?? 'Rs.').toString();
  double get _bal => ((_d?['balance'] as num?) ?? 0).toDouble();
  double get _ffBal => ((_d?['ffBalance'] as num?) ?? 0).toDouble();
  double get _rate => ((_d?['rate'] as num?) ?? 0).toDouble();
  bool get _free => _d?['free'] == true;
  List<Map<String, dynamic>> get _services => ((_d?['services'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get _orders => ((_d?['orders'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();

  Future<void> _openService(Map<String, dynamic> s) async {
    if (s['available'] != true) {
      _toast(context, tx('{title} is coming soon.', {'title': '${s['title']}'}));
      return;
    }
    final pick = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _OrderSheet(service: s, currency: _cur, balance: _ffBal, free: _free),
    );
    if (pick == null || !mounted) return;
    final ordered = await Navigator.of(context).push<bool>(smoothRoute(_ProgressPage(service: s, pack: pick['pack'] as Map<String, dynamic>, uid: pick['uid'] as String, currency: _cur)));
    if (ordered == true) _load();
  }

  Future<void> _transfer() async {
    await Navigator.of(context).push(smoothRoute(const TransferScreen()));
    _load();
  }

  Future<void> _topUp() async {
    await Navigator.of(context).push(smoothRoute(const WalletScreen()));
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Freefire', style: TextStyle(fontWeight: FontWeight.w700))),
        body: Stack(children: [
          _d == null
              ? (_err != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_err!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                          const SizedBox(height: 12),
                          OutlinedButton(onPressed: _load, child: Text(tx('Try again'))),
                        ]),
                      ),
                    )
                  : Center(child: CircularProgressIndicator(color: VC.green)))
              : RefreshIndicator(onRefresh: _load, child: _body()),
          if (isChristmasTime) const Positioned.fill(child: SnowFall()),
        ]),
      );

  Widget _body() {
    return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), physics: const AlwaysScrollableScrollPhysics(), children: [
      // the Mini Wallet (USDT)
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_fireA, _fireB], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: _fireB.withAlpha(70), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_free ? tx('Free access') : tx('Mini Wallet'), style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 2),
          Text(_free ? tx('No charge') : usdtMoney(_ffBal), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
          if (!_free) ...[
            Text('${tx('Main wallet')}: ${walletMoney(_bal, _cur)}${_rate > 0 ? '  ·  1 USDT = ${walletMoney(_rate, _cur)}' : ''}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _fireB),
                  onPressed: _transfer,
                  child: Text(tx('Transfer'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white)),
                  onPressed: _topUp,
                  child: Text(tx('Top up'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ],
          const SizedBox(height: 6),
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: BotApi.I.device));
              _toast(context, tx('Copied'));
            },
            child: Text('${tx('Phone ID')}: ${BotApi.I.device}  ⧉', style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
        ]),
      ),
      const SizedBox(height: 18),
      _steps(0),
      const SizedBox(height: 18),
      Text(tx('Services'), style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(tx('Tap the clock icon on a box to see its history.'), style: TextStyle(color: VC.sub, fontSize: 11.5)),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.82,
        children: [for (var i = 0; i < _services.length; i++) _serviceBox(_services[i], i)],
      ),
    ]);
  }

  Widget _serviceBox(Map<String, dynamic> s, int i) {
    final on = s['available'] == true;
    final k = s['key'].toString();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + i * 120),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openService(s),
        child: Opacity(
          opacity: on ? 1 : 0.55,
          child: VCard(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
            child: Stack(children: [
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [_fireA, _fireB], begin: Alignment.topLeft, end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(_svcIcon(k), color: Colors.white, size: 27),
                ),
                const SizedBox(height: 8),
                Text(s['title'].toString(), textAlign: TextAlign.center, maxLines: 2, style: TextStyle(color: VC.text, fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(on ? tx('Buy now') : tx('Coming soon'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 10.5)),
              ]),
              Positioned(
                top: 0,
                right: 0,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _openHistory(s),
                  child: Padding(padding: const EdgeInsets.all(2), child: Icon(Icons.history_rounded, size: 17, color: VC.chevron)),
                ),
              ),
              if (!on)
                Positioned(top: 0, left: 0, child: Icon(Icons.lock_clock_rounded, size: 15, color: VC.chevron)),
            ]),
          ),
        ),
      ),
    );
  }

  void _openHistory(Map<String, dynamic> s) {
    final k = s['key'].toString();
    Navigator.of(context).push(smoothRoute(_ServiceHistoryScreen(
      title: s['title'].toString(),
      orders: _orders.where((o) => o['service'] == k).toList(),
      cur: _cur,
    )));
  }
}

/// A single service's own order history (reached from the history icon on its card).
class _ServiceHistoryScreen extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> orders;
  final String cur;
  const _ServiceHistoryScreen({required this.title, required this.orders, required this.cur});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('$title history', style: const TextStyle(fontWeight: FontWeight.w700))),
        body: orders.isEmpty
            ? Center(child: Text(tx('No orders yet.'), style: TextStyle(color: VC.sub)))
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                children: [for (final o in orders) _orderRow(context, o, cur: cur)],
              ),
      );
}

String _stepLabel(Map<String, dynamic> o) {
  final st = o['status'].toString();
  if (st == 'done') return tx('Delivered');
  if (st == 'failed') return o['refunded'] == true ? tx('Refunded') : tx('Failed');
  return o['sent'] == true ? tx('Processing (sent to reseller)') : tx('Sending your order');
}

Future<void> _showDetail(BuildContext context, Map<String, dynamic> o, {required String cur}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(o['title'].toString()),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _kv(tx('Order'), o['id'].toString()),
        _kv(tx('Status'), _stepLabel(o)),
        _kv('${o['unit']}', _num(o['qty'] as num).toString()),
        if (o['groupsLaunched'] != null) _kv(tx('Groups started'), _num(o['groupsLaunched'] as num).toString()),
        _kv('ID', o['uid'].toString()),
        _kv(tx('Ordered'), walletWhen((o['created'] as num).toInt())),
        if ((o['finished'] as num?) != null && (o['finished'] as num) > 0) _kv(o['status'] == 'done' ? tx('Delivered') : tx('Ended'), walletWhen((o['finished'] as num).toInt())),
        if (!o['free'] && (o['price'] as num?) != null && (o['price'] as num) > 0) _kv(tx('Paid'), ((o['usdt'] as num?) ?? 0) > 0 ? usdtMoney(o['usdt'] as num) : walletMoney((o['price'] as num).toDouble(), cur)),
        if ((o['message'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(o['message'].toString(), style: TextStyle(color: VC.red, fontSize: 12.5))),
      ]),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Close')))],
    ),
  );
}

Widget _kv(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        SizedBox(width: 78, child: Text(k, style: TextStyle(color: VC.sub, fontSize: 12.5))),
        Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]),
    );

Widget _orderRow(BuildContext context, Map<String, dynamic> o, {required String cur}) {
  final st = o['status'].toString();
  final color = st == 'done' ? VC.green : st == 'failed' ? VC.red : _fireA;
  final label = st == 'done' ? tx('Delivered') : st == 'failed' ? tx('Declined') : tx('Processing');
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: VCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        IconBubble(_svcIcon(o['service'].toString()), size: 40, bg: color.withAlpha(30), fg: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${o['title']} · ${_num(o['qty'] as num)} ${o['unit']}', style: TextStyle(color: VC.text, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${o['uid']} · ${walletWhen((o['created'] as num).toInt())}', style: TextStyle(color: VC.sub, fontSize: 12)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(20)),
            child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 2),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _showDetail(context, o, cur: cur),
            child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.info_outline_rounded, size: 18, color: VC.chevron)),
          ),
        ]),
      ]),
    ),
  );
}

/// Bottom sheet: ID box, package chips, total and the Buy button.
class _OrderSheet extends StatefulWidget {
  final Map<String, dynamic> service;
  final String currency;
  final double balance;
  final bool free;
  const _OrderSheet({required this.service, required this.currency, required this.balance, required this.free});
  @override
  State<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends State<_OrderSheet> {
  final _uid = TextEditingController();
  String? _pack;
  String? _err;

  List<Map<String, dynamic>> get _packs => ((widget.service['packs'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  Map<String, dynamic>? get _sel {
    for (final p in _packs) {
      if (p['id'] == _pack) return p;
    }
    return null;
  }

  // Like / Level Up: the player behind the UID is shown before the order is sent.
  Map<String, dynamic>? _player;
  String _seen = ''; // the UID that _player / _playerMsg belong to
  String? _playerMsg;
  bool _looking = false;
  bool _unavailable = false; // the lookup itself failed (not "no such player")
  Timer? _debounce;
  Future<void>? _pending;

  bool get _lookupOn => widget.service['key'] != 'guild';

  void _onUid({bool now = false}) {
    _debounce?.cancel();
    final uid = _uid.text;
    setState(() {
      _err = null;
      if (uid != _seen) {
        _seen = '';
        _player = null;
        _playerMsg = null;
        _looking = false;
      }
    });
    if (!_lookupOn || uid.length < 8 || uid == _seen) return;
    _debounce = Timer(Duration(milliseconds: now ? 0 : 700), () => _pending = _lookup(uid));
  }

  Future<void> _lookup(String uid) async {
    setState(() {
      _seen = uid;
      _looking = true;
      _player = null;
      _playerMsg = null;
      _unavailable = false;
    });
    try {
      final r = await BotApi.I.ffPlayer(uid, '');
      if (!mounted || _seen != uid) return;
      setState(() {
        _player = (r['player'] as Map).cast<String, dynamic>();
        _looking = false;
      });
    } on BotError catch (e) {
      if (!mounted || _seen != uid) return;
      setState(() {
        _unavailable = e.code != 'not_found' && e.code != 'bad_uid';
        _playerMsg = e.message;
        _looking = false;
      });
    }
  }

  /// A green "Verified" card that drops from the top for 2 seconds.
  Future<void> _showVerified(String name) async {
    final entry = OverlayEntry(
      builder: (c) => Positioned(
        top: MediaQuery.of(c).padding.top + 10,
        left: 16,
        right: 16,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.translate(offset: Offset(0, -160 * (1 - v)), child: child),
          child: Material(
            color: const Color(0xFF16A34A),
            elevation: 10,
            borderRadius: BorderRadius.circular(18),
            child: ListTile(
              leading: const Icon(Icons.verified_rounded, color: Colors.white, size: 32),
              title: Text(tx('Verified'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              subtitle: Text(name, style: const TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(seconds: 2));
    entry.remove();
  }

  Widget _playerBox() {
    if (_looking) return const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator(color: _fireB));
    final p = _player;
    if (p == null) {
      if (_playerMsg == null) return const SizedBox.shrink();
      return Padding(padding: const EdgeInsets.only(top: 10), child: Text(_playerMsg!, style: TextStyle(color: VC.red, fontSize: 13)));
    }
    Widget row(String label, Object? value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(color: VC.sub, fontSize: 12.5))),
            Text('${value ?? '-'}', style: TextStyle(color: VC.text, fontSize: 13, fontWeight: FontWeight.w700)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: VCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${p['name']}', style: TextStyle(color: VC.text, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          row('ID', p['uid']),
          row(tx('Region'), p['region']),
          row(tx('Level'), p['level']),
          row(tx('Likes'), p['likes']),
          if ('${p['guild'] ?? ''}'.isNotEmpty) row(tx('Guild'), p['guild']),
        ]),
      ),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _uid.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData('text/plain'))?.text ?? '';
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty || !mounted) return;
    _uid.text = digits;
    _onUid(now: true);
  }

  bool _checking = false;

  Future<void> _buy() async {
    final uid = _uid.text.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^\d{5,16}$').hasMatch(uid)) {
      setState(() => _err = tx('Enter a correct {ask} (numbers only).', {'ask': '${widget.service['ask']}'}));
      return;
    }
    final p = _sel;
    if (p == null) {
      setState(() => _err = tx('Choose a package.'));
      return;
    }
    if (_lookupOn) {
      setState(() {
        _checking = true;
        _err = null;
      });
      _debounce?.cancel();
      if (_seen != uid || _unavailable) _pending = _lookup(uid);
      await _pending;
      if (!mounted) return;
      if (_uid.text != uid) {
        setState(() => _checking = false);
        return;
      }
      if (_player != null) {
        await _showVerified('${_player!['name']}');
        if (mounted) Navigator.of(context).pop({'pack': p, 'uid': uid});
        return;
      }
      setState(() => _checking = false);
      // no such player: stop here. Lookup down: fall back to the usual confirm box below.
      if (!_unavailable) return;
    }
    // Always confirm the ID before paying. If the service has a profile-check API set up, look the UID up first
    // and show the account back; otherwise just ask the user to double check the ID they typed.
    final canCheck = widget.service['canCheck'] == true;
    Map<String, dynamic>? r;
    if (canCheck) {
      setState(() {
        _checking = true;
        _err = null;
      });
      try {
        r = await BotApi.I.ffCheck(widget.service['key'].toString(), uid);
      } catch (_) {}
      if (!mounted) return;
      setState(() => _checking = false);
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _VerifySheet(
        uid: uid,
        ask: widget.service['ask'].toString(),
        etaDays: (r?['etaDays'] as num?)?.toInt() ?? (widget.service['etaDays'] as num?)?.toInt() ?? 0,
        checked: canCheck,
        found: r?['found'] == true,
        name: (r?['name'] ?? '').toString(),
        level: (r?['level'] ?? '').toString(),
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop({'pack': p, 'uid': uid});
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.service['key'].toString();
    final p = _sel;
    final price = p == null ? 0.0 : ((p['usdt'] as num?) ?? 0).toDouble();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(color: VC.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(26))),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(4)))),
            const SizedBox(height: 16),
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(gradient: const LinearGradient(colors: [_fireA, _fireB]), borderRadius: BorderRadius.circular(14)),
                child: Icon(_svcIcon(k), color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Text(widget.service['title'].toString(), style: TextStyle(color: VC.text, fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 18),
            _steps(_uid.text.length >= 6 && p != null ? 2 : 1),
            const SizedBox(height: 18),
            Text(widget.service['ask'].toString(), style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            TextField(
              controller: _uid,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16)],
              onChanged: (_) => _onUid(),
              decoration: InputDecoration(
                hintText: 'e.g. 1234567890',
                filled: true,
                fillColor: VC.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
                suffixIcon: IconButton(icon: const Icon(Icons.content_paste_rounded), onPressed: _paste, tooltip: tx('Paste')),
              ),
            ),
            if (_lookupOn) _playerBox(),
            const SizedBox(height: 16),
            Text(tx('Package'), style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final pk in _packs)
                ChoiceChip(
                  selected: _pack == pk['id'],
                  showCheckmark: false,
                  selectedColor: _fireA.withAlpha(45),
                  side: BorderSide(color: _pack == pk['id'] ? _fireB : VC.line),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_num(pk['qty'] as num), style: TextStyle(color: VC.text, fontWeight: FontWeight.w800, fontSize: 16)),
                      Text(widget.free ? tx('Free') : usdtMoney((pk['usdt'] as num?) ?? 0), style: TextStyle(color: VC.sub, fontSize: 11.5)),
                    ]),
                  ),
                  onSelected: (_) => setState(() {
                    _pack = pk['id'].toString();
                    _err = null;
                  }),
                ),
            ]),
            if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13))),
            const SizedBox(height: 18),
            if (!widget.free && p != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Text(tx('Total'), style: TextStyle(color: VC.sub)),
                  const Spacer(),
                  Text(usdtMoney(price), style: TextStyle(color: VC.text, fontWeight: FontWeight.w800, fontSize: 17)),
                ]),
              ),
            GreenButton(_checking ? tx('Checking…') : (widget.free ? tx('Get it now') : tx('Buy now')), onPressed: _checking ? null : _buy),
            const SizedBox(height: 8),
            Center(child: Text(widget.free ? tx('Delivered automatically') : tx('Paid from your Mini Wallet. Delivered automatically. Refunded if it fails.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 12))),
            if ((widget.service['etaDays'] as num?) != null && (widget.service['etaDays'] as num) > 0)
              Center(child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(tx('Usually within {n} day(s)', {'n': '${(widget.service['etaDays'] as num).toInt()}'}), style: TextStyle(color: VC.sub, fontSize: 12)))),
          ]),
        ),
      ),
    );
  }
}

/// Shown before paying, only for a service whose reseller profile-check API is set up: confirms the account found
/// (or warns none was found) and shows the estimated delivery time, so the user can back out before money moves.
class _VerifySheet extends StatelessWidget {
  final String uid, ask, name, level;
  final int etaDays;
  final bool found, checked;
  const _VerifySheet({required this.uid, required this.ask, required this.etaDays, required this.checked, required this.found, required this.name, required this.level});

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(!checked ? tx('Confirm the {ask}', {'ask': '$ask'}) : (found ? tx('Confirm this account') : tx('Account not found'))),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$ask: $uid', style: const TextStyle(fontWeight: FontWeight.w700)),
          if (checked && found && name.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Name: $name')),
          if (checked && found && level.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Level: $level')),
          if (checked && !found) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tx('We could not find an account for this {ask}. Double check it before buying.', {'ask': '$ask'}), style: TextStyle(color: VC.sub))),
          if (!checked) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tx('Make sure this {ask} is correct - once sent, it cannot be undone.', {'ask': '$ask'}), style: TextStyle(color: VC.sub))),
          if (etaDays > 0) Padding(padding: const EdgeInsets.only(top: 10), child: Text(tx('Usually delivered within {n} day(s).', {'n': '$etaDays'}), style: TextStyle(color: VC.sub, fontSize: 12.5))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(checked && found ? tx('Confirm & buy') : (checked ? tx('Buy anyway') : tx('Confirm & buy')))),
        ],
      );
}

/// Sends the order, shows it being delivered, then the Congratulations animation.
class _ProgressPage extends StatefulWidget {
  final Map<String, dynamic> service;
  final Map<String, dynamic> pack;
  final String uid;
  final String currency;
  const _ProgressPage({required this.service, required this.pack, required this.uid, required this.currency});
  @override
  State<_ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<_ProgressPage> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  late final AnimationController _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  final _rnd = math.Random(11);
  late final List<_Piece> _pieces = List.generate(70, (_) => _Piece(_rnd));
  Timer? _poll;
  String _phase = 'sending'; // sending | processing | done | failed
  String _msg = '';
  bool _lowBalance = false;
  bool _ordered = false;
  String _orderId = '';
  DateTime _since = DateTime.now();
  DateTime? _resetAt;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pulse.dispose();
    _win.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    try {
      final r = await BotApi.I.ffOrder(widget.service['key'].toString(), widget.pack['id'].toString(), widget.uid);
      _ordered = true;
      _apply((r['order'] as Map).cast<String, dynamic>());
    } on BotError catch (e) {
      if (!mounted) return;
      final r = (e.data['resetAt'] as num?)?.toInt() ?? 0;
      setState(() {
        _phase = 'failed';
        _msg = e.message;
        _lowBalance = e.code == 'low_balance';
        _resetAt = r > 0 ? DateTime.fromMillisecondsSinceEpoch(r) : null;
      });
    }
  }

  void _apply(Map<String, dynamic> o) {
    if (!mounted) return;
    _orderId = o['id'].toString();
    final st = o['status'].toString();
    if (st == 'done') {
      _poll?.cancel();
      HapticFeedback.heavyImpact();
      setState(() => _phase = 'done');
      _win.forward(from: 0);
    } else if (st == 'failed') {
      _poll?.cancel();
      setState(() {
        _phase = 'failed';
        _msg = (o['message'] ?? tx('The order could not be completed.')).toString() + (o['refunded'] == true ? tx(' Your money is back in the wallet.') : '');
      });
    } else {
      setState(() => _phase = 'processing');
      _poll ??= Timer.periodic(const Duration(seconds: 3), (_) => _check());
    }
  }

  Future<void> _check() async {
    try {
      final r = await BotApi.I.ffStatus(_orderId);
      _apply((r['order'] as Map).cast<String, dynamic>());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final finished = _phase == 'done' || _phase == 'failed';
    return Scaffold(
        backgroundColor: VC.bg,
        body: SafeArea(
          child: Stack(children: [
            if (_phase == 'done')
              Positioned.fill(
                child: IgnorePointer(child: AnimatedBuilder(animation: _win, builder: (_, __) => CustomPaint(painter: _ConfettiPainter(_win.value, _pieces)))),
              ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: KeyedSubtree(key: ValueKey(_phase), child: _phase == 'done' ? _doneView() : _phase == 'failed' ? _failView() : _busyView()),
                ),
              ),
            ),
            if (_phase != 'failed') Positioned(top: 56, left: 20, right: 20, child: _steps(_phase == 'done' ? 4 : _phase == 'processing' ? 3 : 2)),
            Positioned(
              top: 4,
              left: 4,
              child: IconButton(icon: Icon(finished ? Icons.close_rounded : Icons.arrow_back_rounded, color: VC.text), onPressed: () => Navigator.of(context).pop(_ordered)),
            ),
          ]),
        ),
    );
  }

  Widget _busyView() {
    final long = DateTime.now().difference(_since).inSeconds > 40 && _phase == 'processing';
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) => Container(
          width: 110 + 14 * _pulse.value,
          height: 110 + 14 * _pulse.value,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [_fireA, _fireB], begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [BoxShadow(color: _fireB.withAlpha(90), blurRadius: 30 + 20 * _pulse.value)],
          ),
          child: const Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 58),
        ),
      ),
      const SizedBox(height: 30),
      Text(_phase == 'sending' ? tx('Placing your order…') : tx('Delivering…'), style: TextStyle(color: VC.text, fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text('${widget.service['title']} · ${_num(widget.pack['qty'] as num)} ${widget.service['unit']}\n${widget.service['ask']}: ${widget.uid}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub, height: 1.4)),
      const SizedBox(height: 26),
      SizedBox(width: 220, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(minHeight: 7, color: _fireA, backgroundColor: VC.line))),
      if (long) ...[
        const SizedBox(height: 22),
        Text(tx('This is taking a little longer. You can leave this page, we will notify you when it is done.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 13)),
      ],
    ]);
  }

  Widget _doneView() => Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _win,
          builder: (_, __) {
            final pop = Curves.elasticOut.transform((_win.value * 2.2).clamp(0.0, 1.0));
            final glow = (math.sin(_win.value * math.pi * 6) + 1) / 2;
            return Transform.scale(
              scale: pop,
              child: Container(
                width: 124,
                height: 124,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [Color(0xFF29C47F), Color(0xFF127A52)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  boxShadow: [BoxShadow(color: const Color(0xFF29C47F).withAlpha((70 + 70 * glow).toInt()), blurRadius: 34 + 14 * glow, spreadRadius: 2)],
                ),
                child: const Icon(Icons.check_rounded, color: Colors.white, size: 72),
              ),
            );
          },
        ),
        const SizedBox(height: 28),
        AnimatedBuilder(
          animation: _win,
          builder: (_, child) {
            final t = Curves.easeOutCubic.transform(((_win.value - 0.15) * 3).clamp(0.0, 1.0));
            return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 20 * (1 - t)), child: child));
          },
          child: Column(children: [
            ShaderMask(
              shaderCallback: (r) => const LinearGradient(colors: [_fireA, _fireB]).createShader(r),
              child: Text(tx('Congratulations!'), style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 10),
            Text(tx('{what} delivered', {'what': '${_num(widget.pack['qty'] as num)} ${widget.service['unit']}'}), style: TextStyle(color: VC.text, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('${widget.service['ask']}: ${widget.uid}', style: TextStyle(color: VC.sub)),
            const SizedBox(height: 30),
            SizedBox(width: 240, child: GreenButton(tx('Done'), onPressed: () => Navigator.of(context).pop(true))),
          ]),
        ),
      ]);

  Widget _failView() => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(shape: BoxShape.circle, color: VC.red.withAlpha(28)),
          child: Icon(_lowBalance ? Icons.account_balance_wallet_rounded : Icons.error_outline_rounded, color: VC.red, size: 50),
        ),
        const SizedBox(height: 22),
        Text(_lowBalance ? tx('Not enough balance') : tx('Order not completed'), style: TextStyle(color: VC.text, fontSize: 21, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(_msg, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, height: 1.4)),
        if (_resetAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tx('Opens again: {when}', {'when': walletWhen(_resetAt!.millisecondsSinceEpoch)}), style: TextStyle(color: VC.sub, fontSize: 12.5)),
          ),
        const SizedBox(height: 26),
        if (_lowBalance) SizedBox(width: 240, child: GreenButton(tx('Add money'), onPressed: () => Navigator.of(context).pop(_ordered))),
        if (_lowBalance) const SizedBox(height: 10),
        SizedBox(width: 240, child: OutlinedButton(onPressed: () => Navigator.of(context).pop(_ordered), child: Text(tx('Back')))),
      ]);
}

class _Piece {
  final double x, delay, speed, phase, size, spin;
  final Color color;
  _Piece(math.Random r)
      : x = r.nextDouble(),
        delay = r.nextDouble() * 0.45,
        speed = 0.8 + r.nextDouble() * 0.5,
        phase = r.nextDouble() * 6.28,
        size = 6 + r.nextDouble() * 8,
        spin = 2 + r.nextDouble() * 8,
        color = const [Color(0xFFFF8A1F), Color(0xFFD93A0B), Color(0xFF29C47F), Color(0xFFFFD23F), Color(0xFF4DA8FF), Color(0xFFFF5D8F)][r.nextInt(6)];
}

class _ConfettiPainter extends CustomPainter {
  final double t;
  final List<_Piece> pieces;
  _ConfettiPainter(this.t, this.pieces);

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in pieces) {
      final q = ((t - p.delay * 0.6) / (1 - p.delay * 0.6) * p.speed).clamp(0.0, 1.0);
      if (q <= 0 || q >= 1) continue;
      final x = p.x * size.width + math.sin(q * 7 + p.phase) * 26;
      final y = -20 + q * (size.height + 40);
      final fade = q > 0.85 ? (1 - q) / 0.15 : 1.0;
      final paint = Paint()..color = p.color.withAlpha((255 * fade).toInt());
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(q * p.spin);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.55), const Radius.circular(2)), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}

/// A USDT amount: 2 decimals, up to 4 when the small part matters.
String usdtMoney(num v) {
  var t = v.toStringAsFixed(4);
  while (t.endsWith('0') && t.length - t.indexOf('.') > 3) {
    t = t.substring(0, t.length - 1);
  }
  return '$t USDT';
}
