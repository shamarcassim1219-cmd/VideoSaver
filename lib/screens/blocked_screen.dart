import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/lang.dart';
import 'support_screen.dart';
import '../core/theme.dart';

enum BlockKind { stopped, banned, update }

/// Full screen shown when the admin stopped the app, banned this phone, or the app is too old.
class BlockedScreen extends StatelessWidget {
  final BlockKind kind;
  final String message;
  final VoidCallback onRetry;
  const BlockedScreen({super.key, required this.kind, this.message = '', required this.onRetry});

  static const releasesUrl = 'https://github.com/shamarcassim1219-cmd/VideoSaver/releases';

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
                Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: VC.sub)),
                const SizedBox(height: 28),
                if (kind == BlockKind.update)
                  GreenButton(tr('getUpdate'),
                      onPressed: () => launchUrl(Uri.parse(releasesUrl), mode: LaunchMode.externalApplication))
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
