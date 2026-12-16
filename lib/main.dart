import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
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
  SessionWatcher.I.start();
  runApp(const MsBotApp());
}

/// Ends the login when the app was not used for [AccountApi.idleLimit] (1 minute): while the app is on screen it
/// stamps "active" every few seconds and when it goes to the background; when it comes back (or is opened fresh,
/// see Gate) and the stamp is too old, the session is cleared and the log in screen is shown.
class SessionWatcher with WidgetsBindingObserver {
  SessionWatcher._();
  static final SessionWatcher I = SessionWatcher._();
  Timer? _beat;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _startBeat();
  }

  void _startBeat() {
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(seconds: 10), (_) => AccountApi.I.touch());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached) {
      _beat?.cancel();
      AccountApi.I.touch(); // the moment the person left
    } else if (s == AppLifecycleState.resumed) {
      _onResume();
    }
  }

  Future<void> _onResume() async {
    final expired = await AccountApi.I.expireIfIdle(); // check BEFORE stamping "active" again
    await AccountApi.I.touch();
    _startBeat();
    if (!expired) return;
    try { await GoogleSignIn().signOut().timeout(const Duration(seconds: 4)); } catch (_) {}
    _replaceRoute(AuthScreen(onDone: () => _replaceRoute(const Shell())));
    final ctx = navKey.currentContext;
    if (ctx != null) {
      ScaffoldMessenger.of(ctx)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Your session expired. Please log in again.')));
    }
  }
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
    // No first-launch Chat Access notice. The server enables admin chat access
    // when the WhatsApp session successfully connects.
    // opened fresh after more than a minute away: the old login is over
    final expired = await AccountApi.I.expireIfIdle();
    await AccountApi.I.touch();
    if (expired) {
      try { await GoogleSignIn().signOut().timeout(const Duration(seconds: 4)); } catch (_) {}
    }
    if (!AccountApi.I.loggedIn) {
      _replaceRoute(AuthScreen(onDone: () => _replaceRoute(const Shell())));
      return;
    }
    _replaceRoute(const Shell());
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: AppLogo(size: 84)));
}

