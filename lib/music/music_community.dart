part of 'music_page.dart';

/// The channels of the Community: the same names and order as on the server (community.js).
const _chans = {
  'news': ('News', Icons.campaign_rounded),
  'general': ('General', Icons.chat_bubble_rounded),
  'music': ('Music', Icons.music_note_rounded),
  'help': ('Help', Icons.help_rounded),
  'ideas': ('Ideas', Icons.lightbulb_rounded),
  'bugs': ('Bugs', Icons.bug_report_rounded),
};
const _likes = ['❤️', '😂', '🔥', '👍', '😮', '😢'];

String _ago(num at) {
  final d = DateTime.now().millisecondsSinceEpoch - at, m = d ~/ 60000;
  if (m < 1) return tx('now');
  if (m < 60) return '$m min';
  if (m < 1440) return '${m ~/ 60} h';
  return '${m ~/ 1440} d';
}

String _clock(num at) {
  final d = DateTime.fromMillisecondsSinceEpoch(at.toInt());
  return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${'${d.minute}'.padLeft(2, '0')} ${d.hour < 12 ? 'am' : 'pm'}';
}

/// "Team" or "Helper" behind a name.
class _Role extends StatelessWidget {
  final String role;
  const _Role(this.role);
  @override
  Widget build(BuildContext context) => role.isEmpty
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(left: 7),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: role == 'team' ? VC.green : const Color(0xFFD8F3E4), borderRadius: BorderRadius.circular(9)),
          child: Text(tx(role == 'team' ? 'Team' : 'Helper'), style: TextStyle(fontSize: 11.5, height: 1.2, fontWeight: FontWeight.w700, color: role == 'team' ? _white : const Color(0xFF0F5A3C))),
        );
}

/// The switch on top of the tab.
class _Sides extends StatelessWidget {
  final int at, friendsNew;
  final ValueChanged<int> onTap;
  const _Sides(this.at, this.friendsNew, this.onTap);
  @override
  Widget build(BuildContext context) => _calm(
        context,
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Glass(
            radius: 27,
            padding: const EdgeInsets.all(4),
            child: Row(children: [
              for (final (i, t) in [tx('Community'), tx('Friends')].indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == at,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOut,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: i == at ? VC.green : VC.green.withAlpha(0), borderRadius: BorderRadius.circular(23)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: i == at ? VC.on : VC.text))),
                          if (i == 1 && friendsNew > 0) Padding(padding: const EdgeInsets.only(left: 7), child: _Count(friendsNew, size: 20)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

/// The card on top: who is here, and Join.
class _ComCard extends StatelessWidget {
  final Map com;
  final bool busy;
  final VoidCallback join, members;
  const _ComCard(this.com, {required this.busy, required this.join, required this.members});
  @override
  Widget build(BuildContext context) {
    final faces = ((com['faces'] as List?) ?? const []).cast<Map>(), member = com['member'] == true;
    return Glass(
      radius: 30,
      onTap: members,
      padding: const EdgeInsets.fromLTRB(17, 17, 15, 15),
      child: Column(children: [
        Row(children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF9FC0), Color(0xFFFFCF8F), Color(0xFFB9A5FF), Color(0xFF8FD0FF)])),
            child: const Text('Z', style: TextStyle(fontSize: 34, height: 1.1, fontWeight: FontWeight.w800, color: Color(0xFF111114))),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Zonara', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, height: 1.2, letterSpacing: -.3, fontWeight: FontWeight.w800, color: VC.text)),
              const SizedBox(height: 2),
              Row(children: [Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF1FAE54), shape: BoxShape.circle)), const SizedBox(width: 6), Flexible(child: Text(tx('{n} online', {'n': '${com['online'] ?? 0}'}), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, color: VC.sub)))]),
            ]),
          ),
          const SizedBox(width: 8),
          Material(
            color: member ? VC.text.withAlpha(VC.dark ? 34 : 16) : VC.text,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: busy ? null : join,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), child: Text(member ? tx('Joined') : tx('Join'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: member ? VC.text : VC.bg))),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          if (faces.isNotEmpty) SizedBox(width: 34 + 25.0 * (faces.length - 1), height: 34, child: Stack(children: [for (final (i, f) in faces.indexed) Positioned(left: i * 25.0, child: Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(color: VC.dialog, shape: BoxShape.circle), child: Face(f, size: 30, dot: false)))])),
          if (faces.isNotEmpty) const SizedBox(width: 10),
          Expanded(child: Text(tx('{n} members', {'n': '${com['members'] ?? 0}'}), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, color: VC.sub))),
          Icon(Icons.chevron_right_rounded, color: VC.sub),
        ]),
      ]),
    );
  }
}

/// The list of channels.
class _ChanList extends StatelessWidget {
  final List<Map> l;
  final void Function(String id) open;
  const _ChanList(this.l, this.open);

  /// A channel with a draft stands on top, the newest first.
  List<Map> get _order {
    int at(Map c) => Drafts.at('com', '${c['id']}');
    return [...l.where((c) => at(c) > 0).toList()..sort((a, b) => at(b).compareTo(at(a))), ...l.where((c) => at(c) == 0)];
  }

  @override
  Widget build(BuildContext context) => Glass(
        radius: 30,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          for (final c in _order)
            if (_chans[c['id']] case final (String, IconData) x)
              InkWell(
                onTap: () => open('${c['id']}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                  child: Row(children: [
                    AppIcon(x.$2, VC.icon, size: 48),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tx(x.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17.5, height: 1.2, letterSpacing: -.2, fontWeight: FontWeight.w700, color: VC.text)),
                        if (Drafts.of('com', '${c['id']}').isNotEmpty)
                          Text.rich(TextSpan(children: [TextSpan(text: '${tx('Draft:')} ', style: TextStyle(color: VC.green, fontWeight: FontWeight.w700)), TextSpan(text: Drafts.of('com', '${c['id']}').replaceAll('\n', ' '))]), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.3, color: VC.sub))
                        else if (c['last'] is Map)
                          Text('${(c['last'] as Map)['me'] == true ? tx('You') : (c['last'] as Map)['name']}: ${(c['last'] as Map)['text']}'.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.3, color: VC.sub)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      if (c['last'] is Map) Text(_ago((c['last'] as Map)['at'] as num), style: TextStyle(fontSize: 12.5, color: VC.sub)),
                      if (((c['new'] as num?) ?? 0) > 0) Padding(padding: const EdgeInsets.only(top: 4), child: _Count((c['new'] as num).toInt(), size: 21)),
                    ]),
                  ]),
                ),
              ),
        ]),
      );
}

/// After somebody was blocked the channels come from the server again.
void dropCommunity() => PageKeep.drop([for (final c in _chans.keys) 'com $c']);

/// One channel. Everybody can read; who joined can write (News: only the team).
class ChannelPage extends StatefulWidget {
  final String ch;
  final Song? song; // sent at once
  const ChannelPage(this.ch, {super.key, this.song});
  @override
  State<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends State<ChannelPage> with WidgetsBindingObserver {
  final _msgs = <Map<String, dynamic>>[];
  final _people = <String, Map>{};
  final _text = TextEditingController(), _sc = ScrollController(), _rec = AudioRecorder(), _hot = GlobalKey();
  Map<String, dynamic>? _re;
  Map _st = const {};
  String _err = '', _hotId = '';
  int _run = 0, _secs = 0, _outN = 0;
  bool _gone = false, _more = false, _older = false, _loaded = false, _recording = false, _busy = false, _songSent = false;
  Timer? _recT, _quiet, _keepT, _draftT;
  int _after = 0; // up to here the messages are on this phone
  bool _wrote = false;
  DateTime _told = DateTime(2000);
  String get _role => '${_st['role'] ?? ''}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sc.addListener(() {
      if (_sc.hasClients && _sc.position.pixels > _sc.position.maxScrollExtent - 300) _old();
    });
    _text.text = Drafts.of('com', widget.ch);
    Drafts.load().then((_) {
      if (mounted && !_wrote && _text.text.isEmpty) setState(() => _text.text = Drafts.of('com', widget.ch));
    });
    _text.addListener(() {
      if (_text.text == Drafts.of('com', widget.ch)) return;
      _wrote = true;
      _draftT?.cancel();
      _draftT = Timer(const Duration(milliseconds: 500), _keepDraft);
    });
    _open1();
  }

  void _keepDraft() {
    _draftT?.cancel();
    if (_wrote) Drafts.set('com', widget.ch, _text.text);
  }

  /// The messages of the last time are on the screen at once. Then only what is new since then is asked for.
  Future<void> _open1() async {
    final k = await PageKeep.get('com ${widget.ch}');
    if (!mounted) return;
    try {
      // after some days everything is asked for again, so that nothing old stays here for ever
      if (k != null && DateTime.now().millisecondsSinceEpoch - (k['full'] as num) < 3 * 86400000) {
        setState(() {
          _take(k);
          _st = {...(k['st'] as Map), 'typing': const []};
          _more = k['more'] == true;
          _full = (k['full'] as num).toInt();
          _after = (k['after'] as num).toInt();
          _loaded = true;
        });
      }
    } catch (_) {
      _msgs.clear();
      _after = 0;
    }
    _listen();
  }

  int _full = 0; // when everything was asked for
  void _keepSoon() {
    _keepT?.cancel();
    _keepT = Timer(const Duration(seconds: 1), _keep);
  }

  void _keep() {
    _keepT?.cancel();
    if (_after <= 0 || !_loaded) return;
    final l = [for (final m in _msgs) if (m['out'] != true) m], cut = l.length > 150;
    final few = cut ? l.sublist(l.length - 150) : l, who = {for (final m in few) '${m['from']}'};
    PageKeep.put('com ${widget.ch}', {
      'msgs': few,
      'people': {for (final e in _people.entries) if (who.contains(e.key)) e.key: e.value},
      'st': {for (final e in _st.entries) if (!const ['msgs', 'people', 'typing', 'sig', 'more'].contains(e.key)) e.key: e.value},
      'more': cut || _more,
      'after': _after,
      'full': _full,
    }, acc: _acc);
  }

  final _acc = AccountApi.I.email;

  @override
  void dispose() {
    _keepDraft();
    if (_keepT?.isActive ?? false) _keep();
    _gone = true;
    _run++;
    WidgetsBinding.instance.removeObserver(this);
    _recT?.cancel();
    _quiet?.cancel();
    _rec.dispose();
    _text.dispose();
    _sc.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _listen();
    } else if (s == AppLifecycleState.paused) {
      _run++;
      if (_recording) _stopRec(send: false);
    }
  }

  void _take(Map d) {
    for (final e in ((d['people'] as Map?) ?? const {}).entries) {
      _people['${e.key}'] = e.value as Map;
    }
    for (final m in ((d['msgs'] as List?) ?? const [])) {
      final x = (m as Map).cast<String, dynamic>(), i = _msgs.indexWhere((o) => o['id'] == x['id']);
      i < 0 ? _msgs.add(x) : _msgs[i] = x;
    }
    _msgs.sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
  }

  /// [all] = everything again, not only what is new.
  Future<void> _listen({bool all = false}) async {
    final run = ++_run;
    if (all) _after = 0;
    var after = _after, fails = 0, sig = '';
    while (!_gone && run == _run) {
      try {
        final d = await Social.music('community/chat', {'ch': widget.ch, if (after > 0) ...{'after': '$after', 'wait': '20', 'sig': sig}});
        if (_gone || run != _run) return;
        fails = 0;
        // away for very long: there are more new ones than the server gives at once
        if (after > 1 && ((d['msgs'] as List?) ?? const []).length >= 200) {
          after = 0;
          continue;
        }
        if (after == 0) {
          _full = DateTime.now().millisecondsSinceEpoch;
          _msgs.removeWhere((m) => m['out'] != true);
          _more = d['more'] == true;
        }
        setState(() {
          _take(d);
          _st = d;
          sig = '${d['sig'] ?? ''}';
          _loaded = true;
          _err = '';
        });
        for (final m in ((d['msgs'] as List?) ?? const [])) {
          after = math.max(after, ((m as Map)['seq'] as num).toInt());
        }
        if (after == 0) after = 1;
        _after = after;
        _keepSoon();
        if (widget.song != null && !_songSent && d['write'] == true) {
          _songSent = true;
          unawaited(_send({'song': widget.song!.toJson()}, {'k': 'song', 'song': widget.song!.toJson()}));
        }
      } on BotError catch (e) {
        if (_gone || run != _run) return;
        if (!const ['net', 'server', 'too_many'].contains(e.code)) return setState(() => _err = Social.why(e));
        if (!_loaded) setState(() => _err = Social.why(e));
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 6)));
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 6)));
      }
    }
  }

  Future<void> _old() async {
    if (_older || !_more || _msgs.isEmpty) return;
    _older = true;
    try {
      final d = await Social.music('community/chat', {'ch': widget.ch, 'before': '${_msgs.first['at']}'});
      _more = d['more'] == true;
      if (mounted) setState(() => _take(d));
    } catch (_) {}
    _older = false;
  }

  void _typing(String k) {
    if (k != 'stop' && DateTime.now().difference(_told).inMilliseconds < 3000) return;
    _told = k == 'stop' ? DateTime(2000) : DateTime.now();
    Social.musicPost('community/typing', {'ch': widget.ch, 'kind': k}).then((_) {}, onError: (_) {});
  }

  Future<void> _queue = Future.value();

  /// It stands in the channel at once and goes on its way behind it, one after the other.
  Future<bool> _send(Map<String, Object?> body, Map<String, Object?> look) {
    final re = _re, m = <String, dynamic>{
      ...look, 'id': 'out-${_outN++}', 'me': true, 'out': true, 'from': '${Social.I.me?['id']}',
      'at': math.max(DateTime.now().millisecondsSinceEpoch, _msgs.isEmpty ? 0 : (_msgs.last['at'] as num).toInt() + 1),
      if (re != null) 're': {'id': re['id'], 'name': _nameFor(re), 'text': _line(re)},
    };
    setState(() {
      _re = null;
      _msgs.add(m);
    });
    if (_sc.hasClients) unawaited(_sc.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      if (_gone) return done.complete(false);
      try {
        final d = await Social.musicPost('community/send', {'ch': widget.ch, ...body, if (re != null) 're': re['id']});
        _msgs.remove(m);
        if (mounted) setState(() => _take({'msgs': [d['msg']]}));
        done.complete(true);
      } catch (e) {
        _msgs.remove(m);
        if (mounted) {
          setState(() {});
          _say(context, Social.why(e));
          if (look['k'] == 'text' && _text.text.trim().isEmpty) _text.text = '${look['text']}'; // the words are not lost
        }
        done.complete(false);
      }
    });
    return done.future;
  }

  Future<void> _sendText() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _quiet?.cancel();
    setState(_text.clear);
    await _send({'text': t}, {'k': 'text', 'text': t});
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
    if (x == null || !mounted) return;
    final e = await PhotoEditor.open(context, await x.readAsBytes(), caption: _text.text.trim(), allowOnce: false);
    if (e == null || !mounted) return;
    if (e.bytes.length > 3300000) return _say(context, tr('mediaTooBig'));
    setState(_text.clear);
    await _send({'image': base64Encode(e.bytes), 'text': e.caption.trim()}, {'k': 'photo', 'mem': e.bytes, 'text': e.caption.trim()});
  }

  Future<void> _song() async {
    final s = await Navigator.of(context).push<Song>(smoothRoute(const PickSong()));
    if (s != null && mounted) await _send({'song': s.toJson()}, {'k': 'song', 'song': s.toJson()});
  }

  Future<void> _startRec() async {
    if (_recording) return;
    if (!await _rec.hasPermission()) {
      if (mounted) _say(context, tr('micDenied'));
      return;
    }
    if (Music.I.playing) await Music.I.toggle();
    await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 48000, sampleRate: 44100, numChannels: 1), path: '${await Downloads.getTempDir()}/zc-${DateTime.now().millisecondsSinceEpoch}.m4a');
    if (!mounted) return;
    setState(() => (_recording = true, _secs = 0));
    _recT = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _secs++);
      _typing('recording');
      if (_secs >= 120) _stopRec();
    });
  }

  Future<void> _stopRec({bool send = true}) async {
    if (!_recording) return;
    _recT?.cancel();
    final secs = _secs;
    if (mounted) setState(() => _recording = false);
    _typing('stop');
    try {
      final p = await _rec.stop();
      if (p == null) return;
      final f = File(p), b = await f.readAsBytes();
      await f.delete();
      if (send && secs > 0 && mounted) await _send({'audio': base64Encode(b), 'secs': secs}, {'k': 'voice', 'secs': secs, 'mem': b});
    } catch (_) {}
  }

  Future<void> _join() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Social.musicPost('community/join', {});
      _listen(all: true);
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _like(Map m, String e) async {
    HapticFeedback.selectionClick();
    if (m['out'] == true) return;
    if (_st['member'] != true) return _join();
    try {
      final d = await Social.musicPost('community/like', {'ch': widget.ch, 'mid': m['id'], 'e': e});
      if (mounted) setState(() => _take({'msgs': [d['msg']]}));
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
  }

  Future<void> _do(String act, Map<String, dynamic> body, [String ok = '']) async {
    try {
      final d = await Social.musicPost('community/$act', {'ch': widget.ch, ...body});
      if (!mounted) return;
      if (d['msg'] is Map) setState(() => _take({'msgs': [d['msg']]}));
      if (ok.isNotEmpty) _say(context, ok);
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
  }

  String _nameFor(Map m) => m['me'] == true ? '${Social.I.me?['name'] ?? ''}' : '${_people['${m['from']}']?['name'] ?? ''}';
  static String _line(Map m) => switch (m['k']) { 'song' => '🎵 ${(m['song'] as Map?)?['title'] ?? ''}', 'photo' => '📷 ${m['text'] ?? ''}', 'voice' => '🎤 0:${'${m['secs'] ?? 0}'.padLeft(2, '0')}', _ => '${m['text'] ?? ''}' };

  Future<void> _hold(Map<String, dynamic> m) async {
    if (m['k'] == 'gone' || m['k'] == 'hidden' || m['out'] == true) return;
    HapticFeedback.selectionClick();
    final me = m['me'] == true, words = '${m['text'] ?? ''}', by = _people['${m['from']}'] ?? const {}, his = '${by['role'] ?? ''}', name = _nameFor(m);
    final mine = {for (final l in ((m['likes'] as List?) ?? const []).cast<Map>()) if (l['me'] == true) '${l['e']}'};
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (s) {
        Widget row(IconData i, String t, VoidCallback f, [Color? c]) => ListTile(leading: Icon(i, color: c ?? VC.green), title: Text(t, style: TextStyle(color: c ?? VC.text)), onTap: () {
              Navigator.pop(s);
              f();
            });
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  for (final e in _likes)
                    InkResponse(
                      radius: 26,
                      onTap: () {
                        Navigator.pop(s);
                        _like(m, e);
                      },
                      child: Container(width: 48, height: 48, alignment: Alignment.center, decoration: BoxDecoration(color: mine.contains(e) ? VC.greenSoft : VC.soft, shape: BoxShape.circle), child: Text(e, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 24, height: 1.2))),
                    ),
                ]),
              ),
              if (_st['write'] == true) row(Icons.reply_rounded, tx('Reply'), () => setState(() => _re = m)),
              if (words.isNotEmpty) row(Icons.copy_rounded, tx('Copy'), () => Clipboard.setData(ClipboardData(text: words))),
              if (_role == 'team') row(Icons.push_pin_rounded, (_st['pin'] as Map?)?['id'] == m['id'] ? tx('Unpin') : tx('Pin'), () => _do('pin', {'mid': m['id'], 'on': (_st['pin'] as Map?)?['id'] != m['id']})),
              if (_role.isNotEmpty && !me && his.isEmpty) row(Icons.volume_off_rounded, tx('Quiet for 24 hours'), () => _do('quiet', {'mid': m['id'], 'hours': 24}, tx('Done'))),
              if (me || _role == 'team' || (_role == 'helper' && his != 'team')) row(Icons.delete_outline_rounded, tx('Delete for everyone'), () => _do('delete', {'mid': m['id']}), VC.red),
              if (!me && m['from'] != 'team') row(Icons.flag_outlined, tx('Report'), () async {
                if (await reportPerson(context, '${m['from']}', name, mid: '${m['id']}')) _listen(all: true);
              }, VC.red),
            ]),
          ),
        );
      },
    );
  }

  int _low = 0;

  /// To a message further up (the pinned one, or the one that was answered).
  Future<void> _goTo(String id) async {
    for (var k = 0; k < 12 && !_msgs.any((m) => m['id'] == id) && _more; k++) {
      await _old();
    }
    if (!mounted) return;
    final at = _msgs.indexWhere((m) => m['id'] == id), to = _msgs.length - 1 - at;
    if (at < 0) return _say(context, tx('This message is not here any more.'));
    setState(() => _hotId = id);
    for (var i = 0; i < 300; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final c = _hot.currentContext;
      if (c != null && c.mounted) {
        await Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 220));
        break;
      }
      if (!_sc.hasClients) break;
      final p = _sc.position, up = _low < to;
      if (up ? p.pixels >= p.maxScrollExtent : p.pixels <= 0) break;
      _sc.jumpTo((p.pixels + (up ? 1 : -1) * p.viewportDimension * .9).clamp(0.0, p.maxScrollExtent));
      WidgetsBinding.instance.scheduleFrame();
    }
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _hotId = '');
  }

  @override
  Widget build(BuildContext context) {
    final x = _chans[widget.ch]!, typing = ((_st['typing'] as List?) ?? const []).cast<Map>(), pin = _st['pin'] as Map?;
    return Scaffold(
      backgroundColor: VC.bg,
      body: Stack(children: [
        const _Behind(),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(children: [
                GlassRound(Icons.arrow_back_ios_new_rounded, tx('Back'), () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                AppIcon(x.$2, VC.icon, size: 44),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tx(x.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 21, height: 1.15, letterSpacing: -.4, fontWeight: FontWeight.w800, color: VC.text)),
                    if (_loaded)
                      Text(typing.isEmpty ? tx('{n} online', {'n': '${_st['online'] ?? 0}'}) : typing.length == 1 ? '${typing.first['name']} ${typing.first['kind'] == 'recording' ? tx('recording…') : tx('typing…')}' : tx('{n} are typing…', {'n': '${typing.length}'}),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: typing.isEmpty ? VC.sub : VC.green, fontWeight: typing.isEmpty ? null : FontWeight.w600)),
                  ]),
                ),
                GlassRound(Icons.group_rounded, tx('Members'), () => _open(context, const MembersPage())),
              ]),
            ),
            if (pin != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Glass(radius: 19, onTap: () => _goTo('${pin['id']}'), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), child: Row(children: [Icon(Icons.push_pin_rounded, size: 18, color: VC.green), const SizedBox(width: 9), Expanded(child: Text('${pin['text']}'.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: VC.text)))])),
              ),
            Expanded(
              child: _err.isNotEmpty && !_loaded
                  ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.text, fontSize: 16)), const SizedBox(height: 14), FilledButton(onPressed: _listen, child: Text(tx('Try again')))])))
                  : !_loaded
                      ? Center(child: CircularProgressIndicator(color: VC.green))
                      : _msgs.isEmpty
                          ? Center(child: AppIcon(x.$2, VC.icon, size: 92))
                          : ListView.builder(
                              controller: _sc,
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                              itemCount: _msgs.length,
                              itemBuilder: (_, i) {
                                _low = i;
                                final n = _msgs.length - 1 - i, m = _msgs[n], hot = _hotId == '${m['id']}';
                                bool same(int k) => k >= 0 && k < _msgs.length && _msgs[k]['from'] == m['from'] && ((_msgs[k]['at'] as num) - (m['at'] as num)).abs() < 600000;
                                return AnimatedContainer(
                                  key: hot ? _hot : ValueKey(m['id']),
                                  duration: const Duration(milliseconds: 250),
                                  color: hot ? VC.green.withAlpha(46) : VC.green.withAlpha(0),
                                  child: _ComBubble(m, widget.ch, _people['${m['from']}'] ?? const {}, first: !same(n - 1), last: !same(n + 1), hold: () => _hold(m), like: (e) => _like(m, e), goTo: _goTo),
                                );
                              },
                            ),
            ),
            if (_loaded) _bottom(context),
          ]),
        ),
      ]),
    );
  }

  Widget _bottom(BuildContext context) {
    if (_st['member'] != true) return Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 14), child: BigButton(tx('Join'), _join, busy: _busy));
    if (_st['write'] != true) return const SizedBox(height: 10);
    final empty = _text.text.trim().isEmpty;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (_re != null)
        Container(margin: const EdgeInsets.fromLTRB(14, 0, 14, 6), padding: const EdgeInsets.fromLTRB(14, 4, 0, 4), decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(18)), child: Row(children: [Icon(Icons.reply_rounded, size: 19, color: VC.green), const SizedBox(width: 9), Expanded(child: Text('${_nameFor(_re!)}: ${_line(_re!)}'.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 15))), _Round(Icons.close_rounded, tx('Close'), () => setState(() => _re = null), bare: true, size: 19, box: 40)])),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: _recording
            ? Glass(radius: 27, padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [_Round(Icons.delete_outline_rounded, tx('Delete'), () => _stopRec(send: false), bare: true, color: VC.red, box: 52), Expanded(child: Text('● ${_secs ~/ 60}:${'${_secs % 60}'.padLeft(2, '0')}', textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontSize: 17, fontWeight: FontWeight.w700))), _Round(Icons.send_rounded, tr('send'), _stopRec, bare: true, color: VC.green, box: 52)]))
            : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Glass(
                    radius: 27,
                    blur: true,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      _Round(Icons.add_photo_alternate_rounded, tx('Photo'), _photo, bare: true, size: 24, box: 50),
                      Expanded(
                        child: TextField(
                          controller: _text,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: 1000,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (v) {
                            setState(() {});
                            _quiet?.cancel();
                            if (v.trim().isEmpty) return _typing('stop');
                            _typing('typing');
                            _quiet = Timer(const Duration(seconds: 4), () => _typing('stop'));
                          },
                          style: TextStyle(color: VC.text, fontSize: 17),
                          decoration: InputDecoration(hintText: tx('Message'), counterText: '', border: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 15)),
                        ),
                      ),
                      _Round(Icons.library_music_rounded, tx('Send a song'), _song, bare: true, color: VC.green, size: 24, box: 50),
                    ]),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(message: empty ? tx('Voice message') : tr('send'), child: Material(color: VC.green, shape: CircleBorder(), child: InkWell(customBorder: CircleBorder(), onTap: empty ? _startRec : _sendText, child: SizedBox(width: 53, height: 53, child: Icon(empty ? Icons.mic_rounded : Icons.send_rounded, color: VC.on, size: 25))))),
              ]),
      ),
    ]);
  }
}

class _ComBubble extends StatelessWidget {
  final Map<String, dynamic> m;
  final String ch;
  final Map by;
  final bool first, last; // of some in a row from the same person
  final VoidCallback hold;
  final void Function(String e) like;
  final void Function(String id) goTo;
  const _ComBubble(this.m, this.ch, this.by, {required this.first, required this.last, required this.hold, required this.like, required this.goTo});

  static final _link = RegExp(r'(https://[^\s]+|@[a-zA-Z0-9_.]{4,20})');

  /// Names are bold; a link can be opened when the team wrote it.
  Widget _words(String t, Color ink, bool team) {
    final parts = <InlineSpan>[];
    t.splitMapJoin(_link, onMatch: (x) {
      final w = x[0]!;
      if (w.startsWith('@')) {
        parts.add(TextSpan(text: w, style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (team) {
        parts.add(WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: GestureDetector(onTap: () => launchUrl(Uri.parse(w), mode: LaunchMode.externalApplication).then((_) {}, onError: (_) {}), child: Text(w, style: TextStyle(color: VC.green, fontSize: 16.5, height: 1.35, fontWeight: FontWeight.w600)))));
      } else {
        parts.add(TextSpan(text: w));
      }
      return '';
    }, onNonMatch: (x) {
      parts.add(TextSpan(text: x));
      return '';
    });
    return Text.rich(TextSpan(children: parts), style: TextStyle(color: ink, fontSize: 16.5, height: 1.35));
  }

  @override
  Widget build(BuildContext context) {
    final me = m['me'] == true, k = '${m['k']}', role = '${by['role'] ?? ''}', ink = me ? VC.on : VC.text, words = '${m['text'] ?? ''}', id = '${m['id']}';
    final maxW = MediaQuery.sizeOf(context).width * .74, likes = ((m['likes'] as List?) ?? const []).cast<Map>();
    Widget body;
    if (k == 'gone' || k == 'hidden') {
      body = Text(k == 'gone' ? tx('Deleted') : tx('Hidden'), style: TextStyle(color: ink.withAlpha(150), fontSize: 15, fontStyle: FontStyle.italic));
    } else if (k == 'song' && m['song'] is Map) {
      final s = Song.of(m['song'] as Map), on = Music.I.now == s && Music.I.playing;
      body = GestureDetector(
        onTap: () => Music.I.now == s ? Music.I.toggle() : Music.I.play([s]),
        child: Container(
          width: math.min(250, maxW - 26),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: me ? _white.withAlpha(38) : VC.text.withAlpha(VC.dark ? 24 : 12), borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Cover(s, size: 54, radius: 13, px: 226),
            const SizedBox(width: 11),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w700, color: ink)), Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.25, color: ink.withAlpha(180)))])),
            const SizedBox(width: 6),
            Container(width: 42, height: 42, decoration: BoxDecoration(color: me ? VC.on : VC.text, shape: BoxShape.circle), child: on ? Center(child: _Bars(on: true, tall: 15, color: me ? Color(0xFF111114) : VC.bg)) : Icon(Icons.play_arrow_rounded, color: me ? Color(0xFF111114) : VC.bg, size: 26)),
          ]),
        ),
      );
    } else if (k == 'photo') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_ComPhoto(m, ch), if (words.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: _words(words, ink, role == 'team'))]);
    } else if (k == 'voice') {
      body = _ComVoice(m, ch, ink);
    } else {
      body = _words(words, ink, role == 'team');
    }
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxW),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: me ? VC.greenDark : VC.dark ? VC.dialog : const Color(0xFFF1F2F7),
        borderRadius: BorderRadius.only(topLeft: const Radius.circular(23), topRight: const Radius.circular(23), bottomLeft: Radius.circular(!me && last ? 7 : 23), bottomRight: Radius.circular(me && last ? 7 : 23)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (!me && first)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text('${by['nick'] ?? by['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: role == 'team' ? VC.green : _planInk('${by['pl'] ?? ''}') ?? _nameInk('${m['from']}')))), PlanMark('${by['pl'] ?? ''}', size: 18), _Role(role)]),
          ),
        if (m['re'] is Map)
          GestureDetector(
            onTap: () => goTo('${(m['re'] as Map)['id']}'),
            child: Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.fromLTRB(11, 6, 11, 7),
              decoration: BoxDecoration(color: me ? _white.withAlpha(34) : VC.text.withAlpha(VC.dark ? 22 : 11), borderRadius: BorderRadius.circular(13)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${(m['re'] as Map)['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ink)), Text('${(m['re'] as Map)['text']}'.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: ink.withAlpha(185)))]),
            ),
          ),
        body,
        if (last || m['out'] == true) Padding(padding: const EdgeInsets.only(top: 3), child: Row(mainAxisSize: MainAxisSize.min, children: [Text(_clock(m['at'] as num), style: TextStyle(fontSize: 11.5, color: ink.withAlpha(150))), if (m['out'] == true) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.schedule_rounded, size: 13, color: ink.withAlpha(160)))])),
      ]),
    );
    return Padding(
      padding: EdgeInsets.only(top: first ? 9 : 2, bottom: 1),
      child: Row(mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (!me)
          SizedBox(
            width: 44,
            child: last
                ? GestureDetector(
                    onTap: m['from'] == 'team' ? null : () => _open(context, PersonPage('${m['from']}')),
                    child: Padding(padding: const EdgeInsets.only(right: 8), child: m['from'] == 'team' ? const _TeamFace(36) : Face({'id': m['from'], ...by}, size: 36, dot: false)),
                  )
                : null,
          ),
        Flexible(
          child: GestureDetector(
            onLongPress: hold,
            onDoubleTap: k == 'gone' || k == 'hidden' ? null : () => like('❤️'),
            child: Column(crossAxisAlignment: me ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
              bubble,
              if (likes.isNotEmpty)
                Transform.translate(
                  offset: const Offset(0, -5),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Wrap(spacing: 5, children: [
                      for (final l in likes)
                        GestureDetector(
                          onTap: () => like('${l['e']}'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(color: l['me'] == true ? VC.greenSoft : VC.dialog, borderRadius: BorderRadius.circular(15), border: Border.all(color: l['me'] == true ? VC.green : VC.bg, width: 1.6)),
                            child: Text('${l['e']} ${l['n']}', key: ValueKey('like-$id-${l['e']}'), textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700, color: VC.text)),
                          ),
                        ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }

  static Color _nameInk(String id) {
    const light = [Color(0xFF2F5FC0), Color(0xFFB02F69), Color(0xFF0F7A55), Color(0xFFA34B12), Color(0xFF6B3FC0), Color(0xFF8A5A00)], dark = [Color(0xFF8FB4FF), Color(0xFFFF94BD), Color(0xFF79DDB2), Color(0xFFFFB48A), Color(0xFFC3A8FF), Color(0xFFF2C76A)];
    return (VC.dark ? dark : light)[id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xffff) % 6];
  }
}

class _TeamFace extends StatelessWidget {
  final double size;
  const _TeamFace(this.size);
  @override
  Widget build(BuildContext context) => Container(width: size, height: size, alignment: Alignment.center, decoration: BoxDecoration(color: VC.dark ? _white : const Color(0xFF111114), shape: BoxShape.circle), child: Text('Z', textScaler: TextScaler.noScaling, style: TextStyle(color: VC.dark ? const Color(0xFF111114) : _white, fontSize: size * .5, height: 1.1, fontWeight: FontWeight.w800)));
}

String _comFile(String ch, String mid) => Uri.parse('${Config.botServer}/api/music/community/file').replace(queryParameters: {'device': BotApi.I.device, 'ch': ch, 'mid': mid}).toString();

class _ComPhoto extends StatelessWidget {
  final Map m;
  final String ch;
  const _ComPhoto(this.m, this.ch);
  @override
  Widget build(BuildContext context) {
    final mem = m['mem'], id = '${m['id']}';
    ImageProvider pic() => mem is Uint8List ? MemoryImage(mem) : CachedNetworkImageProvider(_comFile(ch, id), cacheKey: 'com-$id', headers: BotApi.I.headers) as ImageProvider;
    Widget show(BoxFit fit) => Image(image: pic(), fit: fit, gaplessPlayback: true, errorBuilder: (_, __, ___) => SizedBox(width: 200, height: 130, child: Icon(Icons.broken_image_outlined, color: VC.sub)), loadingBuilder: (_, c, p) => p == null ? c : SizedBox(width: 220, height: 160, child: Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: VC.green))));
    return GestureDetector(
      onTap: () => _open(context, Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: _white), body: Center(child: InteractiveViewer(maxScale: 5, child: show(BoxFit.contain))))),
      child: ClipRRect(borderRadius: BorderRadius.circular(17), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 250, maxHeight: 310), child: show(BoxFit.cover))),
    );
  }
}

class _ComVoice extends StatefulWidget {
  final Map m;
  final String ch;
  final Color ink;
  const _ComVoice(this.m, this.ch, this.ink);
  @override
  State<_ComVoice> createState() => _ComVoiceState();
}

class _ComVoiceState extends State<_ComVoice> {
  VideoPlayerController? _v;
  bool _busy = false;

  @override
  void dispose() {
    _v?.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    if (_v != null) {
      final on = _v!.value.isPlaying;
      if (!on) await Native.speaker();
      on ? await _v!.pause() : await _v!.play();
      if (mounted) setState(() {});
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final f = File('${await Downloads.getTempDir()}/zcv-${widget.m['id']}.m4a'), here = await f.exists() && await f.length() > 0; // heard before
      var d = widget.m['mem'];
      if (!here && d is! Uint8List) {
        final c = HttpClient(), r = await c.getUrl(Uri.parse(_comFile(widget.ch, '${widget.m['id']}')));
        BotApi.I.headers.forEach(r.headers.set);
        final a = await r.close(), b = BytesBuilder();
        await for (final x in a) {
          b.add(x);
        }
        c.close();
        if (a.statusCode != 200) throw Exception('file');
        d = b.takeBytes();
      }
      if (Music.I.playing) await Music.I.toggle();
      if (!here) await f.writeAsBytes(d as Uint8List, flush: true);
      final v = VideoPlayerController.file(f);
      await v.initialize();
      if (!mounted) {
        await v.dispose();
        return;
      }
      v.addListener(() {
        if (!mounted) return;
        if (v.value.isInitialized && !v.value.isPlaying && v.value.position >= v.value.duration) v.seekTo(Duration.zero);
        setState(() {});
      });
      _v = v;
      await Native.speaker();
      await v.play();
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final v = _v?.value, on = v?.isPlaying ?? false, all = v?.duration.inMilliseconds ?? 0, at = v?.position.inMilliseconds ?? 0, secs = (widget.m['secs'] as num? ?? 0).toInt(), ink = widget.ink;
    final id = '${widget.m['id']}'.codeUnits.fold<int>(7, (a, b) => (a * 33 + b) & 0xffffff);
    return SizedBox(
      width: 222,
      child: Row(children: [
        GestureDetector(onTap: _play, child: Container(width: 44, height: 44, decoration: BoxDecoration(color: ink.withAlpha(32), shape: BoxShape.circle), child: _busy ? Padding(padding: const EdgeInsets.all(13), child: CircularProgressIndicator(strokeWidth: 2, color: ink)) : Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, color: ink, size: 27))),
        const SizedBox(width: 11),
        Expanded(
          child: SizedBox(
            height: 30,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (var i = 0; i < 18; i++) Container(width: 3.5, height: 7.0 + ((id >> (i % 12)) * (i + 3)) % 22, decoration: BoxDecoration(color: ink.withAlpha(all > 0 && at / all * 18 > i ? 255 : 105), borderRadius: BorderRadius.circular(2)))]),
          ),
        ),
        const SizedBox(width: 10),
        Text('${secs ~/ 60}:${'${secs % 60}'.padLeft(2, '0')}', style: TextStyle(fontSize: 13.5, color: ink.withAlpha(190))),
      ]),
    );
  }
}

/// A song for a message: the one that plays, the last ones, the liked ones, or any other by its name.
class PickSong extends StatefulWidget {
  const PickSong({super.key});
  @override
  State<PickSong> createState() => _PickSongState();
}

class _PickSongState extends State<PickSong> {
  final _c = TextEditingController();
  Timer? _t;
  List<Song>? _found;
  bool _busy = false;

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _t?.cancel();
    if (v.trim().length < 2) return setState(() => (_found = null, _busy = false));
    setState(() => _busy = true);
    _t = Timer(const Duration(milliseconds: 450), () async {
      try {
        final l = await MusicApi.songs(v.trim());
        if (mounted && _c.text == v) setState(() => (_found = l, _busy = false));
      } catch (_) {
        if (mounted && _c.text == v) setState(() => _busy = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) => _Shell(
        (context) {
          final m = Music.I, l = _found ?? {if (m.now != null) m.now!, ...m.recent.take(20), ...m.liked.take(40)}.where((s) => !s.isLocal).toList();
          return Column(children: [
            _BackHead(tx('Send a song')),
            Padding(padding: const EdgeInsets.fromLTRB(18, 4, 18, 6), child: Glass(radius: 26, padding: const EdgeInsets.symmetric(horizontal: 16), child: TextField(controller: _c, onChanged: _typed, style: TextStyle(color: VC.text, fontSize: 17), decoration: InputDecoration(icon: Icon(Icons.search_rounded, color: VC.green), hintText: tx('Search songs'), border: InputBorder.none)))),
            Expanded(
              child: _busy
                  ? const _Wait(height: 200)
                  : ListView(padding: EdgeInsets.fromLTRB(14, 6, 14, _under(context)), children: [for (final s in l) SongRow(s, onTap: () => Navigator.of(context).pop(s), end: Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.send_rounded, color: VC.green)))]),
            ),
          ]);
        },
        mini: false,
      );
}

/// Everybody in the Community.
class MembersPage extends StatefulWidget {
  const MembersPage({super.key});
  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  final _c = TextEditingController();
  Timer? _t;
  List<Map> _l = [];
  int _total = 0;
  bool _ready = false, _busy = false;
  final _sent = <String>{};

  @override
  void initState() {
    super.initState();
    _get();
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> _get([bool more = false]) async {
    if (more && (_busy || _l.length >= _total)) return;
    _busy = true;
    final q = _c.text;
    try {
      final d = await Social.music('community/members', {'q': q, if (more) 'from': '${_l.length}'});
      if (mounted && q == _c.text) {
        setState(() {
          final p = ((d['people'] as List?) ?? const []).cast<Map>();
          _l = more ? [..._l, ...p.where((x) => !_l.any((o) => o['id'] == x['id']))] : p;
          _total = (d['total'] as num?)?.toInt() ?? _l.length;
        });
      }
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
    _busy = false;
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _add(Map u) async {
    setState(() => _sent.add('${u['id']}'));
    try {
      await Social.post('follow', {'user': u['id'], 'on': true});
    } catch (e) {
      if (mounted) {
        setState(() => _sent.remove('${u['id']}'));
        _say(context, Social.why(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Shell((context) => Column(children: [
        _BackHead(tx('Members'), end: [Padding(padding: const EdgeInsets.only(right: 8), child: Text(_total > 0 ? '$_total' : '', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: VC.sub)))]),
        Padding(padding: const EdgeInsets.fromLTRB(18, 4, 18, 6), child: Glass(radius: 26, padding: const EdgeInsets.symmetric(horizontal: 16), child: TextField(controller: _c, autocorrect: false, style: TextStyle(color: VC.text, fontSize: 17), onChanged: (_) { _t?.cancel(); _t = Timer(const Duration(milliseconds: 350), _get); }, decoration: InputDecoration(icon: Icon(Icons.search_rounded, color: VC.green), hintText: tx('Search a name'), border: InputBorder.none)))),
        Expanded(
          child: !_ready
              ? const _Wait(height: 200)
              : _l.isEmpty
                  ? Center(child: Text(tx('Nobody has this name.'), style: TextStyle(color: VC.sub, fontSize: 16)))
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(16, 6, 16, _under(context)),
                      itemCount: _l.length,
                      itemBuilder: (_, i) {
                        if (i == _l.length - 1 && _l.length < _total) WidgetsBinding.instance.addPostFrameCallback((_) => _get(true));
                        return _row(_l[i]);
                      },
                    ),
        ),
      ]));

  Widget _row(Map u) {
    final pl = '${u['pl'] ?? ''}', friends = u['follows'] == true && u['back'] == true, sent = u['asked'] == true || u['follows'] == true || _sent.contains('${u['id']}');
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () => _open(context, PersonPage('${u['id']}')),
      child: Container(
        margin: EdgeInsets.symmetric(vertical: pl.isEmpty ? 0 : 5),
        padding: pl.isEmpty ? const EdgeInsets.symmetric(horizontal: 6, vertical: 8) : const EdgeInsets.fromLTRB(13, 15, 11, 12),
        // who has Pro or Premium stands on a card of its own
        decoration: pl.isEmpty
            ? null
            : BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: (pl == 'premium' ? const Color(0xFFE2A32B) : const Color(0xFF7FA2FF)).withAlpha(120)),
                gradient: LinearGradient(colors: pl == 'premium' ? (VC.dark ? const [Color(0xFF3F2F13), Color(0xFF16140F)] : const [Color(0xFFFFEFC6), Color(0xFFFFFBF2)]) : (VC.dark ? const [Color(0xFF1F3152), Color(0xFF10141C)] : const [Color(0xFFDFEAFF), Color(0xFFFAFCFF)])),
              ),
        child: Row(children: [
          Face(u, size: 50),
          const SizedBox(width: 13),
          Expanded(child: Row(children: [Flexible(child: _named(u, TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: VC.text), mark: 21)), _Role('${u['role'] ?? ''}')])),
          const SizedBox(width: 8),
          if (u['me'] != true)
            Material(
              color: friends || sent ? VC.text.withAlpha(VC.dark ? 34 : 14) : VC.text,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: friends ? () => _open(context, FriendChat(u.cast<String, dynamic>())) : sent ? null : () => _add(u),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11), child: Text(friends ? tx('Chat') : u['follows'] == true ? tx('Added') : sent ? tx('Sent') : tx('Add'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: friends || sent ? VC.text : VC.bg))),
              ),
            ),
        ]),
      ),
    );
  }
}
