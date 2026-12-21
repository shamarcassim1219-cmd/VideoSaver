import 'dart:io';

import 'package:flutter/material.dart';

import '../core/bot_api.dart';
import '../core/theme.dart';
import '../core/lang.dart';

/// A photo shared to Zanebot from another app: pick the WhatsApp chat to send it to.
Future<void> showShareImageSheet(BuildContext context, String path) async {
  final m = ScaffoldMessenger.of(context);
  if (!BotApi.I.linked) {
    m.showSnackBar(SnackBar(content: Text(tx('Link your WhatsApp bot first (Bots tab), then share the photo again.'))));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VC.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _ShareImageSheet(path: path),
  );
  try {
    await File(path).delete();
  } catch (_) {}
}

class _ShareImageSheet extends StatefulWidget {
  final String path;
  const _ShareImageSheet({required this.path});
  @override
  State<_ShareImageSheet> createState() => _ShareImageSheetState();
}

class _ShareImageSheetState extends State<_ShareImageSheet> {
  List<Map> _chats = [];
  bool _loading = true, _sending = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.api('/api/chats', query: {'locked': '0'});
      _chats = ((r['chats'] as List?) ?? []).cast<Map>();
    } catch (e) {
      _error = e is BotError ? e.message : tx('Could not load your chats.');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _send(Map c) async {
    if (_sending) return;
    final m = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _sending = true);
    try {
      final bytes = await File(widget.path).readAsBytes();
      if (bytes.length > 5500000) {
        m.showSnackBar(SnackBar(content: Text(tx('This photo is too big (about 5 MB at most).'))));
        if (mounted) setState(() => _sending = false);
        return;
      }
      await BotApi.I.sendImage(c['jid'].toString(), bytes);
      nav.pop();
      m.showSnackBar(SnackBar(content: Text(tx('Photo sent.'))));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text(e is BotError ? e.message : tx('Could not send the photo.'))));
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          const SizedBox(height: 14),
          ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(widget.path), height: 90, fit: BoxFit.cover)),
          Padding(
            padding: EdgeInsets.all(12),
            child: Text(tx('Send this photo to…'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error.isNotEmpty
                    ? Center(child: Text(_error, style: TextStyle(color: VC.sub)))
                    : ListView.builder(
                        itemCount: _chats.length,
                        itemBuilder: (_, i) {
                          final c = _chats[i];
                          final name = (c['name'] ?? '').toString();
                          return ListTile(
                            enabled: !_sending,
                            leading: CircleAvatar(
                              backgroundColor: VC.green,
                              child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white)),
                            ),
                            title: Text(name.isEmpty ? c['jid'].toString().split('@').first : name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () => _send(c),
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}
