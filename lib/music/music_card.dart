part of 'music_page.dart';

/// The song on Home. [fold] 0 = the big picture, 1 = a small bar. The picture moves slowly while the song plays; a tap opens
/// the player, which grows out of this card.
class NowCard extends StatefulWidget {
  final double fold;
  const NowCard({super.key, this.fold = 0});
  @override
  State<NowCard> createState() => _NowCardState();
}

class _NowCardState extends State<NowCard> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(seconds: 16));

  @override
  void initState() {
    super.initState();
    Music.I.start();
    Music.I.addListener(_set);
    _set();
  }

  void _set() {
    if (Music.I.playing) {
      if (!_move.isAnimating) _move.repeat(reverse: true);
    } else {
      _move.stop();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Music.I.removeListener(_set);
    _move.dispose();
    super.dispose();
  }

  void _play(List<Song> recent) => Music.I.now != null ? Music.I.toggle() : recent.isEmpty ? musicAsk.value++ : Music.I.play(recent, 0);

  @override
  Widget build(BuildContext context) {
    final m = Music.I, f = widget.fold, s = m.now ?? (m.recent.isEmpty ? null : m.recent.first);
    double mix(double a, double b) => a + (b - a) * f;
    final r = BorderRadius.circular(mix(34, 26)), b1 = mix(52, 44);
    return _calm(context, LayoutBuilder(
      builder: (context, b) => GestureDetector(
        onTap: () => m.now == null ? musicAsk.value++ : openPlayer(context, grow: true),
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: r, boxShadow: [BoxShadow(color: Colors.black.withAlpha(46), blurRadius: 30, offset: const Offset(0, 14))]),
          child: ClipRRect(
            borderRadius: r,
            child: Stack(fit: StackFit.expand, children: [
              if (s == null)
                DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.I.card)))
              else
                RepaintBoundary(
                  child: ScaleTransition(
                    scale: Tween(begin: 1.02, end: 1.16).animate(CurvedAnimation(parent: _move, curve: Curves.easeInOut)),
                    // one size for every step of the fold: the picture is made only once
                    child: OverflowBox(maxHeight: math.max(b.maxHeight, b.maxWidth), child: Cover(s, size: b.maxWidth, height: math.max(b.maxHeight, b.maxWidth), radius: 0, px: 544)),
                  ),
                ),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xA6000000)], stops: [.25, 1]))),
              if (m.playing && f < .6) Positioned(right: 24, top: 24, child: Opacity(opacity: 1 - f / .6, child: const _Bars(on: true, n: 4, tall: 22))),
              Positioned(
                left: 20,
                right: 14,
                bottom: mix(16, (b.maxHeight - 52) / 2),
                height: 52,
                child: Row(children: [
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s?.title ?? tx('Music'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white, fontSize: mix(24, 19), height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -.4)),
                      Text(s?.artist ?? tx('Songs, lyrics and playlists'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(210), fontSize: 16)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  DecoratedBox(
                    decoration: BoxDecoration(color: _white.withAlpha(60), shape: BoxShape.circle),
                    child: m.now != null ? _PlayIcon(size: 28, box: b1, color: _white) : Tooltip(message: tx('Play'), child: InkResponse(onTap: () => _play(m.recent), child: SizedBox(width: b1, height: b1, child: const Icon(Icons.play_arrow_rounded, color: _white, size: 28)))),
                  ),
                  if (m.now != null) _Round(Icons.fast_forward_rounded, tx('Next'), m.skip, bare: true, size: 30, color: _white),
                ]),
              ),
              if (m.now != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ValueListenableBuilder<int>(
                    valueListenable: m.pos,
                    builder: (_, p, __) => LinearProgressIndicator(value: m.dur <= 0 ? 0 : (p / m.dur).clamp(0, 1), minHeight: 4, color: _white, backgroundColor: _white.withAlpha(40)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    ));
  }
}

/// These cards have a fixed height: very big letters stop growing here.
Widget _calm(BuildContext context, Widget child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1, child: child);

/// How far the songs are scrolled: 0 = the card is big, 1 = it is the bar on top.
double _folded(ScrollController c) => c.hasClients && c.positions.length == 1 ? (c.offset / 300).clamp(0.0, 1.0) : 0;

/// Cuts the list off behind the middle of the little bar.
class _Under extends CustomClipper<Rect> {
  final ScrollController c;
  _Under(this.c) : super(reclip: c);
  @override
  Rect getClip(Size s) => Rect.fromLTRB(0, 40 * Curves.easeInOut.transform(_folded(c)), s.width, s.height);
  @override
  bool shouldReclip(_Under o) => o.c != c;
}

/// Title, search and the big card of the song. While the list is scrolled the title and the search go away and the card
/// slowly becomes a small bar at the top.
class _SongCard extends StatefulWidget {
  static const start = 120.0;
  static double height(BoxConstraints b) => math.min(b.maxWidth - 40, math.max(210, b.maxHeight * .47));

  final ScrollController sc;
  final List<Song> top;
  const _SongCard(this.sc, {required this.top});
  @override
  State<_SongCard> createState() => _SongCardState();
}

class _SongCardState extends State<_SongCard> {
  ScrollController get sc => widget.sc;
  List<Song> get top => widget.top;
  static const start = _SongCard.start;
  // the card lies over the list: a finger that moves on it moves the list
  Drag? _drag;


  @override
  Widget build(BuildContext context) => _calm(context, LayoutBuilder(
        builder: (context, b) => ListenableBuilder(
          listenable: Listenable.merge([sc, Music.I]),
          builder: (context, _) => TweenAnimationBuilder<double>(
            tween: Tween(end: _folded(sc)),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, p, _) => _at(context, b, p * p * (3 - 2 * p)),
          ),
        ),
      ));

  Widget _at(BuildContext context, BoxConstraints b, double e) {
    final m = Music.I, s = m.now ?? (m.recent.isNotEmpty ? m.recent.first : top.firstOrNull);
    double mix(double a, double z) => a + (z - a) * e;
    final h = _SongCard.height(b), w = b.maxWidth;
    final left = mix(20, 72), width = mix(w - 40, w - 72 - 14), tall = mix(h, 62);
    final names = mix(84, 62), pic = mix(width, 46), picH = math.min(mix(h, 46), tall - mix(0, 8));
    void open(BuildContext c) => m.now != null ? openPlayer(c, grow: true) : s == null ? null : m.play(m.recent.isNotEmpty ? m.recent : top, 0);
    return Stack(children: [
      if (e < .6)
        Positioned(
          left: 72,
          right: 20,
          top: 8 - 50 * e,
          child: Opacity(
            opacity: (1 - e * 2).clamp(0.0, 1.0),
            child: Row(children: [
              Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(tx('Music'), style: TextStyle(fontSize: 38, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -1, color: VC.text)))),
              GlassRound(Icons.graphic_eq_rounded, tx('Sound'), () => _open(context, const SoundPage())),
              const SizedBox(width: 8),
              GlassRound(Icons.settings_rounded, tx('Settings'), () => _open(context, const MusicSettings())),
            ]),
          ),
        ),
      if (e < .6)
        Positioned(
          left: 20,
          right: 20,
          top: 62 - 70 * e,
          height: 46,
          child: Opacity(
            opacity: (1 - e * 2).clamp(0.0, 1.0),
            child: Glass(
              radius: 23,
              onTap: () => _open(context, const MusicSearch()),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [Icon(Icons.search_rounded, color: VC.sub, size: 23), const SizedBox(width: 9), Expanded(child: Text(tx('Search songs'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, color: VC.sub)))]),
            ),
          ),
        ),
      Positioned(
        left: left,
        top: mix(start, 1),
        width: width,
        height: tall,
        child: Builder(
          builder: (c) => GestureDetector(
            onTap: () => open(c),
            onVerticalDragStart: (d) => _drag = sc.hasClients ? sc.position.drag(d, () => _drag = null) : null,
            onVerticalDragUpdate: (d) => _drag?.update(d),
            onVerticalDragEnd: (d) => _drag?.end(d),
            onVerticalDragCancel: () => _drag?.cancel(),
            onLongPress: s == null ? null : () => songMenu(context, s),
            child: DecoratedBox(
              decoration: glass(mix(30, 31), solid: true),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(mix(30, 31)),
                child: Stack(children: [
                  Positioned(left: mix(0, 8), top: mix(0, 8), child: Cover(s, size: pic, height: picH, radius: mix(0, 23), px: 544)),
                  // the names stand on glass while the card is big
                  if (e < 1) Positioned(left: 0, right: 0, bottom: 0, height: names, child: Opacity(opacity: ((1 - e) * 5).clamp(0.0, 1.0), child: DecoratedBox(decoration: BoxDecoration(color: VC.dark ? const Color(0xEB1C1C20) : const Color(0xEBFFFFFF))))),
                  Positioned(
                    left: mix(20, 66),
                    right: mix(76, 62),
                    bottom: 0, // the names stay at the bottom of the card all the way
                    height: names,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: mix(25, 18), height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text)),
                      Text(s?.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: mix(17, 15.5), color: VC.sub)),
                    ]),
                  ),
                  if (s != null)
                    Positioned(
                      right: mix(14, 9),
                      bottom: mix(18, 7),
                      child: m.now != null ? _PlayIcon(size: 34, box: 48, color: VC.text) : Tooltip(message: tx('Play'), child: InkResponse(onTap: () => open(c), child: SizedBox(width: 48, height: 48, child: Icon(Icons.play_arrow_rounded, size: 34, color: VC.text)))),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// One song on the Songs page: the cover, the names and a thin line under them.
class _SongLine extends StatelessWidget {
  final Song song;
  final VoidCallback onTap;
  const _SongLine(this.song, this.onTap);
  @override
  Widget build(BuildContext context) {
    final on = Music.I.now == song;
    return InkWell(
      onTap: onTap,
      onLongPress: () => songMenu(context, song),
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 12),
        child: Row(children: [
          Cover(song, size: 58, radius: 11),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              constraints: const BoxConstraints(minHeight: 74),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: VC.rowLine, width: .6))),
              child: Row(children: [
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? VC.green : VC.text)),
                    Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: VC.sub)),
                  ]),
                ),
                if (on)
                  SizedBox(width: 46, child: _Bars(on: Music.I.playing, color: VC.green))
                else
                  _Round(Icons.add_rounded, tx('Play next'), () {
                    Music.I.add(song);
                    _say(context, tx('Added'));
                  }, bare: true, color: VC.chevron),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The player grows out of the card that was tapped and goes back into it.
class _Grow extends CustomClipper<RRect> {
  final Animation<double> a;
  final Rect from;
  final double round;
  _Grow(this.a, this.from, this.round) : super(reclip: a);
  @override
  RRect getClip(Size s) => RRect.lerp(RRect.fromRectAndRadius(from, Radius.circular(round)), RRect.fromRectAndRadius(Offset.zero & s, Radius.zero), a.value)!;
  @override
  bool shouldReclip(_Grow o) => o.from != from;
}
