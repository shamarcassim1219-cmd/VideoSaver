import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/christmas.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';

String _mmss(num s) => '${s ~/ 60}:${(s.round() % 60).toString().padLeft(2, '0')}';
double _shapeOf(Map v) => ((v['w'] as num?) ?? 16) / ((v['h'] as num?) ?? 9);

/// Settings > How to use: the videos that are put here from Shamar, each with its thumbnail, title and text.
class HowToPage extends StatefulWidget {
  const HowToPage({super.key});
  @override
  State<HowToPage> createState() => _HowToPageState();
}

class _HowToPageState extends State<HowToPage> {
  static List<Map<String, dynamic>>? _kept; // shown at once when the page is opened again
  List<Map<String, dynamic>>? _list = _kept;
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await BotApi.I.howTo();
      _kept = l;
      if (mounted) setState(() => (_list = l, _bad = false));
    } catch (_) {
      if (mounted) setState(() => _bad = _list == null);
    }
  }

  void _play(Map<String, dynamic> v) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HowToVideo(video: v)));

  Widget _card(Map<String, dynamic> v) {
    final text = '${v['text'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: VCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: () => _play(v),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(aspectRatio: 16 / 9, child: _Thumb(v)),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 17),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${v['title'] ?? ''}', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700, height: 1.3, color: VC.text)),
                if (text.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 5), child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.4, color: VC.sub))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _middle(IconData i, String t, {bool again = false}) => ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(32, 130, 32, 32), children: [
        Center(child: Container(width: 92, height: 92, decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle), child: Icon(i, size: 44, color: VC.icon))),
        const SizedBox(height: 18),
        Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: VC.sub)),
        if (again) Padding(padding: const EdgeInsets.only(top: 14), child: Center(child: TextButton(onPressed: _load, child: Text(tx('Try again'))))),
      ]);

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tx('How to use'))),
          body: _list == null && !_bad
              ? Center(child: CircularProgressIndicator(color: VC.green))
              : RefreshIndicator(
                  onRefresh: _load,
                  color: VC.green,
                  child: _bad
                      ? _middle(Icons.wifi_off_rounded, tx('Something went wrong. Try again.'), again: true)
                      : _list!.isEmpty
                          ? _middle(Icons.smart_display_rounded, tx('Videos will come here soon'))
                          : ListView(physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.fromLTRB(16, 6, 16, 24 + MediaQuery.of(context).padding.bottom), children: [for (final v in _list!) _card(v)]),
                ),
        ),
      );
}

/// The thumbnail with the play sign and the length. A tall video is shown whole, on a soft copy of itself.
class _Thumb extends StatelessWidget {
  final Map<String, dynamic> v;
  const _Thumb(this.v);

  Widget _pic(BoxFit fit) => CachedNetworkImage(
        imageUrl: '${v['cover']}',
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, __) => const SizedBox(),
        errorWidget: (_, __, ___) => const SizedBox(),
      );

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: VC.soft,
        child: Stack(fit: StackFit.expand, children: [
          _pic(BoxFit.cover),
          if (_shapeOf(v) < 1) ...[const ColoredBox(color: Color(0xB3000000)), _pic(BoxFit.contain)],
          Center(
            child: Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
            ),
          ),
          Positioned(
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(9)),
              child: Text(_mmss((v['secs'] as num?) ?? 0), style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      );
}

/// One video, playing, with its whole text under it.
class HowToVideo extends StatefulWidget {
  final Map<String, dynamic> video;
  const HowToVideo({super.key, required this.video});
  @override
  State<HowToVideo> createState() => _HowToVideoState();
}

class _HowToVideoState extends State<HowToVideo> with NoSnow {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The clear one first; when it does not open in a few seconds (slow internet), the small one.
  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    final urls = [for (final f in (widget.video['files'] as List?) ?? const []) '${(f as Map)['url']}'];
    for (final (i, u) in urls.indexed) {
      final vc = VideoPlayerController.networkUrl(Uri.parse(u));
      try {
        await vc.initialize().timeout(Duration(seconds: i + 1 < urls.length ? 8 : 25));
        if (!mounted) return unawaited(vc.dispose());
        Native.speaker();
        setState(() {
          _video = vc;
          _chewie = ChewieController(
            videoPlayerController: vc,
            autoPlay: true,
            showOptions: false,
            materialProgressColors: ChewieProgressColors(playedColor: const Color(0xFFEADCC6), handleColor: const Color(0xFFEADCC6), bufferedColor: Colors.white38, backgroundColor: Colors.white24),
          );
        });
        return;
      } catch (_) {
        unawaited(vc.dispose());
        if (!mounted) return;
      }
    }
    setState(() => _failed = true);
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.video, text = '${v['text'] ?? ''}'.trim(), size = MediaQuery.of(context).size;
    final h = (size.width / _shapeOf(v)).clamp(120.0, size.height * .62);
    return Scaffold(
      appBar: AppBar(title: Text(tx('How to use'))),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: h,
          color: Colors.black,
          alignment: Alignment.center,
          child: _chewie != null
              ? Chewie(controller: _chewie!)
              : Stack(fit: StackFit.expand, children: [
                  Opacity(opacity: .45, child: CachedNetworkImage(imageUrl: '${v['cover']}', fit: BoxFit.contain, errorWidget: (_, __, ___) => const SizedBox())),
                  Center(
                    child: _failed
                        ? IconButton.filled(
                            style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white, minimumSize: const Size(62, 62)),
                            onPressed: _load,
                            icon: const Icon(Icons.refresh_rounded, size: 34))
                        : const CircularProgressIndicator(color: Colors.white),
                  ),
                ]),
        ),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + MediaQuery.of(context).padding.bottom), children: [
            if (_failed) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(tx('Something went wrong. Try again.'), style: TextStyle(fontSize: 14.5, color: VC.red))),
            Text('${v['title'] ?? ''}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1.3, color: VC.text)),
            if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(text, style: TextStyle(fontSize: 16, height: 1.5, color: VC.text))),
          ]),
        ),
      ]),
    );
  }
}
