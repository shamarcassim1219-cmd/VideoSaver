import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/look.dart';
import '../core/bot_api.dart';
import '../core/config.dart';
import '../core/lang.dart';
import '../core/native.dart';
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

/// "Report a bug": the phone's mail app opens with the app and the phone already written in it, to the email set in Shamar (Contact links).
Future<void> reportBug(BuildContext context) async {
  String mail() => BotApi.linkCache.where((l) => l['kind'] == 'email').map((l) => (l['url'] ?? '').toString().replaceFirst('mailto:', '')).firstOrNull ?? '';
  var to = mail();
  try {
    if (to.isEmpty) await BotApi.I.links().timeout(const Duration(seconds: 8));
  } catch (_) {}
  to = mail();
  final os = isIos ? 'iPhone' : 'Android';
  var phone = os, system = '', build = 0;
  try {
    phone = await Native.deviceName();
    build = await Native.versionCode();
    system = await Native.osVersion();
  } catch (_) {}
  final body = 'App: ${Config.appName} $os ${Config.appVersion}${build > 0 ? ' ($build)' : ''}\n$os: $system\nPhone: $phone\n\nWhat happened:\n\n\nWhat you did before it:\n\n';
  var ok = false;
  if (to.isNotEmpty) {
    try {
      ok = await launchUrl(Uri.parse('mailto:$to?subject=${Uri.encodeComponent('[${Config.appName} bug] $os ${Config.appVersion}')}&body=${Uri.encodeComponent(body)}'), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  // no email is set, or this phone has no mail app: the report page of the app
  if (!ok && context.mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReportScreen()));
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
              decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle),
              child: Icon(i, size: 21, color: VC.icon),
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

  /// A card that looks like a chat: a greeting bubble and a "Write a message" line. Tapping it opens the live chat.
  Widget _liveChat() => Stack(children: [
        Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: Look.card, begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(24),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => _open(const HelpChatScreen()),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: const Text('Z', style: TextStyle(color: Color(0xFF17171B), fontWeight: FontWeight.w800, fontSize: 17)),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomRight: Radius.circular(18), bottomLeft: Radius.circular(5)),
                        ),
                        child: Text(tx('Hi! How can we help?'), style: const TextStyle(color: Color(0xFF14211B), fontSize: 15.5, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(
                      child: Container(
                        height: 50,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        decoration: BoxDecoration(color: VC.onCard.withAlpha(26), borderRadius: BorderRadius.circular(25)),
                        child: Text(tx('Write a message'), style: const TextStyle(color: VC.onCard, fontSize: 15)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 50,
                      height: 50,
                      decoration: const BoxDecoration(color: VC.onCard, shape: BoxShape.circle),
                      child: const Icon(Icons.send_rounded, color: Color(0xFFF5EADA), size: 22),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
        if (SupportUnread.I.value > 0) Positioned(right: 10, top: 12, child: _badge(SupportUnread.I.value)),
      ]);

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
                _row(Icons.report_problem_rounded, const Color(0xFFE08A00), tr('report'), '', () => _open(const ReportScreen())),
                _row(Icons.mark_chat_read_rounded, const Color(0xFF5E5CE6), tr('myMessages'), '', () => _open(const MyMessagesScreen()),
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
