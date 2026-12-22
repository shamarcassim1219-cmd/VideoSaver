import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';

/// Video call tool: pick a video, type a number, and the bot calls it and plays the video.
class VideoCallPage extends StatefulWidget {
  const VideoCallPage({super.key});
  @override
  State<VideoCallPage> createState() => _VideoCallPageState();
}

class _VideoCallPageState extends State<VideoCallPage> {
  static const _max = 30 * 1024 * 1024;
  final _to = TextEditingController();
  XFile? _video;
  bool _busy = false;
  String _state = ''; // the running call: preparing, ringing, playing ('' = none)
  Timer? _poll;
  VideoPlayerController? _vc; // the picked video, to watch and hear before calling
  String _msg = '';
  List _jobs = [];
  List _history = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([Map<String, dynamic>? body]) async {
    try {
      final r = await BotApi.I.api('/api/videocall', body: body ?? {'list': true});
      if (mounted) {
        setState(() {
          _jobs = (r['jobs'] as List?) ?? [];
          _history = (r['history'] as List?) ?? [];
          final c = r['call'];
          final was = _state;
          _state = c is Map ? (c['state'] ?? '').toString() : '';
          if (_state.isEmpty) {
            final last = r['last'];
            if (was.isNotEmpty && last is Map) {
              _msg = last['ok'] == true ? tx('Call ended.') : (last['why'] == 'stopped' ? tx('Call ended.') : tx((last['message'] ?? '').toString()));
            }
          }
        });
        _watch();
      }
    } on BotError catch (e) {
      _say(e.message);
    } catch (_) {}
  }

  /// While a call runs the page asks every 2 seconds how it is going.
  void _watch() {
    if (_state.isEmpty) {
      _poll?.cancel();
      _poll = null;
    } else {
      _poll ??= Timer.periodic(const Duration(seconds: 2), (_) => _load());
    }
  }

  Future<void> _show(String path) async {
    final old = _vc;
    setState(() => _vc = null);
    await old?.dispose();
    final c = VideoPlayerController.file(File(path));
    try {
      await c.initialize();
      await c.setVolume(1);
      if (!mounted) return c.dispose();
      c.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => _vc = c);
    } catch (_) {
      await c.dispose(); // no preview: the call itself still works
    }
  }

  Future<void> _playPause() async {
    final c = _vc;
    if (c == null) return;
    if (c.value.isPlaying) return c.pause();
    if (c.value.position >= c.value.duration) await c.seekTo(Duration.zero);
    await Native.speaker();
    await c.play();
  }

  static String _when(dynamic ms) {
    final d = DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _schedule() async {
    final to = BotApi.fixNumber(_to.text);
    if (_video == null) return _say(tx('Pick a video first.'));
    if (!RegExp(r'^\d{9,15}$').hasMatch(to)) return _say(tx('Enter the number with its country code, like 94711234567.'));
    final now = DateTime.now();
    final day = await showDatePicker(context: context, initialDate: now, firstDate: now, lastDate: now.add(const Duration(days: 29)));
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 5))));
    if (time == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    setState(() {
      _busy = true;
      _msg = '';
    });
    try {
      await BotApi.I.api('/api/videocall', body: {'to': to, 'video': base64Encode(await _video!.readAsBytes()), 'at': at.millisecondsSinceEpoch});
      _say(tx('Call scheduled.'));
      await _load();
    } on BotError catch (e) {
      _say(e.message);
    } catch (_) {
      _say(tx('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _vc?.dispose();
    _to.dispose();
    super.dispose();
  }

  void _say(String m) {
    if (mounted) setState(() => _msg = m);
  }

  Future<void> _pick() async {
    final f = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (f == null) return;
    if (await File(f.path).length() > _max) return _say(tx('Pick a video smaller than 30 MB.'));
    if (mounted) {
      setState(() {
        _video = f;
        _msg = '';
      });
      await _show(f.path);
    }
  }

  Future<void> _call() async {
    final to = BotApi.fixNumber(_to.text);
    if (_video == null) return _say(tx('Pick a video first.'));
    if (!RegExp(r'^\d{9,15}$').hasMatch(to)) return _say(tx('Enter the number with its country code, like 94711234567.'));
    FocusScope.of(context).unfocus();
    _vc?.pause();
    setState(() {
      _busy = true;
      _msg = '';
    });
    try {
      final r = await BotApi.I.api('/api/videocall', body: {'to': to, 'video': base64Encode(await _video!.readAsBytes())});
      if (mounted && r['ringing'] == true) {
        setState(() => _state = 'preparing');
        _watch();
      }
      await _load();
    } on BotError catch (e) {
      _say(e.message);
    } catch (_) {
      _say(tx('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    try {
      await BotApi.I.api('/api/videocall', body: {'stop': true});
      await _load();
    } catch (_) {
      _say(tx('Something went wrong. Try again.'));
    }
  }

  /// The picked video on top of the page: tap to play it with its sound.
  Widget _preview(VideoPlayerController c) {
    final v = c.value;
    String mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        color: Colors.black,
        child: Column(children: [
          GestureDetector(
            onTap: _playPause,
            child: SizedBox(
              height: 260,
              width: double.infinity,
              child: Stack(alignment: Alignment.center, children: [
                AspectRatio(aspectRatio: v.aspectRatio > 0 ? v.aspectRatio : 1, child: VideoPlayer(c)),
                if (!v.isPlaying)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
                  ),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Text('${mmss(v.position)} / ${mmss(v.duration)}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(width: 12),
              Expanded(child: VideoProgressIndicator(c, allowScrubbing: true, colors: VideoProgressColors(playedColor: VC.green))),
              IconButton(
                onPressed: () => c.setVolume(v.volume > 0 ? 0 : 1),
                icon: Icon(v.volume > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: Colors.white),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tx('Video call'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_vc != null) ...[_preview(_vc!), const SizedBox(height: 12)],
        OutlinedButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.video_library_rounded), label: Text(_video?.name ?? tx('Choose a video'))),
        const SizedBox(height: 14),
        TextField(controller: _to, keyboardType: TextInputType.phone, decoration: InputDecoration(border: const OutlineInputBorder(), labelText: tx('Number'), hintText: '94711234567')),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: _busy || _state.isNotEmpty ? null : _call, icon: const Icon(Icons.video_call_rounded), label: Text(_busy ? tx('Please wait...') : tx('Send'))),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _busy ? null : _schedule, icon: const Icon(Icons.schedule_rounded), label: Text(tx('Schedule'))),
        if (_state.isNotEmpty) ...[
          const SizedBox(height: 14),
          VCard(
            child: Row(children: [
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.green)),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                    switch (_state) {
                      'preparing' => tx('Getting the video ready...'),
                      'ringing' => tx('Ringing...'),
                      _ => tx('Answered: the video is playing with its sound.'),
                    },
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(tooltip: tx('End call'), onPressed: _stop, icon: Icon(Icons.call_end_rounded, color: VC.red)),
            ]),
          ),
        ],
        if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_msg)),
        if (_jobs.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(tx('Scheduled calls'), style: Theme.of(context).textTheme.titleMedium),
          for (final j in _jobs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${j['to']}'),
              subtitle: Text(_when(j['at'])),
              trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _load({'cancel': j['id']})),
            ),
        ],
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(tx('Call history'), style: Theme.of(context).textTheme.titleMedium),
          for (final h in _history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(h['ok'] == true ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded),
              title: Text('${h['to']}'),
              subtitle: Text('${_when(h['at'])}${h['why'] == 'no_answer' ? ' · ${tx('Not answered')}' : ''}'),
            ),
        ],
        const SizedBox(height: 20),
        Text(tx('Only your own number or people who have sent you a message. Calls end with the video or at the time limit, 10 calls a day. Unofficial calls can get your WhatsApp number banned.'), style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
