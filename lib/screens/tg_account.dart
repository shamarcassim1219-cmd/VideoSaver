import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import 'tg_media.dart';

const _blue = Color(0xFF229ED9);

String _msg(Object e) => e is BotError ? e.message : tx('Something went wrong. Try again.');

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// The own account: the login steps, then the chat list. It is the Chats tab of the Telegram page.
class TgAccountPage extends StatefulWidget {
  final Widget? title; // on the Chats tab: the name with the arrow, above everything
  const TgAccountPage({super.key, this.title});

  /// Unread messages of all Telegram chats.
  static final unread = ValueNotifier<int>(0);

  /// The newest chats, for Home.
  static final list = ValueNotifier<List<Map<String, dynamic>>>(const []);
  static void _tell(List<Map<String, dynamic>> l) {
    list.value = l;
    unread.value = l.fold(0, (a, c) => a + ((c['unread'] as num?) ?? 0).toInt());
  }

  static Future<void> count() async {
    if (BotApi.I.tguToken.isEmpty) return _tell(const []);
    try {
      final r = await BotApi.I.tgu('chats', {'limit': 100});
      _tell([for (final e in (r['chats'] as List?) ?? const []) (e as Map).cast<String, dynamic>()]);
    } catch (_) {}
  }

  static Widget face(Map c, double size) => ClipOval(child: TgAvatar(chat: c['id'].toString(), title: c['title'].toString(), type: c['type'].toString(), account: true, size: size));
  static Widget chat(Map c) => _TguChatPage(id: c['id'].toString(), title: c['title'].toString(), type: c['type'].toString());
  @override
  State<TgAccountPage> createState() => _TgAccountPageState();
}

class _TgAccountPageState extends State<TgAccountPage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String _step = 'load'; // load, off, phone, code, password, chats, error
  String _err = '';
  bool _busy = false, _agree = false, _loadingMore = false;
  final _in = TextEditingController(), _find = TextEditingController();
  List<Map<String, dynamic>> _chats = [];
  bool _haveChats = false;
  int _limit = 100;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _in.dispose();
    _find.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _step = 'load';
      _err = '';
    });
    try {
      final s = await BotApi.I.tgu('status');
      if (!mounted) return;
      if (s['linked'] == true) return _openChats();
      if (BotApi.I.tguToken.isNotEmpty) await BotApi.I.clearTgu();
      if (mounted) setState(() => _step = s['ready'] == true ? 'phone' : 'off');
    } catch (e) {
      if (mounted) {
        setState(() {
          _step = 'error';
          _err = _msg(e);
        });
      }
    }
  }

  void _openChats() {
    setState(() => _step = 'chats');
    _load();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (ModalRoute.of(context)?.isCurrent == true && activeTab.value == 'chats') _load();
    });
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.tgu('chats', {'limit': _limit});
      if (!mounted) return;
      setState(() {
        _chats = ((r['chats'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
        _haveChats = true;
        TgAccountPage._tell(_chats);
        _err = '';
      });
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code == 'bad_token') {
        _timer?.cancel();
        await BotApi.I.clearTgu();
        if (mounted) _toast(context, e.message);
        if (mounted) _start();
        return;
      }
      setState(() => _err = e.message);
    }
  }

  Future<void> _more() async {
    if (_loadingMore) return;
    setState(() {
      _loadingMore = true;
      _limit = (_limit + 200).clamp(100, 1000).toInt();
    });
    await _load();
    if (mounted) setState(() => _loadingMore = false);
  }

  Future<void> _next() async {
    final v = _step == 'password' ? _in.text : _in.text.trim();
    if (v.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final r = _step == 'phone' ? await BotApi.I.tgu('start', {'phone': BotApi.fixNumber(v)}) : await BotApi.I.tgu(_step, {_step: v});
      if ((r['token'] ?? '').toString().isNotEmpty) await BotApi.I.saveTgu(r['token'].toString());
      if (!mounted) return;
      _in.clear();
      _err = (r['message'] ?? '').toString();
      if (r['step'] == 'done') return _openChats();
      setState(() => _step = r['step'].toString());
    } on BotError catch (e) {
      if (!mounted) return;
      // the login ended (wrong too often, code too old): back to the number
      if (_step != 'phone' && const ['login', 'step', 'bad_token', 'slow'].contains(e.code)) {
        await BotApi.I.clearTgu();
        _in.clear();
        _step = 'phone';
      }
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Log out of Telegram here?')),
        content: Text(tx('The app forgets your account. Telegram on your phone is not changed.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Log out'), style: TextStyle(color: VC.red))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await BotApi.I.tgu('logout');
      await BotApi.I.clearTgu();
      _timer?.cancel();
      _chats = [];
      _haveChats = false;
      if (mounted) _start();
    } catch (e) {
      if (mounted) _toast(context, _msg(e)); // the server still has the login: keep the token, so it can be tried again
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final page = switch (_step) {
      'load' => Center(child: CircularProgressIndicator(color: VC.green)),
      'chats' => _list(),
      'off' => _note(tx('This is not ready yet. Please try again later.')),
      'error' => _note(_err),
      _ => _login(),
    };
    if (widget.title == null) return page;
    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 64, child: Padding(padding: const EdgeInsets.only(left: 20, right: 12), child: Row(children: [Expanded(child: widget.title!), if (_step == 'chats') GlassRound(Icons.logout_rounded, tx('Log out'), _logout)]))),
        Expanded(child: page),
      ]),
    );
  }

  Widget _note(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
            const SizedBox(height: 14),
            OutlinedButton(onPressed: _start, child: Text(tx('Try again'))),
          ]),
        ),
      );

  Widget _login() {
    final phone = _step == 'phone', pw = _step == 'password';
    return ListView(padding: EdgeInsets.fromLTRB(20, 16, 20, PillNav.space(context) + 14), children: [
      VCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tx('Log in to Telegram'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
              phone
                  ? tx('Your Telegram number with the country code')
                  : pw
                      ? tx('Your account has a 2-step password. Enter it.')
                      : tx('Telegram sent a code. Look in the Telegram app or your messages.'),
              style: TextStyle(color: VC.sub)),
          const SizedBox(height: 14),
          TextField(
            key: ValueKey(_step),
            controller: _in,
            obscureText: pw,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: phone ? TextInputType.phone : pw ? TextInputType.visiblePassword : TextInputType.number,
            onSubmitted: (_) => phone && !_agree ? null : _next(),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              labelText: phone ? null : (pw ? tx('Telegram password') : tx('Code')),
              hintText: phone ? '+94771234567' : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err, style: TextStyle(color: VC.red))),
          if (phone) ...[
            const SizedBox(height: 14),
            Text(
                tx('Only for your own account. To show your chats, the bot server keeps a login key of your account, encrypted. Your code and password are not saved. You can log out here, or in Telegram > Settings > Devices.'),
                style: TextStyle(color: VC.sub, fontSize: 12.5)),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: VC.green,
              value: _agree,
              onChanged: (v) => setState(() => _agree = v == true),
              title: Text(tx('I understand and this is my own account'), style: const TextStyle(fontSize: 13.5)),
            ),
          ],
          const SizedBox(height: 14),
          GreenButton(tx('Continue'), busy: _busy, onPressed: phone && !_agree ? null : _next),
          if (!phone)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _in.clear();
                        _err = '';
                        _step = 'phone';
                      }),
              child: Text(tx('Start again')),
            ),
        ]),
      ),
    ]);
  }

  Widget _list() {
    if (!_haveChats) return _err.isNotEmpty ? _note(_err) : Center(child: CircularProgressIndicator(color: VC.green));
    final q = _find.text.trim().toLowerCase();
    final shown = q.isEmpty ? _chats : _chats.where((c) => c['title'].toString().toLowerCase().contains(q)).toList();
    final more = q.isEmpty && _chats.length >= _limit && _limit < 1000;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        child: Row(children: [
          Expanded(
            child: TextField(
          controller: _find,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: tx('Search chats'),
            isDense: true,
            filled: true,
            fillColor: VC.card,
            prefixIcon: const Icon(Icons.search_rounded),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
          ),
            ),
          ),
        ]),
      ),
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(_err, style: TextStyle(color: VC.red, fontSize: 12.5))),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: PillNav.space(context) + 14),
            itemCount: shown.length + (more ? 1 : 0),
            itemBuilder: (_, i) {
              if (i == shown.length) return Center(child: Padding(padding: const EdgeInsets.all(12), child: _loadingMore ? CircularProgressIndicator(color: VC.green) : OutlinedButton(onPressed: _more, child: Text(tx('Load more')))));
              final c = shown[i];
              final title = c['title'].toString(), type = c['type'].toString(), unread = ((c['unread'] as num?) ?? 0).toInt();
              return ListTile(
                leading: TgAvatar(chat: c['id'].toString(), title: title, type: type, account: true),
                title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text((c['last'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_when(((c['at'] as num?) ?? 0).toInt()), style: TextStyle(fontSize: 11.5, color: VC.sub)),
                  if (unread > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(10)),
                      child: Text('$unread', style: TextStyle(color: VC.on, fontSize: 11, fontWeight: FontWeight.w800)),
                    )
                  else if (c['pinned'] == true)
                    Icon(Icons.push_pin_rounded, size: 15, color: VC.chevron),
                ]),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TguChatPage(id: c['id'].toString(), title: title, type: type)));
                  if (mounted) _load();
                },
              );
            },
          ),
        ),
      ),
    ]);
  }
}

String _two(int n) => n.toString().padLeft(2, '0');
String _when(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms), now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) return '${_two(d.hour)}:${_two(d.minute)}';
  return '${d.day}/${d.month}${d.year == now.year ? '' : '/${d.year}'}';
}

/// One chat of the own account. The newest message is at the bottom; scrolling up loads older ones.
class _TguChatPage extends StatefulWidget {
  final String id, title, type;
  const _TguChatPage({required this.id, required this.title, required this.type});
  @override
  State<_TguChatPage> createState() => _TguChatPageState();
}

class _TguChatPageState extends State<_TguChatPage> {
  List<Map<String, dynamic>> _msgs = []; // oldest first
  bool _loading = true, _older = false, _more = true, _sending = false;
  String _err = '';
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // the list is turned around: its end is the oldest message
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _loadOlder();
    });
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static int _id(Map m) => ((m['m'] as num?) ?? 0).toInt();
  List<Map<String, dynamic>> _read(Map r) => ((r['msgs'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  /// The newest page replaces that part of the list, so edits and deletions show too; older pages stay.
  void _merge(List<Map<String, dynamic>> fresh) {
    if (fresh.isEmpty) return;
    final from = _id(fresh.first);
    _msgs = [..._msgs.where((m) => _id(m) < from), ...fresh];
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.tgu('chat', {'chat': widget.id, 'read': true});
      if (!mounted) return;
      setState(() {
        if (_loading) _more = r['more'] == true;
        _merge(_read(r));
        _loading = false;
        _err = '';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _err = _msg(e);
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

  Future<void> _send([List<int>? photo]) async {
    final t = _text.text.trim();
    if ((t.isEmpty && photo == null) || _sending) return;
    setState(() => _sending = true);
    try {
      final r = await BotApi.I.tgu('send', {'chat': widget.id, 'text': t, if (photo != null) 'data': base64Encode(photo)});
      _text.clear();
      _merge(_read(r));
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (mounted) _toast(context, _msg(e));
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 2400, imageQuality: 82);
    if (x == null || !mounted) return;
    await _send(await x.readAsBytes());
  }

  Widget _bubble(Map<String, dynamic> m) {
    final mine = m['o'] == 1, text = tgCaption(m), name = (m['n'] ?? '').toString();
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: text.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: text));
                _toast(context, tx('Copied'));
              },
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(color: mine ? VC.green : VC.card, borderRadius: BorderRadius.circular(16), border: mine ? null : Border.all(color: VC.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!mine && widget.type == 'group' && name.isNotEmpty) Text(name, style: const TextStyle(color: _blue, fontSize: 12, fontWeight: FontWeight.w700)),
            if (m['f'] is Map) TgMedia(key: ValueKey((m['f'] as Map)['id']), f: m['f'] as Map, mine: mine, text: (m['t'] ?? '').toString()),
            if (text.isNotEmpty) Padding(padding: EdgeInsets.only(top: m['f'] is Map ? 6 : 0), child: Text(text, style: TextStyle(color: mine ? VC.on : VC.text, fontSize: 15))),
            const SizedBox(height: 2),
            Text(_when(((m['at'] as num?) ?? 0).toInt()), style: TextStyle(fontSize: 10.5, color: mine ? VC.on.withAlpha(180) : VC.sub)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(children: [
            TgAvatar(chat: widget.id, title: widget.title, type: widget.type, size: 38, account: true),
            const SizedBox(width: 10),
            Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
          ]),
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
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 8, 8),
              child: Row(children: [
                IconButton(tooltip: tx('Photo'), onPressed: _sending ? null : _photo, icon: const Icon(Icons.add_photo_alternate_rounded, color: _blue)),
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(
                      hintText: tx('Message'),
                      filled: true,
                      fillColor: VC.card,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: VC.green),
                  onPressed: _sending ? null : () => _send(),
                  icon: _sending ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on)) : Icon(Icons.send_rounded, color: VC.on),
                ),
              ]),
            ),
          ),
        ]),
      );
}
