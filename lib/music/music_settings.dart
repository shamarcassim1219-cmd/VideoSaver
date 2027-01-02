part of 'music_page.dart';

/// 8D and the other effects.
class SoundPage extends StatefulWidget {
  const SoundPage({super.key});
  @override
  State<SoundPage> createState() => _SoundPageState();
}

class _SoundPageState extends State<SoundPage> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 8));
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _line(String t, double v, double min, double max, String show, void Function(Sound s, double x) f) => Row(children: [
        SizedBox(width: 66, child: Text(t, style: const TextStyle(color: _white, fontWeight: FontWeight.w700))),
        Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, activeColor: Look.pearl, inactiveColor: _white.withAlpha(36), onChanged: (x) => Music.I.setSound((s) { f(s, x); s.on = true; }))),
        SizedBox(width: 44, child: Text(show, textAlign: TextAlign.end, style: TextStyle(color: _white.withAlpha(180), fontWeight: FontWeight.w600))),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Music.I,
        builder: (context, _) {
          final s = Music.I.sound, spin = s.on && s.orbit;
          spin && Music.I.playing ? (_c.isAnimating ? null : _c.repeat()) : _c.stop();
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: barsFor(true, const Color(0xFF17171B)),
            child: Scaffold(
              backgroundColor: const Color(0xFF0B0B0E),
              body: Stack(children: [
                const _Behind(deep: true),
                SafeArea(
                  child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
                    _BackHead(tx('Sound'), ink: _white, end: [Switch(value: s.on, onChanged: (v) => Music.I.setSound((x) => x.on = v))]),
                    SizedBox(height: 206, child: AnimatedBuilder(animation: _c, builder: (_, __) => CustomPaint(painter: _Head(spin ? _c.value : -1), size: Size.infinite))),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.only(top: 8), crossAxisCount: 3, mainAxisSpacing: 9, crossAxisSpacing: 9, childAspectRatio: 2.35, children: [
                        for (final n in Sound.names)
                          Material(
                            color: s.on && s.preset == n ? Look.pearl : _white.withAlpha(26),
                            borderRadius: BorderRadius.circular(17),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(17),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Music.I.setSound((x) => x.on && x.preset == n ? (x..use('Flat')).on = false : x.use(n));
                              },
                              child: Center(child: Text(n, style: TextStyle(fontWeight: FontWeight.w700, color: s.on && s.preset == n ? Look.ink : _white))),
                            ),
                          ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                      child: Wrap(spacing: 9, runSpacing: 9, children: [
                        for (final m in Music.I.mySounds)
                          _Mine('${m['name']}', s.on && s.preset == m['name'], () => Music.I.useSound(m), hold: () async {
                            final yes = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(content: Text('${m['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Delete'), style: TextStyle(color: VC.red)))]),
                            );
                            if (yes == true) Music.I.dropSound('${m['name']}');
                          }),
                        _Mine('+ ${tx('Save my sound')}', false, () async {
                          final n = await _ask(context, tx('Name'), max: 14);
                          if (n != null && n.trim().isNotEmpty) Music.I.keepSound(n.trim());
                        }),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: Column(children: [
                        if (s.orbit) _line(tx('Spin'), s.rpm, 2, 24, '${s.rpm.round()}', (x, v) => x.rpm = v),
                        _line(tx('Speed'), s.speed, .5, 2, '${s.speed.toStringAsFixed(2)}x', (x, v) => x.speed = (v * 20).round() / 20),
                        _line(tx('Pitch'), s.pitch, .5, 2, s.pitch.toStringAsFixed(2), (x, v) => x.pitch = (v * 20).round() / 20),
                        _line(tx('Bass'), s.bass, 0, 12, '${s.bass.round()}', (x, v) => x.bass = v),
                        _line(tx('Reverb'), s.reverb, 0, 1, '${(s.reverb * 100).round()}%', (x, v) => x.reverb = v),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                      child: Glass(
                        deep: true,
                        radius: 28,
                        padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                          for (final (i, t) in const ['60', '230', '910', '3.6k', '14k'].indexed)
                            Column(children: [
                              SizedBox(height: 130, child: RotatedBox(quarterTurns: 3, child: Slider(value: s.eq[i].clamp(-12, 12), min: -12, max: 12, semanticFormatterCallback: (v) => '$t Hz ${v.round()} dB', activeColor: Look.pearl, inactiveColor: _white.withAlpha(36), onChanged: (v) => Music.I.setSound((x) { x.eq = [...x.eq]..[i] = v.abs() < .6 ? 0 : v; x.on = true; })))),
                              Text(t, style: TextStyle(color: _white.withAlpha(170), fontSize: 12, fontWeight: FontWeight.w600)),
                            ]),
                        ]),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                      child: Row(children: [
                        Expanded(child: _Way(tx('Mix'), Icons.shuffle_on_rounded, () => _open(context, const MixPage()))),
                        const SizedBox(width: 10),
                        Expanded(child: _Way(tx('Reset'), Icons.restart_alt_rounded, () => Music.I.setSound((x) => (x..use('Flat')).on = false))),
                      ]),
                    ),
                  ]),
                ),
              ]),
            ),
          );
        },
      );
}

class _Mine extends StatelessWidget {
  final String t;
  final bool on;
  final VoidCallback f;
  final VoidCallback? hold;
  const _Mine(this.t, this.on, this.f, {this.hold});
  @override
  Widget build(BuildContext context) => Material(
        color: on ? Look.pearl : _white.withAlpha(26),
        borderRadius: BorderRadius.circular(17),
        child: InkWell(borderRadius: BorderRadius.circular(17), onTap: f, onLongPress: hold, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Text(t, style: TextStyle(fontWeight: FontWeight.w700, color: on ? Look.ink : _white)))),
      );
}

class _Way extends StatelessWidget {
  final String t;
  final IconData i;
  final VoidCallback f;
  const _Way(this.t, this.i, this.f);
  @override
  Widget build(BuildContext context) => Glass(deep: true, radius: 24, onTap: f, padding: const EdgeInsets.symmetric(vertical: 14), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(i, color: _white, size: 21), const SizedBox(width: 9), Text(t, style: const TextStyle(color: _white, fontWeight: FontWeight.w700))]));
}

/// A head with headphones and the sound going round it. [t] < 0 = it stands still.
class _Head extends CustomPainter {
  final double t;
  const _Head(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * .53), rx = math.min(size.width * .41, 170.0), ry = size.height * .29;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = _white.withAlpha(30);
    final oval = Rect.fromCenter(center: c, width: rx * 2, height: ry * 2), a = t < 0 ? -.35 : t * 2 * math.pi - math.pi / 2;
    final dot = Offset(c.dx + rx * math.cos(a), c.dy + ry * math.sin(a)), behind = math.sin(a) < 0;
    void sound() {
      if (t < 0) return;
      canvas.drawArc(oval, a - 1.1, 1.1, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..color = Look.pearl);
      canvas.drawCircle(dot, 20, Paint()..color = const Color(0x55F2B33D));
      canvas.drawCircle(dot, 13, Paint()..color = const Color(0xFFF2B33D));
    }

    canvas.drawOval(oval, ring);
    if (behind) sound();
    final skin = Paint()..color = const Color(0xFF24493B), top = c.dy - size.height * .16, r = size.height * .2;
    canvas.drawPath(Path()..addOval(Rect.fromCenter(center: Offset(c.dx, top), width: r * 1.9, height: r * 2.15))..addRRect(RRect.fromRectAndCorners(Rect.fromLTRB(c.dx - r * 1.45, top + r * 1.35, c.dx + r * 1.45, size.height * .92), topLeft: Radius.circular(r * 1.1), topRight: Radius.circular(r * 1.1)))..addRect(Rect.fromLTRB(c.dx - r * .42, top + r * .7, c.dx + r * .42, top + r * 1.6)), skin);
    canvas.drawArc(Rect.fromCenter(center: Offset(c.dx, top), width: r * 2.2, height: r * 2.5), math.pi, math.pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 8..color = const Color(0xFFE8EFEA));
    for (final x in [-1, 1]) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(c.dx + x * r * 1.08, top + r * .12), width: r * .44, height: r * .86), Radius.circular(r * .2)), Paint()..color = const Color(0xFFE8EFEA));
    }
    if (!behind) sound();
  }

  @override
  bool shouldRepaint(_Head old) => old.t != t;
}

/// How one song goes over into the next.
class MixPage extends StatelessWidget {
  const MixPage({super.key});
  @override
  Widget build(BuildContext context) => _Shell((context) {
        final m = Music.I, s = m.sound, a = m.now, b = m.next.firstOrNull;
        Widget opt(String k, String t, IconData i) {
          final on = s.mix == k;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Material(
                color: on ? VC.green : VC.card,
                borderRadius: BorderRadius.circular(24),
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    m.setSound((x) => x.mix = k);
                  },
                  child: Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Column(children: [Icon(i, color: on ? VC.on : VC.text), SizedBox(height: 6), FittedBox(child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: on ? VC.on : VC.text)))])),
                ),
              ),
            ),
          );
        }

        return ListView(padding: EdgeInsets.only(bottom: _under(context)), children: [
          _BackHead(tx('Mix')),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
            child: Glass(
              radius: 32,
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Cover(a, size: 100, radius: 24, px: 302), Icon(s.mix == 'off' ? Icons.arrow_forward_rounded : Icons.compare_arrows_rounded, size: 32, color: VC.green), Cover(b, size: 100, radius: 24, px: 302)]),
                const SizedBox(height: 16),
                SizedBox(height: 58, width: double.infinity, child: CustomPaint(painter: _Waves(s.mix, VC.green))),
              ]),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 0), child: Row(children: [opt('off', tx('Off'), Icons.block_rounded), opt('fade', 'Fade', Icons.trending_down_rounded), opt('cross', 'Crossfade', Icons.shuffle_rounded), opt('auto', 'AutoMix', Icons.auto_awesome_rounded)])),
          if (s.mix == 'cross' || s.mix == 'auto')
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 24, 0),
              child: Row(children: [Expanded(child: Slider(value: s.secs.toDouble(), min: 2, max: 12, divisions: 10, activeColor: VC.green, onChanged: (v) => m.setSound((x) => x.secs = v.round()))), Text('${s.mix == 'auto' ? math.max(8, s.secs) : s.secs} s', style: TextStyle(fontWeight: FontWeight.w800, color: VC.text))]),
            ),
          _titleRow(tx('Made for you')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _pairs([for (final (i, (t, icon, art, load)) in _mixes().indexed) _ArtTile(t, icon, _tones[i].$1, _tones[i].$2, art, () => _open(context, SongList(t, load, mix: _Pick(t, art, load))), height: 104)]),
          ),
        ]);
      });
}

class _Waves extends CustomPainter {
  final String mix;
  final Color c;
  const _Waves(this.mix, this.c);
  @override
  void paint(Canvas canvas, Size size) {
    const n = 34;
    final w = size.width / n;
    for (var side = 0; side < 2; side++) {
      for (var i = 0; i < n; i++) {
        final x = i / (n - 1), over = switch (mix) { 'cross' || 'auto' => .22, _ => 0.0 };
        var k = side == 0 ? (x < .5 - over ? 1.0 : (x > .5 + over ? 0.0 : over == 0 ? 0.0 : (.5 + over - x) / (2 * over))) : (x > .5 + over ? 1.0 : (x < .5 - over ? 0.0 : over == 0 ? 0.0 : (x - .5 + over) / (2 * over)));
        if (mix == 'fade') k *= ((x - .5).abs() / .25).clamp(.1, 1);
        if (k <= 0) continue;
        final h = size.height * k * (.45 + .55 * math.sin(i * 1.9 + side * 2).abs());
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * (i + .5), size.height / 2), width: w * .56, height: h), Radius.circular(w)), Paint()..color = (side == 0 ? c : const Color(0xFFE8704A)).withAlpha(over > 0 ? 190 : 255));
      }
    }
  }

  @override
  bool shouldRepaint(_Waves old) => old.mix != mix;
}

class MusicSettings extends StatefulWidget {
  const MusicSettings({super.key});
  @override
  State<MusicSettings> createState() => _MusicSettingsState();
}

class _MusicSettingsState extends State<MusicSettings> {
  int? _size;
  Map<String, dynamic>? _see;

  @override
  void initState() {
    super.initState();
    Music.I.cacheSize().then((n) {
      if (mounted) setState(() => _size = n);
    }).catchError((_) {});
    if (AccountApi.I.loggedIn) {
      Social.music('see').then((d) {
        if (mounted) setState(() => _see = (d['see'] as Map?)?.cast<String, dynamic>());
      }).catchError((_) {});
    }
  }

  Future<void> _show(String k, bool v) async {
    final was = _see;
    setState(() => _see = {...?_see, k: v});
    try {
      await Social.musicPost('see', {k: v});
    } catch (e) {
      if (mounted) {
        setState(() => _see = was);
        _say(context, Social.why(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Shell((context) {
        final m = Music.I, s = m.sound;
        Widget sw(String t, bool v, void Function(bool) f) => SwitchListTile(title: Text(t, style: TextStyle(fontWeight: FontWeight.w600, color: VC.text)), value: v, onChanged: f);
        Widget go(String t, String v, VoidCallback f) => ListTile(title: Text(t, style: TextStyle(fontWeight: FontWeight.w600, color: VC.text)), trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(v, style: TextStyle(color: VC.sub)), Icon(Icons.chevron_right_rounded, color: VC.sub)]), onTap: f);
        Widget group(String t, List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Padding(padding: const EdgeInsets.fromLTRB(24, 18, 20, 8), child: Text(t, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: VC.text))), Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Glass(radius: 24, padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: l)))]);
        String q(String v) => v == 'low' ? tx('Low') : tx('High');
        return ListView(padding: EdgeInsets.only(bottom: _under(context)), children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            // only for looking after a fault: what the iPhone's player did lately
            onLongPress: !isIos ? null : () async {
              final l = await m.notes();
              if (!context.mounted) return;
              showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  content: SingleChildScrollView(reverse: true, child: Text(l.isEmpty ? '-' : l, style: const TextStyle(fontSize: 11))),
                  actions: [
                    TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: l)); Navigator.pop(c); }, child: Text(tx('Copy'))),
                  ],
                ),
              );
            },
            child: _BackHead(tx('Settings')),
          ),
          group('YouTube Music, Spotify', [go(tx('Bring a playlist'), '', () => _open(context, const BringList()))]),
          group(tx('Playing'), [
            go('WiFi', q(s.wifi), () => m.setSound((x) => x.wifi = x.wifi == 'low' ? 'high' : 'low')),
            go(tx('Mobile data'), q(s.mobile), () => m.setSound((x) => x.mobile = x.mobile == 'low' ? 'high' : 'low')),
            go(tx('Sound'), s.on ? s.preset : tx('Off'), () => _open(context, const SoundPage())),
            go(tx('Mix'), const {'off': 'Off', 'fade': 'Fade', 'cross': 'Crossfade', 'auto': 'AutoMix'}[s.mix]!, () => _open(context, const MixPage())),
            sw(tx('Go on with songs like it'), s.near, (v) => m.setSound((x) => x.near = v)),
            if (!isIos) sw(tx('Same loudness'), s.level, (v) => m.setSound((x) => x.level = v)),
            if (!isIos) sw(tx('Skip silence'), s.silence, (v) => m.setSound((x) => x.silence = v)),
          ]),
          group(tx('Look'), [
            sw(tx('Colour from the cover'), s.tint, (v) => m.setSound((x) => x.tint = v)),
            sw(tx('Black background'), s.black, (v) => m.setSound((x) => x.black = v)),
          ]),
          if (_see != null)
            group(tx('Who can see'), [
              sw(tx('Me on the boards'), _see!['board'] != false, (v) => _show('board', v)),
              sw(tx('What I listen to (friends)'), _see!['now'] != false, (v) => _show('now', v)),
            ]),
          group(tx('Storage'), [
            go(tx('Clear kept songs'), _size == null ? '' : '${(_size! / 1048576).round()} MB', () async {
              await m.cacheClear().catchError((_) {});
              if (mounted) setState(() => _size = 0);
            }),
          ]),
        ]);
      });
}
