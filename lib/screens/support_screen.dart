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

  Future<void> _human() async {
    final id = _id;
    if (id == null || _sending) return;
    setState(() => _sending = true);
    try {
      final t = await BotApi.I.supportHuman(id);
      if (mounted) setState(() => _t = t);
      _toBottom();
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _id = widget.threadId;
    _load();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _load());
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
    if (id == null) return;
    try {
      final t = await BotApi.I.thread(id);
      final grew = ((t['messages'] as List?)?.length ?? 0) != ((_t?['messages'] as List?)?.length ?? 0);
      if (!mounted) return;
      setState(() => _t = t);
      if (grew) _toBottom();
      SupportUnread.I.refresh(); // the server marked it read: the red number goes away now
    } catch (_) {}
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _send() async {
    final text = _input.text.trim();
    final photo = _photo;
    if ((text.isEmpty && photo == null) || _sending) return;
    setState(() => _sending = true);
    try {
      final t = _id == null
          ? await BotApi.I.newThread('help', 'Help', text, info: 'v${Config.appVersion}', photo: photo)
          : await BotApi.I.sendMessage(_id!, text, photo: photo);
      _id = t['id'] as String;
      _input.clear();
      _photo = null;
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
        final waiting = ai && msgs.isNotEmpty && msgs.last['from'] == 'user';
        return Scaffold(
          appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)), actions: [
            if (ai)
              TextButton.icon(
                onPressed: _sending ? null : _human,
                icon: Icon(Icons.support_agent_rounded, size: 18, color: VC.green),
                label: Text(tx('Talk to the team'), style: TextStyle(color: VC.green, fontWeight: FontWeight.w700)),
              ),
          ]),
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
                    ]),
                  ),
                for (final m in msgs) _bubble(m),
                if (waiting)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)),
                      const SizedBox(width: 10),
                      Text(tx('AI assistant is writing…'), style: TextStyle(color: VC.sub, fontSize: 13)),
                    ]),
                  ),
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
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(hintText: tr('typeMessage'), border: InputBorder.none),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('send'),
                    onPressed: _sending ? null : _send,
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
          if ((m['text'] ?? '').toString().isNotEmpty) SelectableText(m['text'].toString(), style: const TextStyle(fontSize: 14.5)),
          const SizedBox(height: 2),
          Text('${two(at.hour)}:${two(at.minute)}', style: TextStyle(fontSize: 10.5, color: VC.sub)),
        ]),
      ),
    );
  }
}
