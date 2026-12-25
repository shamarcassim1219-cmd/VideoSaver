import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';
import 'zen_chat.dart';

/// Change this with every update that has something to show: the pages then come up once more, once on each phone.
const kNewsId = '2026-12-zen';
const _kSeen = 'whatsNewSeen';

/// The pages after an update, once on each phone (whoever is logged in). A new install has nothing "new": [updated] is
/// false there and the pages are only marked as seen.
Future<void> showWhatsNew(BuildContext context, {required bool updated}) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString(_kSeen) == kNewsId) return;
  await p.setString(_kSeen, kNewsId);
  if (!updated) return;
  if (!Zen.open.value) {
    try {
      await Zen.look().timeout(const Duration(seconds: 3)); // is Zen Chat there for this person?
    } catch (_) {}
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => WhatsNewPage(zen: Zen.open.value)));
}

class WhatsNewPage extends StatefulWidget {
  final bool zen; // Zen Chat is switched on for this person
  const WhatsNewPage({super.key, required this.zen});
  @override
  State<WhatsNewPage> createState() => _WhatsNewPageState();
}

class _WhatsNewPageState extends State<WhatsNewPage> {
  final _page = PageController();
  int _at = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  List<(IconData, List<Color>, String, List<(IconData, String)>)> get _pages => [
        if (widget.zen)
          (Icons.groups_rounded, const [Color(0xFF12A074), Color(0xFF0B5C4A)], tx('New Zen Chat'), [
            (Icons.donut_large_rounded, tx('Status, like WhatsApp')),
            (Icons.person_add_alt_1_rounded, tx('Follow people, private accounts')),
            (Icons.alternate_email_rounded, tx('Mention with @, swipe to reply')),
            if (!isIos) (Icons.notifications_active_rounded, tx('Reply from the notification')),
          ]),
        (Icons.chat_rounded, const [Color(0xFF1FA67A), Color(0xFF0E6B52)], tx('WhatsApp chats'), [
          (Icons.touch_app_rounded, tx('Hold a message to reply, react or forward')),
          (Icons.shortcut_rounded, tx('Forward to 5 chats with a note')),
          (Icons.search_rounded, tx('Search chats, contacts and messages')),
          (Icons.swipe_right_rounded, tx('Swipe to reply')),
        ]),
        (Icons.donut_large_rounded, const [Color(0xFF7A6BF0), Color(0xFF4B3FB8)], tx('Statuses'), [
          (Icons.vertical_align_top_rounded, tx('Status circles on top of your chats')),
          (Icons.auto_delete_outlined, tx('Deleted statuses are kept for 2 days')),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final pages = _pages, last = _at >= pages.length - 1;
    return LangBuilder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(children: [
                Expanded(child: Text(tx("What's new"), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                IconButton(tooltip: tx('Close'), icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop()),
              ]),
            ),
            Expanded(
              child: PageView.builder(
                controller: _page,
                onPageChanged: (i) => setState(() => _at = i),
                itemCount: pages.length,
                itemBuilder: (_, i) {
                  final (icon, colors, title, rows) = pages[i];
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                    child: Material(
                      color: VC.card,
                      borderRadius: BorderRadius.circular(32),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        child: Column(children: [
                          Container(
                            height: 190,
                            width: double.infinity,
                            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors)),
                            child: Center(
                              child: Container(
                                width: 104,
                                height: 104,
                                decoration: BoxDecoration(color: Colors.white.withAlpha(40), shape: BoxShape.circle),
                                child: Icon(icon, size: 54, color: Colors.white),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 10),
                          for (final (i, t) in rows)
                            ListTile(
                              leading: CircleAvatar(backgroundColor: colors.first.withAlpha(34), child: Icon(i, color: colors.first, size: 21)),
                              title: Text(t, style: const TextStyle(fontSize: 14.5)),
                            ),
                          const SizedBox(height: 14),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (pages.length > 1)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < pages.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: i == _at ? 20 : 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: i == _at ? VC.green : VC.chevron, borderRadius: BorderRadius.circular(4)),
                  ),
              ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: VC.green, minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))),
                  onPressed: () => last ? Navigator.of(context).pop() : _page.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic),
                  child: Text(last ? tx('Done') : tx('Next'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
