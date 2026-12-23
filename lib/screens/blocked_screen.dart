import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_update.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/remote.dart';
import 'support_screen.dart';
import '../core/theme.dart';

enum BlockKind { stopped, banned, update }

/// Full screen shown when the admin stopped the app, banned this phone, or the app is too old.
class BlockedScreen extends StatefulWidget {
  final BlockKind kind;
  final String message;
  final VoidCallback onRetry;
  const BlockedScreen({super.key, required this.kind, this.message = '', required this.onRetry});
  @override
  State<BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<BlockedScreen> {
  BlockKind get kind => widget.kind;
  String get message => widget.message;
  VoidCallback get onRetry => widget.onRetry;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    // the stop was taken away in Shamar: the app goes on by itself
    if (kind == BlockKind.stopped) {
      _t = Timer.periodic(const Duration(seconds: 12), (_) async {
        await Remote.I.refresh();
        if (Remote.I.stop || await BotApi.I.stopped()) return;
        if (mounted) onRetry();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final (icon, title, body) = switch (kind) {
          BlockKind.stopped => (Icons.pause_circle_filled_rounded, tr('stopTitle'), message.isNotEmpty ? message : tr('stopBody')),
          BlockKind.banned => (Icons.block_rounded, tr('bannedTitle'), tr('bannedBody')),
          BlockKind.update => (Icons.system_update_rounded, tr('updateTitle'), tr('updateBody')),
        };
        return Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconBubble(icon, size: 88, bg: VC.card, fg: kind == BlockKind.banned ? VC.red : VC.icon),
                const SizedBox(height: 20),
                Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VC.sub)),
                const SizedBox(height: 28),
                if (kind == BlockKind.update)
                  GreenButton(tr('updNow'),
                      // download + install the new version inside the app (no GitHub page)
                      onPressed: () => appUpdater.check(context, forceSheet: true))
                else if (kind == BlockKind.banned)
                  GreenButton(tr('helpChat'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpChatScreen())))
                else
                  GreenButton(tr('tryAgain'), onPressed: onRetry),
                if (kind != BlockKind.stopped) ...[
                  const SizedBox(height: 10),
                  TextButton(onPressed: onRetry, child: Text(tr('tryAgain'))),
                ],
              ]),
            ),
          ),
        );
      });
}
