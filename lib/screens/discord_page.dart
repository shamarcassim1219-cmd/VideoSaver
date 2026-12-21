import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bot_api.dart';
import '../core/theme.dart';

/// Discord: one shared Zanebot bot. Add it to your server, then use its slash commands (/redeem turns Pro on with a bot key).
class DiscordPage extends StatefulWidget {
  const DiscordPage({super.key});
  @override
  State<DiscordPage> createState() => _DiscordPageState();
}

class _DiscordPageState extends State<DiscordPage> {
  Map<String, dynamic>? _d;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _err = null);
    try {
      final r = await BotApi.I.dcInfo();
      if (mounted) setState(() => _d = r);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted) setState(() => _err = 'Could not load. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final on = d?['on'] == true;
    final invite = (d?['invite'] ?? '').toString();
    final cmds = ((d?['commands'] as List?) ?? []).whereType<Map>().toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Discord', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 28), children: [
          if (_err != null) Text(_err!, style: TextStyle(color: VC.red)),
          if (d == null && _err == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (d != null) ...[
            VCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.sports_esports_rounded, color: Color(0xFF5865F2), size: 30),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Zanebot on Discord', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: VC.text))),
                  Text(on ? 'Online' : 'Offline', style: TextStyle(fontWeight: FontWeight.w700, color: on ? VC.green : VC.sub)),
                ]),
                const SizedBox(height: 10),
                Text(
                  'Add the bot to your Discord server, then type / to see its commands. '
                  'To turn Pro on, use /redeem with your bot key.',
                  style: TextStyle(color: VC.sub, height: 1.35),
                ),
                const SizedBox(height: 14),
                if (on && invite.isNotEmpty) ...[
                  GreenButton('Add to Discord', onPressed: () => launchUrl(Uri.parse(invite), mode: LaunchMode.externalApplication)),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: invite));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
                    },
                    child: const Text('Copy invite link'),
                  ),
                ] else
                  Text('The Discord bot is not available right now. Try again later.', style: TextStyle(color: VC.red)),
              ]),
            ),
            if (cmds.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Commands', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: VC.text)),
              const SizedBox(height: 8),
              VCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final c in cmds)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text.rich(TextSpan(children: [
                        TextSpan(text: '/${c['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)),
                        TextSpan(text: '  ${c['description']}', style: TextStyle(color: VC.sub)),
                      ])),
                    ),
                ]),
              ),
            ],
          ],
        ]),
      ),
    );
  }
}
