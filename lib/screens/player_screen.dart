import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Plays a TikTok / Instagram / Facebook video inside Zanebot (no external app opens).
/// Only works when the post has one combined video+audio stream (the normal case for short clips);
/// if playback fails for any reason, it falls back to opening the original link.
class PlayerScreen extends StatefulWidget {
  final String url; // the original post link
  final String title;
  const PlayerScreen({super.key, required this.url, this.title = ''});

  static Future<void> open(BuildContext context, String url, {String title = ''}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlayerScreen(url: url, title: title), fullscreenDialog: true));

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
      final r = await BotApi.I.dlStream(widget.url);
      final stream = (r['url'] ?? '').toString();
      if (!stream.startsWith('https://')) throw Exception('no stream url');
      final vc = VideoPlayerController.networkUrl(Uri.parse(stream));
      await vc.initialize();
      if (!mounted) {
        vc.dispose();
        return;
      }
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

  Future<void> _openExternally() => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication);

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
