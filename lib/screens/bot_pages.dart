import 'package:flutter/material.dart';

import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/theme.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Page shell: app bar, loading, error with "Try again".
class _Page extends StatelessWidget {
  final String title;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final List<Widget> children;
  final (IconData, Color, String) hero;
  const _Page({required this.title, required this.hero, required this.loading, required this.error, required this.onRetry, required this.children});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800))),
        body: loading
            ? Center(child: CircularProgressIndicator(color: VC.green))
            : error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const IconBubble(Icons.cloud_off_rounded, size: 64),
                        const SizedBox(height: 14),
                        Text(error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 15)),
                        const SizedBox(height: 16),
                        OutlinedButton(onPressed: onRetry, child: Text(tr('retry'))),
                      ]),
                    ),
                  )
                : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
                    FlowHero.of(hero.$2, icon: hero.$1, title: title, sub: hero.$3),
                    const SizedBox(height: 16),
                    ...children,
                  ]),
      );
}

String _errText(Object e) => e is BotError ? (e.code == 'not_running' ? tr('botNotRunning') : e.message) : tr('dlFailed');

/// A white card with switch rows.
class _SwitchCard extends StatelessWidget {
  final List<Widget> rows;
  const _SwitchCard(this.rows);
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: VC.line),
            rows[i],
          ]
        ]),
      );
}

Widget _switchRow(String title, String sub, bool value, ValueChanged<bool>? onChanged, {Widget? extra}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(fontSize: 13, color: VC.sub)),
              ],
            ]),
          ),
          Switch(value: value, onChanged: onChanged),
        ]),
        if (extra != null) extra,
      ]),
    );

/// Shared loader for Automatic and Commands: /api/info lists + current switches from /api/status.
mixin _SettingsPage<T extends StatefulWidget> on State<T> {
  Map<String, dynamic>? info;
  Map<String, bool> settings = {};
  bool loading = true;
  String? error;
  final Set<String> saving = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final i = await BotApi.I.info();
      final s = await BotApi.I.status();
      if (s['status'] != 'connected' || s['settings'] is! Map) throw BotError('not_running', tr('botNotRunning'));
      settings = (s['settings'] as Map).map((k, v) => MapEntry(k.toString(), v == true));
      info = i;
    } catch (e) {
      error = _errText(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> flip(String key, bool v) async {
    final old = settings[key] ?? false;
    setState(() {
      settings[key] = v;
      saving.add(key);
    });
    try {
      final s = await BotApi.I.setSetting(key, v);
      settings = s.map((k, val) => MapEntry(k, val == true));
    } catch (e) {
      settings[key] = old;
      if (mounted) _toast(context, _errText(e));
    }
    if (mounted) setState(() => saving.remove(key));
  }
}

// ======================= Automatic =======================
class AutomaticPage extends StatefulWidget {
  const AutomaticPage({super.key});
  @override
  State<AutomaticPage> createState() => _AutomaticPageState();
}

class _AutomaticPageState extends State<AutomaticPage> with _SettingsPage<AutomaticPage> {
  Map<String, dynamic>? _lang;

  @override
  Future<void> load() async {
    await super.load();
    try {
      final l = await BotApi.I.botLanguage();
      if (mounted) setState(() => _lang = l);
    } catch (_) {}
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
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Text(tr('botLanguage'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
      setState(() => _lang = {...?_lang, 'lang': c});
      if (mounted) _toast(context, tr('saved'));
    } catch (e) {
      if (mounted) _toast(context, _errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auto = ((info?['auto'] as List?) ?? []).cast<Map>();
    final labels = (_lang?['labels'] as Map?) ?? {};
    final cur = _lang?['lang']?.toString();
    return LangBuilder(
      builder: (context) => _Page(
        title: tr('automatic'),
        hero: (Icons.auto_awesome_rounded, const Color(0xFF1B8A64), tx('What the bot does by itself.')),
        loading: loading,
        error: error,
        onRetry: load,
        children: [
          if (_lang != null) ...[
            Material(
              color: VC.card,
              borderRadius: BorderRadius.circular(18),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                leading: const IconBubble(Icons.translate_rounded, size: 42),
                title: Text(tr('botLanguage'), style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(tr('botLanguageSub')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text((labels[cur] ?? cur ?? '').toString(), style: TextStyle(color: VC.green, fontWeight: FontWeight.w600)),
                  Icon(Icons.chevron_right_rounded, color: VC.chevron),
                ]),
                onTap: _pickLang,
              ),
            ),
            const SizedBox(height: 16),
          ],
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: Text(tr('autoSub'), style: TextStyle(color: VC.sub))),
          _SwitchCard([
            for (final a in auto)
              _switchRow(
                a['title'].toString(),
                a['desc'].toString(),
                settings[a['key']] ?? false,
                saving.contains(a['key']) ? null : (v) => flip(a['key'].toString(), v),
              ),
          ]),
        ],
      ),
    );
  }
}

// ======================= Commands =======================
class CommandsPage extends StatefulWidget {
  const CommandsPage({super.key});
  @override
  State<CommandsPage> createState() => _CommandsPageState();
}

class _CommandsPageState extends State<CommandsPage> with _SettingsPage<CommandsPage> {
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    final groups = ((info?['groups'] as List?) ?? []).cast<Map>();
    final p = (info?['prefix'] ?? '.').toString();
    return LangBuilder(
      builder: (context) => _Page(
        title: tr('commands'),
        hero: (Icons.terminal_rounded, const Color(0xFF3B4A6B), tx('Choose which commands people can use.')),
        loading: loading,
        error: error,
        onRetry: load,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(tr('prefixIs', {'p': p}), style: TextStyle(color: VC.sub)),
          ),
          for (final g in groups) ...[
            _group(g),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _group(Map g) {
    final key = g['key'].toString();
    final on = settings[key] ?? false;
    final open = _open.contains(key);
    final items = ((g['items'] as List?) ?? []).cast<Map>();
    return Container(
      decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(18)),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g['title'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(g['desc'].toString(), style: TextStyle(fontSize: 13, color: VC.sub)),
                ]),
              ),
              Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: VC.chevron),
              Switch(value: on, onChanged: saving.contains(key) ? null : (v) => flip(key, v)),
            ]),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(children: [
              for (final it in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(8)),
                      child: Text(it['cmd'].toString(),
                          style: TextStyle(fontFamily: 'monospace', fontSize: 13, fontWeight: FontWeight.w600, color: VC.green)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: Text(it['desc'].toString(), style: const TextStyle(fontSize: 13.5)))),
                  ]),
                ),
            ]),
          ),
      ]),
    );
  }
}

// ======================= Tools =======================
/// Busy mode + auto replies (part 'replies') or scheduled messages (part 'schedule').
class RepliesPage extends StatefulWidget {
  final String part;
  const RepliesPage({super.key, this.part = 'replies'});
  @override
  State<RepliesPage> createState() => _RepliesPageState();
}

class _RepliesPageState extends State<RepliesPage> {
  Map<String, dynamic> _t = {};
  List<String> _off = [];
  bool _loading = true;
  String? _error;
  final _busyText = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _busyText.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await BotApi.I.status();
      _off = ((s['toolsOff'] as List?) ?? []).map((e) => e.toString()).toList();
      if (s['status'] != 'connected') throw BotError('not_running', tr('botNotRunning'));
      _t = await BotApi.I.tools();
      _busyText.text = (_t['busyText'] ?? '').toString();
    } catch (e) {
      _error = _errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save(Map<String, dynamic> change, {bool toast = false}) async {
    try {
      final r = await BotApi.I.setTools(change);
      setState(() => _t = r);
      if (toast && mounted) _toast(context, tr('saved'));
    } catch (e) {
      if (mounted) _toast(context, _errText(e));
    }
  }

  bool get _repliesOff => _off.contains('replies');
  bool get _scheduleOff => _off.contains('schedule');

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => _Page(
          title: widget.part == 'schedule' ? tr('schedules') : tr('busyReplies'),
          hero: widget.part == 'schedule'
              ? (Icons.schedule_send_rounded, const Color(0xFFE07B00), tx('Write a message now, the bot sends it later.'))
              : (Icons.do_not_disturb_on_rounded, const Color(0xFF2BA24C), tx('The bot answers when you can not.')),
          loading: _loading,
          error: _error,
          onRetry: _load,
          children: widget.part == 'schedule'
              ? [if (_scheduleOff) _offCard() else _schedulesCard()]
              : [
                  SectionLabel(tr('busyMode')),
                  if (_repliesOff) _offCard() else _busyCard(),
                  const SizedBox(height: 18),
                  SectionLabel(tr('autoReplies')),
                  if (_repliesOff) _offCard() else _repliesCard(),
                ],
        ),
      );

  Widget _offCard() => VCard(
        child: Row(children: [
          const IconBubble(Icons.pause_circle_outline_rounded, size: 40),
          const SizedBox(width: 12),
          Expanded(child: Text(tr('toolOffAdmin'), style: TextStyle(color: VC.sub))),
        ]),
      );

  // ---- busy ----
  String _hm(int m) {
    final t = TimeOfDay(hour: m ~/ 60, minute: m % 60);
    return t.format(context);
  }

  Future<int?> _pickTime(int start) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: start ~/ 60, minute: start % 60));
    return t == null ? null : t.hour * 60 + t.minute;
  }

  Widget _busyCard() {
    final busy = _t['busy'] == true;
    final w = _t['busyWindow'] as Map?;
    return _SwitchCard([
      _switchRow(tr('busyMode'), tr('busySub'), busy, (v) => _save({'busy': v})),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _busyText,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: InputDecoration(labelText: tr('busyText'), hintText: tr('busyHint'), border: const OutlineInputBorder()),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: VC.green),
              onPressed: () {
                FocusScope.of(context).unfocus();
                _save({'busyText': _busyText.text.trim()}, toast: true);
              },
              child: Text(tr('save')),
            ),
          ),
        ]),
      ),
      _switchRow(tr('busyForward'), '', _t['busyForward'] != false, (v) => _save({'busyForward': v})),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('busyWindow'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(w == null ? tr('busyWindowOff') : '${_hm((w['from'] as num).toInt())} – ${_hm((w['to'] as num).toInt())}',
              style: TextStyle(fontSize: 13, color: VC.sub)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule_rounded, size: 18),
              label: Text(w == null ? tr('pickTime') : '${tr('from')} / ${tr('to')}'),
              onPressed: () async {
                final from = await _pickTime(((w?['from'] as num?) ?? 22 * 60).toInt());
                if (from == null || !mounted) return;
                final to = await _pickTime(((w?['to'] as num?) ?? 7 * 60).toInt());
                if (to == null) return;
                _save({'busyWindow': {'from': from, 'to': to}});
              },
            ),
            if (w != null) TextButton(onPressed: () => _save({'busyWindow': null}), child: Text(tr('clear'))),
          ]),
        ]),
      ),
    ]);
  }

  // ---- auto replies ----
  List<Map<String, dynamic>> get _replies => ((_t['replies'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<void> _editReply([int? index]) async {
    final cur = index == null ? null : _replies[index];
    final k = TextEditingController(text: cur?['k']?.toString() ?? '');
    final r = TextEditingController(text: cur?['r']?.toString() ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(tr('addReply')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: k, maxLength: 60, decoration: InputDecoration(labelText: tr('word'))),
          TextField(controller: r, minLines: 2, maxLines: 5, maxLength: 1000, decoration: InputDecoration(labelText: tr('replyText'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: () => Navigator.pop(c, true), child: Text(tr('save'))),
        ],
      ),
    );
    if (ok != true || k.text.trim().isEmpty || r.text.trim().isEmpty) return;
    final list = _replies;
    final item = {'k': k.text.trim(), 'r': r.text.trim()};
    if (index == null) {
      list.add(item);
    } else {
      list[index] = item;
    }
    _save({'replies': list}, toast: true);
  }

  Widget _repliesCard() {
    final list = _replies;
    return VCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('autoRepliesSub'), style: TextStyle(fontSize: 13, color: VC.sub)),
        const SizedBox(height: 6),
        if (list.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(tr('noReplies'), style: TextStyle(color: VC.sub)))
        else
          for (var i = 0; i < list.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(list[i]['k'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(list[i]['r'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _editReply(i),
              trailing: IconButton(
                icon: Icon(Icons.delete_outline_rounded, color: VC.red),
                onPressed: () => _save({'replies': list..removeAt(i)}),
              ),
            ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: () => _editReply(), icon: const Icon(Icons.add_rounded), label: Text(tr('addReply'))),
        ),
      ]),
    );
  }

  // ---- scheduled messages ----
  Future<void> _addSchedule() async {
    final to = TextEditingController();
    final text = TextEditingController();
    DateTime? at;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text(tr('addSchedule')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: to, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('toNumber'), hintText: '94711234567')),
              TextField(controller: text, minLines: 2, maxLines: 5, maxLength: 2000, decoration: InputDecoration(labelText: tr('message'))),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(at == null ? tr('pickTime') : MaterialLocalizations.of(c).formatMediumDate(at!) + '  ' + TimeOfDay.fromDateTime(at!).format(c)),
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(context: c, firstDate: now, lastDate: now.add(const Duration(days: 365)), initialDate: now);
                  if (d == null || !c.mounted) return;
                  final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 5))));
                  if (t == null) return;
                  set(() => at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
                },
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: () => Navigator.pop(c, true), child: Text(tr('add'))),
          ],
        ),
      ),
    );
    if (ok != true || at == null) return;
    try {
      final r = await BotApi.I.addSchedule(to.text, text.text.trim(), at!.millisecondsSinceEpoch);
      setState(() => _t = r);
      if (mounted) _toast(context, tr('saved'));
    } catch (e) {
      if (mounted) _toast(context, _errText(e));
    }
  }

  Widget _schedulesCard() {
    final list = ((_t['schedules'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList()
      ..sort((a, b) => ((a['at'] as num?) ?? 0).compareTo((b['at'] as num?) ?? 0));
    return VCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('schedulesSub'), style: TextStyle(fontSize: 13, color: VC.sub)),
        const SizedBox(height: 6),
        if (list.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(tr('noSchedules'), style: TextStyle(color: VC.sub)))
        else
          for (final s in list)
            Builder(builder: (context) {
              final at = DateTime.fromMillisecondsSinceEpoch(((s['at'] as num?) ?? 0).toInt());
              final when = '${MaterialLocalizations.of(context).formatMediumDate(at)}  ${TimeOfDay.fromDateTime(at).format(context)}';
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('+${s['to']}  ·  $when', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: Text(s['text'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: Icon(Icons.delete_outline_rounded, color: VC.red),
                  onPressed: () async {
                    try {
                      final r = await BotApi.I.delSchedule(s['id'].toString());
                      setState(() => _t = r);
                    } catch (e) {
                      if (mounted) _toast(this.context, _errText(e));
                    }
                  },
                ),
              );
            }),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _addSchedule, icon: const Icon(Icons.add_rounded), label: Text(tr('addSchedule'))),
        ),
      ]),
    );
  }
}
