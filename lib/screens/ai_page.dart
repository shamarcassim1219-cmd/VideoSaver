import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';

class _Msg {
  const _Msg(this.me, this.text, [this.photo]);
  final bool me;
  final String text;
  final Uint8List? photo;
}

/// Ask AI: questions, and photos to read. The answers come from our server (it holds the key and the daily limit).
class AiPage extends StatefulWidget {
  const AiPage({super.key});
  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  // kept until the app is closed, so leaving the page does not lose the conversation; it belongs to one number
  static List<_Msg> _kept = [];
  static String _keptFor = '';

  final _text = TextEditingController();
  final _scroll = ScrollController();
  Uint8List? _photo;
  bool _busy = false;
  int? _left;

  @override
  void initState() {
    super.initState();
    if (_keptFor != BotApi.I.number) {
      _kept = [];
      _keptFor = BotApi.I.number;
    }
    _loadLeft();
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadLeft() async {
    try {
      final r = await BotApi.I.aiLeft();
      if (mounted) setState(() => _left = r);
    } catch (_) {}
  }

  void _say(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  void _bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _pick() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, maxHeight: 1280, imageQuality: 80);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (mounted) setState(() => _photo = b);
    } catch (_) {
      if (mounted) _say(tx('That photo cannot be read. Use a JPG, PNG or WebP under 5 MB.'));
    }
  }

  Future<void> _send() async {
    final q = _text.text.trim();
    final photo = _photo;
    if (_busy || (q.isEmpty && photo == null)) return;
    final list = _kept;
    final history = [for (final m in list.length > 10 ? list.sublist(list.length - 10) : list) {'me': m.me, 'text': m.text.isEmpty ? '[photo]' : m.text}];
    final mine = _Msg(true, q, photo);
    setState(() {
      list.add(mine);
      _text.clear();
      _photo = null;
      _busy = true;
    });
    _bottom();
    try {
      final r = await BotApi.I.askAi(q, photo: photo, history: history);
      list.add(_Msg(false, (r['text'] ?? '').toString()));
      _left = (r['left'] as num?)?.toInt() ?? _left;
    } catch (e) {
      // the question goes back into the box, so it does not have to be typed again
      list.remove(mine);
      if (mounted) {
        if (_text.text.isEmpty) _text.text = q;
        _photo ??= photo;
        _say(tx(e is BotError && e.message.isNotEmpty ? e.message : 'AI is busy right now. Try again in a little while.'));
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _bottom();
  }

  Widget _bubble(_Msg m) => Align(
        alignment: m.me ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: m.text.isEmpty
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: m.text));
                  _say(tx('Copied'));
                },
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
            decoration: BoxDecoration(color: m.me ? VC.green.withValues(alpha: 0.22) : VC.card, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (m.photo != null)
                Padding(
                  padding: EdgeInsets.only(bottom: m.text.isEmpty ? 0 : 8),
                  child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(m.photo!, width: 200, fit: BoxFit.cover)),
                ),
              if (m.text.isNotEmpty) _rich(m.text),
            ]),
          ),
        ),
      );

  /// *bold* like in WhatsApp.
  Widget _rich(String s) {
    final style = TextStyle(color: VC.text, fontSize: 15.5, height: 1.4);
    final out = <TextSpan>[];
    var at = 0;
    for (final x in RegExp(r'\*([^*\n]+)\*').allMatches(s)) {
      out.add(TextSpan(text: s.substring(at, x.start)));
      out.add(TextSpan(text: x[1], style: const TextStyle(fontWeight: FontWeight.w800)));
      at = x.end;
    }
    out.add(TextSpan(text: s.substring(at)));
    return Text.rich(TextSpan(style: style, children: out));
  }

  @override
  Widget build(BuildContext context) {
    final list = _kept.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('Ask AI'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          if (_left != null) Text(tx('{n} questions left today', {'n': '$_left'}), style: TextStyle(color: VC.sub, fontSize: 12)),
        ]),
        actions: [
          if (list.isNotEmpty)
            IconButton(
              tooltip: tx('New chat'),
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: _busy ? null : () => setState(() => _kept = []),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.auto_awesome_rounded, size: 46, color: VC.green),
                        const SizedBox(height: 14),
                        Text(tx('Ask anything, or add a photo and ask about it.'), textAlign: TextAlign.center, style: TextStyle(color: VC.text, fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                        Text(tx('Questions and photos are sent to Google Gemini to be answered. Do not send passwords or private things. AI can be wrong.'),
                            textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 13, height: 1.4)),
                      ]),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    itemCount: list.length + (_busy ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (_busy && i == 0) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                        );
                      }
                      return _bubble(list[i - (_busy ? 1 : 0)]);
                    },
                  ),
          ),
          if (_photo != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(_photo!, width: 56, height: 56, fit: BoxFit.cover)),
                IconButton(onPressed: _busy ? null : () => setState(() => _photo = null), icon: Icon(Icons.close_rounded, color: VC.sub)),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 10, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              IconButton(tooltip: tx('Add a photo'), onPressed: _busy ? null : _pick, icon: Icon(Icons.add_photo_alternate_outlined, color: VC.green)),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: tx('Ask AI…'), counterText: ''),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: VC.green, foregroundColor: Colors.white),
                onPressed: _busy ? null : _send,
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
