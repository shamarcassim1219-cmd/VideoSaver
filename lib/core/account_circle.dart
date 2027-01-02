import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'accounts.dart';
import 'bot_api.dart';
import 'lang.dart';
import 'nav.dart';
import 'plan_badge.dart';
import 'theme.dart';
import '../screens/buy_screen.dart';

/// The round button in the corner: the account on the screen. It opens the other accounts and the plus.
class AccountCircle extends StatefulWidget {
  final String app; // 'wa' or 'tg'
  const AccountCircle(this.app, {super.key});
  @override
  State<AccountCircle> createState() => _AccountCircleState();
}

class _AccountCircleState extends State<AccountCircle> {
  static final Map<String, int> _unread = {}; // account id -> unread
  Timer? _t;

  List<Acc> get _list => widget.app == 'wa' ? BotApi.I.waList : BotApi.I.tgList;
  String get _now => widget.app == 'wa' ? BotApi.I.number : BotApi.I.tguToken.split('.').first;

  @override
  void initState() {
    super.initState();
    _count();
    _t = Timer.periodic(const Duration(seconds: 30), (_) {
      if (activeTab.value == 'chats') _count();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _count() async {
    for (final a in _list) {
      if (a.id == _now) {
        _unread.remove(a.id);
        continue;
      }
      final n = await BotApi.I.unreadOf(widget.app, a);
      if (!mounted) return;
      _unread[a.id] = n;
    }
    if (mounted) setState(() {});
  }

  Widget _face(Acc? a, double size) {
    final name = a == null ? '' : a.name.isNotEmpty ? a.name : widget.app == 'wa' && a.id.length > 2 ? a.id.substring(a.id.length - 2) : '';
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle),
      child: name.isEmpty
          ? Icon(Icons.person_rounded, size: size * .55, color: VC.icon)
          : Text(widget.app == 'wa' ? name : name.characters.first.toUpperCase(), style: TextStyle(fontSize: size * .36, fontWeight: FontWeight.w700, color: VC.text)),
    );
    if (a == null || widget.app != 'wa') return letter;
    // the photo of the own WhatsApp profile
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: BotApi.I.photoUrl('${a.id}@s.whatsapp.net'),
        cacheKey: 'me-${a.id}',
        httpHeaders: BotApi.I.headersOf(a),
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, __) => letter,
        errorWidget: (_, __, ___) => letter,
      ),
    );
  }

  Widget _dot(int n) => Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: const Color(0xFFFF453A), borderRadius: BorderRadius.circular(9), border: Border.all(color: VC.bg, width: 1.5)),
        child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(fontSize: 10, height: 1, fontWeight: FontWeight.w700, color: Colors.white)),
      );

  Widget _marked(Widget w, int n) => n <= 0 ? w : Stack(clipBehavior: Clip.none, children: [w, Positioned(top: -4, right: -4, child: _dot(n))]);

  /// A second and a third account are in Premium; who has them already keeps them.
  bool _room(List<Acc> l) => l.isEmpty || planKind == 'premium';

  Future<void> _open() async {
    final box = context.findRenderObject() as RenderBox?, all = Navigator.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || all == null) return;
    final at = box.localToGlobal(Offset(box.size.width / 2, box.size.height), ancestor: all);
    final list = _list;
    final k = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: const Color(0x59000000),
      transitionDuration: const Duration(milliseconds: 180),
      useRootNavigator: false,
      transitionBuilder: (_, a, __, c) => FadeTransition(opacity: a, child: c),
      pageBuilder: (c, _, __) => Stack(children: [
        Positioned(
          left: (at.dx - 33).clamp(8.0, all.size.width - 74),
          top: at.dy + 8,
          child: Material(
            color: VC.dialog,
            elevation: 18,
            borderRadius: BorderRadius.circular(33),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 9),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final a in list)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: InkResponse(
                      onTap: () => Navigator.pop(c, a.id),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: a.id == _now ? VC.green : Colors.transparent, width: 2)),
                        child: _marked(_face(a, 40), _unread[a.id] ?? 0),
                      ),
                    ),
                  ),
                if (list.length < Accounts.max)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: IconButton.outlined(tooltip: tx('Add account'), onPressed: () => Navigator.pop(c, '+'), icon: Icon(_room(list) ? Icons.add_rounded : Icons.workspace_premium_rounded, color: _room(list) ? VC.text : const Color(0xFFE2B04A))),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
    if (k == null) return;
    if (k == '+') {
      if (!_room(list)) await BotApi.I.refreshDevicePro().timeout(const Duration(seconds: 4)).catchError((_) {});
      if (!mounted) return;
      if (!_room(list)) {
        await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuyScreen(premium: true)));
        return;
      }
      if (widget.app == 'wa') {
        await BotApi.I.newWa();
        // the number is typed where the first one was
        homeOpen.value = 'wa';
        tabRequest.value = 'home';
      } else {
        await BotApi.I.newTg();
      }
      return;
    }
    final a = list.firstWhere((a) => a.id == k);
    _unread.remove(k);
    widget.app == 'wa' ? await BotApi.I.switchWa(a.id) : await BotApi.I.switchTg(a.token);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (list.isEmpty) return const SizedBox.shrink();
    Acc? now;
    var other = 0;
    for (final a in list) {
      if (a.id == _now) {
        now = a;
      } else {
        other += _unread[a.id] ?? 0;
      }
    }
    return Semantics(
      button: true,
      label: tx('Accounts'),
      child: InkResponse(onTap: _open, child: Padding(padding: const EdgeInsets.all(2), child: _marked(_face(now, 40), other))),
    );
  }
}
