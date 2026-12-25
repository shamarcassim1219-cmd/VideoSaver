import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'tools_pages.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _err(Object e) => e is BotError
    ? (e.code == 'not_running' ? tx('Your WhatsApp bot is not running right now.') : e.message)
    : tx('Something went wrong. Try again.');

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
      if (s['status'] != 'connected' || s['settings'] is! Map) throw BotError('not_running', tx('not running'));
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
      if (mounted) _toast(context, tx('Saved'));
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
          Padding(
            padding: EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Text(tx('Bot language'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
      if (mounted) _toast(context, tx('Saved'));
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

  Widget _card(List<Widget> rows) => Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(18)),
        child: _rows(rows),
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
    return FlowHero(
      icon: Icons.chat_rounded,
      colors: const [Color(0xFF1B8A64), Color(0xFF0B5540)],
      title: 'WhatsApp',
      sub: '+${BotApi.I.number}${name.isNotEmpty ? '  ·  $name' : ''}',
      trailing: FlowPill(on ? tx('Online') : tx('Offline'), on: on),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _stat(tx('Chats'), stats['chats']),
          _stat(tx('Groups'), stats['groups']),
          _stat(tx('Commands'), stats['commands']),
          _stat(tx('Downloads'), stats['downloads']),
        ]),
        if (st['uptime'] != null) ...[
          const SizedBox(height: 10),
          LiveUptime(uptime: st['uptime'].toString(), at: _stAt, style: const TextStyle(color: Colors.white, fontSize: 12)),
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
    Widget section(IconData icon, Color color, String title, String key) {
      final list = autos.where((a) => (a['section'] ?? 'general') == key).toList();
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
      _header(),
      const SizedBox(height: 14),
      _card([
        _linkRow(Icons.handyman_rounded, tx('Tools'), tx('Busy mode, auto replies, scheduled messages, last seen and more'), '', () {
          Navigator.of(context).push(smoothRoute(const ToolsPage()));
        }),
        if (_lang != null)
          _linkRow(Icons.translate_rounded, tx('Bot language'), tx('The language of the bot menu'), (labels[curLang] ?? curLang ?? '').toString(), _pickLang),
      ]),
      const SizedBox(height: 14),
      section(Icons.tune_rounded, const Color(0xFF1B7F5A), tx('General'), 'general'),
      section(Icons.donut_large_rounded, const Color(0xFF1C93A8), tx('Status'), 'status'),
      section(Icons.shield_rounded, const Color(0xFF5E5CE6), tx('Group protection (all groups)'), 'protect'),
      section(Icons.notifications_active_rounded, const Color(0xFFC77700), tx('Alerts to you'), 'alerts'),
      FlowSection(
        icon: Icons.terminal_rounded,
        color: const Color(0xFF0A78D6),
        title: tx('Command groups'),
        sub: onOf(groups.where((g) => sw[g['key']] ?? true).length, groups.length),
        child: _rows([for (final g in groups) _switchRow(g['title'].toString(), g['desc'].toString(), sw[g['key']] ?? true, g['key'].toString(), isNew: g['isNew'] == true)]),
      ),
      FlowSection(
        icon: Icons.waving_hand_rounded,
        color: const Color(0xFFB03A8C),
        title: tx('Welcome, goodbye and rules'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _welcome, maxLines: 3, maxLength: 600, decoration: InputDecoration(labelText: tx('Welcome message'), helperText: tx('Use {name} and {group}'))),
          const SizedBox(height: 8),
          TextField(controller: _goodbye, maxLines: 2, maxLength: 600, decoration: InputDecoration(labelText: tx('Goodbye message'), helperText: tx('Use {name} and {group}'))),
          const SizedBox(height: 8),
          TextField(controller: _rules, maxLines: 4, maxLength: 1200, decoration: InputDecoration(labelText: tx('Group rules (.rules)'))),
          const SizedBox(height: 4),
          Text(tx('These are used in every group. A group can have its own text with .setwelcome, .setgoodbye and .setrules.'),
              style: TextStyle(color: VC.sub, fontSize: 12)),
          const SizedBox(height: 10),
          GreenButton(tx('Save texts'), busy: _busyText, onPressed: _busyText ? null : _saveTexts),
        ]),
      ),
      ),
      const SizedBox(height: 18),
      SectionLabel(tx('Danger zone')),
      VCard(
        child: Row(children: [
          Icon(Icons.link_off_rounded, color: VC.red),
          const SizedBox(width: 12),
          Expanded(child: Text(tx('Unlink this WhatsApp number from the bot'), style: TextStyle(color: VC.sub, fontSize: 13))),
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
        backgroundColor: VC.dialog,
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
          backgroundColor: VC.dialog,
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

  bool _running = false;

  /// ▶: the command goes into the owner's own chat and runs there. Asks for the words first when it needs some.
  Future<void> _run(Map run, String prefix) async {
    final names = ((run['names'] as List?) ?? const []).cast<String>(), hint = (run['hint'] ?? '').toString();
    if (names.isEmpty) return;
    var text = '$prefix${names.first}';
    if (names.length > 1 || hint.isNotEmpty) {
      final c = TextEditingController();
      var name = names.first;
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
          builder: (d, set) => AlertDialog(
            title: Text('$prefix$name'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (names.length > 1)
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final n in names) ChoiceChip(label: Text(n), selected: n == name, showCheckmark: false, selectedColor: VC.green, labelStyle: TextStyle(color: n == name ? Colors.white : VC.text), onSelected: (_) => set(() => name = n)),
                ]),
              TextField(controller: c, autofocus: true, maxLength: 400, decoration: InputDecoration(hintText: hint.isEmpty ? tx('Name or words') : hint, counterText: ''), onSubmitted: (_) => Navigator.pop(d, true)),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tx('Run'))),
            ],
          ),
        ),
      );
      final words = c.text.trim();
      Future.delayed(const Duration(seconds: 1), c.dispose); // the dialog still shows it while it closes
      if (ok != true || !mounted) return;
      text = '$prefix$name${words.isEmpty ? '' : ' $words'}';
    }
    setState(() => _running = true);
    try {
      final r = await BotApi.I.api('/api/command/run', body: {'text': text});
      if (mounted) await Navigator.of(context).push(smoothRoute(ChatPage(jid: (r['jid'] ?? '').toString(), name: tx('You'))));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _running = false);
  }

  List<Widget> _commandsTab() {
    final groups = ((_info?['groups'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    final p = (_info?['prefix'] ?? '.').toString();
    final sw = _settings;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 4, right: 4),
        child: Text(tx('Everything your bot understands. Start a command with "{p}". Turn a group off in Settings > Command groups.\nMore: {p}menu more', {'p': '$p'}),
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
                          if (it['run'] is Map && sw[g['key']] != false)
                            IconButton(
                              tooltip: tx('Run'),
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.play_circle_fill_rounded, color: VC.green, size: 27),
                              onPressed: _running ? null : () => _run(it['run'] as Map, p),
                            )
                          else
                            Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.copy_rounded, size: 16, color: VC.sub)),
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
      body = _centerMsg(_error ?? tx('Could not load.'), action: tx('Try again'), onTap: _load);
    } else {
      body = TabBarView(children: [
        const ChatsPage(embedded: true),
        RefreshIndicator(onRefresh: () => _load(quiet: true), child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: _settingsTab())),
        ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: _commandsTab()),
      ]);
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tx('WhatsApp bot'), style: TextStyle(fontWeight: FontWeight.w800)),
          bottom: TabBar(tabs: [Tab(text: tx('Chats')), Tab(text: tx('Settings')), Tab(text: tx('Commands'))]),
        ),
        body: body,
      ),
    );
  }
}
