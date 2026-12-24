import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/brand_logo.dart';
import '../core/christmas.dart';
import '../core/bot_api.dart';
import '../core/smooth_route.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/packages.dart';
import '../core/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/config.dart';
import 'support_screen.dart';
import 'buy_screen.dart';
import 'terms_screen.dart';
import 'whatsapp_manage.dart';
import 'zen_chat.dart';
import 'welcome_page.dart';
import 'telegram_manage.dart';

/// The admin switched this box off.
void _notAvailable(BuildContext c, String name) => showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(name),
        content: Text(tr('notAvailableNow')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('done')))],
      ),
    );

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String leftText(int ms) {
  final s = (ms / 1000).floor();
  if (s <= 0) return '0m';
  final m = s ~/ 60, d = m ~/ 1440, h = (m % 1440) ~/ 60;
  if (d >= 1) return '${d}d ${h}h';
  if (h >= 1) return '${h}h ${m % 60}m';
  return '${m}m';
}

/// WhatsApp bot: link a number (pairing code), see the plan, buy a plan.
class BotsScreen extends StatefulWidget {
  const BotsScreen({super.key});
  @override
  State<BotsScreen> createState() => _BotsScreenState();
}

class _BotsScreenState extends State<BotsScreen> {
  Map<String, dynamic>? _st;
  String? _code;
  String? _err;
  bool _busy = false, _agree = false;
  String? _errCode;
  Map<String, dynamic> _errData = const {};
  // Not linked yet: false = the big WhatsApp / Telegram tiles, true = the number + "I agree" + pairing-code form.
  bool _showLink = false;
  bool _resetting = false;
  DateTime? _codeEnds; // the pairing code stops working then (3 minutes after it was made)
  Map<String, dynamic>? _check;
  Timer? _checkT;
  final _num = TextEditingController(text: BotApi.I.pendingNumber);
  Timer? _poll;
  Timer? _accT;

  Future<void> _loadPlatforms() async {
    if (AccountApi.I.loggedIn) Zen.look();
    try {
      await BotApi.I.platforms();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// Is this box in the phone's package (Pro has all of them)?
  bool _mine(String k) => _pro || AccountApi.I.isPro || BotApi.I.feats.contains(k);

  /// Open for this person: switched on in the admin app and, for somebody without a bot of his own, not full.
  bool _on(String k) {
    final b = BotApi.platformCache[k] as Map?;
    return b?['on'] != false && (b?['full'] != true || (k == 'tg' ? BotApi.I.tgLinked || BotApi.I.tguToken.isNotEmpty : BotApi.I.linked));
  }
  String? _logo(String k) {
    final v = ((BotApi.platformCache[k] as Map?)?['logo'] as num?) ?? 0;
    return v > 0 ? BotApi.I.platformLogoUrl(k, v) : null;
  }

  /// Runs [go], unless the admin switched this box off.
  void _box(String k, String name, VoidCallback go) => _on(k) ? go() : _notAvailable(context, name);

  @override
  void initState() {
    super.initState();
    _loadPlatforms();
    // the cached account tier can be stale (e.g. the Local Team just changed it from the admin panel)
    AccountApi.I.refreshMe().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
    if (BotApi.I.linked) {
      _refresh();
    } else {
      // no number linked: the phone's own plan still decides the PRO badges
      BotApi.I.refreshDevicePro().then((_) {
        if (mounted) setState(() {});
      });
      if (_num.text.isNotEmpty) _numChanged(_num.text);
    }
    // Pro can be given from the admin app at any moment: look again now and then so the PRO badges react
    _accT = Timer.periodic(const Duration(seconds: 15), (_) {
      if (activeTab.value != 'bots') return;
      _loadPlatforms();
      if (!BotApi.I.linked) {
        BotApi.I.refreshDevicePro().then((_) {
          if (mounted) setState(() {});
        });
      }
      AccountApi.I.refreshMe().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    });
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (activeTab.value != 'bots') return; // hidden tab: no network, no rebuild
      if (BotApi.I.linked && (_code != null || _st == null || _st!['status'] != 'connected')) _refresh();
    });
  }

  void _numChanged(String v) {
    _checkT?.cancel();
    _checkT = Timer(const Duration(milliseconds: 600), () async {
      final n = v.replaceAll(RegExp(r'[^0-9]'), '');
      if (n.length < 9) {
        if (mounted) setState(() => _check = null);
        return;
      }
      try {
        final c = await BotApi.I.linkCheck(n);
        if (mounted && _num.text == v) setState(() => _check = c);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _checkT?.cancel();
    _poll?.cancel();
    _accT?.cancel();
    _num.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    _loadPlatforms();
    if (!BotApi.I.linked) return;
    try {
      final asked = BotApi.I.token;
      final s = await BotApi.I.status();
      if (BotApi.I.token != asked) return; // cancelled, or another number, while the answer was on its way
      if (s['newToken'] != null) await BotApi.I.saveLogin(BotApi.I.number, s['newToken'].toString());
      if (!mounted) return;
      final st = s['status']?.toString() ?? '';
      // The pairing window (3 min) ended, or the server never kept the half-made link: nothing is linked, so go
      // back to the "add your number" form (number kept) instead of showing "Connecting" for ever.
      if (st == 'expired' || st == 'not_linked') {
        await BotApi.I.clearLogin();
        if (!mounted) return;
        setState(() {
          _st = null;
          _code = null;
          _err = st == 'expired' ? tr('pairExpired') : null;
          _showLink = st == 'expired';
        });
        return;
      }
      if (s['pro'] is bool) await BotApi.I.setProCached(s['pro'] as bool);
      if (!mounted) return;
      final justLinked = st == 'connected' && _code != null;
      setState(() {
        _st = s;
        _err = null;
        if (st == 'connected') {
          _code = null;
        } else if (st == 'pairing' && s['code'] != null) {
          _code = s['code'].toString(); // app was closed after asking for the code: show it again
          _setCodeEnds(s);
        }
      });
      // straight from the code to the bot: a short welcome, then its page
      if (justLinked && !_planEnded && ModalRoute.of(context)?.isCurrent != false) _openPage(const WelcomePage());
    } on BotError catch (e) {
      if (e.code == 'bad_token') {
        await BotApi.I.clearLogin();
        if (mounted) setState(() => _st = null);
      } else if (mounted) {
        setState(() => _err = e.message);
      }
    }
  }

  bool _editing = false;
  /// A typing mistake in the number: the code stops working and the form is back, with the number in it.
  Future<void> _editNumber() async {
    if (_editing) return;
    setState(() => _editing = true);
    final asked = BotApi.I.token, was = BotApi.I.number;
    try {
      await BotApi.I.cancelPair();
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code != 'bad_token') {
        // linked in the meantime, or no connection: nothing is thrown away
        setState(() => _editing = false);
        _toast(context, e.code == 'linked' ? tx('This number is linked already.') : e.message);
        return _refresh();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _editing = false);
        _toast(context, tr('retry'));
      }
      return;
    }
    if (BotApi.I.token == asked) await BotApi.I.clearLogin();
    if (!mounted) return;
    setState(() {
      _editing = false;
      _st = null;
      _code = null;
      _codeEnds = null;
      _err = null;
      _errCode = null;
      _showLink = true;
      if (was.isNotEmpty) _num.text = was;
    });
    _numChanged(_num.text);
  }

  void _setCodeEnds(Map<String, dynamic> r) {
    final ms = (r['pairLeft'] as num?)?.toInt() ?? (r['expiresIn'] is num ? (r['expiresIn'] as num).toInt() * 1000 : null);
    if (ms == null) return;
    final end = DateTime.now().add(Duration(milliseconds: ms));
    // every answer is a little late: move the clock only when it is really off, so the seconds do not jump
    if (_codeEnds == null || (end.difference(_codeEnds!).inMilliseconds).abs() > 2500) _codeEnds = end;
  }

  Future<void> _link() async {
    final n = BotApi.fixNumber(_num.text);
    if (n.length < 9) return _toast(context, tr('phoneNumber'));
    if (!_agree) return _toast(context, tr('agreeFirst'));
    setState(() {
      _busy = true;
      _err = null;
      _errCode = null;
      _errData = const {};
    });
    await BotApi.I.setPendingNumber(n);
    try {
      final r = await BotApi.I.pair(n);
      if (r['token'] != null) await BotApi.I.saveLogin(n, r['token'].toString());
      if (!mounted) return;
      setState(() {
        _code = r['code']?.toString();
        _codeEnds = null;
        _setCodeEnds(r);
        _showLink = false;
      });
      _refresh();
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code == 'need_key') {
        _openBuy();
      } else {
        setState(() {
          _err = e.message;
          _errCode = e.code;
          _errData = e.data;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The 3 self-service resets are used up: send the Local Team a ready-made request (phone, old number, wanted number)
  /// and open that chat. The admin resets the limit from the Help chat and a message comes back by itself.
  Future<void> _requestReset() async {
    setState(() => _resetting = true);
    try {
      final p = await SharedPreferences.getInstance();
      final last = p.getInt('resetReqAt') ?? 0;
      String? id;
      // asked a moment ago already: just go back to that chat, do not send it twice
      if (DateTime.now().millisecondsSinceEpoch - last > 10 * 60 * 1000) {
        final old = (_errData['number'] ?? '').toString();
        final want = BotApi.fixNumber(_num.text);
        final text = 'Number change limit reached - please reset it.\n'
            'Phone ID: ${BotApi.I.device}\n'
            '${old.isNotEmpty ? 'Tied to: +$old\n' : ''}'
            '${want.isNotEmpty ? 'Wants to link: +$want\n' : ''}'
            '${AccountApi.I.email.isNotEmpty ? 'Account: ${AccountApi.I.email}\n' : ''}'
            'App v${Config.appVersion}';
        final th = await BotApi.I.newThread('help', 'Help', text, info: 'RESET REQUEST · v${Config.appVersion}', number: old);
        id = th['id'] as String?;
        await p.setInt('resetReqAt', DateTime.now().millisecondsSinceEpoch);
        if (mounted) _toast(context, tx('Request sent to the Local Team.'));
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => id == null ? const HelpChatScreen() : ThreadScreen(threadId: id, helpMode: true)));
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } catch (_) {
      if (mounted) _toast(context, tr('retry'));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  /// Frees this phone from the old number stuck in [device_used] so a different one can be linked.
  /// Capped on the server (3 uses per day); once that runs out, try tomorrow or ask Help Chat.
  Future<void> _resetDevice() async {
    final left = ((_errData['resetsLeft'] as num?) ?? 0).toInt();
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tr('deviceResetQ')),
        content: Text(tr('deviceResetBody', {'n': '$left'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), style: TextButton.styleFrom(foregroundColor: VC.red), child: Text(tr('unlink'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _resetting = true);
    try {
      await BotApi.I.deviceReset();
      if (!mounted) return;
      setState(() {
        _err = tr('deviceResetDone');
        _errCode = null;
        _errData = const {};
      });
    } on BotError catch (e) {
      if (mounted) {
        setState(() {
          _err = e.code == 'limit' ? tr('deviceResetLimit') : e.message;
          // keep _errCode as 'device_used' with resetsLeft at 0, so the UI switches
          // straight to the Help Center button instead of just losing the error state.
          if (e.code == 'limit') _errData = {..._errData, 'resetsLeft': 0};
        });
      }
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  Future<void> _openBuy() async {
    final on = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuyScreen()));
    if (on == true) await BotApi.I.refreshDevicePro(); // Pro was turned on again: the badges and the bot follow
    if (BotApi.I.linked) _refresh();
    if (mounted) setState(() {});
  }

  /// The plan of the linked number has ended (or the server says a key / plan is needed).
  bool get _planEnded {
    final s = _st;
    if (s == null || !BotApi.I.linked) return false;
    final plan = (s['plan'] as Map?) ?? {};
    return !(plan['active'] == true && s['status'] != 'need_key');
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => PopScope(
          // on the number form, the phone's back button goes back to the tiles instead of leaving the app
          canPop: BotApi.I.linked || !_showLink,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _showLink = false);
          },
          child: Stack(children: [
           SafeArea(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
                Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Text(tr('tabBots'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                        // Santa hat on the first letter (the B), resting on top of the letter, slightly tilted. December only.
                        if (isChristmasTime)
                          Positioned(
                            left: -2,
                            top: -17,
                            child: IgnorePointer(child: Transform.rotate(angle: -0.12, child: const SantaHat(width: 28))),
                          ),
                      ]),
                    ),
                  ),
                  const ThemeModeToggle(),
                ]),
                const SizedBox(height: 16),
                if (!BotApi.I.linked) ...(_showLink ? _addBotView() : _tiles()) else if (_code != null && _st?['status'] != 'connected') ..._codeView() else ..._statusView(),
              ]),
            ),
           ),
          ]),
        ),
      );

  /// Pro belongs to the account: it stays on when a number is unlinked.
  /// While the first answer is loading, the last known answer is used so the badges do not flash.
  bool get _pro => (BotApi.I.linked && _st?['pro'] is bool) ? _st!['pro'] as bool : BotApi.I.proCached;

  /// Not linked yet, after tapping the WhatsApp tile: number, "I agree", terms, then the pairing code.
  List<Widget> _addBotView() => [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _showLink = false;
              _err = null;
              _errCode = null;
            }),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: Text(tr('tabBots')),
          ),
        ),
        const SizedBox(height: 4),
        ..._linkView(),
      ];

  List<Widget> _linkView() {
    final trial = _check?['trial'] == true;
    final blocked = _errCode == 'disabled' || _errCode == 'banned' || _check?['banned'] == true || _check?['disabled'] == true;
    final deviceUsed = _errCode == 'device_used';
    final resetsLeft = ((_errData['resetsLeft'] as num?) ?? 0).toInt();
    Widget step(String n, String t) => Expanded(
          child: Column(children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: VC.greenSoft, shape: BoxShape.circle),
              child: Text(n, style: TextStyle(color: VC.green, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ),
            const SizedBox(height: 5),
            Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: VC.sub, height: 1.25)),
          ]),
        );
    return [
      Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF1B7F5A), Color(0xFF128C7E)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.chat_rounded, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('linkTitle'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(tr('linkSub2'), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
              if (trial)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0xFFE0B84B), borderRadius: BorderRadius.circular(20)),
                  child: Text(tr('freeBadge', {'d': '${((_check?['trialHours'] as num?) ?? 48) ~/ 24}'}),
                      style: const TextStyle(color: Color(0xFF203429), fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                step('1', tr('step1')),
                step('2', tr('step2')),
                step('3', tr('step3')),
              ]),
              const SizedBox(height: 16),
              TextField(
                controller: _num,
                keyboardType: TextInputType.phone,
                onChanged: _numChanged,
                decoration: InputDecoration(
                  labelText: tr('phoneNumber'),
                  hintText: '94771234567',
                  prefixIcon: Icon(Icons.phone_rounded, color: VC.green),
                  filled: true,
                  fillColor: VC.soft,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 6),
              Text(tr('onePhoneNote'), style: TextStyle(fontSize: 12, color: VC.sub)),
              const SizedBox(height: 4),
              InkWell(
                onTap: () => setState(() => _agree = !_agree),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Checkbox(value: _agree, activeColor: VC.green, onChanged: (v) => setState(() => _agree = v ?? false)),
                    Expanded(child: Text(tr('agreeTerms'), style: const TextStyle(fontSize: 14))),
                  ]),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TermsScreen())),
                  icon: const Icon(Icons.description_outlined, size: 16),
                  label: Text(termsLinkText(), style: const TextStyle(fontSize: 12.5, decoration: TextDecoration.underline)),
                ),
              ),
              if (_err != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.error_outline_rounded, color: VC.red, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5))),
                    ]),
                    if (blocked) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpChatScreen())),
                          icon: const Icon(Icons.support_agent_rounded, size: 18),
                          label: Text(tr('getSupport')),
                        ),
                      ),
                    ],
                    if (deviceUsed) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: resetsLeft > 0
                            ? OutlinedButton.icon(
                                onPressed: _resetting ? null : _resetDevice,
                                icon: _resetting
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.restart_alt_rounded, size: 18),
                                label: Text(tr('deviceResetBtn', {'n': '$resetsLeft'})),
                              )
                            : FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: VC.green),
                                onPressed: _resetting ? null : _requestReset,
                                icon: _resetting
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.send_rounded, size: 18),
                                label: Text(tx('Request a reset from the Local Team')),
                              ),
                      ),
                    ],
                  ]),
                ),
              GreenButton(trial ? '🎁 ${tr('startTrial', {'d': '${((_check?['trialHours'] as num?) ?? 48) ~/ 24}'})}' : tr('linkBtn'),
                  busy: _busy, onPressed: _link),
            ]),
          ),
        ]),
      ),
    ];
  }

  List<Widget> _codeView() => [
        VCard(
          child: Column(children: [
            Row(children: [
              const SizedBox(width: 44),
              Expanded(child: Text(tr('enterCode'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
              TextButton(
                onPressed: _editing ? null : _editNumber,
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: _editing
                    ? SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))
                    : Text(tx('Edit'), style: TextStyle(color: VC.green, fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 14),
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: _code!.replaceAll('-', '')));
                _toast(context, tr('copied'));
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(14)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(_code!, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 3)),
                  const SizedBox(width: 10),
                  Icon(Icons.copy_rounded, color: VC.green),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            Text(tr('codeSteps'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: VC.sub)),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)),
              const SizedBox(width: 10),
              Text(tr('waitingLink'), style: TextStyle(color: VC.sub)),
            ]),
            if (_codeEnds != null) ...[
              const SizedBox(height: 16),
              PairCountdown(ends: _codeEnds!, onEnd: _refresh),
            ],
            const SizedBox(height: 14),
            Divider(height: 1, color: VC.line),
            const SizedBox(height: 10),
            Text('+${BotApi.I.number}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ]),
        ),
      ];

  List<Widget> _statusView() {
    final s = _st;
    if (s == null) return [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: VC.green)))];
    final plan = (s['plan'] as Map?) ?? {};
    final active = plan['active'] == true && s['status'] != 'need_key';
    return [
      if (_err != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_err!, style: TextStyle(color: VC.red))),
      if (!active)
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('planEnded'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(tr('planEndedSub'), style: TextStyle(color: VC.sub)),
            const SizedBox(height: 14),
            GreenButton(tr('reactivatePro'), onPressed: _openBuy),
          ]),
        )
      else
        const SizedBox.shrink(),
      if (!active) const SizedBox(height: 8),

      ..._tiles(),
    ];
  }

  /// The two big tiles (WhatsApp, Telegram). Before a number is linked, the WhatsApp tile opens the number form.
  List<Widget> _tiles() {
    final linked = BotApi.I.linked;
    return [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: _BotTile(
            index: 0,
            icon: Icons.chat_rounded,
            pro: true,
            proOn: _mine('wa'),
            title: 'WhatsApp',
            logo: _logo('wa'),
            locked: !_on('wa'),
            sub: !_on('wa') ? tr('notAvailableNow') : linked ? tx('Settings, chats, commands and tools') : tr('linkTitle'),
            colors: const [Color(0xFF1FA67A), Color(0xFF0E6B52)],
            bg: 'assets/boxes/box_wa.png',
            onTap: () => _box('wa', 'WhatsApp', () {
              if (linked) {
                // not in this phone's package (or the plan has ended): locked, with the packages that have it
                _planEnded ? _locked('wa') : openIfAllowed(context, 'wa', () => _openPage(const WhatsAppManagePage()));
              } else {
                setState(() => _showLink = true);
              }
            }),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _BotTile(
            index: 1,
            icon: Icons.send_rounded,
            pro: false,
            proOn: _pro,
            needPlan: !_mine('tg'),
            title: 'Telegram',
            logo: _logo('tg'),
            locked: !_on('tg'),
            sub: !_on('tg') ? tr('notAvailableNow') : tx('Chats and commands'),
            colors: const [Color(0xFF37B3EB), Color(0xFF1B78B5)],
            bg: 'assets/boxes/box_tg.png',
            onTap: () => _box('tg', 'Telegram', () {
              // already set up: always opens, so a bot or an account can be removed after the package ended too
              if (BotApi.I.tgLinked || BotApi.I.tguToken.isNotEmpty) {
                _openPage(const TelegramManagePage());
              } else {
                openIfAllowed(context, 'tg', () => _openPage(const TelegramManagePage()));
              }
            }),
          ),
        ),
      ]),
      ValueListenableBuilder<bool>(
        valueListenable: Zen.open,
        builder: (context, open, _) => open && AccountApi.I.loggedIn ? Padding(padding: const EdgeInsets.only(top: 12), child: _zenBox()) : const SizedBox.shrink(),
      ),
    ];
  }

  /// Zen Chat: the same box as the two above. Shown when it is switched on in Shamar (or for its testers).
  Widget _zenBox() => ValueListenableBuilder<int>(
        valueListenable: Zen.online,
        builder: (_, n, __) => _BotTile(
          index: 2,
          icon: Icons.groups_rounded,
          title: 'Zen Chat',
          sub: n > 0 ? tx('{n} here now', {'n': '$n'}) : tx('Talk with everybody'),
          colors: const [Color(0xFF7A6BF0), Color(0xFF4B3FB8)],
          bg: 'assets/boxes/box_zen.png',
          onTap: () => _openPage(const ZenChatPage()),
        ),
      );

  Future<void> _locked(String key) async {
    if (await showLocked(context, key) && mounted) {
      if (BotApi.I.linked) _refresh();
      setState(() {});
    }
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.of(context).push(smoothRoute(page));
    // the bot may have been unlinked inside the page
    if (mounted) _refresh();
  }
}

/// A big rounded tile for one platform: gradient, round icon, title and a short line. Fades in, shrinks a little when pressed.
class _BotTile extends StatefulWidget {
  final int index;
  final IconData icon;
  final String title, sub;
  final List<Color> colors;
  final bool locked;
  final bool pro;
  final bool proOn;
  final bool needPlan; // not in this phone's package: shows a small lock
  final String? logo; // the admin's own picture instead of the icon
  final String? bg; // a scene drawn behind the tile, over its colour
  final VoidCallback onTap;
  const _BotTile({required this.index, required this.icon, required this.title, required this.sub, required this.colors, required this.onTap, this.locked = false, this.pro = false, this.proOn = false, this.needPlan = false, this.logo, this.bg});
  @override
  State<_BotTile> createState() => _BotTileState();
}

class _BotTileState extends State<_BotTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 500 + widget.index * 140),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: child)),
        child: AnimatedScale(
          scale: _down ? 0.95 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: GestureDetector(
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onTap,
            child: Opacity(
              opacity: widget.locked ? 0.7 : 1,
              child: Container(
                height: 178,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: widget.colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [BoxShadow(color: widget.colors.last.withAlpha(70), blurRadius: 18, offset: const Offset(0, 8))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(children: [
                  if (widget.bg != null) ...[
                    Positioned.fill(child: Image.asset(widget.bg!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [widget.colors.first.withAlpha(95), Colors.transparent, widget.colors.last.withAlpha(205)],
                            stops: const [0, 0.38, 1],
                          ),
                        ),
                      ),
                    ),
                  ] else
                    Positioned(
                      right: -26,
                      bottom: -26,
                      child: Icon(widget.icon, size: 110, color: Colors.white.withAlpha(30)),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(color: Colors.white.withAlpha(48), shape: BoxShape.circle),
                        child: widget.logo == null
                            ? Icon(widget.icon, color: Colors.white, size: 25)
                            : ClipOval(
                                child: Image.network(widget.logo!, width: 46, height: 46, fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Icon(widget.icon, color: Colors.white, size: 25))),
                      ),
                      const Spacer(),
                      if (widget.pro) ProBadge(color: widget.colors.last, proOn: widget.proOn),
                      if (widget.needPlan)
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: Colors.white.withAlpha(48), shape: BoxShape.circle),
                          child: const Icon(Icons.lock_rounded, color: Colors.white, size: 16),
                        ),
                    ]),
                    const Spacer(),
                    Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(widget.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.25)),
                  ]),
                  ),
                ]),
                ),
              ),
            ),
          ),
        ),
      );
}

/// The white PRO badge on the Bots tiles. While the account is not on Pro it shows. The moment Pro turns on it breaks into
/// pieces that fly out, fall and fade away, and then it stays gone (until Pro ends). The break plays once per Pro period.
class ProBadge extends StatefulWidget {
  final Color color;
  final bool proOn;
  const ProBadge({super.key, required this.color, required this.proOn});
  @override
  State<ProBadge> createState() => _ProBadgeState();
}

class _ProBadgeState extends State<ProBadge> with SingleTickerProviderStateMixin {
  static const _w = 46.0, _h = 24.0, _cols = 4, _rows = 2;
  static const _flag = 'proBadgeBroken';
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((st) {
      if (st == AnimationStatus.completed && mounted) setState(() => _gone = true);
    });
    if (widget.proOn) _onPro();
  }

  @override
  void didUpdateWidget(ProBadge old) {
    super.didUpdateWidget(old);
    if (!old.proOn && widget.proOn) _onPro();
    if (old.proOn && !widget.proOn) _onFree();
  }

  Future<void> _onPro() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    if (p.getBool(_flag) == true) {
      setState(() => _gone = true); // already broken once in this Pro period
    } else {
      await p.setBool(_flag, true);
      if (mounted) {
        _c.forward(from: 0);
        setState(() {});
      }
    }
  }

  Future<void> _onFree() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_flag);
    if (!mounted) return;
    _c.stop();
    setState(() => _gone = false);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _badge() => Container(
        width: _w,
        height: _h,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
        child: Text('PRO', style: TextStyle(color: widget.color, fontSize: 10.5, fontWeight: FontWeight.w800)),
      );

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox(width: 0, height: _h);
    if (!_c.isAnimating) return SizedBox(width: _w, height: _h, child: _badge());
    return SizedBox(
      width: _w,
      height: _h,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = Curves.easeOut.transform(_c.value);
          final fall = _c.value * _c.value; // gravity: falls faster and faster
          return Stack(clipBehavior: Clip.none, children: [
            for (var r = 0; r < _rows; r++)
              for (var k = 0; k < _cols; k++) _piece(r, k, t, fall),
          ]);
        },
      ),
    );
  }

  Widget _piece(int r, int k, double t, double fall) {
    final i = r * _cols + k;
    // each piece flies out from the middle in its own direction and spins a different way
    final dx = (k - (_cols - 1) / 2) * 16 * t + ((i * 37) % 7 - 3) * 2.5 * t;
    final dy = (r == 0 ? -10.0 : 4.0) * t + 120 * fall;
    final rot = (i.isEven ? 1 : -1) * (0.5 + (i % 3) * 0.45) * t * 2.2;
    final opacity = (1 - Curves.easeIn.transform(_c.value)).clamp(0.0, 1.0);
    return Positioned(
      left: k * _w / _cols,
      top: r * _h / _rows,
      width: _w / _cols,
      height: _h / _rows,
      child: Opacity(
        opacity: opacity,
        child: Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.rotate(
            angle: rot,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: _w,
                maxWidth: _w,
                minHeight: _h,
                maxHeight: _h,
                child: Transform.translate(offset: Offset(-k * _w / _cols, -r * _h / _rows), child: _badge()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How long the pairing code still works: "Code expires in 2:41" and a bar that gets shorter. [onEnd] runs once at 0:00.
class PairCountdown extends StatefulWidget {
  final DateTime ends;
  final VoidCallback onEnd;
  const PairCountdown({super.key, required this.ends, required this.onEnd});
  @override
  State<PairCountdown> createState() => _PairCountdownState();
}

class _PairCountdownState extends State<PairCountdown> {
  Timer? _t;
  bool _told = false;

  int get _left => widget.ends.difference(DateTime.now()).inMilliseconds.clamp(0, 180000);

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_left > 0) {
        _told = false;
      } else if (!_told) {
        _told = true;
        widget.onEnd();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ms = _left, s = (ms / 1000).ceil();
    final color = s <= 30 ? VC.red : VC.green;
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.timer_outlined, size: 18, color: color),
        const SizedBox(width: 6),
        Text(s == 0 ? tx('The code has expired') : tx('Code expires in {t}', {'t': '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'}),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: ms / 180000, minHeight: 6, color: color, backgroundColor: VC.soft),
      ),
    ]);
  }
}
