import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import 'download_sheet.dart';
import 'player_screen.dart';

/// Downloads on Home: paste a link, and what was saved before.
class DownloadsPanel extends StatelessWidget {
  const DownloadsPanel({super.key});

  Future<void> _paste(BuildContext context) async {
    HapticFeedback.selectionClick();
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final url = RegExp(r'https?://\S+').firstMatch(t)?.group(0) ?? '';
    if (!context.mounted) return;
    if (url.isEmpty || Downloads.siteOf(url).isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tx('Copy a TikTok, Instagram or Facebook link first.'))));
      return;
    }
    await DownloadSheet.show(context, url);
  }

  static (IconData, Color) _look(String mime) => mime.startsWith('video/')
      ? (Icons.play_arrow_rounded, const Color(0xFFE83E74))
      : mime.startsWith('image/')
          ? (Icons.photo_rounded, const Color(0xFF5E5CE6))
          : mime.startsWith('audio/')
              ? (Icons.music_note_rounded, const Color(0xFF2BA99A))
              : (Icons.description_rounded, const Color(0xFF7C808C));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Downloads.I,
        builder: (context, _) {
          final l = Downloads.I.items.take(40).toList();
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              BigButton(tx('Paste a link'), () => _paste(context)),
              const SizedBox(height: 8),
              Text('TikTok · Instagram · Facebook', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: VC.sub)),
              const SizedBox(height: 18),
              LayoutBuilder(builder: (_, b) {
                const gap = 8.0;
                final n = b.maxWidth > 560 ? 5 : 3, w = (b.maxWidth - gap * (n - 1)) / n - .01;
                return Wrap(spacing: gap, runSpacing: gap, children: [for (final x in l) SizedBox(width: w, height: w * 1.36, child: _Tile(x))]);
              }),
            ]),
          );
        },
      );
}

/// One saved video, photo or song: its picture, or its colour while there is none (a song, or the file was deleted).
class _Tile extends StatelessWidget {
  final DlItem x;
  const _Tile(this.x);

  /// The words of a caption without its #tags and @names.
  static String _name(DlItem x) {
    final t = x.title.replaceAll(RegExp(r'[#@]\S*'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.replaceAll(RegExp(r'''[\s"'|·._-]+'''), '').isEmpty ? x.site : t;
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color) = DownloadsPanel._look(x.mime);
    final name = _name(x);
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: FutureBuilder<Uint8List?>(
          key: ValueKey(x.uri),
          future: Downloads.I.pic(x),
          builder: (_, s) {
            final b = s.data;
            final none = DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Colors.white, .28)!, Color.lerp(color, Colors.black, .12)!])),
              child: Center(child: Icon(icon, size: 38, color: Colors.white.withAlpha(220))),
            );
            return Stack(fit: StackFit.expand, children: [
              if (b == null) none else Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => none),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000)]))),
              if (b != null && x.mime.startsWith('video/'))
                const Positioned(right: 8, top: 8, child: DecoratedBox(decoration: BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle), child: Padding(padding: EdgeInsets.all(3), child: Icon(Icons.play_arrow_rounded, size: 17, color: Colors.white)))),
              Positioned(
                left: 9,
                right: 9,
                bottom: 8,
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w600, color: Colors.white)),
              ),
              Material(type: MaterialType.transparency, child: InkWell(onTap: () => openDownload(context, x))),
            ]);
          },
        ),
      ),
    );
  }
}
