part of 'music_page.dart';

const _faceTones = [(Color(0xFFF2B33D), Color(0xFF3A2600)), (Color(0xFFCECBF6), Color(0xFF26215C)), (Color(0xFF9FE1CB), Color(0xFF04342C)), (Color(0xFFF5C4B3), Color(0xFF4A1B0C)), (Color(0xFFF4C0D1), Color(0xFF4B1528)), (Color(0xFFB5D9F4), Color(0xFF042C53))];

/// Photo or first letter, with a green dot for somebody who is here.
class Face extends StatelessWidget {
  final Map u;
  final double size;
  final bool dot;
  const Face(this.u, {super.key, this.size = 48, this.dot = true});
  @override
  Widget build(BuildContext context) {
    final id = '${u['id']}', name = '${u['name'] ?? '?'}', pv = (u['pv'] as num?)?.toInt() ?? 0;
    final (bg, ink) = _faceTones[id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xffff) % _faceTones.length];
    final letter = Container(color: bg, alignment: Alignment.center, child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: TextStyle(fontSize: size * .4, fontWeight: FontWeight.w800, color: ink)));
    final plan = '${u['pl'] ?? ''}';
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: PlanRing(plan: plan, size: size, turn: size >= 70, child: ClipOval(
            child: pv <= 0
                ? letter
                : CachedNetworkImage(imageUrl: Social.url('photo', {'u': id, 'v': '$pv'}), cacheKey: 'zenface-$id-$pv', httpHeaders: BotApi.I.headers, fit: BoxFit.cover, memCacheWidth: size > 60 ? 512 : 160, placeholder: (_, __) => letter, errorWidget: (_, __, ___) => letter),
          )),
        ),
        if (dot && u['online'] == true) Positioned(right: 0, bottom: 0, child: Container(width: size * .27, height: size * .27, decoration: BoxDecoration(color: const Color(0xFF2FB07C), shape: BoxShape.circle, border: Border.all(color: VC.dialog, width: 2)))),
      ]),
    );
  }
}

String _nameOf(Map u) => '${u['nick'] ?? u['name'] ?? ''}';

/// The name in the colour of the plan, and its mark.
Widget _named(Map u, TextStyle style, {double mark = 19, String? as}) {
  final pl = '${u['pl'] ?? ''}';
  return Row(mainAxisSize: MainAxisSize.min, children: [
    Flexible(child: Text(as ?? _nameOf(u), maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(color: _planInk(pl)))),
    PlanMark(pl, size: mark),
  ]);
}

/// null = the usual colour.
Color? _planInk(String pl) => switch (pl) {
      'premium' => VC.dark ? const Color(0xFFF2C76A) : const Color(0xFF8F6208),
      'pro' => VC.dark ? const Color(0xFFA9C4FF) : const Color(0xFF2F5FC0),
      _ => null,
    };

/// Shown instead of a page that needs a name or a login.
class _NeedMe extends StatefulWidget {
  final VoidCallback done;
  const _NeedMe(this.done);
  @override
  State<_NeedMe> createState() => _NeedMeState();
}

class _NeedMeState extends State<_NeedMe> {
  final _c = TextEditingController();
  Timer? _t;
  String _bad = '';
  bool _free = false, _busy = false, _adult = false;
  List<String> _others = const [];

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _typed(String v) {
    setState(() => (_free = false, _bad = '', _others = const []));
    _t?.cancel();
    if (v.trim().length < 4) return;
    _t = Timer(const Duration(milliseconds: 500), () async {
      try {
        await Social.post('join', {'name': v.trim(), 'check': true, 'adult': true});
        if (mounted && _c.text == v) setState(() => _free = true);
      } on BotError catch (e) {
        if (mounted && _c.text == v) setState(() => (_bad = tx(e.message), _others = ((e.data['names'] as List?) ?? const []).cast<String>()));
      } catch (_) {}
    });
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final d = await Social.post('join', {'name': _c.text.trim(), 'adult': _adult});
      Social.I.me = (d['me'] as Map?)?.cast<String, dynamic>();
      await Social.I.sendKey();
      widget.done();
    } catch (e) {
      if (mounted) setState(() => _bad = Social.why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!AccountApi.I.loggedIn) return Padding(padding: const EdgeInsets.only(top: 120), child: Center(child: Text(tx('Log in to Zonara first.'), style: TextStyle(color: VC.text, fontSize: 16))));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
      child: Glass(
        radius: 30,
        padding: const EdgeInsets.all(22),
        child: Column(children: [
          Container(width: 84, height: 84, decoration: BoxDecoration(color: VC.green.withAlpha(40), shape: BoxShape.circle), child: Icon(Icons.people_rounded, color: VC.green, size: 42)),
          const SizedBox(height: 14),
          Text(tx('Choose your name'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: VC.text)),
          const SizedBox(height: 16),
          TextField(
            controller: _c,
            onChanged: _typed,
            maxLength: 20,
            autocorrect: false,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]'))],
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: VC.text),
            decoration: InputDecoration(prefixText: '@ ', hintText: tx('Your name'), counterText: '', filled: true, fillColor: VC.card, suffixIcon: _free ? Icon(Icons.check_circle_rounded, color: VC.green) : null, border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none)),
          ),
          if (_bad.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_bad, style: TextStyle(color: VC.red, fontSize: 13))),
          if (_others.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, children: [for (final n in _others) ActionChip(label: Text('@$n'), onPressed: () { _c.text = n; _typed(n); })])),
          CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _adult, activeColor: VC.green, title: Text(tx('I am 18 or older'), style: TextStyle(fontSize: 14, color: VC.text)), onChanged: (v) => setState(() => _adult = v == true)),
          GreenButton(tx('Start'), busy: _busy, onPressed: _adult && _free ? _go : null),
        ]),
      ),
    );
  }
}

class _FriendsTab extends StatefulWidget {
  const _FriendsTab();
  @override
  State<_FriendsTab> createState() => _FriendsTabState();
}

class _FriendsTabState extends State<_FriendsTab> with WidgetsBindingObserver {
  List<Map> _friends = [], _jams = [], _pairs = [], _asks = [];
  final _last = <String, String>{}; // the last message of a chat, opened
  bool _ready = false, _joining = false;
  static Map? _com; // the Community; null = a server that does not know it yet
  static int _side = 0;
  String _err = '';
  Timer? _t;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Drafts.load();
    Drafts.tick.addListener(_drafted);
    _kept().then((_) {
      if (mounted) _load();
    });
    _t = Timer.periodic(const Duration(seconds: 12), (_) {
      if (mounted && TickerMode.of(context) && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _load();
    });
  }

  @override
  void dispose() {
    Drafts.tick.removeListener(_drafted);
    WidgetsBinding.instance.removeObserver(this);
    _t?.cancel();
    super.dispose();
  }

  void _drafted() => scheduleMicrotask(() {
        if (mounted) setState(() {});
      });

  /// What stood here the last time, from this phone: the tab is there at once, and the server's answer takes its place.
  Future<void> _kept() async {
    final k = await PageKeep.get('friends');
    if (k == null || !mounted || _ready) return;
    try {
      Social.I.keep((k['me'] as Map).cast<String, dynamic>());
      _com = k['com'] as Map?;
      _friends = (k['friends'] as List).cast<Map>();
      _pairs = (k['pairs'] as List).cast<Map>();
      for (final p in _pairs) {
        _last['${p['id']}'] = await wordsOf((p['last'] as Map?) ?? const {}, '${p['id']}');
      }
      if (mounted) setState(() => _ready = true);
    } catch (_) {}
  }

  Future<void> _load() async {
    final acc = AccountApi.I.email;
    try {
      if (Social.I.me == null || Social.I.old) await Social.I.who();
      if (Social.I.me == null) {
        if (mounted) setState(() => (_ready = true, _err = ''));
        return;
      }
      final r = await Future.wait([
        Social.music('friends'), Social.music('jams'), Social.get('list'), Social.get('news', {'box': 'followers'}),
        Social.music('community').catchError((Object e) => e is BotError && e.code == 'not_found' ? <String, dynamic>{} : throw e),
      ]);
      _com = r[4]['channels'] is List ? r[4] : null;
      _friends = ((r[0]['friends'] as List?) ?? const []).cast<Map>();
      _jams = ((r[1]['jams'] as List?) ?? const []).cast<Map>();
      _pairs = ((r[2]['pairs'] as List?) ?? const []).cast<Map>();
      _asks = [for (final x in ((r[3]['items'] as List?) ?? const []).cast<Map>()) if (x['k'] == 'request') x];
      final mine = _forMe, all = ((_com?['channels'] as List?) ?? const []).cast<Map>();
      Social.I.unread.value = mine > 0 ? mine : all.any((c) => ((c['new'] as num?) ?? 0) > 0) ? -1 : 0;
      for (final p in _pairs) {
        final m = (p['last'] as Map?) ?? const {};
        _last['${p['id']}'] = await wordsOf(m, '${p['id']}');
      }
      _err = '';
      PageKeep.put('friends', {'me': {...?Social.I.me}, 'com': _com, 'friends': _friends, 'pairs': _pairs}, acc: acc);
    } catch (e) {
      _err = Social.why(e);
    }
    if (mounted) setState(() => _ready = true);
  }

  int get _forMe => _pairs.fold<int>(0, (a, p) => a + ((p['new'] as num?)?.toInt() ?? 0)) + _asks.length;

  Future<void> _join() async {
    if (_joining) return;
    final member = _com?['member'] == true;
    if (member) {
      final ok = await showModalBottomSheet<bool>(context: context, backgroundColor: VC.dialog, showDragHandle: true, builder: (s) => SafeArea(child: ListTile(leading: Icon(Icons.logout_rounded, color: VC.red), title: Text(tx('Leave the Community'), style: TextStyle(color: VC.red)), onTap: () => Navigator.pop(s, true))));
      if (ok != true) return;
    }
    setState(() => _joining = true);
    try {
      _com = await Social.musicPost(member ? 'community/leave' : 'community/join', {});
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
    if (mounted) setState(() => _joining = false);
  }

  /// The Community: the card, a Jam that goes on, the channels.
  List<Widget> _community(BuildContext context, Map com) => [
        Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0), child: _ComCard(com, busy: _joining, join: _join, members: () => _go(const MembersPage()))),
        if (_jams.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: _jam(_jams.first)),
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: _ChanList(((com['channels'] as List?) ?? const []).cast<Map>(), (id) => _go(ChannelPage(id)))),
      ];

  Widget _jam(Map j) => _JamCard('${j['title']}', tx('{n} listening', {'n': '${j['count']}'}), ((j['people'] as List?) ?? const []).cast<Map>(), j['mine'] == true ? tx('Open') : tx('Join'), () async {
        try {
          if (j['mine'] != true || !Jam.I.on) await Jam.I.join(jam: '${j['id']}');
          if (mounted) _go(const JamPage());
        } catch (e) {
          if (mounted) _say(context, Social.why(e));
        }
      });

  Future<void> _go(Widget w) async {
    await Navigator.of(context).push(smoothRoute(w));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = Social.I.me, com = _com, live = _friends.where((f) => f['song'] is Map).toList();
    return RefreshIndicator(
      color: VC.green,
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.only(bottom: _under(context, nav: true)), children: [
        _TabHead(tx('Community'), me == null ? null : Row(mainAxisSize: MainAxisSize.min, children: [_Round(Icons.person_add_alt_1_rounded, tx('Find people'), () => _go(const FindPeople()), color: VC.green, size: 22), const SizedBox(width: 8), GestureDetector(onTap: () => _go(PersonPage('${me['id']}')), child: Face(me, size: 46, dot: false))])),
        if (!_ready)
          const _Wait(height: 260)
        else if (_err.isNotEmpty && _pairs.isEmpty && _friends.isEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(30, 90, 30, 0), child: Column(children: [Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.text, fontSize: 15)), const SizedBox(height: 14), FilledButton(onPressed: _load, child: Text(tx('Try again')))]))
        else if (me == null)
          _NeedMe(_load)
        else if (com != null) ...[
          _Sides(_side, _forMe, (i) => setState(() => _side = i)),
          if (_side == 0) ..._community(context, com),
        ],
        if (_ready && me != null && !(_err.isNotEmpty && _pairs.isEmpty && _friends.isEmpty) && (com == null || _side == 1)) ...[
          for (final a in _asks) _ask1(a),
          if (live.isNotEmpty) ...[
            _titleRow(tx('Listening now')),
            SizedBox(
              height: 178,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                for (final f in live)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: 152,
                      child: Builder(builder: (_) {
                        final s = Song.of(f['song'] as Map);
                        return Glass(radius: 26, onTap: () => _go(PersonPage('${f['id']}')), padding: const EdgeInsets.all(11), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Face(f, size: 30, dot: false), const SizedBox(width: 8), Expanded(child: Text(_nameOf(f), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: VC.text)))]), const SizedBox(height: 9), Cover(s, size: 130, height: 82, radius: 17, px: 302), const SizedBox(height: 8), Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: VC.text))]));
                      }),
                    ),
                  ),
              ]),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(children: [
              for (final j in _jams)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _jam(j),
                ),
              if (!_jams.any((j) => j['mine'] == true)) _JamCard(tx('Start a Jam'), tx('Listen together'), const [], tx('Start'), () => startJam(context)),
            ]),
          ),
          _titleRow(tx('Chats')),
          if (_pairs.isEmpty && _friends.isEmpty)
            Padding(padding: const EdgeInsets.all(20), child: Center(child: TextButton.icon(onPressed: () => _go(const FindPeople()), icon: const Icon(Icons.person_search_rounded), label: Text(tx('Find people')))))
          else ...[
            for (final p in _pairs) _row(p, _last['${p['id']}'] ?? '', (p['new'] as num?)?.toInt() ?? 0),
            for (final f in _friends)
              if (!_pairs.any((p) => p['id'] == f['id'])) _row(f, f['follows'] == true && f['back'] == true ? tx('Friends') : f['follows'] == true ? tx('You follow') : tx('Follows you'), 0),
          ],
        ],
      ]),
    );
  }

  Widget _row(Map u, String line, int n) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 1),
        leading: Face(u, size: 50),
        title: _named(u, TextStyle(fontWeight: FontWeight.w700, color: VC.text)),
        subtitle: Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: n > 0 ? VC.text : VC.sub, fontWeight: n > 0 ? FontWeight.w600 : null)),
        trailing: n > 0 ? _Count(n) : null,
        onTap: () => _go(FriendChat(u.cast<String, dynamic>())),
      );

  Widget _ask1(Map a) {
    final u = (a['user'] as Map?) ?? const {};
    Future<void> say(bool ok) async {
      try {
        await Social.post('answer', {'user': u['id'], 'ok': ok});
      } catch (_) {}
      _load();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Glass(radius: 24, padding: const EdgeInsets.all(12), child: Row(children: [Face(u, size: 44), const SizedBox(width: 12), Expanded(child: Text(tx('{n} wants to follow you', {'n': '@${u['name']}'}), style: TextStyle(fontWeight: FontWeight.w600, color: VC.text))), _Round(Icons.close_rounded, tx('No'), () => say(false), bare: true, color: VC.sub), _Round(Icons.check_circle_rounded, tx('Yes'), () => say(true), bare: true, color: VC.green, size: 30)])),
    );
  }
}

class _JamCard extends StatelessWidget {
  final String a, b, go;
  final List<Map> people;
  final VoidCallback onTap;
  const _JamCard(this.a, this.b, this.people, this.go, this.onTap);
  @override
  Widget build(BuildContext context) => Material(
        color: VC.green,
        borderRadius: BorderRadius.circular(28),
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              if (people.isEmpty) Icon(Icons.headphones_rounded, color: VC.on, size: 34) else SizedBox(width: 40.0 + 24 * (people.length - 1), height: 40, child: Stack(children: [for (final (i, p) in people.indexed) Positioned(left: i * 24.0, child: Face(p, size: 40, dot: false))])),
              const SizedBox(width: 13),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.on, fontSize: 19, fontWeight: FontWeight.w600)), Text(b, style: TextStyle(color: VC.on.withAlpha(190), fontSize: 16))])),
              Text(go, style: TextStyle(color: VC.on, fontSize: 17, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

Future<void> startJam(BuildContext context) async {
  final m = Music.I, n = m.now;
  final how = await showModalBottomSheet<int>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    builder: (s) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: Icon(Icons.group_rounded, color: VC.green), title: Text(tx('Friends can join'), style: TextStyle(color: VC.text)), onTap: () => Navigator.pop(s, 0)),
        ListTile(leading: Icon(Icons.public_rounded, color: VC.green), title: Text(tx('Everybody can join'), style: TextStyle(color: VC.text)), onTap: () => Navigator.pop(s, 3)),
        ListTile(leading: Icon(Icons.lock_rounded, color: VC.green), title: Text(tx('Only with a code'), style: TextStyle(color: VC.text)), onTap: () => Navigator.pop(s, 1)),
        ListTile(leading: Icon(Icons.pin_rounded, color: VC.green), title: Text(tx('I have a code'), style: TextStyle(color: VC.text)), onTap: () => Navigator.pop(s, 2)),
      ]),
    ),
  );
  if (how == null || !context.mounted) return;
  try {
    if (how == 2) {
      final c = await _ask(context, tx('Jam code'), hint: '123456', max: 6, type: TextInputType.number);
      if (c == null || c.length != 6) return;
      await Jam.I.join(code: c);
    } else {
      await Jam.I.start(n == null ? const [] : m.queue.sublist(m.at).take(30).toList(), pos: m.pos.value, open: how != 1, all: how == 3);
    }
    if (context.mounted) _open(context, const JamPage());
  } catch (e) {
    if (context.mounted) _say(context, Social.why(e));
  }
}

class FindPeople extends StatefulWidget {
  const FindPeople({super.key});
  @override
  State<FindPeople> createState() => _FindPeopleState();
}

class _FindPeopleState extends State<FindPeople> {
  final _c = TextEditingController();
  Timer? _t;
  List<Map>? _l;

  @override
  void initState() {
    super.initState();
    _get();
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> _get() async {
    final q = _c.text;
    try {
      final d = await Social.get('people', {'q': q});
      if (mounted && q == _c.text) setState(() => _l = ((d['people'] as List?) ?? const []).cast<Map>());
    } catch (e) {
      if (mounted) {
        setState(() => _l ??= const []);
        _say(context, Social.why(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Shell((context) => Column(children: [
        _BackHead(tx('Find people')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Glass(radius: 26, padding: const EdgeInsets.symmetric(horizontal: 16), child: TextField(controller: _c, autocorrect: false, style: TextStyle(color: VC.text), onChanged: (_) { _t?.cancel(); _t = Timer(const Duration(milliseconds: 350), _get); }, decoration: InputDecoration(icon: Icon(Icons.search_rounded, color: VC.green), hintText: tx('Search a name'), border: InputBorder.none)))),
        Expanded(
          child: _l == null
              ? const _Wait(height: 200)
              : _l!.isEmpty
                  ? Center(child: Text(_c.text.isEmpty ? tx('Search a name') : tx('Nobody has this name.'), style: TextStyle(color: VC.sub)))
                  : ListView(padding: EdgeInsets.only(top: 8, bottom: _under(context)), children: [for (final u in _l!) ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 20), leading: Face(u), title: Text('@${u['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)), onTap: () => _open(context, PersonPage('${u['id']}')))]),
        ),
      ]));
}

const _reasons = [('spam', 'Spam'), ('rude', 'Rude'), ('hate', 'Hate'), ('sexual', 'Sexual things'), ('fake', 'Pretends to be somebody'), ('scam', 'A scam'), ('selfharm', 'Hurts themselves'), ('child', 'Somebody under 18 is in danger'), ('other', 'Something else')];

/// [said]: a locked message is opened only here, by the one who reports it, and only this one goes to the team.
Future<bool> reportPerson(BuildContext context, String user, String name, {String? mid, String? said}) async {
  var why = 'spam', block = true;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (s) => StatefulBuilder(
      builder: (s, set) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx('Report {n}', {'n': '@$name'}), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: VC.text)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 2, children: [for (final (k, t) in _reasons) ChoiceChip(label: Text(tx(t)), selected: why == k, showCheckmark: false, selectedColor: VC.green, labelStyle: TextStyle(color: why == k ? VC.on : VC.text), onSelected: (_) => set(() => why = k))]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tx('Block this user'), style: TextStyle(color: VC.text)), value: block, onChanged: (v) => set(() => block = v)),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red, foregroundColor: _white, minimumSize: const Size.fromHeight(50)), onPressed: () => Navigator.pop(s, true), child: Text(tx('Send report'))),
          ]),
        ),
      ),
    ),
  );
  if (ok != true) return false;
  try {
    await Social.post('report', {'user': user, 'why': why, if (mid != null) 'mid': mid, if (said != null) 'said': said});
    if (block) {
      await Social.post('block', {'user': user});
      dropCommunity();
    }
    if (context.mounted) _say(context, tx('Report sent'));
    return block;
  } catch (e) {
    if (context.mounted) _say(context, Social.why(e));
    return false;
  }
}

/// A person, or this person's own page.
class PersonPage extends StatefulWidget {
  final String id;
  const PersonPage(this.id, {super.key});
  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  Map<String, dynamic>? _p, _m;
  String _err = '';
  bool _busy = false;
  bool get _own => widget.id == '${Social.I.me?['id']}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([Social.get('profile', {'u': widget.id}), Social.music('person', {'u': widget.id})]);
      if (mounted) setState(() => (_p = r[0], _m = r[1], _err = ''));
    } catch (e) {
      if (mounted) setState(() => _err = Social.why(e));
    }
  }

  Future<void> _do(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      await _load();
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _photo() async {
    try {
      if (await changeMyPhoto(context, busy: (b) => mounted ? setState(() => _busy = b) : null)) await _load();
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
  }

  @override
  Widget build(BuildContext context) => _Shell((context) {
        final p = _p, u = (p?['user'] as Map?)?.cast<String, dynamic>();
        if (p == null || u == null) return Column(children: [const _BackHead(''), if (_err.isEmpty) const _Wait(height: 260) else Padding(padding: const EdgeInsets.all(40), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.text)))]);
        final mine = (_m?['mine'] as Map?)?['song'] is Map ? Song.of((_m!['mine'] as Map)['song'] as Map) : null;
        final song = _m?['song'] is Map ? Song.of(_m!['song'] as Map) : null, rank = (_m?['rank'] as num?)?.toInt() ?? 0, min = ((_m?['ms'] as num?)?.toInt() ?? 0) ~/ 60000;
        Widget stat(String a, String b) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: Glass(radius: 22, padding: const EdgeInsets.symmetric(vertical: 13), child: Column(children: [Text(a, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: VC.text)), Text(b, style: TextStyle(fontSize: 12.5, color: VC.sub))]))));
        Widget big(String t, Color bg, Color ink, VoidCallback f) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: Material(color: bg, borderRadius: BorderRadius.circular(26), child: InkWell(borderRadius: BorderRadius.circular(26), onTap: _busy ? null : f, child: SizedBox(height: 52, child: Center(child: Text(t, style: TextStyle(color: ink, fontSize: 15.5, fontWeight: FontWeight.w800))))))));
        final follows = p['isFollowing'] == true, asked = p['requested'] == true;
        return ListView(padding: EdgeInsets.only(bottom: _under(context)), children: [
          _BackHead('', end: [
            PopupMenuButton<int>(
              icon: Icon(Icons.more_vert_rounded, color: VC.text),
              color: VC.dialog,
              onSelected: (v) async {
                if (v == 0) {
                  const MethodChannel('zane/media').invokeMethod('shareText', {'text': 'https://bot.zanebot.online/u/${p['link']}'}).catchError((_) => null);
                } else if (v == 1) {
                  await _do(() => Social.post('block', {'user': widget.id, 'on': p['blocked'] != true}));
                  dropCommunity();
                } else if (v == 2) {
                  await reportPerson(context, widget.id, '${u['name']}');
                  _load();
                } else if (v == 3) {
                  final n = await _ask(context, tx('Your name'), start: '${u['name']}', max: 20);
                  if (n != null && n.isNotEmpty) await _do(() async => Social.I.me = {...?Social.I.me, ...?((await Social.post('join', {'name': n}))['me'] as Map?)?.cast<String, dynamic>()});
                } else if (v == 4) {
                  await _do(() => Social.post('settings', {'priv': p['priv'] != true}));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 0, child: Text(tx('Share profile'))),
                if (_own) PopupMenuItem(value: 3, child: Text(tx('Change the name'))),
                if (_own) PopupMenuItem(value: 4, child: Text(p['priv'] == true ? tx('Make it public') : tx('Make it private'))),
                if (!_own) PopupMenuItem(value: 1, child: Text(p['blocked'] == true ? tx('Unblock') : tx('Block'))),
                if (!_own) PopupMenuItem(value: 2, child: Text(tx('Report'), style: TextStyle(color: VC.red))),
              ],
            ),
          ]),
          Center(
            child: GestureDetector(
              onTap: _own ? _photo : null,
              child: Stack(clipBehavior: Clip.none, children: [Face(u, size: 108), if (_own) Positioned(right: 0, bottom: 0, child: Container(padding: EdgeInsets.all(8), decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: Icon(Icons.photo_camera_rounded, color: VC.on, size: 18)))]),
            ),
          ),
          SizedBox(height: '${u['pl'] ?? ''}'.isEmpty ? 10 : 18),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [Flexible(child: Text('@${u['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: _planInk('${u['pl'] ?? ''}') ?? VC.text))), if (p['priv'] == true) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.lock_rounded, size: 18, color: VC.sub))]),
          if ('${u['pl'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 9), child: Center(child: PlanBadge(premium: u['pl'] == 'premium', size: 28))),
          if (rank > 0) Center(child: Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), decoration: BoxDecoration(color: const Color(0xFFF2B33D), borderRadius: BorderRadius.circular(16)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.emoji_events_rounded, size: 17, color: Color(0xFF3A2600)), const SizedBox(width: 6), Text(tx('Rank {n}', {'n': '$rank'}), style: const TextStyle(color: Color(0xFF3A2600), fontWeight: FontWeight.w800))]))),
          Padding(padding: const EdgeInsets.fromLTRB(13, 18, 13, 0), child: Row(children: [stat('$min', tx('min this week')), stat('${p['followers'] ?? 0}', tx('Followers')), stat('${p['following'] ?? 0}', tx('Following'))])),
          if (!_own && p['blocked'] != true)
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 14, 13, 0),
              child: Row(children: [
                big(follows ? tx('Following') : asked ? tx('Requested') : tx('Follow'), follows || asked ? VC.card : VC.green, follows || asked ? VC.text : VC.on, () => _do(() => Social.post('follow', {'user': widget.id, 'on': !(follows || asked)}))),
                big(tx('Message'), VC.soft, VC.text, () => _open(context, FriendChat(u))),
              ]),
            ),
          if (mine != null || _own) ...[
            _titleRow(tx('Profile song')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Glass(
                radius: 26,
                onTap: () async {
                  if (mine == null) {
                    final n = Music.I.now;
                    if (n == null || n.isLocal) return _say(context, tx('Play a song first, then tap here.'));
                    await _onProfile(context, n);
                    return _load();
                  }
                  await Music.I.play([mine]);
                  final at = (_m?['mine'] as Map?)?['at'] as num? ?? 0;
                  if (at > 0) await Music.I.seek(at.toInt());
                },
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  if (mine == null) Container(width: 60, height: 60, decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(17)), child: Icon(Icons.add_rounded, color: VC.text)) else Cover(mine, size: 60, radius: 17),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(mine?.title ?? tx('Use the song that plays now'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: VC.text)),
                      if (mine != null) Text(mine.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub)),
                    ]),
                  ),
                  if (mine != null && _own)
                    IconButton(
                      tooltip: tx('Delete'),
                      icon: Icon(Icons.close_rounded, color: VC.sub),
                      onPressed: () async {
                        await _onProfile(context, null, at: 0);
                        _load();
                      },
                    )
                  else if (mine != null)
                    Icon(Icons.play_arrow_rounded, color: VC.green, size: 30),
                ]),
              ),
            ),
          ],
          if (song != null) ...[
            _titleRow(tx('Listening now')),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Glass(radius: 26, onTap: () => Music.I.play([song]), padding: const EdgeInsets.all(12), child: Row(children: [Cover(song, size: 60, radius: 17), const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: VC.text)), Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 13))])), Icon(Icons.play_arrow_rounded, color: VC.green, size: 30)]))),
          ],
          if (_own) ...[
            if (Taste.I.most(30).isNotEmpty) _shelfOf(context, tx('Top songs'), Taste.I.most(30)),
            Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 0), child: Glass(radius: 24, onTap: () => _open(context, const WrappedPage()), padding: const EdgeInsets.all(16), child: Row(children: [Icon(Icons.emoji_events_rounded, color: VC.green), const SizedBox(width: 12), Expanded(child: Text('Wrapped', style: TextStyle(fontWeight: FontWeight.w700, color: VC.text))), Icon(Icons.chevron_right_rounded, color: VC.sub)]))),
          ],
        ]);
      });
}

/// A shared profile link opened the app.
class PersonLink extends StatefulWidget {
  final String link;
  const PersonLink(this.link, {super.key});
  @override
  State<PersonLink> createState() => _PersonLinkState();
}

class _PersonLinkState extends State<PersonLink> {
  String _id = '', _err = '';
  @override
  void initState() {
    super.initState();
    () async {
      try {
        await Music.I.start();
        if (await Social.I.who() == null) throw BotError('name', 'Choose your name first.');
        final d = await Social.get('profile', {'link': widget.link});
        if (mounted) setState(() => _id = '${(d['user'] as Map)['id']}');
      } catch (e) {
        if (mounted) setState(() => _err = Social.why(e));
      }
    }();
  }

  @override
  Widget build(BuildContext context) => _id.isNotEmpty ? PersonPage(_id) : _Shell((_) => Column(children: [const _BackHead(''), if (_err.isEmpty) const _Wait(height: 260) else Padding(padding: const EdgeInsets.all(40), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.text)))]));
}

// ---------------- messages ----------------
final _opened = <String, Map<String, dynamic>?>{}; // id -> what was in the locked message (only in memory)
Future<Map<String, dynamic>?> _openBox(Map m, String person) async {
  final id = '${m['id']}';
  if (_opened.containsKey(id)) return _opened[id];
  return _opened[id] = await Lock.I.open('${m['box'] ?? ''}', mine: m['me'] == true, person: person);
}

/// One line for the list of chats.
Future<String> wordsOf(Map m, String person) async {
  if (m['k'] == 'gone') return tx('Deleted');
  if (m['k'] != 'box') return m['k'] == 'photo' ? '📷' : m['k'] == 'voice' ? '🎤' : '${m['text'] ?? ''}';
  final w = await _openBox(m, person);
  if (w == null) return '🔒 ${tx('For your old phone')}';
  final me = m['me'] == true ? '${tx('You')}: ' : '';
  return me + switch (w['t']) { 'song' => '🎵 ${(w['s'] as Map?)?['title'] ?? ''}', 'photo' => '📷 ${w['x'] ?? ''}', 'voice' => '🎤 0:${'${w['secs'] ?? 0}'.padLeft(2, '0')}', _ => '${w['x'] ?? ''}' };
}

class FriendChat extends StatefulWidget {
  final Map<String, dynamic> other;
  final Song? song; // sent at once
  const FriendChat(this.other, {super.key, this.song});
  @override
  State<FriendChat> createState() => _ChatPageState();
}

class _ChatPageState extends State<FriendChat> with WidgetsBindingObserver {
  late Map<String, dynamic> _o = widget.other;
  late final String _id = '${widget.other['id']}';
  final _msgs = <Map<String, dynamic>>[];
  final _text = TextEditingController(), _sc = ScrollController(), _rec = AudioRecorder();
  Map<String, dynamic>? _re;
  Map<String, dynamic> _st = const {};
  int _run = 0;
  bool _gone = false, _more = false, _older = false, _loaded = false, _newKey = false, _recording = false;
  String _err = '';
  int _secs = 0;
  Timer? _recT, _quiet;
  DateTime _told = DateTime(2000);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    const MethodChannel('zane/media').invokeMethod('zenHere', {'chat': _id}).catchError((_) => null);
    _sc.addListener(() {
      if (_sc.hasClients && _sc.position.pixels > _sc.position.maxScrollExtent - 300) _old();
    });
    _begin();
  }

  Future<void> _begin() async {
    await Lock.I.start();
    if (Social.I.me == null) {
      try {
        await Social.I.who();
      } catch (_) {}
    }
    _listen();
    _pushKey();
  }

  /// The phone may show a notification for new messages (it says who, never what).
  static bool _pushed = false;
  Future<void> _pushKey() async {
    if (_pushed || isIos) return;
    _pushed = true;
    try {
      final r = await Social.post('pushkey', {});
      await const MethodChannel('zane/media').invokeMethod('zenSetup', {'key': '${r['key'] ?? ''}', 'device': BotApi.I.device, 'server': Uri.parse(Social.url('me', {})).origin});
    } catch (_) {
      _pushed = false;
    }
  }

  @override
  void dispose() {
    _gone = true;
    _run++;
    const MethodChannel('zane/media').invokeMethod('zenHere', {'chat': ''}).catchError((_) => null);
    WidgetsBinding.instance.removeObserver(this);
    _recT?.cancel();
    _quiet?.cancel();
    _rec.dispose();
    _text.dispose();
    _sc.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _listen();
    } else if (s == AppLifecycleState.paused) {
      _run++; // nobody looks: not online, nothing is marked as read
      if (_recording) _stopRec(send: false);
    }
  }

  Future<void> _take(Map d) async {
    for (final m in ((d['msgs'] as List?) ?? const [])) {
      final x = (m as Map).cast<String, dynamic>();
      if (x['k'] == 'box') {
        final w = await _openBox(x, _id);
        if (w?['newKey'] == true) _newKey = true;
        x['open'] = w;
      }
      final i = _msgs.indexWhere((o) => o['id'] == x['id']);
      i < 0 ? _msgs.add(x) : _msgs[i] = x;
    }
    _msgs.sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
  }

  Future<void> _listen() async {
    final run = ++_run;
    var after = 0, fails = 0, sig = '';
    while (!_gone && run == _run) {
      try {
        final d = await Social.get('chat', {'with': _id, if (after > 0) ...{'after': '$after', 'wait': '20', 'sig': sig}});
        if (_gone || run != _run) return;
        fails = 0;
        if (after == 0) {
          _msgs.removeWhere((m) => m['out'] != true);
          _more = d['more'] == true;
        }
        if (d['other'] is Map) {
          _o = {..._o, ...(d['other'] as Map).cast<String, dynamic>()};
          if (Lock.I.meet(_id, '${_o['pub'] ?? ''}')) _newKey = true;
        }
        await _take(d);
        if (_gone || run != _run) return;
        setState(() {
          _st = d;
          sig = '${d['sig'] ?? ''}';
          _loaded = true;
          _err = '';
        });
        for (final m in ((d['msgs'] as List?) ?? const [])) {
          after = math.max(after, ((m as Map)['seq'] as num).toInt());
        }
        if (after == 0) after = 1;
        if (widget.song != null && !_songSent) {
          _songSent = true;
          unawaited(_send({'t': 'song', 's': widget.song!.toJson()}));
        }
      } on BotError catch (e) {
        if (_gone || run != _run) return;
        if (!const ['net', 'server', 'too_many'].contains(e.code)) return setState(() => _err = Social.why(e));
        if (!_loaded) setState(() => _err = Social.why(e));
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 6)));
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 6)));
      }
    }
  }

  bool _songSent = false;

  Future<void> _old() async {
    if (_older || !_more || _msgs.isEmpty) return;
    _older = true;
    try {
      final d = await Social.get('chat', {'with': _id, 'before': '${_msgs.first['at']}'});
      _more = d['more'] == true;
      await _take(d);
      if (mounted) setState(() {});
    } catch (_) {}
    _older = false;
  }

  void _typing(String k) {
    if (k != 'stop' && DateTime.now().difference(_told).inMilliseconds < 2500) return;
    _told = k == 'stop' ? DateTime(2000) : DateTime.now();
    Social.post('typing', {'with': _id, 'kind': k}).then((_) {}, onError: (_) {});
  }

  int _outN = 0;
  Future<void> _queue = Future.value();

  /// It stands in the chat at once and goes on its way behind it, one after the other.
  Future<bool> _send(Map<String, Object?> words, [Uint8List? file]) async {
    final pub = '${_o['pub'] ?? ''}';
    if (pub.isEmpty) {
      _say(context, tx('{n} has to open Zane Music once first.', {'n': '@${_o['name'] ?? ''}'}));
      return false;
    }
    final re = _re, m = <String, dynamic>{
      'id': 'out-${_outN++}', 'me': true, 'k': 'box', 'open': {...words}, 'out': true, 'mem': file,
      'at': math.max(DateTime.now().millisecondsSinceEpoch, _msgs.isEmpty ? 0 : (_msgs.last['at'] as num).toInt() + 1),
      if (re != null) 're': {'id': re['id'], 'name': re['me'] == true ? '${Social.I.me?['name'] ?? ''}' : '${_o['name'] ?? ''}'},
    };
    setState(() {
      _re = null;
      _msgs.add(m);
    });
    if (_sc.hasClients) unawaited(_sc.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      if (_gone) return done.complete(false);
      try {
        final d = await Social.post('send', {'with': _id, 'box': await Lock.I.close(words, pub), if (file != null) 'file': base64Encode(await Lock.I.closeFile(file, pub)), if (re != null) 're': re['id']});
        _msgs.remove(m);
        final got = '${(d['msg'] as Map?)?['id']}';
        if (file != null) _LockedFileState.keep(got, file); // no need to load what was just sent from here
        await _take({'msgs': [d['msg']]});
        if (mounted) setState(() {});
        done.complete(true);
      } catch (e) {
        _msgs.remove(m);
        if (mounted) {
          setState(() {});
          _say(context, Social.why(e));
          // the words are not lost
          if (words['t'] == 'text' && _text.text.trim().isEmpty) _text.text = '${words['x']}';
        }
        done.complete(false);
      }
    });
    return done.future;
  }

  final _atKey = GlobalKey();
  String _atId = '';
  int _low = 0;

  /// To the message that was answered, also when it is far up.
  Future<void> _goTo(String id) async {
    for (var k = 0; k < 12 && !_msgs.any((m) => m['id'] == id) && _more; k++) {
      await _old();
    }
    if (!mounted) return;
    final to = _msgs.length - 1 - _msgs.indexWhere((m) => m['id'] == id);
    if (to >= _msgs.length) return _say(context, tx('This message is not here any more.'));
    HapticFeedback.selectionClick();
    setState(() => _atId = id);
    for (var i = 0; i < 300; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final c = _atKey.currentContext;
      if (c != null && c.mounted) {
        await Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 220));
        break;
      }
      if (!_sc.hasClients) break;
      final p = _sc.position, up = _low < to;
      if (up ? p.pixels >= p.maxScrollExtent : p.pixels <= 0) break;
      _sc.jumpTo((p.pixels + (up ? 1 : -1) * p.viewportDimension * .9).clamp(0.0, p.maxScrollExtent));
      WidgetsBinding.instance.scheduleFrame();
    }
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted) setState(() => _atId = '');
  }

  Future<void> _sendText() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _quiet?.cancel();
    setState(_text.clear);
    await _send({'t': 'text', 'x': t.length > 2000 ? t.substring(0, 2000) : t});
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
    if (x == null || !mounted) return;
    final e = await PhotoEditor.open(context, await x.readAsBytes(), caption: _text.text.trim(), allowOnce: false);
    if (e == null || !mounted) return;
    if (e.bytes.length > 3300000) return _say(context, tr('mediaTooBig'));
    setState(_text.clear);
    await _send({'t': 'photo', 'x': e.caption.trim()}, e.bytes);
  }

  Future<void> _startRec() async {
    if (_recording) return;
    if (!await _rec.hasPermission()) {
      if (mounted) _say(context, tr('micDenied'));
      return;
    }
    if (Music.I.playing) await Music.I.toggle();
    await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 48000, sampleRate: 44100, numChannels: 1), path: '${await Downloads.getTempDir()}/zm-${DateTime.now().millisecondsSinceEpoch}.m4a');
    if (!mounted) return;
    setState(() => (_recording = true, _secs = 0));
    _recT = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _secs++);
      _typing('recording');
      if (_secs >= 120) _stopRec();
    });
  }

  Future<void> _stopRec({bool send = true}) async {
    if (!_recording) return;
    _recT?.cancel();
    final secs = _secs;
    if (mounted) setState(() => _recording = false);
    _typing('stop');
    try {
      final p = await _rec.stop();
      if (p == null) return;
      final f = File(p);
      if (send && secs > 0) await _send({'t': 'voice', 'secs': secs}, await f.readAsBytes());
      await f.delete();
    } catch (_) {}
  }

  Future<void> _hold(Map<String, dynamic> m) async {
    if (m['k'] == 'gone' || m['out'] == true) return;
    HapticFeedback.selectionClick();
    final me = m['me'] == true, w = (m['open'] as Map?) ?? {'t': 'text', 'x': m['text'] ?? ''}, words = '${w['x'] ?? ''}';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (s) {
        Widget row(IconData i, String t, VoidCallback f, [Color? c]) => ListTile(leading: Icon(i, color: c ?? VC.green), title: Text(t, style: TextStyle(color: c ?? VC.text)), onTap: () {
              Navigator.pop(s);
              f();
            });
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            row(Icons.reply_rounded, tx('Reply'), () => setState(() => _re = m)),
            if (words.isNotEmpty) row(Icons.copy_rounded, tx('Copy'), () => Clipboard.setData(ClipboardData(text: words))),
            if (me) row(Icons.delete_outline_rounded, tx('Delete for everyone'), () async {
              try {
                await _take({'msgs': [(await Social.post('delete', {'with': _id, 'mid': m['id']}))['msg']]});
                if (mounted) setState(() {});
              } catch (e) {
                if (mounted) _say(context, Social.why(e));
              }
            }, VC.red),
            if (!me) row(Icons.flag_outlined, tx('Report'), () async {
              final song = w['s'] is Map ? '${(w['s'] as Map)['title']}' : '';
              await reportPerson(context, _id, '${_o['name']}', mid: '${m['id']}', said: words.isNotEmpty ? words : song.isNotEmpty ? '[song] $song' : '[${w['t']}]');
            }, VC.red),
          ]),
        );
      },
    );
  }

  void _safe() {
    final pub = '${_o['pub'] ?? ''}';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_rounded, color: VC.green, size: 40),
            const SizedBox(height: 10),
            Text(tx('Only you two can read this chat'), textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: VC.text)),
            if (pub.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(Lock.I.code(pub), textAlign: TextAlign.center, style: TextStyle(fontSize: 20, height: 1.6, letterSpacing: 1, fontWeight: FontWeight.w700, color: VC.text, fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 8),
              Text(tx('The same numbers on both phones: it is safe.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
            ],
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final typing = ((_st['typing'] as List?) ?? const []).cast<Map>(), read = (_st['read'] as num?) ?? 0;
    final line = typing.isNotEmpty ? (typing.first['kind'] == 'recording' ? tx('recording…') : tx('typing…')) : _st['online'] == true ? tx('Online') : '';
    return Scaffold(
      backgroundColor: VC.bg,
      body: Stack(children: [
        const _Behind(),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 6),
              child: Row(children: [
                _Round(Icons.arrow_back_rounded, tx('Back'), () => Navigator.of(context).pop(), bare: true),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => _open(context, PersonPage(_id)),
                    child: Row(children: [Face({..._o, 'online': _st['online'] == true}, size: 44), const SizedBox(width: 11), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_named(_o, TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: VC.text)), if (line.isNotEmpty) Text(line, style: TextStyle(fontSize: 13, color: VC.green, fontWeight: FontWeight.w600))]))]),
                  ),
                ),
                _Round(Icons.lock_rounded, tx('Safe'), _safe, size: 20, color: VC.green),
              ]),
            ),
            Expanded(
              child: _err.isNotEmpty && !_loaded
                  ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.text))))
                  : !_loaded
                      ? Center(child: CircularProgressIndicator(color: VC.green))
                      : ListView.builder(
                          controller: _sc,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          itemCount: _msgs.length + 1,
                          itemBuilder: (_, i) {
                            if (i == _msgs.length) return _more ? const SizedBox(height: 30) : _note(Icons.lock_rounded, tx('Only you two can read this chat'));
                            _low = i;
                            final m = _msgs[_msgs.length - 1 - i], here = _atId == '${m['id']}';
                            return AnimatedContainer(key: here ? _atKey : ValueKey(m['id']), duration: const Duration(milliseconds: 250), color: here ? VC.green.withAlpha(50) : VC.green.withAlpha(0), child: _Bubble(m, quoted: _msgs.where((x) => m['re'] is Map && x['id'] == (m['re'] as Map)['id']).firstOrNull, goTo: _goTo, other: _id, read: m['me'] == true && read >= (m['at'] as num), hold: () => m['out'] == true ? null : _hold(m)));
                          },
                        ),
            ),
            if (_newKey) GestureDetector(onTap: () => setState(() => _newKey = false), child: _note(Icons.phonelink_lock_rounded, tx('{n} has a new phone. The safety numbers changed.', {'n': '@${_o['name'] ?? ''}'}))),
            if (_re != null)
              Container(margin: const EdgeInsets.fromLTRB(14, 0, 14, 6), padding: const EdgeInsets.fromLTRB(14, 4, 0, 4), decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)), child: Row(children: [Icon(Icons.reply_rounded, size: 18, color: VC.green), const SizedBox(width: 8), Expanded(child: FutureBuilder<String>(future: wordsOf(_re!, _id), builder: (_, s) => Text(s.data ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub)))), _Round(Icons.close_rounded, tx('Close'), () => setState(() => _re = null), bare: true, size: 18, box: 38)])),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: _recording
                  ? Glass(radius: 27, padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [_Round(Icons.delete_outline_rounded, tx('Delete'), () => _stopRec(send: false), bare: true, color: VC.red), Expanded(child: Text('● ${_secs ~/ 60}:${'${_secs % 60}'.padLeft(2, '0')}', textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontWeight: FontWeight.w700))), _Round(Icons.send_rounded, tr('send'), _stopRec, bare: true, color: VC.green)]))
                  : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Glass(
                          radius: 27,
                          padding: const EdgeInsets.only(left: 4, right: 14),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            _Round(Icons.photo_rounded, tx('Photo'), _photo, bare: true, color: VC.green, size: 22, box: 50),
                            Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 5, maxLength: 2000, textCapitalization: TextCapitalization.sentences, onChanged: (v) { setState(() {}); _quiet?.cancel(); if (v.trim().isEmpty) return _typing('stop'); _typing('typing'); _quiet = Timer(const Duration(seconds: 4), () => _typing('stop')); }, style: TextStyle(color: VC.text, fontSize: 16), decoration: InputDecoration(hintText: tx('Message'), counterText: '', border: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 15)))),
                          ]),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(color: VC.green, shape: CircleBorder(), child: InkWell(customBorder: CircleBorder(), onTap: _text.text.trim().isEmpty ? _startRec : _sendText, child: SizedBox(width: 52, height: 52, child: Icon(_text.text.trim().isEmpty ? Icons.mic_rounded : Icons.send_rounded, color: VC.on)))),
                    ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _note(IconData i, String t) => Center(child: Container(margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 20), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: VC.green.withAlpha(34), borderRadius: BorderRadius.circular(16)), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 15, color: VC.green), const SizedBox(width: 7), Flexible(child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: VC.text)))])));
}

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> m;
  final String other;
  final bool read;
  final VoidCallback hold;
  final Map<String, dynamic>? quoted;
  final void Function(String id) goTo;
  const _Bubble(this.m, {required this.other, required this.read, required this.hold, this.quoted, required this.goTo});

  /// What was answered: who, the words, and a small picture of a song or photo. A tap goes there.
  Widget _re(Map re, Color ink) {
    final w = quoted?['open'] as Map?, song = w?['t'] == 'song' && w?['s'] is Map ? Song.of(w!['s'] as Map) : null, pic = w?['t'] == 'photo' ? _LockedFileState.kept('${quoted!['id']}') : null;
    return GestureDetector(
      onTap: () => goTo('${re['id']}'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
        decoration: BoxDecoration(color: ink.withAlpha(24), borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${re['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ink.withAlpha(225))),
              if (quoted != null) FutureBuilder<String>(future: wordsOf({...quoted!, 'me': false}, other), builder: (_, s) => Text(s.data ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: ink.withAlpha(180)))),
            ]),
          ),
          if (song != null) Padding(padding: const EdgeInsets.only(left: 8), child: Cover(song, size: 36, radius: 9)),
          if (pic != null) Padding(padding: const EdgeInsets.only(left: 8), child: ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.memory(pic, width: 36, height: 36, cacheWidth: 110, fit: BoxFit.cover))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = m['me'] == true, box = m['k'] == 'box', w = box ? m['open'] as Map? : {'t': m['k'] == 'text' ? 'text' : 'none', 'x': m['text'] ?? ''};
    final ink = me ? VC.on : VC.text, d = DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt());
    final time = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}', words = '${w?['x'] ?? ''}';
    Widget body;
    if (m['k'] == 'gone' || m['k'] == 'hidden') {
      body = Text(tx('Deleted'), style: TextStyle(color: ink.withAlpha(170), fontStyle: FontStyle.italic));
    } else if (w == null) {
      body = Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.lock_clock_rounded, size: 17, color: ink.withAlpha(170)), const SizedBox(width: 7), Flexible(child: Text(tx('For your old phone'), style: TextStyle(color: ink.withAlpha(190))))]);
    } else if (w['t'] == 'song' && w['s'] is Map) {
      final s = Song.of(w['s'] as Map);
      body = GestureDetector(
        onTap: () => Music.I.now == s ? Music.I.toggle() : Music.I.play([s]),
        child: SizedBox(width: 226, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Cover(s, size: 226, height: 136, radius: 18, px: 544), SizedBox(height: 9), Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: ink)), Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: ink.withAlpha(185)))])), Container(width: 42, height: 42, decoration: BoxDecoration(color: me ? VC.on : VC.green, shape: BoxShape.circle), child: Icon(Icons.play_arrow_rounded, color: me ? VC.green : VC.on, size: 26))])])),
      );
    } else if (w['t'] == 'photo' || w['t'] == 'voice') {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_LockedFile(m, w, other, ink), if (words.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(words, style: TextStyle(color: ink, fontSize: 15.5)))]);
    } else {
      body = Text(words, style: TextStyle(color: ink, fontSize: 16, height: 1.3));
    }
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: hold,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 7),
          decoration: BoxDecoration(
            color: me ? VC.green : (VC.dark ? const Color(0xE62A2A30) : const Color(0xF2FFFFFF)),
            borderRadius: BorderRadius.only(topLeft: const Radius.circular(23), topRight: const Radius.circular(23), bottomLeft: Radius.circular(me ? 23 : 7), bottomRight: Radius.circular(me ? 7 : 23)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            if (m['re'] is Map) _re(m['re'] as Map, ink),
            body,
            const SizedBox(height: 3),
            Row(mainAxisSize: MainAxisSize.min, children: [Text(time, style: TextStyle(fontSize: 11, color: ink.withAlpha(160))), if (me) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(m['out'] == true ? Icons.schedule_rounded : read ? Icons.done_all_rounded : Icons.check_rounded, size: 14, color: read ? const Color(0xFF8BE8C4) : ink.withAlpha(160)))]),
          ]),
        ),
      ),
    );
  }
}

/// A locked photo or voice message: loaded, opened on this phone, never written down open except while a voice plays.
class _LockedFile extends StatefulWidget {
  final Map<String, dynamic> m;
  final Map w;
  final String other;
  final Color ink;
  const _LockedFile(this.m, this.w, this.other, this.ink);
  @override
  State<_LockedFile> createState() => _LockedFileState();
}

class _LockedFileState extends State<_LockedFile> {
  static final _kept = <String, Uint8List>{};
  static Uint8List? kept(String id) => _kept[id];
  static void keep(String id, Uint8List d) {
    if (_kept.length > 30) _kept.remove(_kept.keys.first);
    _kept[id] = d;
  }
  Uint8List? _d;
  bool _bad = false, _busy = false;
  VideoPlayerController? _v;
  File? _tmp;

  @override
  void initState() {
    super.initState();
    if (widget.w['t'] == 'photo') _get();
  }

  @override
  void dispose() {
    _v?.dispose();
    _tmp?.delete().then((_) {}, onError: (_) {});
    super.dispose();
  }

  Future<Uint8List?> _get() async {
    final id = '${widget.m['id']}';
    if (widget.m['mem'] is Uint8List) return _d = widget.m['mem'] as Uint8List;
    if (_kept[id] case final Uint8List d) return _d = d;
    try {
      final c = HttpClient(), r = await c.getUrl(Uri.parse(Social.url('file', {'with': widget.other, 'mid': id})));
      BotApi.I.headers.forEach(r.headers.set);
      final a = await r.close(), b = BytesBuilder();
      await for (final x in a) {
        b.add(x);
      }
      c.close();
      if (a.statusCode != 200) throw Exception('file');
      final d = await Lock.I.openFile(b.takeBytes(), '${widget.m['box']}', mine: widget.m['me'] == true);
      if (d == null) throw Exception('lock');
      if (_kept.length > 30) _kept.remove(_kept.keys.first);
      _kept[id] = d;
      if (mounted) setState(() => (_d = d, _bad = false));
      return d;
    } catch (_) {
      if (mounted) setState(() => _bad = true);
      return null;
    }
  }

  Future<void> _play() async {
    if (_v != null) {
      final on = _v!.value.isPlaying;
      if (!on) await Native.speaker();
      on ? await _v!.pause() : await _v!.play();
      if (mounted) setState(() {});
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final d = _d ?? await _get();
      if (d != null) {
        if (Music.I.playing) await Music.I.toggle();
        final f = _tmp = File('${await Downloads.getTempDir()}/zmv-${widget.m['id']}.m4a');
        await f.writeAsBytes(d);
        final v = VideoPlayerController.file(f);
        await v.initialize();
        v.addListener(() {
          if (!mounted) return;
          if (v.value.isInitialized && !v.value.isPlaying && v.value.position >= v.value.duration) v.seekTo(Duration.zero);
          setState(() {});
        });
        _v = v;
        await Native.speaker();
        await v.play();
      }
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.w['t'] == 'voice') {
      final on = _v?.value.isPlaying ?? false, all = _v?.value.duration.inMilliseconds ?? 0, at = _v?.value.position.inMilliseconds ?? 0;
      return SizedBox(width: 210, child: Row(children: [GestureDetector(onTap: _play, child: Container(width: 42, height: 42, decoration: BoxDecoration(color: widget.ink.withAlpha(36), shape: BoxShape.circle), child: _busy ? Padding(padding: const EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: widget.ink)) : Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, color: widget.ink))), const SizedBox(width: 11), Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: all == 0 ? 0 : at / all, minHeight: 5, color: widget.ink, backgroundColor: widget.ink.withAlpha(50)))), const SizedBox(width: 10), Text('${(widget.w['secs'] as num? ?? 0) ~/ 60}:${'${(widget.w['secs'] as num? ?? 0) % 60}'.padLeft(2, '0')}', style: TextStyle(fontSize: 12.5, color: widget.ink))]));
    }
    if (_d == null) return SizedBox(width: 226, height: 150, child: Center(child: _bad ? IconButton(onPressed: _get, icon: Icon(Icons.refresh_rounded, color: widget.ink)) : CircularProgressIndicator(color: widget.ink, strokeWidth: 2.4)));
    return GestureDetector(
      onTap: () => _open(context, Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: _white), body: Center(child: InteractiveViewer(maxScale: 5, child: Image.memory(_d!))))),
      child: ClipRRect(borderRadius: BorderRadius.circular(17), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240, maxHeight: 300), child: Image.memory(_d!, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined, color: widget.ink)))),
    );
  }
}

class PickFriend extends StatefulWidget {
  final Song song;
  const PickFriend(this.song, {super.key});
  @override
  State<PickFriend> createState() => _PickFriendState();
}

class _PickFriendState extends State<PickFriend> {
  List<Map>? _l;
  @override
  void initState() {
    super.initState();
    Social.music('friends').then((d) {
      if (mounted) setState(() => _l = ((d['friends'] as List?) ?? const []).cast<Map>());
    }).catchError((Object e) {
      if (mounted) setState(() => _l = const []);
    });
  }

  @override
  Widget build(BuildContext context) => _Shell((context) => ListView(padding: EdgeInsets.only(bottom: _under(context)), children: [
        _BackHead(tx('Send to a friend')),
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Glass(radius: 22, padding: const EdgeInsets.all(10), child: Row(children: [Cover(widget.song, size: 50), const SizedBox(width: 12), Expanded(child: Text(widget.song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)))]))),
        ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 20), leading: AppIcon(_chans['music']!.$2, VC.icon, size: 48), title: Text(tx('Community'), style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)), trailing: Icon(Icons.send_rounded, color: VC.green), onTap: () => Navigator.of(context).pushReplacement(smoothRoute(ChannelPage('music', song: widget.song)))),
        if (_l == null) const _Wait(height: 200) else if (_l!.isEmpty) Padding(padding: const EdgeInsets.all(40), child: Center(child: TextButton(onPressed: () => _open(context, const FindPeople()), child: Text(tx('Find people'))))),
        for (final u in _l ?? const <Map>[]) ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 20), leading: Face(u), title: _named(u, TextStyle(fontWeight: FontWeight.w700, color: VC.text)), trailing: Icon(Icons.send_rounded, color: VC.green), onTap: () => Navigator.of(context).pushReplacement(smoothRoute(FriendChat(u.cast<String, dynamic>(), song: widget.song)))),
      ]));
}

// ---------------- Jam ----------------
class JamPage extends StatefulWidget {
  const JamPage({super.key});
  @override
  State<JamPage> createState() => _JamPageState();
}

class _JamPageState extends State<JamPage> {
  final _t = TextEditingController();
  bool _talk = false;

  @override
  void initState() {
    super.initState();
    Jam.I.addListener(_set);
  }

  @override
  void dispose() {
    Jam.I.removeListener(_set);
    _t.dispose();
    super.dispose();
  }

  void _set() {
    if (!mounted) return;
    if (!Jam.I.on) {
      Navigator.of(context).maybePop();
    } else {
      setState(() {});
    }
  }

  Future<void> _act(String a, [Map<String, dynamic> m = const {}]) async {
    try {
      await Jam.I.act(a, m);
    } catch (e) {
      if (mounted) _say(context, Social.why(e));
    }
  }

  String _line(Map l) => switch (l['k']) { 'joined' => tx('{n} came in', {'n': '${l['name']}'}), 'left' => tx('{n} left', {'n': '${l['name']}'}), 'removed' => tx('{n} was put out', {'n': '${l['name']}'}), 'added' => '${l['name']} + ${l['text']}', _ => '${l['name']}: ${l['text']}' };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Music.I,
        builder: (context, _) {
          final j = Jam.I.now;
          if (j == null) return const Scaffold(backgroundColor: Color(0xFF0A1412));
          final people = ((j['members'] as List?) ?? const []).cast<Map>(), q = Jam.I.queue, s = Jam.I.index < q.length ? Song.of(q[Jam.I.index]['song'] as Map) : null;
          final lines = ((j['lines'] as List?) ?? const []).cast<Map>(), perms = (j['perms'] as Map?) ?? const {}, w = MediaQuery.sizeOf(context).width, soft = _white.withAlpha(185);
          final n = Music.I.note;
          if (n != null) {
            Music.I.note = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) _say(context, n);
            });
          }
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: barsFor(true, const Color(0xFF0A1412)),
            child: Scaffold(
              backgroundColor: const Color(0xFF0A1412),
              body: Stack(children: [
                const _Behind(deep: true),
                SafeArea(
                  child: Column(children: [
                    _BackHead('${j['title']}', ink: _white, end: [
                      GestureDetector(onTap: () { Clipboard.setData(ClipboardData(text: '${j['code']}')); _say(context, tx('Copied')); }, child: Glass(deep: true, radius: 18, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('${j['code']}', style: const TextStyle(color: _white, fontWeight: FontWeight.w800, letterSpacing: 1.5)))),
                      PopupMenuButton<int>(
                        icon: const Icon(Icons.more_vert_rounded, color: _white),
                        color: VC.dialog,
                        onSelected: (v) {
                          if (v == 0) Jam.I.leave();
                          if (v == 1) _act('end').then((_) => Jam.I.over());
                          if (v == 2) _act('perms', {'control': perms['control'] != true});
                          if (v == 3) _act('perms', {'add': perms['add'] != true});
                          if (v == 4) _act('perms', {'open': j['open'] != true});
                        },
                        itemBuilder: (_) => [
                          if (Jam.I.mine) CheckedPopupMenuItem(value: 4, checked: j['open'] == true, child: Text(tx('Friends can join'))),
                          if (Jam.I.mine) CheckedPopupMenuItem(value: 3, checked: perms['add'] == true, child: Text(tx('Everybody can add songs'))),
                          if (Jam.I.mine) CheckedPopupMenuItem(value: 2, checked: perms['control'] == true, child: Text(tx('Everybody can play and skip'))),
                          PopupMenuItem(value: 0, child: Text(tx('Leave'))),
                          if (Jam.I.mine) PopupMenuItem(value: 1, child: Text(tx('End for everybody'), style: TextStyle(color: VC.red))),
                        ],
                      ),
                    ]),
                    Expanded(
                      child: ListView(padding: const EdgeInsets.only(bottom: 12), children: [
                        SizedBox(
                          height: 250,
                          child: Stack(alignment: Alignment.center, children: [
                            Cover(s, size: 172, radius: 86, px: 544),
                            for (final (i, p) in people.take(8).indexed)
                              Transform.translate(
                                offset: Offset(math.min(w * .33, 130) * math.cos(-math.pi / 2 + i * 2 * math.pi / math.min(people.length, 8)), 95 * math.sin(-math.pi / 2 + i * 2 * math.pi / math.min(people.length, 8))),
                                child: GestureDetector(onLongPress: Jam.I.mine && p['host'] != true ? () => _act('kick', {'user': p['id']}) : null, onTap: () => _open(context, PersonPage('${p['id']}')), child: Face(p, size: 54, dot: false)),
                              ),
                          ]),
                        ),
                        Text(s?.title ?? tx('Add a song'), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 24, fontWeight: FontWeight.w800)),
                        Text(s?.artist ?? '', textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: soft, fontSize: 14.5)),
                        if (s != null) Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 0), child: _SeekBar()),
                        if (s != null) Row(mainAxisAlignment: MainAxisAlignment.center, children: [Container(width: 62, height: 62, decoration: const BoxDecoration(color: _white, shape: BoxShape.circle), child: _PlayIcon(size: 34, box: 62, color: const Color(0xFF17171B))), const SizedBox(width: 18), _Round(Icons.skip_next_rounded, tx('Next'), Music.I.skip, deep: true, bare: true, size: 34)]),
                        if (_talk)
                          Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final l in lines.reversed.take(30).toList().reversed) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_line(l), style: TextStyle(color: l['k'] == 'text' ? _white : soft, fontSize: 15)))]))
                        else ...[
                          Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 4), child: Text(tx('Next'), style: const TextStyle(color: _white, fontSize: 18, fontWeight: FontWeight.w800))),
                          for (final x in q.skip(Jam.I.index + 1).take(40))
                            Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: SongRow(Song.of(x['song'] as Map), deep: true, onTap: () => _act('go', {'qid': x['qid']}), end: Row(mainAxisSize: MainAxisSize.min, children: [Text('${x['by']}', style: TextStyle(color: soft, fontSize: 12)), _Round(Icons.close_rounded, tx('Delete'), () => _act('remove', {'qid': x['qid']}), bare: true, deep: true, size: 18, box: 38)]))),
                        ],
                      ]),
                    ),
                    if (!_talk && lines.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(22, 0, 22, 8), child: Text(_line(lines.last), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: soft))),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: _talk
                          ? Row(children: [
                              Expanded(child: Glass(deep: true, radius: 26, padding: const EdgeInsets.symmetric(horizontal: 18), child: TextField(controller: _t, maxLength: 300, style: const TextStyle(color: _white), decoration: InputDecoration(hintText: tx('Message'), hintStyle: TextStyle(color: soft), counterText: '', border: InputBorder.none), onSubmitted: (_) => _sayIt()))),
                              const SizedBox(width: 8),
                              _Round(Icons.send_rounded, tr('send'), _sayIt, deep: true, box: 52),
                              const SizedBox(width: 8),
                              _Round(Icons.queue_music_rounded, tx('Queue'), () => setState(() => _talk = false), deep: true, box: 52),
                            ])
                          : Row(children: [
                              Expanded(child: Material(color: _white, borderRadius: BorderRadius.circular(26), child: InkWell(borderRadius: BorderRadius.circular(26), onTap: () => _open(context, const MusicSearch()), child: SizedBox(height: 52, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.add_rounded, color: Color(0xFF0A4351)), const SizedBox(width: 8), Text(tx('Add a song'), style: const TextStyle(color: Color(0xFF0A4351), fontSize: 16, fontWeight: FontWeight.w800))]))))),
                              const SizedBox(width: 10),
                              _Round(Icons.chat_rounded, tx('Message'), () => setState(() => _talk = true), deep: true, box: 52),
                            ]),
                    ),
                  ]),
                ),
              ]),
            ),
          );
        },
      );

  void _sayIt() {
    final t = _t.text.trim();
    if (t.isEmpty) return;
    _t.clear();
    _act('say', {'text': t});
  }
}

// ---------------- Boards ----------------
class _BoardsTab extends StatefulWidget {
  const _BoardsTab();
  @override
  State<_BoardsTab> createState() => _BoardsTabState();
}

class _BoardsTabState extends State<_BoardsTab> {
  String _cat = 'all', _err = '';
  Map<String, dynamic>? _d;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = _cat;
    try {
      final d = await Social.music('board', {'cat': c});
      if (mounted && c == _cat) setState(() => (_d = d, _err = ''));
    } catch (e) {
      if (mounted && c == _cat) setState(() => _err = Social.why(e));
    }
  }

  static String _min(num ms) => '${(ms / 60000).floor()} min';

  @override
  Widget build(BuildContext context) {
    final d = _d, top = ((d?['top'] as List?) ?? const []).cast<Map>(), me = (d?['me'] as Map?) ?? const {};
    final left = Duration(milliseconds: math.max(0, ((d?['ends'] as num?)?.toInt() ?? 0) - DateTime.now().millisecondsSinceEpoch));
    final mine = '${Social.I.me?['id']}', rank = (me['rank'] as num?)?.toInt() ?? 0;
    Widget pod(int n) {
      final (bg, ink) = [_tones[0], _tones[1], _tones[3]][n - 1];
      final x = n <= top.length ? top[n - 1] : null, h = [116.0, 80.0, 58.0][n - 1];
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: GestureDetector(
            onTap: x == null ? null : () => _open(context, PersonPage('${(x['user'] as Map)['id']}')),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (x != null) ...[Face(x['user'] as Map, size: n == 1 ? 74 : 58, dot: false), const SizedBox(height: 6), Text(_nameOf(x['user'] as Map), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: VC.text)), Text(_min(x['ms'] as num), style: TextStyle(fontSize: 12.5, color: VC.sub)), const SizedBox(height: 7)],
              Container(height: h, decoration: BoxDecoration(color: x == null ? bg.withAlpha(60) : bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))), alignment: Alignment.center, child: Text('$n', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: ink))),
            ]),
          ),
        ),
      );
    }

    Widget row(Map x, {bool own = false}) {
      final u = x['user'] as Map, ink = own ? VC.on : VC.text;
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
        child: Material(
          color: own ? VC.green : VC.card,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => _open(context, PersonPage('${u['id']}')),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Row(children: [SizedBox(width: 34, child: Text('${x['rank']}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink))), Face(u, size: 40, dot: false), const SizedBox(width: 12), Expanded(child: Row(children: [Flexible(child: Text(own ? tx('You') : _nameOf(u), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: ink))), PlanMark('${u['pl'] ?? ''}', size: 18)])), Text(_min(x['ms'] as num), style: TextStyle(fontWeight: FontWeight.w700, color: ink))])),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: VC.green,
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.only(bottom: _under(context, nav: true)), children: [
        _TabHead(tx('Boards'), d == null ? null : Glass(radius: 18, padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8), child: Text(left.inHours >= 24 ? tx('{n} days left', {'n': '${left.inDays}'}) : tx('{n} hours left', {'n': '${left.inHours}'}), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VC.green)))),
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 18), children: [
            for (final (k, t) in [('all', tx('All')), ('si', 'Sinhala'), ('love', tx('Love')), ('night', tx('Night')), ('jam', 'Jam')])
              Padding(padding: EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(t), selected: _cat == k, showCheckmark: false, selectedColor: VC.green, backgroundColor: VC.card, side: BorderSide.none, shape: StadiumBorder(), labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _cat == k ? VC.on : VC.text), onSelected: (_) { setState(() => _cat = k); _load(); })),
          ]),
        ),
        if (!AccountApi.I.loggedIn || (d != null && me['named'] != true))
          _NeedMe(_load)
        else if (d == null)
          _err.isEmpty ? const _Wait(height: 260) : Padding(padding: const EdgeInsets.fromLTRB(30, 80, 30, 0), child: Column(children: [Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.text)), const SizedBox(height: 14), FilledButton(onPressed: _load, child: Text(tx('Try again')))]))
        else ...[
          Padding(padding: const EdgeInsets.fromLTRB(14, 18, 14, 14), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [pod(2), pod(1), pod(3)])),
          for (final x in top.skip(3)) row(x, own: '${(x['user'] as Map)['id']}' == mine),
          if (rank == 0 || rank > 50) row({'rank': rank == 0 ? '–' : rank, 'ms': (me['ms'] as num?) ?? 0, 'user': Social.I.me ?? const {'id': '', 'name': '?'}}, own: true),
          if (rank > 1) Center(child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(tx('{n} min to go up', {'n': '${(((me['next'] as num?) ?? 0) / 60000).ceil()}'}), style: TextStyle(color: VC.sub, fontWeight: FontWeight.w600)))),
          if (rank == 0) Center(child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(tx('Listen to songs to get on the board'), style: TextStyle(color: VC.sub)))),
        ],
      ]),
    );
  }
}
