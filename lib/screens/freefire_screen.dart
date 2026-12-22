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

/// The same four steps on every Freefire page: confirm the ID, choose the plan, confirm and pay, delivered.
Widget _steps(int at) => FlowSteps([tx('Player ID'), tx('Package'), tx('Confirm'), tx('Delivered')], at, color: _fireB);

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
    final ordered = await Navigator.of(context).push<bool>(smoothRoute(_BuyPage(service: s, currency: _cur, balance: _ffBal, free: _free)));
    if (!mounted) return;
    await _load();
    if (ordered == true && mounted) _openHistory(s);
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
  return tx('Processing');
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
        if ((o['name'] ?? '').toString().isNotEmpty) _kv(tx('Name'), o['name'].toString()),
        _kv('ID', o['uid'].toString()),
        if (o['service'] == 'level' && o['startLevel'] != null) _kv(tx('Level'), '${o['startLevel']} → ${(o['startLevel'] as num).toInt() + (o['qty'] as num).toInt()}'),
        if (o['service'] == 'like' && o['startLikes'] != null) _kv(tx('Likes before'), _num(o['startLikes'] as num)),
        if (((o['days'] as num?) ?? 1) > 1) _kv(tx('Days'), '${o['daysDone'] ?? 0} / ${o['days']}'),
        if (((o['nextAt'] as num?) ?? 0) > 0) _kv(tx('Next'), walletWhen((o['nextAt'] as num).toInt())),
        _kv(tx('Ordered'), walletWhen((o['created'] as num).toInt())),
        if ((o['finished'] as num?) != null && (o['finished'] as num) > 0) _kv(o['status'] == 'done' ? tx('Delivered') : tx('Ended'), walletWhen((o['finished'] as num).toInt())),
        if (!o['free'] && (o['price'] as num?) != null && (o['price'] as num) > 0) _kv(tx('Paid'), ((o['usdt'] as num?) ?? 0) > 0 ? usdtMoney(o['usdt'] as num) : walletMoney((o['price'] as num).toDouble(), cur)),
        if ((o['message'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tx(o['message'].toString()), style: TextStyle(color: VC.red, fontSize: 12.5))),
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
  final days = ((o['days'] as num?) ?? 1).toInt();
  final color = st == 'done' ? VC.green : st == 'failed' ? VC.red : _fireA;
  final label = st == 'done' ? tx('Delivered') : st == 'failed' ? (o['refunded'] == true ? tx('Refunded') : tx('Failed')) : tx('Processing');
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: VCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        IconBubble(_svcIcon(o['service'].toString()), size: 40, bg: color.withAlpha(30), fg: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${o['title']} · ${_num(o['qty'] as num)} ${o['unit']}${days > 1 ? ' × $days ${tx('days')}' : ''}', style: TextStyle(color: VC.text, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${'${o['name'] ?? ''}'.isEmpty ? o['uid'] : o['name']} · ${walletWhen((o['created'] as num).toInt())}', style: TextStyle(color: VC.sub, fontSize: 12)),
            if (days > 1) ...[
              const SizedBox(height: 6),
              ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(minHeight: 5, value: ((o['daysDone'] as num?) ?? 0) / days, color: color, backgroundColor: VC.line)),
              const SizedBox(height: 3),
              Text(tx('Day {a} of {b} delivered', {'a': '${o['daysDone'] ?? 0}', 'b': '$days'}), style: TextStyle(color: VC.sub, fontSize: 11.5)),
            ],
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

/// Buying, one step per screen: 1. the ID is looked up and shown back, 2. the package, 3. a summary to confirm. Only then money moves.
class _BuyPage extends StatefulWidget {
  final Map<String, dynamic> service;
  final String currency;
  final double balance;
  final bool free;
  const _BuyPage({required this.service, required this.currency, required this.balance, required this.free});
  @override
  State<_BuyPage> createState() => _BuyPageState();
}

class _BuyPageState extends State<_BuyPage> {
  final _uid = TextEditingController();
  final _member = TextEditingController(); // optional: shows the name of a guild we do not know yet
  int _step = 0;
  bool _busy = false;
  String? _err;
  Map<String, dynamic>? _found; // the player or the guild
  String _ticket = '';
  String? _pack;
  int _days = 1;

  String get _key => widget.service['key'].toString();
  bool get _guild => _key == 'guild';
  bool get _unchecked => _found?['unchecked'] == true;
  int get _maxDays => ((widget.service['maxDays'] as num?) ?? 1).toInt();
  int get _level => ((_found?['level'] as num?) ?? 0).toInt();
  List<Map<String, dynamic>> get _packs => ((widget.service['packs'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  Map<String, dynamic>? get _sel {
    for (final p in _packs) {
      if (p['id'].toString() == _pack) return p;
    }
    return null;
  }

  double get _total => ((_sel?['usdt'] as num?) ?? 0).toDouble() * _days;

  /// Level Up: a package that would go over level 100 cannot be chosen.
  bool _fits(Map<String, dynamic> p) => _key != 'level' || _level <= 0 || _level + (p['qty'] as num).toInt() <= 100;

  @override
  void dispose() {
    _uid.dispose();
    _member.dispose();
    super.dispose();
  }

  void _changed() => setState(() {
        _member.clear();
        _err = null;
        _found = null;
        _ticket = '';
        _pack = null;
        _days = 1;
      });

  Future<void> _paste() async {
    final t = (await Clipboard.getData('text/plain'))?.text ?? '';
    var digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty || !mounted) return;
    if (digits.length > 14) digits = digits.substring(0, 14);
    _uid.text = digits;
    _changed();
  }

  Future<void> _verify() async {
    final uid = _uid.text;
    if (!RegExp(r'^\d{5,14}$').hasMatch(uid)) {
      setState(() => _err = tx('Enter a correct {ask} (numbers only).', {'ask': _guild ? 'Guild ID' : 'Player UID'}));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final r = await BotApi.I.ffVerify(_key, uid, member: _found == null ? '' : _member.text);
      if (!mounted || _uid.text != uid) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _found = ((_guild ? r['guild'] : r['player']) as Map).cast<String, dynamic>();
        _ticket = r['ticket'].toString();
      });
    } on BotError catch (e) {
      if (mounted) setState(() => _err = tx(e.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _verifyMember() {
    if (_member.text.isNotEmpty && !_busy) _verify();
  }

  Future<void> _pay() async {
    final p = _sel;
    if (p == null || _busy) return;
    setState(() => _busy = true);
    final ordered = await Navigator.of(context).push<bool>(smoothRoute(_ProgressPage(
      service: widget.service,
      pack: p,
      uid: (_guild ? _found!['id'] : _found!['uid']).toString(),
      name: (_found!['name'] ?? '').toString(),
      ticket: _ticket,
      days: _days,
      currency: widget.currency,
    )));
    if (!mounted) return;
    if (ordered == true) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _busy = false);
    }
  }

  void _back() {
    if (_step == 0) {
      Navigator.of(context).pop(false);
    } else {
      setState(() => _step--);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _step == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: VC.bg,
          appBar: AppBar(
            leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: _back),
            title: Text(widget.service['title'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          body: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
              _steps(_step),
              const SizedBox(height: 24),
              if (_step == 0) ..._idStep() else if (_step == 1) ..._planStep() else ..._confirmStep(),
            ]),
          ),
        ),
      );

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)));

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Text(label, style: TextStyle(color: VC.sub, fontSize: 13)),
          const SizedBox(width: 12),
          Expanded(child: Text(value, textAlign: TextAlign.end, style: TextStyle(color: VC.text, fontSize: 14, fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _card() {
    final f = _found!;
    int n(String k) => ((f[k] as num?) ?? 0).toInt();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child)),
      child: VCard(
        child: Column(children: [
          Row(children: [
            IconBubble(_svcIcon(_key), size: 44, bg: _fireA.withAlpha(35), fg: _fireB),
            const SizedBox(width: 12),
            Expanded(child: Text('${f['name'] ?? ''}'.isEmpty ? '${f['id'] ?? f['uid']}' : '${f['name']}', style: TextStyle(color: VC.text, fontSize: 18, fontWeight: FontWeight.w800))),
            Icon(_unchecked ? Icons.help_outline_rounded : Icons.verified_rounded, color: _unchecked ? _fireA : VC.green, size: 26),
          ]),
          const SizedBox(height: 10),
          if (_guild) ...[
            _row('Guild ID', '${f['id']}'),
            if ('${f['region'] ?? ''}'.isNotEmpty) _row(tx('Region'), '${f['region']}'),
            if (_unchecked) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tx('The guild name could not be checked now. Compare the Guild ID with the one in the game.'), style: TextStyle(color: VC.red, fontSize: 12.5))),
            if (n('level') > 0) _row(tx('Level'), '${n('level')}'),
            if (n('members') > 0) _row(tx('Members'), n('capacity') > 0 ? '${n('members')} / ${n('capacity')}' : '${n('members')}'),
            if ('${f['leader'] ?? ''}'.isNotEmpty) _row(tx('Leader'), '${f['leader']}'),
          ] else ...[
            _row('UID', '${f['uid']}'),
            if ('${f['region'] ?? ''}'.isNotEmpty) _row(tx('Region'), '${f['region']}'),
            if (!_unchecked) _row(tx('Level'), '${n('level')}'),
            if (!_unchecked) _row(tx('Likes'), _num(n('likes'))),
            if (_unchecked) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tx('The player could not be checked now. Compare the UID with the one in the game.'), style: TextStyle(color: VC.red, fontSize: 12.5))),
            if ('${f['guild'] ?? ''}'.isNotEmpty) _row(tx('Guild'), '${f['guild']}'),
          ],
        ]),
      ),
    );
  }

  List<Widget> _idStep() => [
        _label(_guild ? 'Guild ID' : 'Player UID'),
        TextField(
          controller: _uid,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
          onChanged: (_) => _changed(),
          onSubmitted: (_) => _verify(),
          decoration: InputDecoration(
            hintText: 'e.g. 1234567890',
            filled: true,
            fillColor: VC.card,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
            suffixIcon: IconButton(icon: const Icon(Icons.content_paste_rounded), onPressed: _busy ? null : _paste, tooltip: tx('Paste')),
          ),
        ),
        if (_guild) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tx('The Guild ID is on the guild page inside Free Fire.'), style: TextStyle(color: VC.sub, fontSize: 12))),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13))),
        const SizedBox(height: 18),
        if (_found != null) ...[
          _card(),
          if (_guild && _unchecked) ...[
            const SizedBox(height: 14),
            _label(tx('Want to see the guild name? Enter the UID of one member (optional)')),
            TextField(
              controller: _member,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
              decoration: InputDecoration(
                hintText: 'Player UID',
                filled: true,
                fillColor: VC.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
                suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), tooltip: tx('Confirm'), onPressed: _busy ? null : _verifyMember),
              ),
              onSubmitted: (_) => _verifyMember(),
            ),
          ],
          const SizedBox(height: 14),
          Text(_guild ? tx('Is this the right guild?') : tx('Is this the right player?'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 13)),
          const SizedBox(height: 12),
          GreenButton(tx('Continue'), onPressed: _busy ? null : () => setState(() => _step = 1)),
        ] else
          GreenButton(_busy ? tx('Checking…') : tx('Confirm'), onPressed: _busy ? null : _verify),
      ];

  List<Widget> _planStep() {
    final p = _sel;
    return [
      _card(),
      const SizedBox(height: 20),
      _label(_maxDays > 1 ? tx('Likes per day') : tx('Package')),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final pk in _packs)
          ChoiceChip(
            selected: _pack == pk['id'].toString(),
            showCheckmark: false,
            selectedColor: _fireA.withAlpha(45),
            side: BorderSide(color: _pack == pk['id'].toString() ? _fireB : VC.line),
            label: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_num(pk['qty'] as num), style: TextStyle(color: VC.text, fontWeight: FontWeight.w800, fontSize: 16)),
                if (_key == 'level' && _level > 0 && _fits(pk)) Text('$_level → ${_level + (pk['qty'] as num).toInt()}', style: const TextStyle(color: _fireB, fontSize: 12, fontWeight: FontWeight.w700)),
                Text(widget.free ? tx('Free') : usdtMoney((pk['usdt'] as num?) ?? 0), style: TextStyle(color: VC.sub, fontSize: 11.5)),
              ]),
            ),
            onSelected: _fits(pk) ? (_) => setState(() => _pack = pk['id'].toString()) : null,
          ),
      ]),
      if (_key == 'level' && _packs.every((x) => !_fits(x)))
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(tx('No package fits this level.'), style: TextStyle(color: VC.red, fontSize: 13))),
      if (_maxDays > 1) ...[
        const SizedBox(height: 20),
        _label(tx('How many days?')),
        VCard(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            IconButton(icon: const Icon(Icons.remove_rounded), onPressed: _days > 1 ? () => setState(() => _days--) : null),
            Expanded(child: Text('$_days', textAlign: TextAlign.center, style: TextStyle(color: VC.text, fontSize: 22, fontWeight: FontWeight.w800))),
            IconButton(icon: const Icon(Icons.add_rounded), onPressed: _days < _maxDays ? () => setState(() => _days++) : null),
          ]),
        ),
        const SizedBox(height: 8),
        Text(tx('The first likes are sent now, then every day at the same time.'), style: TextStyle(color: VC.sub, fontSize: 12)),
      ],
      const SizedBox(height: 20),
      if (p != null && !widget.free) _row(tx('Total'), usdtMoney(_total)),
      const SizedBox(height: 10),
      GreenButton(tx('Continue'), onPressed: p == null ? null : () => setState(() => _step = 2)),
    ];
  }

  List<Widget> _confirmStep() {
    final p = _sel!;
    final qty = (p['qty'] as num).toInt();
    final eta = ((widget.service['etaDays'] as num?) ?? 0).toInt();
    final low = !widget.free && widget.balance + 0.00001 < _total;
    return [
      _card(),
      const SizedBox(height: 14),
      VCard(
        child: Column(children: [
          _row(tx('Package'), '${_num(qty)} ${widget.service['unit']}${_days > 1 ? ' × $_days ${tx('days')}' : ''}'),
          if (_days > 1) _row(tx('In total'), '${_num(qty * _days)} ${widget.service['unit']}'),
          if (_key == 'level' && _level > 0) _row(tx('Level'), '$_level → ${_level + qty}'),
          if (eta > 0) _row(tx('Delivery'), tx('Usually within {n} day(s)', {'n': '$eta'})),
          if (!widget.free) ...[
            _row(tx('Mini Wallet'), usdtMoney(widget.balance)),
            _row(tx('Total'), usdtMoney(_total)),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      if (low) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tx('Not enough balance'), textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontSize: 13))),
      GreenButton(widget.free ? tx('Get it now') : tx('Confirm & buy'), onPressed: low || _busy ? null : _pay),
      const SizedBox(height: 8),
      Text(widget.free ? tx('Delivered automatically') : tx('Paid from your Mini Wallet. Delivered automatically. Refunded if it fails.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 12)),
    ];
  }
}

/// Sends the order, shows it being delivered, then the Congratulations animation.
class _ProgressPage extends StatefulWidget {
  final Map<String, dynamic> service;
  final Map<String, dynamic> pack;
  final String uid, name, ticket;
  final int days;
  final String currency;
  const _ProgressPage({required this.service, required this.pack, required this.uid, required this.name, required this.ticket, required this.days, required this.currency});
  @override
  State<_ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<_ProgressPage> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  late final AnimationController _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  final _rnd = math.Random(11);
  late final List<_Piece> _pieces = List.generate(70, (_) => _Piece(_rnd));
  Timer? _poll;
  String _phase = 'sending'; // sending | processing | planned (a daily plan that goes on) | done | failed
  String _msg = '';
  bool _lowBalance = false;
  bool _ordered = false;
  String _orderId = '';
  final DateTime _since = DateTime.now();
  DateTime? _resetAt;
  int _nextAt = 0, _daysDone = 0;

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
      final r = await BotApi.I.ffOrder(widget.service['key'].toString(), widget.pack['id'].toString(), widget.uid, ticket: widget.ticket, days: widget.days);
      _ordered = true;
      _apply((r['order'] as Map).cast<String, dynamic>());
    } on BotError catch (e) {
      if (!mounted) return;
      final r = (e.data['resetAt'] as num?)?.toInt() ?? 0;
      setState(() {
        _phase = 'failed';
        _msg = tx(e.message);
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
        _msg = tx((o['message'] ?? 'The order could not be completed.').toString()) + (o['refunded'] == true ? tx(' Your money is back in the wallet.') : '');
      });
    } else if (((o['daysDone'] as num?) ?? 0) > 0) {
      // the first day is delivered, the rest follows by itself: History shows it
      _poll?.cancel();
      HapticFeedback.heavyImpact();
      setState(() {
        _phase = 'planned';
        _daysDone = (o['daysDone'] as num).toInt();
        _nextAt = ((o['nextAt'] as num?) ?? 0).toInt();
      });
      _win.forward(from: 0);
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
    final won = _phase == 'done' || _phase == 'planned';
    final finished = won || _phase == 'failed';
    return Scaffold(
        backgroundColor: VC.bg,
        body: SafeArea(
          child: Stack(children: [
            if (won)
              Positioned.fill(
                child: IgnorePointer(child: AnimatedBuilder(animation: _win, builder: (_, __) => CustomPaint(painter: _ConfettiPainter(_win.value, _pieces)))),
              ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: KeyedSubtree(key: ValueKey(_phase), child: won ? _doneView() : _phase == 'failed' ? _failView() : _busyView()),
                ),
              ),
            ),
            if (_phase != 'failed') Positioned(top: 56, left: 20, right: 20, child: _steps(_phase == 'done' ? 4 : _phase == 'sending' ? 2 : 3)),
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
      Text('${widget.service['title']} · ${_num(widget.pack['qty'] as num)} ${widget.service['unit']}${widget.days > 1 ? ' × ${widget.days} ${tx('days')}' : ''}\n${widget.name.isEmpty ? '' : '${widget.name}\n'}${widget.uid}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub, height: 1.4)),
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
            Text(widget.name.isEmpty ? widget.uid : '${widget.name} · ${widget.uid}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
            if (_phase == 'planned') ...[
              const SizedBox(height: 10),
              Text(tx('Day {a} of {b} delivered', {'a': '$_daysDone', 'b': '${widget.days}'}), style: TextStyle(color: VC.text, fontWeight: FontWeight.w700)),
              if (_nextAt > 0) Text(tx('Next: {when}', {'when': walletWhen(_nextAt)}), style: TextStyle(color: VC.sub, fontSize: 13)),
            ],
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
