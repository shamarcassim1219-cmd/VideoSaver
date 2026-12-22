import 'dart:io';

import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';

/// Plays a TikTok / Instagram / Facebook video inside Zanebot (no external app opens).
/// Two modes:
///  - remote preview (`url`): fetches a streaming URL from the bot for a post not yet downloaded.
///    Only works when the post has one combined video+audio stream (the normal case for short clips).
///  - local playback (`localUri`): plays an already-downloaded file straight from its saved
///    gallery URI (content:// on Android), so opening a download never has to leave the app.
/// If playback fails for any reason, it falls back to the original link / the system player.
class PlayerScreen extends StatefulWidget {
  final String url; // the original post link (remote preview mode)
  final String? localUri; // saved gallery uri (local playback mode)
  final String title;
  const PlayerScreen({super.key, this.url = '', this.localUri, this.title = ''});

  static Future<void> open(BuildContext context, String url, {String title = ''}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlayerScreen(url: url, title: title), fullscreenDialog: true));

  /// Plays an already-downloaded video from its saved uri, in-app.
  static Future<void> local(BuildContext context, {required String uri, String title = ''}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlayerScreen(localUri: uri, title: title), fullscreenDialog: true));

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final VideoPlayerController vc;
      if (widget.localUri != null) {
        vc = isIos
            ? VideoPlayerController.file(File(await Native.iosFile(widget.localUri!)))
            : VideoPlayerController.contentUri(Uri.parse(widget.localUri!));
      } else {
        final r = await BotApi.I.dlStream(widget.url);
        final stream = (r['url'] ?? '').toString();
        if (!stream.startsWith('https://')) throw Exception('no stream url');
        vc = VideoPlayerController.networkUrl(Uri.parse(stream));
      }
      await vc.initialize();
      if (!mounted) {
        vc.dispose();
        return;
      }
      Native.speaker();
      _video = vc;
      _chewie = ChewieController(videoPlayerController: vc, autoPlay: true, looping: false, allowFullScreen: true, allowMuting: true);
      setState(() => _loading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _openExternally() async {
    if (isIos && widget.localUri != null) return Downloads.openFile(widget.localUri!, 'video/mp4');
    await launchUrl(Uri.parse(widget.localUri ?? widget.url), mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: Text(widget.title.isEmpty ? tr('dlVideo') : widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        body: Center(
          child: _loading
              ? const CircularProgressIndicator(color: Colors.white)
              : (_failed || _chewie == null)
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.error_outline_rounded, color: Colors.white54, size: 56),
                        const SizedBox(height: 12),
                        Text(tr('playFailed'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 16),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: VC.green),
                          onPressed: _openExternally,
                          child: Text(tr('dlWatch')),
                        ),
                      ]),
                    )
                  : AspectRatio(
                      aspectRatio: (_video!.value.aspectRatio).isFinite && _video!.value.aspectRatio > 0 ? _video!.value.aspectRatio : 9 / 16,
                      child: Chewie(controller: _chewie!),
                    ),
        ),
      );
}

/// Opens a saved download: a video plays in-app (no other app opens); a photo or audio file
/// still opens with the system viewer, since those are not built here.
Future<void> openDownload(BuildContext context, DlItem i) async {
  if (!await Downloads.I.exists(i)) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('dlMissing'))));
    await Downloads.I.remove(i);
    return;
  }
  if (i.mime.startsWith('video/')) {
    if (!context.mounted) return;
    await PlayerScreen.local(context, uri: i.uri, title: i.title);
  } else {
    await Downloads.I.open(i);
  }
}
