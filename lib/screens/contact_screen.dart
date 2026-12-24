import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'settings_screen.dart' show SupportUnread;
import 'support_screen.dart';

/// Icon, colour and name of a link; the kind is worked out by the server from the address.
(IconData, Color, String) linkLook(String kind) => switch (kind) {
      'whatsapp' => (Icons.chat_rounded, const Color(0xFF23A55A), 'WhatsApp'),
      'youtube' => (Icons.play_arrow_rounded, const Color(0xFFD8342F), 'YouTube'),
      'facebook' => (Icons.facebook_rounded, const Color(0xFF2F6BDB), 'Facebook'),
      'instagram' => (Icons.photo_camera_rounded, const Color(0xFFC13584), 'Instagram'),
      'tiktok' => (Icons.tiktok_rounded, const Color(0xFF2B2B2B), 'TikTok'),
      'telegram' => (Icons.telegram_rounded, const Color(0xFF229ED9), 'Telegram'),
      'email' => (Icons.mail_rounded, const Color(0xFFC07A1C), tx('Email')),
      _ => (Icons.language_rounded, const Color(0xFF5B6B64), tx('Website')),
    };

/// Settings > Contact us: the live chat first, then the other ways, our links and the common questions.
class ContactScreen extends StatefulWidget {
  const ContactScreen({super.key});
  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  @override
  void initState() {
    super.initState();
    BotApi.I.links().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {}); // the last known links stay; without any, that part is not shown
  }

  Future<void> _go(Map<String, dynamic> l) async {
    final url = (l['url'] ?? '').toString(), u = Uri.tryParse(url);
    var ok = false;
    if (u != null && const ['https', 'mailto'].contains(u.scheme)) {
      try {
        ok = await launchUrl(u, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: url.replaceFirst('mailto:', '')));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tx('It could not be opened. The address was copied.'))));
  }

  void _open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w)).then((_) => SupportUnread.I.refresh());

  Widget _badge(int n) => n <= 0
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          constraints: const BoxConstraints(minWidth: 20),
          decoration: BoxDecoration(color: const Color(0xFFFF3B30), borderRadius: BorderRadius.circular(12)),
          child: Text('$n', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
        );

  Widget _row(IconData i, Color c, String title, String sub, VoidCallback go, {int badge = 0}) => InkWell(
        onTap: go,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(11)),
              child: Icon(i, size: 21, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
              ]),
            ),
            _badge(badge),
            Icon(Icons.chevron_right_rounded, color: VC.chevron),
          ]),
        ),
      );

  Widget _group(List<Widget> rows) => VCard(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 64, color: VC.rowLine),
              rows[i],
            ],
          ]),
        ),
      );

  Widget _liveChat() => Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF1FA67A), Color(0xFF0E6B52)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(20),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _open(const HelpChatScreen()),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 12, 18),
              child: Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: Colors.white.withAlpha(40), shape: BoxShape.circle),
                  child: const Icon(Icons.forum_rounded, color: Colors.white, size: 27),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('helpChat'), style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(tx('Write to us now. The assistant answers fast, the team helps when it is needed.'),
                        style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.35)),
                  ]),
                ),
                const SizedBox(width: 6),
                _badge(SupportUnread.I.value),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ]),
            ),
          ),
        ),
      );

  Widget _question(String q, String a) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          expandedAlignment: Alignment.centerLeft,
          iconColor: VC.green,
          collapsedIconColor: VC.chevron,
          textColor: VC.text,
          title: Text(tx(q), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
          children: [Text(tx(a), style: TextStyle(fontSize: 13.5, height: 1.45, color: VC.sub))],
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, SupportUnread.I]),
        builder: (context, _) {
          final links = BotApi.linkCache;
          final mails = links.where((l) => l['kind'] == 'email').toList();
          final social = links.where((l) => l['kind'] != 'email').toList();
          return Scaffold(
            appBar: AppBar(title: Text(tx('Contact us'), style: const TextStyle(fontWeight: FontWeight.w700))),
            body: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 32), children: [
              _liveChat(),
              const SizedBox(height: 20),
              SectionLabel(tx('Other ways')),
              _group([
                for (final l in mails)
                  _row(Icons.mail_rounded, linkLook('email').$2, tx('Email'), (l['url'] ?? '').toString().replaceFirst('mailto:', ''), () => _go(l)),
                _row(Icons.report_problem_rounded, const Color(0xFFE08A00), tr('report'), tr('reportSub'), () => _open(const ReportScreen())),
                _row(Icons.mark_chat_read_rounded, const Color(0xFF5E5CE6), tr('myMessages'), tx('The chats you had with us'), () => _open(const MyMessagesScreen()),
                    badge: SupportUnread.I.reports),
              ]),
              if (social.isNotEmpty) ...[
                const SizedBox(height: 20),
                SectionLabel(tx('Find us')),
                VCard(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(alignment: WrapAlignment.spaceEvenly, runSpacing: 14, children: [for (final l in social) _social(l)]),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SectionLabel(tx('Common questions')),
              _group([
                _question('My bot does not answer',
                    'Look in the Bots tab whether your plan has ended. In WhatsApp, open Linked devices: the bot must still be there. If it is gone, link it again. At first only you can use the commands.'),
                _question('My payment is not approved yet',
                    'The team looks at every slip. You do not have to send the same slip again. If it takes long, write to us in the live chat.'),
                _question('How do I change my number?', 'Bots tab > WhatsApp > Settings > Unlink. Then link the new number.'),
                _question('I do not get the code by email', 'Look in the spam folder too. Wait a minute, then send it again and check the spelling of the email.'),
              ]),
            ]),
          );
        },
      );

  Widget _social(Map<String, dynamic> l) {
    final (icon, color, name) = linkLook((l['kind'] ?? '').toString());
    return Semantics(
      button: true,
      label: name,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _go(l),
        child: SizedBox(
          width: 78,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 48, height: 48, decoration: BoxDecoration(color: color, shape: BoxShape.circle), child: Icon(icon, color: Colors.white, size: 26)),
            const SizedBox(height: 6),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: VC.sub)),
          ]),
        ),
      ),
    );
  }
}
