import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'tools_pages.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _err(Object e) => e is BotError
    ? (e.code == 'not_running' ? 'Your WhatsApp bot is not running right now.' : e.message)
    : 'Something went wrong. Try again.';

/// Manage the linked WhatsApp bot from the app: switches, command groups, texts and its chats.
class WhatsAppManagePage extends StatefulWidget {
  const WhatsAppManagePage({super.key});
  @override
  State<WhatsAppManagePage> createState() => _WhatsAppManagePageState();
}

class _WhatsAppManagePageState extends State<WhatsAppManagePage> {
  Map<String, dynamic>? _info; // /api/info: switch lists + prefix
  Map<String, dynamic>? _st; // /api/status: settings, stats, texts, uptime
  Map<String, dynamic>? _lang;
  bool _loading = true;
  String? _error;
  final Set<String> _saving = {};
  final _welcome = TextEditingController();
  final _goodbye = TextEditingController();
  final _rules = TextEditingController();
  bool _busyText = false;
  Timer? _timer;
  DateTime _stAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
    // keeps the numbers at the top fresh while the page is open
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _welcome.dispose();
    _goodbye.dispose();
    _rules.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() { _loading = true; _error = null; });
    try {
      final i = await BotApi.I.info();
      final s = await BotApi.I.status();
      if (s['status'] != 'connected' || s['settings'] is! Map) throw BotError('not_running', 'not running');
      _info = i;
      _st = s;
      _stAt = DateTime.now();
      final t = (s['texts'] as Map?) ?? const {};
      if (!quiet || _welcome.text.isEmpty) _welcome.text = (t['welcome'] ?? '').toString();
      if (!quiet || _goodbye.text.isEmpty) _goodbye.text = (t['goodbye'] ?? '').toString();
      if (!quiet || _rules.text.isEmpty) _rules.text = (t['rules'] ?? '').toString();
      _error = null;
      if (_lang == null) {
        try {
          _lang = await BotApi.I.botLanguage();
        } catch (_) {}
      }
    } catch (e) {
      if (!quiet || _st == null) _error = _err(e);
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
      final r = await BotApi.I.setSetting(key, v);
      if (mounted) setState(() => _st!['settings'] = r);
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
      await BotApi.I.waTexts(_welcome.text.trim(), _goodbye.text.trim(), _rules.text.trim());
      if (mounted) _toast(context, 'Saved');
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busyText = false);
  }

  Future<void> _pickLang() async {
    final langs = ((_lang?['langs'] as List?) ?? []).map((e) => e.toString()).toList();
    final labels = ((_lang?['labels'] as Map?) ?? {}).map((k, v) => MapEntry(k.toString(), v.toString()));
    if (langs.isEmpty) return;
    final cur = _lang?['lang']?.toString();
    final c = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: VC.bg,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 10), children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Text('Bot language', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          for (final l in langs)
            ListTile(
              title: Text(labels[l] ?? l),
              trailing: l == cur ? Icon(Icons.check_rounded, color: VC.green) : null,
              onTap: () => Navigator.pop(c, l),
            ),
        ]),
      ),
    );
    if (c == null || c == cur) return;
    try {
      await BotApi.I.setBotLanguage(c);
      if (mounted) setState(() => _lang = {...?_lang, 'lang': c});
      if (mounted) _toast(context, 'Saved');
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  // ---------- pieces ----------
  Widget _switchRow(String title, String sub, bool v, String key) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: TextStyle(fontSize: 12.5, color: VC.sub))),
            ]),
          ),
          Switch(value: v, onChanged: _saving.contains(key) ? null : (x) => _flip(key, x)),
        ]),
      );

  Widget _card(List<Widget> rows) => Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: VC.line),
            rows[i],
          ]
        ]),
      );

  Widget _stat(String label, Object? v) => Expanded(
        child: Column(children: [
          Text('${v ?? 0}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text(label, style: TextStyle(fontSize: 11.5, color: VC.sub)),
        ]),
      );

  Widget _linkRow(IconData icon, String title, String sub, String trail, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(children: [
            IconBubble(icon, size: 38, bg: VC.greenSoft, fg: VC.green),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                Text(sub, style: TextStyle(fontSize: 12.5, color: VC.sub)),
              ]),
            ),
            if (trail.isNotEmpty) Text(trail, style: TextStyle(color: VC.green, fontWeight: FontWeight.w600)),
            Icon(Icons.chevron_right_rounded, color: VC.chevron),
          ]),
        ),
      );

  Widget _header() {
    final st = _st!;
    final stats = (st['stats'] as Map?) ?? const {};
    final on = (st['status'] ?? '') == 'connected';
    final name = (st['name'] ?? '').toString();
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconBubble(Icons.chat_rounded, bg: VC.greenSoft, fg: VC.green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ZANEBOT', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              Text('+${BotApi.I.number}${name.isNotEmpty ? '  ·  $name' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 13)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: on ? VC.greenSoft : const Color(0x22C9362B), borderRadius: BorderRadius.circular(20)),
            child: Text(on ? 'Online' : 'Offline', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? VC.green : VC.red)),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          _stat('Chats', stats['chats']),
          _stat('Groups', stats['groups']),
          _stat('Commands', stats['commands']),
          _stat('Downloads', stats['downloads']),
        ]),
        if (st['uptime'] != null) ...[
          const SizedBox(height: 10),
          LiveUptime(uptime: st['uptime'].toString(), at: _stAt, style: TextStyle(color: VC.sub, fontSize: 12)),
        ],
      ]),
    );
  }

  List<Widget> _settingsTab() {
    final sw = _settings;
    final autos = ((_info?['auto'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final groups = ((_info?['groups'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final labels = (_lang?['labels'] as Map?) ?? const {};
    final curLang = _lang?['lang']?.toString();
    Widget section(String title, String key) {
      final list = autos.where((a) => (a['section'] ?? 'general') == key).toList();
      if (list.isEmpty) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 18),
        SectionLabel(title),
        _card([for (final a in list) _switchRow(a['title'].toString(), a['desc'].toString(), sw[a['key']] ?? false, a['key'].toString())]),
      ]);
    }

    return [
      _header(),
      const SizedBox(height: 14),
      _card([
        _linkRow(Icons.handyman_rounded, 'Tools', 'Busy mode, auto replies, scheduled messages, last seen and more', '', () {
          Navigator.of(context).push(smoothRoute(const ToolsPage()));
        }),
        if (_lang != null)
          _linkRow(Icons.translate_rounded, 'Bot language', 'The language of the bot menu', (labels[curLang] ?? curLang ?? '').toString(), _pickLang),
      ]),
      section('General', 'general'),
      section('Status', 'status'),
      section('Group protection (all groups)', 'protect'),
      section('Alerts to you', 'alerts'),
      const SizedBox(height: 18),
      const SectionLabel('Command groups'),
      _card([for (final g in groups) _switchRow(g['title'].toString(), g['desc'].toString(), sw[g['key']] ?? true, g['key'].toString())]),
      const SizedBox(height: 18),
      const SectionLabel('Welcome, goodbye and rules'),
      VCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _welcome, maxLines: 3, maxLength: 600, decoration: const InputDecoration(labelText: 'Welcome message', helperText: 'Use {name} and {group}')),
          const SizedBox(height: 8),
          TextField(controller: _goodbye, maxLines: 2, maxLength: 600, decoration: const InputDecoration(labelText: 'Goodbye message', helperText: 'Use {name} and {group}')),
          const SizedBox(height: 8),
          TextField(controller: _rules, maxLines: 4, maxLength: 1200, decoration: const InputDecoration(labelText: 'Group rules (.rules)')),
          const SizedBox(height: 4),
          Text('These are used in every group. A group can have its own text with .setwelcome, .setgoodbye and .setrules.',
              style: TextStyle(color: VC.sub, fontSize: 12)),
          const SizedBox(height: 10),
          GreenButton('Save texts', busy: _busyText, onPressed: _busyText ? null : _saveTexts),
        ]),
      ),
      const SizedBox(height: 18),
      const SectionLabel('Danger zone'),
      VCard(
        child: Row(children: [
          Icon(Icons.link_off_rounded, color: VC.red),
          const SizedBox(width: 12),
          Expanded(child: Text('Unlink this WhatsApp number from the bot', style: TextStyle(color: VC.sub, fontSize: 13))),
          TextButton(onPressed: _unlink, style: TextButton.styleFrom(foregroundColor: VC.red), child: Text(tr('unlink'))),
        ]),
      ),
      const SizedBox(height: 12),
    ];
  }

  Future<void> _unlink() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.card,
        title: Text(tr('unlinkQ')),
        content: Text(tr('unlinkBody')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), style: TextButton.styleFrom(foregroundColor: VC.red), child: Text(tr('unlink'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    // wait for the server: the bot is gone from the app only when it is gone there too
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: VC.card,
          content: Row(children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.green)),
            const SizedBox(width: 16),
            Expanded(child: Text(tr('unlinking'))),
          ]),
        ),
      ),
    );
    var msg = '';
    var done = false;
    try {
      final whatsapp = await BotApi.I.logout();
      done = true;
      msg = tr(whatsapp ? 'unlinkDone' : 'unlinkManual');
    } on BotError catch (e) {
      msg = '${tr('unlinkFailed')} ${e.message}';
    } catch (_) {
      msg = tr('unlinkFailed');
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // the progress dialog
    final messenger = ScaffoldMessenger.of(context);
    if (done) Navigator.of(context).pop(); // back to the Bots page, which refreshes itself
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  List<Widget> _commandsTab() {
    final groups = ((_info?['groups'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final p = (_info?['prefix'] ?? '.').toString();
    final sw = _settings;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 4, right: 4),
        child: Text('Everything your bot understands. Start a command with "$p". Turn a group off in Settings > Command groups.\nMore: ${p}menu more',
            style: TextStyle(color: VC.sub, fontSize: 13)),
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
                  Expanded(child: Text(g['title'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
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
                        _toast(context, 'Copied: ${it['cmd']}');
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
                          Icon(Icons.copy_rounded, size: 16, color: VC.sub),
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

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = Center(child: CircularProgressIndicator(color: VC.green));
    } else if (_error != null || _st == null || _info == null) {
      body = _centerMsg(_error ?? 'Could not load.', action: 'Try again', onTap: _load);
    } else {
      body = TabBarView(children: [
        RefreshIndicator(onRefresh: () => _load(quiet: true), child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: _settingsTab())),
        const ChatsPage(embedded: true),
        ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: _commandsTab()),
      ]);
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('WhatsApp bot', style: TextStyle(fontWeight: FontWeight.w800)),
          bottom: const TabBar(tabs: [Tab(text: 'Settings'), Tab(text: 'Chats'), Tab(text: 'Commands')]),
        ),
        body: body,
      ),
    );
  }
}
