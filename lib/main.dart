import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/config.dart';
import 'core/lang.dart';
import 'core/license.dart';
import 'core/native.dart';
import 'core/nav.dart';
import 'core/remote.dart';
import 'screens/blocked_screen.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/offline_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: VC.card,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));
  await License.I.init();
  await Lang.I.init();
  gateBuilder = () => const Gate();
  runApp(const MsBotApp());
}

class MsBotApp extends StatelessWidget {
  const MsBotApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        // the whole app redraws in the new language the moment it is changed
        listenable: Lang.I,
        builder: (context, _) => MaterialApp(
          title: Config.appName,
          debugShowCheckedModeBanner: false,
          navigatorKey: navKey,
          theme: appTheme(),
          home: const Gate(),
        ),
      );
}

/// Decides where the app opens: offline screen, key screen, or the app.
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
    final lic = License.I;
    if (!await Native.isOnline()) {
      _go(OfflineScreen(onRetry: () => _replace(const Gate())));
      return;
    }
    // the admin's switches come first: app stopped, phone banned, app too old
    await Remote.I.refresh();
    final rem = Remote.I;
    if (rem.banned) return blockApp(BlockKind.banned);
    if (rem.stop) return blockApp(BlockKind.stopped, message: rem.stopMsg);
    if (rem.minVersion > 0 && await Native.versionCode() < rem.minVersion) return blockApp(BlockKind.update);

    var st = await lic.status();

    // First start after updating from the old Kotlin app: carry its key over.
    if (st == LicenseStatus.none && lic.savedKey.isEmpty) {
      final old = await Native.oldKey();
      if (old.isNotEmpty && await lic.activate(old) is ActivateOk) st = LicenseStatus.ok;
    }

    if (st == LicenseStatus.stale) {
      st = await lic.activate(null) is ActivateOk ? LicenseStatus.ok : LicenseStatus.none;
    }

    if (st == LicenseStatus.ok) {
      _go(const Shell());
      lic.activate(null); // quiet re-check; the watcher in Shell locks the app if the key died
    } else {
      _go(LoginScreen(expired: st == LicenseStatus.expired));
    }
  }

  void _go(Widget w) {
    if (!mounted) return;
    _replace(w);
  }

  void _replace(Widget w) => navKey.currentState?.pushAndRemoveUntil(
        PageRouteBuilder(pageBuilder: (_, __, ___) => w, transitionDuration: Duration.zero),
        (_) => false,
      );

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: AppLogo(size: 84)),
      );
}

