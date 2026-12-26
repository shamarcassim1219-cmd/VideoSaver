part of 'music_page.dart';

class _Moods extends StatefulWidget {
  const _Moods();
  static const m = [('Love', 'sinhala love songs', Icons.favorite_rounded, 4), ('Sad', 'sinhala sad songs', Icons.water_drop_rounded, 5), ('Party', 'sinhala dance party dj', Icons.celebration_rounded, 0), ('Calm', 'calm acoustic sinhala', Icons.spa_rounded, 2), ('Focus', 'focus study music', Icons.menu_book_rounded, 1), ('Baila', 'baila nonstop', Icons.music_note_rounded, 3), ('90s', 'sinhala 90s hits', Icons.album_rounded, 1), ('Workout', 'workout gym songs', Icons.fitness_center_rounded, 0)];
  @override
  State<_Moods> createState() => _MoodsState();
}

class _MoodsState extends State<_Moods> {
  @override
  void initState() {
    super.initState();
    _MoodArt.load([for (final (t, q, _, _) in _Moods.m) (t, q)]);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _MoodArt.got,
        builder: (context, art, _) => _pairs([for (final (t, q, i, c) in _Moods.m) _ArtTile(tx(t), i, _tones[c].$1, _tones[c].$2, art[t] ?? const [], () => _open(context, SongList(tx(t), () => MusicApi.shelf(q, loved: false))), height: 104)]),
      );
}

class _ExploreTab extends StatefulWidget {
  const _ExploreTab();
  @override
  State<_ExploreTab> createState() => _ExploreTabState();
}

class _ExploreTabState extends State<_ExploreTab> {
  static List<MusicPage>? _new;
  static Shelf? _today;
  static int _day = 0;

  @override
  void initState() {
    super.initState();
    _Fresh.top.addListener(_set);
    _get();
  }

  @override
  void dispose() {
    _Fresh.top.removeListener(_set);
    super.dispose();
  }

  void _set() {
    if (mounted) setState(() {});
  }

  Future<void> _get([bool again = false]) async {
    unawaited(_Fresh.load().catchError((_) {}));
    if (again || _today == null || _day != Shown.today()) {
      final y = DateTime.now().year, s = Shelf('New', ['new songs this week $y', 'new hindi songs $y', 'new tamil songs $y', 'new english songs $y', 'new telugu songs $y', 'new punjabi songs $y', 'new kpop songs $y', 'new malayalam songs $y', 'new pop songs $y']);
      try {
        await s.more(10);
        _today = s;
        _day = Shown.today();
      } catch (_) {}
      _set();
    }
    if (_new != null && !again) return;
    try {
      _new = (await MusicApi.newAlbums()).take(40).toList();
      _set();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        color: VC.green,
        onRefresh: () => _get(true),
        child: ListView(padding: EdgeInsets.only(bottom: _under(context, nav: true)), children: [
          _TabHead(tx('Explore')),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Glass(radius: 25, onTap: () => _open(context, const MusicSearch()), padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 13), child: Row(children: [Icon(Icons.search_rounded, color: VC.green, size: 24), const SizedBox(width: 10), Expanded(child: Text(tx('Search songs'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, color: VC.sub)))])),
          ),
          if (_today != null) _CoverRow(_today!, key: ObjectKey(_today), size: 172),
          _titleRow(tx('Moods')),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: _Moods()),
          _Singers(tx('Artists'), [..._Fresh.trending.songs, for (final r in _Fresh.rows) ...r.songs.take(8)]),
          if (_new?.isNotEmpty ?? false) ...[
            _titleRow(tx('New albums')),
            _calm(
              context,
              SizedBox(
                height: 206,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: _new!.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 20),
                  itemBuilder: (_, i) {
                    final p = _new![i], c = Song(id: p.id, title: '', thumb: p.thumb);
                    return GestureDetector(
                      onTap: () => _open(context, SongList(p.title, () => MusicApi.open(p.id), cover: c)),
                      child: SizedBox(
                        width: 162,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          // a record looks out of its sleeve
                          SizedBox(
                            width: 162,
                            height: 144,
                            child: Stack(children: [
                              Positioned(right: 0, top: 9, child: Container(width: 126, height: 126, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0xFF3A3A42), Color(0xFF17171B), Color(0xFF26262C), Color(0xFF111114)], stops: [.3, .55, .8, 1])), child: Center(child: Container(width: 40, height: 40, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle))))),
                              DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x38000000), blurRadius: 12, offset: Offset(3, 4))]), child: Cover(c, size: 144, radius: 20, px: 302)),
                            ]),
                          ),
                          const SizedBox(height: 9),
                          Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: VC.text)),
                          Text(p.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.25, color: VC.sub)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ]),
      );
}

class _TabHead extends StatelessWidget {
  final String text;
  final Widget? end;
  const _TabHead(this.text, [this.end]);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(74, 8, 20, 10), // the way back lies in front of it (see MusicPageHome)
        child: SizedBox(height: 46, child: Row(children: [Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(text, style: TextStyle(fontSize: 38, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -1, color: VC.text)))), if (end != null) end!])),
      );
}

/// A page's top line with the way back.
class _BackHead extends StatelessWidget {
  final String text;
  final List<Widget> end;
  final Color? ink;
  const _BackHead(this.text, {this.end = const [], this.ink});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 14, 6),
        child: Row(children: [
          _Round(Icons.arrow_back_ios_new_rounded, tx('Back'), () => Navigator.of(context).pop(), deep: ink == _white, size: 22, color: ink),
          const SizedBox(width: 12),
          Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.4, color: ink ?? VC.text))),
          ...end,
        ]),
      );
}

class _LibraryTab extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _LibraryTab();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Music.I,
        builder: (context, _) {
          final m = Music.I, week = Taste.I.wrap(7);
          List<Song> art(Iterable<Song> l) => l.where((s) => s.thumb.isNotEmpty).take(2).toList();
          return ListView(padding: EdgeInsets.only(bottom: _under(context, nav: true)), children: [
            _TabHead(tx('Library'), _Round(Icons.add_rounded, tx('New playlist'), () => newList(context), color: VC.green)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Column(children: [
                _LikedCard(m.liked),
                const SizedBox(height: 12),
                _pairs([
                  _ArtTile(tx('Played lately'), Icons.history_rounded, _tones[0].$1, _tones[0].$2, art(m.recent), () => _open(context, SongList(tx('Played lately'), () async => m.recent)), height: 104),
                  _ArtTile(tx('On repeat'), Icons.repeat_rounded, _tones[2].$1, _tones[2].$2, art(Taste.I.most(30)), () => _open(context, SongList(tx('On repeat'), () async => Taste.I.most(30).take(60).toList())), height: 104),
                  if (!isIos)
                    _ArtTile(tx('My phone'), Icons.smartphone_rounded, _tones[1].$1, _tones[1].$2, const [], () => _open(context, SongList(tx('My phone'), () async {
                          final l = await m.local();
                          if (l == null) m.say(tx('Allow the songs of your phone first.'));
                          return l ?? const [];
                        })), height: 104),
                  _ArtTile('Wrapped', Icons.emoji_events_rounded, _tones[3].$1, _tones[3].$2, art([for (final (s, _) in week.songs) s]), () => _open(context, const WrappedPage()), sub: week.minutes > 0 ? '${week.minutes} min' : '', height: 104),
                ]),
              ]),
            ),
            _Singers(tx('Artists'), {...Taste.I.most(), ...m.liked}.toList()),
            _titleRow(tx('Playlists')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: LayoutBuilder(builder: (context, b) {
                final w = (b.maxWidth - 14) / 2;
                Widget cell(Widget pic, String t, String s, VoidCallback f) => SizedBox(
                      width: w,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: f,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: w, height: w, child: pic),
                          const SizedBox(height: 9),
                          Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: VC.text)),
                          Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: VC.sub)),
                        ]),
                      ),
                    );
                return Wrap(spacing: 14, runSpacing: 18, children: [
                  for (final l in m.lists) cell(_Four(l.songs, l.name), l.name, tx('{n} songs', {'n': '${l.songs.length}'}), () => _open(context, OwnList(l))),
                  cell(
                    DecoratedBox(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), color: VC.greenSoft, border: Border.all(color: VC.green.withAlpha(70), width: 1.5)),
                      child: Center(child: Container(width: 58, height: 58, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: const Icon(Icons.link_rounded, color: _white, size: 30))),
                    ),
                    tx('Bring a playlist'),
                    'YouTube Music, Spotify',
                    () => _open(context, const BringList()),
                  ),
                ]);
              }),
            ),
          ]);
        },
      );
}

/// The liked songs: a wide card, their covers behind it.
class _LikedCard extends StatelessWidget {
  final List<Song> liked;
  const _LikedCard(this.liked);
  @override
  Widget build(BuildContext context) {
    final l = liked.where((s) => s.thumb.isNotEmpty).take(5).toList();
    return _calm(
      context,
      GestureDetector(
        onTap: () => _open(context, const SongList.liked()),
        child: Container(
          height: 148,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(32), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.I.card), boxShadow: [BoxShadow(color: VC.green.withAlpha(60), blurRadius: 24, offset: const Offset(0, 10))]),
          child: Stack(children: [
            if (l.isEmpty) Positioned(right: -8, bottom: -22, child: Transform.rotate(angle: -.2, child: Icon(Icons.favorite_rounded, size: 150, color: _white.withAlpha(38)))),
            for (final (i, s) in l.reversed.indexed)
              Positioned(
                right: -14 + (l.length - 1 - i) * 34.0,
                top: 22,
                child: Opacity(opacity: 1 - (l.length - 1 - i) * .13, child: Transform.rotate(angle: .16 - (l.length - 1 - i) * .05, child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 14, offset: Offset(-4, 4))]), child: Cover(s, size: 104, radius: 20, px: 302)))),
              ),
            Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Look.I.card[1], Look.I.card[1].withAlpha(0)], stops: const [.22, .7])))),
            Positioned(
              left: 20,
              top: 18,
              bottom: 16,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tx('Liked'), style: const TextStyle(color: _white, fontSize: 27, height: 1.1, letterSpacing: -.6, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(tx('{n} songs', {'n': '${liked.length}'}), style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 15.5)),
                const Spacer(),
                if (liked.isNotEmpty)
                  Material(color: _white, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: () => Music.I.play(liked), child: const SizedBox(width: 48, height: 48, child: Icon(Icons.play_arrow_rounded, color: Color(0xFF111114), size: 30))))
                else
                  const Icon(Icons.favorite_rounded, color: _white, size: 30),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

Future<String?> _ask(BuildContext context, String title, {String start = '', String hint = '', int max = 40, TextInputType? type}) {
  final c = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: VC.dialog,
      title: Text(title),
      content: TextField(controller: c, autofocus: true, maxLength: max, keyboardType: type, decoration: InputDecoration(hintText: hint, counterText: ''), onSubmitted: (v) => Navigator.pop(d, v.trim())),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('cancel'))), TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text(tx('OK')))],
    ),
  );
}

Future<MyList?> newList(BuildContext context, [Song? first]) async {
  final n = await _ask(context, tx('New playlist'), hint: tx('Name'));
  if (n == null || n.isEmpty) return null;
  final l = MyList(n, [if (first != null) first]);
  Music.I.lists.insert(0, l);
  Music.I.saveLists();
  return l;
}

/// What can be done with a song (hold it).
Future<void> songMenu(BuildContext context, Song s) async {
  HapticFeedback.selectionClick();
  final m = Music.I;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: VC.dialog,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      Widget row(IconData i, String t, VoidCallback f) => ListTile(leading: Icon(i, color: VC.green), title: Text(t, style: TextStyle(color: VC.text)), onTap: () {
            Navigator.pop(sheet);
            f();
          });
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(leading: Cover(s, size: 50), title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: VC.text)), subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub))),
            row(Icons.playlist_play_rounded, tx('Play next'), () {
              m.add(s);
              _say(context, tx('Added'));
            }),
            row(m.isLiked(s) ? Icons.favorite_rounded : Icons.favorite_border_rounded, m.isLiked(s) ? tx('Not liked any more') : tx('Like'), () => m.like(s)),
            row(Icons.playlist_add_rounded, tx('Add to a playlist'), () => _toList(context, s)),
            if (!s.isLocal) row(Icons.auto_awesome_rounded, tx('Songs like this'), () => m.play([s])),
            if (!s.isLocal && Social.I.me != null) row(Icons.send_rounded, tx('Send to a friend'), () => _open(context, PickFriend(s))),
          ]),
        ),
      );
    },
  );
}

Future<void> _toList(BuildContext context, Song s) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
          child: ListView(shrinkWrap: true, children: [
            ListTile(
              leading: Icon(Icons.add_circle_rounded, color: VC.green, size: 30),
              title: Text(tx('New playlist'), style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)),
              onTap: () async {
                Navigator.pop(sheet);
                if (await newList(context, s) != null && context.mounted) _say(context, tx('Added'));
              },
            ),
            for (final l in Music.I.lists)
              ListTile(
                leading: Cover(l.songs.firstOrNull, size: 42),
                title: Text(l.name, style: TextStyle(color: VC.text)),
                onTap: () {
                  Music.I.addTo(l, s);
                  Navigator.pop(sheet);
                  _say(context, tx('Added'));
                },
              ),
          ]),
        ),
      ),
    );

/// An own playlist: play, rename, take songs out, delete.
class OwnList extends StatelessWidget {
  final MyList list;
  const OwnList(this.list, {super.key});
  @override
  Widget build(BuildContext context) => _Shell((context) => ListView(padding: EdgeInsets.fromLTRB(0, 0, 0, _under(context)), children: [
        _BackHead(list.name, end: [
          PopupMenuButton<int>(
            icon: Icon(Icons.more_vert_rounded, color: VC.text),
            color: VC.dialog,
            onSelected: (v) async {
              if (v == 0) {
                final n = await _ask(context, tx('Rename'), start: list.name);
                if (n != null && n.isNotEmpty) {
                  list.name = n;
                  Music.I.saveLists();
                }
              } else {
                Navigator.of(context).pop();
                Music.I.lists.remove(list);
                Music.I.saveLists();
              }
            },
            itemBuilder: (_) => [PopupMenuItem(value: 0, child: Text(tx('Rename'))), PopupMenuItem(value: 1, child: Text(tx('Delete'), style: TextStyle(color: VC.red)))],
          ),
          if (list.songs.isNotEmpty) _PlayAll(list.songs),
        ]),
        if (list.songs.isEmpty) Padding(padding: const EdgeInsets.only(top: 90), child: Center(child: Text(tx('Hold a song to add it here'), style: TextStyle(color: VC.sub)))),
        for (final (i, s) in list.songs.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Dismissible(
              key: ValueKey(s.id),
              direction: DismissDirection.endToStart,
              background: Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(right: 20), child: Icon(Icons.delete_outline_rounded, color: VC.red))),
              onDismissed: (_) {
                list.songs.remove(s);
                Music.I.saveLists();
              },
              child: SongRow(s, onTap: () => Music.I.play(list.songs, i)),
            ),
          ),
      ]));
}

class _PlayAll extends StatelessWidget {
  final List<Song> songs;
  const _PlayAll(this.songs);
  @override
  Widget build(BuildContext context) => Tooltip(message: tx('Play'), child: Material(color: VC.green, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: () => Music.I.play(songs), child: const SizedBox(width: 48, height: 48, child: Icon(Icons.play_arrow_rounded, color: _white, size: 29)))));
}

/// A playlist from YouTube Music or Spotify, by its link.
class BringList extends StatefulWidget {
  const BringList({super.key});
  @override
  State<BringList> createState() => _BringListState();
}

class _BringListState extends State<BringList> {
  final _c = TextEditingController();
  String _name = '', _err = '';
  List<Song> _all = [];
  final _found = <int, Song?>{};
  bool _busy = false;
  int _run = 0;

  @override
  void dispose() {
    _run++;
    _c.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    FocusScope.of(context).unfocus();
    final run = ++_run;
    setState(() {
      _busy = true;
      _err = '';
      _all = [];
      _found.clear();
    });
    try {
      final (name, l, ready) = await MusicApi.shared(_c.text);
      if (!mounted || run != _run) return;
      if (l.isEmpty) throw Exception('empty');
      setState(() => (_name = name, _all = l));
      if (ready) {
        for (final (i, s) in l.indexed) {
          _found[i] = s;
        }
      } else {
        for (var i = 0; i < l.length; i++) {
          Song? s;
          try {
            s = await MusicApi.match(l[i]);
          } catch (_) {}
          if (!mounted || run != _run) return;
          setState(() => _found[i] = s);
        }
      }
    } on FormatException {
      if (mounted) _err = tx('Paste a playlist link of YouTube Music or Spotify.');
    } catch (_) {
      if (mounted) _err = tx('This playlist could not be opened. Is it public?');
    }
    if (mounted && run == _run) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ok = [for (final s in _found.values) if (s != null) s];
    return _Shell((context) => Column(children: [
          _BackHead(tx('Bring a playlist')),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(20, 14, 20, _under(context)), children: [
              FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Glass(radius: 28, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), child: Text('YouTube Music\nSpotify', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, height: 1.6, color: VC.text))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Icon(Icons.arrow_forward_rounded, color: VC.green, size: 30)),
                Container(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36), decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(28)), child: const Text('Zanora', style: TextStyle(color: _white, fontWeight: FontWeight.w800))),
              ])),
              const SizedBox(height: 20),
              Glass(
                radius: 27,
                padding: const EdgeInsets.only(left: 18, right: 5),
                child: Row(children: [
                  Expanded(child: TextField(controller: _c, keyboardType: TextInputType.url, onChanged: (_) => setState(() {}), onSubmitted: (_) => _go(), style: TextStyle(color: VC.text), decoration: InputDecoration(hintText: tx('Paste the playlist link'), border: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 16)))),
                  _Round(Icons.arrow_forward_rounded, tx('OK'), _busy || _c.text.trim().isEmpty ? null : _go, bare: true, color: VC.green),
                ]),
              ),
              if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err, style: TextStyle(color: VC.red))),
              if (_busy && _all.isEmpty) const _Wait(height: 120),
              if (_all.isNotEmpty) ...[
                const SizedBox(height: 20),
                Row(children: [Expanded(child: Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: VC.text))), Text('${ok.length} / ${_all.length}', style: TextStyle(fontWeight: FontWeight.w800, color: VC.green))]),
                const SizedBox(height: 10),
                ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: _found.length / _all.length, minHeight: 7, color: VC.green, backgroundColor: VC.text.withAlpha(25))),
                const SizedBox(height: 14),
                if (!_busy && ok.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GreenButton(tx('Save playlist'), onPressed: () {
                      final l = MyList(_name.length > 60 ? _name.substring(0, 60) : _name, ok);
                      Music.I.lists.insert(0, l);
                      Music.I.saveLists();
                      Navigator.of(context).pushReplacement(smoothRoute(OwnList(l)));
                    }),
                  ),
                for (final (i, s) in _all.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Cover(_found[i] ?? s, size: 46),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)), Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub))])),
                      Icon(!_found.containsKey(i) ? Icons.more_horiz_rounded : _found[i] != null ? Icons.check_circle_rounded : Icons.search_off_rounded, color: _found[i] != null ? VC.green : VC.sub, size: 22),
                    ]),
                  ),
              ],
            ]),
          ),
        ]));
  }
}

/// Wrapped: made on this phone from what was played here.
class WrappedPage extends StatefulWidget {
  const WrappedPage({super.key});
  @override
  State<WrappedPage> createState() => _WrappedPageState();
}

class _WrappedPageState extends State<WrappedPage> {
  int _days = 7;
  @override
  Widget build(BuildContext context) {
    final w = Taste.I.wrap(_days), best = w.songs.firstOrNull, most = w.hours.fold(1, math.max);
    const soft = Color(0xFFD6CFF5);
    Widget box(String a, String b, Color bg, Color ink) => Expanded(child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(26)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: ink)), Text(b, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink))])));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barsFor(true, const Color(0xFF231A4D)),
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4A3B96), Color(0xFF231A4D)])),
          child: SafeArea(
            child: ListView(children: [
              _BackHead('Wrapped', ink: _white, end: [
                if (w.minutes > 0)
                  _Round(Icons.ios_share_rounded, tx('Share'), () => const MethodChannel('zane/media').invokeMethod('shareText', {'text': '🎧 Zanora Music\n${w.minutes} min${best == null ? '' : '\n🎵 ${best.$1.title} – ${best.$1.artist}'}${w.streak > 1 ? '\n🔥 ${w.streak} days' : ''}\nhttps://zanebot.online'}).catchError((_) => null), deep: true, size: 21),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, children: [
                    for (final (d, t) in [(7, tx('Week')), (30, tx('Month')), (365, tx('Year')), (0, tx('All'))])
                      ChoiceChip(label: Text(t), selected: _days == d, showCheckmark: false, side: BorderSide.none, shape: const StadiumBorder(), backgroundColor: _white.withAlpha(36), selectedColor: const Color(0xFFF2B33D), labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _days == d ? const Color(0xFF3A2600) : _white), onSelected: (_) => setState(() => _days = d)),
                  ]),
                  const SizedBox(height: 20),
                  FittedBox(child: Text('${w.minutes}'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},'), style: const TextStyle(fontSize: 92, height: 1, fontWeight: FontWeight.w800, letterSpacing: -4, color: _white))),
                  Text(tx('minutes'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: soft)),
                  const SizedBox(height: 20),
                  if (best == null)
                    Text(tx('Listen to some songs first.'), style: const TextStyle(color: soft, fontSize: 16))
                  else ...[
                    Glass(deep: true, radius: 26, onTap: () => Music.I.play([best.$1]), padding: const EdgeInsets.all(14), child: Row(children: [Cover(best.$1, size: 78, radius: 18, px: 302), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(best.$1.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 19, fontWeight: FontWeight.w800)), Text(tx('Top song'), style: const TextStyle(color: soft))]))])),
                    const SizedBox(height: 12),
                    Row(children: [box('${w.streak}', tx('days in a row'), const Color(0xFFF2B33D), const Color(0xFF3A2600)), const SizedBox(width: 12), box(w.artists.firstOrNull?.$1 ?? '–', tx('Top artist'), const Color(0xFFF5C4B3), const Color(0xFF4A1B0C))]),
                    const SizedBox(height: 18),
                    for (final (i, (s, n)) in w.songs.indexed.skip(1))
                      Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [SizedBox(width: 30, child: Text('${i + 1}', style: const TextStyle(color: soft, fontSize: 18, fontWeight: FontWeight.w800))), Cover(s, size: 42, radius: 12), const SizedBox(width: 12), Expanded(child: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontWeight: FontWeight.w700))), Text('$n min', style: const TextStyle(color: soft, fontSize: 13))])),
                    const SizedBox(height: 22),
                    SizedBox(height: 90, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [for (final h in w.hours) Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 1.5), height: 4 + 84 * h / most, decoration: BoxDecoration(color: h == most ? const Color(0xFFF2B33D) : const Color(0xFF8576D6), borderRadius: BorderRadius.circular(4))))])),
                    const SizedBox(height: 6),
                    const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('12am', style: TextStyle(color: soft, fontSize: 12)), Text('12pm', style: TextStyle(color: soft, fontSize: 12)), Text('11pm', style: TextStyle(color: soft, fontSize: 12))]),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
