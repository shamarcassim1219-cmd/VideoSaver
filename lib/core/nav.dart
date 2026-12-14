import 'package:flutter/material.dart';

import '../screens/blocked_screen.dart';
import '../screens/login_screen.dart';
import 'license.dart';
import 'theme.dart';

final navKey = GlobalKey<NavigatorState>();

/// Builds the start screen (set by main.dart), used to start over after a block screen.
Widget Function()? gateBuilder;

void restartApp() {
  final g = gateBuilder;
  if (g == null) return;
  navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => g()), (_) => false);
}

/// Shows the full-screen block: app stopped by the admin, phone banned, or too old.
void blockApp(BlockKind kind, {String message = ''}) {
  License.I.stopWatching();
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => BlockedScreen(kind: kind, message: message, onRetry: restartApp)),
    (_) => false,
  );
}

/// Dark green circle with white "MS".
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 56});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: VC.logo, shape: BoxShape.circle),
        child: Text('MS',
            style: TextStyle(
                color: Colors.white, fontSize: size * 0.36, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1)),
      );
}

/// Opens the key screen from anywhere (key expired, logout).
void lockApp({bool expired = false}) {
  License.I.stopWatching();
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => LoginScreen(expired: expired)),
    (_) => false,
  );
}
