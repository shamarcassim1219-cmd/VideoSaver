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
        height: w + 82,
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

class _PickCard extends StatelessWidget {
  final _Pick p;
  const _PickCard(this.p);
  @override
  Widget build(BuildContext context) {
    final art = p.art, base = Color.lerp(Look.tones(art.firstOrNull?.id ?? p.name)[1], const Color(0xFF121216), .35)!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
        color: base,
        child: LayoutBuilder(builder: (context, b) {
          final w = b.maxWidth;
          return Stack(children: [
            Positioned(left: 0, right: 0, top: 0, height: w, child: _Four(art, p.name, radius: 0)),
            Positioned(left: 0, right: 0, top: w * .42, height: w * .58 + 1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, .72, 1], colors: [base.withAlpha(0), base.withAlpha(215), base])))),
            Positioned(
              left: 18,
              right: 16,
              bottom: 16,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tx('Made for you').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xC7FFFFFF), fontSize: 13, letterSpacing: .6, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 24, height: 1.15, letterSpacing: -.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('${p.sub}\n', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xD1FFFFFF), fontSize: 15.5, height: 1.25)),
              ]),
            ),
            Positioned.fill(child: Material(type: MaterialType.transparency, child: InkWell(onTap: () => _open(context, SongList(p.name, p.load, cover: art.firstOrNull))))),
          ]);
        }),
      ),
    );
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
            Expanded(child: Text('Zanora ${tx('Music')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.2, color: VC.sub))),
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
