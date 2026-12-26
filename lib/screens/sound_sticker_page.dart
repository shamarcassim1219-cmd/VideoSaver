import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/native.dart';
import '../core/theme.dart';
import '../core/lang.dart';

/// Sound sticker maker (Pro tool): a sticker + a sound, sent as ONE WhatsApp message.
/// Sticker: a gallery photo / video, or a sticker kept from your chats.
/// Sound: a file from the phone, a TikTok link, or the video's own sound.
/// The result goes to your own WhatsApp chat (or a number you type); there, long-press it and tap "Add to favourites".
class SoundStickerPage extends StatefulWidget {
  const SoundStickerPage({super.key});
  @override
  State<SoundStickerPage> createState() => _SoundStickerPageState();
}

enum _Snd { phone, tiktok, video, library }

class _SoundStickerPageState extends State<SoundStickerPage> {
  static const _maxMedia = 10 * 1024 * 1024;
  static const _maxAudio = 8 * 1024 * 1024;

  Uint8List? _media;
  String _kind = 'image'; // image | video
  String _mediaName = '';
  // a picked video is cut to the chosen part and made small on the phone, already while the rest is filled in
  String _videoPath = '';
  Future<String?>? _clip;
  String _clipOf = ''; // which video and part [_clip] is
  String? _mid; // a sticker kept from the chats
  Uint8List? _audio;
  String _audioName = '';
  _Snd _snd = _Snd.library;
  final _link = TextEditingController();
  final _to = TextEditingController();
  // the part of the sound that is used (start .. end, 1 to 8 s); _sDur = length of the sound (0 = not known yet)
  RangeValues _sRange = const RangeValues(0, 8);
  double _sDur = 0;
  String _sfxId = ''; // a sound effect from the server's library
  String _sfxName = '';
  List<String> _saved = []; // numbers sent to before (newest first), kept on this phone
  // the picked video: a preview you can play, and the part of it (start .. end, at most 8 s) that becomes the sticker
  VideoPlayerController? _vc;
  // preview of the picked sound (phone file or library effect): plays the same part that is used (start .. start + 8 s)
  VideoPlayerController? _pc;
  bool _previewing = false;
  double _dur = 0; // length of the video in seconds (0 = unknown)
  RangeValues _range = const RangeValues(0, 8);
  bool _wasPlaying = false;
  bool _busy = false;
  String _msg = '';
  bool _ok = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    try {
      final p = await SharedPreferences.getInstance();
      final l = p.getStringList('soundsticker_numbers') ?? [];
      if (mounted) setState(() => _saved = l);
    } catch (_) {}
  }

  Future<void> _storeSaved(List<String> l) async {
    setState(() => _saved = l);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('soundsticker_numbers', l);
    } catch (_) {}
  }

  void _remember(String n) {
    if (n.isEmpty) return;
    _storeSaved([n, ..._saved.where((x) => x != n)].take(10).toList());
  }

  Future<void> _disposeVideo() async {
    final c = _vc;
    _vc = null;
    _dur = 0;
    _range = const RangeValues(0, 8);
    _wasPlaying = false;
    await c?.dispose();
  }

  Future<void> _initVideo(String path) async {
    await _disposeVideo();
    try {
      final c = VideoPlayerController.file(File(path));
      await c.initialize();
      await c.setLooping(false);
      final d = c.value.duration.inMilliseconds / 1000.0;
      c.addListener(() {
        final v = c.value;
        // keep playing only the chosen part: at its end, go back to its start
        if (v.isPlaying && v.position.inMilliseconds / 1000.0 >= _range.end) {
          c.seekTo(Duration(milliseconds: (_range.start * 1000).round()));
        }
        if (v.isPlaying != _wasPlaying && mounted) setState(() => _wasPlaying = v.isPlaying);
      });
      _vc = c;
      if (mounted) {
        setState(() {
          _dur = d;
          _range = RangeValues(0, d > 0 ? (d < 8 ? d : 8.0) : 8.0);
        });
      }
    } catch (_) {
      _vc = null; // no preview, the range slider still works
    }
  }

  Future<void> _togglePreview() async {
    final c = _vc;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      await c.setVolume(_snd == _Snd.video ? 1 : 0);
      await c.seekTo(Duration(milliseconds: (_range.start * 1000).round()));
      await Native.speaker();
      await c.play();
    }
  }

  // the two ends of the clip: at least 1 s and at most 8 s apart; the video jumps to the end you moved so you can see it
  void _onRange(RangeValues r) {
    var a = r.start, b = r.end;
    final startMoved = (a - _range.start).abs() > (b - _range.end).abs();
    if (b - a > 8) { if (startMoved) { b = a + 8; } else { a = b - 8; } }
    if (b - a < 1) { if (startMoved) { a = b - 1; } else { b = a + 1; } }
    final max = _dur > 0 ? _dur : 60.0;
    a = a.clamp(0.0, max - 1 < 0 ? 0.0 : max - 1).toDouble();
    b = b.clamp(a + 1 > max ? max : a + 1, max).toDouble();
    setState(() => _range = RangeValues(a, b));
    final c = _vc;
    if (c != null && c.value.isInitialized) {
      c.pause();
      c.seekTo(Duration(milliseconds: ((startMoved ? a : (b - 0.3 < a ? a : b - 0.3)) * 1000).round()));
    }
  }

  @override
  void dispose() {
    Native.clipCancel();
    _dropClip();
    _vc?.dispose();
    _pc?.dispose();
    _link.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _stopPreview() async {
    final c = _pc;
    _pc = null;
    if (mounted && _previewing) setState(() => _previewing = false);
    try {
      await c?.dispose();
    } catch (_) {}
  }

  /// A player for the picked sound (phone file or library effect); null when there is nothing to play.
  Future<VideoPlayerController?> _soundController() async {
    if (_snd == _Snd.phone && _audio != null) {
      var ext = _audioName.contains('.') ? _audioName.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') : '';
      if (ext.isEmpty) ext = 'mp3';
      final f = File('${Directory.systemTemp.path}/ss_preview.$ext');
      await f.writeAsBytes(_audio!, flush: true);
      return VideoPlayerController.file(f);
    }
    if (_snd == _Snd.library && _sfxId.isNotEmpty) {
      return VideoPlayerController.networkUrl(Uri.parse(BotApi.I.sfxUrl(_sfxId)), httpHeaders: BotApi.I.headers);
    }
    return null;
  }

  /// Reads the length of the picked sound, so the crop slider covers exactly the sound (and starts on its first 8 s).
  Future<void> _probeSound() async {
    if (mounted) setState(() {
      _sDur = 0;
      _sRange = const RangeValues(0, 8);
    });
    VideoPlayerController? c;
    try {
      c = await _soundController();
      if (c == null) return;
      await c.initialize();
      final d = c.value.duration.inMilliseconds / 1000.0;
      if (mounted && d > 0) setState(() {
        _sDur = d;
        _sRange = RangeValues(0, d < 8 ? d : 8);
      });
    } catch (_) {
      // length unknown: the slider simply covers 60 s
    } finally {
      try {
        await c?.dispose();
      } catch (_) {}
    }
  }

  /// Crop of the sound: the two ends stay 1 to 8 s apart (like the video clip).
  void _onSoundRange(RangeValues r) {
    if (_previewing) _stopPreview(); // the next play uses the new part
    final max = _sDur > 0 ? _sDur : 60.0;
    if (max <= 1) {
      setState(() => _sRange = RangeValues(0, max));
      return;
    }
    var a = r.start, b = r.end;
    final startMoved = (a - _sRange.start).abs() > (b - _sRange.end).abs();
    if (b - a > 8) { if (startMoved) { b = a + 8; } else { a = b - 8; } }
    if (b - a < 1) { if (startMoved) { a = b - 1; } else { b = a + 1; } }
    a = a.clamp(0.0, max - 1).toDouble();
    b = b.clamp(a + 1, max).toDouble();
    setState(() => _sRange = RangeValues(a, b));
  }

  /// Plays the picked sound so it can be heard before sending (from the chosen start, at most 8 s: what the sticker will use).
  Future<void> _previewSound() async {
    if (_previewing) {
      await _stopPreview();
      return;
    }
    await _stopPreview();
    final VideoPlayerController? made;
    try {
      made = await _soundController();
    } catch (_) {
      _say(tx('Could not play this sound.'));
      return;
    }
    if (made == null) return;
    final c = made;
    await _vc?.pause(); // the sticker video preview must not play over it
    _pc = c;
    if (mounted) setState(() => _previewing = true);
    try {
      await c.initialize();
      final from = Duration(milliseconds: (_sRange.start * 1000).round());
      final to = Duration(milliseconds: (_sRange.end * 1000).round());
      await c.seekTo(from);
      c.addListener(() {
        final v = c.value;
        if (_pc == c && v.isInitialized && (v.position >= to || (v.duration > Duration.zero && v.position >= v.duration))) _stopPreview();
      });
      await Native.speaker();
      await c.play();
    } catch (_) {
      if (_pc == c) {
        await _stopPreview();
        _say(tx('Could not play this sound.'));
      }
    }
  }

  void _say(String m, {bool ok = false}) {
    if (mounted) setState(() {
      _msg = m;
      _ok = ok;
    });
  }

  Future<void> _pickPhoto() async {
    // a sticker is 512 points wide: a big photo is only slow to send
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024);
    if (x == null) return;
    final b = await x.readAsBytes();
    if (b.length > _maxMedia) {
      _say(tx('That photo is too big (max 10 MB).'));
      return;
    }
    await _disposeVideo();
    if (mounted) setState(() {
      _media = b;
      _kind = 'image';
      _mediaName = x.name;
      _mid = null;
      _msg = '';
    });
  }

  Future<void> _pickVideo() async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    if (mounted) setState(() {
      _media = Uint8List(0); // the file itself is read when it is sent
      _videoPath = x.path;
      _kind = 'video';
      _mediaName = x.name;
      _mid = null;
      _msg = '';
    });
    await _initVideo(x.path);
    _makeClip();
  }

  /// Starts cutting the chosen part (or gives the cut that is already running for it).
  Future<String?> _makeClip() {
    final of = '$_videoPath ${_range.start.toStringAsFixed(1)} ${_range.end.toStringAsFixed(1)}';
    if (_clip == null || _clipOf != of) {
      _dropClip();
      _clipOf = of;
      _clip = Native.clipVideo(_videoPath, startMs: (_range.start * 1000).round(), endMs: (_range.end * 1000).round(), side: 512, bitrate: 900000);
    }
    return _clip!;
  }

  void _dropClip() {
    _clip?.then((p) async {
      if (p != null) await File(p).delete();
    }).then((_) {}, onError: (_) {});
    _clip = null;
    _clipOf = '';
  }

  /// The video part to send: (bytes, is it cut already). Null = too big.
  Future<(Uint8List, bool)?> _videoBytes() async {
    final p = await _makeClip();
    if (p != null) {
      try {
        return (await File(p).readAsBytes(), true);
      } catch (_) {}
    }
    final whole = File(_videoPath);
    return await whole.length() > _maxMedia ? null : (await whole.readAsBytes(), false);
  }

  Future<void> _pickKept() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _KeptStickers(),
    );
    if (id == null) return;
    await _disposeVideo();
    if (mounted) setState(() {
      _mid = id;
      _media = null;
      _kind = 'image';
      _mediaName = '';
      _msg = '';
    });
  }

  /// Phone sound: ask where it comes from - the files, or a video in the gallery (its sound is taken).
  Future<void> _chooseSound() async {
    final c = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.folder_open_rounded), title: Text(tx('Files (audio)')), subtitle: const Text('mp3, m4a, ogg ...'), onTap: () => Navigator.pop(ctx, 'files')),
          ListTile(leading: const Icon(Icons.video_library_rounded), title: Text(tx('Gallery (a video)')), subtitle: Text(tx("Its sound is used")), onTap: () => Navigator.pop(ctx, 'gallery')),
        ]),
      ),
    );
    if (c == 'files') await _pickAudio();
    if (c == 'gallery') await _pickSoundFromVideo();
  }

  Future<void> _pickSoundFromVideo() async {
    await _stopPreview();
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    final b = await x.readAsBytes();
    if (b.length > _maxMedia) {
      _say(tx('That video is too big (max 10 MB). Pick a shorter one.'));
      return;
    }
    if (mounted) setState(() {
      _audio = b;
      _audioName = x.name;
      _msg = '';
    });
    _probeSound();
  }

  Future<void> _pickSfx() async {
    await _stopPreview();
    final r = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _SfxPicker(),
    );
    if (r == null) return;
    if (mounted) setState(() {
      _sfxId = r['id'] ?? '';
      _sfxName = r['name'] ?? '';
      _msg = '';
    });
    _probeSound();
  }

  Future<void> _pickAudio() async {
    await _stopPreview();
    final group = XTypeGroup(label: tx('Audio'), mimeTypes: <String>['audio/*'], uniformTypeIdentifiers: <String>['public.audio']);
    final f = await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
    if (f == null) return;
    final b = await f.readAsBytes();
    if (b.length > _maxAudio) {
      _say(tx('That sound file is too big (max 8 MB).'));
      return;
    }
    if (mounted) setState(() {
      _audio = b;
      _audioName = f.name;
      _msg = '';
    });
    _probeSound();
  }

  Future<void> _send() async {
    await _stopPreview();
    if (_media == null && _mid == null) {
      _say(tx('Pick a sticker first.'));
      return;
    }
    if (_snd == _Snd.phone && _audio == null) {
      _say(tx('Pick a sound from your phone.'));
      return;
    }
    if (_snd == _Snd.library && _sfxId.isEmpty) {
      _say(tx('Pick a sound effect from the library.'));
      return;
    }
    if (_snd == _Snd.tiktok && !_link.text.toLowerCase().contains('tiktok.com')) {
      _say(tx('Paste a TikTok link.'));
      return;
    }
    if (_snd == _Snd.video && !(_media != null && _kind == 'video')) {
      _say(tx("Pick a video from the gallery to use the video's own sound."));
      return;
    }
    final to = BotApi.fixNumber(_to.text);
    if (_to.text.trim().isNotEmpty && !RegExp(r'^\d{9,15}$').hasMatch(to)) {
      _say(tx('Enter the number with its country code, like 94711234567.'));
      return;
    }
    setState(() {
      _busy = true;
      _msg = '';
    });
    try {
      final isVideo = _media != null && _kind == 'video';
      final v = isVideo ? await _videoBytes() : null;
      if (isVideo && v == null) {
        _say(tx('That video is too big (max 10 MB). Pick a shorter one.'));
        return;
      }
      final r = await BotApi.I.api('/api/soundsticker', body: {
        if (_media != null) 'media': base64Encode(v?.$1 ?? _media!),
        if (_mid != null) 'mid': _mid,
        'kind': _kind,
        if (_snd == _Snd.phone && _audio != null) 'audio': base64Encode(_audio!),
        if (_snd == _Snd.tiktok) 'tiktok': _link.text.trim(),
        if (_snd == _Snd.library) 'sfx': _sfxId,
        if (_snd != _Snd.video) 'start': double.parse(_sRange.start.toStringAsFixed(1)),
        if (_snd != _Snd.video) 'soundLen': double.parse((_sRange.end - _sRange.start).toStringAsFixed(1)),
        if (isVideo) 'clipStart': v!.$2 ? 0 : double.parse(_range.start.toStringAsFixed(1)),
        if (isVideo) 'clipLen': double.parse((_range.end - _range.start).toStringAsFixed(1)),
        if (to.isNotEmpty) 'to': to,
      });
      _remember(to);
      final where = to.isEmpty ? tx('your own WhatsApp chat') : to;
      if (r['mode'] == 'two') {
        _say(tx('WhatsApp did not take it as one sound sticker, so the sticker and its voice were sent as two messages to {where}.', {'where': where}), ok: true);
      } else {
        _say(tx('Sent to {where}. Open it, long-press the sticker and tap "Add to favourites" to keep it in your stickers.', {'where': where}), ok: true);
      }
    } on BotError catch (e) {
      _say(e.message);
    } catch (_) {
      _say(tx('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          ...children,
        ]),
      );

  Widget _preview() {
    Widget inner;
    if (_mid != null) {
      inner = Image.network(BotApi.I.mediaUrl(_mid!), headers: BotApi.I.headers, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded));
    } else if (_media != null && _kind == 'image') {
      inner = Image.memory(_media!, fit: BoxFit.contain);
    } else if (_media != null && _vc != null && _vc!.value.isInitialized) {
      inner = GestureDetector(
        onTap: _togglePreview,
        child: Stack(alignment: Alignment.center, children: [
          AspectRatio(aspectRatio: _vc!.value.aspectRatio > 0 ? _vc!.value.aspectRatio : 1, child: VideoPlayer(_vc!)),
          if (!_wasPlaying) const Icon(Icons.play_circle_fill_rounded, size: 52, color: Colors.white70),
        ]),
      );
    } else if (_media != null) {
      inner = Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.movie_rounded, size: 44),
        const SizedBox(height: 4),
        Text(_mediaName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: VC.sub)),
      ]);
    } else {
      inner = Icon(Icons.emoji_emotions_rounded, size: 44, color: VC.sub);
    }
    return Center(
      child: Container(
        width: 150,
        height: 150,
        decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.all(8),
        child: Center(child: inner),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tx('Sound sticker'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
        children: [
          _card(tx('1. Sticker'), [
            _preview(),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: _busy ? null : _pickPhoto, icon: const Icon(Icons.photo_rounded), label: Text(tx('Photo'))),
              OutlinedButton.icon(onPressed: _busy ? null : _pickVideo, icon: const Icon(Icons.videocam_rounded), label: Text(tx('Video / GIF'))),
              OutlinedButton.icon(onPressed: _busy ? null : _pickKept, icon: const Icon(Icons.emoji_emotions_rounded), label: Text(tx('My WhatsApp stickers'))),
            ]),
            if (_media != null && _kind == 'video') ...[
              const SizedBox(height: 12),
              Text('${tx('Tap the picture to play.')} ${_range.start.toStringAsFixed(1)} s – ${_range.end.toStringAsFixed(1)} s (${(_range.end - _range.start).toStringAsFixed(1)} s / 8 s)', style: TextStyle(fontSize: 12.5, color: VC.sub)),
              RangeSlider(
                values: RangeValues(_range.start.clamp(0.0, _dur > 0 ? _dur : 60.0).toDouble(), _range.end.clamp(0.0, _dur > 0 ? _dur : 60.0).toDouble()),
                min: 0,
                max: _dur > 0 ? _dur : 60.0,
                divisions: ((_dur > 0 ? _dur : 60.0) * 10).round().clamp(1, 3000),
                labels: RangeLabels('${_range.start.toStringAsFixed(1)} s', '${_range.end.toStringAsFixed(1)} s'),
                onChanged: _busy ? null : _onRange,
                onChangeEnd: _busy ? null : (_) => _makeClip(),
              ),
              Text(tx('The sticker is always silent. Its sound is chosen in step 2. The longest clip is 8 seconds.'), style: TextStyle(fontSize: 11.5, color: VC.sub)),
            ],
          ]),
          _card(tx('2. Sound'), [
            SegmentedButton<_Snd>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: _Snd.library, label: Text(tx('Library'))),
                ButtonSegment(value: _Snd.phone, label: Text(tx('Phone'))),
                ButtonSegment(value: _Snd.tiktok, label: Text('TikTok')),
                ButtonSegment(value: _Snd.video, label: Text(tx('Video'))),
              ],
              selected: {_snd},
              onSelectionChanged: _busy ? null : (s) {
                _stopPreview();
                setState(() => _snd = s.first);
                _probeSound();
              },
            ),
            const SizedBox(height: 12),
            if (_snd == _Snd.library)
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickSfx,
                icon: const Icon(Icons.queue_music_rounded),
                label: Text(_sfxName.isEmpty ? tx('Pick a sound effect') : _sfxName, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            if (_snd == _Snd.phone)
              OutlinedButton.icon(
                onPressed: _busy ? null : _chooseSound,
                icon: const Icon(Icons.library_music_rounded),
                label: Text(_audioName.isEmpty ? tx('Pick a sound (files or gallery)') : _audioName, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            if ((_snd == _Snd.phone && _audio != null) || (_snd == _Snd.library && _sfxId.isNotEmpty)) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _previewSound,
                icon: Icon(_previewing ? Icons.stop_rounded : Icons.play_arrow_rounded),
                label: Text(_previewing ? tx('Stop') : '${tx('Play sound')} (${_sRange.start.toStringAsFixed(1)} s – ${_sRange.end.toStringAsFixed(1)} s)'),
              ),
            ],
            if (_snd == _Snd.tiktok)
              TextField(
                controller: _link,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(labelText: tx('TikTok link'), hintText: 'https://vt.tiktok.com/...', border: OutlineInputBorder()),
              ),
            if (_snd == _Snd.video)
              Text(tx("The sound of the video you picked above, for the part you chose, is used."), style: TextStyle(fontSize: 12.5, color: VC.sub)),
            if (_snd != _Snd.video) ...[
              const SizedBox(height: 10),
              Text('${tx('Sound clip')}: ${_sRange.start.toStringAsFixed(1)} s – ${_sRange.end.toStringAsFixed(1)} s (${(_sRange.end - _sRange.start).toStringAsFixed(1)} s / 8 s)', style: TextStyle(fontSize: 12.5, color: VC.sub)),
              Builder(builder: (_) {
                final max = _sDur > 0 ? _sDur : 60.0;
                return RangeSlider(
                  values: RangeValues(_sRange.start.clamp(0.0, max).toDouble(), _sRange.end.clamp(0.0, max).toDouble()),
                  min: 0,
                  max: max,
                  divisions: (max * 10).round().clamp(1, 3000),
                  labels: RangeLabels('${_sRange.start.toStringAsFixed(1)} s', '${_sRange.end.toStringAsFixed(1)} s'),
                  onChanged: _busy ? null : _onSoundRange,
                );
              }),
            ],
          ]),
          _card(tx('3. Send to'), [
            TextField(
              controller: _to,
              enabled: !_busy,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: tx('Number (empty = your own chat)'), hintText: '94711234567', border: OutlineInputBorder()),
            ),
            if (_saved.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(tx('Saved numbers (tap to use, x to remove)'), style: TextStyle(fontSize: 12, color: VC.sub)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final n in _saved)
                  InputChip(
                    label: Text(n),
                    onPressed: _busy ? null : () => setState(() => _to.text = n),
                    onDeleted: _busy ? null : () => _storeSaved(_saved.where((x) => x != n).toList()),
                  ),
              ]),
            ],
          ]),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _busy ? null : _send,
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Icon(Icons.send_rounded),
              label: Text(_busy ? tx('Making your sound sticker...') : tx('Make & send')),
            ),
          ),
          if (_msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(_msg, style: TextStyle(fontSize: 13.5, color: _ok ? VC.green : VC.red, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }
}

/// The stickers kept on the bot server from your chats (the ones that arrived while the bot was running).
class _KeptStickers extends StatefulWidget {
  const _KeptStickers();
  @override
  State<_KeptStickers> createState() => _KeptStickersState();
}

class _KeptStickersState extends State<_KeptStickers> {
  // the last list stays in memory while the app is open, so the next time the sheet opens at once and refreshes in the background
  static List<String>? _lastIds;
  static String _lastFor = '';
  List<String>? _ids = _lastFor == BotApi.I.number ? _lastIds : null;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.api('/api/soundsticker/list');
      // each sticker once (the server also does this; this keeps an old server from showing the same id twice)
      final l = <String>{...((r['stickers'] as List?) ?? []).map((e) => e.toString())}.toList();
      _lastIds = l;
      _lastFor = BotApi.I.number;
      if (mounted) setState(() {
        _ids = l;
        _err = '';
      });
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted && _ids == null) setState(() => _err = tx('Could not load your stickers.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.7;
    Widget body;
    if (_err.isNotEmpty) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err, textAlign: TextAlign.center)));
    } else if (_ids == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_ids!.isEmpty) {
      body = Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tx('No stickers kept yet. Stickers that arrive in your chats while the bot is running show up here.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))));
    } else {
      // built only for the stickers on screen, small pictures, kept on the phone after the first load
      final ids = _ids!;
      body = GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8),
        padding: const EdgeInsets.all(12),
        itemCount: ids.length,
        itemBuilder: (_, i) {
          final id = ids[i];
          return InkWell(
            onTap: () => Navigator.of(context).pop(id),
            child: Container(
              decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.all(6),
              child: CachedNetworkImage(
                imageUrl: BotApi.I.mediaUrl(id),
                cacheKey: 'stk-${BotApi.I.number}-$id',
                httpHeaders: BotApi.I.headers,
                memCacheWidth: 240,
                fit: BoxFit.contain,
                fadeInDuration: const Duration(milliseconds: 120),
                placeholder: (_, __) => const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                errorWidget: (_, __, ___) => const Icon(Icons.broken_image_rounded),
              ),
            ),
          );
        },
      );
    }
    return SizedBox(
      height: h,
      child: Column(children: [
        const SizedBox(height: 14),
        Text(tx('My WhatsApp stickers'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Expanded(child: body),
      ]),
    );
  }
}

/// The sound-effect library kept on the bot server (like WhatsApp's "Add sound" list): search, play a preview, tap to choose.
class _SfxPicker extends StatefulWidget {
  const _SfxPicker();
  @override
  State<_SfxPicker> createState() => _SfxPickerState();
}

class _SfxPickerState extends State<_SfxPicker> {
  List<Map<String, String>>? _all;
  String _err = '';
  String _q = '';
  String _cat = ''; // category chip ('' = all)
  String? _playing;
  VideoPlayerController? _vc;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.api('/api/soundsticker/sfx');
      final l = ((r['sounds'] as List?) ?? [])
          .map((e) => <String, String>{
                'id': (e as Map)['id'].toString(),
                'name': e['name'].toString(),
                'cat': (e['cat'] ?? '').toString(),
              })
          .toList();
      if (mounted) setState(() => _all = l);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted) setState(() => _err = tx('Could not load the sounds.'));
    }
  }

  Future<void> _play(String id) async {
    final old = _vc;
    _vc = null;
    await old?.dispose();
    if (_playing == id) {
      if (mounted) setState(() => _playing = null);
      return;
    }
    final c = VideoPlayerController.networkUrl(Uri.parse(BotApi.I.sfxUrl(id)), httpHeaders: BotApi.I.headers);
    _vc = c;
    if (mounted) setState(() => _playing = id);
    try {
      await c.initialize();
      c.addListener(() {
        final v = c.value;
        if (v.isInitialized && v.duration > Duration.zero && v.position >= v.duration && mounted && _playing == id) setState(() => _playing = null);
      });
      await Native.speaker();
      await c.play();
    } catch (_) {
      if (mounted) setState(() => _playing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.85;
    final q = _q.trim().toLowerCase();
    final cats = <String>{for (final s in _all ?? const <Map<String, String>>[]) if (s['cat']!.isNotEmpty) s['cat']!}.toList()..sort();
    final list = (_all ?? []).where((s) => (_cat.isEmpty || s['cat'] == _cat) && (q.isEmpty || s['name']!.toLowerCase().contains(q) || s['cat']!.toLowerCase().contains(q))).toList();
    Widget body;
    if (_err.isNotEmpty) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err, textAlign: TextAlign.center)));
    } else if (_all == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_all!.isEmpty) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tx('No sound effects on the server yet. Add audio files to the server\'s sounds folder.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))));
    } else if (list.isEmpty) {
      body = Center(child: Text(tx('Nothing found'), style: TextStyle(color: VC.sub)));
    } else {
      body = ListView.builder(
        itemCount: list.length,
        itemBuilder: (_, i) {
          final s = list[i];
          final on = _playing == s['id'];
          return ListTile(
            leading: IconButton(
              icon: Icon(on ? Icons.stop_circle_rounded : Icons.play_circle_rounded, size: 34),
              onPressed: () => _play(s['id']!),
            ),
            title: Text(s['name']!, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: s['cat']!.isEmpty ? null : Text(s['cat']!),
            onTap: () => Navigator.of(context).pop(<String, String>{'id': s['id']!, 'name': s['name']!}),
          );
        },
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: h,
        child: Column(children: [
          const SizedBox(height: 14),
          Text(tx('Sound effects'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: _all == null ? tx('Search sounds') : tx('Search {n} sounds', {'n': '${_all!.length}'}),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          if (cats.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final c in ['', ...cats])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(c.isEmpty ? tx('All') : c),
                        selected: _cat == c,
                        onSelected: (_) => setState(() => _cat = c),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(child: body),
        ]),
      ),
    );
  }
}
