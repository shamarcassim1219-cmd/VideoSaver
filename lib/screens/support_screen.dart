import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/config.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'settings_screen.dart' show SupportUnread;

const _subjects = ['Bot not working', 'Payment or plan', 'Video download', 'App problem', 'Other'];

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Report a problem: pick a subject, write, send. It goes to Shamar -> Inbox.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  String _subject = _subjects.first;
  final _text = TextEditingController();
  bool _busy = false;

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) return _toast(context, tr('describe'));
    setState(() => _busy = true);
    try {
      final th = await BotApi.I.newThread('report', _subject, t, info: 'v${Config.appVersion}');
      if (!mounted) return;
      _toast(context, tr('reportSent'));
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ThreadScreen(threadId: th['id'] as String)));
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('report'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
            SectionLabel(tr('chooseSubject')),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in _subjects)
                ChoiceChip(
                  label: Text(tr('subj_$s')),
                  selected: _subject == s,
                  selectedColor: VC.greenSoft,
                  onSelected: (_) => setState(() => _subject = s),
                ),
            ]),
            const SizedBox(height: 18),
            TextField(
              controller: _text,
              minLines: 5,
              maxLines: 10,
              maxLength: 2000,
              decoration: InputDecoration(
                hintText: tr('describe'),
                filled: true,
                fillColor: VC.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
              ),
            ),
            const SizedBox(height: 12),
            GreenButton(tr('submit'), busy: _busy, onPressed: _send),
          ]),
        ),
      );
}

/// Help chat with the Local Team (one open chat per phone).
class HelpChatScreen extends StatefulWidget {
  const HelpChatScreen({super.key});
  @override
  State<HelpChatScreen> createState() => _HelpChatScreenState();
}

class _HelpChatScreenState extends State<HelpChatScreen> {
  String? _id;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    try {
      final list = await BotApi.I.threads();
      final help = list.where((t) => t['type'] == 'help').toList();
      // a reply you have not seen comes first (even in a thread that was closed since), else the open chat
      final unseen = help.where((t) => ((t['unread'] as num?)?.toInt() ?? 0) > 0).toList();
      final open = help.where((t) => t['status'] != 'closed').toList();
      if (unseen.isNotEmpty) {
        _id = unseen.first['id'] as String;
      } else if (open.isNotEmpty) {
        _id = open.first['id'] as String;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return Scaffold(body: Center(child: CircularProgressIndicator(color: VC.green)));
    return ThreadScreen(threadId: _id, helpMode: true);
  }
}

/// All my reports and help chats.
class MyMessagesScreen extends StatefulWidget {
  const MyMessagesScreen({super.key});
  @override
  State<MyMessagesScreen> createState() => _MyMessagesScreenState();
}

class _MyMessagesScreenState extends State<MyMessagesScreen> {
  List<Map<String, dynamic>>? _list;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _list = await BotApi.I.threads();
      _err = null;
    } on BotError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('myMessages'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              if (_err != null) Padding(padding: const EdgeInsets.all(30), child: Text(_err!, textAlign: TextAlign.center)),
              if (_list == null && _err == null) Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: VC.green))),
              if (_list != null && _list!.isEmpty)
                Padding(padding: const EdgeInsets.all(40), child: Text(tr('noMessages'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
              for (final t in _list ?? <Map<String, dynamic>>[]) _tile(t),
            ]),
          ),
        ),
      );

  Widget _tile(Map<String, dynamic> t) {
    final unread = (t['unread'] as num?)?.toInt() ?? 0;
    final last = t['last'] as Map?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: VC.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThreadScreen(threadId: t['id'] as String)));
            _load();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              IconBubble(t['type'] == 'help' ? Icons.support_agent_rounded : Icons.report_problem_rounded, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('subj_${t['subject']}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (last != null)
                    Text('${last['from'] == 'admin' ? 'Local Team' : tr('you')}: ${last['text']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub)),
                ]),
              ),
              if (unread > 0)
                CircleAvatar(radius: 11, backgroundColor: VC.green, child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 11)))
              else if (t['status'] == 'closed')
                Text(tr('closed'), style: TextStyle(fontSize: 12, color: VC.sub)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One conversation with the Local Team. [threadId] null + [helpMode] = a new help chat starts with the first message.
class ThreadScreen extends StatefulWidget {
  final String? threadId;
  final bool helpMode;
  const ThreadScreen({super.key, this.threadId, this.helpMode = false});
  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  String? _id;
  Map<String, dynamic>? _t;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  bool _sending = false;
  Uint8List? _photo;
  bool _loading = false;
  int _askNo = 0; // goes up with every send: an answer that was asked for before it is old
  DateTime _toldTyping = DateTime(2000);
  final _shown = <int>{}; // answers that have been written out already
  Set<int>? _old; // the messages that were there when the page was opened

  void _typing(String v) {
    final id = _id;
    if (id == null || v.trim().isEmpty || DateTime.now().difference(_toldTyping).inMilliseconds < 2500) return;
    _toldTyping = DateTime.now();
    BotApi.I.supportTyping(id).catchError((_) {});
  }

  Future<void> _pick() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (b.length > 2900000) {
        if (mounted) _toast(context, tr('mediaTooBig'));
        return;
      }
      if (mounted) setState(() => _photo = b);
    } catch (_) {
      if (mounted) _toast(context, tx('That photo cannot be used. Send a JPG, PNG or WebP picture.'));
    }
  }

  @override
  void initState() {
    super.initState();
    _id = widget.threadId;
    _load();
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = _id;
    if (id == null || _loading || _sending) return;
    _loading = true;
    final no = _askNo;
    try {
      final t = await BotApi.I.thread(id);
      if (!mounted || no != _askNo || id != _id) return;
      final grew = ((t['messages'] as List?)?.length ?? 0) != ((_t?['messages'] as List?)?.length ?? 0);
      final typing = t['typing'] == true && _t?['typing'] != true;
      setState(() {
        _t = t;
        _old ??= {for (final m in (t['messages'] as List? ?? const [])) ((m as Map)['at'] as num? ?? 0).toInt()};
      });
      if (grew || typing) _toBottom();
      if (grew) SupportUnread.I.refresh(); // the server marked it read: the red number goes away now
    } catch (_) {
    } finally {
      _loading = false;
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  /// [ready] = one of the topic buttons instead of what is typed (that stays in the box).
  Future<void> _sendMsg([String? ready]) async {
    final text = ready ?? _input.text.trim();
    final photo = ready == null ? _photo : null;
    if ((text.isEmpty && photo == null) || _sending) return;
    _askNo++;
    setState(() => _sending = true);
    try {
      _old ??= {};
      final t = _id == null
          ? await BotApi.I.newThread('help', 'Help', text, info: 'v${Config.appVersion}', photo: photo)
          : await BotApi.I.sendMessage(_id!, text, photo: photo);
      _id = t['id'] as String;
      if (ready == null) {
        _input.clear();
        _photo = null;
      }
      if (mounted) setState(() => _t = t);
      _toBottom();
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final msgs = ((_t?['messages'] as List?) ?? []).cast<Map>();
        final title = _t == null ? (widget.helpMode ? tr('helpChat') : '') : (_t!['type'] == 'help' ? tr('helpChat') : tr('subj_${_t!['subject']}'));
        // the AI helper answers: its reply to the last message is on the way
        final ai = _t?['ai'] == true && _t?['status'] != 'closed';
        final waiting = _t?['status'] != 'closed' && (_t?['typing'] == true || (ai && msgs.isNotEmpty && msgs.last['from'] == 'user'));
        return Scaffold(
          appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
          body: Column(children: [
            Expanded(
              child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), children: [
                if (msgs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(children: [
                      IconBubble(Icons.support_agent_rounded, size: 72, bg: VC.card),
                      const SizedBox(height: 12),
                      Text(tr('helpIntro'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                      if (widget.helpMode) ...[
                        const SizedBox(height: 18),
                        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                          _topic(Icons.smart_toy_rounded, tx('My bot'), 'I need help with my bot'),
                          _topic(Icons.payments_rounded, tx('Payments'), 'I need help with a payment'),
                          _topic(Icons.link_rounded, tx('Linking'), 'I need help with linking my number'),
                          _topic(Icons.person_rounded, tx('Talk to a person'), _askPerson),
                        ]),
                      ],
                    ]),
                  ),
                for (final m in msgs) _bubble(m),
                if (waiting) _TypingBubble(name: ai ? tx('AI assistant') : 'Local Team'),
                if (_t?['status'] == 'closed')
                  Padding(padding: const EdgeInsets.all(12), child: Text(tr('closed'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 12))),
              ]),
            ),
            if (_t?['status'] == 'closed')
              SafeArea(
                top: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: BoxDecoration(color: VC.card, border: Border(top: BorderSide(color: VC.line))),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.lock_rounded, size: 16, color: VC.sub),
                      const SizedBox(width: 6),
                      Flexible(child: Text(tr('chatClosed'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 13))),
                    ]),
                    if (widget.helpMode) ...[
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: VC.green),
                        onPressed: () => setState(() {
                          _id = null;
                          _t = null;
                        }),
                        icon: const Icon(Icons.add_comment_rounded, size: 18),
                        label: Text(tr('newChat')),
                      ),
                    ],
                  ]),
                ),
              )
            else
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                decoration: BoxDecoration(color: VC.card, border: Border(top: BorderSide(color: VC.line))),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (ai && msgs.isNotEmpty && !waiting)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 0, 6),
                    child: _topic(Icons.person_rounded, tx('Talk to a person'), _askPerson),
                  ),
                if (_photo != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 0, 8),
                    child: Row(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(_photo!, width: 64, height: 64, fit: BoxFit.cover)),
                      IconButton(onPressed: _sending ? null : () => setState(() => _photo = null), icon: Icon(Icons.close_rounded, color: VC.sub)),
                    ]),
                  ),
                Row(children: [
                  IconButton(
                    tooltip: tx('Add a photo'),
                    onPressed: _sending ? null : _pick,
                    icon: Icon(Icons.add_photo_alternate_outlined, color: VC.green),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      onChanged: _typing,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(hintText: tr('typeMessage'), border: InputBorder.none),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('send'),
                    onPressed: _sending ? null : () => _sendMsg(),
                    icon: _sending
                        ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))
                        : Icon(Icons.send_rounded, color: VC.green),
                  ),
                ]),
                ]),
              ),
            ),
          ]),
        );
      });

  // the server knows these words and gives the chat to the team at once (support-ai.js, wantsHuman)
  static const _askPerson = 'I want to talk to the Local Team';

  Widget _topic(IconData i, String label, String text) => ActionChip(
        avatar: Icon(i, size: 17, color: VC.green),
        label: Text(label),
        backgroundColor: VC.soft,
        side: BorderSide(color: VC.line),
        shape: const StadiumBorder(),
        onPressed: _sending ? null : () => _sendMsg(tx(text)),
      );

  Widget _img(String name, double? width) => CachedNetworkImage(
        imageUrl: BotApi.I.supportImgUrl(_id!, name),
        cacheKey: 'support-$name',
        httpHeaders: BotApi.I.headers,
        width: width,
        fit: BoxFit.contain,
        placeholder: (_, __) => SizedBox(width: width, height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))),
        errorWidget: (_, __, ___) => SizedBox(width: width, height: 80, child: Icon(Icons.broken_image_outlined, color: VC.sub)),
      );

  void _open(String name) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: Center(child: InteractiveViewer(maxScale: 5, child: _img(name, null))),
        ),
      ));

  Widget _bubble(Map m) {
    final me = m['from'] == 'user';
    final key = ((m['at'] as num?) ?? 0).toInt();
    final at = DateTime.fromMillisecondsSinceEpoch(((m['at'] as num?) ?? 0).toInt());
    String two(int x) => x.toString().padLeft(2, '0');
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: me ? VC.greenSoft : VC.card,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(me ? 16 : 4),
            bottomRight: Radius.circular(me ? 4 : 16),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!me) Text(m['ai'] == true ? tx('AI assistant') : 'Local Team', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: VC.green)),
          if ((m['img'] ?? '').toString().isNotEmpty && _id != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: GestureDetector(
                onTap: () => _open(m['img'].toString()),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: _img(m['img'].toString(), 200)),
              ),
            ),
          if ((m['text'] ?? '').toString().isNotEmpty)
            // an answer that comes in while the page is open is written out letter by letter
            if (!me && _old != null && !_old!.contains(key) && !_shown.contains(key))
              _WriteOut(m['text'].toString(), key: ValueKey(key), onDone: () => _shown.add(key))
            else
              SelectableText(m['text'].toString(), style: const TextStyle(fontSize: 14.5)),
          const SizedBox(height: 2),
          Text('${two(at.hour)}:${two(at.minute)}', style: TextStyle(fontSize: 10.5, color: VC.sub)),
        ]),
      ),
    );
  }
}

/// Three moving dots, like WhatsApp shows while the other side is typing.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble({required this.name});
  final String name;
  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          label: tx('typing…'),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(12, 9, 14, 11),
            decoration: BoxDecoration(
              color: VC.card,
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16), bottomRight: Radius.circular(16), bottomLeft: Radius.circular(4)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(widget.name, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: VC.green)),
              const SizedBox(height: 9),
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < 3; i++) _dot(i),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _dot(int i) {
    // each dot jumps in turn, then all of them rest a moment
    final x = (_c.value - i * 0.16) % 1.0;
    final up = x < 0.4 ? Curves.easeInOut.transform(x < 0.2 ? x / 0.2 : (0.4 - x) / 0.2) : 0.0;
    return Transform.translate(
      offset: Offset(0, -5 * up),
      child: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(right: 5),
        decoration: BoxDecoration(shape: BoxShape.circle, color: Color.lerp(VC.sub, VC.green, up)),
      ),
    );
  }
}

/// Writes a text out letter by letter. The rest is there but not visible yet, so nothing on the page moves.
class _WriteOut extends StatelessWidget {
  const _WriteOut(this.text, {super.key, required this.onDone});
  final String text;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final all = text.characters;
    final n = all.length;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: n.toDouble()),
      duration: Duration(milliseconds: (n * 16).clamp(200, 3000).toInt()),
      onEnd: onDone,
      builder: (_, v, __) {
        final k = v.floor();
        return Text.rich(
          TextSpan(children: [
            TextSpan(text: all.take(k).toString()),
            TextSpan(text: all.skip(k).toString(), style: const TextStyle(color: Colors.transparent)),
          ]),
          style: const TextStyle(fontSize: 14.5),
        );
      },
    );
  }
}
