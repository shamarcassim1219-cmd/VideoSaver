import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';
import '../music/music.dart';

/// Change this with every update that has something to show: the pages then come up once more, once on each phone.
const kNewsId = '2026-12-zanora';
const _kSeen = 'whatsNewSeen';

/// The pages after an update, once on each phone (whoever is logged in). A new install has nothing "new": [updated] is
/// false there and the pages are only marked as seen.
Future<void> showWhatsNew(BuildContext context, {required bool updated}) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString(_kSeen) == kNewsId) return;
  await p.setString(_kSeen, kNewsId);
  if (!updated) return;
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const WhatsNewPage()));
}

class WhatsNewPage extends StatefulWidget {
  const WhatsNewPage({super.key});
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
        (Icons.auto_awesome_rounded, const [Color(0xFFFF8FB4), Color(0xFF7C8CF0)], tx('Zanebot is now Zanora'), [
          (Icons.palette_rounded, tx('A new look in the colours of your song')),
          (Icons.touch_app_rounded, tx('Tap WhatsApp on Home: all tools come up')),
          (Icons.send_rounded, tx('.Cmd: run a command for your friends')),
        ]),
        if (Music.here)
          (Icons.music_note_rounded, const [Color(0xFFE8704A), Color(0xFFB03A6E)], tx('Music'), [
            (Icons.search_rounded, tx('Search and play any song')),
            (Icons.lyrics_rounded, tx('8D sound, playlists and friends')),
            (Icons.lock_clock_rounded, tx('Plays with the screen off')),
          ]),
        (Icons.chat_rounded, const [Color(0xFF4D9BF0), Color(0xFF2B4FB8)], tx('WhatsApp chats'), [
          (Icons.reply_rounded, tx('Tap a reply to go to its message')),
          (Icons.emoji_emotions_rounded, tx('Save stickers, reply to stickers')),
          (Icons.donut_large_rounded, tx('Statuses play like in WhatsApp')),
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
                          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          for (final (i, t) in rows)
                            ListTile(
                              leading: CircleAvatar(backgroundColor: colors.first.withAlpha(34), child: Icon(i, color: colors.first, size: 21)),
                              title: Text(t, style: const TextStyle(fontSize: 17)),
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
