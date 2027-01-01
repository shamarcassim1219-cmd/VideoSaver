import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';

/// How stickers, videos, documents, places, contacts and polls look inside a chat (like in WhatsApp).

int _n(Object? v) => v is num ? v.toInt() : 0;
String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
String fileSize(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : b >= 1024 ? '${(b / 1024).round()} KB' : '$b B';
String thumbUrl(Object? id) => '${BotApi.I.mediaUrl('$id')}&thumb=1';

/// A sticker, small like in WhatsApp. One with a sound carries a speaker: tap it to hear it, tap again to stop.
class StickerBubble extends StatefulWidget {
  const StickerBubble({super.key, required this.id, this.sound = 0, this.keep = true});
  final String id;
  final bool keep; // false = a locked chat: its pictures are not written on the phone

  /// Stickers sent from the tray: the message's id -> the sticker in the tray. Its picture is on the phone already.
  static final Map<String, String> same = {};
  final int sound; // seconds, 0 = no sound
  static const size = 112.0;
  @override
  State<StickerBubble> createState() => _StickerBubbleState();
}

class _StickerBubbleState extends State<StickerBubble> {
  static _StickerBubbleState? _playing; // one sound at a time
  VideoPlayerController? _vc;
  File? _file;
  bool _loading = false, _gone = false, _failed = false;

  bool get _on => _vc?.value.isPlaying ?? false;

  @override
  void dispose() {
    _gone = true;
    if (_playing == this) _playing = null;
    _vc?.dispose();
    _file?.delete().catchError((_) => File(''));
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_loading) return;
    final other = _playing;
    if (other != null && other != this && !other._gone) unawaited(other._vc?.pause());
    if (_on) {
      await _vc!.pause();
      return;
    }
    _playing = this;
    setState(() => _failed = false);
    try {
      if (_vc == null) {
        setState(() => _loading = true);
        final r = await http.get(Uri.parse(BotApi.I.mediaUrl('${widget.id}.snd')), headers: BotApi.I.headers).timeout(const Duration(seconds: 60));
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('${r.statusCode}');
        final mime = (r.headers['content-type'] ?? '').toLowerCase();
        final ext = mime.contains('mpeg') ? 'mp3' : mime.contains('mp4') || mime.contains('aac') ? 'm4a' : 'ogg';
        final f = File('${await Downloads.getTempDir()}/stk-${DateTime.now().microsecondsSinceEpoch}.$ext');
        await f.writeAsBytes(r.bodyBytes);
        _file = f;
        final vc = VideoPlayerController.file(f);
        await vc.initialize();
        if (_gone) {
          await vc.dispose();
          await f.delete();
          return;
        }
        vc.addListener(() {
          if (mounted) setState(() {});
        });
        _vc = vc;
      }
      if (_playing != this) return; // another one was tapped meanwhile
      await _vc!.seekTo(Duration.zero);
      await Native.speaker();
      await _vc!.play();
    } catch (_) {
      _failed = true;
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final tray = StickerBubble.same[widget.id], id = tray ?? widget.id;
    final pic = widget.keep || tray != null || widget.id.startsWith('sv-') ? CachedNetworkImage(
      imageUrl: BotApi.I.mediaUrl(id),
      cacheKey: 'stk-${BotApi.I.number}-$id', // the same as in the tray
      httpHeaders: BotApi.I.headers,
      width: StickerBubble.size,
      height: StickerBubble.size,
      memCacheWidth: 336,
      fit: BoxFit.contain,
      useOldImageOnUrlChange: true,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (_, __) => const SizedBox(width: StickerBubble.size, height: StickerBubble.size),
      errorWidget: (_, __, ___) => SizedBox(width: StickerBubble.size, height: StickerBubble.size, child: Icon(Icons.emoji_emotions_outlined, size: 44, color: VC.sub)),
    ) : Image.network(
      BotApi.I.mediaUrl(widget.id),
      headers: BotApi.I.headers,
      width: StickerBubble.size,
      height: StickerBubble.size,
      cacheWidth: 336,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      loadingBuilder: (_, w, p) => p == null ? w : const SizedBox(width: StickerBubble.size, height: StickerBubble.size, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))),
      errorBuilder: (_, __, ___) => SizedBox(width: StickerBubble.size, height: StickerBubble.size, child: Icon(Icons.emoji_emotions_outlined, size: 44, color: VC.sub)),
    );
    if (widget.sound <= 0) return pic;
    return GestureDetector(
      onTap: _toggle,
      child: Stack(clipBehavior: Clip.none, children: [
        pic,
        Positioned(
          right: -2,
          top: -2,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: _on ? VC.green : Colors.black54, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: _loading
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Icon(_failed ? Icons.error_outline_rounded : _on ? Icons.volume_up_rounded : Icons.volume_down_rounded, size: 17, color: Colors.white),
          ),
        ),
      ]),
    );
  }
}

/// A video with its first picture, a play button and its length.
class VideoBubble extends StatelessWidget {
  const VideoBubble({super.key, required this.m, required this.onPlay, this.width = 220, this.radius = 9});
  final double width, radius;
  final Map m;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final w = _n(m['w']), h = _n(m['h']), secs = _n(m['secs']), round = m['ptv'] == true;
    final height = round ? width : (w > 0 && h > 0 ? (width * h / w).clamp(width * .56, width * 1.5) : width * .68);
    final box = SizedBox(
      width: width,
      height: height,
      child: Stack(fit: StackFit.expand, children: [
        Container(color: const Color(0xFF1B262C)),
        Image.network(thumbUrl(m['id']), headers: BotApi.I.headers, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox()),
        Center(
          child: Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: m['gif'] == true
                ? const Text('GIF', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800))
                : const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
          ),
        ),
        if (secs > 0)
          Align(
            alignment: round ? Alignment.bottomCenter : Alignment.bottomLeft,
            child: Container(
              margin: const EdgeInsets.all(6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(9)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.videocam_rounded, size: 14, color: Colors.white),
                const SizedBox(width: 4),
                Text(_mmss(secs), style: const TextStyle(color: Colors.white, fontSize: 11.5)),
              ]),
            ),
          ),
      ]),
    );
    return GestureDetector(onTap: onPlay, child: round ? ClipOval(child: box) : ClipRRect(borderRadius: BorderRadius.circular(radius), child: box));
  }
}

/// A document: its type, name, size and pages. Tap = save and open.
class DocBubble extends StatefulWidget {
  const DocBubble({super.key, required this.m, required this.ink, required this.sub, required this.onOpen});
  final Map m;
  final Color ink, sub;
  final Future<void> Function() onOpen;
  @override
  State<DocBubble> createState() => _DocBubbleState();
}

class _DocBubbleState extends State<DocBubble> {
  bool _busy = false;
  static const _colors = {
    'PDF': Color(0xFFE5484D), 'DOC': Color(0xFF2B7CD3), 'DOCX': Color(0xFF2B7CD3), 'XLS': Color(0xFF1E9E5A), 'XLSX': Color(0xFF1E9E5A), 'CSV': Color(0xFF1E9E5A),
    'PPT': Color(0xFFE0692B), 'PPTX': Color(0xFFE0692B), 'ZIP': Color(0xFFB7892B), 'RAR': Color(0xFFB7892B), 'APK': Color(0xFF3DBE6C),
  };

  @override
  Widget build(BuildContext context) {
    final m = widget.m, name = (m['file'] ?? '').toString();
    final dot = name.lastIndexOf('.');
    var ext = dot > 0 && name.length - dot <= 6 ? name.substring(dot + 1).toUpperCase() : '';
    if (ext.isEmpty) ext = (m['mime'] ?? '').toString().contains('pdf') ? 'PDF' : 'FILE';
    final info = [
      if (_n(m['pages']) > 0) tx('{n} pages', {'n': '${_n(m['pages'])}'}),
      if (_n(m['size']) > 0) fileSize(_n(m['size'])),
      ext,
    ].join(' · ');
    return GestureDetector(
      onTap: _busy
          ? null
          : () async {
              setState(() => _busy = true);
              await widget.onOpen();
              if (mounted) setState(() => _busy = false);
            },
      child: SizedBox(
        width: 236,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (m['th'] == true)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
              child: Image.network(thumbUrl(m['id']), headers: BotApi.I.headers, height: 104, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const SizedBox()),
            ),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.black.withAlpha(VC.dark ? 50 : 14), borderRadius: m['th'] == true ? const BorderRadius.vertical(bottom: Radius.circular(8)) : BorderRadius.circular(8)),
            child: Row(children: [
              Container(
                width: 36,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _colors[ext] ?? const Color(0xFF6B7C85), borderRadius: BorderRadius.circular(6)),
                child: Padding(padding: const EdgeInsets.all(3), child: FittedBox(child: Text(ext, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)))),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name.isEmpty ? tr('k_document') : name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: widget.ink, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(info, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: widget.sub)),
                ]),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 26,
                height: 26,
                child: _busy ? Padding(padding: const EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2.2, color: VC.green)) : Icon(Icons.download_for_offline_outlined, size: 26, color: widget.sub),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A shared place: a map with a pin, its name and address. Tap = open the maps app.
class PlaceBubble extends StatelessWidget {
  const PlaceBubble({super.key, required this.m, required this.ink, required this.sub});
  final Map m;
  final Color ink, sub;

  @override
  Widget build(BuildContext context) {
    final l = m['loc'] as Map, la = (l['la'] as num).toDouble(), lo = (l['lo'] as num).toDouble();
    final name = (l['n'] ?? '').toString(), address = (l['a'] ?? '').toString();
    return GestureDetector(
      onTap: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$la,$lo'), mode: LaunchMode.externalApplication).catchError((_) => false),
      child: SizedBox(
        width: 236,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 128,
              width: 236,
              child: Stack(fit: StackFit.expand, children: [
                CustomPaint(painter: _MapPainter(VC.dark, (la * 1000).round() ^ (lo * 1000).round())),
                if (m['th'] == true) Image.network(thumbUrl(m['id']), headers: BotApi.I.headers, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
                const Center(child: Padding(padding: EdgeInsets.only(bottom: 30), child: Icon(Icons.location_on_rounded, size: 42, color: Color(0xFFE5484D)))),
              ]),
            ),
          ),
          const SizedBox(height: 5),
          Text(name.isNotEmpty ? name : l['live'] == true ? tx('Live location') : tr('k_location'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: ink)),
          Text(address.isNotEmpty ? address : '${la.toStringAsFixed(5)}, ${lo.toStringAsFixed(5)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: sub)),
        ]),
      ),
    );
  }
}

/// A drawn map (only a sign for "a place", not the real streets), used when the message brought no map picture.
class _MapPainter extends CustomPainter {
  _MapPainter(this.dark, this.seed);
  final bool dark;
  final int seed;
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = dark ? const Color(0xFF24323A) : const Color(0xFFE8EDE4));
    final k = (seed.abs() % 40).toDouble();
    c.drawOval(Rect.fromLTWH(s.width * .62, -20 + k / 2, 120, 70), Paint()..color = dark ? const Color(0xFF1F4A3A) : const Color(0xFFCBE6C3));
    c.drawRect(Rect.fromLTWH(0, s.height - 26 - k / 4, s.width * .45, 60), Paint()..color = dark ? const Color(0xFF1E4256) : const Color(0xFFB9DDF0));
    final road = Paint()
      ..color = dark ? const Color(0xFF3B4C55) : Colors.white
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(-10, 30 + k), Offset(s.width + 10, 62 + k), road);
    c.drawLine(Offset(60 + k, -10), Offset(110 + k, s.height + 10), road);
    c.drawLine(Offset(s.width - 30 - k, -10), Offset(s.width - 70, s.height + 10), road..strokeWidth = 4);
    c.drawLine(Offset(-10, s.height - 20), Offset(s.width + 10, s.height - 40), road);
  }

  @override
  bool shouldRepaint(covariant _MapPainter o) => o.dark != dark || o.seed != seed;
}

/// Shared contacts. Tap one = copy its number.
class ContactBubble extends StatelessWidget {
  const ContactBubble({super.key, required this.m, required this.ink, required this.sub, required this.onTap});
  final Map m;
  final Color ink, sub;
  final void Function(String number, String name) onTap;

  @override
  Widget build(BuildContext context) {
    final all = (m['ct'] as List).whereType<Map>().toList(), more = _n(m['ctMore']);
    return SizedBox(
      width: 220,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final x in all)
          Builder(builder: (_) {
            final name = (x['n'] ?? '').toString(), p = (x['p'] ?? '').toString(), number = p.isEmpty || p.startsWith('+') || p.startsWith('0') ? p : '+$p';
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: number.isEmpty ? null : () => onTap(number, name),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  CircleAvatar(radius: 21, backgroundColor: const Color(0xFF6B7C85), child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name.isEmpty ? tr('k_contact') : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: ink)),
                      if (number.isNotEmpty) Text(number, style: TextStyle(fontSize: 12.5, color: sub)),
                    ]),
                  ),
                  if (number.isNotEmpty) Icon(Icons.chevron_right_rounded, size: 22, color: sub),
                ]),
              ),
            );
          }),
        if (more > 0) Text('+$more', style: TextStyle(fontSize: 12.5, color: sub)),
      ]),
    );
  }
}

/// A poll: the question and its answers (votes are counted in WhatsApp).
class PollBubble extends StatelessWidget {
  const PollBubble({super.key, required this.m, required this.ink, required this.sub});
  final Map m;
  final Color ink, sub;

  @override
  Widget build(BuildContext context) {
    final p = m['poll'] as Map;
    return SizedBox(
      width: 230,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1, right: 6), child: Icon(Icons.poll_rounded, size: 18, color: VC.green)),
          Expanded(child: Text((p['q'] ?? '').toString(), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink))),
        ]),
        for (final o in (p['o'] as List? ?? const []))
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(children: [
              Icon(Icons.radio_button_unchecked_rounded, size: 18, color: sub),
              const SizedBox(width: 8),
              Expanded(child: Text('$o', style: TextStyle(fontSize: 14, color: ink))),
            ]),
          ),
        const SizedBox(height: 4),
      ]),
    );
  }
}
