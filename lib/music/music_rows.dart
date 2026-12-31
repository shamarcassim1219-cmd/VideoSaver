part of 'music_page.dart';

/// A coloured card with the covers of its songs in the corner. Without songs: its sign, big and quiet.
class _ArtTile extends StatelessWidget {
  final String text, sub;
  final IconData icon;
  final Color a, ink;
  final List<Song> art;
  final VoidCallback onTap;
  final double height;
  final double? width;
  const _ArtTile(this.text, this.icon, this.a, this.ink, this.art, this.onTap, {this.sub = '', this.height = 112, this.width});

  @override
  Widget build(BuildContext context) => _calm(
        context,
        SizedBox(
          width: width,
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(a, _white, .22)!, Color.lerp(a, Colors.black, .06)!])),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  child: Stack(clipBehavior: Clip.none, children: [
                    if (art.isEmpty)
                      Positioned(right: -height * .08, bottom: -height * .1, child: Transform.rotate(angle: -.18, child: Icon(icon, size: height * .72, color: ink.withAlpha(46))))
                    else
                      for (final (i, s) in art.take(2).toList().reversed.indexed)
                        Positioned(
                          right: (art.length > 1 && i == 0 ? height * .34 : -height * .08),
                          bottom: (art.length > 1 && i == 0 ? -height * .20 : -height * .12),
                          child: Transform.rotate(
                            angle: art.length > 1 && i == 0 ? -.2 : .2,
                            child: DecoratedBox(
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 5))]),
                              child: Cover(s, size: height * .62, radius: 16, px: 302),
                            ),
                          ),
                        ),
                    Positioned(
                      left: 15,
                      top: 13,
                      right: 12,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 18.5, height: 1.15, letterSpacing: -.3, fontWeight: FontWeight.w800)),
                        if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withAlpha(190), fontSize: 14, fontWeight: FontWeight.w600))),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Two of them in a row, for as many as there are.
Widget _pairs(List<Widget> l) => Column(children: [
      for (var i = 0; i < l.length; i += 2)
        Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: Row(children: [Expanded(child: l[i]), const SizedBox(width: 12), Expanded(child: i + 1 < l.length ? l[i + 1] : const SizedBox())])),
    ]);

/// The rows ask for more songs while somebody swipes.
mixin _Endlessly<T extends StatefulWidget> on State<T> {
  Shelf get shelf;
  @override
  void initState() {
    super.initState();
    shelf.addListener(_new);
  }

  void _new() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    shelf.removeListener(_new);
    super.dispose();
  }

  /// [i] is on the screen now.
  Song here(int i, {int ahead = 6}) {
    final s = shelf.songs[i];
    Shown.I.saw(s);
    if (shelf.quick) Shown.I.sawTrend(s);
    if (i >= shelf.songs.length - ahead && !shelf.busy && !shelf.dry) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) shelf.more().catchError((_) {});
      });
    }
    return s;
  }

  bool get tail => !shelf.dry;
}

class _TailWait extends StatelessWidget {
  final double width;
  const _TailWait(this.width);
  @override
  Widget build(BuildContext context) => SizedBox(width: width, child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: VC.green))));
}

/// Trending: big cards. The one in the middle is the biggest, the next ones wait at its side, and there is always a next one.
class _BigCards extends StatefulWidget {
  final Shelf shelf;
  const _BigCards(this.shelf, {super.key});
  @override
  State<_BigCards> createState() => _BigCardsState();
}

class _BigCardsState extends State<_BigCards> with _Endlessly {
  @override
  Shelf get shelf => widget.shelf;
  final _pc = PageController(viewportFraction: .8);
  Timer? _warm;

  @override
  void initState() {
    super.initState();
    Music.I.warm(shelf.songs.take(2));
  }

  @override
  void dispose() {
    _warm?.cancel();
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = shelf.songs, side = math.min(MediaQuery.sizeOf(context).width * .8 - 12, 380.0);
    return _calm(
      context,
      SizedBox(
        height: side * 1.04,
        child: PageView.builder(
          controller: _pc,
          onPageChanged: (i) {
            _Fresh.touched = DateTime.now();
            _warm?.cancel();
            _warm = Timer(const Duration(milliseconds: 700), () {
              if (mounted && i < shelf.songs.length) Music.I.warm([shelf.songs[i]]);
            });
          },
          clipBehavior: Clip.none,
          itemCount: l.length + (tail ? 1 : 0),
          itemBuilder: (context, i) => AnimatedBuilder(
            animation: _pc,
            builder: (_, child) {
              final at = _pc.hasClients && _pc.position.haveDimensions ? (_pc.page ?? 0) : _pc.initialPage.toDouble(), d = (i - at).clamp(-1.0, 1.0);
              return Transform(
                alignment: d < 0 ? Alignment.centerRight : Alignment.centerLeft,
                transform: Matrix4.diagonal3Values(1 - .1 * d.abs(), 1 - .1 * d.abs(), 1),
                child: Opacity(opacity: 1 - .28 * d.abs(), child: child),
              );
            },
            child: i >= l.length ? const _TailWait(80) : Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: _BigCard(here(i, ahead: 4), i, () => Music.I.now == l[i] ? Music.I.toggle() : Music.I.play([l[i]]))),
          ),
        ),
      ),
    );
  }
}

class _BigCard extends StatelessWidget {
  final Song song;
  final int i;
  final VoidCallback onTap;
  // ignore: prefer_const_constructors_in_immutables
  _BigCard(this.song, this.i, this.onTap);
  @override
  Widget build(BuildContext context) {
    final on = Music.I.now == song;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(34), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 110 : 48), blurRadius: 26, offset: const Offset(0, 12))]),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: Stack(fit: StackFit.expand, children: [
          LayoutBuilder(builder: (_, b) => Cover(song, size: b.maxWidth, height: b.maxHeight, radius: 0, px: 544)),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .22, .52, 1], colors: [Color(0x4D000000), Color(0x00000000), Color(0x00000000), Color(0xD9000000)]))),
          Positioned(left: 20, top: 12, child: Text('${i + 1}', style: const TextStyle(color: _white, fontSize: 46, height: 1.1, letterSpacing: -2, fontWeight: FontWeight.w800, shadows: [Shadow(color: Color(0x66000000), blurRadius: 14)]))),
          Positioned(
            left: 20,
            right: 14,
            bottom: 16,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(song.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 25, height: 1.12, letterSpacing: -.5, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 16)),
                ]),
              ),
              const SizedBox(width: 10),
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(color: _white, shape: BoxShape.circle),
                child: on && Music.I.playing ? const Center(child: _Bars(on: true, tall: 20, color: Color(0xFF111114))) : const Icon(Icons.play_arrow_rounded, color: Color(0xFF111114), size: 34),
              ),
            ]),
          ),
          Positioned.fill(child: Material(type: MaterialType.transparency, child: InkWell(onTap: onTap, onLongPress: () => songMenu(context, song)))),
        ]),
      ),
    );
  }
}

/// A row of covers that never ends.
class _CoverRow extends StatefulWidget {
  final Shelf shelf;
  final double size;
  const _CoverRow(this.shelf, {super.key, this.size = 142});
  @override
  State<_CoverRow> createState() => _CoverRowState();
}

class _CoverRowState extends State<_CoverRow> with _Endlessly {
  @override
  Shelf get shelf => widget.shelf;
  @override
  Widget build(BuildContext context) {
    final l = shelf.songs, z = widget.size;
    if (l.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleRow(tx(shelf.name), () => _open(context, SongList(tx(shelf.name), () async => shelf.songs))),
      _calm(
        context,
        SizedBox(
          height: z + 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: l.length + (tail ? 1 : 0),
            separatorBuilder: (_, __) => const SizedBox(width: 13),
            itemBuilder: (_, i) => i >= l.length
                ? const _TailWait(70)
                : GestureDetector(
                    onTap: () => Music.I.play([l[i]]),
                    onLongPress: () => songMenu(context, l[i]),
                    child: SizedBox(
                      width: z,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 70 : 28), blurRadius: 14, offset: const Offset(0, 6))]), child: Cover(here(i), size: z, radius: 24, px: 302)),
                        const SizedBox(height: 9),
                        Text(l[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: Music.I.now == l[i] ? VC.green : VC.text)),
                        Text(l[i].artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.25, color: VC.sub)),
                      ]),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }
}

/// Three songs under each other, and the next three at the side. Never ends.
class _TripleRow extends StatefulWidget {
  final Shelf shelf;
  const _TripleRow(this.shelf, {super.key});
  @override
  State<_TripleRow> createState() => _TripleRowState();
}

class _TripleRowState extends State<_TripleRow> with _Endlessly {
  @override
  Shelf get shelf => widget.shelf;
  final _pc = PageController(viewportFraction: .88);

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = shelf.songs, n = l.length ~/ 3;
    if (n == 0) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleRow(tx(shelf.name), () => _open(context, SongList(tx(shelf.name), () async => shelf.songs))),
      _calm(
        context,
        SizedBox(
          height: 218,
          child: PageView.builder(
            controller: _pc,
            itemCount: n + (tail ? 1 : 0),
            itemBuilder: (_, p) => p >= n
                ? const _TailWait(70)
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Glass(
                      radius: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                      child: Column(children: [
                        for (var k = 0; k < 3; k++) Expanded(child: Center(child: SongRow(here(p * 3 + k, ahead: 7), onTap: () => Music.I.play([l[p * 3 + k]])))),
                      ]),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }
}

/// The singers of [songs], each with a picture from one of their songs.
class _Singers extends StatelessWidget {
  final String title;
  final List<Song> songs;
  const _Singers(this.title, this.songs);
  @override
  Widget build(BuildContext context) {
    final by = <String, Song>{};
    for (final s in songs) {
      final n = s.artist.split(RegExp(r', | & ')).first.trim();
      if (n.isNotEmpty && s.thumb.isNotEmpty) by.putIfAbsent(n, () => s);
    }
    if (by.length < 3) return const SizedBox.shrink();
    final l = by.entries.take(20).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleRow(title),
      _calm(
        context,
        SizedBox(
          height: 124,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: l.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => _open(context, SongList(l[i].key, () => MusicApi.songs(l[i].key), cover: l[i].value)),
              child: SizedBox(
                width: 90,
                child: Column(children: [
                  Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.green.withAlpha(150), width: 2)), child: Cover(l[i].value, size: 80, radius: 40, px: 226)),
                  const SizedBox(height: 8),
                  Text(l[i].key, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: VC.text)),
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Four covers as one picture (a playlist).
class _Four extends StatelessWidget {
  final List<Song> songs;
  final String name;
  final double radius;
  const _Four(this.songs, this.name, {this.radius = 24});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final w = b.maxWidth;
        if (songs.length < 4) return Cover(songs.firstOrNull ?? Song(id: name, title: ''), size: w, radius: radius, px: 302);
        return ClipRRect(borderRadius: BorderRadius.circular(radius), child: SizedBox(width: w, height: w, child: Wrap(children: [for (final s in songs.take(4)) Cover(s, size: w / 2, radius: 0, px: 226)])));
      });
}

/// The pictures of the moods, looked for once in some days.
class _MoodArt {
  static final got = ValueNotifier<Map<String, List<Song>>>(const {});
  static bool _busy = false;
  static Future<void> load(List<(String, String)> moods) async {
    if (_busy || got.value.length >= moods.length) return;
    _busy = true;
    try {
      final p = await SharedPreferences.getInstance(), j = (jsonDecode(p.getString('moodArt') ?? '{}') as Map), today = Shown.today();
      if (((j['day'] as num?) ?? 0) > today - 4) got.value = {for (final e in ((j['art'] as Map?) ?? const {}).entries) '${e.key}': [for (final s in e.value as List) Song.of(s as Map)]};
      if (got.value.length >= moods.length) return;
      final used = <String>{};
      for (final (name, words) in moods) {
        if (got.value.containsKey(name)) continue;
        final l = (await MusicApi.shelf(words, loved: false)).where((s) => s.thumb.isNotEmpty && used.add(s.thumb)).take(2).toList();
        got.value = {...got.value, name: l};
      }
      await p.setString('moodArt', jsonEncode({'day': today, 'art': {for (final e in got.value.entries) e.key: [for (final s in e.value) s.toJson()]}}));
    } catch (_) {
    } finally {
      _busy = false;
    }
  }
}
