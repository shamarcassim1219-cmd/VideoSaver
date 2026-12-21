
import 'dart:math' as math;

import 'core/christmas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/downloads.dart';
import 'core/account_api.dart';
import 'core/bot_api.dart';
import 'core/config.dart';
import 'core/lang.dart';
import 'core/native.dart';
import 'core/nav.dart';
import 'core/remote.dart';
import 'core/theme.dart';
import 'screens/auth_screen.dart';
import 'screens/blocked_screen.dart';
import 'screens/offline_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.I.init();
  await ThemeCtl.I.init();
  await AccountApi.I.init();
  await BotApi.I.init();
  await Downloads.I.init();
  gateBuilder = () => const Gate();
  runApp(const ZanebotApp());
}

class ZanebotApp extends StatelessWidget {
  const ZanebotApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, ThemeCtl.I]),
        builder: (context, _) => MaterialApp(
          title: Config.appName,
          debugShowCheckedModeBanner: false,
          navigatorKey: navKey,
          theme: appTheme(),
          // everything a bit smaller than the phone's default text size (still follows the user's size setting)
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            final narrow = mq.size.shortestSide < 350 ? 0.93 : 1.0; // very small phones: the text a little smaller too
            final scale = (mq.textScaler.scale(10) / 10).clamp(0.8, 1.3) * 0.88 * narrow;
            // Tablets, folds and landscape: one column in the middle, not stretched over the whole width.
            final w = math.min(mq.size.width - mq.padding.horizontal, 640.0);
            // Newer Android draws the app behind the phone's own buttons at the bottom: keep everything above them.
            final low = mq.padding.bottom;
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear(scale),
                size: Size(w, mq.size.height - low),
                padding: mq.padding.copyWith(left: 0, right: 0, bottom: 0),
                viewPadding: mq.viewPadding.copyWith(left: 0, right: 0, bottom: 0),
              ),
              child: ColoredBox(
                color: VC.bg,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(mq.padding.left, 0, mq.padding.right, low),
                  child: Center(child: SizedBox(width: w, child: SnowLayer(child: child!))),
                ),
              ),
            );
          },
          home: const Gate(),
        ),
      );
}

/// Swaps the whole navigator stack for [w]. Top-level (not a State method) on purpose: it is
/// also handed out as a long-lived onDone/onRetry callback (AuthScreen holds this for when
/// login finishes, which can be minutes later and several screens deep — SignupOtpScreen,
/// ForgotPasswordScreen). Gate itself is replaced the moment it first calls this, so a
/// State.mounted guard on Gate would make every later call through that same callback a silent
/// no-op: login/signup/reset would "complete" with nothing visibly happening and the person left
/// stuck on the login screen. navKey is a global key, independent of any one State's lifecycle,
/// so no mounted check is needed here (blockApp/restartApp in core/nav.dart use the same pattern).
void _replaceRoute(Widget w) {
  navKey.currentState?.pushAndRemoveUntil(
    PageRouteBuilder(
      pageBuilder: (_, __, ___) => w,
      transitionDuration: const Duration(milliseconds: 350),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
    ),
    (_) => false,
  );
}

/// No license key any more: the app opens straight away, unless the admin stopped it, banned this phone,
/// or this version is too old.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  final DateTime _t0 = DateTime.now();

  /// Let the opening animation play out (about 2.6 s in total) before leaving this screen.
  Future<void> _hold() async {
    final left = 2600 - DateTime.now().difference(_t0).inMilliseconds;
    if (left > 0) await Future.delayed(Duration(milliseconds: left));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _decide());
  }

  Future<void> _decide() async {
    if (!await Native.isOnline()) {
      _replaceRoute(OfflineScreen(onRetry: () => _replaceRoute(const Gate())));
      return;
    }
    await Remote.I.refresh();
    final rem = Remote.I;
    if (rem.banned) return blockApp(BlockKind.banned);
    if (rem.stop) return blockApp(BlockKind.stopped, message: rem.stopMsg);
    if (rem.minVersion > 0 && await Native.versionCode() < rem.minVersion) return blockApp(BlockKind.update);
    await _hold();
    if (!AccountApi.I.loggedIn) {
      _replaceRoute(AuthScreen(onDone: () => _replaceRoute(const Shell())));
      return;
    }
    // Nothing runs in the phone's background: the bot and the downloads live on the VPS.
    // This also removes the always-on notification an older version may have left behind.
    Native.stopRunning();
    _replaceRoute(const Shell());
  }

  @override
  Widget build(BuildContext context) => const SplashScreen();
}

