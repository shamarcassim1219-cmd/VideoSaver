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
              const SizedBox(height: 10),
              for (final x in l)
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => openDownload(context, x),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                    child: Row(children: [
                      _Pic(x),
                      const SizedBox(width: 14),
                      Expanded(child: Text(x.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w500, color: VC.text))),
                    ]),
                  ),
                ),
            ]),
          );
        },
      );
}

/// The picture of a saved video or photo; its icon while there is none (a song, or the file was deleted).
class _Pic extends StatelessWidget {
  final DlItem x;
  const _Pic(this.x);
  @override
  Widget build(BuildContext context) {
    final (icon, color) = DownloadsPanel._look(x.mime);
    return FutureBuilder<Uint8List?>(
      key: ValueKey(x.uri),
      future: Downloads.I.pic(x),
      builder: (_, s) {
        final none = AppIcon(icon, color, size: 50), b = s.data;
        if (b == null) return none;
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox.square(
            dimension: 50,
            child: Stack(fit: StackFit.expand, children: [
              Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => none),
              if (x.mime.startsWith('video/'))
                const Center(child: DecoratedBox(decoration: BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle), child: Padding(padding: EdgeInsets.all(2), child: Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white)))),
            ]),
          ),
        );
      },
    );
  }
}
