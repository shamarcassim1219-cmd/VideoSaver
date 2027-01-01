part of 'music_page.dart';

/// The singers of this person first, then the ones of the trending songs: a round photo each, and rows of "More like …".
class _Artists {
  static final list = ValueNotifier<List<MusicPage>>(const []);
  static final like = ValueNotifier<List<(MusicPage, List<MusicPage>)>>(const []);
  static Future<void>? _going;
  static int _day = 0;

  static List<String> _names() {
    final c = <String, int>{};
    void add(Iterable<Song> l, int n) {
      for (final s in l) {
        final a = _Pick.who(s);
        if (!s.isLocal && a.length > 1) c[a] = (c[a] ?? 0) + n;
      }
    }

    add(Taste.I.most(90).take(40), 6);
    add(Music.I.liked.take(60), 4);
    add(Music.I.recent.take(40), 3);
    add(_Fresh.trending.songs.take(20), 1);
    for (final r in _Fresh.rows) {
      add(r.songs.take(6), 1);
    }
    return (c.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).map((e) => e.key).toList();
  }

  static Map<String, Object?> _out(MusicPage p) => {'i': p.id, 't': p.title, 's': p.sub, 'p': p.thumb};
  static MusicPage _in(Map m) => MusicPage('${m['i']}', '${m['t']}', '${m['s']}', '${m['p']}');

  static Future<void> load({bool again = false}) {
    if (!again && _day == Shown.today() && list.value.isNotEmpty) return Future.value();
    return _going ??= _load().catchError((_) {}).whenComplete(() => _going = null);
  }

  static Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    // photos of singers hardly ever change: one that was looked for is kept
    var kept = <String, dynamic>{};
    try {
      kept = jsonDecode(p.getString('musicArtists') ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    final out = <MusicPage>[], names = _names();
    for (final n in names.take(16)) {
      try {
        final old = kept[n];
        final a = old is Map ? _in(old) : (await MusicApi.pages(n, Find.artists)).where((x) => _same(x.title, n) && x.thumb.isNotEmpty).firstOrNull;
        if (a == null) continue;
        kept[n] = _out(a);
        if (out.any((x) => x.id == a.id)) continue;
        out.add(a);
        if (out.length > list.value.length || out.length > 9) list.value = [...out];
        if (out.length > 9) break;
      } catch (_) {
        break; // no line: what is there stays
      }
    }
    if (out.isEmpty) return;
    list.value = out;
    if (kept.length > 80) kept = {for (final k in kept.keys.skip(kept.length - 60)) k: kept[k]};
    unawaited(p.setString('musicArtists', jsonEncode(kept)));
    final rows = <(MusicPage, List<MusicPage>)>[];
    for (final a in out.take(3)) {
      try {
        final l = (await MusicApi.pages(a.title, Find.playlists)).where((x) => x.thumb.isNotEmpty).take(9).toList();
        if (l.length > 1) rows.add((a, l));
        like.value = [...rows];
      } catch (_) {
        break;
      }
    }
    _day = Shown.today();
  }

  static bool _same(String a, String b) {
    String f(String x) => x.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), '');
    final x = f(a), y = f(b);
    return x.isNotEmpty && y.isNotEmpty && (x.contains(y) || y.contains(x));
  }

  static Song art(MusicPage p) => Song(id: p.id, title: p.title, thumb: p.thumb);

  static void open(BuildContext context, MusicPage p) => _open(context, SongList(p.title, () => MusicApi.open(p.id), cover: art(p)));

  /// Songs of the singer and songs that go with them, mixed.
  static Future<List<Song>> radio(MusicPage a) async {
    final own = await MusicApi.open(a.id), out = <Song>{...own.take(3)};
    for (final s in own.take(2)) {
      out.addAll((await MusicApi.radio(s.id)).take(22));
    }
    return out.toList();
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow();
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<MusicPage>>(
        valueListenable: _Artists.list,
        builder: (context, l, _) => l.length < 3
            ? const SizedBox(height: 4)
            : _calm(
                context,
                Container(
                  height: 102,
                  margin: const EdgeInsets.only(top: 16),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    itemCount: l.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 9),
                    itemBuilder: (_, i) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _Artists.open(context, l[i]),
                      child: SizedBox(
                        width: 76,
                        child: Column(children: [
                          Container(
                            padding: const EdgeInsets.all(3.5),
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.green, width: 2.4)),
                            child: Cover(_Artists.art(l[i]), size: 60, radius: 30, px: 302),
                          ),
                          const SizedBox(height: 7),
                          Text(l[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w600, color: VC.text)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
      );
}

/// More like [n]-th singer: a radio of that singer, then lists around them.
class _MoreLike extends StatelessWidget {
  final int n;
  const _MoreLike(this.n);
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<(MusicPage, List<MusicPage>)>>(
        valueListenable: _Artists.like,
        builder: (context, rows, _) {
          if (n >= rows.length) return const SizedBox.shrink();
          final (a, l) = rows[n];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _Artists.open(context, a),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
                child: Row(children: [
                  Cover(_Artists.art(a), size: 50, radius: 25, px: 120),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tx('More like'), style: TextStyle(fontSize: 14, height: 1.2, color: VC.sub)),
                      Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 23, height: 1.2, letterSpacing: -.5, fontWeight: FontWeight.w800, color: VC.text)),
                    ]),
                  ),
                ]),
              ),
            ),
            _calm(
              context,
              SizedBox(
                height: 204,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: l.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (_, i) => i == 0
                      ? _card(context, _radio(a), '${a.title} ${tx('radio')}', '', () => _open(context, SongList('${a.title} ${tx('radio')}', () => _Artists.radio(a), cover: _Artists.art(a))))
                      : _card(context, Cover(_Artists.art(l[i - 1]), size: 150, radius: 20, px: 302), l[i - 1].title, l[i - 1].sub, () => _Artists.open(context, l[i - 1])),
                ),
              ),
            ),
          ]);
        },
      );

  Widget _card(BuildContext context, Widget art, String name, String sub, VoidCallback onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 150,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            art,
            const SizedBox(height: 9),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: VC.text)),
            if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.25, color: VC.sub)),
          ]),
        ),
      );

  Widget _radio(MusicPage a) => Container(
        width: 150,
        height: 150,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card)),
        child: Stack(alignment: Alignment.center, children: [
          for (final s in const [138.0, 116.0]) Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x33221C14), width: 1.5))),
          Cover(_Artists.art(a), size: 92, radius: 46, px: 302),
          const Positioned(right: 10, bottom: 10, child: Icon(Icons.sensors_rounded, color: VC.onCard, size: 24)),
        ]),
      );
}

@visibleForTesting
void testArtists(List<MusicPage> l) {
  _Artists._day = l.isEmpty ? 0 : Shown.today();
  _Artists.list.value = l;
  _Artists.like.value = [for (final a in l.take(3)) (a, l.reversed.toList())];
}
