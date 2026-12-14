import 'package:flutter/material.dart';

import '../screens/login_screen.dart';
import 'license.dart';
import 'theme.dart';

final navKey = GlobalKey<NavigatorState>();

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
