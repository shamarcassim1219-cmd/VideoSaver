import 'package:flutter/material.dart';

import '../core/ads.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'player_screen.dart';

String _size(int b) => b <= 0 ? '—' : (b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB');
String _count(num n) => n >= 1e6 ? '${(n / 1e6).toStringAsFixed(1)}M' : (n >= 1e3 ? '${(n / 1e3).toStringAsFixed(1)}K' : '$n');
String _dur(int s) => s <= 0 ? '' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

IconData _siteIcon(String site) => switch (site) {
      'TikTok' => Icons.music_note_rounded,
      'Instagram' => Icons.camera_alt_rounded,
      _ => Icons.facebook_rounded,
    };

/// Bottom sheet for one link: preview card (cover, title, plays, likes), Watch video, Download -> quality page.
/// Opened from Home (Get) and when a copied link is found.
class DownloadSheet extends StatefulWidget {
  final String url;
  final bool fromClipboard;
  const DownloadSheet({super.key, required this.url, this.fromClipboard = false});

  static Future<void> show(BuildContext context, String url, {bool fromClipboard = false}) async {
    // downloaded before? ask first
    final before = Downloads.I.downloadedBefore(url);
    if (before != null) {
      final a = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: VC.bg,
          icon: const IconBubble(Icons.download_done_rounded, size: 52),
          title: Text(tr('dlBefore'), textAlign: TextAlign.center),
          content: Text(before.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('cancel'))),
            OutlinedButton(onPressed: () => Navigator.pop(c, 'open'), child: Text(tr('dlOpen'))),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: () => Navigator.pop(c, 'again'), child: Text(tr('dlAgain'))),
          ],
        ),
      );
      if (a == 'open') {
        if (await Downloads.I.exists(before)) return Downloads.I.open(before);
        await Downloads.I.remove(before);
        if (!context.mounted) return;
      } else if (a != 'again' || !context.mounted) {
        return;
      }
    }
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DownloadSheet(url: url, fromClipboard: fromClipboard),
    );
  }

  @override
  State<DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<DownloadSheet> {
  Map<String, dynamic>? _info;
  DlItem? _saved;
  List<DlItem>? _savedPhotos;
  DlItem? _savedAudio;
  String? _error;

  bool get _isPhotoPost => ((_info?['images'] as List?)?.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _info = null;
    });
    try {
      final i = await Downloads.I.meta(widget.url);
      if (mounted) setState(() => _info = i);
    } on DownloadError catch (e) {
      if (mounted) setState(() => _error = e.message.isEmpty ? tr('dlFailed') : e.message);
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<DlItem> Function() job) async {
    try {
      final item = await job();
      if (mounted) setState(() => _saved = item);
    } on DownloadError catch (e) {
      if (mounted) _toast(e.message.isEmpty || e.message == '…' ? tr('dlFailed') : e.message);
    }
  }

  Future<void> _download() async {
    final choice = await QualitySheet.show(context, _info!);
    if (choice == null || !mounted) return;
    // start the download, then show the ad: the download keeps going behind it
    final job = choice['kind'] == 'cover' ? _run(() => Downloads.I.saveCover(_info!)) : _run(() => Downloads.I.save(_info!, choice));
    Ads.I.showInterstitial();
    return job;
  }

  Future<void> _watch() => PlayerScreen.open(context, widget.url, title: (_info?['title'] ?? '').toString());

  Future<void> _savePhotos() async {
    try {
      final items = await Downloads.I.saveAllImages(_info!);
      if (mounted) setState(() => _savedPhotos = items);
    } on DownloadError catch (e) {
      if (mounted) _toast(e.message.isEmpty || e.message == '…' ? tr('dlFailed') : e.message);
    }
  }

  Future<void> _saveAudio() async {
    final opts = ((_info?['audio'] as List?) ?? []).cast<Map>();
    if (opts.isEmpty) return;
    try {
      final item = await Downloads.I.save(_info!, opts.first);
      if (mounted) setState(() => _savedAudio = item);
    } on DownloadError catch (e) {
      if (mounted) _toast(e.message.isEmpty || e.message == '…' ? tr('dlFailed') : e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, Downloads.I]),
        builder: (context, _) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: Text(widget.fromClipboard ? tr('clipFound') : tr('dlVideo'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded, color: VC.sub)),
              ]),
              const SizedBox(height: 6),
              if (_error != null)
                _errorView()
              else if (_info == null)
                _loadingView()
              else if (_isPhotoPost)
                _photoView()
              else
                _readyView(),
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
              child: Center(child: CircularProgressIndicator(color: VC.green)),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr('dlChecking'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(widget.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
        ]),
      );

  Widget _errorView() => VCard(
        child: Column(children: [
          IconBubble(Icons.error_outline_rounded, size: 56, fg: VC.red),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
        ]),
      );

  Widget _pill(IconData icon, String text, {Color bg = Colors.white, Color? fg, VoidCallback? onTap}) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: fg ?? VC.text),
              const SizedBox(width: 5),
              Text(text, style: TextStyle(color: fg ?? VC.text, fontSize: 13, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );

  Widget _stat(IconData icon, Color c, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: c),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
        ]),
      );

  /// TikTok slideshow / IG / FB photo post: a carousel of the slides, "Save all photos" and,
  /// when the post has background music, a separate "Save audio" button.
  Widget _photoView() {
    final i = _info!;
    final images = ((i['images'] as List?) ?? []).cast<String>();
    final audioOpts = ((i['audio'] as List?) ?? []).cast<Map>();
    final site = (i['site'] ?? '').toString();
    final busy = Downloads.I.busy;
    final p = Downloads.I.progress;
    final views = i['views'] as num?, likes = i['likes'] as num?;
    return VCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          child: AspectRatio(
            aspectRatio: 4 / 5,
            child: Stack(fit: StackFit.expand, children: [
              Container(color: VC.logo),
              _PhotoCarousel(images: images, site: site),
              Positioned(left: 10, top: 10, child: _pill(_siteIcon(site), site, fg: VC.green)),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(i['title'].toString(), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            if ((i['by'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(i['by'].toString(), style: TextStyle(fontSize: 14, color: VC.sub, fontWeight: FontWeight.w600)),
            ],
            if (views != null || likes != null) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (views != null) _stat(Icons.visibility_rounded, VC.green, tr('dlPlays', {'n': _count(views)})),
                if (likes != null) _stat(Icons.favorite_rounded, VC.red, tr('dlLikes', {'n': _count(likes)})),
              ]),
            ],
            const SizedBox(height: 16),
            if (busy) ...[
              Text(p == null ? tr('dlPreparing') : tr('dlSaving', {'p': '${(p * 100).clamp(0, 100).round()}'}),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: p, minHeight: 8, color: VC.green, backgroundColor: VC.soft),
              ),
            ] else ...[
              if (_savedPhotos != null) ...[
                Row(children: [
                  Icon(Icons.check_circle_rounded, color: VC.green),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr('dlPhotosSaved'), style: TextStyle(fontWeight: FontWeight.w700, color: VC.green))),
                ]),
                const SizedBox(height: 10),
              ] else
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: VC.green,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _savePhotos,
                  icon: const Icon(Icons.download_rounded),
                  label: Text(tr('dlSavePhotos', {'n': '${images.length}'}), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
                ),
              if (audioOpts.isNotEmpty) ...[
                const SizedBox(height: 10),
                _savedAudio != null
                    ? Row(children: [
                        Icon(Icons.check_circle_rounded, color: VC.green, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(tr('dlDone'), style: TextStyle(fontWeight: FontWeight.w700, color: VC.green))),
                      ])
                    : OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                        onPressed: _saveAudio,
                        icon: const Icon(Icons.music_note_rounded),
                        label: Text(tr('dlSaveAudio')),
                      ),
              ],
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _readyView() {
    final i = _info!;
    final thumb = (i['thumb'] ?? '').toString();
    final dur = _dur(((i['duration'] as num?) ?? 0).toInt());
    final site = (i['site'] ?? '').toString();
    final busy = Downloads.I.busy;
    final p = Downloads.I.progress;
    final views = i['views'] as num?, likes = i['likes'] as num?;
    return VCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // cover
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          child: AspectRatio(
            aspectRatio: 16 / 10,
            child: Stack(fit: StackFit.expand, children: [
              Container(color: VC.logo),
              if (thumb.isNotEmpty) ...[
                Opacity(opacity: 0.35, child: Image.network(thumb, fit: BoxFit.cover, headers: refererFor(site), errorBuilder: (_, __, ___) => const SizedBox())),
                Image.network(thumb, fit: BoxFit.contain, headers: refererFor(site), errorBuilder: (_, __, ___) => const Icon(Icons.movie_rounded, color: Colors.white54, size: 48)),
              ] else
                const Icon(Icons.movie_rounded, color: Colors.white54, size: 48),
              Positioned(left: 10, top: 10, child: _pill(_siteIcon(site), site, fg: VC.green)),
              if (thumb.isNotEmpty)
                Positioned(
                  right: 10,
                  top: 10,
                  child: _pill(Icons.image_rounded, tr('dlSaveCover'),
                      bg: VC.green, fg: Colors.white, onTap: busy ? null : () => _run(() => Downloads.I.saveCover(i))),
                ),
              if (dur.isNotEmpty)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(8)),
                    child: Text(dur, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(i['title'].toString(), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            if ((i['by'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(i['by'].toString(), style: TextStyle(fontSize: 14, color: VC.sub, fontWeight: FontWeight.w600)),
            ],
            if (views != null || likes != null) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (views != null) _stat(Icons.visibility_rounded, VC.green, tr('dlPlays', {'n': _count(views)})),
                if (likes != null) _stat(Icons.favorite_rounded, VC.red, tr('dlLikes', {'n': _count(likes)})),
              ]),
            ],
            const SizedBox(height: 16),
            if (_saved != null) ...[
              Row(children: [
                Icon(Icons.check_circle_rounded, color: VC.green),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('dlDone'), style: TextStyle(fontWeight: FontWeight.w700, color: VC.green))),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: () => Downloads.I.share(_saved!),
                    icon: const Icon(Icons.share_rounded),
                    label: Text(tr('dlShare')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: VC.green, minimumSize: const Size.fromHeight(50)),
                    onPressed: () => Downloads.I.open(_saved!),
                    icon: const Icon(Icons.play_circle_rounded),
                    label: Text(tr('dlOpen')),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              TextButton(onPressed: busy ? null : _download, child: Text(tr('dlMore'))),
            ] else if (busy) ...[
              Text(p == null ? tr('dlPreparing') : tr('dlSaving', {'p': '${(p * 100).clamp(0, 100).round()}'}),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: p, minHeight: 8, color: VC.green, backgroundColor: VC.soft),
              ),
            ] else ...[
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  foregroundColor: VC.text,
                  side: BorderSide(color: VC.line, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _watch,
                icon: Icon(Icons.play_circle_fill_rounded, color: VC.green),
                label: Text(tr('dlWatch'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: VC.green,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _download,
                icon: const Icon(Icons.download_rounded),
                label: Text(tr('dlDownload'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// "Choose download quality": Audio / Video / Cover tabs. Returns the chosen option, or {'kind': 'cover'}.
class QualitySheet extends StatefulWidget {
  final Map<String, dynamic> info;
  const QualitySheet({super.key, required this.info});

  static Future<Map?> show(BuildContext context, Map<String, dynamic> info) => showModalBottomSheet<Map>(
        context: context,
        isScrollControlled: true,
        backgroundColor: VC.bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => QualitySheet(info: info),
      );

  @override
  State<QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends State<QualitySheet> {
  int _tab = 1; // 0 audio, 1 video, 2 cover

  List<Map> get _video => ((widget.info['video'] as List?) ?? []).cast<Map>();
  List<Map> get _audio => ((widget.info['audio'] as List?) ?? []).cast<Map>();
  bool get _hasCover => (widget.info['thumb'] ?? '').toString().isNotEmpty;

  Widget _tabBtn(int n, IconData icon, String text) {
    final on = _tab == n;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = n),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: on ? const [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2))] : null,
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: on ? VC.green : VC.sub),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: on ? VC.green : VC.sub)),
          ]),
        ),
      ),
    );
  }

  Widget _option(String badge, String title, String sub, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: VC.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
              child: Row(children: [
                Container(
                  width: 56,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text(badge, textAlign: TextAlign.center, style: TextStyle(color: VC.green, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(sub, style: TextStyle(fontSize: 13, color: VC.sub, fontWeight: FontWeight.w600)),
                  ]),
                ),
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle),
                  child: const Icon(Icons.download_rounded, color: Colors.white),
                ),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = _tab == 0 ? _audio : (_tab == 1 ? _video : const <Map>[]);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 14),
            Row(children: [
              IconBubble(Icons.download_rounded, size: 48, bg: VC.greenSoft, fg: VC.green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('dlChooseQuality'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(widget.info['title'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub)),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: VC.segment, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                _tabBtn(0, Icons.music_note_rounded, tr('dlAudio')),
                _tabBtn(1, Icons.videocam_rounded, tr('dlVideoTab')),
                _tabBtn(2, Icons.image_rounded, tr('dlCover')),
              ]),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                if (_tab == 2)
                  _hasCover
                      ? _option('JPG', tr('dlCoverItem'), tr('dlCoverSub'), () => Navigator.pop(context, {'kind': 'cover'}))
                      : Padding(padding: const EdgeInsets.all(20), child: Text(tr('dlNoOption'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)))
                else if (list.isEmpty)
                  Padding(padding: const EdgeInsets.all(20), child: Text(tr('dlNoOption'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)))
                else
                  for (final o in list)
                    _option(
                      o['ext'].toString().toUpperCase(),
                      o['label'].toString(),
                      tr('dlSize', {'s': _size(((o['size'] as num?) ?? 0).toInt())}),
                      () => Navigator.pop(context, o),
                    ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Swipeable slides for a photo post, with a dot indicator and a "2 / 7" counter.
class _PhotoCarousel extends StatefulWidget {
  final List<String> images;
  final String site;
  const _PhotoCarousel({required this.images, this.site = ''});

  @override
  State<_PhotoCarousel> createState() => _PhotoCarouselState();
}

class _PhotoCarouselState extends State<_PhotoCarousel> {
  final _ctrl = PageController();
  int _page = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.images.length;
    return Stack(fit: StackFit.expand, children: [
      PageView.builder(
        controller: _ctrl,
        itemCount: n,
        onPageChanged: (p) => setState(() => _page = p),
        itemBuilder: (_, idx) => Image.network(
          widget.images[idx],
          headers: refererFor(widget.site),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.image_rounded, color: Colors.white54, size: 48),
          loadingBuilder: (_, child, progress) => progress == null ? child : const Center(child: CircularProgressIndicator()),
        ),
      ),
      if (n > 1)
        Positioned(
          right: 10,
          top: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(8)),
            child: Text('${_page + 1} / $n', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        ),
      if (n > 1)
        Positioned(
          bottom: 10,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              n,
              (idx) => Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: idx == _page ? Colors.white : const Color(0x80FFFFFF),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
