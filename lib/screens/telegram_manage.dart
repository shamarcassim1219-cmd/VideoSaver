import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'telegram_add.dart';
import 'tools_pages.dart' show ChatFavs, ChatFilterBar;
import 'tg_account.dart';
import 'tg_media.dart';
import 'buy_screen.dart';
import '../core/lang.dart';

const _tgBlue = Color(0xFF229ED9);

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _err(Object e) => e is BotError ? (e.code == 'not_running' ? tx('Your Telegram bot is not running right now.') : e.message) : tx('Something went wrong. Try again.');

/// The Telegram page: the person's own chats, the switches of their bot, and its commands to copy.
class TelegramManagePage extends StatefulWidget {
  const TelegramManagePage({super.key});
  @override
  State<TelegramManagePage> createState() => _TelegramManagePageState();
}

class _TelegramManagePageState extends State<TelegramManagePage> {
  Map<String, dynamic>? _st;
  bool _loading = true;
  String? _error;
  bool _gone = false; // the server no longer knows this bot
  final Set<String> _saving = {};
  final _welcome = TextEditingController();
  final _rules = TextEditingController();
  final _broadcast = TextEditingController();
  String _target = 'all';
  bool _busyText = false, _busyBc = false;
  DateTime _stAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _welcome.dispose();
    _rules.dispose();
    _broadcast.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!BotApi.I.tgLinked) { // no bot yet: its tabs show how to add one
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final r = await BotApi.I.tgStatus();
      _gone = false;
      _st = r;
      _stAt = DateTime.now();
      final t = (r['texts'] as Map?) ?? const {};
      if (!quiet || _welcome.text.isEmpty) _welcome.text = (t['welcome'] ?? '').toString();
      if (!quiet || _rules.text.isEmpty) _rules.text = (t['rules'] ?? '').toString();
      _error = null;
    } on BotError catch (e) {
      if (e.code == 'bad_token') {
        _gone = true;
      } else if (!quiet) {
        _error = _err(e);
      }
    } catch (_) {
      if (!quiet) _error = _err('x');
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, bool> get _settings => ((_st?['settings'] as Map?) ?? const {}).map((k, v) => MapEntry(k.toString(), v == true));

  Future<void> _flip(String key, bool v) async {
    final cur = Map<String, dynamic>.from((_st!['settings'] as Map).cast<String, dynamic>());
    final old = cur[key];
    setState(() {
      cur[key] = v;
      _st!['settings'] = cur;
      _saving.add(key);
    });
    try {
      final r = await BotApi.I.tgSet(key, v);
      if (mounted && r['settings'] is Map) setState(() => _st!['settings'] = (r['settings'] as Map).cast<String, dynamic>());
    } catch (e) {
      if (mounted) {
        setState(() {
          cur[key] = old;
          _st!['settings'] = cur;
        });
        _toast(context, _err(e));
      }
    }
    if (mounted) setState(() => _saving.remove(key));
  }

  Future<void> _saveTexts() async {
    setState(() => _busyText = true);
    try {
      await BotApi.I.tgTexts(_welcome.text.trim(), _rules.text.trim());
      if (mounted) _toast(context, tx('Saved'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busyText = false);
  }

  Future<void> _sendBroadcast() async {
    final t = _broadcast.text.trim();
    if (t.isEmpty) return _toast(context, tx('Write a message first.'));
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(tx('Send to everyone?')),
        content: Text(tx('This message goes to {who} of your bot.', {'who': _target == 'all' ? tx('all users and groups') : _target == 'users' ? tx('all users') : tx('all groups')})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Send'))),
        ],
      ),
    );
    if (go != true) return;
    setState(() => _busyBc = true);
    try {
      final r = await BotApi.I.tgBroadcast(t, _target);
      final b = (r['broadcast'] as Map?) ?? const {};
      _broadcast.clear();
      if (mounted) _toast(context, tx('Sending to {n} chats...', {'n': '${b['total'] ?? 0}'}));
      Future.delayed(const Duration(seconds: 4), () => mounted ? _load(quiet: true) : null);
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busyBc = false);
  }

  Future<void> _remove() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(tx('Remove this Telegram bot?')),
        content: Text(tx('The bot stops working and its saved data (notes, filters, chats) is deleted. You can add it again later.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Remove'), style: TextStyle(color: VC.red))),
        ],
      ),
    );
    if (go != true) return;
    try {
      await BotApi.I.tgRemove();
      if (mounted) setState(() => _st = null);
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  // ---------- pieces ----------
  Widget _switchRow(String title, String sub, bool v, String key, {bool isNew = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600))),
                if (isNew) const Padding(padding: EdgeInsets.only(left: 8), child: NewLabel()),
              ]),
              if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: TextStyle(fontSize: 12.5, color: VC.sub))),
            ]),
          ),
          Switch(value: v, onChanged: _saving.contains(key) ? null : (x) => _flip(key, x)),
        ]),
      );

  Widget _rows(List<Widget> rows) => Column(children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: VC.line),
          rows[i],
        ]
      ]);

  Widget _stat(String label, Object? v) => Expanded(
        child: Column(children: [
          Text('${v ?? 0}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
          Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.white)),
        ]),
      );

  Widget _header() {
    final st = _st!;
    final stats = (st['stats'] as Map?) ?? const {};
    final claim = (st['claimLink'] ?? '').toString();
    final status = (st['status'] ?? '').toString();
    final on = status == 'connected';
    return FlowHero(
      icon: Icons.send_rounded,
      colors: const [Color(0xFF1F86BC), Color(0xFF125279)],
      title: (st['name'] ?? tx('Telegram bot')).toString(),
      sub: '@${st['username'] ?? ''}',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        FlowPill(on ? tx('Online') : status.isEmpty ? tx('Offline') : status, on: on),
        IconButton(
          tooltip: tx('Messages to the bot'),
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BotInboxPage(enabled: _settings['chatlog'] ?? false)));
            _load(quiet: true);
          },
          icon: const Icon(Icons.mark_unread_chat_alt_rounded, color: Colors.white),
        ),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _stat(tx('Users'), stats['users']),
          _stat(tx('Groups'), stats['groups']),
          _stat(tx('Commands'), stats['commands']),
          _stat(tx('Downloads'), stats['downloads']),
        ]),
        if (st['owner'] != null) ...[
          const SizedBox(height: 10),
          Text(tx('Owner: {name}', {'name': '${st['owner']}'}), style: const TextStyle(color: Colors.white, fontSize: 13)),
        ],
        if (claim.isNotEmpty) ...[
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF125279), minimumSize: const Size(0, 48)),
            onPressed: () => launchUrl(Uri.parse(claim), mode: LaunchMode.externalApplication),
            child: Text(tx('Open Telegram to become the owner'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
        if (st['uptime'] != null) ...[
          const SizedBox(height: 8),
          LiveUptime(uptime: st['uptime'].toString(), at: _stAt, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
      ]),
    );
  }

  List<Widget> _settingsTab() {
    final st = _st!;
    final sw = _settings;
    final autos = ((st['auto'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final groups = ((st['groups'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final bc = st['broadcast'] is Map ? (st['broadcast'] as Map) : null;
    Widget section(IconData icon, Color color, String title, String key) {
      final list = autos.where((a) => a['section'] == key).toList();
      if (list.isEmpty) return const SizedBox.shrink();
      return FlowSection(
        icon: icon,
        color: color,
        title: title,
        sub: onOf(list.where((a) => sw[a['key']] ?? false).length, list.length),
        child: _rows([for (final a in list) _switchRow(a['title'].toString(), a['desc'].toString(), sw[a['key']] ?? false, a['key'].toString())]),
      );
    }

    return [
      if (st['proLocked'] == true)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFFF1D6), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            const Icon(Icons.lock_rounded, color: Color(0xFF9A6700)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(tx('This bot is paused: Telegram is not in your package now. Buy a package with Telegram and it starts again by itself.'),
                  style: TextStyle(color: Color(0xFF5C4400), fontSize: 13.5, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9A6700), padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen(feature: 'tg')));
                _load(quiet: true);
              },
              child: Text(tx('Buy')),
            ),
          ]),
        ),
      _header(),
      const SizedBox(height: 14),
      FlowSection(
        icon: Icons.terminal_rounded,
        color: _tgBlue,
        title: tx('Commands on / off'),
        sub: onOf(groups.where((g) => sw[g['key']] ?? true).length, groups.length),
        child: _rows([for (final g in groups) _switchRow(g['title'].toString(), g['desc'].toString(), sw[g['key']] ?? true, g['key'].toString(), isNew: g['isNew'] == true)]),
      ),
      section(Icons.tune_rounded, const Color(0xFF1B7F5A), tx('General'), 'general'),
      section(Icons.shield_rounded, const Color(0xFF5E5CE6), tx('Group protection (all groups)'), 'protect'),
      section(Icons.notifications_active_rounded, const Color(0xFFC77700), tx('Alerts to you'), 'alerts'),
      FlowSection(
        icon: Icons.waving_hand_rounded,
        color: const Color(0xFFB03A8C),
        title: tx('Welcome and rules'),
        child: Padding(
          padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _welcome, maxLines: 3, maxLength: 1000, decoration: InputDecoration(labelText: tx('Welcome message'), helperText: tx('Use {name} and {group}'))),
          const SizedBox(height: 8),
          TextField(controller: _rules, maxLines: 4, maxLength: 2000, decoration: InputDecoration(labelText: tx('Group rules (/rules)'))),
          const SizedBox(height: 8),
          GreenButton(tx('Save texts'), busy: _busyText, onPressed: _busyText ? null : _saveTexts),
        ]),
      ),
      ),
      FlowSection(
        icon: Icons.campaign_rounded,
        color: const Color(0xFFE5484D),
        title: tx('Message everyone'),
        child: Padding(
          padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _broadcast, maxLines: 3, maxLength: 4000, decoration: InputDecoration(labelText: tx('Message'))),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'all', label: Text(tx('All'))),
              ButtonSegment(value: 'users', label: Text(tx('Users'))),
              ButtonSegment(value: 'groups', label: Text(tx('Groups'))),
            ],
            selected: {_target},
            onSelectionChanged: (s) => setState(() => _target = s.first),
          ),
          const SizedBox(height: 10),
          GreenButton(tx('Send'), busy: _busyBc, onPressed: _busyBc ? null : _sendBroadcast),
          if (bc != null && bc['total'] != null) ...[
            const SizedBox(height: 8),
            Text(
              '${tx('Last: {s} sent, {f} failed of {t}', {'s': '${bc['sent'] ?? 0}', 'f': '${bc['failed'] ?? 0}', 't': '${bc['total']}'})}${bc['running'] == true ? ' …' : ''}',
              style: TextStyle(color: VC.sub, fontSize: 12.5),
            ),
          ],
        ]),
      ),
      ),
      const SizedBox(height: 18),
      Center(child: TextButton(onPressed: _remove, style: TextButton.styleFrom(foregroundColor: VC.red), child: Text(tx('Remove this Telegram bot')))),
    ];
  }

  List<Widget> _commandsTab() {
    final groups = ((_st!['groups'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final sw = _settings;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 4, right: 4),
        child: Text(tx('Tap a command to copy it.'), style: TextStyle(color: VC.sub, fontSize: 13)),
      ),
      for (final g in groups)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(18)),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                title: Row(children: [
                  Flexible(child: Text(g['title'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                  if (g['isNew'] == true) const Padding(padding: EdgeInsets.only(left: 8), child: NewLabel()),
                  const Spacer(),
                  if (sw[g['key']] == false) Text('OFF', style: TextStyle(color: VC.red, fontSize: 11, fontWeight: FontWeight.w800)),
                ]),
                subtitle: Text(g['desc'].toString(), style: TextStyle(color: VC.sub, fontSize: 12.5)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final it in (g['items'] as List).cast<Map>())
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: it['cmd'].toString()));
                        HapticFeedback.selectionClick();
                        _toast(context, tx('Copied: {t}', {'t': '${it['cmd']}'}));
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(it['cmd'].toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              Text(it['desc'].toString(), style: TextStyle(color: VC.sub, fontSize: 12.5)),
                            ]),
                          ),
                          Icon(Icons.copy_rounded, size: 17, color: VC.green),
                        ]),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
    ];
  }

  Widget _centerMsg(String text, {String? action, VoidCallback? onTap}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const IconBubble(Icons.cloud_off_rounded, size: 64),
            const SizedBox(height: 14),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 15)),
            if (action != null) ...[const SizedBox(height: 16), OutlinedButton(onPressed: onTap, child: Text(action))],
          ]),
        ),
      );

  /// A tab of the bot: how to add one, loading, an error, or [ready].
  Widget _botTab(List<Widget> Function() ready) {
    if (_loading) return Center(child: CircularProgressIndicator(color: VC.green));
    if (!BotApi.I.tgLinked) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 28), children: [
        TelegramAddCard(embedded: true, onAdded: () => _load()),
      ]);
    }
    if (_gone) {
      return _centerMsg(tx('This Telegram bot is not linked any more.'), action: tx('Add a Telegram bot'), onTap: () async {
        await BotApi.I.clearTg();
        if (mounted) setState(() => _gone = false);
      });
    }
    if (_error != null || _st == null) return _centerMsg(_error ?? tx('Could not load.'), action: tx('Try again'), onTap: _load);
    return RefreshIndicator(onRefresh: () => _load(quiet: true), child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 28), children: ready()));
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Telegram', style: TextStyle(fontWeight: FontWeight.w800)),
              bottom: TabBar(tabs: [Tab(text: tx('Chats')), Tab(text: tx('On / off')), Tab(text: tx('Commands'))]),
            ),
            body: TabBarView(children: [const TgAccountPage(), _botTab(_settingsTab), _botTab(_commandsTab)]),
          ),
        ),
      );
}

/// Messages people sent to the BOT (they are not in the own account). Opened from the small icon on the bot's card.
class _BotInboxPage extends StatefulWidget {
  final bool enabled;
  const _BotInboxPage({required this.enabled});
  @override
  State<_BotInboxPage> createState() => _BotInboxPageState();
}

class _BotInboxPageState extends State<_BotInboxPage> {
  late bool _on = widget.enabled;

  Future<void> _enable() async {
    try {
      await BotApi.I.tgSet('chatlog', true);
      if (mounted) setState(() => _on = true);
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Messages to the bot'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
        body: _TgChatsTab(enabled: _on, onEnable: _enable),
      );
}

// =====================================================================
// Chats tab: the people and groups that talk to the bot
// =====================================================================
class _TgChatsTab extends StatefulWidget {
  final bool enabled;
  final VoidCallback onEnable;
  const _TgChatsTab({required this.enabled, required this.onEnable});
  @override
  State<_TgChatsTab> createState() => _TgChatsTabState();
}

class _TgChatsTabState extends State<_TgChatsTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _chats = [];
  bool _loading = true;
  String? _error;
  Timer? _timer;
  int _f = 0;
  Set<String> _favs = {};
  bool _readsGroups = true;
  static const _favKey = 'favChatsTg';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    ChatFavs.load(_favKey).then((v) {
      if (mounted) setState(() => _favs = v);
    });
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _TgChatsTab old) {
    super.didUpdateWidget(old);
    if (widget.enabled != old.enabled) _load(quiet: true);
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final r = await BotApi.I.tgChats();
      _chats = ((r['chats'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
      _readsGroups = r['readsGroups'] != false;
      _error = null;
    } catch (e) {
      if (!quiet) _error = _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  String _ago(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'now';
    if (d.inHours < 1) return '${d.inMinutes}m';
    if (d.inDays < 1) return '${d.inHours}h';
    return '${d.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.enabled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const IconBubble(Icons.forum_rounded, size: 64, bg: Color(0xFFD6EAF8), fg: _tgBlue),
            const SizedBox(height: 14),
            Text(tx('Chats in the app is off. Turn it on to read what people send your bot and answer from here. The server keeps the last 200 messages of each chat.'),
                textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 14.5)),
            const SizedBox(height: 16),
            SizedBox(width: 220, child: GreenButton(tx('Turn on'), onPressed: widget.onEnable)),
          ]),
        ),
      );
    }
    if (_loading) return Center(child: CircularProgressIndicator(color: VC.green));
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _load, child: Text(tx('Try again'))),
      ])));
    }
    if (_chats.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(28), child: Text(tx('No chats yet. When someone writes to your bot, the chat shows up here.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 14.5))));
    }
    bool isFav(Map<String, dynamic> c) => _favs.contains(c['id'].toString());
    final unreadN = _chats.where((c) => ((c['unread'] as num?)?.toInt() ?? 0) > 0).length;
    final groupN = _chats.where((c) => c['type'] != 'private').length;
    final filtered = _chats.where((c) => switch (_f) {
          1 => ((c['unread'] as num?)?.toInt() ?? 0) > 0,
          2 => isFav(c),
          3 => c['type'] != 'private',
          _ => true,
        }).toList();
    final shown = [...filtered.where(isFav), ...filtered.where((c) => !isFav(c))];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: FlowHero.of(_tgBlue, icon: Icons.forum_rounded, title: tx('Messages to the bot'), sub: tx('What people write to your bot.'), trailing: FlowPill('${_chats.length}')),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
        child: ChatFilterBar(selected: _f, onSelect: (i) => setState(() => _f = i), counts: [0, unreadN, _chats.where(isFav).length, groupN]),
      ),
      // Telegram gives a bot only the commands of a group until its privacy mode is turned off
      if (!_readsGroups && _chats.any((c) => c['type'] == 'group' || c['type'] == 'supergroup'))
        Container(
          margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            const Icon(Icons.info_rounded, color: _tgBlue, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(tx('To see every group message: open @BotFather, send /setprivacy, choose this bot, tap Disable. Then add the bot to the group again.'),
                  style: TextStyle(fontSize: 12.5, color: VC.sub)),
            ),
            TextButton(onPressed: () => launchUrl(Uri.parse('https://t.me/BotFather'), mode: LaunchMode.externalApplication), child: Text(tx('Open'))),
          ]),
        ),
      Expanded(
        child: shown.isEmpty
            ? Center(child: Text(tx('Nothing here.'), style: TextStyle(color: VC.sub, fontSize: 14.5)))
            : RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
        itemCount: shown.length,
        separatorBuilder: (_, __) => Divider(height: 1, indent: 72, color: VC.rowLine),
        itemBuilder: (_, i) {
          final c = shown[i];
          final title = (c['title'] ?? '').toString();
          final unread = (c['unread'] as num?)?.toInt() ?? 0;
          return ListTile(
            leading: TgAvatar(chat: c['id'].toString(), title: title, type: (c['type'] ?? 'private').toString()),
            title: Text('${isFav(c) ? '★ ' : ''}$title', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            onLongPress: () async {
              final id = c['id'].toString();
              setState(() => _favs.contains(id) ? _favs.remove(id) : _favs.add(id));
              await ChatFavs.save(_favKey, _favs);
              if (mounted) _toast(context, _favs.contains(id) ? tx('Added to favourites') : tx('Removed from favourites'));
            },
            subtitle: Text((c['last'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_ago((c['at'] as num?)?.toInt() ?? 0), style: TextStyle(fontSize: 11.5, color: VC.sub)),
              if (unread > 0)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(10)),
                  child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                ),
            ]),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TgChatPage(id: c['id'].toString(), title: title, type: (c['type'] ?? 'private').toString())));
              if (mounted) _load(quiet: true);
            },
          );
        },
      ),
    ),
      ),
    ]);
  }
}

class _TgChatPage extends StatefulWidget {
  final String id, title, type;
  const _TgChatPage({required this.id, required this.title, required this.type});
  @override
  State<_TgChatPage> createState() => _TgChatPageState();
}

class _TgChatPageState extends State<_TgChatPage> {
  List<Map<String, dynamic>> _msgs = [];
  bool _loading = true;
  String? _error;
  bool _sending = false;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final r = await BotApi.I.tgChat(widget.id);
      final list = ((r['msgs'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
      final grew = list.length != _msgs.length;
      _msgs = list;
      _error = null;
      if (mounted) {
        setState(() => _loading = false);
        if (grew) _toBottom();
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; if (!quiet) _error = _err(e); });
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final r = await BotApi.I.tgSendText(widget.id, t);
      _text.clear();
      final c = r['chat'];
      if (c is Map && c['msgs'] is List) _msgs = (c['msgs'] as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
      if (mounted) { setState(() {}); _toBottom(); }
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _sendPhoto() async {
    if (_sending) return;
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 2400, imageQuality: 82);
    if (x == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final r = await BotApi.I.tgSendPhoto(widget.id, await x.readAsBytes(), caption: _text.text.trim());
      _text.clear();
      final c = r['chat'];
      if (c is Map && c['msgs'] is List) _msgs = (c['msgs'] as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
      if (mounted) _toBottom();
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _sending = false);
  }

  String _clock(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final multi = _msgs.map((m) => m['n']).toSet().length > 2;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          TgAvatar(chat: widget.id, title: widget.title, type: widget.type, size: 38),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
        ]),
      ),
      body: Column(children: [
        Expanded(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: VC.green))
              : _error != null
                  ? Center(child: Text(_error!, style: TextStyle(color: VC.sub)))
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      itemCount: _msgs.length,
                      itemBuilder: (_, i) {
                        final m = _msgs[i];
                        final mine = m['o'] == 1;
                        return Align(
                          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                            decoration: BoxDecoration(
                              color: mine ? VC.green : VC.card,
                              borderRadius: BorderRadius.circular(16),
                              border: mine ? null : Border.all(color: VC.line),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              if (!mine && multi) Text((m['n'] ?? '').toString(), style: const TextStyle(color: _tgBlue, fontSize: 12, fontWeight: FontWeight.w700)),
                              if (m['f'] is Map) TgMedia(key: ValueKey((m['f'] as Map)['id']), f: m['f'] as Map, mine: mine, text: (m['t'] ?? '').toString()),
                              if (tgCaption(m).isNotEmpty)
                                Padding(
                                  padding: EdgeInsets.only(top: m['f'] is Map ? 6 : 0),
                                  child: SelectableText(tgCaption(m), style: TextStyle(color: mine ? Colors.white : VC.text, fontSize: 15)),
                                ),
                              const SizedBox(height: 2),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Text(_clock((m['at'] as num?)?.toInt() ?? 0), style: TextStyle(fontSize: 10.5, color: mine ? Colors.white70 : VC.sub)),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
            child: Row(children: [
              IconButton(tooltip: tx('Photo'), onPressed: _sending ? null : _sendPhoto, icon: const Icon(Icons.add_photo_alternate_rounded, color: _tgBlue)),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: tx('Reply as your bot'),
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
                onPressed: _sending ? null : _send,
                icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded, color: Colors.white),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
