import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/theme.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Thin wrapper over the "zane/callrec" platform channel (see MainActivity.kt / CallRecorderService.kt).
class CallRec {
  static const _ch = MethodChannel('zane/callrec');

  static Future<bool> hasPermission() async => (await _ch.invokeMethod<bool>('hasPermission')) ?? false;
  static Future<bool> requestPermission() async => (await _ch.invokeMethod<bool>('requestPermission')) ?? false;
  static Future<bool> start() async => (await _ch.invokeMethod<bool>('start')) ?? false;
  static Future<bool> stop() async => (await _ch.invokeMethod<bool>('stop')) ?? false;
  static Future<bool> isRunning() async => (await _ch.invokeMethod<bool>('isRunning')) ?? false;

  static Future<List<Map>> list() async {
    final r = await _ch.invokeMethod<List>('list');
    return (r ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<bool> delete(String name) async => (await _ch.invokeMethod<bool>('delete', {'name': name})) ?? false;
  static Future<void> share(String name) => _ch.invokeMethod('share', {'name': name});
  static Future<void> open(String name) => _ch.invokeMethod('open', {'name': name});
}

String _dur(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class CallRecorderScreen extends StatefulWidget {
  const CallRecorderScreen({super.key});
  @override
  State<CallRecorderScreen> createState() => _CallRecorderScreenState();
}

class _CallRecorderScreenState extends State<CallRecorderScreen> with WidgetsBindingObserver {
  static const _kAgreed = 'callrec_agreed';

  bool _on = false;
  bool _loading = true;
  List<Map> _items = [];
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
    // the real recording state can change in the background (call ends), so refresh while this
    // screen is open rather than only on user action
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _init() async {
    await _refresh();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refresh() async {
    try {
      final on = await CallRec.isRunning();
      final items = await CallRec.list();
      if (mounted) setState(() { _on = on; _items = items; });
    } catch (_) {}
  }

  Future<bool> _agreed() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_kAgreed) ?? false;
  }

  Future<void> _setAgreed() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kAgreed, true);
  }

  Future<bool> _showAgreement() async {
    bool checked = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          scrollable: true,
          title: Text(tr('crAgreeTitle'), style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('crAgreeBody'), style: const TextStyle(fontSize: 13.5, height: 1.4)),
              const SizedBox(height: 14),
              InkWell(
                onTap: () => setD(() => checked = !checked),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Checkbox(value: checked, onChanged: (v) => setD(() => checked = v ?? false)),
                  Expanded(child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(tr('crAgreeCheck'), style: const TextStyle(fontSize: 12.5)),
                  )),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('crCancel'))),
            FilledButton(
              onPressed: checked ? () => Navigator.pop(c, true) : null,
              style: FilledButton.styleFrom(backgroundColor: VC.green),
              child: Text(tr('crAgreeBtn')),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }

  Future<void> _toggle(bool wantOn) async {
    if (!wantOn) {
      await CallRec.stop();
      await _refresh();
      return;
    }
    if (!await _agreed()) {
      final ok = await _showAgreement();
      if (!ok) return;
      await _setAgreed();
    }
    if (!await CallRec.hasPermission()) {
      final granted = await CallRec.requestPermission();
      if (!granted) {
        if (mounted) _toast(context, tr('crNeedMic'));
        return;
      }
    }
    await CallRec.start();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('crTitle'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
          body: _loading
              ? Center(child: CircularProgressIndicator(color: VC.green))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        Container(
                          width: 46, height: 46,
                          decoration: BoxDecoration(
                            color: _on ? VC.green : VC.toggleOff,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(Icons.mic_rounded, color: Colors.white, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_on ? tr('crOn') : tr('crOff'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            const SizedBox(height: 3),
                            Text(tr('crToggleHint'), style: TextStyle(fontSize: 12, color: VC.sub)),
                          ]),
                        ),
                        Switch(value: _on, activeColor: VC.green, onChanged: _toggle),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Icon(_on ? Icons.fiber_manual_record_rounded : Icons.info_outline_rounded,
                            size: 16, color: _on ? VC.red : VC.icon),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_on ? tr('crRecording') : tr('crIdle'), style: const TextStyle(fontSize: 12.5))),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(tr('crSpeakerTip'), style: TextStyle(fontSize: 11.5, color: VC.sub)),
                    ),
                    const SizedBox(height: 22),
                    Text(tr('crRecordings'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    const SizedBox(height: 8),
                    if (_items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 30),
                        child: Center(child: Text(tr('crNoRecordings'), style: TextStyle(color: VC.sub))),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
                        child: Column(
                          children: [
                            for (int i = 0; i < _items.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: VC.rowLine, indent: 14, endIndent: 14),
                              _recRow(_items[i]),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      );

  Widget _recRow(Map m) {
    final name = (m['name'] ?? '').toString();
    final time = DateTime.fromMillisecondsSinceEpoch(((m['time'] as num?) ?? 0).toInt());
    final sub = '${_size(((m['size'] as num?) ?? 0).toInt())}'
        '${(m['durationMs'] as num?) != null && (m['durationMs'] as num) > 0 ? '  ·  ${_dur((m['durationMs'] as num).toInt())}' : ''}'
        '  ·  ${time.day}/${time.month}/${time.year}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(children: [
        Container(
          width: 40, height: 40,
          decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(10)),
          child: Icon(Icons.graphic_eq_rounded, color: VC.icon, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(fontSize: 11.5, color: VC.sub)),
          ]),
        ),
        PopupMenuButton<String>(
          icon: Icon(Icons.more_vert_rounded, color: VC.sub),
          onSelected: (v) async {
            if (v == 'play') await CallRec.open(name);
            if (v == 'share') await CallRec.share(name);
            if (v == 'delete') {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  scrollable: true,
                  content: Text(tr('crDeleteConfirm')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('crCancel'))),
                    TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('crDelete'), style: TextStyle(color: VC.red))),
                  ],
                ),
              );
              if (ok == true) {
                await CallRec.delete(name);
                await _refresh();
              }
            }
          },
          itemBuilder: (c) => [
            PopupMenuItem(value: 'play', child: Text(tr('crPlay'))),
            PopupMenuItem(value: 'share', child: Text(tr('crShare'))),
            PopupMenuItem(value: 'delete', child: Text(tr('crDelete'), style: TextStyle(color: VC.red))),
          ],
        ),
      ]),
    );
  }
}
