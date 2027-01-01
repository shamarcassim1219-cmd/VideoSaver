part of 'music_page.dart';

class MusicSearch extends StatefulWidget {
  const MusicSearch({super.key});
  @override
  State<MusicSearch> createState() => _MusicSearchState();
}

class _MusicSearchState extends State<MusicSearch> {
  final _c = TextEditingController(), _f = FocusNode();
  Timer? _t;
  Find _what = Find.songs;
  List<Song> _songs = [];
  List<MusicPage> _pages = [];
  List<String> _words = [];
  bool _busy = false, _bad = false, _done = false;
  int _n = 0; // only the newest answer counts

  @override
  void initState() {
    super.initState();
    _Fresh.top.addListener(_set);
    _Fresh.load().catchError((_) {});
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _old = p.getStringList('musicWords') ?? []);
    });
  }

  void _set() {
    if (mounted) setState(() {});
  }

  List<String> _old = []; // what was looked for before
  Future<void> _keep(String w) async {
    _old = [w, ..._old.where((x) => x.toLowerCase() != w.toLowerCase())].take(8).toList();
    (await SharedPreferences.getInstance()).setStringList('musicWords', _old);
  }

  @override
  void dispose() {
    _Fresh.top.removeListener(_set);
    _t?.cancel();
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _t?.cancel();
    setState(() {});
    if (v.trim().isEmpty) {
      _n++;
      setState(() {
        _songs = [];
        _pages = [];
        _words = [];
        _busy = _bad = _done = false;
      });
      return;
    }
    _t = Timer(const Duration(milliseconds: 380), _go);
  }

  Future<void> _go([bool words = true]) async {
    final q = _c.text.trim(), n = ++_n;
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _bad = false;
      if (!words) _words = [];
    });
    if (words) {
      unawaited(MusicApi.suggest(q).then((w) {
        if (mounted && n == _n) setState(() => _words = w.where((x) => x.toLowerCase() != q.toLowerCase()).take(4).toList());
      }).catchError((_) {}));
    }
    try {
      if (_what == Find.songs) {
        final l = await MusicApi.songs(q);
        if (!mounted || n != _n) return;
        _songs = l;
        Music.I.warm(l.take(2));
      } else {
        final l = await MusicApi.pages(q, _what);
        if (!mounted || n != _n) return;
        _pages = l;
      }
      setState(() {
        _busy = false;
        _done = true;
      });
    } catch (_) {
      if (mounted && n == _n) setState(() => (_busy = false, _bad = true));
    }
  }

  /// Before anything is typed: the last words, what is trending, and moods.
  List<Widget> _start(BuildContext context) {
    final top = _Fresh.top.value?.take(10).toList();
    return [
      if (_old.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            for (final w in _old.take(6))
              ActionChip(
                avatar: Icon(Icons.history_rounded, size: 17, color: VC.sub),
                label: Text(w, style: TextStyle(color: VC.text, fontWeight: FontWeight.w600)),
                backgroundColor: VC.card,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                onPressed: () {
                  _c.text = w;
                  setState(() {});
                  _go(false);
                },
              ),
          ]),
        ),
      Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 6), child: Text(tx('Trending'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: VC.text))),
      if (top == null)
        const _Wait(height: 200)
      else
        for (final (i, s) in top.indexed)
          Row(children: [
            SizedBox(width: 38, child: Text('${i + 1}', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: i == 0 ? VC.green : VC.sub))),
            Expanded(child: SongRow(s, onTap: () => Music.I.play([s]))),
          ]),
      Padding(padding: const EdgeInsets.fromLTRB(6, 18, 6, 10), child: Text(tx('Moods'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: VC.text))),
      const _Moods(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final empty = _done && !_busy && (_what == Find.songs ? _songs.isEmpty : _pages.isEmpty);
    return _Shell(
      (context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 16, 8),
          child: Row(children: [
            _Round(Icons.arrow_back_rounded, tx('Back'), () => Navigator.of(context).pop(), bare: true),
            Expanded(
              child: Glass(
                radius: 26,
                padding: const EdgeInsets.only(left: 16, right: 4),
                child: Row(children: [
                  Icon(Icons.search_rounded, color: VC.green, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _c,
                      focusNode: _f,
                      autofocus: true, // the keyboard comes up together with the page
                      textInputAction: TextInputAction.search,
                      onChanged: _typed,
                      onSubmitted: (_) {
                        _t?.cancel();
                        _go(false);
                      },
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: VC.text),
                      decoration: InputDecoration(hintText: tx('Search songs'), border: InputBorder.none, isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 15)),
                    ),
                  ),
                  if (_c.text.isNotEmpty) _Round(Icons.close_rounded, tx('Clear'), () { _c.clear(); _typed(''); _f.requestFocus(); }, bare: true, size: 20, box: 42) else const SizedBox(height: 42),
                ]),
              ),
            ),
          ]),
        ),
        if (_c.text.trim().isNotEmpty)
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              for (final (f, t) in [(Find.songs, tx('Songs')), (Find.artists, tx('Artists')), (Find.playlists, tx('Playlists'))])
                Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 6),
                  child: ChoiceChip(
                    label: Text(t),
                    selected: _what == f,
                    showCheckmark: false,
                    selectedColor: VC.green,
                    backgroundColor: VC.card,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _what == f ? VC.on : VC.text),
                    onSelected: (_) {
                      setState(() => (_what = f, _done = false));
                      _go(false);
                    },
                  ),
                ),
            ]),
          ),
        SizedBox(height: 2, child: _busy ? LinearProgressIndicator(minHeight: 2, color: VC.green, backgroundColor: Colors.transparent) : null),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(14, 4, 14, math.max(120 + MediaQuery.viewPaddingOf(context).bottom, MediaQuery.viewInsetsOf(context).bottom + 20)),
            children: [
              for (final w in _words)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    _c.text = w;
                    _f.unfocus();
                    _go(false);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                    child: Row(children: [Icon(Icons.search_rounded, size: 19, color: VC.sub), const SizedBox(width: 14), Expanded(child: Text(w, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: VC.text)))]),
                  ),
                ),
              if (_c.text.trim().isEmpty) ..._start(context)
              else if (_bad)
                Padding(padding: const EdgeInsets.only(top: 60), child: Column(children: [Text(tx('No internet. Try again.'), style: TextStyle(color: VC.text)), const SizedBox(height: 12), FilledButton(onPressed: () => _go(false), child: Text(tx('Try again')))]))
              else if (empty)
                Padding(padding: const EdgeInsets.only(top: 70), child: Center(child: Text(tx('Nothing found.'), style: TextStyle(color: VC.sub, fontSize: 15))))
              else if (_what == Find.songs)
                // one song is picked out of a search: after it come songs like it, not the other answers
                for (final s in _songs) SongRow(s, onTap: () { _f.unfocus(); _keep(_c.text.trim()); Music.I.play([s]); })
              else
                for (final p in _pages)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    leading: Cover(Song(id: p.id, title: '', thumb: p.thumb), size: 52, radius: _what == Find.artists ? 26 : 14),
                    title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: VC.text)),
                    subtitle: Text(p.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 13)),
                    trailing: Icon(Icons.chevron_right_rounded, color: VC.sub),
                    onTap: () => _open(context, SongList(p.title, () => MusicApi.open(p.id), cover: Song(id: p.id, title: '', thumb: p.thumb))),
                  ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// A list of songs: a playlist, an artist, a row of the first page, the liked ones.
class SongList extends StatefulWidget {
  final String title;
  final Future<List<Song>> Function()? load; // null = the liked songs
  final Song? cover;
  final _Pick? mix; // a mix has its own big head
  const SongList(this.title, this.load, {super.key, this.cover, this.mix});
  const SongList.liked({super.key})
      : title = '',
        load = null,
        cover = null,
        mix = null;
  @override
  State<SongList> createState() => _SongListState();
}

class _SongListState extends State<SongList> {
  List<Song>? _l;
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    _get();
  }

  Future<void> _get() async {
    if (widget.load == null) return;
    if (_bad) setState(() => _bad = false);
    try {
      final l = await widget.load!();
      if (mounted) setState(() => _l = l);
    } catch (_) {
      if (mounted) setState(() => _bad = true);
    }
  }

  @override
  Widget build(BuildContext context) => _Shell(
        (context) {
          final l = widget.load == null ? Music.I.liked : _l;
          final mix = widget.mix;
          return CustomScrollView(slivers: [
            if (mix != null) SliverToBoxAdapter(child: _MixHead(mix, l)) else SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 16, 4),
                child: Row(children: [
                  _Round(Icons.arrow_back_rounded, tx('Back'), () => Navigator.of(context).pop(), bare: true),
                  if (widget.cover != null) Padding(padding: const EdgeInsets.only(right: 12), child: Cover(widget.cover, size: 48)),
                  Expanded(child: Text(widget.load == null ? tx('Liked songs') : widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: VC.text))),
                  if (l != null && l.isNotEmpty) ...[
                    _Round(Icons.shuffle_rounded, tx('Shuffle'), () {
                      if (!Music.I.shuffle) Music.I.setShuffle();
                      Music.I.play(l, math.Random().nextInt(l.length));
                    }, size: 21),
                    const SizedBox(width: 8),
                    Tooltip(message: tx('Play'), child: Material(color: VC.green, shape: CircleBorder(), child: InkWell(customBorder: CircleBorder(), onTap: () => Music.I.play(l), child: SizedBox(width: 50, height: 50, child: Icon(Icons.play_arrow_rounded, color: VC.on, size: 30))))),
                  ],
                ]),
              ),
            ),
            if (_bad)
              SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(top: 80), child: Column(children: [Text(tx('No internet. Try again.'), style: TextStyle(color: VC.text)), const SizedBox(height: 12), FilledButton(onPressed: _get, child: Text(tx('Try again')))])))
            else if (l == null)
              const SliverToBoxAdapter(child: _Wait(height: 260))
            else if (l.isEmpty)
              SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(top: 90), child: Column(children: [Icon(Icons.favorite_border_rounded, size: 46, color: VC.sub), const SizedBox(height: 10), Text(tx('Nothing here yet'), style: TextStyle(color: VC.sub, fontSize: 15))])))
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(14, 6, 14, _under(context)),
                sliver: SliverList.builder(itemCount: l.length, itemBuilder: (_, i) => SongRow(l[i], onTap: () => Music.I.play(l, i))),
              ),
          ]);
        },
        top: widget.mix == null,
      );
}
