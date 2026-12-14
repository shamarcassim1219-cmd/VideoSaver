import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/license.dart';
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
    _watch();
  }

  void _watch() => License.I.startWatching(() => lockApp(expired: true));

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      if (License.I.expiredNow) {
        lockApp(expired: true);
        return;
      }
      _watch();
      License.I.activate(null);
    } else if (s == AppLifecycleState.paused) {
      License.I.stopWatching();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    License.I.stopWatching();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) => Scaffold(
        body: IndexedStack(index: _tab, children: const [
          HomeScreen(),
          DownloadsScreen(),
          BotsScreen(),
          SettingsScreen(),
        ]),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(color: VC.card, border: Border(top: BorderSide(color: VC.line))),
          child: NavigationBar(
            backgroundColor: VC.card,
            surfaceTintColor: Colors.transparent,
            indicatorColor: VC.greenSoft,
            height: 66,
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded, color: VC.green), label: tr('tabHome')),
              NavigationDestination(icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download_rounded, color: VC.green), label: tr('tabDownloads')),
              NavigationDestination(icon: Icon(Icons.smart_toy_outlined), selectedIcon: Icon(Icons.smart_toy_rounded, color: VC.green), label: tr('tabBots')),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded, color: VC.green), label: tr('tabSettings')),
            ],
          ),
        ),
      ));
}
