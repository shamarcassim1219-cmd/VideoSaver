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
                      AppIcon(_look(x.mime).$1, _look(x.mime).$2, size: 46),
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
