import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'bot_pages.dart';
import 'support_screen.dart';
import 'tools_pages.dart';
import 'buy_screen.dart';
import 'telegram_add.dart';
import 'telegram_manage.dart';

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
  // Add-bot entry: WhatsApp (0) or Telegram (1) — a nicer two-tab picker; the WhatsApp
  // linking logic below is unchanged, this just gives it its own tab.
  int _addTab = 0;
  bool _resetting = false;
  Map<String, dynamic>? _check;
  Timer? _checkT;
  final _num = TextEditingController(text: BotApi.I.pendingNumber);
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // the cached account tier can be stale (e.g. the ZEN TEAM just changed it from the admin panel)
    AccountApi.I.refreshMe().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
    if (BotApi.I.linked) {
      _refresh();
    } else if (_num.text.isNotEmpty) {
      _numChanged(_num.text);
    }
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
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
    _num.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final s = await BotApi.I.status();
      if (s['newToken'] != null) await BotApi.I.saveLogin(BotApi.I.number, s['newToken'].toString());
      if (!mounted) return;
      setState(() {
        _st = s;
        _err = null;
        if (s['status'] == 'connected') _code = null;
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
    if (!_agree) return _toast(context, tr('agreeTerms'));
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
      setState(() => _code = r['code']?.toString());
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

  /// Frees this phone from the old number stuck in [device_used] so a different one can be linked.
  /// Capped on the server (3 uses); once that runs out, Help Chat is the only way forward.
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
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen()));
    if (BotApi.I.linked) _refresh();
  }

  Future<void> _unlink() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.card,
        title: Text(tr('unlinkQ')),
        content: Text(tr('unlinkBody')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              style: TextButton.styleFrom(foregroundColor: VC.red),
              child: Text(tr('unlink'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    // wait for the server: the bot is gone from the app only when it is gone there too
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: VC.card,
          content: Row(children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.green)),
            const SizedBox(width: 16),
            Expanded(child: Text(tr('unlinking'))),
          ]),
        ),
      ),
    );
    var msg = '';
    var done = false;
    try {
      final whatsapp = await BotApi.I.logout();
      done = true;
      msg = tr(whatsapp ? 'unlinkDone' : 'unlinkManual');
    } on BotError catch (e) {
      msg = '${tr('unlinkFailed')} ${e.message}';
    } catch (_) {
      msg = tr('unlinkFailed');
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (done) {
      setState(() {
        _st = null;
        _code = null;
      });
    }
    _toast(context, msg);
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => SafeArea(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
              Row(children: [
                Expanded(child: Text(tr('tabBots'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800))),
                const ThemeModeToggle(),
              ]),
              const SizedBox(height: 16),
              if (!BotApi.I.linked) ..._addBotView() else if (_code != null && _st?['status'] != 'connected') ..._codeView() else ..._statusView(),
            ]),
          ),
        ),
      );

  /// Pro for the linked bot: the server's answer (number plan or account), else the cached account.
  bool get _pro => _st?['pro'] is bool ? _st!['pro'] as bool : AccountApi.I.isPro;

  /// The not-yet-linked entry point: a WhatsApp / Telegram tab picker, then that tab's card.
  /// Same WhatsApp linking logic as before (_linkView), just given its own tab.
  List<Widget> _addBotView() {
    final isPro = AccountApi.I.isPro;
    Widget tab(int i, IconData icon, Color color, String label, {bool locked = false}) => Expanded(
          child: Material(
            color: _addTab == i ? color.withAlpha(30) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: locked
                  ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen()))
                  : () => setState(() => _addTab = i),
              child: Opacity(
                opacity: locked ? 0.55 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Column(children: [
                      Icon(icon, color: _addTab == i ? color : VC.sub, size: 22),
                      const SizedBox(height: 4),
                      Text(label, style: TextStyle(color: _addTab == i ? color : VC.sub, fontWeight: FontWeight.w700, fontSize: 12.5)),
                    ]),
                    if (locked)
                      Positioned(
                        top: -2,
                        right: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(6)),
                          child: const Text('PRO', style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800)),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        );
    return [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          tab(0, Icons.chat_rounded, VC.green, tr('tgTabWhatsApp')),
          tab(1, Icons.send_rounded, const Color(0xFF229ED9), tr('tgTabTelegram'), locked: !isPro),
        ]),
      ),
      const SizedBox(height: 14),
      if (_addTab == 0 || !isPro) ..._linkView() else const TelegramAddCard(embedded: true),
    ];
  }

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
                    Expanded(child: Text(tr('agreeTerms'), style: const TextStyle(fontSize: 12.5))),
                  ]),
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
                            : OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpChatScreen())),
                                icon: const Icon(Icons.support_agent_rounded, size: 18),
                                label: Text(tr('getSupport')),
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
                ? 'ZEN TEAM'
                : tr('planPaid', {'left': leftText(until - now)});
    return [
      VCard(
        child: Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: VC.logo, shape: BoxShape.circle),
            child: const Icon(Icons.chat_rounded, color: Colors.white),
          ),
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
          const SizedBox(width: 8),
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
            GreenButton(tr('buyPlan'), onPressed: _openBuy),
          ]),
        )
      else
        const SizedBox.shrink(),
      if (!active) const SizedBox(height: 8),

      // WhatsApp flow: this number's bot settings, grouped in one glass box under the WhatsApp icon.
      _flowHeader(Icons.chat_rounded, VC.green, VC.greenSoft, 'WhatsApp'),
      const SizedBox(height: 8),
      VCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          _bigRow(Icons.bolt_rounded, tr('automatic'), tr('autoSub'), () => _openPage(const AutomaticPage())),
          Divider(height: 1, indent: 66, color: VC.rowLine),
          _bigRow(Icons.handyman_rounded, tr('tools'), tr('toolsSub'), () => _openPage(const ToolsPage())),
          Divider(height: 1, indent: 66, color: VC.rowLine),
          _bigRow(Icons.terminal_rounded, tr('commands'), tr('cmdSub'), () => _openPage(const CommandsPage())),
        ]),
      ),

      const SizedBox(height: 20),

      // Telegram flow: its own box under the Telegram icon (locked behind Pro until added).
      _flowHeader(Icons.send_rounded, const Color(0xFF229ED9), const Color(0xFFD6EAF8), 'Telegram'),
      const SizedBox(height: 8),
      Opacity(
        opacity: _pro ? 1 : 0.55,
        child: VCard(
          padding: EdgeInsets.zero,
          child: _bigRow(
            Icons.send_rounded,
            BotApi.I.tgLinked ? 'Telegram bot' : tr('tgAddTitle'),
            BotApi.I.tgLinked ? 'Settings, chats and commands' : '',
            () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => !_pro ? const BuyScreen() : BotApi.I.tgLinked ? const TelegramManagePage() : const TelegramAddCard()));
              if (mounted) setState(() {});
            },
            badge: _pro ? null : 'PRO',
            iconBg: const Color(0xFFD6EAF8),
            iconFg: const Color(0xFF229ED9),
          ),
        ),
      ),

      const SizedBox(height: 18),
      TextButton(onPressed: _unlink, style: TextButton.styleFrom(foregroundColor: VC.red), child: Text(tr('unlink'))),
    ];
  }

  void _openPage(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  /// Small platform header: icon bubble + label, above a grouped glass box of that platform's settings.
  Widget _flowHeader(IconData icon, Color fg, Color bg, String label) => Row(children: [
        IconBubble(icon, size: 26, bg: bg, fg: fg),
        const SizedBox(width: 8),
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
      ]);

  Widget _bigRow(IconData icon, String title, String sub, VoidCallback? onTap, {String? badge, Color? iconBg, Color? iconFg}) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap ?? () => _toast(context, tr('soonBotPages')),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              IconBubble(icon, size: 40, bg: iconBg, fg: iconFg),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12, color: VC.sub)),
                ]),
              ),
              if (badge != null)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(6)),
                  child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800)),
                ),
              Icon(Icons.chevron_right_rounded, color: VC.chevron),
            ]),
          ),
        ),
      );
}
