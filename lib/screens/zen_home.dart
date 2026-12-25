part of 'zen_chat.dart';

/// Chats, Status and Me, with the bar under them.
class _ZenHome extends StatefulWidget {
  final String open; // where a notification or a link wants to go
  const _ZenHome({this.open = ''});
  @override
  State<_ZenHome> createState() => _ZenHomeState();
}

class _ZenHomeState extends State<_ZenHome> with WidgetsBindingObserver {
  static Map<String, dynamic>? _last; // the list of before is there at once
  Map<String, dynamic>? _d = _last;
  Timer? _t;
  bool _asking = false, _front = true;
  String? _err;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    Zen.pushSetup();
    _t = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_front && ModalRoute.of(context)?.isCurrent == true) _load();
    });
    if (widget.open.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _goto(widget.open));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => _front = s == AppLifecycleState.resumed;

  /// 'chat:all', 'chat:<id>', 'followers', 'activity', 'zanebot' or 'u:<link id>'.
  Future<void> _goto(String to) async {
    if (!mounted) return;
    if (to == 'chat:all') return _open(const ZenRoom());
    if (to.startsWith('chat:')) {
      try {
        final d = await Zen.get('profile', {'u': to.substring(5)});
        if (mounted) _open(ZenRoom(other: (d['user'] as Map).cast<String, dynamic>()));
      } catch (e) {
        if (mounted) _say(context, _why(e));
      }
      return;
    }
    if (to.startsWith('u:')) return _open(ZenProfilePage(link: to.substring(2)));
    if (to == 'followers' || to == 'activity') return _open(ZenNewsPage(box: to));
    if (to == 'zanebot') return _open(const ZenBotPage());
  }

  Future<void> _load() async {
    if (_asking) return;
    _asking = true;
    try {
      final d = await Zen.get('list');
      _last = d;
      if (mounted) {
        setState(() {
          _d = d;
          _err = null;
        });
      }
    } catch (e) {
      if (mounted && _d == null) setState(() => _err = _why(e));
    } finally {
      _asking = false;
    }
  }

  void _open(Widget w) => Navigator.of(context).push(smoothRoute(w)).then((_) {
        if (mounted) _load();
      });

  Widget _nav() {
    final inbox = (_d?['inbox'] as Map?) ?? const {};
    int n(String k) => (((inbox[k] as Map?)?['new']) as num?)?.toInt() ?? 0;
    final pairs = ((_d?['pairs'] as List?) ?? const []).cast<Map>();
    final unread = n('followers') + n('activity') + n('zanebot') + pairs.where((p) => p['mute'] != true && ((p['new'] as num?) ?? 0) > 0).length;
    final status = (((_d?['status'] as Map?)?['people'] as List?) ?? const []).cast<Map>().where((g) => g['mute'] != true && ((g['new'] as num?) ?? 0) > 0).length;
    Widget tab(int i, IconData icon, String label, int badge) {
      final on = _tab == i;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => setState(() => _tab = i),
          child: Semantics(
            selected: on,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Badge(
                isLabelVisible: badge > 0,
                backgroundColor: VC.red,
                label: Text(badge > 99 ? '99+' : '$badge'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 3),
                  decoration: BoxDecoration(color: on ? VC.greenSoft : Colors.transparent, borderRadius: BorderRadius.circular(14)),
                  child: Icon(icon, size: 23, color: on ? VC.green : VC.sub),
                ),
              ),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? VC.green : VC.sub)),
            ]),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(30), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 70 : 28), blurRadius: 16, offset: const Offset(0, 4))]),
        child: Row(children: [
          tab(0, Icons.chat_bubble_outline_rounded, tx('Chats'), unread),
          tab(1, Icons.donut_large_rounded, tx('Status'), status),
          tab(2, Icons.person_outline_rounded, tx('Me'), 0),
        ]),
      ),
    );
  }

  Widget _count(int n, {Color? color}) => n <= 0
      ? const SizedBox.shrink()
      : Container(
          constraints: const BoxConstraints(minWidth: 21),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: color ?? VC.green, borderRadius: BorderRadius.circular(12)),
          child: Text(n > 98 ? '99+' : '$n', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
        );

  String _line(Map? m, {bool room = false}) {
    if (m == null) return tx('Say hello!');
    final who = m['me'] == true ? '${tr('you')}: ' : room ? '@${m['name']}: ' : '';
    return who + switch (m['k']) { 'photo' => tx('Photo'), 'voice' => tx('Voice message'), 'gone' => tx('Deleted'), 'hidden' => tx('Hidden'), _ => (m['text'] ?? '').toString().replaceAll('\n', ' ') };
  }

  Widget _row({required Widget face, required Widget title, required String line, required VoidCallback onTap, VoidCallback? onHold, String time = '', int badge = 0, Color? badgeColor}) => InkWell(
        onTap: onTap,
        onLongPress: onHold,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            face,
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                title,
                const SizedBox(height: 2),
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              // a long line ("47 here now" in Sinhala) wraps instead of squeezing the name away
              if (time.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 82),
                  child: Text(time, maxLines: 2, textAlign: TextAlign.end, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: VC.sub)),
                ),
              if (time.isNotEmpty) const SizedBox(height: 4),
              _count(badge, color: badgeColor),
            ]),
          ]),
        ),
      );

  Widget _title(String t, {bool tick = false, bool mute = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700))),
        if (mute) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(Icons.notifications_off_rounded, size: 15, color: VC.sub)),
        if (tick) const Padding(padding: EdgeInsets.only(left: 4), child: ZenTick(size: 16)),
      ]);

  Widget _round(IconData i, Color c) => Container(width: 48, height: 48, decoration: BoxDecoration(color: c, shape: BoxShape.circle), child: Icon(i, color: Colors.white, size: 25));

  String _newsLine(Map? last) {
    if (last == null) return '';
    final n = '@${last['name']}';
    return switch (last['k']) {
      'follow' => tx('{n} followed you', {'n': n}),
      'request' => tx('{n} wants to follow you', {'n': n}),
      'accept' => tx('{n} accepted your request', {'n': n}),
      'reply' => tx('{n} replied to you', {'n': n}),
      _ => tx('{n} mentioned you', {'n': n}),
    };
  }

  String _botLine(String? k) => switch (k) {
        'hidden' || 'warn' => '⚠ ${tx('Warning')}',
        'quiet' => tx('Quiet for 24 hours'),
        'wait' => tx('Waiting for review'),
        'out' => tx('Your account was closed'),
        _ => tx('Your account is free again'),
      };

  List<StripItem> _strip(Map d) {
    final st = (d['status'] as Map?) ?? const {}, me = (d['me'] as Map?) ?? const {};
    final mine = st['mine'] as Map?, people = ((st['people'] as List?) ?? const []).cast<Map>().where((g) => g['mute'] != true).toList();
    List<bool> seen(Map g) => [for (final x in ((g['items'] as List?) ?? const [])) (x as Map)['seen'] == true];
    void view(List<Map> groups, int i) => _open(ZenStatusViewer(groups: groups, start: i));
    return [
      StripItem(
        name: tx('My status'),
        add: true,
        seen: mine == null ? const [] : [for (final _ in (mine['items'] as List)) false],
        face: (s) => ZenFace.of({...me, 'online': false}, size: s),
        onTap: () => mine == null ? _open(const ZenStatusPick()) : view([mine], 0),
        onAdd: () => _open(const ZenStatusPick()),
      ),
      for (var i = 0; i < people.length; i++)
        StripItem(name: '${people[i]['nick'] ?? people[i]['name']}', seen: seen(people[i]), face: (s) => ZenFace.of({...people[i], 'online': false}, size: s), onTap: () => view(people, i)),
    ];
  }

  /// Hold a chat: Mute or Unmute.
  Future<void> _mute(String id, bool muted) async {
    final go = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: ListTile(
          leading: Icon(muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined, color: VC.green),
          title: Text(muted ? tx('Unmute') : tx('Mute')),
          onTap: () => Navigator.pop(s, true),
        ),
      ),
    );
    if (go == true && mounted && await zenMute(context, id, muted: muted)) _load();
  }

  Widget _chats(Map d) {
    final room = (d['room'] as Map?) ?? const {}, pairs = ((d['pairs'] as List?) ?? const []).cast<Map>(), inbox = (d['inbox'] as Map?) ?? const {};
    final count = (d['count'] as num?)?.toInt() ?? 0;
    final bot = inbox['zanebot'] as Map?, fol = (inbox['followers'] as Map?) ?? const {}, act = (inbox['activity'] as Map?) ?? const {};
    int n(Map m) => (m['new'] as num?)?.toInt() ?? 0;
    final asked = pairs.where((p) => p['req'] == true).toList(), known = pairs.where((p) => p['req'] != true).toList();
    Widget pair(Map u) => _row(
          face: ZenFace.of(u, size: 48),
          title: _title(zenName(u), mute: u['mute'] == true),
          line: _line(u['last'] as Map?),
          time: _when(u['at'] as num? ?? 0),
          badge: n(u),
          badgeColor: u['mute'] == true ? VC.sub : null,
          onHold: () => _mute('${u['id']}', u['mute'] == true),
          onTap: () => _open(ZenRoom(other: u.cast<String, dynamic>())),
        );
    return RefreshIndicator(
      onRefresh: _load,
      edgeOffset: 160,
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: StatusHeader(
            top: MediaQuery.paddingOf(context).top,
            color: const Color(0xFF0E6B52),
            gradient: const LinearGradient(colors: [Color(0xFF1FA67A), Color(0xFF0E6B52)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            text: Colors.white,
            ringOld: Colors.white54,
            ringFresh: Colors.white,
            title: const Text('Zen Chat'),
            actions: [IconButton(tooltip: tx('Search a name'), onPressed: () => _open(const _ZenPeople()), icon: const Icon(Icons.search_rounded, color: Colors.white, size: 25))],
            items: _strip(d),
          ),
        ),
        SliverList.list(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: VCard(
              padding: EdgeInsets.zero,
              child: Material(
                type: MaterialType.transparency,
                child: _row(
                  face: _round(Icons.groups_rounded, const Color(0xFF1B7F5A)),
                  title: _title(tx('Everybody'), mute: room['mute'] == true),
                  line: room['last'] == null ? tx('{n} here now', {'n': '$count'}) : _line(room['last'] as Map?, room: true),
                  time: count > 0 && room['last'] != null ? tx('{n} here now', {'n': '$count'}) : '',
                  badge: (room['new'] as num?)?.toInt() ?? 0,
                  badgeColor: room['mute'] == true ? VC.sub : null,
                  onHold: () => _mute('all', room['mute'] == true),
                  onTap: () => _open(const ZenRoom()),
                ),
              ),
            ),
          ),
          if (bot != null)
            _row(face: const _BotFace(48), title: _title('Zanebot', tick: true), line: _botLine((bot['last'] as Map?)?['k'] as String?), badge: n(bot), badgeColor: VC.red, onTap: () => _open(const ZenBotPage())),
          if (fol['last'] != null || ((inbox['requests'] as num?) ?? 0) > 0)
            _row(
              face: _round(Icons.person_add_alt_1_rounded, const Color(0xFF1D9BF0)),
              title: _title(tx('New followers')),
              line: _newsLine(fol['last'] as Map?),
              badge: n(fol),
              badgeColor: VC.red,
              onTap: () => _open(const ZenNewsPage(box: 'followers')),
            ),
          if (act['last'] != null)
            _row(
              face: _round(Icons.alternate_email_rounded, const Color(0xFFF0467A)),
              title: _title(tx('Activity')),
              line: _newsLine(act['last'] as Map?),
              badge: n(act),
              badgeColor: VC.red,
              onTap: () => _open(const ZenNewsPage(box: 'activity')),
            ),
          for (final u in known) pair(u),
          if (asked.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: SectionLabel(tx('Message requests'))),
          for (final u in asked) pair(u),
          if (pairs.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Text(tx('No private messages yet'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
          const SizedBox(height: 16),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final d = _d;
        return Scaffold(
          appBar: d == null ? AppBar(title: const Text('Zen Chat', style: TextStyle(fontWeight: FontWeight.w700))) : null,
          body: d == null
              ? Center(
                  child: _err == null
                      ? CircularProgressIndicator(color: VC.green)
                      : Padding(padding: const EdgeInsets.all(30), child: Text(_err!, textAlign: TextAlign.center)))
              : switch (_tab) {
                  1 => ZenStatusTab(onChanged: _load),
                  2 => ZenMeTab(d: d, onChanged: _load),
                  _ => _chats(d),
                },
          bottomNavigationBar: d == null ? null : _nav(),
        );
      });
}
