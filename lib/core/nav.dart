import 'package:flutter/material.dart';

import '../screens/blocked_screen.dart';
import 'remote.dart';
import 'z_logo.dart';

final navKey = GlobalKey<NavigatorState>();

/// Which main tab is on screen: 'home', 'chats' or 'settings'. Set by Shell. Hidden tabs stay alive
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

/// The Z of Zanora.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 56});
  @override
  Widget build(BuildContext context) => ZTile(size: size);
}

/// Ask Home to open the tools of an app: 'wa', 'tg' or 'dl'.
final ValueNotifier<String?> homeOpen = ValueNotifier(null);

/// Ask the tab bar to open a tab ('home', 'chats', 'settings').
final ValueNotifier<String?> tabRequest = ValueNotifier(null);

/// Opens the Chats tab with this app: 'wa' or 'tg' (null = as it was).
final ValueNotifier<String?> chatsApp = ValueNotifier(null);

/// Which app the Chats tab shows now, 'wa' or 'tg': Home shows the messages of the same one.
final ValueNotifier<String> chatsNow = ValueNotifier('wa');

/// Asks for the music pages (goes up by one for each ask).
final ValueNotifier<int> musicAsk = ValueNotifier(0);
