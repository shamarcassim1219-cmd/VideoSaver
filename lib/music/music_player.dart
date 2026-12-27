part of 'music_page.dart';

bool _playerOpen = false;

/// [grow]: it comes out of the card of this [context]; otherwise it comes up from below.
Future<void> openPlayer(BuildContext context, {bool grow = false}) async {
  if (_playerOpen) return;
  _playerOpen = true;
  Rect? from;
  final box = grow ? context.findRenderObject() : null;
  if (box is RenderBox && box.hasSize) from = box.localToGlobal(Offset.zero, ancestor: Navigator.of(context).context.findRenderObject()) & box.size;
  try {
    await Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: Duration(milliseconds: from == null ? 380 : 620),
      reverseTransitionDuration: Duration(milliseconds: from == null ? 280 : 460),
      pageBuilder: (_, __, ___) => const PlayerPage(),
      transitionsBuilder: (_, a, __, c) {
        if (from == null) return SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)), child: c);
        if (a.isCompleted) return c;
        final t = CurvedAnimation(parent: a, curve: const Cubic(.3, 1, .25, 1), reverseCurve: Curves.easeInCubic);
        return ClipRRect(clipper: _Grow(t, from, 32), child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(t), child: c));
      },
    ));
  } finally {
    _playerOpen = false;
  }
}

/// The big player: the record, a swipe to the side = the cover over the whole page, a button = the words.
class PlayerPage extends StatefulWidget {
  final int tab;
  const PlayerPage({super.key, this.tab = 0});
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late int _tab = widget.tab;
  double _down = 0;
  late final _side = PageController(initialPage: Music.I.look == PlayerLook.full ? 1 : 0);

  @override
  void dispose() {
    _side.dispose();
    super.dispose();
  }

  /// 0 = the record, 1 = the big cover; in between while a finger moves it.
  double get _at => _side.hasClients && _side.position.haveDimensions ? (_side.page ?? 0).clamp(0.0, 1.0) : _side.initialPage.toDouble();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Music.I,
        builder: (context, _) {
          final m = Music.I, s = m.now;
          if (s == null) return const SizedBox.shrink();
          final size = MediaQuery.sizeOf(context);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: barsFor(true, const Color(0xFF141415)),
            child: AnimatedContainer(
              duration: Duration(milliseconds: _down == 0 ? 220 : 0),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(0, _down, 0),
              child: Material(
                color: const Color(0xFF111112),
                child: Stack(children: [
                  const _Behind(deep: true),
                  Positioned.fill(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 260),
                      opacity: _tab == 0 ? 1 : 0,
                      child: AnimatedBuilder(
                        animation: _side,
                        builder: (_, c) => _at < .01 ? const SizedBox.expand() : Opacity(opacity: _at, child: c),
                        child: Stack(children: [
                          Positioned.fill(child: Cover(s, size: size.width, height: size.height, radius: 0, px: 1080)),
                          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x80111112), Color(0x00111112), Color(0xE6111112)], stops: [0, .3, .82])))),
                        ]),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: SafeArea(
                      child: Column(children: [
                        _head(s),
                        Expanded(child: _tab == 0 ? _cover(s) : (_tab == 1 ? _Lyrics(s, key: ValueKey(s.id)) : _Queue())),
                        if (_tab == 0) _title(s),
                        _controls(s),
                        const SizedBox(height: 14),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(children: [
                            _low(Icons.lyrics_outlined, tx('Lyrics'), _tab == 1, () => setState(() => _tab = _tab == 1 ? 0 : 1)),
                            const SizedBox(width: 8),
                            _low(Icons.queue_music_rounded, tx('Up next'), _tab == 2, () => setState(() => _tab = _tab == 2 ? 0 : 2)),
                            const SizedBox(width: 8),
                            _low(Icons.graphic_eq_rounded, tx('Sound'), false, () => _open(context, const SoundPage()), dot: m.sound.on),
                          ]),
                        ),
                        const SizedBox(height: 14),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      );

  Widget _low(IconData i, String t, bool on, VoidCallback f, {bool dot = false}) {
    final c = on ? Look.ink : dot ? Look.pearl : _white;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            f();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(23), color: on ? Look.pearl : _white.withAlpha(28)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 20, color: c), const SizedBox(width: 7), Text(t, style: TextStyle(color: c, fontSize: 14, fontWeight: FontWeight.w600))]),
            ),
          ),
        ),
      ),
    );
  }

  // pulled down on the top or on the cover: it closes
  Widget _pull(Widget c) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: (d) => setState(() => _down = math.max(0, _down + d.delta.dy)),
        onVerticalDragCancel: () => setState(() => _down = 0),
        onVerticalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (_down > 130 || v > 700) {
            Navigator.of(context).pop();
          } else {
            if (_down < 10 && v < -400 && _tab == 0) _tab = 1; // up: the lyrics
            setState(() => _down = 0);
          }
        },
        child: c,
      );

  void _menu(Song s) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: VC.dialog,
        showDragHandle: true,
        builder: (sheet) {
          Widget row(IconData i, String t, VoidCallback f) => ListTile(leading: Icon(i, color: VC.green), title: Text(t, style: TextStyle(color: VC.text)), onTap: () {
                Navigator.pop(sheet);
                f();
              });
          return SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              row(Icons.playlist_add_rounded, tx('Add to a playlist'), () => _toList(context, s)),
              row(Icons.shuffle_on_rounded, tx('Mix'), () => _open(context, const MixPage())),
              if (Social.I.me != null) row(Icons.headphones_rounded, Jam.I.on ? 'Jam' : tx('Start a Jam'), () => Jam.I.on ? _open(context, const JamPage()) : startJam(context)),
              if (Social.I.me != null && !s.isLocal) row(Icons.send_rounded, tx('Send to a friend'), () => _open(context, PickFriend(s))),
              if (!s.isLocal) row(Icons.ondemand_video_rounded, tx('Watch the video'), () {
                if (Music.I.playing) Music.I.toggle();
                launchUrl(Uri.parse('https://www.youtube.com/watch?v=${s.id}'), mode: LaunchMode.externalApplication);
              }),
            ]),
          );
        },
      );

  Widget _head(Song s) => _pull(Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        child: Row(children: [
          _Round(Icons.keyboard_arrow_down_rounded, tx('Close'), () => Navigator.of(context).pop(), deep: true, bare: true, size: 32, color: _white),
          Expanded(
            child: _tab == 0
                ? Text(tx('Playing now'), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(215), fontSize: 14.5, fontWeight: FontWeight.w500))
                : Column(children: [
                    Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 15.5, fontWeight: FontWeight.w600)),
                    Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(190), fontSize: 13)),
                  ]),
          ),
          _Round(Icons.more_horiz_rounded, tx('More'), () => _menu(s), deep: true, bare: true, color: _white),
        ]),
      ));

  Widget _cover(Song s) => _pull(Column(children: [
        Expanded(
          child: PageView(
            controller: _side,
            onPageChanged: (i) => Music.I.setLook(i == 1 ? PlayerLook.full : PlayerLook.vinyl),
            children: [
              LayoutBuilder(builder: (context, b) => Center(child: _Vinyl(s, size: math.min(b.maxWidth - 72, b.maxHeight - 26).clamp(60.0, 420.0)))),
              const SizedBox.expand(),
            ],
          ),
        ),
        ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _side,
            builder: (_, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final i in const [0, 1])
                Container(width: 6 + 12 * (1 - (_at - i).abs()), height: 6, margin: const EdgeInsets.symmetric(horizontal: 3), decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: Color.lerp(_white.withAlpha(80), Look.pearl, 1 - (_at - i).abs()))),
            ]),
          ),
        ),
        const SizedBox(height: 14),
      ]));

  Widget _title(Song s) {
    final liked = Music.I.isLiked(s);
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 14, 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 22, height: 1.25, fontWeight: FontWeight.w600, letterSpacing: -.4)),
            Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(200), fontSize: 15.5)),
          ]),
        ),
        _Round(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, tx('Like'), () => Music.I.like(s), deep: true, bare: true, size: 27, color: liked ? Look.pearl : _white),
      ]),
    );
  }

  Widget _controls(Song s) {
    final m = Music.I;
    Color on(bool x) => x ? Look.pearl : _white.withAlpha(150);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Column(children: [
        _SeekBar(),
        const SizedBox(height: 6),
        FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: 316, child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _Round(Icons.shuffle_rounded, tx('Shuffle'), m.setShuffle, deep: true, bare: true, size: 23, color: on(m.shuffle)),
          _Round(Icons.skip_previous_rounded, tx('Previous'), m.back, deep: true, bare: true, size: 38, box: 56, color: _white),
          Container(width: 74, height: 74, decoration: const BoxDecoration(gradient: _pearl, shape: BoxShape.circle), child: _PlayIcon(size: 40, box: 74, color: Look.ink)),
          _Round(Icons.skip_next_rounded, tx('Next'), m.skip, deep: true, bare: true, size: 38, box: 56, color: _white),
          _Round(m.repeat == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded, tx('Repeat'), m.setRepeat, deep: true, bare: true, size: 23, color: on(m.repeat > 0)),
        ]))),
      ]),
    );
  }
}

String _time(int ms) {
  final s = ms ~/ 1000;
  return s >= 3600 ? '${s ~/ 3600}:${'${s % 3600 ~/ 60}'.padLeft(2, '0')}:${'${s % 60}'.padLeft(2, '0')}' : '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';
}

class _SeekBar extends StatefulWidget {
  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _held; // while a finger is on it (0 to 1)

  @override
  Widget build(BuildContext context) {
    final m = Music.I;
    void go(double v) => m.dur <= 0 ? null : m.seek((v.clamp(0.0, 1.0) * m.dur).round());
    void end() {
      if (_held != null) go(_held!);
      setState(() => _held = null);
    }

    return ValueListenableBuilder<int>(
      valueListenable: m.pos,
      builder: (_, p, __) {
        final d = math.max(1, m.dur), at = (_held ?? p / d).clamp(0.0, 1.0);
        final t = TextStyle(color: _white.withAlpha(200), fontSize: 12.5, fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.tabularFigures()]);
        return Column(children: [
          Semantics(
            slider: true,
            value: _time((at * d).round()),
            increasedValue: _time(math.min(d, (at * d).round() + 10000)),
            decreasedValue: _time(math.max(0, (at * d).round() - 10000)),
            onIncrease: () => go(at + 10000 / d),
            onDecrease: () => go(at - 10000 / d),
            child: LayoutBuilder(
              builder: (_, b) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (x) => go(x.localPosition.dx / b.maxWidth),
                onHorizontalDragStart: m.dur <= 0 ? null : (x) => setState(() => _held = (x.localPosition.dx / b.maxWidth).clamp(0.0, 1.0)),
                onHorizontalDragUpdate: m.dur <= 0 ? null : (x) => setState(() => _held = (x.localPosition.dx / b.maxWidth).clamp(0.0, 1.0)),
                onHorizontalDragEnd: (_) => end(),
                onHorizontalDragCancel: () => _held == null ? null : setState(() => _held = null),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: SizedBox(height: 40, width: double.infinity, child: _Wave(m.now, bars: 48, held: _held))),
              ),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(_time((at * d).round()), style: t), Text(_time(m.dur), style: t)]),
        ]);
      },
    );
  }
}

/// A record that turns while the song plays.
class _Vinyl extends StatefulWidget {
  final Song song;
  final double size;
  const _Vinyl(this.song, {required this.size});
  @override
  State<_Vinyl> createState() => _VinylState();
}

class _VinylState extends State<_Vinyl> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 9));
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = Music.I.playing && !Music.I.loading;
    if (on && !_c.isAnimating) _c.repeat();
    if (!on && _c.isAnimating) _c.stop();
    final d = widget.size;
    return SizedBox(
      width: d + 24,
      height: d + 10,
      child: Stack(children: [
        Positioned(
          left: 12,
          top: 10,
          child: RotationTransition(
            turns: _c,
            child: RepaintBoundary(
              child: CustomPaint(size: Size.square(d), painter: const _Disc(), child: SizedBox.square(dimension: d, child: Center(child: Stack(alignment: Alignment.center, children: [
                Cover(widget.song, size: d * .54, radius: d, px: 544),
                Container(width: d * .06, height: d * .06, decoration: const BoxDecoration(color: Color(0xFF0B0B0E), shape: BoxShape.circle)),
              ])))),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: AnimatedRotation(
            turns: on ? 0 : -.055,
            alignment: const Alignment(.55, -.86),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOutCubic,
            child: CustomPaint(size: Size(d * .34, d * .56), painter: const _Arm()),
          ),
        ),
      ]),
    );
  }
}

class _Disc extends CustomPainter {
  const _Disc();
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0A0F0D));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withAlpha(24);
    for (var x = r * .58; x < r - 4; x += r * .042) {
      canvas.drawCircle(c, x, line);
    }
    // the light on the record
    canvas.drawCircle(c, r, Paint()..shader = SweepGradient(colors: [Colors.transparent, Colors.white.withAlpha(46), Colors.transparent, Colors.transparent, Colors.white.withAlpha(34), Colors.transparent], stops: const [0, .12, .25, .5, .62, .75]).createShader(Rect.fromCircle(center: c, radius: r)));
  }

  @override
  bool shouldRepaint(_Disc old) => false;
}

class _Arm extends CustomPainter {
  const _Arm();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, top = Offset(w * .775, h * .07 + 6);
    final arm = Paint()
      ..color = const Color(0xFFDDE6E0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .06
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(Path()..moveTo(top.dx, top.dy)..lineTo(w * .775, h * .56)..lineTo(w * .42, h * .86), arm);
    canvas.drawLine(Offset(w * .47, h * .82), Offset(w * .33, h * .94), Paint()..color = Look.pearl..strokeWidth = w * .13..strokeCap = StrokeCap.round);
    canvas.drawCircle(top, w * .13, Paint()..color = const Color(0xFF8FA198));
    canvas.drawCircle(top, w * .055, Paint()..color = const Color(0xFFDDE6E0));
  }

  @override
  bool shouldRepaint(_Arm old) => false;
}

/// The words, moving with the song. A tap on a line goes there.
class _Lyrics extends StatefulWidget {
  final Song song;
  const _Lyrics(this.song, {super.key});
  @override
  State<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends State<_Lyrics> {
  static final _kept = <String, List<LyricLine>>{};
  final _keys = <int, GlobalKey>{};
  final _sc = ScrollController();
  List<LyricLine>? _l;
  bool _bad = false;
  int _line = -1;
  DateTime _touched = DateTime(2000);

  @override
  void initState() {
    super.initState();
    Music.I.pos.addListener(_move);
    _get();
  }

  @override
  void dispose() {
    Music.I.pos.removeListener(_move);
    _sc.dispose();
    super.dispose();
  }

  Future<void> _get() async {
    if (_bad) setState(() => _bad = false);
    try {
      final l = _kept[widget.song.id] ?? await MusicApi.lyrics(widget.song);
      _kept[widget.song.id] = l;
      if (!mounted) return;
      setState(() => _l = l);
      WidgetsBinding.instance.addPostFrameCallback((_) => _move());
    } catch (_) {
      if (mounted) setState(() => _bad = true);
    }
  }

  void _move() {
    final l = _l;
    if (l == null || l.isEmpty || l.first.at < 0) return;
    final p = Music.I.pos.value + 250;
    var i = -1;
    while (i + 1 < l.length && l[i + 1].at <= p) {
      i++;
    }
    if (i == _line) return;
    setState(() => _line = i);
    if (DateTime.now().difference(_touched).inSeconds < 4) return; // somebody reads somewhere else
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _keys[math.max(0, i)]?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: .38, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    });
  }

  Widget _mid(IconData i, String t, [Widget? more]) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i, color: _white.withAlpha(170), size: 44), const SizedBox(height: 12), Text(t, textAlign: TextAlign.center, style: TextStyle(color: _white.withAlpha(215), fontSize: 16)), if (more != null) ...[const SizedBox(height: 14), more]]));

  @override
  Widget build(BuildContext context) {
    final l = _l;
    if (_bad) return _mid(Icons.wifi_off_rounded, tx('No internet. Try again.'), FilledButton(onPressed: _get, child: Text(tx('Try again'))));
    if (l == null) return const Center(child: CircularProgressIndicator(color: _white));
    if (l.isEmpty) return _mid(Icons.lyrics_outlined, tx('No lyrics for this song'));
    final timed = l.first.at >= 0;
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, _white, _white, Colors.transparent], stops: [0, .08, .9, 1]).createShader(r),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.dragDetails != null) _touched = DateTime.now();
          return false;
        },
        child: SingleChildScrollView(
          controller: _sc,
          padding: const EdgeInsets.fromLTRB(26, 60, 26, 140),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, x) in l.indexed)
              GestureDetector(
                key: _keys.putIfAbsent(i, GlobalKey.new),
                behavior: HitTestBehavior.opaque,
                onTap: timed ? () => Music.I.seek(x.at) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 260),
                    style: DefaultTextStyle.of(context).style.merge(TextStyle(fontSize: timed ? (i == _line ? 27 : 23) : 19, height: 1.35, fontWeight: timed ? FontWeight.w800 : FontWeight.w600, color: !timed || i == _line ? _white : _white.withAlpha(i < _line ? 90 : 125))),
                    child: SizedBox(width: double.infinity, child: Text(x.text.isEmpty ? '♪' : x.text)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Queue extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final m = Music.I, l = m.next;
    final chips = Jam.I.on
        ? const SizedBox.shrink()
        : SizedBox(
            height: 50,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 6, 20, 4), children: [
              for (final (k, t) in [(Mood.any, m.now == null || Feel.of(m.now!) == Mood.any ? 'Auto' : 'Auto · ${tx(const {Mood.love: 'Love', Mood.sad: 'Sad', Mood.party: 'Party', Mood.calm: 'Calm'}[Feel.of(m.now!)]!)}'), (Mood.love, tx('Love')), (Mood.sad, tx('Sad')), (Mood.party, tx('Party')), (Mood.calm, tx('Calm'))])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      m.setMood(k);
                    },
                    child: Container(alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 16), decoration: BoxDecoration(color: m.mood == k ? Look.pearl : _white.withAlpha(30), borderRadius: BorderRadius.circular(20)), child: Text(t, style: TextStyle(fontWeight: FontWeight.w700, color: m.mood == k ? Look.ink : _white))),
                  ),
                ),
            ]),
          );
    if (l.isEmpty) return Column(children: [chips, Expanded(child: Center(child: Text(tx('Nothing here yet'), style: TextStyle(color: _white.withAlpha(200), fontSize: 16))))]);
    return Column(children: [chips, Expanded(child: _list(context, m, l))]);
  }

  Widget _list(BuildContext context, Music m, List<Song> l) {
    return Theme(
      data: Theme.of(context).copyWith(canvasColor: const Color(0xFF2A2A30)),
      child: ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        buildDefaultDragHandles: false,
        itemCount: l.length,
        onReorder: (a, b) => m.move(m.at + 1 + a, m.at + 1 + (b > a ? b - 1 : b)),
        itemBuilder: (_, i) => Dismissible(
          key: ValueKey('${l[i].id}$i'),
          direction: DismissDirection.endToStart,
          background: const Align(alignment: Alignment.centerRight, child: Padding(padding: EdgeInsets.only(right: 20), child: Icon(Icons.delete_outline_rounded, color: _white))),
          onDismissed: (_) => m.remove(m.at + 1 + i),
          child: SongRow(l[i], deep: true, onTap: () => m.jump(m.at + 1 + i), end: ReorderableDragStartListener(index: i, child: const SizedBox(width: 46, height: 46, child: Icon(Icons.drag_handle_rounded, color: _white)))),
        ),
      ),
    );
  }
}
