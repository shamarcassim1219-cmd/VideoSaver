import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/christmas.dart';
import '../core/config.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/theme.dart';
import 'howto_page.dart' show HowToVideo;
import 'settings_screen.dart' show SupportUnread;
import 'tick.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// The app, the system and the phone, for the team.
Future<String> _phoneInfo() async {
  final os = isIos ? 'iPhone' : 'Android';
  try {
    return '${Config.appName} v${Config.appVersion} (${await Native.versionCode()}) · $os ${await Native.osVersion()} · ${await Native.deviceName()}';
  } catch (_) {
    return '${Config.appName} v${Config.appVersion} · $os';
  }
}

/// Help chat with the Local Team (one open chat per phone).
class HelpChatScreen extends StatefulWidget {
  const HelpChatScreen({super.key});
  @override
  State<HelpChatScreen> createState() => _HelpChatScreenState();
}

class _HelpChatScreenState extends State<HelpChatScreen> with NoSnow {
  static String _lastId = '', _lastAcc = ''; // the chat that was open the last time: it is there at once
  static String get _acc => '${BotApi.I.headers}';
  String? _id;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (_lastId.isNotEmpty && _lastAcc == _acc) {
      _id = _lastId;
      _loading = false;
    } else {
      // the app was closed since: the chat that was open the last time is kept on the phone
      PageKeep.get('help').then((h) {
        final id = (h?['id'] ?? '').toString();
        if (!mounted || !_loading || id.isEmpty) return;
        setState(() {
          _id = id;
          _kept = true;
          _loading = false;
        });
      });
    }
    _find();
  }

  bool _kept = false; // _id is only what this phone remembers

  Future<void> _find() async {
    final acc = AccountApi.I.email;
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
      } else if (_kept) {
        _id = null; // that chat is over
      }
      PageKeep.put('help', {'id': _id ?? ''}, acc: acc);
    } catch (_) {}
    _lastId = _id ?? '';
    _lastAcc = _acc;
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: SizedBox.expand());
    return ThreadScreen(key: ValueKey(_id), threadId: _id, helpMode: true);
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
                    Text('${last['from'] == 'admin' ? (t['helper'] is Map ? (t['helper'] as Map)['name'] : 'Shamzzz team') : tr('you')}: ${last['text']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub)),
                ]),
              ),
              if (unread > 0)
                CircleAvatar(radius: 11, backgroundColor: VC.green, child: Text('$unread', style: TextStyle(color: VC.on, fontSize: 11)))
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
  static final _keep = <String, Map<String, dynamic>>{}; // the chats as they were seen last
  static int _outN = 0;
  final _out = <Map>[]; // my messages that are on the way: they are in the chat at once
  bool _going = false;
  Uint8List? _photo;
  bool _loading = false;
  int _askNo = 0; // goes up with every send: an answer that was asked for before it is old
  int _rated = 0; // the stars just given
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
    _t = _keep[_id];
    if (_t != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toBottom(jump: true));
    } else if (_id != null) {
      final id = _id!;
      PageKeep.get('help $id').then((t) {
        if (!mounted || t == null || _t != null || _id != id) return;
        setState(() => _t = t);
        _toBottom(jump: true);
      });
    }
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
    if (id == null || _loading || _going) return;
    _loading = true;
    final no = _askNo, acc = AccountApi.I.email;
    try {
      final t = await BotApi.I.thread(id);
      _save(id, t, acc);
      if (!mounted || no != _askNo || id != _id) return;
      final grew = ((t['messages'] as List?)?.length ?? 0) != ((_t?['messages'] as List?)?.length ?? 0);
      final typing = t['typing'] == true && _t?['typing'] != true;
      setState(() {
        _t = _keep[id] = t;
        _old ??= {for (final m in (t['messages'] as List? ?? const [])) ((m as Map)['at'] as num? ?? 0).toInt()};
      });
      if (grew || typing) _toBottom();
      if (grew) SupportUnread.I.refresh(); // the server marked it read: the red number goes away now
    } catch (_) {
    } finally {
      _loading = false;
    }
  }

  static final _saved = <String, String>{}; // asked every moment: written only when something is new
  static void _save(String id, Map<String, dynamic> t, String acc) {
    final x = {...t}..remove('typing');
    final s = jsonEncode(x);
    if (_saved['$acc $id'] == s) return;
    _saved['$acc $id'] = s;
    PageKeep.put('help $id', x, acc: acc);
  }

  void _toBottom({bool jump = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        if (jump) return _scroll.jumpTo(_scroll.position.maxScrollExtent);
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  /// [ready] = one of the topic buttons instead of what is typed (that stays in the box).
  Future<void> _sendMsg([String? ready]) async {
    final text = ready ?? _input.text.trim();
    final photo = ready == null ? _photo : null;
    if ((text.isEmpty && photo == null) ) return;
    HapticFeedback.selectionClick();
    if (ready == null) _input.clear();
    setState(() {
      _out.add({'from': 'user', 'text': text, 'at': DateTime.now().millisecondsSinceEpoch, 'out': _outN++, if (photo != null) 'mem': photo});
      if (ready == null) _photo = null;
    });
    _toBottom();
    _push();
  }

  /// Sends what waits, one after the other. One that did not go stays in the chat: a tap on it tries again.
  Future<void> _push() async {
    if (_going) return;
    _going = true;
    while (mounted) {
      final m = _out.where((x) => x['bad'] != true).firstOrNull;
      if (m == null) break;
      if (!await _one(m)) {
        for (final x in _out) {
          x['bad'] = true; // the ones after it wait too, so the order stays
        }
        if (mounted) setState(() {});
      }
    }
    _going = false;
  }

  Future<bool> _one(Map m) async {
    final text = m['text'] as String, photo = m['mem'] as Uint8List?;
    _askNo++;
    try {
      _old ??= {};
      final t = _id == null
          ? await BotApi.I.newThread('help', 'Help', text, info: await _phoneInfo(), photo: photo)
          : await BotApi.I.sendMessage(_id!, text, photo: photo);
      _id = t['id'] as String;
      _HelpChatScreenState._lastId = widget.helpMode ? _id! : _HelpChatScreenState._lastId;
      _keep[_id!] = t;
      _save(_id!, t, AccountApi.I.email);
      if (widget.helpMode) PageKeep.put('help', {'id': _id!}, acc: AccountApi.I.email);
      _out.remove(m);
      if (mounted) setState(() => _t = t);
      _toBottom();
      return true;
    } catch (e) {
      if (mounted) _toast(context, e is BotError ? e.message : tx('Something went wrong. Try again.'));
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final msgs = [...((_t?['messages'] as List?) ?? []).cast<Map>(), ..._out];
        final report = _t != null && _t!['type'] != 'help', closed = _t?['status'] == 'closed';
        final live = _t?['live'] == true || report; // a person answers
        // the AI helper answers: its reply to the last message is on the way
        final ai = _t?['ai'] == true && !closed;
        final waiting = !closed && (_t?['typing'] == true || (ai && _out.isEmpty && msgs.isNotEmpty && msgs.last['from'] == 'user'));
        final queue = closed ? null : _t?['queue'] as Map?;
        final helper = live && !closed && !report ? _t!['helper'] as Map? : null; // a helper of ours is in the chat
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: barsFor(true, VC.bg).copyWith(systemNavigationBarIconBrightness: VC.dark ? Brightness.light : Brightness.dark), // white signs on the green top
          child: Scaffold(
          body: Column(children: [
            _head(live, report ? tr('subj_${_t!['subject']}') : helper != null ? '${helper['name']}' : live ? 'Shamzzz team' : 'Zonara Help', helper != null ? 'Zonara Support' : live && !report ? tx('In this chat with you') : report ? 'Shamzzz team' : tx('AI assistant'), photo: '${helper?['photo'] ?? ''}'),
            if (queue != null) _place(((queue['n'] as num?) ?? 1).toInt(), queue['here'] == true),
            Expanded(
              child: msgs.isEmpty
                  ? _start()
                  : ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(12, 10, 12, 10), children: [
                      for (var i = 0; i < msgs.length; i++) ...[
                        if (i == 0 || _day(msgs[i]) != _day(msgs[i - 1])) _pill(_dayText(msgs[i])),
                        if (msgs[i]['joined'] == true)
                          _pill(msgs[i]['agent'] is Map || msgs[i]['helper'] != null ? '${msgs[i]['text']}' : tx('Shamzzz team is in the chat'))
                        else if (msgs[i]['moved'] == true)
                          _pill('${msgs[i]['text']}')
                        else
                          _bubble(msgs[i]),
                      ],
                      if (waiting) Row(crossAxisAlignment: CrossAxisAlignment.end, children: [_face(!live), const SizedBox(width: 8), const _TypingBubble()]),
                    ]),
            ),
            if (closed)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_t?['askRate'] == true) _stars(),
                    Text(tr('chatClosed'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 13)),
                    if (widget.helpMode) ...[
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on, minimumSize: Size.fromHeight(50), shape: StadiumBorder()),
                        onPressed: () => setState(() {
                          _id = null;
                          _t = null;
                          _rated = 0;
                        }),
                        icon: const Icon(Icons.add_comment_rounded, size: 18),
                        label: Text(tr('newChat')),
                      ),
                    ],
                  ]),
                ),
              )
            else
              _box(),
          ]),
        ));
      });

  /// Once, after a chat with a helper: one tap on a star.
  Widget _stars() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tx('How was the help?'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var n = 1; n <= 5; n++)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.star_rounded, size: 32, color: n <= _rated ? const Color(0xFFE7A93B) : VC.line),
                onPressed: _rated > 0 ? null : () => _rate(n),
              ),
          ]),
        ]),
      );

  Future<void> _rate(int n) async {
    final id = _id;
    if (id == null) return;
    setState(() => _rated = n);
    try {
      await BotApi.I.supportRate(id, n);
      if (mounted) _toast(context, tx('Thank you'));
    } catch (_) {
      if (mounted) setState(() => _rated = 0);
    }
  }

  Widget _head(bool person, String title, String sub, {String photo = ''}) => Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(4, MediaQuery.paddingOf(context).top + 8, 16, 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: Look.card, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        ),
        child: Row(children: [
          if (Navigator.of(context).canPop()) const BackButton(color: VC.onCard) else const SizedBox(width: 12),
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: VC.onCard.withAlpha(26), shape: BoxShape.circle),
            clipBehavior: Clip.antiAlias,
            child: photo.isNotEmpty
                ? CachedNetworkImage(imageUrl: BotApi.I.helperPhotoUrl(photo), httpHeaders: BotApi.I.headers, fit: BoxFit.cover, errorWidget: (_, __, ___) => const Icon(Icons.person_rounded, color: VC.onCard, size: 25))
                : Icon(person ? Icons.person_rounded : Icons.smart_toy_rounded, color: VC.onCard, size: 25),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VC.onCard, fontSize: 18, fontWeight: FontWeight.w800))),
                const SizedBox(width: 5),
                const ZenTick(size: 18), // the helper and the team are both official
              ]),
              const SizedBox(height: 1),
              Row(children: [
                Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF2E9E5B), shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Flexible(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VC.onCardSub, fontSize: 13))),
                if ('${_t?['no'] ?? ''}'.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: '${_t!['no']}'));
                      _toast(context, tr('copied'));
                    },
                    child: Text('  ·  ID ${_t!['no']}', style: const TextStyle(color: VC.onCard, fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
              ]),
            ]),
          ),
        ]),
      );

  /// The place in the line. It goes down by itself while the page is open.
  Widget _place(int n, bool here) => Container(
        margin: const EdgeInsets.fromLTRB(14, 12, 14, 2),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: VC.line)),
        child: Row(children: [
          SizedBox(
            width: 50,
            height: 50,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(child: CircularProgressIndicator(value: 1 / (n < 1 ? 1 : n), strokeWidth: 4, color: VC.green, backgroundColor: VC.green.withAlpha(45), strokeCap: StrokeCap.round)),
              AnimatedSwitcher(duration: const Duration(milliseconds: 300), child: Text('$n', key: ValueKey(n), textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n <= 1 && here ? tx('You are next') : tx('Your number is {n}', {'n': '$n'}), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(tx('You get a notification when it is your turn'), style: TextStyle(fontSize: 12.5, color: VC.sub)),
            ]),
          ),
        ]),
      );

  Widget _start() => ListView(padding: const EdgeInsets.fromLTRB(18, 34, 18, 18), children: [
        Center(
          child: Container(
            width: 92,
            height: 92,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: Look.card, begin: Alignment.topLeft, end: Alignment.bottomRight)),
            child: const Icon(Icons.smart_toy_rounded, size: 48, color: VC.onCard),
          ),
        ),
        const SizedBox(height: 16),
        Text(tx('How can I help?'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 24),
        if (widget.helpMode) ...[
          Row(children: [
            _topic(Icons.smart_toy_rounded, tx('My bot'), 'I need help with my bot'),
            const SizedBox(width: 12),
            _topic(Icons.payments_rounded, tx('Payments'), 'I need help with a payment'),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            _topic(Icons.link_rounded, tx('Linking'), 'I need help with linking my number'),
            const SizedBox(width: 12),
            _topic(Icons.person_rounded, tx('My account'), 'I need help with my account'),
          ]),
        ],
      ]);

  Widget _topic(IconData i, String label, String text) => Expanded(
        child: Material(
          color: VC.card,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _sendMsg(tx(text)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AppIcon(i, VC.icon, size: 42),
                const SizedBox(height: 12),
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      );

  Widget _box() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_photo != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 0, 8),
                child: Row(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(_photo!, width: 64, height: 64, fit: BoxFit.cover)),
                  IconButton(onPressed: () => setState(() => _photo = null), icon: Icon(Icons.close_rounded, color: VC.sub)),
                ]),
              ),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(26)),
                  padding: const EdgeInsets.only(left: 18),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        onChanged: _typing,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(hintText: tr('typeMessage'), hintMaxLines: 1, border: InputBorder.none),
                      ),
                    ),
                    IconButton(tooltip: tx('Add a photo'), onPressed: _pick, icon: Icon(Icons.photo_camera_outlined, color: VC.sub)),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: tr('send'),
                style: IconButton.styleFrom(backgroundColor: VC.green, fixedSize: const Size(50, 50)),
                onPressed: () => _sendMsg(),
                icon: Icon(Icons.send_rounded, color: VC.on),
              ),
            ]),
          ]),
        ),
      );

  static DateTime _when(Map m) => DateTime.fromMillisecondsSinceEpoch(((m['at'] as num?) ?? 0).toInt());
  static int _day(Map m) {
    final d = _when(m);
    return d.year * 400 + d.month * 32 + d.day;
  }

  String _dayText(Map m) {
    final d = _when(m), n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day ? tx('Today') : '${d.day}/${d.month}/${d.year}';
  }

  Widget _pill(String t) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 7),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
          child: Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: VC.sub)),
        ),
      );

  Widget _face(bool ai) => Stack(clipBehavior: Clip.none, children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: ai ? VC.soft : VC.greenSoft,
          child: Icon(ai ? Icons.smart_toy_rounded : Icons.person_rounded, size: 18, color: VC.icon),
        ),
        const Positioned(right: -4, bottom: -3, child: ZenTick(size: 14)),
      ]);

  Widget _img(String name, double? width) => CachedNetworkImage(
        imageUrl: BotApi.I.supportImgUrl(_id!, name),
        cacheKey: 'support-$name',
        httpHeaders: BotApi.I.headers,
        width: width,
        fit: BoxFit.contain,
        placeholder: (_, __) => SizedBox(width: width, height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))),
        errorWidget: (_, __, ___) => SizedBox(width: width, height: 80, child: Icon(Icons.broken_image_outlined, color: VC.sub)),
      );

  /// A video of "How to use" that a helper sent.
  bool _opening = false;
  Future<void> _watch(Map v) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final all = await BotApi.I.howTo(), one = all.where((x) => '${x['id']}' == '${v['id']}').firstOrNull;
      if (!mounted) return;
      if (one == null) {
        _toast(context, tx('This video is not here any more.'));
      } else {
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HowToVideo(video: one)));
      }
    } catch (_) {
      if (mounted) _toast(context, tx('Something went wrong. Try again.'));
    }
    if (mounted) setState(() => _opening = false);
  }

  Widget _videoCard(Map v) => GestureDetector(
        onTap: () => _watch(v),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 230,
              height: 130,
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: VC.soft),
                CachedNetworkImage(imageUrl: '${v['cover']}', fit: BoxFit.cover, errorWidget: (_, __, ___) => const SizedBox()),
                Center(
                  child: Container(
                    width: 50,
                    height: 50,
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: _opening ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
                  ),
                ),
              ]),
            ),
          ),
          Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: SizedBox(width: 230, child: Text('${v['title']}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: VC.text)))),
        ]),
      );

  void _open(String name) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: Center(child: InteractiveViewer(maxScale: 5, child: _img(name, null))),
        ),
      ));

  Widget _bubble(Map m) {
    final me = m['from'] == 'user', at = _when(m), key = at.millisecondsSinceEpoch;
    final text = (m['text'] ?? '').toString(), style = TextStyle(fontSize: 15.5, height: 1.42, fontWeight: me ? FontWeight.w500 : FontWeight.w400, color: me ? VC.on : VC.text);
    String two(int x) => x.toString().padLeft(2, '0');
    final box = Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      constraints: BoxConstraints(maxWidth: math.min(420, MediaQuery.sizeOf(context).width * 0.76)),
      decoration: BoxDecoration(
        color: me ? null : VC.theirs,
        gradient: me ? VC.fillG : null,
        borderRadius: BorderRadius.only(topLeft: const Radius.circular(20), topRight: const Radius.circular(20), bottomLeft: Radius.circular(me ? 20 : 6), bottomRight: Radius.circular(me ? 6 : 20)),
      ),
      child: Column(crossAxisAlignment: me ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        if (!me && m['agent'] is Map)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text('${(m['agent'] as Map)['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: VC.green))),
            const SizedBox(width: 4),
            const ZenTick(size: 13),
          ]),
        if (m['mem'] is Uint8List) Padding(padding: const EdgeInsets.only(top: 2, bottom: 4), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(m['mem'] as Uint8List, width: 200, gaplessPlayback: true))),
        if ((m['img'] ?? '').toString().isNotEmpty && _id != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: GestureDetector(
              onTap: () => _open(m['img'].toString()),
              child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _img(m['img'].toString(), 200)),
            ),
          ),
        if ('${m['snd'] ?? ''}'.isNotEmpty && _id != null)
          _HelpVoice(key: ValueKey('v$key'), url: BotApi.I.supportVoiceUrl(_id!, '${m['snd']}'), secs: ((m['secs'] as num?) ?? 0).toInt())
        else if (m['vid'] is Map)
          _videoCard(m['vid'] as Map)
        else if (text.isNotEmpty)
          // an answer that comes in while the page is open is written out letter by letter
          if (!me && _old != null && !_old!.contains(key) && !_shown.contains(key))
            _WriteOut(text, key: ValueKey(key), onDone: () => setState(() => _shown.add(key)))
          else
            _Steps(text, style, steps: !me),
        const SizedBox(height: 2),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('${two(at.hour)}:${two(at.minute)}', style: TextStyle(fontSize: 11.5, color: me ? VC.on.withAlpha(200) : VC.sub)),
          if (me) ...[SizedBox(width: 4), Icon(m['bad'] == true ? Icons.error_rounded : m['out'] != null ? Icons.schedule_rounded : Icons.done_rounded, size: 13, color: m['bad'] == true ? Color(0xFFD8453C) : VC.on.withAlpha(180))],
        ]),
      ]),
    );
    return Row(mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (!me) ...[Padding(padding: const EdgeInsets.only(bottom: 4), child: _face(m['ai'] == true)), const SizedBox(width: 8)],
      Flexible(
        child: m['bad'] != true
            ? box
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  setState(() {
                    for (final x in _out) {
                      x.remove('bad');
                    }
                  });
                  _push();
                },
                child: AbsorbPointer(child: box),
              ),
      ),
    ]);
  }
}

/// A voice message of a helper: a tap plays it, another one stops it.
class _HelpVoice extends StatefulWidget {
  final String url;
  final int secs;
  const _HelpVoice({super.key, required this.url, required this.secs});
  @override
  State<_HelpVoice> createState() => _HelpVoiceState();
}

class _HelpVoiceState extends State<_HelpVoice> {
  static _HelpVoiceState? _now; // one at a time
  VideoPlayerController? _vc;
  File? _file;
  bool _loading = false, _gone = false;

  @override
  void dispose() {
    _gone = true;
    if (_now == this) _now = null;
    _vc?.dispose();
    _file?.delete().catchError((_) => File(''));
    super.dispose();
  }

  Future<void> _tap() async {
    if (_loading) return;
    var vc = _vc;
    if (vc != null && vc.value.isPlaying) {
      await vc.pause();
      return;
    }
    if (_now != this) await _now?._vc?.pause();
    _now = this;
    try {
      if (vc == null) {
        setState(() => _loading = true);
        final r = await http.get(Uri.parse(widget.url), headers: BotApi.I.headers).timeout(const Duration(seconds: 60));
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('${r.statusCode}');
        final f = _file = File('${await Downloads.getTempDir()}/help-${DateTime.now().microsecondsSinceEpoch}.${(r.headers['content-type'] ?? '').contains('ogg') ? 'ogg' : 'm4a'}');
        await f.writeAsBytes(r.bodyBytes);
        vc = VideoPlayerController.file(f);
        await vc.initialize();
        if (_gone) {
          await vc.dispose();
          await f.delete();
          return;
        }
        vc.addListener(() {
          if (mounted) setState(() {});
        });
        _vc = vc;
      }
      if (vc.value.position >= vc.value.duration) await vc.seekTo(Duration.zero);
      await Native.speaker();
      if (_now == this) await vc.play();
    } catch (_) {
      if (mounted) _toast(context, tx('Something went wrong. Try again.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final v = _vc?.value, all = v != null && v.duration > Duration.zero ? v.duration : Duration(seconds: widget.secs), at = v?.position ?? Duration.zero, on = v?.isPlaying ?? false;
    final left = on || at > Duration.zero && at < all ? at.inSeconds : all.inSeconds;
    return SizedBox(
      width: 220,
      child: Row(children: [
        IconButton.filled(
          tooltip: tx(on ? 'Pause' : 'Play'),
          style: IconButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on),
          onPressed: _tap,
          icon: _loading ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.on)) : Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 10),
        Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: all.inMilliseconds == 0 ? 0 : (at.inMilliseconds / all.inMilliseconds).clamp(0.0, 1.0), minHeight: 5, color: VC.green, backgroundColor: VC.line))),
        const SizedBox(width: 10),
        Text('${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}', style: TextStyle(fontSize: 12, color: VC.sub)),
      ]),
    );
  }
}

/// An answer: lines that start with "1. ", "2. " … get their number in a circle, the rest is plain text.
class _Steps extends StatelessWidget {
  final String text;
  final TextStyle style;
  final bool steps;
  const _Steps(this.text, this.style, {this.steps = true});
  static final _no = RegExp(r'^\s*(\d{1,2})[.)]\s+(.+)$');

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    if (!steps || lines.where(_no.hasMatch).length < 2) return SelectableText(text, style: style);
    final out = <Widget>[], plain = <String>[];
    void flush() {
      final t = plain.join('\n').trim();
      if (t.isNotEmpty) out.add(Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: SelectableText(t, style: style)));
      plain.clear();
    }

    for (final l in lines) {
      final m = _no.firstMatch(l);
      if (m == null) {
        plain.add(l);
        continue;
      }
      flush();
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: VC.green.withAlpha(50), shape: BoxShape.circle),
            child: Text(m[1]!, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: VC.green)),
          ),
          const SizedBox(width: 10),
          Expanded(child: SelectableText(m[2]!, style: style)),
        ]),
      ));
    }
    flush();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: out);
  }
}

/// Three moving dots, like WhatsApp shows while the other side is typing.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble();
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
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16), bottomRight: Radius.circular(16), bottomLeft: Radius.circular(6)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 5),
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
          style: TextStyle(fontSize: 14.5, height: 1.4, color: VC.text),
        );
      },
    );
  }
}
