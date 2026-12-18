import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/theme.dart';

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
  String? _mid; // a sticker kept from the chats
  Uint8List? _audio;
  String _audioName = '';
  _Snd _snd = _Snd.library;
  final _link = TextEditingController();
  final _to = TextEditingController();
  double _start = 0;
  String _sfxId = ''; // a sound effect from the server's library
  String _sfxName = '';
  List<String> _saved = []; // numbers sent to before (newest first), kept on this phone
  double _clipStart = 0; // where the sticker clip starts in the video (s)
  double _clipLen = 8; // how long the sticker clip is (s, max 8)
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

  @override
  void dispose() {
    _link.dispose();
    _to.dispose();
    super.dispose();
  }

  void _say(String m, {bool ok = false}) {
    if (mounted) setState(() {
      _msg = m;
      _ok = ok;
    });
  }

  Future<void> _pickPhoto() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null) return;
    final b = await x.readAsBytes();
    if (b.length > _maxMedia) {
      _say('That photo is too big (max 10 MB).');
      return;
    }
    setState(() {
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
    final b = await x.readAsBytes();
    if (b.length > _maxMedia) {
      _say('That video is too big (max 10 MB). Pick a shorter one.');
      return;
    }
    setState(() {
      _media = b;
      _kind = 'video';
      _mediaName = x.name;
      _mid = null;
      _msg = '';
    });
  }

  Future<void> _pickKept() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _KeptStickers(),
    );
    if (id == null) return;
    setState(() {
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
          ListTile(leading: const Icon(Icons.folder_open_rounded), title: const Text('Files (audio)'), subtitle: const Text('mp3, m4a, ogg ...'), onTap: () => Navigator.pop(ctx, 'files')),
          ListTile(leading: const Icon(Icons.video_library_rounded), title: const Text('Gallery (a video)'), subtitle: const Text("Its sound is used"), onTap: () => Navigator.pop(ctx, 'gallery')),
        ]),
      ),
    );
    if (c == 'files') await _pickAudio();
    if (c == 'gallery') await _pickSoundFromVideo();
  }

  Future<void> _pickSoundFromVideo() async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    final b = await x.readAsBytes();
    if (b.length > _maxMedia) {
      _say('That video is too big (max 10 MB). Pick a shorter one.');
      return;
    }
    setState(() {
      _audio = b;
      _audioName = x.name;
      _msg = '';
    });
  }

  Future<void> _pickSfx() async {
    final r = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _SfxPicker(),
    );
    if (r == null) return;
    setState(() {
      _sfxId = r['id'] ?? '';
      _sfxName = r['name'] ?? '';
      _msg = '';
    });
  }

  Future<void> _pickAudio() async {
    const group = XTypeGroup(label: 'Audio', mimeTypes: <String>['audio/*']);
    final f = await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
    if (f == null) return;
    final b = await f.readAsBytes();
    if (b.length > _maxAudio) {
      _say('That sound file is too big (max 8 MB).');
      return;
    }
    setState(() {
      _audio = b;
      _audioName = f.name;
      _msg = '';
    });
  }

  Future<void> _send() async {
    if (_media == null && _mid == null) {
      _say('Pick a sticker first.');
      return;
    }
    if (_snd == _Snd.phone && _audio == null) {
      _say('Pick a sound from your phone.');
      return;
    }
    if (_snd == _Snd.library && _sfxId.isEmpty) {
      _say('Pick a sound effect from the library.');
      return;
    }
    if (_snd == _Snd.tiktok && !_link.text.toLowerCase().contains('tiktok.com')) {
      _say('Paste a TikTok link.');
      return;
    }
    if (_snd == _Snd.video && !(_media != null && _kind == 'video')) {
      _say("Pick a video from the gallery to use the video's own sound.");
      return;
    }
    final to = BotApi.fixNumber(_to.text);
    if (_to.text.trim().isNotEmpty && !RegExp(r'^\d{9,15}$').hasMatch(to)) {
      _say('Enter the number with its country code, like 94711234567.');
      return;
    }
    setState(() {
      _busy = true;
      _msg = '';
    });
    try {
      final r = await BotApi.I.api('/api/soundsticker', body: {
        if (_media != null) 'media': base64Encode(_media!),
        if (_mid != null) 'mid': _mid,
        'kind': _kind,
        if (_snd == _Snd.phone && _audio != null) 'audio': base64Encode(_audio!),
        if (_snd == _Snd.tiktok) 'tiktok': _link.text.trim(),
        if (_snd == _Snd.library) 'sfx': _sfxId,
        if (_snd != _Snd.video) 'start': _start.round(),
        if (_media != null && _kind == 'video') 'clipStart': _clipStart.round(),
        if (_media != null && _kind == 'video') 'clipLen': _clipLen.round(),
        if (to.isNotEmpty) 'to': to,
      });
      _remember(to);
      final where = to.isEmpty ? 'your own WhatsApp chat' : to;
      if (r['mode'] == 'two') {
        _say('WhatsApp did not take it as one sound sticker, so the sticker and its voice were sent as two messages to $where.', ok: true);
      } else {
        _say('Sent to $where. Open it, long-press the sticker and tap "Add to favourites" to keep it in your stickers.', ok: true);
      }
    } on BotError catch (e) {
      _say(e.message);
    } catch (_) {
      _say('Something went wrong. Try again.');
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
      appBar: AppBar(title: const Text('Sound sticker', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
        children: [
          _card('1. Sticker', [
            _preview(),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: _busy ? null : _pickPhoto, icon: const Icon(Icons.photo_rounded), label: const Text('Photo')),
              OutlinedButton.icon(onPressed: _busy ? null : _pickVideo, icon: const Icon(Icons.videocam_rounded), label: const Text('Video / GIF')),
              OutlinedButton.icon(onPressed: _busy ? null : _pickKept, icon: const Icon(Icons.emoji_emotions_rounded), label: const Text('My WhatsApp stickers')),
            ]),
            if (_media != null && _kind == 'video') ...[
              const SizedBox(height: 12),
              Text('Use the video from ${_clipStart.round()} s, for ${_clipLen.round()} s', style: TextStyle(fontSize: 12.5, color: VC.sub)),
              Slider(value: _clipStart, min: 0, max: 120, divisions: 120, label: '${_clipStart.round()} s', onChanged: _busy ? null : (v) => setState(() => _clipStart = v)),
              Slider(value: _clipLen, min: 1, max: 8, divisions: 7, label: '${_clipLen.round()} s', onChanged: _busy ? null : (v) => setState(() => _clipLen = v)),
              Text('The sticker is always silent. Its sound is chosen in step 2. Past the end of the video, the last second is used.', style: TextStyle(fontSize: 11.5, color: VC.sub)),
            ],
          ]),
          _card('2. Sound', [
            SegmentedButton<_Snd>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: _Snd.library, label: Text('Library')),
                ButtonSegment(value: _Snd.phone, label: Text('Phone')),
                ButtonSegment(value: _Snd.tiktok, label: Text('TikTok')),
                ButtonSegment(value: _Snd.video, label: Text('Video')),
              ],
              selected: {_snd},
              onSelectionChanged: _busy ? null : (s) => setState(() => _snd = s.first),
            ),
            const SizedBox(height: 12),
            if (_snd == _Snd.library)
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickSfx,
                icon: const Icon(Icons.queue_music_rounded),
                label: Text(_sfxName.isEmpty ? 'Pick a sound effect' : _sfxName, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            if (_snd == _Snd.phone)
              OutlinedButton.icon(
                onPressed: _busy ? null : _chooseSound,
                icon: const Icon(Icons.library_music_rounded),
                label: Text(_audioName.isEmpty ? 'Pick a sound (files or gallery)' : _audioName, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            if (_snd == _Snd.tiktok)
              TextField(
                controller: _link,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'TikTok link', hintText: 'https://vt.tiktok.com/...', border: OutlineInputBorder()),
              ),
            if (_snd == _Snd.video)
              Text("The sound of the video you picked above, for the part you chose, is used.", style: TextStyle(fontSize: 12.5, color: VC.sub)),
            if (_snd != _Snd.video) ...[
              const SizedBox(height: 10),
              Text('Start the sound at ${_start.round()} s (up to 8 s is used)', style: TextStyle(fontSize: 12.5, color: VC.sub)),
              Slider(value: _start, min: 0, max: 60, divisions: 60, onChanged: _busy ? null : (v) => setState(() => _start = v)),
            ],
          ]),
          _card('3. Send to', [
            TextField(
              controller: _to,
              enabled: !_busy,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Number (empty = your own chat)', hintText: '94711234567', border: OutlineInputBorder()),
            ),
            if (_saved.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Saved numbers (tap to use, x to remove)', style: TextStyle(fontSize: 12, color: VC.sub)),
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
              label: Text(_busy ? 'Making your sound sticker...' : 'Make & send'),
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
  List<String>? _ids;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.api('/api/soundsticker/list');
      final l = ((r['stickers'] as List?) ?? []).map((e) => e.toString()).toList();
      if (mounted) setState(() => _ids = l);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      if (mounted) setState(() => _err = 'Could not load your stickers.');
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
              child: Text('No stickers kept yet. Stickers that arrive in your chats while the bot is running show up here.', textAlign: TextAlign.center, style: TextStyle(color: VC.sub))));
    } else {
      body = GridView.count(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        padding: const EdgeInsets.all(12),
        children: [
          for (final id in _ids!)
            InkWell(
              onTap: () => Navigator.of(context).pop(id),
              child: Container(
                decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.all(6),
                child: Image.network(BotApi.I.mediaUrl(id), headers: BotApi.I.headers, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded)),
              ),
            ),
        ],
      );
    }
    return SizedBox(
      height: h,
      child: Column(children: [
        const SizedBox(height: 14),
        const Text('My WhatsApp stickers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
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
      if (mounted) setState(() => _err = 'Could not load the sounds.');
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
      await c.play();
    } catch (_) {
      if (mounted) setState(() => _playing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.85;
    final q = _q.trim().toLowerCase();
    final list = (_all ?? []).where((s) => q.isEmpty || s['name']!.toLowerCase().contains(q) || s['cat']!.toLowerCase().contains(q)).toList();
    Widget body;
    if (_err.isNotEmpty) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err, textAlign: TextAlign.center)));
    } else if (_all == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_all!.isEmpty) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('No sound effects on the server yet. Add audio files to the server\'s sounds folder.', textAlign: TextAlign.center, style: TextStyle(color: VC.sub))));
    } else if (list.isEmpty) {
      body = Center(child: Text('Nothing found', style: TextStyle(color: VC.sub)));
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
          const Text('Sound effects', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: _all == null ? 'Search sounds' : 'Search ${_all!.length} sounds',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          Expanded(child: body),
        ]),
      ),
    );
  }
}
