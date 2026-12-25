import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/packages.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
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
    SharedPreferences.getInstance().then((p) {
      if (mounted && chatsApp.value == null) setState(() => _app = p.getString('chatsApp') ?? 'wa');
    });
    _asked();
  }

  @override
  void dispose() {
    chatsApp.removeListener(_asked);
    activeTab.removeListener(_seen);
    super.dispose();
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
    SharedPreferences.getInstance().then((p) => p.setString('chatsApp', a));
  }

  static const _apps = [('wa', 'WhatsApp', Icons.chat_rounded, Color(0xFF22B84A)), ('tg', 'Telegram', Icons.send_rounded, Color(0xFF1F95E8))];

  void _pick() => cardSheet<void>(
        context,
        (c) => Column(children: [
          for (final (k, n, i, color) in _apps)
            InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                Navigator.pop(c);
                _set(k);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                child: Row(children: [
                  AppIcon(i, color, size: 44),
                  const SizedBox(width: 15),
                  Expanded(child: Text(n, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: VC.text))),
                  if (k == _app) Icon(Icons.check_rounded, color: VC.green, size: 28),
                ]),
              ),
            ),
        ]),
      );

  Widget get _title => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pick,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_app == 'wa' ? 'WhatsApp' : 'Telegram', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -.9, color: VC.text)))),
            const SizedBox(width: 3),
            Padding(padding: const EdgeInsets.only(top: 5), child: Icon(Icons.keyboard_arrow_down_rounded, size: 32, color: VC.sub)),
          ]),
        ),
      );

  /// Nothing to show yet: one button that leads there.
  Widget _start(IconData i, Color color, String text, String button, VoidCallback go) => SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 64, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Align(alignment: Alignment.centerLeft, child: _title))),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(40, 0, 40, PillNav.space(context)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AppIcon(i, color, size: 92),
                  const SizedBox(height: 20),
                  if (text.isNotEmpty) Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: VC.sub)),
                  SizedBox(width: double.infinity, child: BigButton(button, go)),
                ]),
              ),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        if (_app == 'tg') {
          final open = BotApi.I.tguToken.isNotEmpty || BotApi.I.canUse('tg') || AccountApi.I.isPro;
          if (!open) return _start(Icons.send_rounded, const Color(0xFF1F95E8), '', tx('Open Telegram'), () => openIfAllowed(context, 'tg', () => mounted ? setState(() {}) : null));
          return TgAccountPage(key: ValueKey('tg${BotApi.I.tguToken.isEmpty}'), title: _title);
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
