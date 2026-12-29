import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../screens/buy_screen.dart';
import '../screens/pro_page.dart';
import 'account_api.dart';
import 'bot_api.dart';
import 'lang.dart';
import 'theme.dart';

/// The two bots a package can hold: key, name, icon, colour.
const packageBots = <(String, String, IconData)>[
  ('wa', 'WhatsApp', Icons.chat_rounded),
  ('tg', 'Telegram', Icons.send_rounded),
];

/// The tools that need Pro, as set in Shamar (Bot tools). Until the server says it: what a new server has.
Set<String> proTools = {for (final k in proKnown) if (k != 'report') k};
Set<String> toolsOff = {}; // turned off for everybody
const proKnown = ['chats', 'statuses', 'voice', 'vcall', 'locked', 'blocked', 'meme', 'replies', 'schedule', 'callrem', 'calls', 'lastseen', 'callrec', 'soundsticker', 'numcheck', 'spy', 'stego', 'boom', 'prank', 'password', 'bulk', 'chatvideo', 'report'];

/// The name of a package part in the app's language.
String featureName(String key) => switch (key) {
      'wa' => 'WhatsApp',
      'tg' => 'Telegram',
      'chats' => tr('tChats'),
      'locked' => tr('tLocked'),
      'blocked' => tr('tBlocked'),
      'meme' => tx('Meme sticker'),
      'replies' => tr('busyReplies'),
      'schedule' => tr('schedules'),
      'callrem' => tx('Call reminders'),
      'calls' => tr('tCalls'),
      'statuses' => tr('tStatuses'),
      'report' => tr('tReport'),
      'lastseen' => tr('tLastSeen'),
      'callrec' => tr('tCallRec'),
      'soundsticker' => tx('Sound sticker'),
      'numcheck' => tr('tNumCheck'),
      'spy' => tx('Secret message'),
      'stego' => tx('Hidden message in photo'),
      'boom' => tx('Self-destruct message'),
      'prank' => tx('Hacker prank'),
      'password' => tx('Password toolkit'),
      'bulk' => tx('Bulk message'),
      'vcall' => tx('Video call'),
      'chatvideo' => tx('Chat to video'),
      'voice' => tx('Voice changer'),
      _ => key,
    };

/// The admin's own logo. It is kept on the phone, and the icon stands there until it has come: the place is never empty.
class LogoPic extends StatelessWidget {
  final String url;
  final double size;
  final Widget icon;
  const LogoPic(this.url, {super.key, required this.size, required this.icon});

  @override
  Widget build(BuildContext context) => CachedNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 120),
        fadeOutDuration: Duration.zero,
        placeholder: (_, __) => Center(child: icon),
        errorWidget: (_, __, ___) => Center(child: icon),
      );
}

/// The round logo of WhatsApp / Telegram: the admin's own picture when there is one, otherwise the icon.
class PlatformLogo extends StatelessWidget {
  final String platform;
  final double size;
  const PlatformLogo(this.platform, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final b = packageBots.firstWhere((x) => x.$1 == platform, orElse: () => packageBots.first);
    final v = ((BotApi.platformCache[platform] as Map?)?['logo'] as num?) ?? 0;
    final icon = Icon(b.$3, color: VC.icon, size: size * 0.55);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle),
      child: v > 0 ? LogoPic(BotApi.I.platformLogoUrl(platform, v), size: size, icon: icon) : icon,
    );
  }
}

/// Opens [go] when part [key] is in this phone's package (or it has Pro). Otherwise asks the server once more, and then
/// says that it is locked, with a button that shows the packages that have it.
Future<void> openIfAllowed(BuildContext context, String key, VoidCallback go) async {
  bool allowed() => BotApi.I.canUse(key) || AccountApi.I.isPro;
  if (!allowed()) {
    await BotApi.I.refreshDevicePro();
    try {
      await AccountApi.I.refreshMe();
    } catch (_) {}
  }
  if (!context.mounted) return;
  if (allowed()) return go();
  if (await showLocked(context, key) && context.mounted) go();
}

/// "This is locked, buy a package". true = a package was bought and this part is open now.
Future<bool> showLocked(BuildContext context, String key) async {
  final name = featureName(key);
  final bot = packageBots.any((b) => b.$1 == key);
  if (!bot) {
    // a tool of the bot: the page says what is free and what Pro adds
    final ok = await openPro(context, feature: key);
    if (ok) await BotApi.I.refreshDevicePro();
    return ok && BotApi.I.canUse(key);
  }
  final buy = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: VC.dialog,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, children: [
          if (bot) PlatformLogo(key, size: 68) else IconBubble(Icons.handyman_rounded, size: 68, bg: VC.greenSoft, fg: VC.green),
          Positioned(
            right: -6,
            bottom: -4,
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(color: const Color(0xFFE08A00), shape: BoxShape.circle, border: Border.all(color: VC.card, width: 2)),
              child: const Icon(Icons.lock_rounded, size: 15, color: Colors.white),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Text(tx('{name} is locked', {'name': name}), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(tx('It is not in your package. Buy a package that has it to open it.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: () => Navigator.pop(c, true), child: Text(tx('Buy package'))),
      ],
    ),
  );
  if (buy != true || !context.mounted) return false;
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BuyScreen(feature: key)));
  if (ok == true) await BotApi.I.refreshDevicePro();
  return ok == true && BotApi.I.canUse(key);
}
