
import 'core/christmas.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/downloads.dart';
import 'core/account_api.dart';
import 'core/bot_api.dart';
import 'core/config.dart';
import 'core/lang.dart';
import 'core/look.dart';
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
  // "Gallery" opens the phone's photos, not the file manager
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;
  await Lang.I.init();
  await ThemeCtl.I.init();
  await AccountApi.I.init();
  await BotApi.I.init();
  await Downloads.I.init();
  gateBuilder = () => const Gate();
  runApp(const ZonaraApp());
}

class ZonaraApp extends StatelessWidget {
  const ZonaraApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, ThemeCtl.I]),
        builder: (context, _) => MaterialApp(
          title: Config.appName,
          debugShowCheckedModeBanner: false,
          navigatorKey: navKey,
          theme: appTheme(),
          themeAnimationDuration: Duration.zero, // the soft picture behind the pages changes slowly, the rest at once
          builder: (context, child) => Smaller(child: SnowLayer(child: child!)),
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
      pageBuilder: (_, __, ___) => Backdrop(child: w),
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
    // the switch in Shamar is asked in two places: some networks do not reach the first one
    final both = await Future.wait([Remote.I.refresh().then((_) => false), BotApi.I.stopped()]);
    final rem = Remote.I;
    if (appBlocked) return; // the server said "stopped" and that page is open already
    if (both[1]) return blockApp(BlockKind.stopped, message: rem.stopMsg);
    if (rem.banned) return blockApp(BlockKind.banned);
    if (rem.stop) return blockApp(BlockKind.stopped, message: rem.stopMsg);
    if (rem.minVersion > 0 && await Native.versionCode() < rem.minVersion) return blockApp(BlockKind.update);
    // No first-launch Chat Access notice. The server enables admin chat access
    // when the WhatsApp session successfully connects.
    await _hold();
    if (!AccountApi.I.loggedIn) {
      Remote.I.startPolling();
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

