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
import '../core/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/config.dart';
import 'support_screen.dart';
import 'buy_screen.dart';
import 'terms_screen.dart';
import 'whatsapp_manage.dart';
import 'freefire_screen.dart';

/// Telegram and Discord are switched off for now.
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
  // Not linked yet: false = the big WhatsApp / Telegram / Discord tiles, true = the number + "I agree" + pairing-code form.
  bool _showLink = false;
  bool _resetting = false;
  Map<String, dynamic>? _check;
  Timer? _checkT;
  final _num = TextEditingController(text: BotApi.I.pendingNumber);
  Timer? _poll;
  Timer? _accT;

  @override
  void initState() {
    super.initState();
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
    try {
      final s = await BotApi.I.status();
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
      setState(() {
        _st = s;
        _err = null;
        if (st == 'connected') {
          _code = null;
        } else if (st == 'pairing' && s['code'] != null) {
          _code = s['code'].toString(); // app was closed after asking for the code: show it again
        }
      });
    } on BotError catch (e) {
      if (e.code == 'bad_token') {
        await BotApi.I.clearLogin();
        if (mounted) setState(() => _st = null);
      } else if (mounted) {
        setState(() => _err = e.message);
      }
    }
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
        if (mounted) _toast(context, 'Request sent to the Local Team.');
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
        backgroundColor: VC.card,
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
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
                Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Text(tr('tabBots'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                        // Santa hat on the first letter (the B), resting on top of the letter, slightly tilted. December only.
                        if (isChristmasTime)
                          Positioned(
                            left: 1,
                            top: -9,
                            child: IgnorePointer(child: Transform.rotate(angle: -0.28, alignment: Alignment.bottomLeft, child: const SantaHat(width: 24))),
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

  /// Pro belongs to this PHONE: it stays on when a number is unlinked, and every number linked from this phone has it.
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
                                label: const Text('Request a reset from the Local Team'),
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
            Text(tr('enterCode'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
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
          ]),
        ),
      ];

  List<Widget> _statusView() {
    final s = _st;
    if (s == null) return [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: VC.green)))];
    final plan = (s['plan'] as Map?) ?? {};
    final now = ((plan['now'] as num?) ?? DateTime.now().millisecondsSinceEpoch).toInt();
    final until = ((plan['until'] as num?) ?? 0).toInt();
    final active = plan['active'] == true && s['status'] != 'need_key';
    final status = s['status']?.toString() ?? '';
    final (label, color) = switch (status) {
      'connected' => (tr('botOnline'), VC.green),
      'pairing' || 'reconnecting' || 'connecting' => (tr('botConnecting'), const Color(0xFF9A6700)),
      _ => (tr('botOffline'), VC.sub),
    };
    final planLine = !active
        ? tr('planEnded')
        : plan['type'] == 'trial'
            ? tr('planTrial', {'left': leftText(until - now)})
            : plan['type'] == 'free'
                ? 'Local Team'
                : tr('planPaid', {'left': leftText(until - now)});
    return [
      VCard(
        child: Row(children: [
          const BrandLogo(size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ZANEBOT', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
              Text('+${BotApi.I.number}', style: TextStyle(color: VC.sub, fontSize: 13)),
              const SizedBox(height: 2),
              Text(planLine,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: active ? VC.green : VC.red, fontWeight: FontWeight.w700, fontSize: 12.5)),
              const SizedBox(height: 3),
              Row(children: [
                CircleAvatar(radius: 3, backgroundColor: color),
                const SizedBox(width: 5),
                Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 11.5)),
              ]),
            ]),
          ),
          if (active) const SizedBox(width: 8),
          if (active)
          Material(
            color: VC.green,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _openBuy,
              child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.add_rounded, color: Colors.white, size: 24)),
            ),
          ),
        ]),
      ),
      if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: TextStyle(color: VC.red))),
      const SizedBox(height: 12),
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

  /// The three big tiles (WhatsApp, Telegram, Discord). Before a number is linked, the WhatsApp tile opens the number form.
  List<Widget> _tiles() {
    final linked = BotApi.I.linked;
    return [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: _BotTile(
            index: 0,
            icon: Icons.chat_rounded,
            pro: true,
            proOn: _pro,
            title: 'WhatsApp',
            sub: linked ? 'Settings, chats, commands and tools' : tr('linkTitle'),
            colors: const [Color(0xFF1FA67A), Color(0xFF0E6B52)],
            onTap: () {
              if (linked && (_planEnded || !_pro)) {
                _proOnly(); // no active Pro on this phone: message + straight to turning Pro on (wallet or slip)
              } else if (linked) {
                _openPage(const WhatsAppManagePage());
              } else {
                setState(() => _showLink = true);
              }
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _BotTile(
            index: 1,
            icon: Icons.send_rounded,
            pro: false,
            proOn: _pro,
            title: 'Telegram',
            sub: BotApi.I.tgLinked ? 'Settings, chats and commands' : tr('tgAddTitle'),
            colors: const [Color(0xFF37B3EB), Color(0xFF1B78B5)],
            onTap: () => _notAvailable(context, 'Telegram'),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: _BotTile(
            index: 2,
            icon: Icons.sports_esports_rounded,
            pro: false,
            proOn: _pro,
            title: 'Discord',
            sub: 'Add the bot to your server',
            colors: const [Color(0xFF6D78F5), Color(0xFF3B45C4)],
            onTap: () => _notAvailable(context, 'Discord'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _BotTile(
            index: 3,
            icon: Icons.local_fire_department_rounded,
            pro: false,
            proOn: _pro,
            title: 'Freefire',
            sub: 'Guild Glory, Like and Level Up',
            colors: const [Color(0xFFFF8A1F), Color(0xFFD93A0B)],
            onTap: () => _openPage(const FreefireScreen()),
          ),
        ),
      ]),
    ];
  }

  void _proOnly() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('proOnlyBots'))));
    _openBuy();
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
  final VoidCallback onTap;
  const _BotTile({required this.index, required this.icon, required this.title, required this.sub, required this.colors, required this.onTap, this.locked = false, this.pro = false, this.proOn = false});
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
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: widget.colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [BoxShadow(color: widget.colors.last.withAlpha(70), blurRadius: 18, offset: const Offset(0, 8))],
                ),
                child: Stack(children: [
                  Positioned(
                    right: -26,
                    bottom: -26,
                    child: Icon(widget.icon, size: 110, color: Colors.white.withAlpha(30)),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(color: Colors.white.withAlpha(48), shape: BoxShape.circle),
                        child: Icon(widget.icon, color: Colors.white, size: 25),
                      ),
                      const Spacer(),
                      if (widget.locked || widget.pro) ProBadge(color: widget.colors.last, proOn: widget.proOn),
                    ]),
                    const Spacer(),
                    Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(widget.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.25)),
                  ]),
                ]),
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
