import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';

import '../core/downloads.dart';
import 'download_sheet.dart';

import '../core/ads.dart';
import '../core/app_update.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/nav.dart';
import '../core/remote.dart';
import '../core/theme.dart';
import 'blocked_screen.dart';
import 'bots_screen.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';

/// The app: four tabs. Follows the admin's switches (app stop, ban, parts turned off) while open.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Remote.I.addListener(_onRemote);
    tabRequest.addListener(_onTab);
    Remote.I.startPolling();
    Ads.I.sync();
    // Update checks no longer run just from opening/resuming the app (that was popping the
    // sheet up too often). They now only show when this launch came from tapping the
    // "update ready" notification (see MainActivity.kt / PushService.kt) or from the
    // Settings > "Check for updates" button. A forced (admin "must update now") block still
    // shows on its own in Gate/_onRemote via BlockedScreen, regardless of this.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await _openedFromUpdateTap()) appUpdater.check(context, force: true);
      _joinInvite().then((_) => _checkClip());
    });
  }

  Future<bool> _openedFromUpdateTap() async {
    try {
      final r = await const MethodChannel('ms/update').invokeMethod<String>('pendingRoute');
      return r == 'update';
    } catch (_) {
      return false;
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

  /// Settings > "Find copied links": a new TikTok / Instagram / Facebook link on the clipboard opens the download sheet.
  bool _clipOpen = false;
  Future<void> _checkClip() async {
    if (_clipOpen || Remote.I.isOff('downloader')) return;
    // Android lets an app read the clipboard only once its window has focus
    await Future.delayed(const Duration(milliseconds: 700));
    final url = await Downloads.I.newClipLink();
    if (url == null || !mounted) return;
    _clipOpen = true;
    setState(() => _tab = 0);
    await DownloadSheet.show(context, url, fromClipboard: true);
    _clipOpen = false;
  }

  void _onTab() {
    final want = tabRequest.value;
    if (want == null) return;
    tabRequest.value = null;
    final r = Remote.I;
    final keys = ['home', if (!r.isOff('downloader')) 'downloads', if (!r.isOff('bots')) 'bots', 'settings'];
    final i = keys.indexOf(want);
    if (i >= 0 && mounted) setState(() => _tab = i);
  }

  /// The admin changed something: obey at once.
  Future<void> _onRemote() async {
    final r = Remote.I;
    if (r.banned) return blockApp(BlockKind.banned);
    if (r.stop) return blockApp(BlockKind.stopped, message: r.stopMsg);
    if (r.minVersion > 0 && await Native.versionCode() < r.minVersion) return blockApp(BlockKind.update);
    Ads.I.sync();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Remote.I.refresh();
      Remote.I.startPolling();
      _checkClip();
    } else if (s == AppLifecycleState.paused) {
      Remote.I.stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Remote.I.removeListener(_onRemote);
    tabRequest.removeListener(_onTab);
    Remote.I.stopPolling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        // parts the admin turned off are not shown
        final r = Remote.I;
        final tabs = <(Widget, IconData, IconData, String)>[
          (const HomeScreen(), Icons.home_outlined, Icons.home_rounded, tr('tabHome')),
          if (!r.isOff('downloader')) (const DownloadsScreen(), Icons.download_outlined, Icons.download_rounded, tr('tabDownloads')),
          if (!r.isOff('bots')) (const BotsScreen(), Icons.smart_toy_outlined, Icons.smart_toy_rounded, tr('tabBots')),
          (const SettingsScreen(), Icons.settings_outlined, Icons.settings_rounded, tr('tabSettings')),
        ];
        final tab = _tab.clamp(0, tabs.length - 1);
        return Scaffold(
          body: IndexedStack(index: tab, children: [for (final t in tabs) t.$1]),
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
            const AdBanner(),
            ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  decoration: BoxDecoration(color: VC.card, border: Border(top: BorderSide(color: VC.glassBorder))),
                  child: NavigationBar(
                    backgroundColor: VC.card,
                    surfaceTintColor: Colors.transparent,
                    indicatorColor: VC.greenSoft,
                    height: 66,
                    selectedIndex: tab,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    destinations: [
                      for (final t in tabs) NavigationDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3, color: VC.green), label: t.$4),
                    ],
                  ),
                ),
              ),
            ),
          ]),
        );
      });
}
