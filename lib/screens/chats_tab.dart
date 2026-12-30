import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/account_api.dart';
import '../core/account_circle.dart';
import '../core/accounts.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import '../core/wa_push.dart';
import 'buy_screen.dart';
import 'tg_account.dart';
import 'tools_pages.dart';

/// Chats: WhatsApp, with every function. The name on top changes it to Telegram.
class ChatsTab extends StatefulWidget {
  const ChatsTab({super.key});
  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  String _app = 'wa';

  @override
  void initState() {
    super.initState();
    chatsApp.addListener(_asked);
    activeTab.addListener(_seen);
    Accounts.switched.addListener(_other);
    SharedPreferences.getInstance().then((p) {
      if (mounted && chatsApp.value == null) setState(() => _app = chatsNow.value = p.getString('chatsApp') ?? 'wa');
    });
    _asked();
  }

  @override
  void dispose() {
    chatsApp.removeListener(_asked);
    activeTab.removeListener(_seen);
    Accounts.switched.removeListener(_other);
    super.dispose();
  }

  // another account on the screen: its chats, its counts, its notifications
  void _other() {
    TgAccountPage.forget();
    TgAccountPage.count();
    ChatsPage.count();
    unawaited(WaPush.I.sync());
    if (mounted) setState(() {});
  }

  void _asked() {
    final a = chatsApp.value;
    if (a == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => chatsApp.value = null);
    _set(a);
  }

  // a number may have been linked or taken off since
  void _seen() {
    if (mounted && activeTab.value == 'chats') setState(() {});
  }

  void _set(String a) {
    if (mounted) setState(() => _app = a);
    chatsNow.value = a;
    SharedPreferences.getInstance().then((p) => p.setString('chatsApp', a));
  }

  static const _apps = [('wa', 'WhatsApp', Icons.chat_rounded, Color(0xFF22B84A)), ('tg', 'Telegram', Icons.send_rounded, Color(0xFF1F95E8))];

  final _at = GlobalKey();

  /// The menu drops down from the name.
  Future<void> _pick() async {
    final box = _at.currentContext?.findRenderObject() as RenderBox?, all = Navigator.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || all == null) return;
    final from = box.localToGlobal(Offset(0, box.size.height), ancestor: all);
    final k = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: const Color(0x73000000),
      transitionDuration: const Duration(milliseconds: 220),
      useRootNavigator: false,
      transitionBuilder: (_, a, __, c) {
        final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
        return FadeTransition(opacity: t, child: ScaleTransition(alignment: const Alignment(-.8, -1), scale: Tween(begin: .92, end: 1.0).animate(t), child: c));
      },
      pageBuilder: (c, _, __) => Stack(children: [
        Positioned(
          left: math.max(12, from.dx - 6),
          top: from.dy + 8,
          width: 290,
          child: Material(
            color: VC.dialog,
            elevation: 18,
            shadowColor: Colors.black,
            borderRadius: BorderRadius.circular(30),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final (k, n, i, color) in _apps)
                  Material(
                    color: k == _app ? VC.soft : Colors.transparent,
                    borderRadius: BorderRadius.circular(23),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(c, k),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                        child: Row(children: [
                          AppIcon(i, color, size: 46, fill: k == _app),
                          const SizedBox(width: 14),
                          Expanded(child: Text(n, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: VC.text))),
                          if (k == 'wa')
                            ValueListenableBuilder<int>(valueListenable: ChatsPage.unread, builder: (_, u, __) => u > 0 && k != _app ? CountDot(u, size: 22) : const SizedBox())
                          else
                            ValueListenableBuilder<int>(valueListenable: TgAccountPage.unread, builder: (_, u, __) => u > 0 && k != _app ? CountDot(u, size: 22) : const SizedBox()),
                          if (k == _app) Icon(Icons.check_circle_rounded, color: VC.green, size: 26),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
    if (k != null) _set(k);
  }

  Widget get _title => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pick,
          child: Row(key: _at, mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_app == 'wa' ? 'WhatsApp' : 'Telegram', style: TextStyle(fontSize: 32, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -1, color: VC.text)))),
            const SizedBox(width: 9),
            Container(width: 34, height: 34, decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle), child: Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: VC.icon)),
          ]),
        ),
      );

  /// Straight to the packages that have Telegram, with no window in between.
  Future<void> _upgradeTg() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen(feature: 'tg')));
    await BotApi.I.refreshDevicePro();
    if (mounted) setState(() {});
  }

  /// Takes the Telegram account out of the app (works without Pro too).
  Future<void> _tgOut() async {
    try {
      await BotApi.I.tgu('logout');
      await ChatKeep.drop('tg${BotApi.I.tguToken.split('.').first}');
      await BotApi.I.clearTgu();
    } catch (_) {} // the server still has the login: keep it, so it can be tried again
    if (mounted) setState(() {});
  }

  /// Nothing to show yet: one button that leads there.
  Widget _start(IconData i, Color color, String text, String button, VoidCallback go, {Widget? more}) => SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 64, child: Padding(padding: const EdgeInsets.only(left: 20, right: 12), child: Row(children: [Expanded(child: Align(alignment: Alignment.centerLeft, child: _title)), AccountCircle(_app, key: ValueKey('c$_app'))]))),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(40, 0, 40, PillNav.space(context)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AppIcon(i, color, size: 92),
                  const SizedBox(height: 20),
                  if (text.isNotEmpty) Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: VC.sub)),
                  SizedBox(width: double.infinity, child: BigButton(button, go)),
                  if (more != null) more,
                ]),
              ),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        if (_app == 'tg') {
          // Telegram needs Pro or a Telegram package, also for an account that was added while it had one
          if (!BotApi.I.canUse('tg') && !AccountApi.I.isPro) {
            return _start(Icons.lock_rounded, const Color(0xFF1F95E8), '', tr('upgradeToPro'), _upgradeTg,
                more: BotApi.I.tguToken.isEmpty ? null : TextButton(onPressed: _tgOut, child: Text(tx('Log out'), style: TextStyle(color: VC.sub))));
          }
          return TgAccountPage(key: ValueKey('tg${Accounts.switched.value}'), title: _title);
        }
        if (!BotApi.I.linked) {
          return _start(Icons.chat_rounded, const Color(0xFF22B84A), '', tr('linkTitle'), () {
            homeOpen.value = 'wa';
            tabRequest.value = 'home';
          });
        }
        return ChatsPage(key: ValueKey('wa${BotApi.I.number}'), embedded: true, title: _title);
      });
}
