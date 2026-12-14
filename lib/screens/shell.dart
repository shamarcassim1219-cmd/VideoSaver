import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/license.dart';
import '../core/remote.dart';
import '../core/native.dart';
import 'blocked_screen.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'bots_screen.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';

/// The app after login: four tabs. Watches the key every second and locks the app the moment it runs out.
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
    _watch();
  }

  void _watch() {
    License.I.startWatching(_locked);
    Remote.I.startPolling();
  }

  void _locked(String code) {
    switch (code) {
      case 'banned':
        blockApp(BlockKind.banned);
      case 'maintenance':
        blockApp(BlockKind.stopped, message: Remote.I.stopMsg);
      case 'expired':
        lockApp(expired: true);
      default:
        lockApp();
    }
  }

  /// The admin changed something: obey at once.
  Future<void> _onRemote() async {
    final r = Remote.I;
    if (r.banned) return blockApp(BlockKind.banned);
    if (r.stop) return blockApp(BlockKind.stopped, message: r.stopMsg);
    if (r.minVersion > 0 && await Native.versionCode() < r.minVersion) return blockApp(BlockKind.update);
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      if (License.I.expiredNow) {
        lockApp(expired: true);
        return;
      }
      _watch();
      License.I.activate(null);
      Remote.I.refresh();
    } else if (s == AppLifecycleState.paused) {
      License.I.stopWatching();
      Remote.I.stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Remote.I.removeListener(_onRemote);
    Remote.I.stopPolling();
    License.I.stopWatching();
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
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(color: VC.card, border: Border(top: BorderSide(color: VC.line))),
            child: NavigationBar(
              backgroundColor: VC.card,
              surfaceTintColor: Colors.transparent,
              indicatorColor: VC.greenSoft,
              height: 66,
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: [
                for (final t in tabs)
                  NavigationDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3, color: VC.green), label: t.$4),
              ],
            ),
          ),
        );
      });
}
