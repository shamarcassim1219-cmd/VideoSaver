import '../core/christmas.dart';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';

import 'share_image_sheet.dart';

import '../core/ads.dart';
import '../core/app_update.dart';
import '../core/lang.dart';
import '../music/music.dart';
import '../music/music_page.dart';
import '../core/native.dart';
import '../core/nav.dart';
import '../core/remote.dart';
import '../core/theme.dart';
import 'blocked_screen.dart';
import 'gift_claim.dart';
import 'login_ask.dart';
import 'present_screen.dart';
import 'promo_code_screen.dart';
import 'bots_screen.dart';
import 'settings_screen.dart';
import 'support_screen.dart';
import 'wallet_screen.dart';
import 'whats_new.dart';

/// The app: two tabs (Bots, Settings). Follows the admin's switches (app stop, ban, parts turned off) while open.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _tab = 0;
  // tabs are built the first time they are opened (not all four at start-up), then kept alive
  final Set<int> _visited = {0};

  // smooth tab change: the new tab fades in and slides a little from the side it is on (see build)
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);
  int _dir = 1;

  void _go(int i) {
    final changed = i != _tab;
    if (changed) _dir = i > _tab ? 1 : -1;
    setState(() {
      _tab = i;
      _visited.add(i);
    });
    activeTab.value = _tabKey();
    if (changed) _anim.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Remote.I.addListener(_onRemote);
    tabRequest.addListener(_onTab);
    Remote.I.startPolling();
    activeTab.value = _tabKey();
    Ads.I.sync();
    // Update checks no longer run just from opening/resuming the app (that was popping the
    // sheet up too often). They now only show when this launch came from tapping the
    // "update ready" notification (see MainActivity.kt / PushService.kt) or from the
    // Settings > "Check for updates" button. A forced (admin "must update now") block still
    // shows on its own in Gate/_onRemote via BlockedScreen, regardless of this.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      LoginAsks.I.start(Navigator.of(context));
      appUpdater.probe(force: true);
      // used before this start = the app was updated, not newly installed (_joinInvite sets it on the first start)
      final updated = (await SharedPreferences.getInstance()).getBool('inviteChecked') ?? false;
      if (mounted) await askPromoCodeIfNew(context); // a new account: "do you have a promo code?", once
      await _handleRoute();
      await _handleShare();
      _joinInvite();
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) await showWhatsNew(context, updated: updated);
      // December Season Offer card (December only, nothing is given before the tap)
      await Future.delayed(const Duration(milliseconds: 1200));
      if (mounted) await showGiftIfAvailable(context);
      if (mounted) await showPresentIfAvailable(context); // a new phone's promo code
    });
  }

  /// A notification tap tells us where to go (see PushService.kt / DownloadNotifier.kt): the extra "route"
  /// is read once here, on a fresh start and again every time the app comes back to the front.
  Future<void> _handleRoute() async {
    String? r;
    try {
      r = await const MethodChannel('ms/update').invokeMethod<String>('pendingRoute');
    } catch (_) {}
    if (r == null || r.isEmpty || !mounted) return;
    if (r == 'update') {
      appUpdater.check(context, force: true, autoStart: true);
      return;
    }
    // back to the main screen first, so the target is what the person sees
    Navigator.of(context).popUntil((x) => x.isFirst);
    if (r == 'zen' || r.startsWith('zen:')) {
      // messages and people are in Zane Music now
      if (Music.here && !Remote.I.isOff('music')) {
        if (r.startsWith('zen:u:')) {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => PersonLink(r!.substring(6))));
        } else {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => MusicPageHome(tab: 3, open: r!.startsWith('zen:chat:') ? r.substring(4) : '')));
        }
      }
    } else if (r == 'music') {
      if (Music.here && !Remote.I.isOff('music')) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MusicPageHome()));
    } else if (r == 'support') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpChatScreen()));
    } else if (r == 'wallet') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WalletScreen()));
    } else if (const ['home', 'downloads', 'bots', 'settings'].contains(r)) {
      tabRequest.value = (r == 'home' || r == 'downloads') ? 'bots' : r;
    }
  }

  /// A link or photo shared to Zanebot from another app (Android share sheet).
  Future<void> _handleShare() async {
    Map<String, String>? sh;
    try {
      sh = await const MethodChannel('ms/update').invokeMapMethod<String, String>('pendingShare');
    } catch (_) {}
    if (sh == null || !mounted) return;
    final kind = sh['kind'] ?? '', value = sh['value'] ?? '';
    Navigator.of(context).popUntil((x) => x.isFirst);
    if (kind == 'image') {
      await showShareImageSheet(context, value);
    }
  }

  /// First start: opened from a friend's invite link? (the link page copies ZANEBOT-INVITE:<code>)
  Future<void> _joinInvite() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('inviteChecked') ?? false) return;
    await Future.delayed(const Duration(milliseconds: 500));
    var code = '';
    try {
      final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      code = RegExp(r'ZANEBOT-INVITE:([A-Z0-9]{6})').firstMatch(t)?.group(1) ?? '';
      if (code.isNotEmpty) await Clipboard.setData(const ClipboardData(text: ''));
    } catch (_) {}
    try {
      await BotApi.I.inviteJoin(code);
      await p.setBool('inviteChecked', true);
    } catch (_) {}
  }

  /// Which tab is showing: 'bots' or 'settings'.
  String _tabKey() {
    final r = Remote.I;
    final keys = [if (!r.isOff('bots')) 'bots', 'settings'];
    return keys[_tab.clamp(0, keys.length - 1)];
  }

  void _onTab() {
    final want = tabRequest.value;
    if (want == null) return;
    tabRequest.value = null;
    final r = Remote.I;
    final keys = [if (!r.isOff('bots')) 'bots', 'settings'];
    final i = keys.indexOf(want);
    if (i >= 0 && mounted) _go(i);
  }

  /// The admin changed something: obey at once.
  Future<void> _onRemote() async {
    final r = Remote.I;
    if (r.banned) return blockApp(BlockKind.banned);
    if (r.stop) return appBlocked ? null : blockApp(BlockKind.stopped, message: r.stopMsg);
    if (r.minVersion > 0 && await Native.versionCode() < r.minVersion) return blockApp(BlockKind.update);
    Ads.I.sync();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Remote.I.refresh();
      Remote.I.startPolling();
      LoginAsks.I.start(Navigator.of(context));
      appUpdater.probe();
      _handleRoute().then((_) => _handleShare());
    } else if (s == AppLifecycleState.paused) {
      LoginAsks.I.stop();
      Remote.I.stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Remote.I.removeListener(_onRemote);
    tabRequest.removeListener(_onTab);
    LoginAsks.I.stop();
    Remote.I.stopPolling();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        // parts the admin turned off are not shown
        final r = Remote.I;
        final tabs = <(Widget, IconData, IconData, String)>[
          if (!r.isOff('bots')) (const BotsScreen(), Icons.smart_toy_outlined, Icons.smart_toy_rounded, tr('tabBots')),
          (const SettingsScreen(), Icons.settings_outlined, Icons.settings_rounded, tr('tabSettings')),
        ];
        final tab = _tab.clamp(0, tabs.length - 1);
        final few = !r.isOff('bots') && tab == 0; // Bots tab: less snow (set after this frame, never while building)
        if (snowFewer.value != few) WidgetsBinding.instance.addPostFrameCallback((_) => snowFewer.value = few);
        return Scaffold(
          body: AnimatedBuilder(
            animation: _anim,
            child: IndexedStack(index: tab, children: [
              for (var n = 0; n < tabs.length; n++)
                _visited.contains(n) || n == tab ? RepaintBoundary(child: tabs[n].$1) : const SizedBox.shrink(),
            ]),
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_anim.value);
              if (t >= 1) return child!; // finished: no extra layers at all
              return Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(_dir * 28.0 * (1 - t), 0), child: child),
              );
            },
          ),
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
            const AdBanner(),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: ValueListenableBuilder<Map<String, dynamic>?>(
                  valueListenable: appUpdater.available,
                  builder: (_, upd, __) => _PillNav(
                  selected: tab,
                  dotAt: upd == null ? -1 : tabs.length - 1, // Settings holds the update banner
                  items: [for (final t in tabs) (t.$2, t.$3, t.$4)],
                  onSelect: _go,
                  ),
                ),
              ),
            ),
          ]),
        );
      });
}


/// Floating pill navigation (Green Hero style): the open tab is a green chip with its name, the others are icons only.
class _PillNav extends StatelessWidget {
  final int selected;
  final List<(IconData, IconData, String)> items; // icon, selected icon, label
  final ValueChanged<int> onSelect;
  final int dotAt; // tab index that shows a red dot, or -1
  const _PillNav({required this.selected, required this.items, required this.onSelect, this.dotAt = -1});

  @override
  Widget build(BuildContext context) {
    final bg = VC.dark ? const Color(0xFF1A231E) : VC.logo;
    final chipFg = VC.dark ? VC.bg : Colors.white;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(32),
        border: VC.dark ? Border.all(color: VC.line) : null,
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 90 : 50), blurRadius: 22, offset: const Offset(0, 8))],
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        for (var i = 0; i < items.length; i++)
          Tooltip(
            message: items[i].$3,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => onSelect(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 46,
                constraints: const BoxConstraints(minWidth: 46),
                padding: EdgeInsets.symmetric(horizontal: i == selected ? 16 : 11),
                decoration: BoxDecoration(color: i == selected ? VC.green : Colors.transparent, borderRadius: BorderRadius.circular(24)),
                child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Stack(clipBehavior: Clip.none, children: [
                    Icon(i == selected ? items[i].$2 : items[i].$1, size: 22, color: i == selected ? chipFg : const Color(0xFFC9D6CE)),
                    if (i == dotAt)
                      Positioned(
                        right: -3,
                        top: -3,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: const Color(0xFFFF3B30), shape: BoxShape.circle, border: Border.all(color: bg, width: 1.6)),
                        ),
                      ),
                  ]),
                  if (i == selected) ...[
                    const SizedBox(width: 8),
                    Text(items[i].$3, style: TextStyle(color: chipFg, fontSize: 13, fontWeight: FontWeight.w700)),
                  ],
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
