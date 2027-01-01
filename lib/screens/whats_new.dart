import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';

/// Change this with every update that has something to show: the pages then come up once more, once on each phone.
const kNewsId = '2027-01-zonara-153-update';
const _kSeen = 'whatsNewSeen';

/// The pages after an update, once on each phone (whoever is logged in). A new install has nothing "new": [updated] is
/// false there and the pages are only marked as seen.
/// true = they were shown.
Future<bool> showWhatsNew(BuildContext context, {required bool updated}) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString(_kSeen) == kNewsId) return false;
  await p.setString(_kSeen, kNewsId);
  if (!updated) return false;
  if (BotApi.platformCache.isEmpty) {
    try {
      await BotApi.I.platforms().timeout(const Duration(seconds: 4));
    } catch (_) {}
  }
  if (!context.mounted) return false;
  await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const WhatsNewPage()));
  return true;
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

  /// The picture, its two colours, the title and one line.
  List<(Widget, Color, Color, String, String)> get _pages => [
        if (!isIos)
          (_Round(_t, const Icon(Icons.system_update_rounded, color: Look.ink, size: 74), _shell, const [Icons.download_rounded, Icons.check_rounded, Icons.bolt_rounded, Icons.touch_app_rounded, Icons.auto_awesome_rounded, Icons.favorite_rounded]), _a, _b, tx('Updates by themselves'), tx('Tap Update once. The new version installs by itself.')),
        (_Round(_t, const Icon(Icons.visibility_rounded, color: Look.ink, size: 74), _shell, const [Icons.favorite_rounded, Icons.person_rounded, Icons.image_rounded, Icons.visibility_rounded, Icons.groups_rounded, Icons.schedule_rounded]), _a, _b, tx('Who saw your status'), tx('See everybody who viewed it, not only the likes.')),
        (_Round(_t, const Icon(Icons.person_rounded, color: Look.ink, size: 74), _shell, const [Icons.edit_rounded, Icons.photo_camera_rounded, Icons.alternate_email_rounded, Icons.crop_rounded, Icons.favorite_rounded, Icons.music_note_rounded]), _a, _b, tx('Your own profile'), tx('Change your photo and username with the pencil in Settings.')),
        (_Round(_t, const Icon(Icons.album_rounded, color: Look.ink, size: 74), _shell, const [Icons.favorite_rounded, Icons.skip_next_rounded, Icons.headphones_rounded, Icons.play_arrow_rounded, Icons.music_note_rounded, Icons.lyrics_rounded]), _a, _b, tx('New music pages'), tx('A new player, a new Home and your mixes in one tap.')),
        (_Round(_t, const Icon(Icons.chat_bubble_rounded, color: Look.ink, size: 74), _shell, const [Icons.link_rounded, Icons.groups_rounded, Icons.call_rounded, Icons.person_add_alt_1_rounded, Icons.image_rounded, Icons.search_rounded]), _a, _b, tx('Chats can do more'), tx('Links show a picture. Tap a number to message, call or save it.')),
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

/// The small things, one line each.
class _More extends StatelessWidget {
  final Animation<double> t;
  const _More(this.t);
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, (icon, k)) in const [
            (Icons.search_rounded, 'Search finds every contact and number'),
            (Icons.groups_rounded, 'Group links open in Zonara'),
            (Icons.vpn_lock_rounded, 'Songs play better with a VPN on'),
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
