import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import 'tools_pages.dart';

String _err(Object e) => e is BotError ? (e.code == 'not_running' ? tx('Your WhatsApp bot is not running right now.') : e.message) : tx('Something went wrong. Try again.');

/// .Cmd: the commands of the WhatsApp bot. A tap opens a card: words if it needs some, the friends, Run.
class CmdPage extends StatefulWidget {
  const CmdPage({super.key});
  @override
  State<CmdPage> createState() => _CmdPageState();
}

class _CmdPageState extends State<CmdPage> {
  static const _key = 'cmdOften';
  List<Map> _groups = const [];
  Map _on = const {};
  String _p = '.', _error = '';
  bool _ready = false;
  int _g = 0;
  Map<String, int> _often = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = '');
    try {
      final r = await Future.wait([BotApi.I.info(), BotApi.I.status()]);
      final p = await SharedPreferences.getInstance();
      try {
        _often = (jsonDecode(p.getString(_key) ?? '{}') as Map).map((k, v) => MapEntry('$k', (v as num).toInt()));
      } catch (_) {}
      _groups = ((r[0]['groups'] as List?) ?? const []).cast<Map>();
      _p = (r[0]['prefix'] ?? '.').toString();
      _on = (r[1]['settings'] as Map?) ?? const {};
      _ready = true;
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() {});
  }

  /// The ones used most here, first.
  List<Map> get _most {
    final all = [for (final g in _groups) if (_on[g['key']] != false) ...((g['items'] as List?) ?? const []).cast<Map>().where((x) => x['run'] is Map)];
    final l = [for (final x in all) if ((_often['${x['cmd']}'] ?? 0) > 0) x]..sort((a, b) => _often['${b['cmd']}']!.compareTo(_often['${a['cmd']}']!));
    return l.take(8).toList();
  }

  Future<void> _tap(Map x) async {
    if (x['run'] is! Map) {
      Clipboard.setData(ClipboardData(text: '${x['cmd']}'));
      HapticFeedback.selectionClick();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tx('Copied: {t}', {'t': '${x['cmd']}'}))));
      return;
    }
    final ran = await cardSheet<bool>(context, (_) => _RunCard(run: x['run'] as Map, prefix: _p, about: '${x['desc'] ?? ''}'));
    if (ran != true || !mounted) return;
    setState(() => _often['${x['cmd']}'] = (_often['${x['cmd']}'] ?? 0) + 1);
    (await SharedPreferences.getInstance()).setString(_key, jsonEncode(_often));
  }

  Widget _chip(String t, bool on, VoidCallback go) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: go,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 17),
              decoration: on ? BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(21)) : glass(21),
              child: Text(t, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: on ? Colors.white : VC.text)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_error.isNotEmpty) {
      body = Center(child: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 16)), const SizedBox(height: 14), FilledButton(onPressed: _load, child: Text(tx('Try again')))])));
    } else if (!_ready) {
      body = Center(child: CircularProgressIndicator(color: VC.green));
    } else {
      final g = _groups.isEmpty ? const {} : _groups[_g.clamp(0, _groups.length - 1)], off = _on[g['key']] == false;
      final items = ((g['items'] as List?) ?? const []).cast<Map>(), most = _most;
      body = ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        if (most.isNotEmpty)
          SizedBox(
            height: 50,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 4, 12, 4), children: [
              for (final x in most)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => _tap(x),
                    child: Container(alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 15), decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(21)), child: Text('${x['cmd']}'.split(' ').first, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: VC.green))),
                  ),
                ),
            ]),
          ),
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 5, 12, 5), children: [for (final (i, x) in _groups.indexed) _chip('${x['title']}', i == _g, () => setState(() => _g = i))]),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            layoutBuilder: (c, _) => c ?? const SizedBox(),
            child: Opacity(
              key: ValueKey(_g),
              opacity: off ? .5 : 1,
              child: VCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  if (off) Padding(padding: const EdgeInsets.all(14), child: Text(tx('These commands are off. Turn them on in Automatic.'), textAlign: TextAlign.center, style: TextStyle(color: VC.text))),
                  for (final (i, x) in items.indexed) ...[
                    if (i > 0) Divider(height: .6, thickness: .6, indent: 18, color: VC.rowLine),
                    InkWell(
                      onTap: off ? null : () => _tap(x),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 11, 12, 11),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${x['cmd']}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: VC.text)),
                              if ('${x['desc'] ?? ''}'.isNotEmpty) Text('${x['desc']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: VC.sub)),
                            ]),
                          ),
                          const SizedBox(width: 10),
                          if (x['run'] is Map)
                            Container(width: 36, height: 36, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 23))
                          else
                            SizedBox(width: 36, height: 36, child: Icon(Icons.copy_rounded, size: 18, color: VC.sub)),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ]);
    }
    return Scaffold(appBar: AppBar(title: const Text('.Cmd')), body: body);
  }
}

/// The card of one command: its words, who gets it, Run, and then the tick, all in the same card.
class _RunCard extends StatefulWidget {
  final Map run;
  final String prefix, about;
  const _RunCard({required this.run, required this.prefix, required this.about});
  @override
  State<_RunCard> createState() => _RunCardState();
}

class _RunCardState extends State<_RunCard> {
  static const _max = 5;
  late final _names = ((widget.run['names'] as List?) ?? const []).map((e) => '$e').toList();
  late final _hint = (widget.run['hint'] ?? '').toString();
  late String _name = _names.isEmpty ? '' : _names.first;
  final _words = TextEditingController(), _find = TextEditingController();
  List<Map>? _chats = ChatsPage.lastList;
  final _to = <String>{'me'};
  int _step = 0; // 0 = choose, 1 = on its way, 2 = done
  String _bad = '', _said = '';

  @override
  void initState() {
    super.initState();
    ChatsPage.list().then((l) {
      if (mounted) setState(() => _chats = l);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _words.dispose();
    _find.dispose();
    super.dispose();
  }

  void _pick(String j) {
    HapticFeedback.selectionClick();
    setState(() {
      _bad = '';
      if (_to.remove(j)) return;
      // the own chat is only the start: choosing a friend takes its place
      if (j != 'me' && _to.length == 1 && _to.first == 'me') _to.clear();
      if (_to.length >= _max) {
        _bad = tx('You can choose 5 chats at a time.');
      } else {
        _to.add(j);
      }
    });
  }

  Future<void> _go() async {
    if (_to.isEmpty) return setState(() => _bad = tx('Choose a chat.'));
    final w = _words.text.trim();
    FocusScope.of(context).unfocus();
    setState(() => (_step = 1, _bad = ''));
    try {
      final r = await BotApi.I.api('/api/command/run', body: {'text': '${widget.prefix}$_name${w.isEmpty ? '' : ' $w'}', 'to': _to.toList()});
      if (!mounted) return;
      // an older server knows only the own chat
      final n = (r['sent'] as List?)?.length;
      _said = n == null && !(_to.length == 1 && _to.first == 'me') ? tx('It ran in your own chat') : (n ?? 1) < _to.length ? tx('{n} of {t} sent', {'n': '$n', 't': '${_to.length}'}) : '';
      setState(() => _step = 2);
      HapticFeedback.lightImpact();
      await Future<void>.delayed(Duration(milliseconds: _said.isEmpty ? 1100 : 2200));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => (_step = 0, _bad = _err(e)));
    }
  }

  Widget _who(String j, String name, Widget face) {
    final on = _to.contains(j);
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _step == 0 ? () => _pick(j) : null,
        child: SizedBox(
          width: 74,
          child: Column(children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? VC.green : Colors.transparent, width: 2.5)), child: face),
              if (on) Positioned(right: -1, bottom: -1, child: Container(width: 22, height: 22, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle, border: Border.all(color: VC.dialog, width: 2)), child: const Icon(Icons.check_rounded, size: 14, color: Colors.white))),
            ]),
            const SizedBox(height: 5),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: VC.text)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_step == 2) {
      return Column(children: [
        TweenAnimationBuilder<double>(tween: Tween(begin: .3, end: 1), duration: const Duration(milliseconds: 450), curve: Curves.easeOutBack, builder: (_, v, c) => Transform.scale(scale: v, child: c), child: Container(width: 92, height: 92, decoration: const BoxDecoration(color: Color(0xFF25C04F), shape: BoxShape.circle), child: const Icon(Icons.check_rounded, color: Colors.white, size: 58))),
        const SizedBox(height: 16),
        SheetTitle(tx('Sent')),
        if (_said.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_said, style: TextStyle(fontSize: 16, color: VC.sub))),
        const SizedBox(height: 14),
      ]);
    }
    final q = _find.text.trim().toLowerCase();
    final chats = [for (final m in _chats ?? const <Map>[]) if (q.isEmpty || '${m['name']}'.toLowerCase().contains(q)) m];
    // the chosen ones stay in sight
    chats.sort((a, b) => (_to.contains(b['jid']) ? 1 : 0) - (_to.contains(a['jid']) ? 1 : 0));
    InputDecoration box(String hint, [IconData? i]) => InputDecoration(hintText: hint, counterText: '', filled: true, fillColor: VC.soft, prefixIcon: i == null ? null : Icon(i, size: 21, color: VC.sub), isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetTitle('${widget.prefix}$_name'),
      if (widget.about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(widget.about, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: VC.sub))),
      const SizedBox(height: 16),
      if (_names.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            for (final n in _names)
              GestureDetector(
                onTap: () => setState(() => _name = n),
                child: AnimatedContainer(duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9), decoration: BoxDecoration(color: n == _name ? VC.green : VC.soft, borderRadius: BorderRadius.circular(20)), child: Text(n, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: n == _name ? Colors.white : VC.text))),
              ),
          ]),
        ),
      if (_names.length > 1 || _hint.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14), child: TextField(controller: _words, maxLength: 400, style: TextStyle(fontSize: 17, color: VC.text), decoration: box(_hint.isEmpty ? tx('Name or words') : _hint))),
      if ((_chats?.length ?? 0) > 6) Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: _find, onChanged: (_) => setState(() {}), style: TextStyle(fontSize: 16, color: VC.text), decoration: box(tx('Search chats'), Icons.search_rounded))),
      SizedBox(
        height: 96,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          if (q.isEmpty) _who('me', tx('You'), Container(width: 56, height: 56, decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle), child: Icon(Icons.person_rounded, size: 30, color: VC.text))),
          for (final m in chats.take(40)) _who('${m['jid']}', '${m['name']}', ChatsPage.face(m, 56)),
        ]),
      ),
      if (_bad.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_bad, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VC.red))),
      BigButton(tx('Run'), _go, busy: _step == 1),
    ]);
  }
}
