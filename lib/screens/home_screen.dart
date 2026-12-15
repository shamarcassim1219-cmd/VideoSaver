import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';

import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/remote.dart';
import '../core/theme.dart';
import 'download_sheet.dart';
import 'home_cards.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  bool _opening = false; // a second tap while the first one is still working does nothing

  static String _urlIn(String t) => RegExp(r'https?://\S+').firstMatch(t)?.group(0) ?? '';

  /// "Paste": takes the copied link, shows it in the box and starts searching straight away.
  Future<void> _paste() async {
    if (_opening) return;
    var text = '';
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (_) {}
    if (!mounted) return;
    final url = _urlIn(text);
    if (url.isEmpty) return _toast(tr('pasteHint'));
    if (Downloads.siteOf(url).isEmpty) return _toast(tr('dlBadLink'));
    _link.text = url;
    await _open(url);
  }

  /// "Search": a link typed into the box by hand.
  Future<void> _search() async {
    if (_link.text.trim().isEmpty) return _paste();
    final url = _urlIn(_link.text);
    if (url.isEmpty || Downloads.siteOf(url).isEmpty) return _toast(tr('dlBadLink'));
    await _open(url);
  }

  Future<void> _open(String url) async {
    if (_opening) return;
    _opening = true;
    FocusScope.of(context).unfocus();
    try {
      await Downloads.I.markClipSeen(url); // so the copied-link pop-up does not offer the same link again
      if (mounted) await DownloadSheet.show(context, url);
    } finally {
      _opening = false;
      if (mounted) _link.clear();
    }
  }

  // Card height is fixed so the hero can let it overlap: 16 pad + 52 field + 12 gap + 52 button + 16 pad.
  static const double _cardH = 148;
  static const double _overlap = 64;

  Widget _pasteCard() => Container(
        height: _cardH,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: VC.dark ? const Color(0xFF1A231E) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: VC.line),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 90 : 40), blurRadius: 30, offset: const Offset(0, 14))],
        ),
        child: Column(children: [
          Container(
            height: 52,
            padding: const EdgeInsets.only(left: 14, right: 6),
            decoration: BoxDecoration(color: VC.dark ? const Color(0xFF222D27) : VC.bg, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Icon(Icons.link_rounded, color: VC.green),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _link,
                  keyboardType: TextInputType.url,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(border: InputBorder.none, hintText: tr('linkHint'), hintStyle: TextStyle(color: VC.chevron)),
                ),
              ),
              IconButton(tooltip: 'Paste', onPressed: _paste, icon: Icon(Icons.content_paste_rounded, color: VC.sub, size: 20)),
            ]),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            width: double.infinity,
            // empty box: Paste (copied link + search in one tap). Link typed by hand: Search.
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _link,
              builder: (_, v, __) {
                final empty = v.text.trim().isEmpty;
                return FilledButton.icon(
                  onPressed: empty ? _paste : _search,
                  style: FilledButton.styleFrom(
                    backgroundColor: VC.dark ? VC.green : VC.logo,
                    foregroundColor: VC.dark ? VC.bg : Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  icon: Icon(empty ? Icons.content_paste_rounded : Icons.search_rounded, size: 20),
                  label: Text(tr(empty ? 'paste' : 'search')),
                );
              },
            ),
          ),
        ]),
      );

  Widget _hero(bool off) {
    final top = MediaQuery.of(context).padding.top;
    final g = greetingKey();
    final hero = Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, top + 14, 20, off ? 24 : _overlap + 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VC.green, VC.greenDark]),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: const Text('Z', style: TextStyle(color: Color(0xFF203429), fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(g), style: const TextStyle(fontSize: 12.5, color: Color(0xFFE3F1E9))),
              const Text('Zanebot', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -0.4)),
            ]),
          ),
          const ThemeModeToggle(),
        ]),
        const SizedBox(height: 22),
        Text(tr('pasteLink'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white, height: 1.1, letterSpacing: -0.5)),
        const SizedBox(height: 6),
        const Text('TikTok · Instagram · Facebook', style: TextStyle(fontSize: 14, color: Color(0xFFE3F1E9))),
      ]),
    );
    if (off) return hero;
    return Stack(clipBehavior: Clip.none, children: [
      hero,
      Positioned(left: 20, right: 20, bottom: -(_cardH - _overlap), child: _pasteCard()),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([Lang.I, Remote.I, Downloads.I]),
      builder: (context, _) {
        final off = Remote.I.isOff('downloader');
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _hero(off),
            if (!off) const SizedBox(height: _cardH - _overlap + 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (off) ...[
                  const SizedBox(height: 16),
                  VCard(
                    child: Row(children: [
                      const IconBubble(Icons.pause_circle_outline_rounded, size: 40),
                      const SizedBox(width: 12),
                      Expanded(child: Text(tr('toolOff'), style: TextStyle(fontSize: 14, color: VC.sub))),
                    ]),
                  ),
                ],
                const RewardCard(),
                if (BotApi.I.linked && !Remote.I.isOff('bots')) const DeletedCard(),
                if (!off) RecentDownloads(onSeeAll: () => tabRequest.value = 'downloads'),
              ]),
            ),
          ],
        );
      });
}

class _Chip extends StatelessWidget {
  final String text;
  const _Chip(this.text);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(fontSize: 13)),
      );
}

