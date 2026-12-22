import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/native.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';

const _blue = Color(0xFF229ED9);

/// The picture of a Telegram person, group or channel; the first letter when there is none.
class TgAvatar extends StatelessWidget {
  final String chat, title, type;
  final double size;
  final bool account; // a chat of the person's own account, not of the bot
  const TgAvatar({super.key, required this.chat, required this.title, required this.type, this.size = 44, this.account = false});

  @override
  Widget build(BuildContext context) {
    final private = type == 'private';
    final plain = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: private ? const Color(0xFFD6EAF8) : VC.greenSoft,
      child: private
          ? Text(title.isEmpty ? '?' : title.characters.first.toUpperCase(), style: const TextStyle(color: _blue, fontWeight: FontWeight.w800))
          : Icon(type == 'channel' ? Icons.campaign_rounded : Icons.groups_rounded, color: VC.green),
    );
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: account ? BotApi.I.tguPhotoUrl(chat) : BotApi.I.tgPhotoUrl(chat),
        cacheKey: account ? 'tgu-${BotApi.I.tguToken.split('.').first}-$chat' : 'tg-${BotApi.I.tgId}-$chat',
        httpHeaders: BotApi.I.tgHeaders,
        width: size,
        height: size,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, __) => plain,
        errorWidget: (_, __, ___) => plain,
      ),
    );
  }
}

/// The words of a message that has a file: the caption without the "📷 Photo" label the server puts before it.
String tgCaption(Map m) {
  final t = (m['t'] ?? '').toString();
  final k = (m['f'] as Map?)?['k'];
  if (k == null || k == 'doc') return k == 'doc' ? '' : t;
  return t.replaceFirst(RegExp(r'^(?:📷 Photo|🎬 Video|🎞 GIF|🎤 Voice message|🎤 Voice|🎵 Audio|⭕ Video message|🖼 Sticker(?: \S+)?)\s*'), '');
}

/// Photo, sticker, video, voice message or file of one Telegram message.
class TgMedia extends StatelessWidget {
  final Map f;
  final bool mine;
  final String text;
  const TgMedia({super.key, required this.f, required this.mine, required this.text});

  Widget _picture(String id, {double w = 220, double? h, BoxFit fit = BoxFit.cover}) => CachedNetworkImage(
        imageUrl: BotApi.I.tgFileUrl(id),
        httpHeaders: BotApi.I.tgHeaders,
        width: w,
        height: h,
        fit: fit,
        placeholder: (_, __) => Container(width: w, height: h ?? 160, color: const Color(0x14000000), alignment: Alignment.center, child: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
        errorWidget: (_, __, ___) => Container(width: w, height: h ?? 90, color: const Color(0x14000000), alignment: Alignment.center, child: Icon(Icons.broken_image_rounded, color: mine ? Colors.white70 : VC.sub)),
      );

  @override
  Widget build(BuildContext context) {
    final k = (f['k'] ?? '').toString(), id = (f['id'] ?? '').toString(), th = (f['th'] ?? '').toString();
    final big = f['big'] == true;
    final fg = mine ? Colors.white : VC.text;
    switch (k) {
      case 'photo':
        return GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TgPhotoPage(id: id), fullscreenDialog: true)),
          child: ClipRRect(borderRadius: BorderRadius.circular(12), child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 300), child: _picture(id))),
        );
      case 'sticker':
        return _picture(id, w: 130, h: 130, fit: BoxFit.contain);
      case 'video':
        return GestureDetector(
          onTap: () => big ? _tooBig(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => TgVideoPage(id: id), fullscreenDialog: true)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(alignment: Alignment.center, children: [
              if (th.isNotEmpty) _picture(th, h: 150) else Container(width: 220, height: 150, color: Colors.black54),
              const CircleAvatar(radius: 24, backgroundColor: Colors.black54, child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32)),
              if (f['dur'] != null)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                    child: Text(_mmss(Duration(seconds: (f['dur'] as num).toInt())), style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
            ]),
          ),
        );
      case 'audio':
        return big ? _file(context, fg, Icons.audiotrack_rounded, null) : _TgAudio(id: id, name: (f['name'] ?? '').toString(), secs: ((f['dur'] as num?) ?? 0).toInt(), color: fg);
      default:
        return _file(context, fg, Icons.insert_drive_file_rounded, big ? null : () => _save(context, id, (f['name'] ?? 'file').toString()));
    }
  }

  Widget _file(BuildContext context, Color fg, IconData icon, VoidCallback? onTap) => InkWell(
        onTap: onTap ?? () => _tooBig(context),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: fg, size: 28),
          const SizedBox(width: 10),
          Flexible(child: Text(text.replaceFirst('📎 ', ''), style: TextStyle(color: fg, fontWeight: FontWeight.w700))),
          const SizedBox(width: 8),
          Icon(Icons.download_rounded, color: fg.withAlpha(170), size: 20),
        ]),
      );

  static void _tooBig(BuildContext c) => ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tx('This file is too big to load here. Open it in Telegram.'))));
}

String _mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Saves a file of a chat to the phone.
Future<void> _save(BuildContext c, String id, String name) async {
  void say(String t) {
    if (!c.mounted) return;
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  say(tr('dlPreparing'));
  File? tmp;
  try {
    final r = await http.get(Uri.parse(BotApi.I.tgFileUrl(id)), headers: BotApi.I.tgHeaders).timeout(const Duration(minutes: 2));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('HTTP ${r.statusCode}');
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    tmp = File('${await Downloads.getTempDir()}/tg-${DateTime.now().millisecondsSinceEpoch}');
    await tmp.writeAsBytes(r.bodyBytes);
    await const MethodChannel('zane/media').invokeMethod<String>('save', {'path': tmp.path, 'name': safe, 'mime': r.headers['content-type'] ?? 'application/octet-stream'});
    say(tr('saved'));
  } catch (_) {
    say(tx('Something went wrong. Try again.'));
  } finally {
    try {
      await tmp?.delete();
    } catch (_) {}
  }
}

class _TgPhotoPage extends StatelessWidget {
  final String id;
  const _TgPhotoPage({required this.id});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          iconTheme: const IconThemeData(color: Colors.white),
          actions: [IconButton(tooltip: tr('save'), onPressed: () => _save(context, id, 'telegram-${DateTime.now().millisecondsSinceEpoch}.jpg'), icon: const Icon(Icons.download_rounded, color: Colors.white))],
        ),
        body: Center(
          child: InteractiveViewer(
            maxScale: 5,
            child: CachedNetworkImage(
              imageUrl: BotApi.I.tgFileUrl(id),
              httpHeaders: BotApi.I.tgHeaders,
              fit: BoxFit.contain,
              placeholder: (_, __) => const CircularProgressIndicator(color: Colors.white),
              errorWidget: (_, __, ___) => const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 56),
            ),
          ),
        ),
      );
}

/// Plays a Telegram video inside the app.
class TgVideoPage extends StatefulWidget {
  final String id;
  const TgVideoPage({super.key, required this.id});
  @override
  State<TgVideoPage> createState() => _TgVideoPageState();
}

class _TgVideoPageState extends State<TgVideoPage> {
  late final VideoPlayerController _v = VideoPlayerController.networkUrl(Uri.parse(BotApi.I.tgFileUrl(widget.id)), httpHeaders: BotApi.I.tgHeaders);
  ChewieController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _v.initialize().then((_) {
      Native.speaker();
      if (mounted) setState(() => _c = ChewieController(videoPlayerController: _v, autoPlay: true));
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _c?.dispose();
    _v.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, iconTheme: const IconThemeData(color: Colors.white)),
        body: Center(
          child: _failed
              ? Text(tx('Something went wrong. Try again.'), style: const TextStyle(color: Colors.white70))
              : _c == null
                  ? const CircularProgressIndicator(color: Colors.white)
                  : AspectRatio(aspectRatio: _v.value.aspectRatio > 0 ? _v.value.aspectRatio : 9 / 16, child: Chewie(controller: _c!)),
        ),
      );
}

/// A voice message or song: play / pause and a line that fills up. Loaded on the first tap.
class _TgAudio extends StatefulWidget {
  final String id, name;
  final int secs;
  final Color color;
  const _TgAudio({required this.id, required this.name, required this.secs, required this.color});
  @override
  State<_TgAudio> createState() => _TgAudioState();
}

class _TgAudioState extends State<_TgAudio> {
  VideoPlayerController? _v;
  bool _loading = false;

  @override
  void dispose() {
    _v?.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    final v = _v;
    if (_loading) return;
    if (v != null) {
      if (v.value.isPlaying) {
        await v.pause();
      } else {
        if (v.value.position >= v.value.duration) await v.seekTo(Duration.zero);
        await Native.speaker();
        await v.play();
      }
      return;
    }
    setState(() => _loading = true);
    final n = VideoPlayerController.networkUrl(Uri.parse(BotApi.I.tgFileUrl(widget.id)), httpHeaders: BotApi.I.tgHeaders);
    try {
      await n.initialize();
      if (!mounted) {
        await n.dispose();
        return;
      }
      n.addListener(() {
        if (mounted) setState(() {});
      });
      _v = n;
      await Native.speaker();
      await n.play();
    } catch (_) {
      await n.dispose();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tx('Could not play this sound.'))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v?.value;
    final total = v != null && v.duration > Duration.zero ? v.duration : Duration(seconds: widget.secs);
    final pos = v?.position ?? Duration.zero;
    return SizedBox(
      width: 220,
      child: Row(children: [
        IconButton(
          onPressed: _tap,
          icon: _loading
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: widget.color))
              : Icon(v?.isPlaying == true ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 36, color: widget.color),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (widget.name.isNotEmpty) Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: widget.color, fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: total.inMilliseconds > 0 ? (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0).toDouble() : 0,
              minHeight: 3,
              color: widget.color,
              backgroundColor: widget.color.withAlpha(60),
            ),
            const SizedBox(height: 4),
            Text(_mmss(pos > Duration.zero ? pos : total), style: TextStyle(color: widget.color.withAlpha(190), fontSize: 11)),
          ]),
        ),
      ]),
    );
  }
}
