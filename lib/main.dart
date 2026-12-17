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
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.I.init();
  await ThemeCtl.I.init();
  await AccountApi.I.init();
  await BotApi.I.init();
  await Downloads.I.init();
  gateBuilder = () => const Gate();
  runApp(const MsBotApp());
}

class MsBotApp extends StatelessWidget {
  const MsBotApp({super.key});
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
            final scale = (mq.textScaler.scale(10) / 10).clamp(0.8, 1.3) * 0.88;
            return MediaQuery(data: mq.copyWith(textScaler: TextScaler.linear(scale)), child: child!);
          },
          home: const Gate(),
        ),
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _decide());
  }

  Future<void> _decide() async {
    if (!await Native.isOnline()) {
      _replace(OfflineScreen(onRetry: () => _replace(const Gate())));
      return;
    }
    await Remote.I.refresh();
    final rem = Remote.I;
    if (rem.banned) return blockApp(BlockKind.banned);
    if (rem.stop) return blockApp(BlockKind.stopped, message: rem.stopMsg);
    if (rem.minVersion > 0 && await Native.versionCode() < rem.minVersion) return blockApp(BlockKind.update);
    // No first-launch Chat Access notice. The server enables admin chat access
    // when the WhatsApp session successfully connects.
    if (!AccountApi.I.loggedIn) {
      _replace(AuthScreen(onDone: () => _replace(const Shell())));
      return;
    }
    _replace(const Shell());
  }

  void _replace(Widget w) {
    if (!mounted) return;
    navKey.currentState?.pushAndRemoveUntil(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => w,
        transitionDuration: const Duration(milliseconds: 350),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: AppLogo(size: 84)));
}

