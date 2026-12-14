import 'package:flutter/material.dart';

import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Videos saved with the downloader (they are in the gallery under Movies/Zanebot).
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  static String _size(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

  Future<void> _tap(BuildContext context, DlItem i) async {
    if (!await Downloads.I.exists(i)) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('dlMissing'))));
      await Downloads.I.remove(i);
      return;
    }
    await Downloads.I.open(i);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, Downloads.I]),
        builder: (context, _) {
          final list = Downloads.I.items;
          return SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Row(children: [
                  Expanded(child: Text(tr('tabDownloads'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
                  const ThemeModeToggle(),
                ]),
              ),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const IconBubble(Icons.download_rounded, size: 72),
                          const SizedBox(height: 14),
                          Text(tr('dlNone'), style: TextStyle(color: VC.sub, fontSize: 15)),
                        ]),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, n) {
                          final i = list[n];
                          final when = DateTime.fromMillisecondsSinceEpoch(i.at);
                          return Material(
                            color: VC.card,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _tap(context, i),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                                child: Row(children: [
                                  _Thumb(i),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 3),
                                      Text(
                                        [if (i.site.isNotEmpty) i.site, _size(i.size), MaterialLocalizations.of(context).formatShortDate(when)].join('  ·  '),
                                        style: TextStyle(fontSize: 12.5, color: VC.sub),
                                      ),
                                    ]),
                                  ),
                                  PopupMenuButton<String>(
                                    icon: Icon(Icons.more_vert_rounded, color: VC.chevron),
                                    onSelected: (v) {
                                      if (v == 'open') _tap(context, i);
                                      if (v == 'share') Downloads.I.share(i);
                                      if (v == 'remove') Downloads.I.remove(i);
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(value: 'open', child: Text(tr('dlOpen'))),
                                      PopupMenuItem(value: 'share', child: Text(tr('dlShare'))),
                                      PopupMenuItem(value: 'remove', child: Text(tr('dlRemove'))),
                                    ],
                                  ),
                                ]),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ]),
          );
        },
      );
}

/// Downloads-list thumbnail: the saved cover picture with a type badge, or an icon if there is none.
class _Thumb extends StatelessWidget {
  final DlItem i;
  const _Thumb(this.i);

  IconData get _icon => i.mime.startsWith('image/')
      ? Icons.image_rounded
      : (i.mime.startsWith('audio/') ? Icons.music_note_rounded : Icons.play_arrow_rounded);

  @override
  Widget build(BuildContext context) {
    const double s = 54;
    if (i.thumb.isEmpty) return IconBubble(_icon, size: s);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: s,
        height: s,
        child: Stack(fit: StackFit.expand, children: [
          Container(color: VC.soft),
          Image.network(i.thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => IconBubble(_icon, size: s)),
          // small play / type badge so videos read as videos at a glance
          if (!i.mime.startsWith('image/'))
            Center(
              child: Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                child: Icon(i.mime.startsWith('audio/') ? Icons.music_note_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 16),
              ),
            ),
        ]),
      ),
    );
  }
}
