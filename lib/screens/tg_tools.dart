import 'dart:async';

import 'package:flutter/material.dart';

import '../core/bot_api.dart';
import '../core/icon_grid.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'tg_account.dart';
import 'tg_chat.dart';
import 'tg_media.dart';

/// The tools of the own Telegram account for the Telegram tile on Home. [go] opens a page (or asks for a package / a login first).
List<ToolIcon> tgToolIcons(void Function(Widget page) go, {bool locked = false}) {
  ToolIcon t(String n, IconData i, Widget Function() p) => ToolIcon(tx(n), i, const Color(0xFF1F95E8), () => go(p()), locked: locked);
  return [
    t('Deleted', Icons.delete_sweep_rounded, () => const TgLogPage('deleted')),
    t('Edited', Icons.edit_note_rounded, () => const TgLogPage('edits')),
    t('View once', Icons.timer_rounded, () => const TgLogPage('once')),
    t('Ghost mode', Icons.visibility_off_rounded, () => const TgGhostPage()),
    t('Online alerts', Icons.online_prediction_rounded, () => const TgOnlinePage()),
    t('Stories', Icons.amp_stories_rounded, () => const TgStoriesPage()),
    t('Auto reply', Icons.quickreply_rounded, () => const TgAutoPage()),
    t('Word alerts', Icons.manage_search_rounded, () => const TgWordsPage()),
    t('Strangers', Icons.person_off_rounded, () => const TgStrangersPage()),
    t('Search all', Icons.search_rounded, () => const TgSearchPage()),
    t('Cleaner', Icons.cleaning_services_rounded, () => const TgCleanerPage()),
    t('My report', Icons.insights_rounded, () => const TgStatsPage()),
  ];
}

/// What every page here shares: it loads once, says what went wrong, and can be pulled down.
abstract class _Tg<T extends StatefulWidget> extends State<T> {
  Map<String, dynamic>? d;
  String err = '';
  String get what;
  Map<String, dynamic> get ask => const {};
  List<Map> get list => ((d?['list'] as List?) ?? const []).cast<Map>();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await BotApi.I.tgu(what, ask);
      if (mounted) setState(() {
        d = r;
        err = '';
      });
    } catch (e) {
      if (mounted) setState(() => err = tgErr(e));
    }
  }

  /// Sends a change; the answer is the new state of the page when [keep].
  Future<bool> put(String w, Map<String, dynamic> b, {bool keep = false}) async {
    try {
      final r = await BotApi.I.tgu(w, b);
      if (mounted && keep) setState(() => d = {...?d, ...r});
      return true;
    } catch (e) {
      if (mounted) tgToast(context, tgErr(e));
      return false;
    }
  }

  Widget page(String title, List<Widget> Function() body, {List<Widget> actions = const [], Widget? fab}) => Scaffold(
        appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)), actions: actions),
        floatingActionButton: fab,
        body: d == null
            ? Center(
                child: err.isEmpty
                    ? CircularProgressIndicator(color: VC.green)
                    : Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(err, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)), const SizedBox(height: 14), OutlinedButton(onPressed: load, child: Text(tx('Try again')))])))
            : RefreshIndicator(onRefresh: load, child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 6, 16, 96), children: body())),
      );

  Widget empty(IconData i, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 20),
        child: Column(children: [IconBubble(i, size: 76), const SizedBox(height: 16), Text(t, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 15, height: 1.4))]),
      );

  void openChat(Map x) {
    final c = '${x['c']}', n = '${x['g'] ?? ''}'.isNotEmpty ? '${x['g']}' : '${x['n']}';
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TguChatPage(id: c, title: n, type: c.startsWith('-') ? '${x['type'] ?? 'group'}' : 'private')));
  }

  Widget face(Map x, [double size = 44]) {
    final c = '${x['c']}';
    return TgAvatar(chat: c, title: '${x['g'] ?? ''}'.isNotEmpty ? '${x['g']}' : '${x['n']}', type: c.startsWith('-') ? '${x['type'] ?? 'group'}' : 'private', size: size, account: true);
  }
}

class _Box extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  const _Box({required this.child, this.padding = const EdgeInsets.all(14), this.onTap});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(color: VC.card, borderRadius: BorderRadius.circular(24), clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child))),
      );
}

class _Switch extends StatelessWidget {
  final String title, sub;
  final bool value;
  final void Function(bool) onChanged;
  const _Switch(this.title, this.sub, this.value, this.onChanged);
  @override
  Widget build(BuildContext context) => _Box(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SwitchListTile(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: sub.isEmpty ? null : Text(sub, style: TextStyle(color: VC.sub, fontSize: 13)),
          value: value,
          onChanged: onChanged,
        ),
      );
}

/// Deleted messages, old texts of edited ones, and view-once photos, videos and voices.
class TgLogPage extends StatefulWidget {
  final String tab; // deleted, edits, once
  const TgLogPage(this.tab, {super.key});
  @override
  State<TgLogPage> createState() => _TgLogPageState();
}

class _TgLogPageState extends _Tg<TgLogPage> {
  @override
  String get what => 'log';
  @override
  Map<String, dynamic> get ask => {'tab': widget.tab};

  Future<void> _clear([Map? one]) async {
    if (one == null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(backgroundColor: VC.dialog, title: Text(tx('Clear this list?')), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Clear'), style: TextStyle(color: VC.red)))]),
      );
      if (yes != true) return;
    }
    if (await put('clear', {'tab': widget.tab, if (one != null) 'id': one['id']})) load();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tab;
    return page(
      tx(t == 'deleted' ? 'Deleted messages' : t == 'edits' ? 'Edited messages' : 'View once'),
      () => [
        _Switch(tx(t == 'deleted' ? 'Keep deleted messages' : t == 'edits' ? 'Keep the old text' : 'Save view once'), '', d!['on'] == true, (v) async {
          setState(() => d!['on'] = v);
          if (!await put('plus', {'set': {t: v}})) load();
        }),
        const SizedBox(height: 4),
        if (list.isEmpty) empty(t == 'deleted' ? Icons.delete_sweep_rounded : t == 'edits' ? Icons.edit_note_rounded : Icons.timer_rounded, tx('Nothing here yet. It is kept from now on.')),
        for (final x in list)
          Dismissible(
            key: ValueKey(x['id']),
            direction: DismissDirection.endToStart,
            background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 24), child: Icon(Icons.delete_outline_rounded, color: VC.red)),
            onDismissed: (_) {
              setState(() => d!['list'] = [...list.where((y) => y != x)]);
              _clear(x);
            },
            child: _Box(
              onTap: () => openChat(x),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                face(x),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5))),
                      Text(tgWhen((x['del'] ?? x['ed'] ?? x['at']) as num?, full: true), style: TextStyle(fontSize: 11.5, color: VC.sub)),
                    ]),
                    if ('${x['g'] ?? ''}'.isNotEmpty) Text('${x['g']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.green)),
                    if (x['f'] is Map) Padding(padding: const EdgeInsets.only(top: 8), child: TgMedia(f: x['f'] as Map, mine: false, text: '${x['t']}')),
                    if (t == 'edits') ...[
                      const SizedBox(height: 5),
                      Text('${x['old']}', style: TextStyle(color: VC.red, decoration: TextDecoration.lineThrough, decorationColor: VC.red, height: 1.35)),
                      const SizedBox(height: 3),
                      Text('${x['t']}', style: const TextStyle(height: 1.35)),
                    ] else if (tgCaption({'t': x['t'], 'f': x['f'] ?? {'k': x['k']}}).isNotEmpty || x['f'] == null)
                      Padding(padding: const EdgeInsets.only(top: 4), child: Text(x['f'] == null ? '${x['t']}' : tgCaption({'t': x['t'], 'f': x['f']}), style: const TextStyle(fontSize: 15, height: 1.35))),
                  ]),
                ),
              ]),
            ),
          ),
      ],
      actions: [if (list.isNotEmpty) IconButton(tooltip: tx('Clear'), onPressed: _clear, icon: const Icon(Icons.delete_outline_rounded))],
    );
  }
}

/// Read without the two ticks, and Telegram's messages as notifications of Zonara.
class TgGhostPage extends StatefulWidget {
  const TgGhostPage({super.key});
  @override
  State<TgGhostPage> createState() => _TgGhostPageState();
}

class _TgGhostPageState extends _Tg<TgGhostPage> {
  @override
  String get what => 'plus';
  Future<void> _set(String k, bool v) async {
    setState(() => (d!['set'] as Map)[k] = v);
    if (!await put('plus', {'set': {k: v}})) load();
  }

  @override
  Widget build(BuildContext context) => page(tx('Ghost mode'), () {
        final s = d!['set'] as Map;
        return [
          empty(Icons.visibility_off_rounded, tx('Read chats here and nobody gets the read ticks. Stories are never marked as seen.')),
          _Switch(tx('Ghost mode'), '', s['ghost'] == true, (v) => _set('ghost', v)),
          _Switch(tx('Telegram notifications'), tx('New private messages, from Zonara'), s['notes'] == true, (v) => _set('notes', v)),
        ];
      });
}

/// A notification when somebody comes online, and when they were online.
class TgOnlinePage extends StatefulWidget {
  const TgOnlinePage({super.key});
  @override
  State<TgOnlinePage> createState() => _TgOnlinePageState();
}

class _TgOnlinePageState extends _Tg<TgOnlinePage> {
  Timer? _t;
  @override
  String get what => 'online';
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 15), (_) => load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _add() async {
    final c = await pickTgChat(context, people: true);
    if (c != null) await put('watch', {'chat': c['id']}, keep: true);
  }

  static int _mins(Map s) => (((((s['off'] as num?) ?? 0) > 0 ? s['off'] as num : DateTime.now().millisecondsSinceEpoch) - (s['on'] as num)) / 60000).ceil();

  @override
  Widget build(BuildContext context) => page(
        tx('Online alerts'),
        () => [
          if (list.isEmpty) empty(Icons.online_prediction_rounded, tx('Choose a person. You get a notification when they come online.')),
          for (final p in list)
            _Box(
              padding: EdgeInsets.zero,
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  leading: Stack(clipBehavior: Clip.none, children: [
                    face({'c': p['id'], 'n': p['n']}),
                    if (p['on'] == true) Positioned(right: -1, bottom: -1, child: Container(width: 14, height: 14, decoration: BoxDecoration(color: const Color(0xFF2FB86A), shape: BoxShape.circle, border: Border.all(color: VC.card, width: 2.5)))),
                  ]),
                  title: Text('${p['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(p['on'] == true ? tx('Online now') : ((p['log'] as List?) ?? const []).isEmpty ? tx('Not seen online yet') : tx('Last online {t}', {'t': tgWhen(((p['log'] as List).first as Map)['off'] as num?, full: true)}), style: TextStyle(color: p['on'] == true ? const Color(0xFF2FB86A) : VC.sub, fontSize: 13)),
                  childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  children: [
                    for (final s in ((p['log'] as List?) ?? const []).cast<Map>().take(20))
                      Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Expanded(child: Text('${tgWhen(s['on'] as num?, full: true)}  –  ${((s['off'] as num?) ?? 0) > 0 ? tgWhen(s['off'] as num?) : tx('now')}')), Text(tx('{n} min', {'n': '${_mins(s)}'}), style: TextStyle(color: VC.sub))])),
                    Row(children: [
                      Expanded(child: Text(tx('Notification'), style: const TextStyle(fontWeight: FontWeight.w600))),
                      Switch(value: p['bell'] == true, onChanged: (v) => put('watch', {'chat': p['id'], 'bell': v}, keep: true)),
                      IconButton(tooltip: tx('Remove'), onPressed: () => put('watch', {'chat': p['id'], 'off': true}, keep: true), icon: Icon(Icons.delete_outline_rounded, color: VC.red)),
                    ]),
                  ],
                ),
              ),
            ),
        ],
        fab: list.length >= 10 ? null : FloatingActionButton.extended(backgroundColor: VC.green, foregroundColor: VC.on, onPressed: d == null ? null : _add, icon: const Icon(Icons.person_add_rounded), label: Text(tx('Add a person'))),
      );
}

/// The words that ring: in every group and chat.
class TgWordsPage extends StatefulWidget {
  const TgWordsPage({super.key});
  @override
  State<TgWordsPage> createState() => _TgWordsPageState();
}

class _TgWordsPageState extends _Tg<TgWordsPage> {
  final _w = TextEditingController();
  @override
  String get what => 'words';
  @override
  void dispose() {
    _w.dispose();
    super.dispose();
  }

  List<String> get _words => ((d?['words'] as List?) ?? const []).map((e) => '$e').toList();
  Future<void> _add() async {
    final t = _w.text.trim();
    if (t.length < 2) return;
    if (await put('words', {'words': [..._words, t]}, keep: true)) _w.clear();
  }

  @override
  Widget build(BuildContext context) => page(tx('Word alerts'), () => [
        _Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: TextField(controller: _w, onSubmitted: (_) => _add(), decoration: InputDecoration(hintText: tx('A word, like your name'), filled: true, fillColor: VC.soft, isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none)))),
              const SizedBox(width: 8),
              IconButton.filled(style: IconButton.styleFrom(backgroundColor: VC.green), onPressed: _words.length >= 20 ? null : _add, icon: Icon(Icons.add_rounded, color: VC.on)),
            ]),
            if (_words.isNotEmpty) const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 4, children: [for (final w in _words) InputChip(label: Text(w), backgroundColor: VC.soft, side: BorderSide.none, onDeleted: () => put('words', {'words': _words.where((x) => x != w).toList()}, keep: true))]),
          ]),
        ),
        if (list.isEmpty) empty(Icons.manage_search_rounded, tx('You get a notification when somebody writes one of your words in any group or chat.')),
        for (final x in list)
          _Box(
            onTap: () => openChat(x),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              face(x),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text('${x['g'] ?? ''}'.isNotEmpty ? '${x['g']}' : '${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))), Text(tgWhen(x['at'] as num?), style: TextStyle(fontSize: 11.5, color: VC.sub))]),
                  Text('${'${x['g'] ?? ''}'.isNotEmpty ? '${x['n']}: ' : ''}${x['t']}', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, height: 1.35)),
                ]),
              ),
            ]),
          ),
      ]);
}

/// Answers by itself: while busy, and for words like "price".
class TgAutoPage extends StatefulWidget {
  const TgAutoPage({super.key});
  @override
  State<TgAutoPage> createState() => _TgAutoPageState();
}

class _TgAutoPageState extends _Tg<TgAutoPage> {
  final _text = TextEditingController();
  bool _busy = false, _filled = false;
  @override
  String get what => 'auto';
  Map get _a => (d!['auto'] as Map);
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await put('auto', {'auto': {..._a, 'text': _text.text.trim()}}, keep: true);
    if (mounted) setState(() => _busy = false);
    if (ok && mounted) tgToast(context, tr('saved'));
  }

  Future<void> _time(String k) async {
    final p = '${_a[k]}'.split(':');
    final t = await showTimePicker(context: context, initialTime: p.length == 2 ? TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])) : TimeOfDay(hour: k == 'from' ? 22 : 7, minute: 0));
    if (t != null) setState(() => _a[k] = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
  }

  Future<void> _rule() async {
    final w = TextEditingController(), t = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('New answer')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: w, autofocus: true, decoration: InputDecoration(labelText: tx('When somebody writes'))),
          const SizedBox(height: 10),
          TextField(controller: t, minLines: 1, maxLines: 5, decoration: InputDecoration(labelText: tx('Answer'))),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Add')))],
      ),
    );
    if (ok != true || w.text.trim().isEmpty || t.text.trim().isEmpty) return;
    setState(() => _a['rules'] = [...(_a['rules'] as List), {'w': w.text.trim(), 't': t.text.trim()}]);
    await _save();
  }

  @override
  Widget build(BuildContext context) => page(tx('Auto reply'), () {
        if (!_filled) {
          _filled = true;
          _text.text = '${_a['text'] ?? ''}';
        }
        final from = '${_a['from'] ?? ''}', to = '${_a['to'] ?? ''}', rules = ((_a['rules'] as List?) ?? const []).cast<Map>();
        return [
          _Switch(tx('I am busy'), tx('One answer to each person, in private chats'), _a['on'] == true, (v) {
            if (v && _text.text.trim().isEmpty) return tgToast(context, tx('Write your message first.'));
            setState(() => _a['on'] = v);
            _save();
          }),
          _Box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: _text, minLines: 2, maxLines: 6, maxLength: 1000, decoration: InputDecoration(hintText: tx('I am busy now, I will write later.'), counterText: '', filled: true, fillColor: VC.soft, border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => _time('from'), child: Text(from.isEmpty ? tx('From: always') : from))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () => _time('to'), child: Text(to.isEmpty ? tx('To') : to))),
                if (from.isNotEmpty || to.isNotEmpty) IconButton(tooltip: tx('Always'), onPressed: () => setState(() => _a['from'] = _a['to'] = ''), icon: const Icon(Icons.close_rounded)),
              ]),
              const SizedBox(height: 12),
              GreenButton(tr('save'), busy: _busy, onPressed: _save),
            ]),
          ),
          SectionLabel(tx('Answers to words')),
          for (final r in rules)
            _Box(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${r['w']}', style: const TextStyle(fontWeight: FontWeight.w700)), Text('${r['t']}', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub))])),
                IconButton(
                  tooltip: tx('Remove'),
                  onPressed: () {
                    setState(() => _a['rules'] = rules.where((x) => x != r).toList());
                    _save();
                  },
                  icon: Icon(Icons.delete_outline_rounded, color: VC.red),
                ),
              ]),
            ),
          if (rules.length < 20) OutlinedButton.icon(onPressed: _rule, icon: const Icon(Icons.add_rounded), label: Text(tx('New answer'))),
        ];
      });
}

/// People who are no contacts and were never written to: silent, in the archive, and here.
class TgStrangersPage extends StatefulWidget {
  const TgStrangersPage({super.key});
  @override
  State<TgStrangersPage> createState() => _TgStrangersPageState();
}

class _TgStrangersPageState extends _Tg<TgStrangersPage> {
  @override
  String get what => 'strangers';
  @override
  Widget build(BuildContext context) => page(tx('Strangers'), () => [
        _Switch(tx('Hide strangers'), tx('Their chats go to the archive, without a sound'), d!['on'] == true, (v) async {
          setState(() => d!['on'] = v);
          if (!await put('plus', {'set': {'strangers': v}})) load();
        }),
        if (list.isEmpty) empty(Icons.person_off_rounded, tx('Nobody here')),
        for (final x in list)
          _Box(
            onTap: () => openChat(x),
            child: Row(children: [
              face(x),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), Text('${x['t']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 13))])),
              IconButton(tooltip: tx('Block'), onPressed: () => put('strangers', {'chat': x['c'], 'act': 'block'}, keep: true), icon: Icon(Icons.block_rounded, color: VC.red)),
              IconButton(tooltip: tx('Allow'), onPressed: () => put('strangers', {'chat': x['c'], 'act': 'allow'}, keep: true), icon: Icon(Icons.check_circle_rounded, color: VC.green)),
            ]),
          ),
      ]);
}

/// One word through all chats, groups and channels.
class TgSearchPage extends StatefulWidget {
  const TgSearchPage({super.key});
  @override
  State<TgSearchPage> createState() => _TgSearchPageState();
}

class _TgSearchPageState extends _Tg<TgSearchPage> {
  final _q = TextEditingController();
  Timer? _t;
  bool _busy = false;
  @override
  String get what => 'search';
  @override
  Map<String, dynamic> get ask => {'q': _q.text.trim()};
  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 500), () async {
      final q = _q.text;
      setState(() => _busy = true);
      await load();
      if (mounted) setState(() => _busy = false);
      if (mounted && q != _q.text) _typed('');
    });
  }

  @override
  Widget build(BuildContext context) => page(tx('Search all'), () => [
        TextField(
          controller: _q,
          autofocus: true,
          onChanged: _typed,
          decoration: InputDecoration(
              hintText: tx('Search in all chats'),
              filled: true,
              fillColor: VC.card,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _busy ? Padding(padding: const EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green))) : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none)),
        ),
        const SizedBox(height: 12),
        if (err.isNotEmpty) Text(err, style: TextStyle(color: VC.red)),
        if (list.isEmpty && !_busy && _q.text.trim().length > 1) empty(Icons.search_off_rounded, tx('Nothing found')),
        for (final x in list)
          _Box(
            onTap: () => openChat(x),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              face(x),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))), Text(tgWhen(x['at'] as num?), style: TextStyle(fontSize: 11.5, color: VC.sub))]),
                  Text('${x['t']}', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, height: 1.35)),
                ]),
              ),
            ]),
          ),
      ]);
}

/// Stories, seen without a trace and saved with one tap.
class TgStoriesPage extends StatefulWidget {
  const TgStoriesPage({super.key});
  @override
  State<TgStoriesPage> createState() => _TgStoriesPageState();
}

class _TgStoriesPageState extends _Tg<TgStoriesPage> {
  @override
  String get what => 'stories';
  @override
  Widget build(BuildContext context) => page(tx('Stories'), () => [
        if (list.isEmpty) empty(Icons.amp_stories_rounded, tx('No stories right now')),
        for (final x in list)
          _Box(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _TgStoryPage(x))),
            child: Row(children: [
              Container(padding: const EdgeInsets.all(2.5), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: x['new'] == true ? VC.green : VC.line, width: 2.5)), child: face(x)),
              const SizedBox(width: 13),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), Text(tgWhen(x['at'] as num?, full: true), style: TextStyle(color: VC.sub, fontSize: 13))])),
              Text('${x['cnt']}', style: TextStyle(color: VC.sub, fontWeight: FontWeight.w700)),
            ]),
          ),
      ]);
}

class _TgStoryPage extends StatefulWidget {
  final Map who;
  const _TgStoryPage(this.who);
  @override
  State<_TgStoryPage> createState() => _TgStoryPageState();
}

class _TgStoryPageState extends _Tg<_TgStoryPage> {
  @override
  String get what => 'story';
  @override
  Map<String, dynamic> get ask => {'chat': widget.who['c']};
  @override
  Widget build(BuildContext context) => page('${widget.who['n']}', () => [
        if (list.isEmpty) empty(Icons.amp_stories_rounded, tx('No stories right now')),
        for (final x in list)
          _Box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: TgMedia(f: x['f'] as Map, mine: false, text: '')),
              if ('${x['t']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text('${x['t']}', style: const TextStyle(height: 1.4))),
              const SizedBox(height: 6),
              Text(tgWhen(x['at'] as num?, full: true), style: TextStyle(color: VC.sub, fontSize: 12.5)),
            ]),
          ),
      ]);
}

/// Groups and channels where nothing happens any more, and own messages in a group.
class TgCleanerPage extends StatefulWidget {
  const TgCleanerPage({super.key});
  @override
  State<TgCleanerPage> createState() => _TgCleanerPageState();
}

class _TgCleanerPageState extends _Tg<TgCleanerPage> {
  int _days = 90;
  bool _busy = false;
  final _on = <String>{};
  @override
  String get what => 'cleaner';
  @override
  Map<String, dynamic> get ask => {'days': _days};

  Future<bool> _sure(String t, String go) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(backgroundColor: VC.dialog, title: Text(t), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(go, style: TextStyle(color: VC.red)))]),
      ) ??
      false;

  Future<void> _leave() async {
    if (!await _sure(tx('Leave {n} chats?', {'n': '${_on.length}'}), tx('Leave'))) return;
    setState(() => _busy = true);
    final all = _on.toList();
    for (var i = 0; i < all.length; i += 10) {
      if (!await put('leave', {'chats': all.skip(i).take(10).toList()})) break;
      _on.removeAll(all.skip(i).take(10));
    }
    await load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _wipe() async {
    final g = await pickTgChat(context, groups: true);
    if (g == null || !mounted || !await _sure(tx('Delete all your messages in {name}?', {'name': '${g['title']}'}), tx('Delete'))) return;
    setState(() => _busy = true);
    try {
      final r = await BotApi.I.tgu('wipe', {'chat': g['id']});
      if (mounted) tgToast(context, r['more'] == true ? tx('{n} deleted. Do it again for the rest.', {'n': '${r['n']}'}) : tx('{n} deleted', {'n': '${r['n']}'}));
    } catch (e) {
      if (mounted) tgToast(context, tgErr(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => page(
        tx('Cleaner'),
        () => [
          _Box(onTap: _busy ? null : _wipe, child: Row(children: [const IconBubble(Icons.delete_sweep_rounded), const SizedBox(width: 13), Expanded(child: Text(tx('Delete my messages in a group'), style: const TextStyle(fontWeight: FontWeight.w600))), Icon(Icons.chevron_right_rounded, color: VC.chevron)])),
          SectionLabel(tx('Quiet groups and channels')),
          Wrap(spacing: 8, children: [
            for (final n in const [30, 90, 365])
              ChoiceChip(
                label: Text(tr('nDays', {'n': '$n'})),
                selected: _days == n,
                onSelected: (_) {
                  setState(() {
                    _days = n;
                    _on.clear();
                    d = null;
                  });
                  load();
                },
              ),
          ]),
          const SizedBox(height: 10),
          if (list.isEmpty) empty(Icons.cleaning_services_rounded, tx('All clean')),
          for (final x in list)
            _Box(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
              onTap: () => setState(() => _on.contains('${x['c']}') ? _on.remove('${x['c']}') : _on.add('${x['c']}')),
              child: Row(children: [
                face(x),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), Text(tx('Last message {t}', {'t': tgWhen(x['at'] as num?)}), style: TextStyle(color: VC.sub, fontSize: 13))])),
                Checkbox(value: _on.contains('${x['c']}'), activeColor: VC.green, onChanged: (_) => setState(() => _on.contains('${x['c']}') ? _on.remove('${x['c']}') : _on.add('${x['c']}'))),
              ]),
            ),
        ],
        fab: _on.isEmpty ? null : FloatingActionButton.extended(backgroundColor: VC.red, foregroundColor: Colors.black, onPressed: _busy ? null : _leave, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black)) : const Icon(Icons.logout_rounded), label: Text(tx('Leave {n}', {'n': '${_on.length}'}))),
      );
}

/// How much was written, and with whom.
class TgStatsPage extends StatefulWidget {
  const TgStatsPage({super.key});
  @override
  State<TgStatsPage> createState() => _TgStatsPageState();
}

class _TgStatsPageState extends _Tg<TgStatsPage> {
  int _days = 7;
  @override
  String get what => 'stats';
  @override
  Map<String, dynamic> get ask => {'days': _days};
  Widget _num(String t, Object? v) => Expanded(child: _Box(child: Column(children: [Text('${v ?? 0}', style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800)), Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 13))])));

  @override
  Widget build(BuildContext context) => page(tx('My report'), () {
        final top = ((d!['top'] as List?) ?? const []).cast<Map>(), days = ((d!['days'] as List?) ?? const []).cast<Map>();
        int all(Map x) => (x['s'] as num).toInt() + (x['r'] as num).toInt();
        final most = top.isEmpty ? 1 : all(top.first).clamp(1, 1 << 30), high = days.fold<int>(1, (a, x) => all(x) > a ? all(x) : a);
        return [
          Wrap(spacing: 8, children: [
            for (final n in const [1, 7, 30])
              ChoiceChip(
                label: Text(n == 1 ? tx('Today') : tr('nDays', {'n': '$n'})),
                selected: _days == n,
                onSelected: (_) {
                  setState(() => _days = n);
                  load();
                },
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [_num(tx('Sent'), d!['sent']), const SizedBox(width: 10), _num(tx('Received'), d!['got']), const SizedBox(width: 10), _num(tx('Chats'), d!['chats'])]),
          if (days.length > 1)
            _Box(
              child: SizedBox(
                height: 96,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final x in days)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Container(height: 6 + 66 * all(x) / high, decoration: BoxDecoration(gradient: VC.fillG, borderRadius: BorderRadius.circular(6))),
                          if (days.length <= 10) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${x['d']}'.split('-').last, style: TextStyle(fontSize: 11, color: VC.sub))),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
          if (top.isEmpty) empty(Icons.insights_rounded, tx('Nothing here yet. It is counted from now on.')),
          if (top.isNotEmpty) SectionLabel(tx('Most messages')),
          for (final x in top)
            _Box(
              onTap: () => openChat(x),
              child: Row(children: [
                face(x),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${x['n']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 7), ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: all(x) / most, minHeight: 6, color: VC.green, backgroundColor: VC.soft))])),
                const SizedBox(width: 14),
                Text('${all(x)}', style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
            ),
        ];
      });
}
