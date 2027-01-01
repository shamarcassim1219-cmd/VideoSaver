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
  return out;
}

class _TopPicks extends StatelessWidget {
  final List<_Pick> l;
  const _TopPicks(this.l);
  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width * .655, 300.0);
    return _calm(
      context,
      SizedBox(
        height: w + 70,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: l.length,
          separatorBuilder: (_, __) => const SizedBox(width: 13),
          itemBuilder: (_, i) => SizedBox(width: w, child: _PickCard(l[i])),
        ),
      ),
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

/// Plays a mix right from its card: its songs are looked for first.
class _MixPlay extends StatefulWidget {
  final _Pick p;
  const _MixPlay(this.p);
  @override
  State<_MixPlay> createState() => _MixPlayState();
}

class _MixPlayState extends State<_MixPlay> {
  bool _busy = false;

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final l = await widget.p.load();
      if (!mounted) return;
      l.isEmpty ? _say(context, tx('Nothing here yet')) : Music.I.play(l);
    } catch (_) {
      if (mounted) _say(context, tx('No internet. Try again.'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tx('Play'),
        child: Material(
          color: Look.pearl,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _go,
            child: SizedBox(width: 50, height: 50, child: _busy ? const Padding(padding: EdgeInsets.all(15), child: CircularProgressIndicator(strokeWidth: 2.6, color: Look.ink)) : const Icon(Icons.play_arrow_rounded, color: Look.ink, size: 30)),
          ),
        ),
      );
}

class _PickCard extends StatelessWidget {
  final _Pick p;
  const _PickCard(this.p);
  @override
  Widget build(BuildContext context) {
    final art = p.art;
    return ClipRRect(
      borderRadius: BorderRadius.circular(34),
      child: LayoutBuilder(builder: (context, b) {
        final w = b.maxWidth;
        return Stack(children: [
          Positioned.fill(child: SongGlow(art.firstOrNull ?? Song(id: p.name, title: ''))),
          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(34), border: Border.all(color: _white.withAlpha(30))))),
          Positioned(left: 0, right: 0, top: 26, child: Center(child: _Fan(art, p.name, w * .98))),
          Positioned.fill(child: Material(type: MaterialType.transparency, child: InkWell(onTap: () => _open(context, SongList(p.name, p.load, mix: p))))),
          Positioned(
            left: 20,
            right: 16,
            bottom: 18,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: IgnorePointer(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 25, height: 1.12, letterSpacing: -.6, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text(p.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xC7FFFFFF), fontSize: 14, height: 1.28)),
                  ]),
                ),
              ),
              const SizedBox(width: 10),
              _MixPlay(p),
            ]),
          ),
        ]);
      }),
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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(74, 8, 16, 0), // the way back lies in front of it (see MusicPageHome)
        child: SizedBox(
          height: 46,
          child: Row(children: [
            Expanded(child: Text('Zonara ${tx('Music')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.2, color: VC.sub))),
            GlassRound(Icons.graphic_eq_rounded, tx('Sound'), () => _open(context, const SoundPage())),
            const SizedBox(width: 8),
            GlassRound(Icons.settings_rounded, tx('Settings'), () => _open(context, const MusicSettings())),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(tr(k == 'gNight' ? 'gEvening' : k), maxLines: 1, style: TextStyle(fontSize: 38, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -1.2, color: VC.text))),
      ),
    ]);
  }
}
