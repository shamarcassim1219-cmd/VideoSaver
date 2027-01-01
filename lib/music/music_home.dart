part of 'music_page.dart';

/// A big card of the row "Top picks": four covers, and whose songs are in it.
class _Pick {
  final String name;
  final List<Song> songs; // the covers and the names come from these
  final Future<List<Song>> Function() load;
  const _Pick(this.name, this.songs, this.load);

  static String who(Song s) => s.artist.split(RegExp(r', | & ')).first.trim();

  /// The first songs that look different.
  List<Song> get art {
    final seen = <String>{};
    return songs.where((s) => s.thumb.isNotEmpty && seen.add(s.thumb)).take(4).toList();
  }

  String get sub {
    final l = {for (final s in songs) if (who(s).isNotEmpty) who(s)}.toList();
    return l.isEmpty ? '' : l.length > 3 ? tx('{a} and more', {'a': l.take(3).join(', ')}) : l.join(', ');
  }
}

/// Mixes of the own singers first; who is new here gets mixes of the rows below.
List<_Pick> _picks() {
  final own = {...Taste.I.most(60), ...Music.I.liked, ...Music.I.recent}.where((s) => !s.isLocal && s.thumb.isNotEmpty).toList();
  final by = <String, List<Song>>{};
  for (final s in own) {
    (by[_Pick.who(s)] ??= []).add(s);
  }
  final out = <_Pick>[], singers = by.values.toList(), n = singers.length >= 9 ? 3 : singers.length >= 5 ? 2 : singers.length >= 2 ? 1 : 0;
  for (var k = 0; k < n; k++) {
    final mine = [for (var i = k; i < singers.length && i < 30; i += n) singers[i]];
    // one song of every singer, then the second ones
    final l = [for (var r = 0; r < 4; r++) for (final x in mine) if (r < x.length) x[r]];
    out.add(_Pick('${tx('Daily mix')} ${k + 1}', l, () async {
      final got = <Song>{...l.take(8)};
      for (final s in (l.take(9).toList()..shuffle()).take(3)) {
        got.addAll((await MusicApi.radio(s.id)).take(14));
      }
      return got.toList()..shuffle();
    }));
  }
  for (final r in _Fresh.rows.skip(n > 1 ? 4 : 0)) {
    if (r.songs.length > 5) out.add(_Pick(tx('{a} mix', {'a': tx(r.name)}), r.songs.reversed.toList(), () async => (await MusicApi.radio(r.songs.last.id)).take(40).toList()));
  }
  final new_ = [for (var i = 0; i < 3; i++) for (final r in _Fresh.rows) ...r.songs.skip(5 + i).take(1)];
  if (new_.length > 3) out.add(_Pick(tx('Discover'), new_, _mixes()[1].$4));
  final again = Taste.I.most(30);
  if (again.length > 3) out.add(_Pick(tx('On repeat'), again, _mixes()[2].$4));
  final old = Taste.I.forgotten();
  if (old.length > 3) out.add(_Pick(tx('Rediscover'), old, _mixes()[3].$4));
  // nobody was heard yet and there are no rows: what everybody plays now
  final top = _Fresh.top.value ?? const <Song>[];
  if (out.isEmpty && top.isNotEmpty) out.add(_Pick(tx('Trending'), top, () async => top));
  return out;
}

/// The mixes: one in the middle, the next ones look in from both sides. [lit]: the song whose colours lie behind the page.
class _MixDeck extends StatefulWidget {
  final List<_Pick> l;
  final ValueNotifier<Song?> lit;
  const _MixDeck(this.l, this.lit);
  @override
  State<_MixDeck> createState() => _MixDeckState();
}

class _MixDeckState extends State<_MixDeck> {
  final _pc = PageController(viewportFraction: .73);
  int _i = 0;

  @override
  void initState() {
    super.initState();
    _light();
  }

  @override
  void didUpdateWidget(_MixDeck old) {
    super.didUpdateWidget(old);
    if (_i >= widget.l.length) _i = math.max(0, widget.l.length - 1);
    _light();
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  /// The cover of every mix, each one another picture when there is one.
  List<Song?> get _faces {
    final used = <String>{};
    return [
      for (final p in widget.l)
        () {
          final s = p.art.where((x) => !used.contains(x.thumb)).firstOrNull ?? p.art.firstOrNull;
          if (s != null) used.add(s.thumb);
          return s;
        }(),
    ];
  }

  void _light() {
    final s = widget.l.isEmpty ? null : _faces[_i];
    if (s == widget.lit.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.lit.value = s;
    });
  }

  double get _at => _pc.hasClients && _pc.position.haveDimensions ? _pc.page ?? 0 : _i.toDouble();

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    if (l.isEmpty) return const SizedBox.shrink();
    final faces = _faces, p = l[_i], z = math.min(MediaQuery.sizeOf(context).width * .71, 320.0);
    void open(_Pick x) => _open(context, SongList(x.name, x.load, mix: x));
    return _calm(
      context,
      Column(children: [
        SizedBox(
          height: z + 34,
          child: PageView.builder(
            controller: _pc,
            clipBehavior: Clip.none,
            itemCount: l.length,
            onPageChanged: (i) {
              HapticFeedback.selectionClick();
              setState(() => _i = i);
              _light();
            },
            itemBuilder: (_, i) => AnimatedBuilder(
              animation: _pc,
              builder: (_, c) {
                final d = (_at - i).abs().clamp(0.0, 1.0);
                return Opacity(opacity: 1 - .45 * d, child: Transform.scale(scale: 1 - .18 * d, child: c));
              },
              child: Center(
                child: Semantics(
                  button: true,
                  label: l[i].name,
                  child: GestureDetector(
                    onTap: () => i == _i ? open(l[i]) : _pc.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic),
                    child: DecoratedBox(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(36), boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 14))]),
                      child: Cover(faces[i] ?? Song(id: l[i].name, title: ''), size: z, radius: 36, px: 544),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => open(p),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            child: Padding(
              key: ValueKey(p.name),
              padding: const EdgeInsets.symmetric(horizontal: 30),
              child: Column(children: [
                Text(p.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 29, height: 1.2, letterSpacing: -.9, fontWeight: FontWeight.w800, color: VC.text)),
                const SizedBox(height: 2),
                Text(p.sub, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.3, color: VC.sub)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _MixPlay(p, key: ValueKey('play ${p.name}')),
        const SizedBox(height: 6),
      ]),
    );
  }
}

/// Three covers, one in front of the two others. [w]: the width of the whole fan.
class _Fan extends StatelessWidget {
  final List<Song> art;
  final String name;
  final double w;
  const _Fan(this.art, this.name, this.w);
  @override
  Widget build(BuildContext context) {
    final mid = w * .64, side = w * .52;
    Widget one(Song? s, double z) => DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(z * .15), boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 22, offset: Offset(0, 10))]),
          child: Cover(s ?? Song(id: name, title: ''), size: z, radius: z * .15, px: 302),
        );
    return SizedBox(
      width: w,
      height: mid,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        if (art.length > 1) Positioned(left: w * .03, child: Transform.rotate(angle: -.16, child: one(art[1], side))),
        if (art.length > 2) Positioned(right: w * .03, child: Transform.rotate(angle: .16, child: one(art[2], side))),
        one(art.firstOrNull, mid),
      ]),
    );
  }
}

/// Plays a mix without opening it: its songs are looked for first.
class _MixPlay extends StatefulWidget {
  final _Pick p;
  const _MixPlay(this.p, {super.key});
  @override
  State<_MixPlay> createState() => _MixPlayState();
}

class _MixPlayState extends State<_MixPlay> {
  bool _busy = false;

  Future<void> _go(bool mixed) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final l = await widget.p.load();
      if (!mounted) return; // another mix was chosen meanwhile
      if (l.isEmpty) {
        _say(context, tx('Nothing here yet'));
      } else {
        if (mixed && !Music.I.shuffle) Music.I.setShuffle();
        Music.I.play(l, mixed ? math.Random().nextInt(l.length) : 0);
      }
    } catch (_) {
      if (mounted) _say(context, tx('No internet. Try again.'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Material(
          color: VC.green,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _go(false),
            child: Container(
              height: 52,
              padding: const EdgeInsets.fromLTRB(24, 0, 32, 0),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 28, height: 28, child: _busy ? Padding(padding: const EdgeInsets.all(4), child: CircularProgressIndicator(strokeWidth: 2.6, color: VC.on)) : Icon(Icons.play_arrow_rounded, color: VC.on, size: 28)),
                const SizedBox(width: 7),
                Text(tx('Play'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: VC.on)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 11),
        _Round(Icons.shuffle_rounded, tx('Shuffle'), () => _go(true), size: 22, box: 52),
      ]);
}

/// The colours of the mix in the middle, behind the top of the first page. It goes up with the page.
class _HomeLight extends StatelessWidget {
  final ValueNotifier<Song?> lit;
  final ScrollController sc;
  const _HomeLight(this.lit, this.sc);
  @override
  Widget build(BuildContext context) {
    // asked from above the safe area: inside it the page is told that there is no bar
    final top = MediaQuery.viewPaddingOf(Scaffold.of(context).context).top, h = (top + MediaQuery.sizeOf(context).width * 1.25).clamp(300.0, 620.0).floorToDouble();
    return Positioned(
      left: 0,
      right: 0,
      top: -top,
      height: h,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: sc,
          builder: (_, c) {
            final y = sc.hasClients ? math.max(0.0, sc.position.pixels) : 0.0;
            return y > h ? const SizedBox.shrink() : Transform.translate(offset: Offset(0, -y), child: c);
          },
          child: ValueListenableBuilder<Song?>(
            valueListenable: lit,
            builder: (_, s, __) => s == null || !Music.I.sound.tint
                ? const SizedBox.shrink()
                : ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, .5, .97], colors: VC.dark ? const [Color(0xF0FFFFFF), Color(0xA6FFFFFF), Color(0x00FFFFFF)] : const [Color(0x4DFFFFFF), Color(0x33FFFFFF), Color(0x00FFFFFF)]).createShader(r),
                    child: SongGlow(s),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The head of a mix: its covers in their own light, the name, and two big buttons.
class _MixHead extends StatelessWidget {
  final _Pick p;
  final List<Song>? l; // null = still looking
  const _MixHead(this.p, this.l);

  static String _long(List<Song> l) {
    final m = l.fold<int>(0, (a, s) => a + s.ms) ~/ 60000;
    return m < 1 ? '' : m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
  }

  @override
  Widget build(BuildContext context) {
    final art = p.art.isNotEmpty ? p.art : [...?l].where((s) => s.thumb.isNotEmpty).take(3).toList();
    final top = MediaQuery.viewPaddingOf(context).top, w = math.min(MediaQuery.sizeOf(context).width, 460.0), songs = l ?? const <Song>[], on = songs.isNotEmpty;
    final time = _long(songs);
    Widget pill(IconData i, String t, bool full, VoidCallback f) => Expanded(
          child: Opacity(
            opacity: on ? 1 : .45,
            child: Material(
              color: full ? VC.green : VC.card,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: on ? f : null,
                child: SizedBox(
                  height: 54,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(i, color: full ? VC.on : VC.text, size: full ? 27 : 22),
                    const SizedBox(width: 8),
                    Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: full ? VC.on : VC.text))),
                  ]),
                ),
              ),
            ),
          ),
        );
    return Stack(children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: (top + w * .58 + 120).floorToDouble(), // half a pixel at its end would be a line
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .45, .97], colors: [Colors.white, Color(0xCCFFFFFF), Color(0x00FFFFFF)]).createShader(r),
          child: SongGlow(art.firstOrNull ?? Song(id: p.name, title: '')),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, top + 10, 20, 12),
        child: Column(children: [
          Align(alignment: Alignment.centerLeft, child: _Round(Icons.arrow_back_rounded, tx('Back'), () => Navigator.of(context).pop(), deep: true)),
          const SizedBox(height: 8),
          _Fan(art, p.name, w * .8),
          const SizedBox(height: 30),
          Text(p.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 35, height: 1.12, letterSpacing: -1.1, fontWeight: FontWeight.w800, color: VC.text)),
          if (p.sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.sub, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.35, color: VC.sub))),
          if (on) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${tx('{n} songs', {'n': '${songs.length}'})}${time.isEmpty ? '' : '  ·  $time'}', style: TextStyle(fontSize: 13.5, color: VC.sub))),
          const SizedBox(height: 20),
          Row(children: [
            pill(Icons.play_arrow_rounded, tx('Play'), true, () => Music.I.play(songs)),
            const SizedBox(width: 11),
            pill(Icons.shuffle_rounded, tx('Shuffle'), false, () {
              if (!Music.I.shuffle) Music.I.setShuffle();
              Music.I.play(songs, math.Random().nextInt(songs.length));
            }),
          ]),
        ]),
      ),
    ]);
  }
}

/// The hello on top of the first page.
class _Hello extends StatelessWidget {
  const _Hello();
  @override
  Widget build(BuildContext context) {
    final k = greetingKey();
    return Padding(
      padding: const EdgeInsets.fromLTRB(76, 8, 16, 0), // the way back lies in front of it (see MusicPageHome)
      child: SizedBox(
        height: 46,
        child: Row(children: [
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(tr(k == 'gNight' ? 'gEvening' : k), maxLines: 1, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.7, color: VC.text)))),
          const SizedBox(width: 8),
          GlassRound(Icons.graphic_eq_rounded, tx('Sound'), () => _open(context, const SoundPage())),
          const SizedBox(width: 8),
          GlassRound(Icons.settings_rounded, tx('Settings'), () => _open(context, const MusicSettings())),
        ]),
      ),
    );
  }
}
