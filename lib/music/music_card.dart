part of 'music_page.dart';

/// The song on Home. [fold] 0 = the disc with a wave and buttons, 1 = a small bar. The disc turns while the song plays; a tap
/// opens the player, which grows out of this card.
class NowCard extends StatefulWidget {
  final double fold;
  const NowCard({super.key, this.fold = 0});
  @override
  State<NowCard> createState() => _NowCardState();
}

class _NowCardState extends State<NowCard> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(seconds: 12));

  @override
  void initState() {
    super.initState();
    Music.I.start();
    Music.I.addListener(_set);
    _set();
  }

  void _set() {
    if (Music.I.playing && !Music.I.loading) {
      if (!_turn.isAnimating) _turn.repeat();
    } else {
      _turn.stop();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Music.I.removeListener(_set);
    _turn.dispose();
    super.dispose();
  }

  void _play(List<Song> recent) => Music.I.now != null ? Music.I.toggle() : recent.isEmpty ? musicAsk.value++ : Music.I.play(recent, 0);

  Widget _button(double box, double icon) => DecoratedBox(
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _pearl),
        child: Music.I.now != null
            ? _PlayIcon(size: icon, box: box, color: Look.ink)
            : Tooltip(message: tx('Play'), child: InkResponse(onTap: () => _play(Music.I.recent), child: SizedBox(width: box, height: box, child: Icon(Icons.play_arrow_rounded, color: Look.ink, size: icon)))),
      );

  Widget _names(Song? s, double size) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s?.title ?? tx('Music'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white, fontSize: size, height: 1.25, fontWeight: FontWeight.w600, letterSpacing: -.3)),
        Text(s?.artist ?? tx('Songs, lyrics and playlists'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(195), fontSize: size - 3, height: 1.35)),
      ]);

  @override
  Widget build(BuildContext context) {
    final m = Music.I, f = widget.fold, s = m.now ?? SongStage.pick ?? (m.recent.isEmpty ? null : m.recent.first);
    double mix(double a, double b) => a + (b - a) * f;
    final r = BorderRadius.circular(mix(32, 26)), here = m.now != null;
    return _calm(context, LayoutBuilder(
      builder: (context, b) {
        final h = b.maxHeight, disc = mix((h - 32).clamp(48.0, 124.0), 48), side = mix(18, 11), low = h < 132; // no room for the wave
        return GestureDetector(
          onTap: () => m.now == null ? musicAsk.value++ : openPlayer(context, grow: true),
          child: ClipRRect(
            borderRadius: r,
            child: Stack(fit: StackFit.expand, children: [
              if (s == null) const ColoredBox(color: Color(0xFF29292A)) else SongGlow(s),
              Positioned(left: side, top: (h - disc) / 2, width: disc, height: disc, child: FittedBox(child: RotationTransition(turns: _turn, child: _Plate(s)))),
              if (f < .5)
                Positioned(
                  left: side + disc + 16,
                  right: 16,
                  top: 0,
                  bottom: 0,
                  child: Opacity(
                    opacity: 1 - f * 2,
                    // while it folds there is less room than it needs: it fades away as it is
                    child: OverflowBox(minHeight: 0, maxHeight: 200, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _names(s, 17),
                      if (!low) ...[const SizedBox(height: 7), SizedBox(height: 24, width: double.infinity, child: _Wave(s, bars: 30))],
                      SizedBox(height: low ? 4 : 7),
                      Row(children: [
                        if (here) _Round(Icons.skip_previous_rounded, tx('Previous'), m.back, bare: true, size: 28, box: 42, color: _white),
                        if (here) const SizedBox(width: 6),
                        _button(44, 26),
                        if (here) const SizedBox(width: 6),
                        if (here) _Round(Icons.skip_next_rounded, tx('Next'), m.skip, bare: true, size: 28, box: 42, color: _white),
                      ]),
                    ])),
                  ),
                )
              else
                Positioned(
                  left: side + disc + 13,
                  right: 12,
                  top: 0,
                  bottom: 0,
                  child: Opacity(
                    opacity: f * 2 - 1,
                    child: OverflowBox(minHeight: 0, maxHeight: 70, child: Row(children: [
                      Expanded(child: _names(s, 15.5)),
                      const SizedBox(width: 8),
                      _button(42, 25),
                      if (here) _Round(Icons.skip_next_rounded, tx('Next'), m.skip, bare: true, size: 27, box: 44, color: _white),
                    ])),
                  ),
                ),
            ]),
          ),
        );
      },
    ));
  }
}

/// The song on top of Home: its cover over the whole width, up behind the clock. While it plays the picture moves slowly, two soft
/// lights wander over it and the sound goes along under the name.
class SongStage extends StatefulWidget {
  final double over; // how far it goes up behind the clock
  const SongStage({super.key, this.over = 0});

  /// Nothing plays: the song that stands on top now (null = the last one). The small card shows the same.
  static Song? pick;
  @override
  State<SongStage> createState() => _SongStageState();
}

class _SongStageState extends State<SongStage> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 26));

  @override
  void initState() {
    super.initState();
    Music.I.start();
    Music.I.addListener(_set);
    activeTab.addListener(_back);
  }

  /// Nothing plays: every time somebody comes back here another one of the own songs stands on top.
  bool _away = false;
  List<Song> get _own => {...Music.I.recent.take(30), ...Music.I.liked.take(30)}.toList();
  void _other() {
    final l = [for (final s in _own) if (s != (SongStage.pick ?? Music.I.recent.firstOrNull) && !s.isLocal) s];
    if (l.isNotEmpty) SongStage.pick = l[math.Random().nextInt(l.length)];
  }

  void _back() {
    final here = activeTab.value == 'home' && (ModalRoute.of(context)?.isCurrent ?? true);
    if (here && _away && Music.I.now == null) setState(_other);
    _away = !here;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final here = activeTab.value == 'home' && (ModalRoute.of(context)?.isCurrent ?? true);
    if (here && _away && Music.I.now == null) _other();
    _away = !here;
    _set();
  }

  void _set() {
    if (!mounted) return;
    final go = Music.I.playing && !Music.I.loading && !MediaQuery.disableAnimationsOf(context);
    if (go && !_c.isAnimating) _c.repeat();
    if (!go && _c.isAnimating) _c.stop();
    setState(() {});
  }

  @override
  void dispose() {
    Music.I.removeListener(_set);
    activeTab.removeListener(_back);
    _c.dispose();
    super.dispose();
  }

  /// Softly into the page (dark look); in the light look it is a card with round corners.
  Widget _fade(Widget child) => !VC.dark
      ? child
      : ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .55, .8, 1], colors: [Colors.white, Colors.white, Color(0x59FFFFFF), Color(0x00FFFFFF)]).createShader(r),
          child: child,
        );

  @override
  Widget build(BuildContext context) {
    final m = Music.I, here = m.now != null, s = m.now ?? SongStage.pick ?? (m.recent.isEmpty ? null : m.recent.first);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barsFor(true), // the clock stands on the dark picture, also in the light look
      child: _calm(
        context,
        GestureDetector(
          onTap: () => m.now == null ? musicAsk.value++ : openPlayer(context, grow: true),
          child: LayoutBuilder(
            builder: (context, b) => ClipRRect(borderRadius: VC.dark ? BorderRadius.zero : const BorderRadius.vertical(bottom: Radius.circular(34)), child: Stack(fit: StackFit.expand, children: [
              _fade(ClipRect(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _c,
                    // drawn once; only moved after that
                    child: RepaintBoundary(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 700),
                        child: Cover(s, key: ValueKey(s?.id), size: b.maxWidth, height: b.maxHeight, radius: 0, px: 900),
                      ),
                    ),
                    builder: (_, child) {
                      final a = _c.value * 2 * math.pi;
                      return Stack(fit: StackFit.expand, children: [
                        Transform.translate(offset: Offset(9 * math.sin(a), 7 * math.cos(a)), child: Transform.scale(scale: 1.09 + .04 * math.sin(a * 2), child: child)),
                        for (final (i, k) in const [Color(0x66FFD9A0), Color(0x55B9A5FF)].indexed)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(center: Alignment(.8 * math.cos(a * (i + 1) + i * 2.1), -.35 + .6 * math.sin(a * (2 - i) + i)), radius: .62, colors: [k, k.withAlpha(0)]),
                            ),
                          ),
                      ]);
                    },
                  ),
                ),
              )),
              // dark for the words
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, .3, .62, .86, 1], colors: [const Color(0x8C0E0E0F), const Color(0x140E0E0F), const Color(0x8C0E0E0F), VC.dark ? const Color(0x730E0E0F) : const Color(0xD90E0E0F), VC.dark ? const Color(0x000E0E0F) : const Color(0xE60E0E0F)]),
                ),
              ),
              Positioned(
                left: 22,
                right: 16,
                bottom: VC.dark ? 6 : 16,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(here && m.playing ? tx('Now playing') : s == null ? '' : tx(here || SongStage.pick == null || s == m.recent.firstOrNull ? 'Last played' : 'For you'), style: TextStyle(color: _white.withAlpha(190), fontSize: 13.5, height: 1.2)),
                  const SizedBox(height: 2),
                  Text(s?.title ?? tx('Music'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 28, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -.9)),
                  if (here && b.maxHeight - widget.over > 235) Padding(padding: const EdgeInsets.only(top: 7, right: 6), child: SizedBox(height: 24, width: double.infinity, child: _Wave(s, bars: 46))),
                  Row(children: [
                    Expanded(child: Text(s?.artist ?? tx('Songs, lyrics and playlists'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(205), fontSize: 15.5))),
                    const SizedBox(width: 8),
                    if (here) _Round(Icons.skip_previous_rounded, tx('Previous'), m.back, bare: true, size: 30, box: 46, color: _white),
                    const SizedBox(width: 4),
                    DecoratedBox(
                      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _pearl),
                      child: here
                          ? _PlayIcon(size: 30, box: 54, color: Look.ink)
                          : Tooltip(message: tx('Play'), child: InkResponse(onTap: () => s == null ? musicAsk.value++ : m.play([s, for (final x in _own) if (x != s) x], 0), child: const SizedBox(width: 54, height: 54, child: Icon(Icons.play_arrow_rounded, color: Look.ink, size: 30)))),
                    ),
                    const SizedBox(width: 4),
                    if (here) _Round(Icons.skip_next_rounded, tx('Next'), m.skip, bare: true, size: 30, box: 46, color: _white),
                  ]),
                ]),
              ),
            ])),
          ),
        ),
      ),
    );
  }
}

const _pearl = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFBF4E8), Color(0xFFD9C6A7)]);

/// The cover as a small record.
class _Plate extends StatelessWidget {
  final Song? song;
  const _Plate(this.song);
  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: SizedBox.square(
          dimension: 124,
          child: Stack(alignment: Alignment.center, children: [
            const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Color(0xFF0E0E0F)))),
            Cover(song, size: 112, radius: 56, px: 302),
            Container(width: 26, height: 26, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF111112), border: Border.all(color: Look.pearl, width: 3))),
          ]),
        ),
      );
}

/// The sound of a song as bars. What was played is pearl; the bars move while it plays. [held]: a finger is on it.
class _Wave extends StatefulWidget {
  final Song? song;
  final int bars;
  final double? held;
  const _Wave(this.song, {this.bars = 40, this.held});
  @override
  State<_Wave> createState() => _WaveState();
}

class _WaveState extends State<_Wave> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  List<double> _h = const [];
  String _of = '-';

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _make() {
    final id = '${widget.song?.id} ${widget.bars}';
    if (id == _of) return;
    _of = id;
    final r = math.Random(id.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x3fffffff));
    var v = .5;
    _h = [for (var i = 0; i < widget.bars; i++) v = (v * .45 + r.nextDouble() * .62).clamp(.16, 1.0)];
  }

  @override
  Widget build(BuildContext context) {
    final m = Music.I, on = m.playing && !m.loading;
    _make();
    if (on && !_c.isAnimating) _c.repeat();
    if (!on && _c.isAnimating) _c.stop();
    return RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _WavePaint(_h, _c, on, m.pos, () => widget.held ?? (m.now == null || m.dur <= 0 ? 0 : (m.pos.value / m.dur).clamp(0.0, 1.0)))));
  }
}

class _WavePaint extends CustomPainter {
  final List<double> h;
  final Animation<double> t;
  final bool on;
  final double Function() at;
  _WavePaint(this.h, this.t, this.on, Listenable pos, this.at) : super(repaint: Listenable.merge([t, pos]));

  @override
  void paint(Canvas canvas, Size s) {
    final n = h.length, step = s.width / n, w = math.min(4.0, step * .52), v = at() * n;
    final done = Paint()..color = Look.pearl, rest = Paint()..color = const Color(0x4DFFFFFF);
    for (var i = 0; i < n; i++) {
      final beat = on ? .82 + .18 * math.sin(t.value * 2 * math.pi * (1 + i % 3) + i * 1.7) : .82;
      final x = i * step + (step - w) / 2, tall = math.max(w, h[i] * beat * s.height);
      final bar = RRect.fromRectAndRadius(Rect.fromLTWH(x, (s.height - tall) / 2, w, tall), Radius.circular(w / 2));
      canvas.drawRRect(bar, i + .5 <= v ? done : rest);
    }
  }

  @override
  bool shouldRepaint(_WavePaint o) => true;
}

/// These cards have a fixed height: very big letters stop growing here.
Widget _calm(BuildContext context, Widget child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1, child: child);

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
