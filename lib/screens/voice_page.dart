import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import '../core/native.dart';
import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/theme.dart';

/// Voice changer: say something and hear it in another voice.
class VoicePage extends StatefulWidget {
  const VoicePage({super.key});
  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> {
  static const _voices = [
    ('girl', '👩', 'Girl'),
    ('boy', '👦', 'Boy'),
    ('uncle', '👨‍🦳', 'Uncle'),
    ('kid', '👶', 'Kid'),
    ('giant', '🧌', 'Giant'),
    ('robot', '🤖', 'Robot'),
  ];
  final _rec = AudioRecorder();
  final _made = <String, File>{}; // the voices of this recording that were made already
  File? _mine;
  bool _recording = false, _starting = false;
  int _secs = 0;
  Timer? _t;
  String _busy = '', _on = '';
  VideoPlayerController? _player;

  @override
  void dispose() {
    _t?.cancel();
    _player?.dispose();
    _close();
    super.dispose();
  }

  Future<void> _close() async {
    try {
      if (_recording) await _rec.stop();
    } catch (_) {}
    _rec.dispose();
    _forget();
  }

  void _forget() {
    for (final f in [..._made.values, if (_mine != null) _mine!]) {
      f.delete().then((_) {}, onError: (_) {});
    }
    _made.clear();
    _mine = null;
  }

  void _say(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _record() async {
    if (_starting || _busy.isNotEmpty) return;
    if (_recording) return _stop();
    _starting = true;
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) _say(tr('micDenied'));
        return;
      }
      await _player?.pause();
      final path = '${await Downloads.getTempDir()}/voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      if (!mounted) return;
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100, numChannels: 1), path: path);
      if (!mounted) return;
      setState(() {
        _forget();
        _on = '';
        _recording = true;
        _secs = 0;
      });
      _t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _secs++);
        if (_secs >= 30) _stop();
      });
    } catch (_) {
      if (mounted) _say(tx('Something went wrong. Try again.'));
    } finally {
      _starting = false;
    }
  }

  Future<void> _stop() async {
    _t?.cancel();
    String? p;
    try {
      p = await _rec.stop();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _recording = false;
      if (p != null && _secs >= 1) _mine = File(p);
    });
  }

  Future<void> _hear(String key) async {
    final mine = _mine;
    if (mine == null) return _say(tx('Record something first.'));
    if (_busy.isNotEmpty || _recording) return;
    setState(() => _busy = key);
    try {
      var f = _made[key];
      if (f == null) {
        final r = await BotApi.I.api('/api/voice/try', body: {'voice': key, 'audio': base64Encode(await mine.readAsBytes())});
        f = File('${await Downloads.getTempDir()}/voice-$key-${DateTime.now().millisecondsSinceEpoch}.m4a');
        await f.writeAsBytes(base64Decode(r['audio'].toString()));
        _made[key] = f;
      }
      final old = _player;
      final c = VideoPlayerController.file(f);
      _player = c;
      await old?.dispose();
      await c.initialize();
      if (!mounted) return;
      await Native.speaker();
      await c.play();
      if (mounted) setState(() => _on = key);
    } catch (e) {
      if (mounted) _say(e is BotError && e.message.isNotEmpty ? tx(e.message) : tx('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Voice changer'), style: const TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 28), children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(children: [
              Semantics(
                button: true,
                label: tx('Record'),
                child: GestureDetector(
                  onTap: _record,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: _recording ? 104 : 92,
                    height: _recording ? 104 : 92,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: VC.onCard,
                      boxShadow: [BoxShadow(color: VC.onCard.withAlpha(_recording ? 110 : 40), blurRadius: _recording ? 34 : 14, spreadRadius: _recording ? 6 : 0)],
                    ),
                    child: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded, size: 44, color: _recording ? const Color(0xFFFF8A80) : const Color(0xFFF5EADA)),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _recording
                    ? '0:${_secs.toString().padLeft(2, '0')} / 0:30'
                    : _mine == null
                        ? tx('Tap and say something')
                        : tx('Now choose a voice. Tap the mic to record again.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: VC.onCard, fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [
              for (final v in _voices)
                Material(
                  color: _on == v.$1 ? VC.greenSoft : VC.card,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => _hear(v.$1),
                    child: Container(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: _on == v.$1 ? VC.green : Colors.transparent, width: 2)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        SizedBox(
                          height: 44,
                          child: Center(
                            child: _busy == v.$1
                                ? SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: VC.green))
                                : Text(v.$2, style: const TextStyle(fontSize: 34, height: 1.1)),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(tx(v.$3), style: TextStyle(color: VC.text, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(tx('Test version: calls in these voices come later. Do not use another voice to cheat or scare anyone.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 13, height: 1.4)),
        ]),
      );
}
