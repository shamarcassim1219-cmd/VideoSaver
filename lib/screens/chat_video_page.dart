import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../core/native.dart';
import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';

const _maxMessages = 20;

void _say(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _errText(Object e) => e is BotError && e.message.isNotEmpty ? tx(e.message) : tx('Something went wrong. Try again.');

class ChatLine {
  ChatLine(this.me, this.text);
  final bool me;
  String text;
}

/// The words shown for one chat message: its text, or a label for a photo, a voice message and so on. '' = cannot be used.
String chatLineText(Map m) {
  if (m['del'] != null || m['vo'] == true) return '';
  final kind = (m['kind'] ?? 'text').toString();
  if (kind == 'text') return (m['text'] ?? '').toString().trim();
  final icon = const {'image': '📷', 'video': '🎥', 'audio': '🎤', 'sticker': '🖼️', 'document': '📄', 'location': '📍', 'contact': '👤', 'poll': '📊'}[kind];
  if (icon == null) return '';
  final cap = (m['caption'] ?? '').toString().trim();
  return cap.isEmpty ? '$icon ${tr('k_$kind')}' : '$icon $cap';
}

// ---------------------------------------------------------------- 1. choose a chat

/// Chat to video: choose a chat, tap the messages, get a short video of them.
class ChatVideoPage extends StatefulWidget {
  const ChatVideoPage({super.key});
  @override
  State<ChatVideoPage> createState() => _ChatVideoPageState();
}

class _ChatVideoPageState extends State<ChatVideoPage> {
  List<Map>? _all;
  String _error = '', _find = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = '');
    try {
      final r = await BotApi.I.api('/api/chats');
      final l = ((r['chats'] as List?) ?? []).cast<Map>().where((c) => (c['last'] ?? '').toString().isNotEmpty).toList();
      if (mounted) setState(() => _all = l);
    } catch (e) {
      if (mounted) setState(() => _error = _errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _find.toLowerCase();
    final list = (_all ?? const <Map>[]).where((c) => q.isEmpty || c['name'].toString().toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Chat to video'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: Column(children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VC.green, VC.greenDark]),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(children: [
                  const Icon(Icons.movie_filter_rounded, color: Colors.white, size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(tx('Turn a chat into a video for your status or TikTok. Choose a chat to start.'),
                        style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              TextField(
                onChanged: (v) => setState(() => _find = v.trim()),
                decoration: InputDecoration(
                  hintText: tx('Search chats'),
                  prefixIcon: Icon(Icons.search_rounded, color: VC.sub),
                  filled: true,
                  fillColor: VC.card,
                  contentPadding: EdgeInsets.zero,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                ),
              ),
            ]),
          ),
        ),
        if (_error.isNotEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsets.all(24), child: Text(_error, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
                OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
              ]),
            ),
          )
        else if (_all == null)
          SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator(color: VC.green)))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverList.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final c = list[i], name = c['name'].toString();
                return Material(
                  color: VC.card,
                  borderRadius: BorderRadius.circular(20),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    leading: _Letter(name, 44),
                    title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(c['last'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub)),
                    trailing: Icon(Icons.chevron_right_rounded, color: VC.chevron),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatVideoPick(jid: c['jid'].toString(), name: name))),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }
}

class _Letter extends StatelessWidget {
  const _Letter(this.name, this.size);
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: VC.green),
        child: Text(name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
            style: TextStyle(color: Colors.white, fontSize: size * 0.44, height: 1.1, fontWeight: FontWeight.w800)),
      );
}

// ---------------------------------------------------------------- 2. tap the messages

class ChatVideoPick extends StatefulWidget {
  const ChatVideoPick({super.key, required this.jid, required this.name, this.first});
  final String jid, name;
  final String? first; // the message this was opened from
  @override
  State<ChatVideoPick> createState() => _ChatVideoPickState();
}

class _ChatVideoPickState extends State<ChatVideoPick> {
  List<Map>? _msgs; // newest first
  String _error = '';
  final _picked = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.first != null) _picked.add(widget.first!);
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = '');
    try {
      final r = await BotApi.I.api('/api/chat', query: {'jid': widget.jid, 'limit': '300'});
      final l = ((r['msgs'] as List?) ?? []).cast<Map>().where((m) => chatLineText(m).isNotEmpty).toList().reversed.toList();
      if (mounted) {
        setState(() {
          _msgs = l;
          _picked.retainAll(l.map((m) => m['id'].toString()));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _errText(e));
    }
  }

  void _tap(String id) {
    HapticFeedback.selectionClick();
    if (!_picked.contains(id) && _picked.length >= _maxMessages) return _say(context, tx('Up to {n} messages.', {'n': '$_maxMessages'}));
    setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id));
  }

  void _next() {
    final lines = [for (final m in _msgs!.reversed) if (_picked.contains(m['id'].toString())) ChatLine(m['fromMe'] == true, chatLineText(m))];
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatVideoStudio(lines: lines)));
  }

  @override
  Widget build(BuildContext context) {
    final l = _msgs;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text(tx('Tap the messages for the video'), style: TextStyle(fontSize: 12.5, color: VC.sub)),
        ]),
      ),
      body: _error.isNotEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
              ]),
            )
          : l == null
              ? Center(child: CircularProgressIndicator(color: VC.green))
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                  itemCount: l.length,
                  itemBuilder: (_, i) => _line(l[i]),
                ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _picked.isEmpty || l == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: VC.green,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              onPressed: _next,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text('${tr('next')}  ·  ${_picked.length}/$_maxMessages', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
    );
  }

  Widget _line(Map m) {
    final id = m['id'].toString(), me = m['fromMe'] == true, on = _picked.contains(id);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _tap(id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 26,
            height: 26,
            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? VC.green : Colors.transparent, border: Border.all(color: on ? VC.green : VC.line, width: 2)),
            child: on ? const Icon(Icons.check_rounded, size: 17, color: Colors.white) : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: me ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                decoration: BoxDecoration(
                  color: me ? VC.greenSoft : VC.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: on ? VC.green : Colors.transparent, width: 1.6),
                ),
                child: Text(chatLineText(m), maxLines: 6, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.text, fontSize: 15, height: 1.3)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- 3. the studio

class _Look {
  const _Look(this.name, this.bg, this.bar, this.theirs, this.mine, this.text, this.sub);
  final String name;
  final Color bg, bar, theirs, mine, text, sub;
}

const _looks = [
  _Look('Dark', Color(0xFF0F1512), Color(0xFF18211C), Color(0xFF1E2923), Color(0xFF1B7F5A), Colors.white, Color(0xFF93A19A)),
  _Look('Light', Color(0xFFF4F1EA), Colors.white, Colors.white, Color(0xFFCDEBDB), Color(0xFF18231F), Color(0xFF6D736F)),
  _Look('Green', Color(0xFF145F43), Color(0xFF104D36), Color(0xFF1B7F5A), Colors.white, Colors.white, Color(0xFFB9DCCB)),
];

/// What one picture of the video shows: the first [count] messages, the three dots, or a text in the box that is about to be sent.
class _Shot {
  const _Shot(this.count, {this.dots = -1, this.draft = ''});
  final int count, dots;
  final String draft;
  @override
  bool operator ==(Object other) => other is _Shot && other.count == count && other.dots == dots && other.draft == draft;
  @override
  int get hashCode => Object.hash(count, dots, draft);
}

/// The plan of the video: which picture, for how many milliseconds, and the sound (1 theirs, 2 mine).
List<(_Shot, int, int)> planVideo(List<ChatLine> lines) {
  final out = <(_Shot, int, int)>[(const _Shot(0), 500, 0)];
  // a long chat goes a little faster, so that it stays under a minute
  final chars = lines.fold<int>(0, (a, l) => a + math.min(l.text.characters.length, 90));
  final est = lines.length * 2100 + chars * 34;
  final f = est > 50000 ? 50000 / est : 1.0;
  int ms(num v) => math.max(60, (v * f).round());
  for (var i = 0; i < lines.length; i++) {
    final n = math.min(lines[i].text.characters.length, 90);
    if (lines[i].me) {
      out.add((_Shot(i, draft: lines[i].text), ms(550 + n * 8), 0));
    } else {
      final rounds = 1 + math.min(3, n ~/ 25);
      for (var r = 0; r < rounds * 3; r++) {
        out.add((_Shot(i, dots: r % 3), ms(170), 0));
      }
    }
    out.add((_Shot(i + 1), ms(750 + n * 34), lines[i].me ? 2 : 1));
  }
  out.add((_Shot(lines.length), 1400, 0));
  return out;
}

class ChatVideoStudio extends StatefulWidget {
  const ChatVideoStudio({super.key, required this.lines});
  final List<ChatLine> lines;
  @override
  State<ChatVideoStudio> createState() => _ChatVideoStudioState();
}

class _ChatVideoStudioState extends State<ChatVideoStudio> {
  final _box = GlobalKey();
  final _name = TextEditingController();
  int _look = 0;
  bool _sound = true;
  _Shot _shot = const _Shot(0);
  Timer? _play;
  int _at = 0;
  double? _work; // 0 to 1 while the pictures are taken, 2 while the server makes the video

  List<ChatLine> get _lines => widget.lines;
  String get _shownName => _name.text.trim().isEmpty ? tx('My friend') : _name.text.trim();

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _play?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _restart() {
    _play?.cancel();
    _at = 0;
    _tick();
  }

  void _tick() {
    if (!mounted || _work != null) return;
    final plan = planVideo(_lines);
    if (_at >= plan.length) _at = 0;
    final s = plan[_at++];
    setState(() => _shot = s.$1);
    _play = Timer(Duration(milliseconds: s.$2), _tick);
  }

  Future<void> _make() async {
    if (_work != null || _lines.isEmpty) return;
    FocusScope.of(context).unfocus();
    _play?.cancel();
    setState(() => _work = 0);
    try {
      final plan = planVideo(_lines);
      final frames = <String>[], known = <_Shot, int>{}, steps = <List<int>>[];
      final need = plan.map((s) => s.$1).toSet().length;
      for (final s in plan) {
        var i = known[s.$1];
        if (i == null) {
          setState(() {
            _shot = s.$1;
            _work = frames.length / need;
          });
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
          final b = _box.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          if (!mounted) return;
          i = known[s.$1] = frames.length;
          frames.add(base64Encode(png!.buffer.asUint8List()));
        }
        steps.add([i, s.$2, s.$3]);
      }
      setState(() => _work = 2);
      final Uint8List video = await BotApi.I.chatVideo(frames, steps, sound: _sound);
      final f = File('${await Downloads.getTempDir()}/chat-video-${DateTime.now().millisecondsSinceEpoch}.mp4');
      await f.writeAsBytes(video);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _VideoDone(file: f)));
    } catch (e) {
      if (mounted) _say(context, _errText(e));
    } finally {
      if (mounted) {
        setState(() => _work = null);
        _restart();
      }
    }
  }

  Future<void> _edit() async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, backgroundColor: VC.bg, builder: (_) => _EditLines(_lines));
    if (!mounted) return;
    if (_lines.isEmpty) return Navigator.pop(context);
    _restart();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _work != null;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tx('Your video'), style: const TextStyle(fontWeight: FontWeight.w800))),
        body: SafeArea(
          top: false,
          child: Column(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: Container(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), boxShadow: [BoxShadow(color: VC.green.withAlpha(60), blurRadius: 34, spreadRadius: 2)]),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: Stack(fit: StackFit.expand, children: [
                          FittedBox(
                            fit: BoxFit.cover,
                            child: RepaintBoundary(
                              key: _box,
                              // always the same size, whatever the phone's text size is
                              child: MediaQuery(
                                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                                child: SizedBox(width: 360, height: 640, child: _Scene(lines: _lines, shot: _shot, look: _looks[_look], name: _shownName)),
                              ),
                            ),
                          ),
                          if (busy)
                            ColoredBox(
                              color: Colors.black54,
                              child: Center(
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  SizedBox(width: 58, height: 58, child: CircularProgressIndicator(strokeWidth: 5, color: Colors.white, value: _work! > 1 ? null : _work)),
                                  const SizedBox(height: 14),
                                  Text(_work! > 1 ? tx('Making the video…') : '${(_work! * 100).round()}%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                ]),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IgnorePointer(ignoring: busy, child: AnimatedOpacity(duration: const Duration(milliseconds: 200), opacity: busy ? 0.45 : 1, child: _controls())),
          ]),
        ),
      ),
    );
  }

  Widget _controls() => Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _name,
            maxLength: 24,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              hintText: tx('Name in the video (the real one is hidden)'),
              prefixIcon: Icon(Icons.person_outline_rounded, color: VC.sub),
              filled: true,
              fillColor: VC.soft,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            for (var i = 0; i < _looks.length; i++)
              Semantics(
                button: true,
                selected: _look == i,
                label: _looks[i].name,
                child: GestureDetector(
                  onTap: () => setState(() => _look = i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 42,
                    height: 42,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: _looks[i].bg, shape: BoxShape.circle, border: Border.all(color: _look == i ? VC.green : VC.line, width: _look == i ? 3 : 1.5)),
                    child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: _looks[i].mine)),
                  ),
                ),
              ),
            const Spacer(),
            IconButton.filledTonal(
              tooltip: tx('Sound'),
              onPressed: () => setState(() => _sound = !_sound),
              icon: Icon(_sound ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: _sound ? VC.green : VC.sub),
            ),
            const SizedBox(width: 6),
            FilledButton.tonalIcon(onPressed: _edit, icon: const Icon(Icons.edit_rounded, size: 18), label: Text(tx('Edit'))),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: Colors.white, shape: const StadiumBorder()),
              onPressed: _make,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(tx('Make the video'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      );
}

/// One picture of the video: 360 x 640, drawn at twice that.
class _Scene extends StatelessWidget {
  const _Scene({required this.lines, required this.shot, required this.look, required this.name});
  final List<ChatLine> lines;
  final _Shot shot;
  final _Look look;
  final String name;

  Color _ink(bool me) => me && look.mine == Colors.white ? const Color(0xFF145F43) : look.text;

  Widget _bubble(bool me, Widget child) => Align(
        alignment: me ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 262),
          decoration: BoxDecoration(
            color: me ? look.mine : look.theirs,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(22),
              topRight: const Radius.circular(22),
              bottomLeft: Radius.circular(me ? 22 : 6),
              bottomRight: Radius.circular(me ? 6 : 22),
            ),
          ),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final shown = lines.take(shot.count).toList();
    return Material(
      color: look.bg,
      child: Column(children: [
        Container(
          color: look.bar,
          padding: const EdgeInsets.fromLTRB(16, 26, 16, 12),
          child: Row(children: [
            _Letter(name, 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: look.text, fontSize: 18, fontWeight: FontWeight.w800)),
                Text(shot.dots >= 0 ? tx('typing…') : 'online', style: TextStyle(color: look.sub, fontSize: 13)),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ListView(
              reverse: true,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              children: [
                if (shot.dots >= 0)
                  _bubble(
                    false,
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (var i = 0; i < 3; i++)
                          Transform.translate(
                            offset: Offset(0, i == shot.dots ? -4 : 0),
                            child: Container(
                              width: 9,
                              height: 9,
                              margin: EdgeInsets.only(right: i < 2 ? 5 : 0),
                              decoration: BoxDecoration(shape: BoxShape.circle, color: i == shot.dots ? look.text : look.sub),
                            ),
                          ),
                      ]),
                    ),
                  ),
                for (final l in shown.reversed) _bubble(l.me, Text(l.text, style: TextStyle(color: _ink(l.me), fontSize: 17, height: 1.32))),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(children: [
            Expanded(
              child: Container(
                height: 44,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(color: look.bar, borderRadius: BorderRadius.circular(24)),
                child: Text(shot.draft.isEmpty ? tr('typeMessage') : shot.draft.replaceAll('\n', ' '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: shot.draft.isEmpty ? look.sub : look.text, fontSize: 15)),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(shape: BoxShape.circle, color: look.mine == Colors.white ? Colors.white : const Color(0xFF1B7F5A)),
              child: Icon(shot.draft.isEmpty ? Icons.mic_rounded : Icons.send_rounded, size: 22, color: look.mine == Colors.white ? const Color(0xFF145F43) : Colors.white),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text('zanebot.online', style: TextStyle(color: look.sub, fontSize: 11.5, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

/// Change or take out single messages (a name or a number that should not be seen).
class _EditLines extends StatefulWidget {
  const _EditLines(this.lines);
  final List<ChatLine> lines;
  @override
  State<_EditLines> createState() => _EditLinesState();
}

class _EditLinesState extends State<_EditLines> {
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(tx('Take out names, numbers and anything private before you share it.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
                children: [
                  for (final l in widget.lines)
                    Padding(
                      key: ObjectKey(l),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: l.text,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 300,
                            onChanged: (v) => l.text = v.trim().isEmpty ? '…' : v.trim(),
                            decoration: InputDecoration(
                              counterText: '',
                              filled: true,
                              fillColor: l.me ? VC.greenSoft : VC.card,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        IconButton(tooltip: tx('Remove'), onPressed: () => setState(() => widget.lines.remove(l)), icon: Icon(Icons.delete_outline_rounded, color: VC.red)),
                      ]),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: GreenButton(tr('done'), onPressed: () => Navigator.pop(context)),
            ),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- 4. the video

class _VideoDone extends StatefulWidget {
  const _VideoDone({required this.file});
  final File file;
  @override
  State<_VideoDone> createState() => _VideoDoneState();
}

class _VideoDoneState extends State<_VideoDone> {
  static const _media = MethodChannel('zane/media');
  late final VideoPlayerController _c = VideoPlayerController.file(widget.file);
  String? _uri;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      Native.speaker();
      _c
        ..setLooping(true)
        ..play();
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _c.dispose();
    widget.file.delete().then((_) {}, onError: (_) {});
    super.dispose();
  }

  Future<void> _save({bool share = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _uri ??= await _media.invokeMethod<String>('save', {'path': widget.file.path, 'name': 'zanebot-chat-${DateTime.now().millisecondsSinceEpoch}.mp4', 'mime': 'video/mp4'});
      if (share && _uri != null) {
        await _c.pause();
        await _media.invokeMethod<void>('share', {'uri': _uri, 'mime': 'video/mp4'});
      } else if (mounted) {
        _say(context, tr('dlDone'));
      }
    } catch (_) {
      if (mounted) _say(context, tr('dlFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Your video is ready'), style: const TextStyle(fontWeight: FontWeight.w800))),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
            child: Column(children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: _c.value.isInitialized
                          ? GestureDetector(onTap: () => setState(() => _c.value.isPlaying ? _c.pause() : _c.play()), child: VideoPlayer(_c))
                          : ColoredBox(color: VC.card, child: Center(child: CircularProgressIndicator(color: VC.green))),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(shape: const StadiumBorder(), foregroundColor: VC.green, side: BorderSide(color: VC.green, width: 1.5)),
                      onPressed: _busy ? null : _save,
                      icon: const Icon(Icons.download_rounded),
                      label: Text(tr('save')),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(shape: const StadiumBorder(), backgroundColor: VC.green, foregroundColor: Colors.white),
                      onPressed: _busy ? null : () => _save(share: true),
                      icon: const Icon(Icons.share_rounded),
                      label: Text(tx('Share')),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      );
}
