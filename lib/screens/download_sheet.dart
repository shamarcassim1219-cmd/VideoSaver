import 'package:flutter/material.dart';

import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Bottom sheet for one link: gets the video, shows a preview card, then Play / Download.
/// Opened from Home (Get) and when a copied link is found.
class DownloadSheet extends StatefulWidget {
  final String url;
  final bool fromClipboard;
  const DownloadSheet({super.key, required this.url, this.fromClipboard = false});

  static Future<void> show(BuildContext context, String url, {bool fromClipboard = false}) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: VC.bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => DownloadSheet(url: url, fromClipboard: fromClipboard),
      );

  @override
  State<DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<DownloadSheet> {
  Map<String, dynamic>? _info;
  DlItem? _saved;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    setState(() {
      _error = null;
      _info = null;
    });
    try {
      final i = await Downloads.I.prepare(widget.url);
      if (mounted) setState(() => _info = i);
    } on DownloadError catch (e) {
      if (mounted) setState(() => _error = e.message.isEmpty ? tr('dlFailed') : e.message);
    }
  }

  Future<void> _download() async {
    try {
      final item = await Downloads.I.save(_info!);
      if (mounted) setState(() => _saved = item);
    } on DownloadError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message.isEmpty || e.message == '…' ? tr('dlFailed') : e.message)));
      }
    }
  }

  static String _dur(int s) => s <= 0 ? '' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  static String _size(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

  IconData get _siteIcon => switch (Downloads.siteOf(widget.url)) {
        'TikTok' => Icons.music_note_rounded,
        'Instagram' => Icons.camera_alt_rounded,
        _ => Icons.facebook_rounded,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, Downloads.I]),
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2))),
              ),
              const SizedBox(height: 14),
              Row(children: [
                IconBubble(_siteIcon, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(widget.fromClipboard ? tr('clipFound') : Downloads.siteOf(widget.url),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: VC.sub)),
              ]),
              const SizedBox(height: 12),
              if (_error != null) _errorView() else if (_info == null) _loadingView() else _readyView(),
            ]),
          ),
        ),
      );

  Widget _loadingView() => VCard(
        child: Column(children: [
          AspectRatio(
            aspectRatio: 16 / 10,
            child: Container(
              decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(14)),
              child: const Center(child: CircularProgressIndicator(color: VC.green)),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr('dlChecking'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(widget.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: VC.sub)),
        ]),
      );

  Widget _errorView() => VCard(
        child: Column(children: [
          const IconBubble(Icons.error_outline_rounded, size: 56, fg: VC.red),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: VC.sub)),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: _prepare, child: Text(tr('retry'))),
        ]),
      );

  Widget _readyView() {
    final i = _info!;
    final thumb = (i['thumb'] ?? '').toString();
    final dur = _dur(((i['duration'] as num?) ?? 0).toInt());
    final busy = Downloads.I.busy;
    final p = Downloads.I.progress;
    return VCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // preview: tap to play
        GestureDetector(
          onTap: () => Downloads.I.play(i),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(fit: StackFit.expand, children: [
                Container(color: VC.logo),
                if (thumb.isNotEmpty)
                  Image.network(thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
                Container(color: Colors.black26),
                Center(
                  child: Container(
                    width: 62,
                    height: 62,
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, size: 40, color: VC.green),
                  ),
                ),
                if (dur.isNotEmpty)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                      child: Text(dur, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(i['title'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              [if ((i['by'] ?? '').toString().isNotEmpty) i['by'].toString(), _size(((i['size'] as num?) ?? 0).toInt())].join('  ·  '),
              style: const TextStyle(fontSize: 13, color: VC.sub),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        if (_saved != null) ...[
          Row(children: [
            const Icon(Icons.check_circle_rounded, color: VC.green),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('dlDone'), style: const TextStyle(fontWeight: FontWeight.w600, color: VC.green))),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => Downloads.I.share(_saved!),
                icon: const Icon(Icons.share_rounded),
                label: Text(tr('dlShare')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: VC.green, minimumSize: const Size.fromHeight(48)),
                onPressed: () => Downloads.I.open(_saved!),
                icon: const Icon(Icons.play_circle_rounded),
                label: Text(tr('dlOpen')),
              ),
            ),
          ]),
        ] else if (busy) ...[
          Text(tr('dlSaving', {'p': '${((p ?? 0) * 100).clamp(0, 100).round()}'}), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: p, minHeight: 8, color: VC.green, backgroundColor: VC.soft),
          ),
        ] else
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => Downloads.I.play(i),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(tr('dlPlay')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: VC.green, minimumSize: const Size.fromHeight(50)),
                onPressed: _download,
                icon: const Icon(Icons.download_rounded),
                label: Text(tr('dlDownload')),
              ),
            ),
          ]),
      ]),
    );
  }
}
