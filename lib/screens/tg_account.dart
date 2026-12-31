import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_circle.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import 'tg_chat.dart';
import 'tg_connect.dart';
import 'tg_media.dart';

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

  /// Another account is on the screen: what was counted belongs to the old one.
  static void forget() => _tell(const []);
  static Future<void> count() async {
    if (BotApi.I.tguToken.isEmpty) return _tell(const []);
    try {
      final r = await BotApi.I.tgu('chats', {'limit': 100});
      _tell([for (final e in (r['chats'] as List?) ?? const []) (e as Map).cast<String, dynamic>()]);
    } catch (_) {}
  }

  static Widget face(Map c, double size) => ClipOval(child: TgAvatar(chat: c['id'].toString(), title: c['title'].toString(), type: c['type'].toString(), account: true, size: size));
  static Widget chat(Map c) => TguChatPage(id: c['id'].toString(), title: c['title'].toString(), type: c['type'].toString());
  @override
  State<TgAccountPage> createState() => _TgAccountPageState();
}

class _TgAccountPageState extends State<TgAccountPage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String _step = 'load'; // load, off, phone, code, password, chats, error
  String _err = '';
  bool _busy = false, _loadingMore = false;
  final _find = TextEditingController();
  String _tab = 'all'; // all, unread, private, group, channel, arch
  List<Map<String, dynamic>> _arch = [];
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
      if (s['linked'] == true) {
        await BotApi.I.keepTgu((s['name'] ?? '').toString());
        if (mounted) _openChats();
        return;
      }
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

  Future<void> _next(String step, String v) async {
    if (v.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final r = step == 'phone' ? await BotApi.I.tgu('start', {'phone': v}) : await BotApi.I.tgu(step, {step: v});
      if ((r['token'] ?? '').toString().isNotEmpty) await BotApi.I.saveTgu(r['token'].toString());
      if (!mounted) return;
      _err = (r['message'] ?? '').toString();
      if (r['step'] == 'done') return _openChats();
      setState(() => _step = r['step'].toString());
    } on BotError catch (e) {
      if (!mounted) return;
      // the login ended (wrong too often, code too old): back to the number
      if (_step != 'phone' && const ['login', 'step', 'bad_token', 'slow'].contains(e.code)) {
        await BotApi.I.clearTgu();
        _step = 'phone';
      }
      if (mounted) setState(() => _err = e.message);
    } catch (e) {
      if (mounted) setState(() => _err = _msg(e));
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
      await ChatKeep.drop('tg${BotApi.I.tguToken.split('.').first}');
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
        SizedBox(height: 64, child: Padding(padding: const EdgeInsets.only(left: 20, right: 12), child: Row(children: [Expanded(child: widget.title!), if (_step == 'chats') GlassRound(Icons.logout_rounded, tx('Log out'), _logout), const SizedBox(width: 8), const AccountCircle('tg')]))),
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

  Widget _login() => TgConnect(
        step: _step,
        err: _err,
        busy: _busy,
        onNext: _next,
        onRestart: () => setState(() {
          _err = '';
          _step = 'phone';
        }),
      );

  Future<void> _loadArch() async {
    try {
      final r = await BotApi.I.tgu('chats', {'limit': 200, 'archive': true});
      if (mounted) setState(() => _arch = [for (final e in (r['chats'] as List?) ?? const []) (e as Map).cast<String, dynamic>()]);
    } catch (e) {
      if (mounted) _toast(context, _msg(e));
    }
  }

  /// Holding a chat.
  Future<void> _hold(Map<String, dynamic> c) async {
    HapticFeedback.mediumImpact();
    final arch = c['arch'] == 1, mute = c['mute'] == 1, pin = c['pinned'] == true;
    final k = await tgSheet(
      context,
      [
        if (((c['unread'] as num?) ?? 0) > 0) ('read', Icons.mark_chat_read_rounded, tx('Mark as read')),
        if (!arch) (pin ? 'unpin' : 'pin', Icons.push_pin_rounded, pin ? tx('Unpin') : tx('Pin')),
        (mute ? 'unmute' : 'mute', mute ? Icons.notifications_active_rounded : Icons.notifications_off_rounded, mute ? tx('Unmute') : tx('Mute')),
        (arch ? 'unarchive' : 'archive', arch ? Icons.unarchive_rounded : Icons.archive_rounded, arch ? tx('Take out of the archive') : tx('Archive')),
      ],
      top: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(children: [TgAccountPage.face(c, 44), const SizedBox(width: 12), Expanded(child: Text('${c['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)))]),
      ),
    );
    if (k == null || !mounted) return;
    try {
      await BotApi.I.tgu('mark', {'chat': c['id'], 'act': k});
      await _load();
      if (arch || _tab == 'arch') await _loadArch();
    } catch (e) {
      if (mounted) _toast(context, _msg(e));
    }
  }

  Widget _tabs() {
    Widget one(String k, String name) {
      final on = _tab == k;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: on ? VC.green : VC.soft,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              setState(() => _tab = k);
              if (k == 'arch') _loadArch();
            },
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8), child: Text(name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: on ? VC.on : VC.text))),
          ),
        ),
      );
    }

    return SizedBox(
      height: 40,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2), children: [
        one('all', tx('All')),
        one('unread', tx('Unread')),
        one('private', tx('People')),
        one('group', tx('Groups')),
        one('channel', tx('Channels')),
        one('arch', tx('Archive')),
      ]),
    );
  }

  Widget _list() {
    if (!_haveChats) return _err.isNotEmpty ? _note(_err) : Center(child: CircularProgressIndicator(color: VC.green));
    final q = _find.text.trim().toLowerCase();
    final shown = [
      for (final c in _tab == 'arch' ? _arch : _chats)
        if ((q.isEmpty || c['title'].toString().toLowerCase().contains(q)) &&
            switch (_tab) { 'arch' => true, 'all' => c['arch'] != 1, 'unread' => c['arch'] != 1 && ((c['unread'] as num?) ?? 0) > 0, _ => c['arch'] != 1 && c['type'] == _tab })
          c
    ];
    final more = q.isEmpty && _tab != 'arch' && _chats.length >= _limit && _limit < 1000;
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
          const SizedBox(width: 8),
          GlassRound(Icons.person_add_alt_1_rounded, tx('New chat'), () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TgFindPage()));
            if (mounted) _load();
          }),
        ]),
      ),
      _tabs(),
      const SizedBox(height: 4),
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
                title: Row(children: [Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))), if (c['mute'] == 1) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(Icons.notifications_off_rounded, size: 14, color: VC.chevron))]),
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
                onLongPress: () => _hold(c),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TguChatPage(id: c['id'].toString(), title: title, type: type)));
                  if (!mounted) return;
                  setState(() => c['unread'] = 0); // it was read: the count does not wait for the server
                  TgAccountPage._tell(_chats);
                  _load();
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

/// Somebody new: a name, @username, a t.me link or a phone number.
class TgFindPage extends StatefulWidget {
  const TgFindPage({super.key});
  @override
  State<TgFindPage> createState() => _TgFindPageState();
}

class _TgFindPageState extends State<TgFindPage> {
  final _q = TextEditingController();
  List<Map> _list = const [];
  bool _busy = false, _done = false;
  String _err = '';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    var q = _q.text.trim();
    if (q.length < 3 || _busy) return;
    // 077... is a number of Sri Lanka
    if (RegExp(r'^0\d[\d ]{7,}$').hasMatch(q)) q = '+${tgNumber('94', q)}';
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final r = await BotApi.I.tgu('find', {'q': q});
      _list = [for (final x in (r['list'] as List?) ?? const []) x as Map];
    } catch (e) {
      _list = const [];
      _err = _msg(e);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _done = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('New chat'), style: const TextStyle(fontWeight: FontWeight.w700))),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
          TextField(
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: InputDecoration(
              hintText: tx('Name, @username or number'),
              filled: true,
              fillColor: VC.card,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _busy
                  ? Padding(padding: const EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)))
                  : IconButton(tooltip: tx('Search'), onPressed: _go, icon: const Icon(Icons.arrow_forward_rounded)),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          if (_err.isNotEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
          if (_done && !_busy && _err.isEmpty && _list.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tx('Nothing found'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
          for (final x in _list)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: TgAvatar(chat: '${x['c']}', title: '${x['n']}', type: '${x['type']}', account: true),
              title: Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: '${x['u'] ?? ''}'.isEmpty ? null : Text('@${x['u']}', style: TextStyle(color: VC.sub)),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TguChatPage(id: '${x['c']}', title: '${x['n']}', type: '${x['type']}'))),
            ),
        ]),
      );
}
