import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/game_mode.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/packages.dart';
import '../core/plan_badge.dart';
import '../core/look.dart';
import '../core/steady.dart';
import '../core/theme.dart';
import '../core/v2ray_state.dart';
import 'pro_page.dart';
import 'days_card.dart';
import 'pay_parts.dart';
import 'wallet_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

enum _Step { loading, plans, pay, pending, approved, rejected }

/// Buy a bot plan: choose plan -> pay to the admin's account -> reference number + slip photo -> pending -> result.
class BuyScreen extends StatefulWidget {
  /// Opened from something locked: only the packages that have this part are listed first.
  final String? feature;
  const BuyScreen({super.key, this.feature});
  @override
  State<BuyScreen> createState() => _BuyScreenState();
}

class _BuyScreenState extends State<BuyScreen> {
  _Step _step = _Step.loading;
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _methods = []; // the ways to pay the admin added (bank transfer, cash, Binance ...)
  int _method = -1; // -1 = the wallet
  bool _chose = false; // the person tapped a way to pay
  Map<String, dynamic>? _forAll; // an offer for everybody that is not claimed yet
  bool _typing = false; // the box for a code is open
  Map<String, dynamic>? _last;
  int _offer = 0;
  int _open = -1; // the package that is open: only one at a time
  int _days = 0; // the days chosen in the open package
  final _ref = TextEditingController();
  Uint8List? _slip;
  bool _sending = false;
  String? _err;
  Timer? _poll;
  double _bal = 0;
  String _cur = 'Rs.';
  bool _paying = false;
  Map<String, dynamic>? _promo; // {code, percent, until}: this phone's own code, or one that was typed in
  bool _usePromo = true;
  bool _promoBusy = false;
  final _promoText = TextEditingController();

  int get _percent => _promo != null && _usePromo ? ((_promo!['percent'] as num?) ?? 0).toInt() : 0;
  String get _promoCode => _percent > 0 ? _promo!['code'].toString() : '';

  /// The price after the promo code, the same rounding as the server (which decides the real price).
  double _finalOf(int i) => priceAfter(_amountOf(i), _percent);

  Widget _tag(int i, {Color? color}) => PriceTag(now: _priceText(i), old: _fullText(i), percent: _finalOf(i) < _amountOf(i) ? _percent : 0, color: color);

  /// The price as the admin typed it, with the discount already taken off.
  String _priceText(int i) {
    final text = _fullText(i), now = _finalOf(i);
    return now >= _amountOf(i) ? text : _inText(text, now);
  }

  static String _inText(String text, double v) => text.replaceFirst(RegExp(r'\d[\d,]*(?:\.\d+)?'), walletMoney(v, '').trim());

  /// The price before a discount, for the chosen days.
  String _fullText(int i) {
    final text = (_offers[i]['price'] ?? '').toString();
    return _daysOf(i) == _ownDays(i) ? text : _inText(text, _amountOf(i));
  }

  static String _dayText(num n) => n == 1 ? tx('1 day') : tr('nDays', {'n': '$n'});
  int _ownDays(int i) => ((_offers[i]['days'] as num?) ?? 0).toInt();
  int _maxDays(int i) => ((_offers[i]['maxDays'] as num?) ?? 0).toInt().clamp(_ownDays(i), 3650).toInt();
  int _daysOf(int i) => i == _open ? _days.clamp(_ownDays(i), _maxDays(i)).toInt() : _ownDays(i);

  /// A longer package that costs no more than what is chosen now, or -1.
  int _cheaper(int i) {
    for (var k = 0; k < _offers.length; k++) {
      if (k != i && _offers[k]['tier'] == _offers[i]['tier'] && '${_offers[k]['feats']}' == '${_offers[i]['feats']}' && _ownDays(k) > _daysOf(i) && _listPrice(k) > 0 && _listPrice(k) <= _amountOf(i)) return k;
    }
    return -1;
  }

  void _tap(int i) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_open == i) {
        _open = -1;
      } else {
        _open = i;
        _days = _ownDays(i);
      }
    });
  }

  List<String>? _feats(int i) => (_offers[i]['feats'] as List?)?.map((e) => e.toString()).toList(); // null = everything
  bool _has(int i, String key) => _feats(i)?.contains(key) ?? true;

  /// WhatsApp, Telegram, or both (Premium).
  String _kind(int i) {
    final wa = _has(i, 'wa'), tg = _has(i, 'tg');
    return wa && tg ? 'both' : tg ? 'tg' : 'wa';
  }

  static const _kinds = ['wa', 'tg', 'both'];
  String? _shown; // the part of the page that was chosen
  List<String> get _have => [for (final k in _kinds) if ((k != 'tg' || (BotApi.platformCache['tg'] as Map?)?['on'] != false) && _offers.asMap().keys.any((i) => _kind(i) == k)) k]; // Telegram alone is not sold while it is off
  String get _now {
    final have = _have;
    if (_shown != null && have.contains(_shown)) return _shown!;
    final f = widget.feature, own = f == null ? 'both' : f == 'tg' ? 'tg' : 'wa';
    return have.contains(own) ? own : have.contains('both') ? 'both' : have.isEmpty ? 'both' : have.first;
  }

  /// Pro or Premium: '' = nothing is chosen yet, both stand there as two cards.
  String _side = '';
  bool get _two => _have.contains('both') && _have.length > 1;
  bool get _choosing => _two && _side.isEmpty;

  void _choose(String side) {
    HapticFeedback.selectionClick();
    final f = widget.feature;
    setState(() {
      _side = side;
      _open = -1;
      _shown = side != 'pro' ? 'both' : f == 'tg' && _have.contains('tg') || !_have.contains('wa') ? 'tg' : 'wa';
    });
  }

  /// What a package of this kind opens ('wa', 'tg', 'both'); 'pro' = before one of the two apps is chosen.
  List<(IconData, String)> _items(String kind) {
    final extra = [
      if (Steady.here && !isIos) (Icons.network_check_rounded, 'SteadyNet Pro'),
      if (GameMode.here && const ['data', 'wifi', 'stuck'].any((t) => GameMode.rule(t) == 'pro')) (Icons.sports_esports_rounded, 'Game Mode Pro'),
    ];
    if (kind == 'pro') return [(Icons.touch_app_rounded, tx('WhatsApp or Telegram')), (Icons.handyman_rounded, tx('All tools of that app')), ...extra];
    final mine = [for (var i = 0; i < _offers.length; i++) if (_kind(i) == kind) i];
    bool has(String k) => proTools.contains(k) && !toolsOff.contains(k) && !(isIos && k == 'callrec') && mine.every((i) => _has(i, k));
    final more = [for (final k in proKnown) if (has(k) && !const {'chats', 'statuses', 'voice', 'vcall'}.contains(k)) k].length;
    return [
      if (kind != 'tg') (Icons.chat_rounded, kind == 'both' ? tx('All of WhatsApp') : tx('WhatsApp bot')),
      if (kind != 'wa') (Icons.send_rounded, tx('All of Telegram')),
      if (kind != 'tg') ...[
        if (has('chats')) ...[(Icons.visibility_off_rounded, tx('Read without blue ticks')), (Icons.delete_rounded, tx('Deleted messages'))],
        if (has('statuses')) (Icons.donut_large_rounded, tx('See and save statuses')),
        if (has('voice')) (Icons.record_voice_over_rounded, tx('Voice changer')),
        if (has('vcall')) (Icons.video_call_rounded, tx('Video call')),
        if (more > 0) (Icons.handyman_rounded, tx('{n} more tools', {'n': '$more'})),
      ] else ...[
        (Icons.delete_rounded, tx('Deleted messages')),
        (Icons.visibility_off_rounded, tx('Ghost mode')),
        (Icons.amp_stories_rounded, tx('Stories')),
      ],
      ...extra,
      if (kind == 'both' && !isIos && V2RayState.on.value) (Icons.vpn_lock_rounded, tx('More V2Ray data')),
    ];
  }

  /// One of the two, in its own colour. [onTap] = it is to be chosen; without it only says what is inside.
  Widget _card(String kind, {VoidCallback? onTap}) {
    final gold = kind == 'both', dark = VC.dark;
    final line = gold ? const Color(0xFFE2B04A) : const Color(0xFF9DBDE2);
    final back = gold ? (dark ? const [Color(0xFF42321A), Color(0xFF1C1914)] : const [Color(0xFFFFF1D0), Color(0xFFFFFBF2)]) : (dark ? const [Color(0xFF26364A), Color(0xFF181A20)] : const [Color(0xFFE4EFFC), Color(0xFFFAFCFF)]);
    final from = [for (var i = 0; i < _offers.length; i++) if (kind == 'pro' ? _kind(i) != 'both' : _kind(i) == kind) i]..sort((a, b) => _finalOf(a).compareTo(_finalOf(b)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(30),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), border: Border.all(color: line.withAlpha(onTap == null ? 110 : 200), width: 1.5), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: back)),
          child: InkWell(
            key: ValueKey('side-$kind'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  PlanBadge(premium: gold, size: 30),
                  const SizedBox(width: 12),
                  if (onTap != null && from.isNotEmpty) Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerEnd, child: Text(tx('from {a}', {'a': _priceText(from.first)}), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: VC.text)))),
                ]),
                const SizedBox(height: 15),
                LayoutBuilder(
                  builder: (_, b) {
                    final two = onTap == null && b.maxWidth > 300;
                    return Wrap(spacing: 10, runSpacing: 11, children: [
                      for (final (icon, t) in _items(kind))
                        SizedBox(
                          width: two ? (b.maxWidth - 10) / 2 : b.maxWidth,
                          child: Row(children: [
                            Icon(icon, size: onTap == null ? 18 : 20, color: line),
                            SizedBox(width: onTap == null ? 8 : 12),
                            Expanded(child: Text(t, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: onTap == null ? 13 : 15.5, height: 1.25, fontWeight: FontWeight.w500, color: VC.text))),
                          ]),
                        ),
                    ]);
                  },
                ),
                if (onTap != null) ...[
                  const SizedBox(height: 17),
                  Container(
                    height: 50,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(25), gradient: LinearGradient(colors: gold ? const [Color(0xFFFFE3A3), Color(0xFFE0A93A)] : const [Color(0xFFF4F9FF), Color(0xFFAECBEB)])),
                    child: Text(tx(gold ? 'Choose Premium' : 'Choose Pro'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: gold ? const Color(0xFF3A2605) : const Color(0xFF17283B))),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabs() {
    final have = [for (final k in _have) if (!_two || k != 'both') k], now = _now;
    if (have.length < 2 || _two && _side != 'pro') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(children: [
        for (final (n, k) in have.indexed) ...[
          if (n > 0) const SizedBox(width: 9),
          Expanded(
            child: Semantics(
              button: true,
              selected: k == now,
              child: Material(
                color: k == now ? VC.greenSoft : VC.card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: k == now ? VC.green : VC.line, width: k == now ? 2 : 1)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('kind-$k'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _shown = k;
                      _open = -1;
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                    child: Column(children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        if (k != 'tg') const PlatformLogo('wa', size: 34),
                        if (k == 'both') const SizedBox(width: 5),
                        if (k != 'wa') const PlatformLogo('tg', size: 34),
                      ]),
                      const SizedBox(height: 9),
                      Text(k == 'wa' ? 'WhatsApp' : k == 'tg' ? 'Telegram' : tx('Both'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: VC.text)),
                      const SizedBox(height: 7),
                      FittedBox(fit: BoxFit.scaleDown, child: PlanBadge(premium: k == 'both', size: 20)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  /// Claims the offer for everybody: the prices go down at once.
  Future<void> _claim() async {
    final o = _forAll;
    if (o == null || _promoBusy) return;
    setState(() => _promoBusy = true);
    try {
      final r = await BotApi.I.promoOffer('${o['code']}');
      HapticFeedback.mediumImpact();
      _promo = {...r, 'title': o['title']};
      _usePromo = true;
      _forAll = null;
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
      _load(quiet: true);
    } finally {
      if (mounted) setState(() => _promoBusy = false);
    }
  }

  Future<void> _applyPromo() async {
    final code = _promoText.text.trim();
    if (code.isEmpty || _promoBusy) return;
    FocusScope.of(context).unfocus();
    setState(() => _promoBusy = true);
    try {
      final r = await BotApi.I.promoCheck(code);
      _promo = r;
      _forAll = null;
      _usePromo = true;
      _typing = false;
      _promoText.clear();
      if (mounted) _toast(context, tx('Promo code added: {p}% off', {'p': '${r['percent']}'}));
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _promoBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _first = _load();
    loadProTools().then((_) => mounted ? setState(() {}) : null); // which tools are Pro now
    // the packages as they were the last time; nobody gets to the payment with them (see _go)
    PageKeep.get('packages').then((d) {
      if (!mounted || d == null || _step != _Step.loading) return;
      final l = ((d['offers'] as List?) ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      if (l.isEmpty) return;
      setState(() {
        _offers = l;
        _step = _Step.plans;
      });
    });
  }

  bool _fresh = false, _waiting = false; // the server has answered; "Continue" waits for that
  late Future<void> _first;

  /// The packages of the server's answer. What was picked or open stays the same package, also when the order changed.
  void _setOffers(List<Map<String, dynamic>> l) {
    int again(int i) {
      if (i < 0 || i >= _offers.length) return i;
      final id = _offers[i]['id'];
      return id == null ? i : l.indexWhere((o) => o['id'] == id);
    }

    final open = again(_open), offer = again(_offer);
    _offers = l;
    _open = open;
    _offer = offer < 0 ? 0 : offer;
  }

  @override
  void dispose() {
    _poll?.cancel();
    _ref.dispose();
    _promoText.dispose();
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

  /// Price of plan #i for the chosen days, the same rounding as the server. 0 when it has no number.
  double _amountOf(int i) {
    final a = _listPrice(i), own = _ownDays(i), d = _daysOf(i);
    if (d == own || own <= 0 || a <= 0) return a;
    final v = a * d / own;
    return v >= 100 ? v.roundToDouble() : ((v * 100).round() / 100).clamp(.01, double.infinity).toDouble();
  }

  /// The first number in its price text.
  double _listPrice(int i) => ((_offers[i]['amount'] as num?) ?? _num((_offers[i]['price'] ?? '').toString())).toDouble();
  static double _num(String t) => double.tryParse(RegExp(r'\d+(?:\.\d+)?').firstMatch(t.replaceAll(',', ''))?.group(0) ?? '') ?? 0;

  /// Pays the chosen plan from the wallet: Pro is on right away.
  Future<void> _payWallet() async {
    final o = _offers[_offer];
    final a = walletMoney(_finalOf(_offer), _cur);
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.dialog,
        content: Text(tr('payWalletConfirm', {'a': a, 'p': '${o['name']} (${_dayText(_daysOf(_offer))})'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('payFromWallet', {'a': a}))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _paying = true);
    try {
      final r = await BotApi.I.walletBuy(_offer, offerId: (o['id'] ?? '').toString(), promo: _promoCode, days: _daysOf(_offer), price: _finalOf(_offer));
      _bal = ((r['balance'] as num?) ?? _bal).toDouble();
      _last = {'days': r['days'], 'wallet': true, 'all': o['feats'] == null};
      await BotApi.I.refreshDevicePro();
      WalletInfo.I.refresh();
      if (mounted) setState(() => _step = _Step.approved);
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
      _load(quiet: true); // the prices, the code or the balance may have changed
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

  Future<void> _load({bool quiet = false}) async {
    _loadWallet();
    if (BotApi.platformCache.isEmpty) {
      BotApi.I.platforms().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
    final acc = AccountApi.I.email;
    try {
      final d = await BotApi.I.payInfo();
      _setOffers(((d['offers'] as List?) ?? []).cast<Map<String, dynamic>>());
      _fresh = true;
      PageKeep.put('packages', {'offers': _offers}, acc: acc);
      _methods = ((d['methods'] as List?) ?? []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      if (_method >= _methods.length) _method = -1;
      _last = (d['last'] as Map?)?.cast<String, dynamic>();
      final own = (d['promo'] as Map?)?.cast<String, dynamic>();
      _promo = own == null || own['pending'] == true ? null : own;
      _forAll = (d['promoOffer'] as Map?)?.cast<String, dynamic>();
      if (_offer >= _offers.length) _offer = 0;
      if (_open >= _offers.length) _open = -1;
      _err = null;
      if (quiet && _offers.isNotEmpty) {
        if (mounted) setState(() {});
        return;
      }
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
    final b = await pickSlip();
    if (b != null && mounted) setState(() => _slip = b);
  }

  bool get _walletOk => _amountOf(_offer) > 0;
  bool get _enough => _bal + .0001 >= _finalOf(_offer);

  /// The way that is open: what the person tapped, else the wallet when it has the money, else the first way the admin added.
  int get _way {
    if (_chose && _method < _methods.length && (_method >= 0 || _walletOk)) return _method;
    if (_methods.isEmpty) return -1;
    return _walletOk && _enough ? -1 : 0;
  }

  Map<String, dynamic>? get _m => _way < 0 ? null : _methods[_way];
  bool get _needSlip => _m?['needSlip'] != false;

  void _pick(int i) {
    HapticFeedback.selectionClick();
    setState(() {
      _method = i;
      _chose = true;
    });
  }

  /// To the payment: only with the prices and the ways to pay that the server says now.
  Future<void> _go(int i) async {
    if (_waiting) return;
    if (!_fresh) {
      final id = _offers[i]['id'];
      setState(() => _waiting = true);
      await _first;
      if (!mounted) return;
      if (!_fresh) await (_first = _load());
      if (!mounted) return;
      setState(() => _waiting = false);
      if (!_fresh) return _toast(context, _err ?? tr('retry'));
      if (_step != _Step.plans) return; // a payment is waiting for its answer already
      i = _offers.indexWhere((o) => o['id'] == id);
      if (id == null || i < 0) return;
    }
    setState(() {
      _offer = i;
      _step = _Step.pay;
    });
  }

  Future<void> _submit() async {
    final ref = _ref.text.trim();
    if (ref.length < 4) return _toast(context, tr('needRef'));
    if (_needSlip && _slip == null) return _toast(context, tr('needSlip'));
    setState(() => _sending = true);
    try {
      final d = await BotApi.I.paySubmit(_offer, ref, _slip == null ? '' : base64Encode(_slip!), method: (_m?['id'] ?? '').toString(),
          offerId: (_offers[_offer]['id'] ?? '').toString(), promo: _promoCode, days: _daysOf(_offer));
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
          // and on the Pay step it goes back to the packages
          canPop: _step != _Step.approved && _step != _Step.pay && !(_step == _Step.plans && _side.isNotEmpty),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_step == _Step.pay) return setState(() => _step = _Step.plans);
            if (_step == _Step.plans && _side.isNotEmpty) return setState(() => _side = ''); // back to the two cards
            Navigator.of(context).pop(true);
          },
          child: Scaffold(
          appBar: AppBar(title: Text(tr('buyPlan'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: Column(children: [
            if (_waiting) LinearProgressIndicator(minHeight: 2, color: VC.green, backgroundColor: Colors.transparent),
            if (_step != _Step.loading) PaySteps(_step == _Step.plans ? 0 : _step == _Step.pay ? 1 : 2),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(.06, 0), end: Offset.zero).animate(a), child: c)),
                child: KeyedSubtree(key: ValueKey(_step), child: _body()),
              ),
            ),
          ]),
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
            decoration: BoxDecoration(color: VC.red.withAlpha(30), borderRadius: BorderRadius.circular(14)),
            child: Text(tr('lastRejected', {'reason': (_last!['reason'] ?? '').toString()}), style: TextStyle(color: VC.red)),
          ),
        _promoCard(),
        const SizedBox(height: 10),
        if (_choosing)
          // who has Pro already is shown the bigger one first
          for (final k in planKind == 'pro' ? const ['both', 'pro'] : const ['pro', 'both']) _card(k == 'pro' && !(_have.contains('wa') && _have.contains('tg')) ? _have.firstWhere((x) => x != 'both') : k, onTap: () => _choose(k)),
        if (!_choosing) _tabs(),
        if (!_choosing && _offers.isNotEmpty) _card(_now),
        if (_err == null && _offers.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text(tx('No package has this right now.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
        if (!_choosing)
          for (var i = 0; i < _offers.length; i++)
            if (_kind(i) == _now) _package(i),
      ]);

  /// A ticket (to claim, or the code this phone has), and a way to type a code.
  Widget _promoCard() {
    final p = _promo, o = _forAll;
    final better = o != null && (p == null || ((o['percent'] as num?) ?? 0) > ((p['percent'] as num?) ?? 0));
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      alignment: Alignment.topCenter,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          transitionBuilder: (c, a) => ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
          child: better
              ? PromoTicket(key: const ValueKey('claim'), percent: ((o['percent'] as num?) ?? 0).toInt(), title: '${o['title'] ?? ''}', busy: _promoBusy, onClaim: _claim)
              : p != null
                  ? PromoTicket(key: const ValueKey('mine'), percent: ((p['percent'] as num?) ?? 0).toInt(), title: '${p['title'] ?? ''}', code: '${p['code']}', claimed: true, on: _usePromo, onSwitch: (v) => setState(() => _usePromo = v))
                  : const SizedBox.shrink(),
        ),
        if (!better && p == null)
          if (!_typing)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(onPressed: () => setState(() => _typing = true), icon: const Icon(Icons.local_offer_rounded, size: 19), label: Text(tx('Promo code'), style: const TextStyle(fontWeight: FontWeight.w700))),
            )
          else
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _promoText,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _applyPromo(),
                  decoration: payField(tx('Promo code'), Icons.local_offer_rounded),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _promoBusy ? null : _applyPromo, child: Text(tx('Apply'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ]),
      ]),
    );
  }

  /// One package: the logos of its bots, what is inside and what stays locked, the price.
  Widget _package(int i) {
    final o = _offers[i], feats = _feats(i), all = feats == null;
    final open = _open == i, cheaper = open ? _cheaper(i) : -1;
    final accent = VC.green;
    final tools = (feats ?? const <String>[]).where((k) => !packageBots.any((b) => b.$1 == k)).toList();
    Widget line(bool on, String text) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(on ? Icons.check_circle_rounded : Icons.lock_rounded, size: 17, color: on ? VC.green : VC.chevron),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, color: on ? VC.text : VC.sub))),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: VC.card,
        borderRadius: BorderRadius.circular(26),
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: () => _tap(i),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), border: Border.all(color: open ? accent : all ? accent.withAlpha(150) : VC.line, width: open ? 2.4 : all ? 1.6 : 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                for (final b in packageBots)
                  if (_has(i, b.$1)) Padding(padding: const EdgeInsets.only(right: 6), child: PlatformLogo(b.$1, size: 36)),
                const Spacer(),
                PlanBadge(premium: _kind(i) == 'both'),
              ]),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o['name'].toString(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    Text(_dayText(_daysOf(i)), style: TextStyle(color: VC.sub)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  _tag(i, color: accent),
                ]),
              ]),
              // the table above says what the usual ones hold; only a package with some of the tools says it itself
              if (!all && !(_kind(i) == 'tg' || proKnown.every((k) => !proTools.contains(k) || toolsOff.contains(k) || tools.contains(k)))) ...[
                const SizedBox(height: 6),
                for (final b in packageBots) if (_has(i, b.$1)) line(true, b.$1 == 'tg' ? tx('Telegram and all its tools') : b.$2),
                if (tools.isNotEmpty) line(true, tools.length > 9 && !proKnown.any((k) => proTools.contains(k) && !toolsOff.contains(k) && !tools.contains(k)) ? tx('All WhatsApp tools') : tools.map(featureName).join(', ')) else if (_has(i, 'wa')) line(false, tx('WhatsApp Pro tools')),
              ],
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: !open
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (_maxDays(i) > _ownDays(i)) DaysPicker(days: _daysOf(i), min: _ownDays(i), max: _maxDays(i), onChanged: (d) => setState(() => _days = d)),
                          if (cheaper >= 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 4, bottom: 4),
                              child: Text(tx('{p} gives you {n} days for {a}', {'p': '${_offers[cheaper]['name']}', 'n': '${_ownDays(cheaper)}', 'a': '${_offers[cheaper]['price']}'}),
                                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VC.green)),
                            ),
                          const SizedBox(height: 10),
                          GreenButton('${tx('Continue')}  ·  ${_priceText(i)}', onPressed: () => _go(i)),
                        ]),
                      ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _pay() {
    final o = _offers[_offer], price = _finalOf(_offer), way = _way;
    final short = way < 0 && !_enough;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 2, 20, 16), children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${o['name']}  ·  ${_dayText(_daysOf(_offer))}', style: const TextStyle(color: VC.onCardSub, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Row(key: ValueKey(_priceText(_offer)), crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_priceText(_offer), style: const TextStyle(color: VC.onCard, fontSize: 36, height: 1.1, letterSpacing: -1, fontWeight: FontWeight.w800)))),
                  if (price < _amountOf(_offer)) ...[
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(_fullText(_offer), style: const TextStyle(color: VC.onCardSub, fontSize: 16, decoration: TextDecoration.lineThrough, decorationColor: VC.onCardSub)),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
          if (_amountOf(_offer) > 0) ...[const SizedBox(height: 12), _promoCard()],
          const SizedBox(height: 18),
          SectionLabel(tr('payMethod')),
          if (_walletOk)
            PayWay(
              icon: Icons.account_balance_wallet_rounded,
              name: tx('Wallet'),
              sub: walletMoney(_bal, _cur),
              on: way < 0,
              onTap: () => _pick(-1),
            ),
          for (var i = 0; i < _methods.length; i++)
            PayWay(
              icon: payIcon('${_methods[i]['kind'] ?? ''}'),
              name: '${_methods[i]['name']}',
              on: way == i,
              onTap: () => _pick(i),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                PayDetails(_methods[i]),
                const SizedBox(height: 12),
                RefField(_ref),
                if (_methods[i]['needSlip'] != false) ...[const SizedBox(height: 10), SlipBox(slip: _slip, onTap: _pickSlip)],
              ]),
            ),
          if (!_walletOk && _methods.isEmpty) Text(tr('notAvailableNow'), style: TextStyle(color: VC.sub)),
        ]),
      ),
      if (_walletOk || _methods.isNotEmpty)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            child: way >= 0
                ? GreenButton(tx('I have paid'), busy: _sending, onPressed: _submit)
                : short
                    ? GreenButton(tx('Add {a} to the wallet', {'a': walletMoney(price - _bal, _cur)}), onPressed: () => _topUpFirst(price - _bal))
                    : GreenButton(tx('Pay {a}', {'a': walletMoney(price, _cur)}), busy: _paying, onPressed: _payWallet),
          ),
        ),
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
                Expanded(child: Text('${_last!['offer']} · ${_dayText((_last!['days'] as num?) ?? 0)}', style: const TextStyle(fontWeight: FontWeight.w700))),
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
              bg: ok ? VC.greenSoft : VC.red.withAlpha(30), fg: ok ? VC.green : VC.red),
          const SizedBox(height: 22),
          Text(ok && _last?['wallet'] == true ? (_last?['all'] == false ? tx('Your package is on') : tr('proOnNow')) : tr(ok ? 'approved' : 'rejected'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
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
