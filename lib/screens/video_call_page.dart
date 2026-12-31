import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../core/risk.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';
import '../widgets/trim_bar.dart';

/// Video call tool: pick a video, type a number, and the bot calls it and plays the video.
class VideoCallPage extends StatefulWidget {
  const VideoCallPage({super.key, this.video});

  /// A video to start with, instead of picking one.
  final XFile? video;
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
  // the picked video goes to the server at once, while the number is typed: "Send" then rings right away
  Future<String?>? _up;
  double _sent = 0;
  bool _upDone = false;
  int _job = 0; // the newest cut and upload; an older one stops by itself
  // the part of the video that is played in the call, in seconds; _len = the whole video (0 = not known)
  double _from = 0, _till = 0, _len = 0;
  double _maxSec = 60; // the longest part a call takes (the admin sets it)
  List<Uint8List> _frames = const [];
  Timer? _later; // the cut starts a moment after the ends were let go
  DateTime _seekAt = DateTime(0);
  List _history = [];

  @override
  void initState() {
    super.initState();
    riskFirst(this, 'vcall');
    _load();
    if (widget.video != null) WidgetsBinding.instance.addPostFrameCallback((_) => _take(widget.video!));
  }

  Future<void> _load([Map<String, dynamic>? body]) async {
    try {
      final r = await BotApi.I.api('/api/videocall', body: body ?? {'list': true});
      if (mounted) {
        setState(() {
          _jobs = (r['jobs'] as List?) ?? [];
          _history = (r['history'] as List?) ?? [];
          final m = r['maxMinutes'];
          if (m is num && m > 0) _maxSec = m * 60.0;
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
        final v = c.value;
        // only the chosen part is played: at its end it stops and stands at its start again
        if (_vc == c && v.isPlaying && _len > 0 && v.position.inMilliseconds >= _till * 1000 - 60) {
          c.pause();
          c.seekTo(_ms(_from));
        }
        if (mounted) setState(() {});
      });
      final d = c.value.duration.inMilliseconds / 1000.0;
      setState(() {
        _vc = c;
        _len = d;
        _from = 0;
        _till = d > _maxSec ? _maxSec : d;
      });
    } catch (_) {
      await c.dispose(); // no preview: the call itself still works
    }
  }

  Future<void> _playPause() async {
    final c = _vc;
    if (c == null) return;
    if (c.value.isPlaying) return c.pause();
    final at = c.value.position.inMilliseconds / 1000.0;
    if (_len > 0 && (at < _from - .2 || at >= _till - .2)) await c.seekTo(_ms(_from));
    await Native.speaker();
    await c.play();
  }

  static Duration _ms(double s) => Duration(milliseconds: (s * 1000).round());

  void _trim(double a, double b, double moved) {
    setState(() {
      _from = a;
      _till = b;
    });
    _later?.cancel();
    final c = _vc, now = DateTime.now();
    if (c == null) return;
    if (c.value.isPlaying) c.pause();
    // the video shows the end that is pulled; not more often than the phone can follow
    if (now.difference(_seekAt).inMilliseconds > 90) {
      _seekAt = now;
      c.seekTo(_ms(moved >= _len - .1 ? _len - .1 : moved));
    }
  }

  void _trimDone() {
    _vc?.seekTo(_ms(_from));
    _later?.cancel();
    _later = Timer(const Duration(milliseconds: 500), _startUpload);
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
      await _request({'to': to, 'at': at.millisecondsSinceEpoch});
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
    _later?.cancel();
    _job++;
    Native.clipCancel();
    _vc?.dispose();
    _to.dispose();
    super.dispose();
  }

  void _say(String m) {
    if (mounted) setState(() => _msg = m);
  }

  /// Only the chosen part goes to the server, made small on the phone first. Null = the call sends it itself in the old way.
  Future<String?> _upload(XFile f, int job) async {
    final whole = File(f.path);
    File? made;
    Timer? look;
    bool old() => job != _job || !mounted;
    void show(double p) {
      if (!old() && (p - _sent >= .02 || p == 1)) setState(() => _sent = p);
    }

    try {
      final from = _from, len = _till - _from, part = _len > 0 && (from > .05 || _till < _len - .05);
      final small = !part && await whole.length() < 1500000;
      if (!small) {
        // the cut is the first 40 of the 100
        look = Timer.periodic(const Duration(milliseconds: 300), (_) async => show(.4 * await Native.clipProgress() / 100));
        final path = await Native.clipVideo(f.path, startMs: (from * 1000).round(), endMs: _len > 0 ? ((from + len) * 1000).round() : 0);
        look.cancel();
        if (path != null) made = File(path);
        if (old()) return null;
        // nothing is won when the small copy is not smaller
        if (made != null && !part && await made.length() >= await whole.length()) {
          unawaited(made.delete().then((_) {}, onError: (_) {}));
          made = null;
        }
      }
      if (made == null && await whole.length() > _max) {
        _say(tx('Pick a video smaller than 30 MB.'));
        return null;
      }
      final id = await BotApi.I.sendCallVideo(made ?? whole, (p) => show(small ? p : .4 + .6 * p), cut: made == null && part ? (from, len) : null);
      if (old()) return null;
      setState(() => _upDone = true);
      return id;
    } on BotError catch (e) {
      if (!old() && e.code != 'net') _say(e.message);
      return null;
    } catch (_) {
      return null;
    } finally {
      look?.cancel();
      if (made != null) unawaited(made.delete().then((_) {}, onError: (_) {}));
    }
  }

  /// What the call request says about the video: the name of the one already sent, else the video itself.
  Future<Map<String, dynamic>> _videoPart() async {
    // the ends were moved just now: the new part goes first
    if (_later?.isActive ?? false) {
      _later!.cancel();
      _startUpload();
    }
    var id = await _up;
    if (id == null && _msg.isEmpty && _video != null) {
      _startUpload(); // the net was away for a moment: once more
      id = await _up;
    }
    if (id == null) throw BotError('net', _msg.isNotEmpty ? _msg : tx('Something went wrong. Please try again.'));
    return {'videoId': id};
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> more) async {
    try {
      return await BotApi.I.api('/api/videocall', body: {...await _videoPart(), ...more});
    } on BotError catch (e) {
      if (e.code != 'gone') rethrow;
      // it waited too long on the server: send it once more
      _startUpload();
      return BotApi.I.api('/api/videocall', body: {...await _videoPart(), ...more});
    }
  }

  void _startUpload() {
    final f = _video;
    if (f == null) return;
    setState(() {
      _sent = 0;
      _upDone = false;
      _up = _upload(f, ++_job);
    });
  }

  Future<void> _pick() async {
    final f = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (f != null && mounted) await _take(f);
  }

  Future<void> _take(XFile f) async {
    _later?.cancel();
    setState(() {
      _video = f;
      _msg = '';
      _up = null;
      _job++;
      _frames = const [];
      _from = _till = _len = 0;
    });
    await _show(f.path);
    if (!mounted || _video != f) return;
    _startUpload();
    final l = await Native.videoFrames(f.path, 8);
    if (mounted && _video == f) setState(() => _frames = l);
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
      final r = await _request({'to': to});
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
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(children: [
              if (_len > 0)
                TrimBar(
                  length: _len,
                  start: _from,
                  end: _till,
                  max: _maxSec,
                  position: v.position.inMilliseconds / 1000.0,
                  frames: _frames,
                  enabled: !_busy && _state.isEmpty,
                  onChanged: _trim,
                  onDone: _trimDone,
                ),
              const SizedBox(height: 6),
              Row(children: [
                Text(TrimBar.mmss(_from), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                Expanded(
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.content_cut_rounded, size: 15, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(TrimBar.mmss((_till - _from).roundToDouble()), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => c.setVolume(v.volume > 0 ? 0 : 1),
                      child: Padding(padding: const EdgeInsets.all(4), child: Icon(v.volume > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: 20, color: Colors.white)),
                    ),
                  ]),
                ),
                Text(TrimBar.mmss(_till + .05), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              ]),
              const SizedBox(height: 4),
              Text(tx('Pull the two ends to choose the part to send. Longest: {t}', {'t': TrimBar.mmss(_maxSec)}), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12)),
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
        OutlinedButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.video_library_rounded), label: Text(_video == null ? tx('Choose a video') : tx('Choose another video'))),
        if (_video != null && _up != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            Icon(_upDone ? Icons.check_circle_rounded : Icons.cloud_upload_rounded, size: 18, color: VC.green),
            const SizedBox(width: 8),
            Text(_upDone ? tx('The video is ready') : tx('Getting the video ready... {p}%', {'p': '${(_sent * 99).floor()}'}), style: TextStyle(fontSize: 13, color: VC.sub)),
          ]),
          if (!_upDone) ...[
            const SizedBox(height: 6),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: _sent == 0 ? null : _sent, minHeight: 4, color: VC.green, backgroundColor: VC.soft)),
          ],
        ],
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
