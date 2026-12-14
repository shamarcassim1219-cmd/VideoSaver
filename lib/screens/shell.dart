import 'package:flutter/material.dart';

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
    Remote.I.startPolling();
    Ads.I.sync();
    // new version? (also opened from the update notification)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      appUpdater.check(context, force: true);
      _checkClip();
    });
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
      appUpdater.check(context);
      _checkClip();
    } else if (s == AppLifecycleState.paused) {
      Remote.I.stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Remote.I.removeListener(_onRemote);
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
            Container(
            decoration: const BoxDecoration(color: VC.card, border: Border(top: BorderSide(color: VC.line))),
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
          ]),
        );
      });
}
