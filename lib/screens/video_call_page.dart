import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';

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
  bool _calling = false;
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
        });
      }
    } on BotError catch (e) {
      _say(e.message);
    } catch (_) {}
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
    }
  }

  Future<void> _call() async {
    final to = BotApi.fixNumber(_to.text);
    if (_video == null) return _say(tx('Pick a video first.'));
    if (!RegExp(r'^\d{9,15}$').hasMatch(to)) return _say(tx('Enter the number with its country code, like 94711234567.'));
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _msg = '';
    });
    try {
      final r = await BotApi.I.api('/api/videocall', body: {'to': to, 'video': base64Encode(await _video!.readAsBytes())});
      if (mounted) setState(() => _calling = r['ringing'] == true);
      _say(tx('Calling...'));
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
      if (mounted) setState(() => _calling = false);
      _say(tx('Call ended.'));
    } catch (_) {
      _say(tx('Something went wrong. Try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tx('Video call'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.video_library_rounded), label: Text(_video?.name ?? tx('Choose a video'))),
        const SizedBox(height: 14),
        TextField(controller: _to, keyboardType: TextInputType.phone, decoration: InputDecoration(border: const OutlineInputBorder(), labelText: tx('Number'), hintText: '94711234567')),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: _busy ? null : _call, icon: const Icon(Icons.video_call_rounded), label: Text(_busy ? tx('Please wait...') : tx('Send'))),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _busy ? null : _schedule, icon: const Icon(Icons.schedule_rounded), label: Text(tx('Schedule'))),
        if (_calling) TextButton.icon(onPressed: _stop, icon: const Icon(Icons.call_end_rounded), label: Text(tx('End call'))),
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
              subtitle: Text(_when(h['at'])),
            ),
        ],
        const SizedBox(height: 20),
        Text(tx('Only your own number or people who have sent you a message. Calls end with the video or at the time limit, 10 calls a day. Unofficial calls can get your WhatsApp number banned.'), style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
