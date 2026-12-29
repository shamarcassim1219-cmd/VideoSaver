import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/pill_nav.dart';
import '../core/plan_badge.dart';
import '../core/theme.dart';

/// Change this with every update that has something to show: the pages then come up once more, once on each phone.
const kNewsId = '2026-12-zonara-143';
const _kSeen = 'whatsNewSeen';

/// The pages after an update, once on each phone (whoever is logged in). A new install has nothing "new": [updated] is
/// false there and the pages are only marked as seen.
Future<void> showWhatsNew(BuildContext context, {required bool updated}) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString(_kSeen) == kNewsId) return;
  await p.setString(_kSeen, kNewsId);
  if (!updated) return;
  if (BotApi.platformCache.isEmpty) {
    try {
      await BotApi.I.platforms().timeout(const Duration(seconds: 4));
    } catch (_) {}
  }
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

  static const _a = Color(0xFFEBDDC5), _b = Color(0xFFCDB78F);

  /// Telegram stands there only when it can be used.
  final _tg = (BotApi.platformCache['tg'] as Map?)?['on'] == true;

  /// The picture, its two colours, the title and one line.
  List<(Widget, Color, Color, String, String)> get _pages => [
        if (_tg) (_Round(_t, const Icon(Icons.send_rounded, color: _white, size: 70), const [Color(0xFF37BBFE), Color(0xFF1E96D6)], const [Icons.delete_sweep_rounded, Icons.visibility_off_rounded, Icons.timer_rounded, Icons.quickreply_rounded, Icons.auto_stories_rounded, Icons.manage_search_rounded]), const Color(0xFF9CCBE6), _b, tx('All of Telegram'), tx('Your own chats, and tools that Telegram does not have.')),
        (_Two(_t), _a, _b, tx('Chat in any language'), tx('Write in Sinhala, or with English letters. It goes out in their language.')),
        (_Round(_t, const Icon(Icons.donut_large_rounded, color: Look.ink, size: 74), _shell, const [Icons.skip_next_rounded, Icons.link_rounded, Icons.favorite_rounded, Icons.done_all_rounded, Icons.person_rounded, Icons.reply_rounded]), _b, _a, tx('Better statuses and chats'), tx('Like a status, see who liked yours. The next one comes by itself.')),
        if (_tg) (_Packs(_t), _a, _b, tx('Pro and Premium'), tx('WhatsApp, Telegram, or both. Music stays free for everybody.')),
        (_Round(_t, const Icon(Icons.redeem_rounded, color: Look.ink, size: 74), _shell, const [Icons.star_rounded, Icons.celebration_rounded, Icons.favorite_rounded, Icons.star_rounded, Icons.cake_rounded, Icons.celebration_rounded]), _b, _a, tx('Gifts on special days'), tx('Free days fall into the app. Press Claim now.')),
        (_More(_t), _a, _b, tx('And more'), tx('The app is faster and many bugs are gone.')),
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
                  Color c(Color m, Color n) => Color.lerp(m, n, f)!.withAlpha(VC.dark ? 70 : 170);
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
                          child: Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 31, height: 1.15, letterSpacing: -.8, fontWeight: FontWeight.w700, color: VC.text)),
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 36),
                          child: Text(line, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: VC.sub)),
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
                      style: FilledButton.styleFrom( minimumSize: const Size.fromHeight(58), shape: const StadiumBorder()),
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
const _shell = [Color(0xFFFCF6EC), Color(0xFFD6C19F)];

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
      child: Icon(i, size: size * .46, color: Look.ink),
    );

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
    canvas.drawCircle(c, r * .4, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _shell).createShader(label));
    canvas.drawCircle(c, r * .06, Paint()..color = _white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// A big round picture with small ones going around it.
class _Round extends StatelessWidget {
  final Animation<double> t;
  final Widget icon;
  final List<Color> colors;
  final List<IconData> around;
  const _Round(this.t, this.icon, this.colors, this.around);
  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
        _In(
          0,
          _Float(t,
              by: 5,
              child: Container(
                width: 148,
                height: 148,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors), boxShadow: [BoxShadow(color: colors.last.withAlpha(110), blurRadius: 34, offset: const Offset(0, 16))]),
                child: Center(child: icon),
              )),
        ),
        for (final (i, x) in around.indexed)
          Transform.translate(
            offset: Offset(134 * math.cos((i / around.length) * 2 * math.pi - .5), 134 * math.sin((i / around.length) * 2 * math.pi - .5)),
            child: _In(i + 1, _Float(t, phase: i / around.length, by: 6, child: _tile(x, _shell, 60))),
          ),
      ]);
}

/// The same words twice: as typed, and as they go out.
class _Two extends StatelessWidget {
  final Animation<double> t;
  const _Two(this.t);
  Widget _say(String x, bool me) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        decoration: BoxDecoration(
          gradient: me ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _shell) : null,
          color: me ? null : VC.dialog,
          borderRadius: BorderRadius.only(topLeft: const Radius.circular(26), topRight: const Radius.circular(26), bottomLeft: Radius.circular(me ? 26 : 8), bottomRight: Radius.circular(me ? 8 : 26)),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 90 : 26), blurRadius: 26, offset: const Offset(0, 12))],
        ),
        child: Text(x, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: me ? Look.ink : VC.text)),
      );
  @override
  Widget build(BuildContext context) => Center(
        child: SizedBox(
          width: 316,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(alignment: Alignment.centerLeft, child: _In(0, _Float(t, by: 4, child: _say('mama heta enawa', false)))),
            const SizedBox(height: 14),
            _In(1, Icon(Icons.translate_rounded, size: 34, color: VC.green)),
            const SizedBox(height: 14),
            Align(alignment: Alignment.centerRight, child: _In(2, _Float(t, phase: .4, by: 4, child: _say('I will come tomorrow', true)))),
          ]),
        ),
      );
}

/// The three kinds of packages.
class _Packs extends StatelessWidget {
  final Animation<double> t;
  const _Packs(this.t);
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, (icon, name, kind)) in const [([Icons.chat_rounded], 'WhatsApp', 'Pro'), ([Icons.send_rounded], 'Telegram', 'Pro'), ([Icons.chat_rounded, Icons.send_rounded], 'WhatsApp + Telegram', 'Premium')].indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _In(
                i,
                _Float(t,
                    phase: i / 3,
                    by: 3,
                    child: Container(
                      width: 312,
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                      decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(26), border: Border.all(color: i == 2 ? VC.green : Colors.transparent, width: 1.6), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 80 : 24), blurRadius: 22, offset: const Offset(0, 10))]),
                      child: Row(children: [
                        for (final x in icon) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(x, size: 23, color: VC.green)),
                        const SizedBox(width: 4),
                        Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(i == 2 ? tx('Both') : name, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: VC.text)))),
                        const SizedBox(width: 8),
                        PlanBadge(premium: kind == 'Premium'),
                      ]),
                    )),
              ),
            ),
        ]),
      );
}

/// The small things, one line each.
class _More extends StatelessWidget {
  final Animation<double> t;
  const _More(this.t);
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, (icon, k)) in const [
            (Icons.system_update_rounded, 'Updates install with one tap'),
            (Icons.smart_display_rounded, 'Videos that show how to use the app'),
            (Icons.forward_rounded, 'Forward many messages at once'),
            (Icons.support_agent_rounded, 'Report a problem in the help chat'),
            (Icons.favorite_rounded, 'Hearts on statuses come after a few seconds'),
            (Icons.done_all_rounded, 'The double tick is right'),
          ].indexed)
            _In(
              i,
              Container(
                width: 318,
                margin: const EdgeInsets.only(bottom: 9),
                padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
                decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(22)),
                child: Row(children: [
                  Container(width: 36, height: 36, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _shell)), child: Icon(icon, size: 19, color: Look.ink)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(tx(k), maxLines: 2, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w600, color: VC.text))),
                ]),
              ),
            ),
        ]),
      );
}
