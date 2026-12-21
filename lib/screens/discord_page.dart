import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bot_api.dart';
import '../core/confirm.dart';
import '../core/flow.dart';
import '../core/theme.dart';
import '../core/lang.dart';
import 'buy_screen.dart';

/// Discord: one shared Zanebot bot. Add it to your server, then use its slash commands (/redeem turns Pro on with a bot key).
class DiscordPage extends StatefulWidget {
  const DiscordPage({super.key});
  @override
  State<DiscordPage> createState() => _DiscordPageState();
}

class _DiscordPageState extends State<DiscordPage> {
  Map<String, dynamic>? _d;
  String? _err;
  Map<String, dynamic>? _code; // {code, linked, until}: the /redeem code of this phone's plan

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
      final c = await BotApi.I.discordCode();
      if (mounted) setState(() => _code = c);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted) setState(() => _err = tx('Could not load. Try again.'));
    }
  }

  void _copy(String t, String said) {
    Clipboard.setData(ClipboardData(text: t));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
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
            FlowHero(
              icon: Icons.sports_esports_rounded,
              colors: const [Color(0xFF5865F2), Color(0xFF2F389E)],
              title: tx('Zanebot on Discord'),
              sub: tx('One bot for your whole server'),
              trailing: FlowPill(on ? tx('Online') : tx('Offline'), on: on),
              child: on && invite.isNotEmpty
                  ? Row(children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF2F389E), minimumSize: const Size(0, 48)),
                          onPressed: () => launchUrl(Uri.parse(invite), mode: LaunchMode.externalApplication),
                          child: Text(tx('Add to Discord'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      IconButton(tooltip: tx('Copy invite link'), onPressed: () => _copy(invite, tx('Link copied')), icon: const Icon(Icons.link_rounded, color: Colors.white)),
                    ])
                  : Text(tx('The Discord bot is not available right now. Try again later.'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 18),
            // the first two are done in Discord, so the app can only tick them when the account is connected
            FlowSteps([tx('Add the bot'), tx('Send your code'), tx('Use the commands')], _code?['linked'] == true ? 3 : 0, color: const Color(0xFF5865F2)),
            const SizedBox(height: 6),
            if (_code != null) ...[const SizedBox(height: 12), _proCard()],
            if (cmds.isNotEmpty) ...[
              const SizedBox(height: 12),
              FlowSection(
                icon: Icons.terminal_rounded,
                color: const Color(0xFF5865F2),
                title: tx('Commands'),
                sub: tx('Tap a command to copy it.'),
                open: true,
                child: Column(children: [
                  for (final c in cmds)
                    ListTile(
                      dense: true,
                      title: Text('/${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      subtitle: Text('${c['description']}', style: TextStyle(color: VC.sub, fontSize: 12.5)),
                      trailing: Icon(Icons.copy_rounded, size: 17, color: VC.green),
                      onTap: () => _copy('/${c['name']}', tx('Copied: {t}', {'t': '/${c['name']}'})),
                    ),
                ]),
              ),
            ],
          ],
        ]),
      ),
    );
  }

  Future<void> _unlink() async {
    final yes = await confirmBox(context,
        icon: Icons.link_off_rounded,
        title: tx('Disconnect Discord?'),
        text: tx('The Pro commands stop working for that Discord account. You get a new code to connect again.'),
        yes: tx('Disconnect'));
    if (!yes || !mounted) return;
    var said = tx('Discord is disconnected.');
    try {
      final c = await BotApi.I.discordUnlink();
      if (mounted) setState(() => _code = c);
    } on BotError catch (e) {
      said = e.message;
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(said)));
  }

  /// Discord is in the plan: the code for /redeem. Not in it: locked, with the packages that have it.
  Widget _proCard() {
    final code = (_code!['code'] ?? '').toString();
    if (code.isEmpty) {
      return VCard(
        child: Row(children: [
          const Icon(Icons.lock_rounded, color: Color(0xFFE08A00)),
          const SizedBox(width: 12),
          Expanded(child: Text(tx('The Pro commands are locked. Buy a package with Discord to open them.'), style: TextStyle(color: VC.sub))),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VC.green),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen(feature: 'discord')));
              _load();
            },
            child: Text(tx('Buy')),
          ),
        ]),
      );
    }
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tx('Discord is in your package'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 4),
        Text(_code!['linked'] == true ? tx('Your Discord account is connected.') : tx('Send this to the bot in Discord. It works for one Discord account.'), style: TextStyle(color: VC.sub)),
        const SizedBox(height: 10),
        InkWell(
          onTap: () {
            Clipboard.setData(ClipboardData(text: code));
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Copied'))));
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text('/redeem $code', style: const TextStyle(fontWeight: FontWeight.w800))),
              Icon(Icons.copy_rounded, size: 20, color: VC.green),
            ]),
          ),
        ),
        if (_code!['linked'] == true) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: VC.red),
            onPressed: _unlink,
            icon: const Icon(Icons.link_off_rounded, size: 19),
            label: Text(tx('Disconnect Discord')),
          ),
        ],
      ]),
    );
  }
}
