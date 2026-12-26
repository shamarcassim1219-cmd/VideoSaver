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
