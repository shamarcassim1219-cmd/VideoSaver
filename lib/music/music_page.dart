import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'music.dart';
import '../screens/photo_editor.dart';
import 'lock.dart';
import 'music_api.dart';
import 'social.dart';
import 'taste.dart';

part 'music_lists.dart';
part 'music_people.dart';
part 'music_player.dart';
part 'music_search.dart';
part 'music_settings.dart';

const _white = Colors.white;

/// The cover of a song. Until it is there (or when there is none): a quiet colour of its own with a note on it.
class Cover extends StatelessWidget {
  final Song? song;
  final double size;
  final double? height;
  final double radius;
  final int px;
  const Cover(this.song, {super.key, required this.size, this.height, this.radius = 14, this.px = 0});

  static List<Color> tone(String id) {
    const t = [
      [Color(0xFF1B7F5A), Color(0xFF0C3B2A)],
      [Color(0xFFE8704A), Color(0xFF7A2A1C)],
      [Color(0xFF6A5BD0), Color(0xFF2B2358)],
      [Color(0xFF1C8AA0), Color(0xFF07323C)],
      [Color(0xFFE0A02B), Color(0xFF7A4A10)],
      [Color(0xFFD9497B), Color(0xFF6C1838)],
    ];
    return t[id.codeUnits.fold<int>(0, (a, b) => a + b) % t.length];
  }

  @override
  Widget build(BuildContext context) {
    final h = height ?? size;
    final c = tone(song?.id ?? '');
    final none = DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c)),
      child: Center(child: Icon(Icons.music_note_rounded, color: _white.withAlpha(150), size: math.min(size, h) * .36)),
    );
    final want = px > 0 ? px : (size * 2 > 320 ? 544 : (size * 2 > 130 ? 302 : 120));
    final url = song?.cover(want) ?? '';
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: h,
        child: url.isEmpty
            ? none
            : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, width: size, height: h, fadeInDuration: const Duration(milliseconds: 250), placeholder: (_, __) => none, errorWidget: (_, __, ___) => none),
      ),
    );
  }
}

/// The page's background: the cover of the song, very soft, behind everything. The glass lies on it.
class _Behind extends StatelessWidget {
  final Song? song;
  final bool deep; // the player and the lyrics: dark, with white letters
  const _Behind(this.song, {this.deep = false});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), snd = Music.I.sound, black = snd.black && (VC.dark || deep);
    return Positioned.fill(
      child: RepaintBoundary(
        child: ColoredBox(
          color: black ? Colors.black : deep ? const Color(0xFF0B1410) : VC.bg,
          child: Stack(fit: StackFit.expand, children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 700),
              child: song == null || black || !snd.tint
                  ? const SizedBox.expand()
                  : ImageFiltered(
                      key: ValueKey(song!.id),
                      imageFilter: ImageFilter.blur(sigmaX: 46, sigmaY: 46, tileMode: TileMode.mirror),
                      child: Cover(song, size: size.width, height: size.height, radius: 0, px: 120),
                    ),
            ),
            ColoredBox(color: black ? Colors.transparent : deep ? const Color(0xFF07100C).withAlpha(120) : VC.bg.withAlpha(VC.dark ? 178 : 168)),
          ]),
        ),
      ),
    );
  }
}

/// A pane of glass. [blur] only for the few that lie over moving things (it costs the phone work).
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool blur, deep;
  final VoidCallback? onTap;
  const Glass({super.key, required this.child, this.radius = 24, this.padding = EdgeInsets.zero, this.blur = false, this.deep = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final light = !deep && !VC.dark;
    final r = BorderRadius.circular(radius);
    Widget w = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: light ? [_white.withAlpha(blur ? 225 : 205), _white.withAlpha(blur ? 195 : 140)] : blur ? [const Color(0xC82A3630), const Color(0xC8161F1A)] : [_white.withAlpha(46), _white.withAlpha(20)]),
        border: Border.all(color: _white.withAlpha(light ? 190 : 52)),
      ),
      child: Material(type: MaterialType.transparency, borderRadius: r, clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child))),
    );
    if (blur) w = ClipRRect(borderRadius: r, child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22), child: w));
    return w;
  }
}

class _Round extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size, box;
  final Color? color;
  final bool deep, bare;
  const _Round(this.icon, this.label, this.onTap, {this.size = 24, this.box = 46, this.color, this.deep = false, this.bare = false});
  @override
  Widget build(BuildContext context) {
    final b = SizedBox(width: box, height: box, child: Icon(icon, size: size, color: color ?? (deep ? _white : VC.text)));
    return Tooltip(message: label, child: bare ? InkResponse(onTap: onTap, radius: box / 2, child: b) : Glass(radius: box / 2, deep: deep, onTap: onTap, child: b));
  }
}

/// One song in a list.
class SongRow extends StatelessWidget {
  final Song song;
  final VoidCallback onTap;
  final Widget? end;
  final bool deep;
  const SongRow(this.song, {super.key, required this.onTap, this.end, this.deep = false});
  @override
  Widget build(BuildContext context) {
    final on = Music.I.now == song;
    final ink = deep ? _white : VC.text;
    return InkWell(
      onTap: onTap,
      onLongPress: () => songMenu(context, song),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
        child: Row(children: [
          Stack(alignment: Alignment.center, children: [
            Cover(song, size: 52),
            if (on) Container(width: 52, height: 52, decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(14)), child: _Bars(on: Music.I.playing)),
          ]),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: on && !deep ? VC.green : ink)),
              const SizedBox(height: 2),
              Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: deep ? _white.withAlpha(180) : VC.sub)),
            ]),
          ),
          end ?? _Round(Icons.add_rounded, tx('Play next'), () { Music.I.add(song); _say(context, tx('Added')); }, bare: true, color: deep ? _white : VC.green),
        ]),
      ),
    );
  }
}

void _say(BuildContext context, String t) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(t), duration: const Duration(milliseconds: 1500), behavior: SnackBarBehavior.floating, margin: const EdgeInsets.fromLTRB(20, 0, 20, 96)));

/// Three little bars that move while a song plays.
class _Bars extends StatefulWidget {
  final bool on;
  const _Bars({required this.on});
  @override
  State<_Bars> createState() => _BarsState();
}

class _BarsState extends State<_Bars> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat();
  }

  @override
  void didUpdateWidget(_Bars old) {
    super.didUpdateWidget(old);
    widget.on ? (_c.isAnimating ? null : _c.repeat()) : _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++) Container(width: 4, height: 8 + 10 * math.sin((_c.value * 2 + i * .7) * math.pi).abs(), margin: const EdgeInsets.symmetric(horizontal: 1.5), decoration: BoxDecoration(color: _white, borderRadius: BorderRadius.circular(2))),
        ]),
      );
}

/// Lies under every music page: the background, and the little player at the bottom.
class _Shell extends StatelessWidget {
  final WidgetBuilder page; // built again whenever the song or a list changes
  final Widget? nav; // the five tabs, only on the first page
  const _Shell(this.page, {this.nav});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Music.I,
        builder: (context, _) {
          final m = Music.I;
          if (m.note != null) {
            final n = m.note!;
            m.note = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) _say(context, n);
            });
          }
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: VC.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            child: Scaffold(
              backgroundColor: VC.bg,
              resizeToAvoidBottomInset: false,
              body: Stack(children: [
                _Behind(m.now ?? (m.recent.isEmpty ? null : m.recent.first)),
                Positioned.fill(child: SafeArea(bottom: false, child: page(context))),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 10 + MediaQuery.viewPaddingOf(context).bottom,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [if (m.now != null) _Mini(), if (nav != null) ...[const SizedBox(height: 8), nav!]]), // the mini player is not const: built again with every change
                ),
              ]),
            ),
          );
        },
      );
}

class _Mini extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final m = Music.I, s = m.now!;
    return GestureDetector(
      onVerticalDragEnd: (d) => (d.primaryVelocity ?? 0) < -120 ? openPlayer(context) : null,
      child: Glass(
        radius: 24,
        blur: true,
        onTap: () => openPlayer(context),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 9, 6, 7),
            child: Row(children: [
              Cover(s, size: 46, radius: 14),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: VC.text)),
                  Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
                ]),
              ),
              _PlayIcon(size: 30, box: 46, color: VC.text),
              _Round(Icons.skip_next_rounded, tx('Next'), m.skip, bare: true, size: 28),
            ]),
          ),
          ValueListenableBuilder<int>(
            valueListenable: m.pos,
            builder: (_, p, __) => LinearProgressIndicator(value: m.dur <= 0 ? 0 : (p / m.dur).clamp(0, 1), minHeight: 2.5, color: VC.green, backgroundColor: VC.text.withAlpha(20)),
          ),
        ]),
      ),
    );
  }
}

class _PlayIcon extends StatelessWidget {
  final double size, box;
  final Color color;
  // ignore: prefer_const_constructors_in_immutables
  _PlayIcon({required this.size, required this.box, required this.color});
  @override
  Widget build(BuildContext context) {
    final m = Music.I;
    return Tooltip(
      message: m.playing ? tx('Pause') : tx('Play'),
      child: InkResponse(
        onTap: m.toggle,
        radius: box / 2,
        child: SizedBox(
          width: box,
          height: box,
          child: m.loading
              ? Center(child: SizedBox(width: size * .72, height: size * .72, child: CircularProgressIndicator(strokeWidth: 2.6, color: color)))
              : AnimatedSwitcher(duration: const Duration(milliseconds: 160), transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c), child: Icon(m.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(m.playing), size: size, color: color)),
        ),
      ),
    );
  }
}

/// Zane Music: the five tabs. Every tab stays as it was when another one is opened.
class MusicPageHome extends StatefulWidget {
  final int tab;
  final String open; // from a notification: 'chat:<id>'
  const MusicPageHome({super.key, this.tab = 0, this.open = ''});
  @override
  State<MusicPageHome> createState() => _MusicPageHomeState();
}

class _MusicPageHomeState extends State<MusicPageHome> {
  late int _tab = widget.tab;
  late final Set<int> _made = {_tab};

  @override
  void initState() {
    super.initState();
    Music.I.start();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (AccountApi.I.loggedIn) {
        try {
          await Social.I.who();
        } catch (_) {}
      }
      if (widget.open.startsWith('chat:') && mounted) _open(context, FriendChat({'id': widget.open.substring(5)}));
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (done, _) {
          if (!done) setState(() => _tab = 0);
        },
        child: _Shell(
          (context) => IndexedStack(index: _tab, children: [
            for (final (i, w) in [const _HomeTab(), const _ExploreTab(), _LibraryTab(), const _FriendsTab(), const _BoardsTab()].indexed) _made.contains(i) ? TickerMode(enabled: i == _tab, child: w) : const SizedBox.shrink(),
          ]),
          nav: Glass(
            radius: 28,
            blur: true,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: Row(children: [
              for (final (i, (icon, on, t)) in [
                (Icons.home_outlined, Icons.home_rounded, tx('Home')),
                (Icons.explore_outlined, Icons.explore_rounded, tx('Explore')),
                (Icons.library_music_outlined, Icons.library_music_rounded, tx('Library')),
                (Icons.people_outline_rounded, Icons.people_rounded, tx('Friends')),
                (Icons.emoji_events_outlined, Icons.emoji_events_rounded, tx('Boards')),
              ].indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: _tab == i,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => (_tab = i, _made.add(i)));
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Stack(clipBehavior: Clip.none, children: [
                            Icon(_tab == i ? on : icon, size: 24, color: _tab == i ? VC.green : VC.sub),
                            if (i == 3)
                              ValueListenableBuilder<int>(
                                valueListenable: Social.I.unread,
                                builder: (_, n, __) => n == 0 ? const SizedBox.shrink() : Positioned(right: -9, top: -4, child: _Count(n)),
                              ),
                          ]),
                          const SizedBox(height: 2),
                          Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _tab == i ? VC.green : VC.sub)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

class _Count extends StatelessWidget {
  final int n;
  const _Count(this.n);
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(9)),
        child: Center(widthFactor: 1, child: Text(n > 99 ? '99+' : '$n', textScaler: TextScaler.noScaling, style: const TextStyle(color: _white, fontSize: 11, fontWeight: FontWeight.w800, height: 1))),
      );
}

double _under(BuildContext context, {bool nav = false}) => (nav ? 170 : 104) + MediaQuery.viewPaddingOf(context).bottom;

Widget _titleRow(String t, [VoidCallback? all]) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 12, 10),
      child: Row(children: [
        Expanded(child: Text(t, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: VC.text))),
        if (all != null) _Round(Icons.chevron_right_rounded, t, all, bare: true, color: VC.sub, box: 40),
      ]),
    );

Widget _shelfOf(BuildContext context, String t, List<Song> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleRow(t, () => _open(context, SongList(t, () async => l))),
      SizedBox(
        height: 192,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: math.min(l.length, 15),
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) => GestureDetector(
            onTap: () => Music.I.play(l, i),
            onLongPress: () => songMenu(context, l[i]),
            child: SizedBox(
              width: 136,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Cover(l[i], size: 136, radius: 22, px: 302),
                const SizedBox(height: 8),
                Text(l[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: VC.text)),
                Text(l[i].artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
              ]),
            ),
          ),
        ),
      ),
    ]);

/// The songs of the first page, kept for some hours. The search shows the first row too.
class _Fresh {
  static final _y = DateTime.now().year;
  static final rows = [('සිංහල', 'sinhala songs'), ('தமிழ்', 'tamil hit songs $_y'), ('Hindi', 'hindi hit songs $_y'), ('English', 'top english hits $_y')];
  static final top = ValueNotifier<List<Song>?>(null);
  static final got = <int, List<Song>>{};
  static DateTime _when = DateTime(2000);
  static Future<void>? _going;

  static Future<void> load({bool again = false}) {
    if (!again && top.value != null && DateTime.now().difference(_when).inHours < 3) return Future.value();
    return _going ??= _load().whenComplete(() => _going = null);
  }

  static Future<void> _load() async {
    final l = await MusicApi.shelf('new sinhala songs $_y', loved: false);
    if (l.isEmpty) throw Exception('empty');
    // the ones heard already go to the back: something new stands in front
    top.value = [...l.where((s) => !Taste.I.known(s.id)), ...l.where((s) => Taste.I.known(s.id))].take(10).toList();
    _when = DateTime.now();
    for (var i = 0; i < rows.length; i++) {
      try {
        final l = await MusicApi.shelf(rows[i].$2, loved: i != 0);
        if (l.length > 2) got[i] = l.where((s) => i != 0 || !top.value!.contains(s)).toList();
        top.value = [...top.value!]; // tells the pages
      } catch (_) {}
    }
  }
}

class _Tile extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color a, ink;
  final VoidCallback onTap;
  final double? width;
  final double height;
  const _Tile(this.text, this.icon, this.a, this.ink, this.onTap, {this.width, this.height = 92});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(a, _white, .18)!.withAlpha(238), a.withAlpha(222)]), border: Border.all(color: _white.withAlpha(90))),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Icon(icon, color: ink, size: 23), Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 16.5, fontWeight: FontWeight.w800))]),
              ),
            ),
          ),
        ),
      );
}

const _tones = [(Color(0xFFF2B33D), Color(0xFF3A2600)), (Color(0xFFCECBF6), Color(0xFF26215C)), (Color(0xFF9FE1CB), Color(0xFF04342C)), (Color(0xFFF5C4B3), Color(0xFF4A1B0C)), (Color(0xFFF4C0D1), Color(0xFF4B1528)), (Color(0xFFB5D9F4), Color(0xFF042C53))];

/// The mixes that make themselves from what is heard here.
List<(String, IconData, Future<List<Song>> Function())> _mixes() => [
      (tx('Daily mix'), Icons.play_arrow_rounded, () async {
        final own = {...Music.I.liked.take(10), ...Taste.I.most(30).take(10)}.where((s) => !s.isLocal).toList()..shuffle();
        final seeds = own.isEmpty ? (_Fresh.top.value ?? await MusicApi.shelf('sinhala songs', loved: false)) : own;
        final out = <Song>{...own.take(6)};
        for (final s in seeds.take(3)) {
          out.addAll((await MusicApi.radio(s.id)).take(16));
        }
        return out.toList()..shuffle();
      }),
      (tx('Discover'), Icons.explore_rounded, () async {
        final e = Endless();
        for (var i = 0; i < 3 && e.songs.length < 40; i++) {
          await e.next(_Fresh.top.value ?? const []);
        }
        return e.songs;
      }),
      (tx('On repeat'), Icons.repeat_rounded, () async => Taste.I.most(30).take(40).toList()),
      (tx('Rediscover'), Icons.history_rounded, () async => Taste.I.forgotten()),
    ];

class _HomeTab extends StatefulWidget {
  const _HomeTab();
  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  final _sc = ScrollController();
  final _more = Endless();
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    _Fresh.top.addListener(_set);
    _sc.addListener(() {
      if (_sc.position.pixels > _sc.position.maxScrollExtent - 900) _next();
    });
    _load();
  }

  @override
  void dispose() {
    _Fresh.top.removeListener(_set);
    _sc.dispose();
    super.dispose();
  }

  void _set() {
    if (mounted) setState(() {});
  }

  Future<void> _load([bool again = false]) async {
    if (_bad) setState(() => _bad = false);
    try {
      await _Fresh.load(again: again);
      if (mounted) _next();
    } catch (_) {
      if (mounted) setState(() => _bad = _Fresh.top.value == null);
    }
  }

  /// Further down there is always something new.
  Future<void> _next() async {
    final top = _Fresh.top.value;
    if (top == null || _more.busy) return;
    _more.not([...top, for (final l in _Fresh.got.values) ...l.take(15)]);
    final f = _more.next(top);
    _set();
    await f;
    _set();
  }

  @override
  Widget build(BuildContext context) {
    final top = _Fresh.top.value;
    return RefreshIndicator(
      color: VC.green,
      onRefresh: () => _load(true),
      child: CustomScrollView(controller: _sc, slivers: [
        SliverList.list(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 16, 0),
            child: Row(children: [
              _Round(Icons.arrow_back_rounded, tx('Back'), () => Navigator.of(context, rootNavigator: true).pop(), bare: true),
              const SizedBox(width: 2),
              Expanded(child: Text('Zane Music', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6, color: VC.text))),
              _Round(Icons.graphic_eq_rounded, tx('Sound'), () => _open(context, const SoundPage()), size: 22),
              const SizedBox(width: 8),
              _Round(Icons.settings_rounded, tx('Settings'), () => _open(context, const MusicSettings()), size: 22),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Glass(
              radius: 27,
              onTap: () => _open(context, const MusicSearch()),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
              child: Row(children: [Icon(Icons.search_rounded, color: VC.green, size: 23), const SizedBox(width: 12), Text(tx('Search songs'), style: TextStyle(fontSize: 16, color: VC.sub))]),
            ),
          ),
          if (_bad)
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 90, 40, 0),
              child: Column(children: [
                Icon(Icons.wifi_off_rounded, size: 44, color: VC.sub),
                const SizedBox(height: 12),
                Text(tx('No internet. Try again.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: VC.text)),
                const SizedBox(height: 14),
                FilledButton(onPressed: _load, child: Text(tx('Try again'))),
              ]),
            )
          else ...[
            _titleRow(tx('Trending')),
            top == null ? const _Wait(height: 300) : _Deck(top),
            _titleRow(tx('Mixes')),
            SizedBox(
              height: 118,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                for (final (i, (t, icon, load)) in _mixes().indexed)
                  Padding(padding: const EdgeInsets.only(right: 12), child: _Tile(t, icon, _tones[i].$1, _tones[i].$2, () => _open(context, SongList(t, load)), width: 128, height: 118)),
              ]),
            ),
            if (Music.I.recent.length > 2) _shelfOf(context, tx('Played lately'), Music.I.recent),
            for (final (i, r) in _Fresh.rows.indexed)
              if (_Fresh.got[i] != null) _shelfOf(context, r.$1, _Fresh.got[i]!),
            if (_more.songs.isNotEmpty) _titleRow(tx('New for you')),
          ],
        ]),
        if (!_bad)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: SliverList.builder(itemCount: _more.songs.length, itemBuilder: (_, i) => SongRow(_more.songs[i], onTap: () => Music.I.play(_more.songs, i))),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: 14, bottom: _under(context, nav: true)),
            child: _more.busy
                ? Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: VC.green)))
                : _more.bad && !_bad && top != null
                    ? Center(child: TextButton(onPressed: _next, child: Text(tx('Try again'))))
                    : null,
          ),
        ),
      ]),
    );
  }
}

void _open(BuildContext context, Widget page) => Navigator.of(context).push(smoothRoute(page));

class _Wait extends StatelessWidget {
  final double height;
  const _Wait({required this.height});
  @override
  Widget build(BuildContext context) => SizedBox(height: height, child: Center(child: CircularProgressIndicator(color: VC.green)));
}

/// The big cards. The one in the middle is large, the ones beside it lie a little behind.
class _Deck extends StatefulWidget {
  final List<Song> songs;
  const _Deck(this.songs);
  @override
  State<_Deck> createState() => _DeckState();
}

class _DeckState extends State<_Deck> {
  final _c = PageController(viewportFraction: .66, initialPage: 0);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 312,
        child: PageView.builder(
          controller: _c,
          itemCount: widget.songs.length,
          onPageChanged: (_) => HapticFeedback.selectionClick(),
          itemBuilder: (_, i) => AnimatedBuilder(
            animation: _c,
            builder: (_, child) {
              final p = _c.hasClients && _c.position.haveDimensions ? _c.page! : 0.0;
              final d = (i - p).clamp(-1.0, 1.0);
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()..setEntry(3, 2, .0011)..rotateY(-d * .34),
                child: Transform.scale(scale: 1 - d.abs() * .13, child: child),
              );
            },
            child: _card(widget.songs[i], i),
          ),
        ),
      );

  Widget _card(Song s, int i) => GestureDetector(
        onTap: () => Music.I.now == s ? Music.I.toggle() : Music.I.play(widget.songs, i),
        onLongPress: () => songMenu(context, s),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(32), boxShadow: [BoxShadow(color: Colors.black.withAlpha(50), blurRadius: 20, offset: const Offset(0, 9))]),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: Stack(fit: StackFit.expand, children: [
                LayoutBuilder(builder: (_, b) => Cover(s, size: b.maxWidth, height: b.maxHeight, radius: 0, px: 544)),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x55000000), Colors.transparent, Color(0x66000000)], stops: [0, .4, 1]))),
                Positioned(left: 18, top: 8, child: Text('${i + 1}', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, color: _white, letterSpacing: -2, shadows: [Shadow(color: Colors.black38, blurRadius: 12)]))),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 10,
                  child: Glass(
                    deep: true,
                    blur: true,
                    radius: 24,
                    padding: const EdgeInsets.fromLTRB(14, 9, 9, 9),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _white, fontSize: 16.5, fontWeight: FontWeight.w800)),
                          Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _white.withAlpha(215), fontSize: 13)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Container(width: 44, height: 44, decoration: const BoxDecoration(color: _white, shape: BoxShape.circle), child: Icon(Music.I.now == s && Music.I.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: const Color(0xFF145F43), size: 26)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}
