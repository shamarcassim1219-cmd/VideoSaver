import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/packages.dart';
import '../core/plan_badge.dart';
import '../core/theme.dart';
import '../music/music.dart';
import 'buy_screen.dart';

/// Once for each phone, right after a bot was linked. Never for somebody who has Pro.
Future<void> showProOnce(BuildContext context) async {
  if (await _paid() || !context.mounted) return;
  final p = await SharedPreferences.getInstance();
  if (p.getBool('proPageSeen') == true || !context.mounted) return;
  await p.setBool('proPageSeen', true);
  if (context.mounted) await openPro(context);
}

/// Pro (a package with some parts) or Premium (everything): the same rule as the badge.
bool get hasPro => planKind.isNotEmpty;

/// The phone may not know yet that a package was given or bought: the server is asked before anybody is told to get Pro.
Future<bool> _paid() async {
  if (hasPro) return true;
  try {
    await Future.wait([BotApi.I.refreshDevicePro(), AccountApi.I.refreshMe()]).timeout(const Duration(seconds: 4));
  } catch (_) {}
  return hasPro;
}

/// true = a package was bought. Somebody who has Pro knows what it is: straight to the packages.
Future<bool> openPro(BuildContext context, {String? feature}) async {
  final paid = await _paid();
  if (!context.mounted) return false;
  return await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => paid ? BuyScreen(feature: feature) : ProPage(feature: feature))) == true;
}

/// What is free and what Pro adds. Which tool stands where comes from Shamar (Bot tools), never from here.
class ProPage extends StatefulWidget {
  final String? feature; // opened from this locked tool
  const ProPage({super.key, this.feature});
  @override
  State<ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<ProPage> {
  @override
  void initState() {
    super.initState();
    loadProTools().then((_) => mounted ? setState(() {}) : null);
  }

  Future<void> _buy() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BuyScreen(feature: widget.feature)));
    if (ok == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(leading: const CloseButton()),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: [
                  const Center(child: PlatformLogo('wa', size: 64)),
                  const SizedBox(height: 12),
                  Text(tx('WhatsApp is Pro'), textAlign: TextAlign.center, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text)),
                  const SizedBox(height: 18),
                  const FeatureCard(pro: false),
                  const SizedBox(height: 12),
                  const FeatureCard(pro: true),
                ]),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 14), child: GreenButton(hasPro ? tx('Buy package') : tx('Get Pro'), onPressed: _buy)),
            ]),
          ),
        ),
      );
}

/// Which tools are Pro and which are off, as Shamar has it now. Without an answer the last known list stays.
Future<void> loadProTools() async {
  if (!BotApi.I.linked) return;
  try {
    final s = await BotApi.I.status();
    if (s['proTools'] == null) return;
    proTools = ((s['proTools'] as List?) ?? []).map((e) => '$e').toSet();
    toolsOff = ((s['toolsOff'] as List?) ?? []).map((e) => '$e').toSet();
  } catch (_) {}
}

/// What is free, or what Pro adds, each with a few words about it. [small] = only the names in two columns; a tap shows the rest.
class FeatureCard extends StatefulWidget {
  final bool pro, small, tg; // [tg] = what the Telegram part opens
  const FeatureCard({super.key, required this.pro, this.small = false, this.tg = false});
  @override
  State<FeatureCard> createState() => _FeatureCardState();
}

class _FeatureCardState extends State<FeatureCard> {
  late bool _small = widget.small;
  String _open = ''; // the line that shows more

  /// (icon, name, a few words, what a tap shows)
  List<(IconData, String, String, String)> get _lines {
    if (widget.tg) {
      return [
        (Icons.chat_bubble_rounded, tx('All of Telegram here'), tx('Chats, photos, voice, reactions, files'), ''),
        (Icons.delete_sweep_rounded, tx('Deleted messages'), tx('See what was deleted'), ''),
        (Icons.edit_note_rounded, tx('Edited messages'), tx('See what stood there before'), ''),
        (Icons.timer_rounded, tx('View once'), tx('Saved for you'), ''),
        (Icons.visibility_off_rounded, tx('Ghost mode'), tx('Nobody knows that you read it'), ''),
        (Icons.online_prediction_rounded, tx('Online alerts'), tx('Know when somebody comes online'), ''),
        (Icons.amp_stories_rounded, tx('Stories'), tx('See and save them without a trace'), ''),
        (Icons.quickreply_rounded, tx('Auto reply'), tx('Answers while you are busy'), ''),
        (Icons.record_voice_over_rounded, tx('Voice changer'), tx('Say it in another voice'), ''),
        (Icons.manage_search_rounded, tx('Word alerts'), tx('Your words in any group'), ''),
        (Icons.local_fire_department_rounded, tx('Gone by itself'), tx('Messages that delete themselves'), ''),
        (Icons.handyman_rounded, tx('{n} more tools', {'n': '8'}), '', [tx('Voice to text'), tx('Translate'), tx('Send later'), tx('Forward without the name'), tx('When was it read?'), tx('Strangers'), tx('Cleaner'), tx('My report')].join('  ·  ')),
      ];
    }
    // iOS gives no app the sound of a call
    bool has(String k) => proTools.contains(k) == widget.pro && !toolsOff.contains(k) && !(isIos && k == 'callrec');
    final more = [for (final k in proKnown) if (has(k) && !const {'chats', 'statuses', 'voice', 'vcall'}.contains(k)) featureName(k)];
    return [
      if (!widget.pro) ...[
        if (Music.here) (Icons.music_note_rounded, 'Zonara Music', tx('Listen to any song, free'), ''),
        (Icons.card_giftcard_rounded, tx('Free trial'), tx('A day of Pro with a new account'), ''),
      ] else ...[
        (Icons.chat_rounded, tx('WhatsApp bot'), tx('Link your number and all commands'), ''),
      ],
      if (has('chats')) ...[
        (Icons.chat_bubble_rounded, tx('Chats in the app'), tx('Read and answer WhatsApp here'), ''),
        (Icons.check_rounded, tx('No double tick'), tx('The sender sees one tick'), tx(isIos ? 'Keep the data of WhatsApp off on this phone.' : 'Keep the data of WhatsApp off on this phone. With a VPN: Force stop WhatsApp.')),
        (Icons.visibility_off_rounded, tx('Read without blue ticks'), tx('Nobody knows that you read it'), ''),
        (Icons.delete_rounded, tx('Deleted messages'), tx('See what was deleted'), ''),
      ],
      if (has('statuses')) (Icons.donut_large_rounded, tx('See and save statuses'), tx('Deleted ones too'), ''),
      if (has('voice')) (Icons.record_voice_over_rounded, tx('Voice changer'), tx('Say it in another voice'), ''),
      if (has('vcall')) (Icons.video_call_rounded, tx('Video call'), tx('The bot calls and plays your video'), ''),
      // one or two by name, more as a number that opens
      if (more.length < 3) for (final k in more) (Icons.handyman_rounded, k, '', '') else (Icons.handyman_rounded, tx('{n} more tools', {'n': '${more.length}'}), '', more.join('  ·  ')),
    ];
  }

  Widget _line((IconData, String, String, String) l) {
    final open = _open == l.$2;
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: l.$3.isEmpty && !open ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(top: l.$3.isEmpty ? 0 : 3), child: Icon(l.$1, size: 21, color: VC.icon)),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.$2, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: VC.text)),
            if (l.$3.isNotEmpty) Text(l.$3, style: TextStyle(fontSize: 13, height: 1.4, color: VC.sub)),
            if (open) Padding(padding: const EdgeInsets.only(top: 5), child: Text(l.$4, style: TextStyle(fontSize: 13, height: 1.5, color: VC.green))),
          ]),
        ),
        if (l.$4.isNotEmpty) Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 21, color: VC.sub),
      ]),
    );
    if (l.$4.isEmpty) return body;
    return InkWell(borderRadius: BorderRadius.circular(12), onTap: () => setState(() => _open = open ? '' : l.$2), child: body);
  }

  @override
  Widget build(BuildContext context) => Material(
        color: VC.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: widget.pro ? BorderSide(color: VC.green, width: 1.4) : BorderSide.none),
        child: InkWell(
          onTap: widget.small ? () => setState(() => _small = !_small) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(widget.small ? (widget.tg ? 'Telegram' : 'WhatsApp') : widget.pro ? 'Pro' : tx('Free'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: widget.pro ? VC.green : VC.sub))),
                if (widget.small) Icon(_small ? Icons.expand_more_rounded : Icons.expand_less_rounded, color: VC.sub),
              ]),
              const SizedBox(height: 5),
              if (_small)
                LayoutBuilder(
                  builder: (_, b) => Wrap(spacing: 10, runSpacing: 9, children: [
                    for (final l in _lines)
                      SizedBox(
                        width: (b.maxWidth - 10) / 2,
                        child: Row(children: [
                          Icon(l.$1, size: 18, color: VC.icon),
                          const SizedBox(width: 8),
                          Expanded(child: Text(l.$2, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w500, color: VC.text))),
                        ]),
                      ),
                  ]),
                )
              else
                for (final l in _lines) _line(l),
            ]),
          ),
        ),
      );
}
