import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/native.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import '../core/z_logo.dart';
import '../music/music.dart';

/// Change this with every update that has something to show: the pages then come up once more, once on each phone.
const kNewsId = '2026-12-zanora-121';
const _kSeen = 'whatsNewSeen';

/// The pages after an update, once on each phone (whoever is logged in). A new install has nothing "new": [updated] is
/// false there and the pages are only marked as seen.
Future<void> showWhatsNew(BuildContext context, {required bool updated}) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString(_kSeen) == kNewsId) return;
  await p.setString(_kSeen, kNewsId);
  if (!updated) return;
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const WhatsNewPage()));
}

class WhatsNewPage extends StatefulWidget {
  const WhatsNewPage({super.key});
  @override
  State<WhatsNewPage> createState() => _WhatsNewPageState();
}

class _WhatsNewPageState extends State<WhatsNewPage> with SingleTickerProviderStateMixin {
  final _page = PageController();
  late final _t = AnimationController(vsync: this, duration: const Duration(seconds: 12));
  int _at = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _t.stop() : _t.repeat();
  }

  @override
  void dispose() {
    _page.dispose();
    _t.dispose();
    super.dispose();
  }

  /// The picture, its two colours, the title and one line.
  List<(Widget, Color, Color, String, String)> get _pages => [
        (_Zanora(_t), const Color(0xFFFFB3CC), const Color(0xFFB9C6FF), 'Zanora 1.2.1', tx('A new look, lighter and smaller')),
        if (Music.here) (_Disc(_t), const Color(0xFFFFC38A), const Color(0xFFFF9FB6), tx('Music'), tx('Search any song and play it, 8D too')),
        (_Fan(_t), const Color(0xFFFFD9A0), const Color(0xFFB6E3FF), tx('Downloads'), tx('Now with a picture of every video')),
        (_Fixed(_t), const Color(0xFFB5EBCB), const Color(0xFFBBD4FF), tx('Repaired'), tx('Thank you for telling us')),
      ];

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final pages = _pages, last = _at >= pages.length - 1;
        return Scaffold(
          backgroundColor: VC.bg,
          body: Stack(children: [
            // the colours of two pages run into each other while the finger moves
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _page,
                builder: (_, __) {
                  final x = (_page.hasClients && _page.position.haveDimensions ? _page.page ?? 0 : 0.0).clamp(0.0, pages.length - 1.0);
                  final a = pages[x.floor()], b = pages[x.ceil()], f = x - x.floor();
                  Color c(Color m, Color n) => Color.lerp(m, n, f)!.withAlpha(VC.dark ? 92 : 255);
                  return DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, stops: const [0, .42, .8], colors: [c(a.$2, b.$2), c(a.$3, b.$3), VC.bg])),
                  );
                },
              ),
            ),
            SafeArea(
              child: Column(children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(padding: const EdgeInsets.fromLTRB(0, 8, 16, 0), child: GlassRound(Icons.close_rounded, tx('Close'), () => Navigator.of(context).pop(), size: 42)),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _page,
                    onPageChanged: (i) => setState(() => _at = i),
                    itemCount: pages.length,
                    itemBuilder: (_, i) {
                      final (art, _, _, title, line) = pages[i];
                      return Column(children: [
                        Expanded(
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: ExcludeSemantics(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox.square(dimension: 330, child: RepaintBoundary(child: art)))),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 38, height: 1.1, letterSpacing: -1, fontWeight: FontWeight.w800, color: VC.text)),
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 36),
                          child: Text(line, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, height: 1.3, color: VC.sub)),
                        ),
                        const SizedBox(height: 26),
                      ]);
                    },
                  ),
                ),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      width: i == _at ? 26 : 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3.5),
                      decoration: BoxDecoration(color: VC.text.withAlpha(i == _at ? 255 : 50), borderRadius: BorderRadius.circular(4)),
                    ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: VC.text, foregroundColor: VC.bg, minimumSize: const Size.fromHeight(58), shape: const StadiumBorder()),
                      onPressed: () => last ? Navigator.of(context).pop() : _page.nextPage(duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic),
                      child: Text(last ? tx('Start') : tx('Next'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        );
      });
}

const _white = Colors.white;

/// Moves its child up and down a little, each at its own time.
class _Float extends StatelessWidget {
  final Animation<double> t;
  final double phase, by, turn;
  final Widget child;
  const _Float(this.t, {this.phase = 0, this.by = 7, this.turn = 0, required this.child});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: t,
        child: child,
        builder: (_, c) => Transform.translate(offset: Offset(0, by * math.sin((t.value * 3 + phase) * 2 * math.pi)), child: Transform.rotate(angle: turn, child: c)),
      );
}

/// A tile that comes in with a small jump.
class _In extends StatelessWidget {
  final int after;
  final Widget child;
  const _In(this.after, this.child);
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 520 + after * 130),
        curve: Interval(after * 130 / (520 + after * 130), 1, curve: Curves.easeOutBack),
        child: child,
        builder: (_, v, c) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.scale(scale: .6 + .4 * v, child: c)),
      );
}

Widget _tile(IconData i, List<Color> c, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .3),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c),
        boxShadow: [BoxShadow(color: c.last.withAlpha(90), blurRadius: 24, offset: const Offset(0, 12))],
      ),
      child: Icon(i, size: size * .52, color: _white),
    );

class _Zanora extends StatelessWidget {
  final Animation<double> t;
  const _Zanora(this.t);
  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        Center(child: _In(0, _Float(t, by: 5, child: const ZTile(size: 158)))),
        for (final (i, (x, y, icon, c, size, turn)) in const [
          (18.0, 28.0, Icons.chat_rounded, [Color(0xFF5BE07C), Color(0xFF1FAE43)], 82.0, -.18),
          (232.0, 14.0, Icons.send_rounded, [Color(0xFF62BFFF), Color(0xFF1B86DC)], 74.0, .16),
          (6.0, 226.0, Icons.download_rounded, [Color(0xFFFFB070), Color(0xFFF0662A)], 72.0, .14),
          (234.0, 218.0, Icons.music_note_rounded, [Color(0xFFFF8DB0), Color(0xFFD93C78)], 86.0, -.12),
        ].indexed)
          Positioned(left: x, top: y, child: _In(i + 1, _Float(t, phase: i * .27, by: 9, turn: turn, child: _tile(icon, c, size)))),
      ]);
}

class _Disc extends StatelessWidget {
  final Animation<double> t;
  const _Disc(this.t);
  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        _In(
          0,
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withAlpha(70), blurRadius: 40, offset: const Offset(0, 20))]),
            child: RotationTransition(turns: t, child: const CustomPaint(size: Size.square(250), painter: _Vinyl())),
          ),
        ),
        Positioned(right: 8, top: 26, child: _In(1, _Float(t, phase: .3, turn: .12, child: _chip('8D')))),
        Positioned(left: 6, bottom: 58, child: _In(2, _Float(t, phase: .7, turn: -.1, child: _tile(Icons.favorite_rounded, const [Color(0xFFFF8DB0), Color(0xFFE23A6E)], 68)))),
        Positioned(
          bottom: 2,
          child: _In(
            3,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              decoration: BoxDecoration(color: _white, borderRadius: BorderRadius.circular(40), boxShadow: [BoxShadow(color: Colors.black.withAlpha(40), blurRadius: 24, offset: const Offset(0, 10))]),
              child: AnimatedBuilder(
                animation: t,
                builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 15; i++)
                    Container(
                      width: 5,
                      height: 9 + 23 * (math.sin(t.value * 2 * math.pi * (6 + i % 4) + i * 1.3) * math.sin(i * .9 + 1)).abs(),
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      decoration: BoxDecoration(color: Color.lerp(const Color(0xFFFF7A59), const Color(0xFFD93C78), i / 14), borderRadius: BorderRadius.circular(3)),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ]);

  Widget _chip(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(color: const Color(0xFF111114), borderRadius: BorderRadius.circular(30), boxShadow: [BoxShadow(color: Colors.black.withAlpha(60), blurRadius: 20, offset: const Offset(0, 10))]),
        child: Text(s, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _white)),
      );
}

class _Vinyl extends CustomPainter {
  const _Vinyl();
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2, all = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF141418));
    // the light on the record
    canvas.drawCircle(c, r, Paint()..shader = const SweepGradient(colors: [Color(0x00FFFFFF), Color(0x30FFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x30FFFFFF), Color(0x00FFFFFF)], stops: [0, .1, .22, .5, .6, .72]).createShader(all));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x1FFFFFFF);
    for (var i = r * .46; i < r - 4; i += 6) {
      canvas.drawCircle(c, i, line);
    }
    final label = Rect.fromCircle(center: c, radius: r * .4);
    canvas.drawCircle(c, r * .4, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFB36B), Color(0xFFE94E77)]).createShader(label));
    canvas.drawCircle(c, r * .06, Paint()..color = _white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _Fan extends StatelessWidget {
  final Animation<double> t;
  const _Fan(this.t);
  @override
  Widget build(BuildContext context) {
    Widget card(List<Color> c, double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c),
            border: Border.all(color: _white, width: 5),
            boxShadow: [BoxShadow(color: Colors.black.withAlpha(52), blurRadius: 30, offset: const Offset(0, 16))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            // hills and a sun: a small picture, not only a colour
            Positioned(right: 20, top: 24, child: Container(width: 34, height: 34, decoration: BoxDecoration(color: _white.withAlpha(210), shape: BoxShape.circle))),
            Positioned(left: -30, bottom: -56, child: Container(width: 150, height: 120, decoration: BoxDecoration(color: _white.withAlpha(70), shape: BoxShape.circle))),
            Positioned(right: -40, bottom: -70, child: Container(width: 160, height: 130, decoration: BoxDecoration(color: _white.withAlpha(95), shape: BoxShape.circle))),
            Center(child: Container(width: 50, height: 50, decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle), child: const Icon(Icons.play_arrow_rounded, size: 34, color: _white))),
          ]),
        );
    return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
      Positioned(left: 8, top: 66, child: _In(1, _Float(t, phase: .2, turn: -.2, child: card(const [Color(0xFF7FC8FF), Color(0xFF3E6BE0)], 136, 188)))),
      Positioned(right: 8, top: 66, child: _In(2, _Float(t, phase: .55, turn: .2, child: card(const [Color(0xFFC59BFF), Color(0xFF7A45D6)], 136, 188)))),
      Positioned(top: 30, child: _In(0, _Float(t, by: 5, child: card(const [Color(0xFFFFB36B), Color(0xFFE94E77)], 158, 220)))),
      Positioned(bottom: 18, child: _In(3, _Float(t, phase: .8, by: 5, child: _tile(Icons.download_rounded, const [Color(0xFF3A3A42), Color(0xFF111114)], 74)))),
    ]);
  }
}

class _Fixed extends StatelessWidget {
  final Animation<double> t;
  const _Fixed(this.t);
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, (icon, c, s)) in [
            (Icons.keyboard_rounded, const Color(0xFF22B84A), tx('Linking a number')),
            (Icons.vpn_lock_rounded, const Color(0xFF1F95E8), tx('Songs with a VPN')),
            (Icons.download_done_rounded, const Color(0xFFF3722C), tx('More downloads')),
          ].indexed)
            Padding(
              padding: EdgeInsets.only(bottom: i == 2 ? 0 : 14, left: i == 1 ? 26 : 0, right: i == 1 ? 0 : 26),
              child: _In(
                i,
                _Float(
                  t,
                  phase: i * .3,
                  by: 4,
                  child: Container(
                    width: 300,
                    height: 82,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(28), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 90 : 26), blurRadius: 26, offset: const Offset(0, 12))]),
                    child: Row(children: [
                      Container(width: 50, height: 50, decoration: BoxDecoration(color: c.withAlpha(36), borderRadius: BorderRadius.circular(17)), child: Icon(icon, color: c, size: 27)),
                      const SizedBox(width: 14),
                      Expanded(child: Text(s, maxLines: 2, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 17, height: 1.15, fontWeight: FontWeight.w600, color: VC.text))),
                      const SizedBox(width: 8),
                      const Icon(Icons.check_circle_rounded, color: Color(0xFF25C05A), size: 28),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}
