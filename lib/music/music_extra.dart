part of 'music_page.dart';

/// Is the page with the words shown in Latin letters?
final _latin = ValueNotifier<bool>(false);
String _sung(String t) => _latin.value && Latin.can(t) ? Latin.of(t) : t;

/// The screen stays on while somebody sings from it.
void _stayAwake(bool on) => const MethodChannel('zane/media').invokeMethod('screenOn', {'on': on}).catchError((_) => null);

// ---------------- karaoke ----------------
/// The words big over the whole screen; they fill while they are sung.
class KaraokePage extends StatefulWidget {
  const KaraokePage({super.key});
  @override
  State<KaraokePage> createState() => _KaraokePageState();
}

class _KaraokePageState extends State<KaraokePage> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  final _since = Stopwatch();
  List<LyricLine>? _l;
  String _for = '';
  bool _bad = false;
  int _pos = 0;

  @override
  void initState() {
    super.initState();
    _stayAwake(true);
    Music.I.addListener(_song);
    Music.I.pos.addListener(_time);
    _time();
    _song();
  }

  @override
  void dispose() {
    _stayAwake(false);
    Music.I.removeListener(_song);
    Music.I.pos.removeListener(_time);
    _c.dispose();
    super.dispose();
  }

  void _time() {
    _pos = Music.I.pos.value;
    _since
      ..reset()
      ..start();
    if (!Music.I.playing && mounted) setState(() {});
  }

  void _song() {
    final m = Music.I, s = m.now;
    m.playing && !m.loading ? (_c.isAnimating ? null : _c.repeat()) : _c.stop();
    if (s != null && s.id != _for) _get(s);
    if (mounted) setState(() {});
  }

  Future<void> _get(Song s) async {
    _for = s.id;
    _l = null;
    _bad = false;
    try {
      final l = _LyricsState._kept[s.id] ?? await MusicApi.lyrics(s);
      _LyricsState._kept[s.id] = l;
      if (mounted && _for == s.id) setState(() => _l = l);
    } catch (_) {
      if (mounted && _for == s.id) setState(() => _bad = true);
    }
  }

  int get _now => _pos + (Music.I.playing && !Music.I.loading ? math.min(_since.elapsedMilliseconds, 1500) : 0);

  Widget _words(String t, double part, double size) {
    final words = t.split(RegExp(r'\s+')), all = words.fold(0, (a, w) => a + w.characters.length + 1);
    var seen = 0;
    return Text.rich(
      TextSpan(children: [
        for (final (i, w) in words.indexed)
          () {
            final n = w.characters.length + 1, k = ((part * all - seen) / n).clamp(0.0, 1.0);
            seen += n;
            return TextSpan(text: i == words.length - 1 ? w : '$w ', style: TextStyle(color: Color.lerp(_white.withAlpha(95), Look.pearl, k)));
          }(),
      ]),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: size, height: 1.3, fontWeight: FontWeight.w800, letterSpacing: -.6),
    );
  }

  Widget _lines(List<LyricLine> l) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final p = _now + 120;
          var i = -1;
          while (i + 1 < l.length && l[i + 1].at <= p) {
            i++;
          }
          String text(int k) => k >= 0 && k < l.length ? (l[k].text.isEmpty ? '♪' : _sung(l[k].text)) : '';
          final wait = i + 1 < l.length ? l[i + 1].at - p : 0, now = text(i);
          // a line is sung about as long as it has letters, never longer than until the next one
          final from = i < 0 ? 0 : l[i].at, room = i < 0 ? 1 : math.max(300, (i + 1 < l.length ? l[i + 1].at : from + 4500) - from);
          final part = i < 0 ? 0.0 : ((p - from) / math.min(room * .9, math.max(1400.0, now.characters.length * 190.0))).clamp(0.0, 1.0);
          final quiet = (i < 0 || l[i].text.isEmpty) && wait > 1200;
          final size = now.characters.length > 46 ? 30.0 : 38.0;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(height: 74, child: Align(alignment: Alignment.bottomCenter, child: Text(text(i - 1), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, height: 1.3, fontWeight: FontWeight.w600, color: _white.withAlpha(70))))),
              const SizedBox(height: 26),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                child: quiet
                    ? Row(key: const ValueKey('wait'), mainAxisSize: MainAxisSize.min, children: [
                        for (var d = 0; d < 3; d++) Padding(padding: const EdgeInsets.symmetric(horizontal: 7), child: CircleAvatar(radius: 8, backgroundColor: wait > (3 - d) * 1000 ? _white.withAlpha(60) : Look.pearl)),
                      ])
                    : KeyedSubtree(key: ValueKey(i), child: _words(now, part, size)),
              ),
              const SizedBox(height: 30),
              SizedBox(height: 90, child: Text(text(i + 1), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 23, height: 1.3, fontWeight: FontWeight.w700, color: _white.withAlpha(120)))),
            ]),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final m = Music.I, s = m.now, l = _l;
    if (s == null) return const Scaffold(backgroundColor: Color(0xFF111112));
    Widget mid(String t, [VoidCallback? f]) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.mic_off_rounded, size: 44, color: _white.withAlpha(170)), const SizedBox(height: 12), Text(t, textAlign: TextAlign.center, style: TextStyle(color: _white.withAlpha(215), fontSize: 17)), if (f != null) ...[const SizedBox(height: 12), FilledButton(onPressed: f, child: Text(tx('Try again')))]]));
    final some = l != null && l.any((x) => Latin.can(x.text));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barsFor(true, const Color(0xFF111112)),
      child: Scaffold(
        backgroundColor: const Color(0xFF111112),
        body: Stack(children: [
          const _Behind(deep: true),
          SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Row(children: [
                  _Round(Icons.close_rounded, tx('Close'), () => Navigator.of(context).pop(), deep: true, bare: true, color: _white),
                  Expanded(
                    child: Column(children: [
                      Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 15.5, fontWeight: FontWeight.w600)),
                      Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(180), fontSize: 13)),
                    ]),
                  ),
                  if (some) _Abc(onChange: () => setState(() {})) else const SizedBox(width: 48),
                ]),
              ),
              Expanded(
                child: _bad
                    ? mid(tx('No internet. Try again.'), () => _get(s))
                    : l == null
                        ? const Center(child: CircularProgressIndicator(color: _white))
                        : l.isEmpty
                            ? mid(tx('No lyrics for this song'))
                            : l.first.at < 0
                                ? mid(tx('These lyrics have no times. Try another song.'))
                                : _lines(l),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _Round(Icons.skip_previous_rounded, tx('Previous'), m.back, bare: true, deep: true, size: 32, box: 54, color: _white),
                const SizedBox(width: 18),
                DecoratedBox(decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _pearl), child: _PlayIcon(size: 34, box: 66, color: Look.ink)),
                const SizedBox(width: 18),
                _Round(Icons.skip_next_rounded, tx('Next'), m.skip, bare: true, deep: true, size: 32, box: 54, color: _white),
              ]),
              const SizedBox(height: 22),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "Abc": the words in Latin letters, and back.
class _Abc extends StatelessWidget {
  final VoidCallback? onChange;
  const _Abc({this.onChange});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _latin,
        builder: (_, on, __) => Semantics(
          button: true,
          selected: on,
          label: tx('Latin letters'),
          child: GestureDetector(
            key: const ValueKey('abc'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              _latin.value = !on;
              onChange?.call();
            },
            child: Container(
              height: 36,
              margin: const EdgeInsets.all(5),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: on ? Look.pearl : _white.withAlpha(34)),
              child: Text('Abc', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: on ? Look.ink : _white)),
            ),
          ),
        ),
      );
}

// ---------------- pictures to share ----------------
/// Shows [card] and shares it as a picture. It is also kept in the photos of the phone.
class PicturePage extends StatefulWidget {
  final String title;
  final Widget card;
  const PicturePage(this.title, this.card, {super.key});
  @override
  State<PicturePage> createState() => _PicturePageState();
}

class _PicturePageState extends State<PicturePage> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final im = await b.toImage(pixelRatio: 1080 / b.size.width);
      final d = await im.toByteData(format: ImageByteFormat.png);
      im.dispose();
      final name = 'Zonara-${DateTime.now().millisecondsSinceEpoch}.png', f = File('${Directory.systemTemp.path}/$name');
      await f.writeAsBytes(d!.buffer.asUint8List());
      const ch = MethodChannel('zane/media');
      final uri = await ch.invokeMethod<String>('save', {'path': f.path, 'name': name, 'mime': 'image/png'});
      if (uri == null) throw Exception('not saved');
      await ch.invokeMethod('share', {'uri': uri, 'mime': 'image/png'});
      if (await f.exists()) await f.delete();
    } on PlatformException catch (e) {
      if (mounted) _say(context, tx(e.message == 'permission' ? 'Allow storage access, then try again.' : 'Something went wrong. Try again.'));
    } catch (_) {
      if (mounted) _say(context, tx('Something went wrong. Try again.'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _Shell((context) => Column(children: [
        _BackHead(widget.title),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(26, 6, 26, 10),
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: ClipRRect(borderRadius: BorderRadius.circular(30), child: RepaintBoundary(key: _key, child: widget.card))),
            ),
          ),
        ),
        Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewPaddingOf(context).bottom), child: SizedBox(width: double.infinity, child: BigButton(tx('Share'), _share, busy: _busy))),
      ]), mini: false);
}

/// The sign at the foot of a picture.
Widget _madeBy([Color c = _white]) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.graphic_eq_rounded, size: 19, color: c), const SizedBox(width: 6), Text('Zonara Music', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c))]);

class _LyricCard extends StatelessWidget {
  final Song song;
  final List<String> lines;
  const _LyricCard(this.song, this.lines);
  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38, tileMode: TileMode.mirror), child: Cover(song, size: 420, height: 620, radius: 0, px: 120))),
        const Positioned.fill(child: ColoredBox(color: Color(0x8C0E0E10))),
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Cover(song, size: 54, radius: 14, px: 226),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 17, fontWeight: FontWeight.w700)),
                  Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(200), fontSize: 14)),
                ]),
              ),
            ]),
            const SizedBox(height: 30),
            for (final x in lines) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(x, style: const TextStyle(color: _white, fontSize: 27, height: 1.28, fontWeight: FontWeight.w800, letterSpacing: -.5))),
            const SizedBox(height: 22),
            _madeBy(),
          ]),
        ),
      ]);
}

/// Up to four lines are picked, then they are a picture.
class LyricPick extends StatefulWidget {
  final Song song;
  final List<LyricLine> lines;
  final int from;
  const LyricPick(this.song, this.lines, {super.key, this.from = -1});
  @override
  State<LyricPick> createState() => _LyricPickState();
}

class _LyricPickState extends State<LyricPick> {
  late final Set<int> _on = {if (widget.from >= 0 && widget.from < widget.lines.length && widget.lines[widget.from].text.isNotEmpty) widget.from};

  void _tap(int i) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_on.remove(i)) return;
      if (_on.length >= 4) return _say(context, tx('Four lines at most.'));
      _on.add(i);
    });
  }

  @override
  Widget build(BuildContext context) => _Shell((context) => Column(children: [
        _BackHead(tx('Pick the lines')),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 20), children: [
            for (final (i, x) in widget.lines.indexed)
              if (x.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: _on.contains(i) ? VC.green : Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => _tap(i),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), child: SizedBox(width: double.infinity, child: Text(_sung(x.text), style: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w600, color: _on.contains(i) ? VC.on : VC.text)))),
                    ),
                  ),
                ),
          ]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewPaddingOf(context).bottom),
          child: SizedBox(width: double.infinity, child: BigButton(
            _on.isEmpty ? tx('Next') : '${tx('Next')}  ·  ${_on.length}/4',
            _on.isEmpty ? null : () => _open(context, PicturePage(tx('Lyrics picture'), _LyricCard(widget.song, [for (final i in _on.toList()..sort()) _sung(widget.lines[i].text)]))),
          )),
        ),
      ]), mini: false);
}

class _WrappedCard extends StatelessWidget {
  final Wrapped w;
  final String when;
  const _WrappedCard(this.w, this.when);
  @override
  Widget build(BuildContext context) {
    const soft = Color(0xFFD6CFF5), gold = Color(0xFFF2B33D);
    final best = w.songs.first.$1;
    return Container(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4A3B96), Color(0xFF231A4D)])),
      padding: const EdgeInsets.all(26),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Expanded(child: Text('Wrapped', style: TextStyle(color: _white, fontSize: 24, fontWeight: FontWeight.w800))), Text(when, style: const TextStyle(color: gold, fontSize: 16, fontWeight: FontWeight.w700))]),
        const SizedBox(height: 18),
        FittedBox(child: Text('${w.minutes}'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},'), style: const TextStyle(fontSize: 84, height: 1, fontWeight: FontWeight.w800, letterSpacing: -3, color: _white))),
        Text(tx('minutes'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: soft)),
        const SizedBox(height: 22),
        Row(children: [
          Cover(best, size: 92, radius: 20, px: 302),
          const SizedBox(width: 15),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tx('Top song'), style: const TextStyle(color: soft, fontSize: 13.5)),
              Text(best.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 19, height: 1.2, fontWeight: FontWeight.w800)),
              Text(best.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: soft, fontSize: 14)),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        for (final (i, (s, _)) in w.songs.take(5).indexed.skip(1)) Padding(padding: const EdgeInsets.only(bottom: 7), child: Text('${i + 1}   ${s.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 15.5, fontWeight: FontWeight.w600))),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tx('Top artist'), style: const TextStyle(color: soft, fontSize: 13.5)), Text(w.artists.firstOrNull?.$1 ?? '–', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 17, fontWeight: FontWeight.w800))])),
          if (w.streak > 1) Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(tx('days in a row'), style: const TextStyle(color: soft, fontSize: 13.5)), Text('${w.streak}', style: const TextStyle(color: gold, fontSize: 17, fontWeight: FontWeight.w800))]),
        ]),
        const SizedBox(height: 24),
        _madeBy(),
      ]),
    );
  }
}

// ---------------- sleep timer ----------------
Future<void> _sleepSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ValueListenableBuilder(
          valueListenable: Music.I.sleep,
          builder: (_, now, __) {
            Widget row(String t, bool on, VoidCallback f) => ListTile(
                  title: Text(t, style: TextStyle(fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: VC.text)),
                  trailing: on ? Icon(Icons.check_circle_rounded, color: VC.green) : null,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    f();
                    Navigator.pop(c);
                  },
                );
            return SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(tx('Sleep timer'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: VC.text)),
                const SizedBox(height: 6),
                if (now != null && now.minutes > 0) Padding(padding: const EdgeInsets.only(bottom: 4), child: _SleepLeft(style: TextStyle(fontSize: 15, color: VC.sub))),
                for (final m in const [15, 30, 45, 60, 90]) row('$m min', now?.minutes == m, () => Music.I.setSleep(m)),
                row(tx('When this song ends'), now?.minutes == 0, () => Music.I.setSleep(0)),
                if (now != null) row(tx('Turn off'), false, () => Music.I.setSleep(null)),
                const SizedBox(height: 8),
              ]),
            );
          },
        ),
      ),
    );

/// How long it still plays.
class _SleepLeft extends StatefulWidget {
  final TextStyle style;
  const _SleepLeft({required this.style});
  @override
  State<_SleepLeft> createState() => _SleepLeftState();
}

class _SleepLeftState extends State<_SleepLeft> {
  late final _t = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  @override
  void initState() {
    super.initState();
    _t.isActive;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Music.I.sleep.value;
    if (s == null) return const SizedBox.shrink();
    final d = s.at.difference(DateTime.now()), n = d.isNegative ? 0 : d.inSeconds;
    return Text('${n ~/ 60}:${'${n % 60}'.padLeft(2, '0')}', style: widget.style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
  }
}
