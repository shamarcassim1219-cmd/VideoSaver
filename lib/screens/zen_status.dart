part of 'zen_chat.dart';

const _statusColors = [Color(0xFF1B7F5A), Color(0xFF7B5EC6), Color(0xFF2F6FD0), Color(0xFFD9713A), Color(0xFFC0487A), Color(0xFF12877F), Color(0xFF5C6B73), Color(0xFF101815)];

/// The status list, like WhatsApp: mine, new ones, looked at.
class ZenStatusTab extends StatefulWidget {
  final VoidCallback onChanged;
  const ZenStatusTab({super.key, required this.onChanged});
  @override
  State<ZenStatusTab> createState() => _ZenStatusTabState();
}

class _ZenStatusTabState extends State<ZenStatusTab> {
  static Map<String, dynamic>? _last;
  Map<String, dynamic>? _d = _last;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 12), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) _load();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await Zen.get('status');
      _last = d;
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted && _d == null) _say(context, _why(e));
    }
  }

  void _open(Widget w) => Navigator.of(context).push(smoothRoute(w)).then((_) {
        if (mounted) _load();
        widget.onChanged();
      });

  Widget _row(Map g, List<Map> groups, int i, {bool mine = false}) {
    final items = (g['items'] as List).cast<Map>();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: StatusRing(size: 52, seen: [for (final x in items) !mine && x['seen'] == true], child: ZenFace.of({...g, 'online': false}, size: 43)),
      title: Text(mine ? tx('My status') : zenName(g), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${_dayName(g['at'] as num)}, ${_time(g['at'] as num)}', style: TextStyle(fontSize: 12.5, color: VC.sub)),
      onTap: () => _open(ZenStatusViewer(groups: groups, start: i)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d, mine = d?['mine'] as Map?;
    final people = ((d?['people'] as List?) ?? const []).cast<Map>();
    final fresh = people.where((g) => ((g['new'] as num?) ?? 0) > 0).toList(), old = people.where((g) => ((g['new'] as num?) ?? 0) == 0).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Status'), style: const TextStyle(fontWeight: FontWeight.w800))),
      floatingActionButton: FloatingActionButton(backgroundColor: VC.green, foregroundColor: Colors.white, tooltip: tx('Add status'), onPressed: () => _open(const ZenStatusAdd()), child: const Icon(Icons.add_rounded)),
      body: d == null
          ? Center(child: CircularProgressIndicator(color: VC.green))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 90), children: [
                if (mine == null)
                  ListTile(
                    leading: CircleAvatar(radius: 26, backgroundColor: VC.greenSoft, child: Icon(Icons.add_rounded, color: VC.green)),
                    title: Text(tx('My status'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(tx('Tap to add status'), style: TextStyle(fontSize: 12.5, color: VC.sub)),
                    onTap: () => _open(const ZenStatusAdd()),
                  )
                else
                  _row(mine, [mine], 0, mine: true),
                if (fresh.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: SectionLabel(tx('Recent updates'))),
                for (var i = 0; i < fresh.length; i++) _row(fresh[i], fresh, i),
                if (old.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: SectionLabel(tx('Viewed updates'))),
                for (var i = 0; i < old.length; i++) _row(old[i], old, i),
              ]),
            ),
    );
  }
}

/// Status on the whole screen. Tap the right side for the next one, the left side to go back, hold to stop.
class ZenStatusViewer extends StatefulWidget {
  final List<Map> groups;
  final int start;
  const ZenStatusViewer({super.key, required this.groups, required this.start});
  @override
  State<ZenStatusViewer> createState() => _ZenStatusViewerState();
}

class _ZenStatusViewerState extends State<ZenStatusViewer> with SingleTickerProviderStateMixin {
  late final _bar = AnimationController(vsync: this, duration: const Duration(seconds: 6))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  final _reply = TextEditingController();
  final _focus = FocusNode();
  late int _g = widget.start, _i = 0;

  Map get _group => widget.groups[_g];
  List<Map> get _items => (_group['items'] as List).cast<Map>();
  Map get _s => _items[_i];
  bool get _mine => _s['views'] != null;

  @override
  void initState() {
    super.initState();
    Zen.secure(true);
    _focus.addListener(() => _focus.hasFocus ? _bar.stop() : _bar.forward());
    _show(first: true);
  }

  @override
  void dispose() {
    Zen.secure(false);
    _bar.dispose();
    _reply.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _show({bool first = false}) {
    if (first) {
      final n = _items.indexWhere((x) => x['seen'] != true);
      _i = n < 0 ? 0 : n;
    }
    if (!_mine) Zen.post('status/view', {'sid': _s['id']}).then((_) {}, onError: (_) {});
    _bar.forward(from: 0);
    if (mounted) setState(() {});
  }

  void _next() {
    if (_i < _items.length - 1) {
      _i++;
      _show();
    } else if (_g < widget.groups.length - 1) {
      _g++;
      _show(first: true);
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _back() {
    if (_i > 0) {
      _i--;
    } else if (_g > 0) {
      _g--;
      _i = 0;
    }
    _show();
  }

  Future<void> _send() async {
    final t = _reply.text.trim();
    if (t.isEmpty) return;
    try {
      await Zen.post('send', {'with': _group['id'], 'sid': _s['id'], 'text': t});
      _reply.clear();
      _focus.unfocus();
      if (mounted) _say(context, tx('Sent'));
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
  }

  Future<void> _viewers() async {
    _bar.stop();
    try {
      final d = await Zen.get('status/viewers', {'sid': '${_s['id']}'});
      if (!mounted) return;
      final l = ((d['people'] as List?) ?? const []).cast<Map>();
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: VC.dialog,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: l.isEmpty
              ? Padding(padding: const EdgeInsets.all(30), child: Text(tx('No views yet'), textAlign: TextAlign.center))
              : ListView(shrinkWrap: true, children: [
                  for (final u in l) ListTile(leading: ZenFace.of(u, size: 38), title: Text(zenName(u)), trailing: Text(_time(u['at'] as num), style: TextStyle(color: VC.sub, fontSize: 12))),
                ]),
        ),
      );
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
    if (mounted) _bar.forward();
  }

  Future<void> _delete() async {
    try {
      await Zen.post('status/delete', {'sid': _s['id']});
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s, photo = s['k'] == 'photo', text = (s['text'] ?? '').toString();
    return Scaffold(
      backgroundColor: photo ? Colors.black : _statusColors[((s['bg'] as num?)?.toInt() ?? 0) % _statusColors.length],
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(children: [
              for (var k = 0; k < _items.length; k++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: AnimatedBuilder(animation: _bar, builder: (_, __) => LinearProgressIndicator(value: k < _i ? 1 : k > _i ? 0 : _bar.value, minHeight: 2.5, color: Colors.white, backgroundColor: Colors.white30)),
                  ),
                ),
            ]),
          ),
          Row(children: [
            const BackButton(color: Colors.white),
            ZenFace.of({..._group, 'online': false}, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_mine ? tx('My status') : zenName(_group), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                Text(_time(s['at'] as num), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
            if (_mine)
              IconButton(tooltip: tx('Delete'), icon: const Icon(Icons.delete_outline_rounded, color: Colors.white), onPressed: _delete)
            else
              IconButton(tooltip: tx('Report'), icon: const Icon(Icons.flag_outlined, color: Colors.white), onPressed: () async {
                _bar.stop();
                await zenReport(context, '${_group['id']}', sid: '${s['id']}', name: '${_group['name']}');
                if (mounted) _bar.forward();
              }),
          ]),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => d.localPosition.dx < MediaQuery.sizeOf(context).width * 0.32 ? _back() : _next(),
              onLongPressStart: (_) => _bar.stop(),
              onLongPressEnd: (_) => _bar.forward(),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (photo)
                    Flexible(
                      child: CachedNetworkImage(
                        imageUrl: Zen.url('status/file', {'sid': '${s['id']}'}),
                        cacheKey: 'zens-${s['id']}',
                        httpHeaders: BotApi.I.headers,
                        placeholder: (_, __) => const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: Colors.white)),
                        errorWidget: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
                      ),
                    ),
                  if (text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(22),
                      child: ZenText(text, center: true, link: const Color(0xFFBFF3FF), style: TextStyle(color: Colors.white, fontSize: photo ? 16 : 25, fontWeight: photo ? FontWeight.w500 : FontWeight.w700, height: 1.35)),
                    ),
                ]),
              ),
            ),
          ),
          if (_mine)
            TextButton.icon(onPressed: _viewers, icon: const Icon(Icons.visibility_rounded, color: Colors.white), label: Text('${s['views']}', style: const TextStyle(color: Colors.white)))
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _reply,
                    focusNode: _focus,
                    maxLength: 500,
                    style: const TextStyle(color: Colors.white),
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(hintText: tx('Reply'), hintStyle: const TextStyle(color: Colors.white70), counterText: '', filled: true, fillColor: Colors.black26, border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none)),
                  ),
                ),
                IconButton(tooltip: tr('send'), icon: const Icon(Icons.send_rounded, color: Colors.white), onPressed: _send),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// A new status: words on a colour, or a photo with words.
class ZenStatusAdd extends StatefulWidget {
  const ZenStatusAdd({super.key});
  @override
  State<ZenStatusAdd> createState() => _ZenStatusAddState();
}

class _ZenStatusAddState extends State<ZenStatusAdd> {
  final _text = TextEditingController();
  int _bg = 0;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _post(Map<String, dynamic> b) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Zen.post('status/add', b);
      if (mounted) Navigator.of(context).pop();
      return;
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _photo() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      if (x == null || !mounted) return;
      final e = await PhotoEditor.open(context, await x.readAsBytes(), caption: _text.text.trim(), allowOnce: false);
      if (e == null || !mounted) return;
      if (e.bytes.length > 3400000) return _say(context, tr('mediaTooBig'));
      await _post({'image': base64Encode(e.bytes), 'text': e.caption.trim()});
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _statusColors[_bg],
        appBar: AppBar(
          backgroundColor: _statusColors[_bg],
          foregroundColor: Colors.white,
          actions: [
            IconButton(tooltip: tx('Colour'), icon: const Icon(Icons.palette_outlined), onPressed: () => setState(() => _bg = (_bg + 1) % _statusColors.length)),
            IconButton(tooltip: tx('Add a photo'), icon: const Icon(Icons.photo_camera_outlined), onPressed: _busy ? null : _photo),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: Colors.white,
          foregroundColor: _statusColors[_bg],
          tooltip: tr('send'),
          onPressed: _busy || _text.text.trim().isEmpty ? null : () => _post({'text': _text.text.trim(), 'bg': _bg}),
          child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Icon(Icons.send_rounded),
        ),
        body: Column(children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  maxLines: null,
                  maxLength: 500,
                  textAlign: TextAlign.center,
                  cursorColor: Colors.white,
                  style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(hintText: tx('Type a status'), hintStyle: const TextStyle(color: Colors.white60), border: InputBorder.none, counterText: ''),
                ),
              ),
            ),
          ),
          _Mentions(controller: _text, people: const {}, all: null, onPick: () => setState(() {})),
          const SizedBox(height: 80),
        ]),
      );
}
