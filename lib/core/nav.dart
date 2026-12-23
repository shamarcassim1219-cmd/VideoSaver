import 'package:flutter/material.dart';

import '../screens/blocked_screen.dart';
import 'remote.dart';
import 'theme.dart';

final navKey = GlobalKey<NavigatorState>();

/// Which main tab is on screen: 'home', 'downloads', 'bots' or 'settings'. Set by Shell. Hidden tabs stay alive
/// (IndexedStack), so anything periodic inside a tab must pause itself unless it is the active one.
final ValueNotifier<String> activeTab = ValueNotifier<String>('home');

/// Builds the start screen (set by main.dart), used to start over after a block screen.
Widget Function()? gateBuilder;

/// true while the "stopped", "blocked" or "update" page covers the app.
bool appBlocked = false;

void restartApp() {
  appBlocked = false;
  final g = gateBuilder;
  if (g == null) return;
  navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => g()), (_) => false);
}

/// Shows the full-screen block: app stopped by the admin, phone banned, or too old.
void blockApp(BlockKind kind, {String message = ''}) {
  appBlocked = true;
  Remote.I.stopPolling();
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => BlockedScreen(kind: kind, message: message, onRetry: restartApp)),
    (_) => false,
  );
}

/// Dark green circle with white "Z".
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 56});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: VC.logo, shape: BoxShape.circle),
        child: Text('Z',
            style: TextStyle(color: Colors.white, fontSize: size * 0.36, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1)),
      );
}

/// Ask the tab bar to open a tab ('home', 'downloads', 'bots', 'settings').
final ValueNotifier<String?> tabRequest = ValueNotifier(null);
