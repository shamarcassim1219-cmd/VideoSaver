import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';

import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/christmas.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'tg_account.dart';
import 'tg_media.dart';

String tgErr(Object e) => e is BotError ? e.message : tx('Something went wrong. Try again.');
void tgToast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _two(int n) => n.toString().padLeft(2, '0');

/// 14:05 today, else with the day.
String tgWhen(num? ms, {bool full = false}) {
  if (ms == null || ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt()), now = DateTime.now(), t = '${_two(d.hour)}:${_two(d.minute)}';
  if (d.year == now.year && d.month == now.month && d.day == now.day) return t;
  final day = '${d.day}/${d.month}${d.year == now.year ? '' : '/${d.year}'}';
  return full ? '$day, $t' : day;
}

/// A sheet from below with rows; gives back the key of the row that was tapped.
Future<String?> tgSheet(BuildContext context, List<(String, IconData, String)> rows, {Widget? top}) => showModalBottomSheet<String>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (top != null) top,
            for (final r in rows)
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                leading: Icon(r.$2, color: r.$1.startsWith('!') ? VC.red : VC.icon),
                title: Text(r.$3, style: TextStyle(fontWeight: FontWeight.w600, color: r.$1.startsWith('!') ? VC.red : VC.text)),
                onTap: () => Navigator.pop(c, r.$1),
              ),
          ]),
        ),
      ),
    );

/// Choose one of the chats. [people] = only persons.
Future<Map?> pickTgChat(BuildContext context, {bool people = false, bool groups = false}) async {
  if (TgAccountPage.list.value.isEmpty) await TgAccountPage.count();
  if (!context.mounted) return null;
  final find = TextEditingController();
  final all = TgAccountPage.list.value.where((c) => people ? c['type'] == 'private' : groups ? c['type'] == 'group' : true).toList();
  return showModalBottomSheet<Map>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final q = find.text.trim().toLowerCase(), l = all.where((x) => q.isEmpty || '${x['title']}'.toLowerCase().contains(q)).toList();
      return SizedBox(
        height: MediaQuery.sizeOf(c).height * .8,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: find,
              onChanged: (_) => set(() {}),
              decoration: InputDecoration(hintText: tx('Search chats'), filled: true, fillColor: VC.soft, isDense: true, prefixIcon: const Icon(Icons.search_rounded), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: l.length,
              itemBuilder: (_, i) => ListTile(leading: TgAccountPage.face(l[i], 44), title: Text('${l[i]['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)), onTap: () => Navigator.pop(c, l[i])),
            ),
          ),
        ]),
      );
    }),
  );
}

/// Words in one chat.
Future<void> searchTgChat(BuildContext context, String id) {
  final q = TextEditingController();
  var list = <Map>[], busy = false, err = '', done = false;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      Future<void> go() async {
        if (busy || q.text.trim().length < 2) return;
        set(() => busy = true);
        try {
          final r = await BotApi.I.tgu('search', {'chat': id, 'q': q.text.trim()});
          list = [for (final x in (r['list'] as List?) ?? const []) x as Map];
          err = '';
        } catch (e) {
          err = tgErr(e);
        }
        done = true;
        if (c.mounted) set(() => busy = false);
      }

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * .6,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: q,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => go(),
                decoration: InputDecoration(
                  hintText: tx('Search in this chat'),
                  filled: true,
                  fillColor: VC.soft,
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: busy ? Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))) : IconButton(onPressed: go, icon: const Icon(Icons.arrow_forward_rounded)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: ListView(children: [
                if (err.isNotEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(err, textAlign: TextAlign.center, style: TextStyle(color: VC.red))),
                if (done && !busy && err.isEmpty && list.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tx('Nothing found'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
                for (final x in list)
                  ListTile(
                    title: Text('${x['t']}', maxLines: 6, overflow: TextOverflow.ellipsis),
                    subtitle: Text([if (x['o'] != 1 && '${x['w'] ?? ''}'.isNotEmpty) '${x['w']}', tgWhen(x['at'] as num?, full: true)].join(' · '), style: TextStyle(color: VC.sub, fontSize: 12)),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: '${x['t']}'));
                      if (context.mounted) tgToast(context, tx('Copied'));
                    },
                  ),
              ]),
            ),
          ]),
        ),
      );
    }),
  );
}

/// Who this is: photo, name, username, number, words about them.
Future<void> showTgProfile(BuildContext context, {required String id, required String title, required String type}) {
  final ask = BotApi.I.tgu('info', {'chat': id});
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: FutureBuilder<Map<String, dynamic>>(
        future: ask,
        builder: (c, s) {
          final d = s.data ?? const <String, dynamic>{}, cnt = ((d['cnt'] as num?) ?? 0).toInt(), same = ((d['same'] as num?) ?? 0).toInt(), seen = ((d['seen'] as num?) ?? 0).toInt();
          final line = d['bot'] == true
              ? tx('Bot')
              : cnt > 0
                  ? tx('{n} members', {'n': '$cnt'})
                  : d['on'] == true
                      ? tx('Online now')
                      : seen > 0
                          ? tx('Last online {t}', {'t': tgWhen(seen, full: true)})
                          : '';
          Widget row(IconData i, String t, {bool copy = true}) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(i, color: VC.icon),
                title: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: copy
                    ? () async {
                        await Clipboard.setData(ClipboardData(text: t));
                        if (context.mounted) tgToast(context, tx('Copied'));
                      }
                    : null,
              );
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(children: [
              ClipOval(child: TgAvatar(chat: id, title: title, type: type, account: true, size: 104)),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(child: Text('${d['n'] ?? title}', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                if (d['ver'] == true) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.verified_rounded, size: 20, color: Color(0xFF2AABEE))),
              ]),
              if (line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(line, style: TextStyle(color: d['on'] == true ? const Color(0xFF2FBF71) : VC.sub))),
              const SizedBox(height: 10),
              if (s.hasError) Text(tgErr(s.error!), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)) else if (!s.hasData) Padding(padding: const EdgeInsets.all(16), child: CircularProgressIndicator(color: VC.green)),
              if ('${d['u'] ?? ''}'.isNotEmpty) row(Icons.alternate_email_rounded, '@${d['u']}'),
              if ('${d['phone'] ?? ''}'.isNotEmpty) row(Icons.call_rounded, '${d['phone']}'),
              if ('${d['about'] ?? ''}'.isNotEmpty) row(Icons.info_outline_rounded, '${d['about']}'),
              if (same > 0) row(Icons.groups_rounded, tx('{n} groups together', {'n': '$same'}), copy: false),
            ]),
          );
        },
      ),
    ),
  );
}

/// One chat of the own account, with everything. The newest message is at the bottom; scrolling up loads older ones.
class TguChatPage extends StatefulWidget {
  final String id, title, type;
  const TguChatPage({super.key, required this.id, required this.title, required this.type});
  @override
  State<TguChatPage> createState() => _TguChatPageState();
}

class _TguChatPageState extends State<TguChatPage> with NoSnow {
  List<Map<String, dynamic>> _msgs = []; // oldest first
  bool _loading = true, _older = false, _more = true, _sending = false, _ghost = false;
  String _err = '';
  Map<String, dynamic>? _reply, _edit;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer, _recT;
  final _rec = AudioRecorder();
  bool _recording = false;
  int _secs = 0;
  Uint8List? _voice; // recorded, not sent yet: the voice can be chosen

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // the list is turned around: its end is the oldest message
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _loadOlder();
    });
    _text.addListener(() => setState(() {}));
    // on this phone already: on the screen at once
    ChatKeep.get(_acc, widget.id).then((k) {
      if (!mounted) return;
      final l = ((k?['msgs'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
      if (l.isEmpty || !_loading) return;
      setState(() {
        _msgs = l;
        _loading = false;
      });
    });
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recT?.cancel();
    if (_recording) {
      _rec.stop().then((p) async {
        if (p != null) await File(p).delete();
      }).catchError((_) {}).whenComplete(_rec.dispose);
    } else {
      _rec.dispose();
    }
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  final String _acc = 'tg${BotApi.I.tguToken.split('.').first}';
  String _saved = '';
  void _keep() {
    if (_msgs.isEmpty) return;
    final l = _msgs.length > 300 ? _msgs.sublist(_msgs.length - 300) : _msgs;
    final now = '${l.length} ${jsonEncode(l.sublist(l.length > 40 ? l.length - 40 : 0)).hashCode}';
    if (now == _saved) return; // asked every few seconds: written only when something changed
    _saved = now;
    ChatKeep.put(_acc, widget.id, {'msgs': l});
  }

  static int _id(Map m) => ((m['m'] as num?) ?? 0).toInt();
  List<Map<String, dynamic>> _read(Map r) => ((r['msgs'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  /// The newest page replaces that part of the list, so edits and deletions show too; older pages stay.
  void _merge(List<Map<String, dynamic>> fresh) {
    if (fresh.isEmpty) return;
    final from = _id(fresh.first), gone = {for (final m in _msgs) if (m['x'] == 1) _id(m): m}, have = {for (final m in fresh) _id(m)};
    _msgs = [..._msgs.where((m) => _id(m) < from), ...[...fresh, for (final m in gone.entries) if (m.key >= from && !have.contains(m.key)) m.value]..sort((a, b) => _id(a).compareTo(_id(b)))];
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.tgu('chat', {'chat': widget.id, 'read': true});
      if (!mounted) return;
      final fresh = _read(r);
      setState(() {
        if (_loading) _more = r['more'] == true;
        // more came than one page holds: the old part goes, scrolling up brings it again without a hole
        if (_msgs.isNotEmpty && fresh.isNotEmpty && r['more'] == true && _id(fresh.first) > _id(_msgs.last)) {
          _msgs = [];
          _more = true;
        }
        _merge(fresh);
        _ghost = r['ghost'] == true;
        _loading = false;
        _err = '';
      });
      _keep();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _err = tgErr(e);
        });
      }
    }
  }

  Future<void> _loadOlder() async {
    if (_older || !_more || _loading || _msgs.isEmpty) return;
    setState(() => _older = true);
    try {
      final first = _id(_msgs.first);
      final r = await BotApi.I.tgu('chat', {'chat': widget.id, 'before': first});
      final list = _read(r).where((m) => _id(m) < first).toList();
      _more = r['more'] == true && list.isNotEmpty;
      _msgs = [...list, ..._msgs];
    } catch (_) {}
    if (mounted) setState(() => _older = false);
  }

  /// Runs one thing about this chat and shows the new messages that come back. null = it failed (and was said).
  Future<Map<String, dynamic>?> _do(String what, Map<String, dynamic> b, {bool busy = false}) async {
    if (busy) {
      if (_sending) return null;
      setState(() => _sending = true);
    }
    try {
      final r = await BotApi.I.tgu(what, {'chat': widget.id, ...b});
      if (mounted) setState(() => _merge(_read(r)));
      return r;
    } catch (e) {
      if (mounted) tgToast(context, tgErr(e));
      return null;
    } finally {
      if (busy && mounted) setState(() => _sending = false);
    }
  }

  void _down() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _send({int at = 0, int boom = 0}) async {
    final t = _text.text.trim(), e = _edit, re = _reply;
    if (t.isEmpty) return;
    final r = e != null
        ? await _do('edit', {'m': _id(e), 'text': t}, busy: true)
        : at > 0 || boom > 0 || re != null
            ? await _do('say', {'text': t, if (re != null) 'reply': _id(re), if (at > 0) 'at': at, if (boom > 0) 'boom': boom}, busy: true)
            : await _do('send', {'text': t}, busy: true);
    if (r == null || !mounted) return;
    setState(() {
      _text.clear();
      _reply = _edit = null;
    });
    if (r['planned'] == true) tgToast(context, tx('It will be sent at {t}', {'t': tgWhen(at, full: true)}));
    _down();
  }

  /// The send button held down: later, or gone by itself.
  Future<void> _how() async {
    if (_text.text.trim().isEmpty || _edit != null) return;
    HapticFeedback.mediumImpact();
    final k = await tgSheet(context, [('later', Icons.schedule_send_rounded, tx('Send later')), ('10', Icons.local_fire_department_rounded, tx('Gone after 10 seconds')), ('60', Icons.local_fire_department_rounded, tx('Gone after 1 minute')), ('3600', Icons.local_fire_department_rounded, tx('Gone after 1 hour'))]);
    if (k == null || !mounted) return;
    if (k != 'later') return _send(boom: int.parse(k));
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: now, firstDate: now, lastDate: now.add(const Duration(days: 360)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 10))));
    if (t == null || !mounted) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (at.isBefore(now.add(const Duration(minutes: 1)))) return tgToast(context, tx('Choose a time in the future.'));
    await _send(at: at.millisecondsSinceEpoch);
  }

  Future<void> _planned() async {
    final r = await _do('planned', const {});
    if (r == null || !mounted) return;
    var l = ((r['list'] as List?) ?? const []).cast<Map>();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(tx('Waiting to be sent'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (l.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tx('Nothing here yet'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
            for (final m in l)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${m['t']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(tgWhen(m['at'] as num?, full: true)),
                trailing: IconButton(
                  icon: Icon(Icons.delete_outline_rounded, color: VC.red),
                  onPressed: () async {
                    if (await _do('unplan', {'m': m['m']}) != null) set(() => l = l.where((x) => x != m).toList());
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }

  static const _max = 16 * 1024 * 1024;
  Future<void> _attach() async {
    final k = await tgSheet(context, [('photo', Icons.photo_rounded, tx('Photo')), ('video', Icons.videocam_rounded, tx('Video')), ('file', Icons.insert_drive_file_rounded, tx('File'))]);
    if (k == null || !mounted) return;
    try {
      final x = switch (k) {
        'photo' => await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, maxHeight: 2600, imageQuality: 88),
        'video' => await ImagePicker().pickVideo(source: ImageSource.gallery),
        _ => await openFile(),
      };
      if (x == null || !mounted) return;
      if (await x.length() > _max) {
        if (mounted) tgToast(context, tx('This file is too big. The most is 16 MB.'));
        return;
      }
      final b = await x.readAsBytes(), re = _reply;
      if (await _do('media', {'data': base64Encode(b), 'name': k == 'photo' ? 'photo.jpg' : x.name, 'text': _text.text.trim(), if (k == 'file') 'doc': true, if (re != null) 'reply': _id(re)}, busy: true) == null || !mounted) return;
      setState(() {
        _text.clear();
        _reply = null;
      });
      _down();
    } catch (_) {
      if (mounted) tgToast(context, tx('Something went wrong. Try again.'));
    }
  }

  // ---- voice ----
  Future<void> _mic() async {
    if (_recording) return _micOff();
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) tgToast(context, tr('micDenied'));
        return;
      }
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1), path: '${await Downloads.getTempDir()}/tgv-${DateTime.now().millisecondsSinceEpoch}.m4a');
      if (!mounted) return;
      setState(() {
        _recording = true;
        _secs = 0;
      });
      _recT = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _secs++);
        if (_secs >= 300) _micOff();
      });
    } catch (_) {
      if (mounted) tgToast(context, tx('Something went wrong. Try again.'));
    }
  }

  Future<void> _micOff({bool keep = true}) async {
    _recT?.cancel();
    if (!_recording) return;
    setState(() => _recording = false);
    try {
      final p = await _rec.stop();
      if (p == null) return;
      final f = File(p), b = await f.readAsBytes();
      f.delete().then((_) {}, onError: (_) {});
      if (keep && mounted) _secs < 1 ? tgToast(context, tx('The voice message was too short.')) : setState(() => _voice = b);
    } catch (_) {}
  }

  static const _voices = [('', '🎙️', 'My voice'), ('girl', '👩', 'Girl'), ('boy', '👦', 'Boy'), ('uncle', '👨‍🦳', 'Uncle'), ('kid', '👶', 'Kid'), ('giant', '🧌', 'Giant'), ('robot', '🤖', 'Robot')];
  Future<void> _sendVoice(String fx) async {
    final b = _voice, re = _reply;
    if (b == null) return;
    if (await _do('voice', {'data': base64Encode(b), if (fx.isNotEmpty) 'voice': fx, if (re != null) 'reply': _id(re)}, busy: true) == null || !mounted) return;
    setState(() => _voice = _reply = null);
    _down();
  }

  // ---- one message ----
  Future<void> _menu(Map<String, dynamic> m) async {
    final mine = m['o'] == 1, text = tgCaption(m), gone = m['x'] == 1, audio = (m['f'] as Map?)?['k'] == 'audio';
    HapticFeedback.selectionClick();
    final k = await tgSheet(
      context,
      [
        if (!gone) ('reply', Icons.reply_rounded, tx('Reply')),
        if (text.isNotEmpty) ('copy', Icons.copy_rounded, tx('Copy')),
        if (mine && text.isNotEmpty && m['f'] == null) ('edit', Icons.edit_rounded, tx('Edit')),
        if (!gone) ('forward', Icons.forward_rounded, tx('Forward')),
        if (!gone) ('hide', Icons.masks_rounded, tx('Forward without the name')),
        if (!gone && text.isNotEmpty) ('translate', Icons.translate_rounded, tx('Translate')),
        if (!gone && audio) ('hear', Icons.subtitles_rounded, tx('Voice to text')),
        if (mine && widget.type != 'channel') ('read', Icons.done_all_rounded, tx('When was it read?')),
        if (!gone) ('!mine', Icons.delete_outline_rounded, tx('Delete for me')),
        if (!gone && (mine || widget.type == 'private')) ('!all', Icons.delete_forever_rounded, tx('Delete for everybody')),
      ],
      top: gone
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                for (final e in const ['👍', '❤️', '🔥', '😁', '😢', '👏', '🎉'])
                  Builder(builder: (c) => InkResponse(radius: 26, onTap: () => Navigator.pop(c, 'e$e'), child: Padding(padding: const EdgeInsets.all(6), child: Text(e, style: const TextStyle(fontSize: 27))))),
              ]),
            ),
    );
    if (k == null || !mounted) return;
    final id = _id(m);
    if (k.startsWith('e') && k != 'edit') {
      final e = k.substring(1), on = ((m['rx'] as List?) ?? const []).any((x) => (x as List)[0] == e && x[2] == 1);
      await _do('react', {'m': id, 'e': on ? '' : e});
      return;
    }
    switch (k) {
      case 'reply':
        setState(() {
          _reply = m;
          _edit = null;
        });
      case 'copy':
        Clipboard.setData(ClipboardData(text: text));
        tgToast(context, tx('Copied'));
      case 'edit':
        setState(() {
          _edit = m;
          _reply = null;
          _text.text = text;
        });
      case 'forward' || 'hide':
        final to = await pickTgChat(context);
        if (to == null || !mounted) return;
        if (await _do('forward', {'ms': [id], 'to': to['id'], 'hide': k == 'hide'}) != null && mounted) tgToast(context, tx('Sent to {name}', {'name': '${to['title']}'}));
      case 'translate':
        final to = await tgSheet(context, const [('en', Icons.language_rounded, 'English'), ('si', Icons.language_rounded, 'සිංහල'), ('ta', Icons.language_rounded, 'தமிழ்'), ('hi', Icons.language_rounded, 'हिन्दी')]);
        if (to != null) _tell(tx('Translate'), _do('translate', {'m': id, 'lang': to}).then((r) => r?['text'] as String?));
      case 'hear':
        _tell(tx('Voice to text'), _do('hear', {'m': id}).then((r) => r?['text'] as String?));
      case 'read':
        _tell(
            tx('When was it read?'),
            _do('read', {'m': id}).then((r) {
              if (r == null) return null;
              final l = (r['list'] as List?)?.cast<Map>();
              if (l != null) return l.isEmpty ? tx('Nobody yet') : l.map((x) => '${x['n']}  ·  ${tgWhen(x['at'] as num?, full: true)}').join('\n');
              return ((r['at'] as num?) ?? 0) > 0 ? tgWhen(r['at'] as num?, full: true) : tx('${r['why'] ?? 'Not known'}');
            }));
      case '!mine' || '!all':
        if (await _do('del', {'ms': [id], 'all': k == '!all'}) != null && mounted) setState(() => _msgs = _msgs.where((x) => _id(x) != id).toList());
    }
  }

  /// A small window that waits for [f] and shows its words.
  void _tell(String title, Future<String?> f) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: VC.dialog,
          title: Text(title),
          content: FutureBuilder<String?>(
            future: f,
            builder: (_, s) => s.connectionState != ConnectionState.done
                ? SizedBox(height: 60, child: Center(child: CircularProgressIndicator(color: VC.green)))
                : SingleChildScrollView(child: SelectableText((s.data ?? '').isEmpty ? tx('Something went wrong. Try again.') : s.data!, style: const TextStyle(fontSize: 16, height: 1.4))),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tx('OK')))],
        ),
      );

  Widget _bubble(Map<String, dynamic> m) {
    final mine = m['o'] == 1, gone = m['x'] == 1, text = tgCaption(m), name = (m['n'] ?? '').toString(), re = m['r'] as Map?, rx = ((m['rx'] as List?) ?? const []).cast<List>();
    final fg = VC.text, soft = mine ? VC.text.withAlpha(205) : VC.sub;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _menu(m),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(
            color: mine ? VC.mine : VC.theirs,
            borderRadius: BorderRadius.only(topLeft: const Radius.circular(20), topRight: const Radius.circular(20), bottomLeft: Radius.circular(mine ? 20 : 6), bottomRight: Radius.circular(mine ? 6 : 20)),
            border: gone ? Border.all(color: VC.red.withAlpha(150)) : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (gone) Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.delete_outline_rounded, size: 14, color: VC.red), const SizedBox(width: 4), Text(tx('Deleted'), style: TextStyle(color: VC.red, fontSize: 12, fontWeight: FontWeight.w700))]),
            if (!mine && widget.type == 'group' && name.isNotEmpty) Text(name, style: TextStyle(color: VC.green, fontSize: 12.5, fontWeight: FontWeight.w700)),
            if (re != null && '${re['t']}'.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 5, top: 2),
                padding: const EdgeInsets.fromLTRB(9, 5, 9, 5),
                decoration: BoxDecoration(color: fg.withAlpha(22), borderRadius: BorderRadius.circular(10)),
                child: Text('${re['t']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: soft)),
              ),
            if (m['f'] is Map) TgMedia(key: ValueKey((m['f'] as Map)['id']), f: m['f'] as Map, mine: mine, text: (m['t'] ?? '').toString()),
            if (text.isNotEmpty) Padding(padding: EdgeInsets.only(top: m['f'] is Map ? 6 : 0), child: Text(text, style: TextStyle(color: fg, fontSize: 16, height: 1.34))),
            const SizedBox(height: 2),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
              for (final x in rx)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: fg.withAlpha(x[2] == 1 ? 50 : 22), borderRadius: BorderRadius.circular(12)),
                  child: Text('${x[0]}${(x[1] as num) > 1 ? ' ${x[1]}' : ''}', style: TextStyle(fontSize: 12, color: fg)),
                ),
              Text('${m['ed'] == 1 ? '${tx('edited')} · ' : ''}${tgWhen(m['at'] as num?)}', style: TextStyle(fontSize: 11.5, color: soft)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _above(IconData i, String t, VoidCallback off) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 8, 0),
        child: Row(children: [
          Icon(i, size: 18, color: VC.icon),
          const SizedBox(width: 10),
          Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub))),
          IconButton(onPressed: off, icon: const Icon(Icons.close_rounded, size: 20)),
        ]),
      );

  Widget _box() {
    if (_voice != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        _above(Icons.graphic_eq_rounded, tx('Send it in which voice?'), () => setState(() => _voice = null)),
        SizedBox(
          height: 84,
          child: _sending
              ? Center(child: CircularProgressIndicator(color: VC.green))
              : ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 4, 12, 10), children: [
                  for (final v in _voices)
                    if (v.$1.isEmpty || _secs <= 30)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Material(
                          color: VC.soft,
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _sendVoice(v.$1),
                            child: SizedBox(width: 78, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text(v.$2, style: const TextStyle(fontSize: 24)), const SizedBox(height: 3), Text(tx(v.$3), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))])),
                          ),
                        ),
                      ),
                ]),
        ),
      ]);
    }
    final empty = _text.text.trim().isEmpty && _edit == null;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (_edit != null)
        _above(
            Icons.edit_rounded,
            tx('Edit'),
            () => setState(() {
                  _edit = null;
                  _text.clear();
                }))
      else if (_reply != null)
        _above(Icons.reply_rounded, '${_reply!['t']}', () => setState(() => _reply = null)),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (_recording) ...[
            const SizedBox(width: 12),
            Icon(Icons.fiber_manual_record_rounded, color: VC.red),
            const SizedBox(width: 10),
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text('${_secs ~/ 60}:${_two(_secs % 60)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)))),
            TextButton(onPressed: () => _micOff(keep: false), child: Text(tx('Cancel'))),
          ] else ...[
            IconButton(tooltip: tx('Photo'), onPressed: _sending ? null : _attach, icon: Icon(Icons.add_circle_outline_rounded, color: VC.icon, size: 28)),
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: tx('Message'), filled: true, fillColor: VC.card, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none)),
              ),
            ),
          ],
          const SizedBox(width: 6),
          GestureDetector(
            onLongPress: empty || _recording ? null : _how,
            child: IconButton.filled(
              key: const ValueKey('tg-send'),
              tooltip: empty ? tx('Voice message') : tr('send'),
              style: IconButton.styleFrom(backgroundColor: VC.green, fixedSize: const Size(50, 50)),
              onPressed: _sending ? null : (empty || _recording ? _mic : () => _send()),
              icon: _sending ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on)) : Icon(_recording ? Icons.stop_rounded : empty ? Icons.mic_rounded : Icons.send_rounded, color: VC.on),
            ),
          ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => showTgProfile(context, id: widget.id, title: widget.title, type: widget.type),
            child: Row(children: [
              TgAvatar(chat: widget.id, title: widget.title, type: widget.type, size: 38, account: true),
              const SizedBox(width: 10),
              Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
            ]),
          ),
          actions: [
            if (_ghost) Tooltip(message: tx('Ghost mode'), child: Icon(Icons.visibility_off_rounded, color: VC.sub, size: 21)),
            IconButton(tooltip: tx('Search'), onPressed: () => searchTgChat(context, widget.id), icon: const Icon(Icons.search_rounded)),
            IconButton(tooltip: tx('Waiting to be sent'), onPressed: _planned, icon: const Icon(Icons.schedule_rounded)),
          ],
        ),
        body: Column(children: [
          if (_err.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontSize: 12.5))),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: VC.green))
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    itemCount: _msgs.length + (_older ? 1 : 0),
                    itemBuilder: (_, i) => i == _msgs.length
                        ? Padding(padding: const EdgeInsets.all(10), child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)))
                        : KeyedSubtree(key: ValueKey(_id(_msgs[_msgs.length - 1 - i])), child: _bubble(_msgs[_msgs.length - 1 - i])),
                  ),
          ),
          SafeArea(top: false, child: _box()),
        ]),
      );
}
