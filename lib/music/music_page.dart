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
import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/config.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/nav.dart';
import '../core/pill_nav.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'music.dart';
import '../screens/photo_editor.dart';
import 'lock.dart';
import 'music_api.dart';
import 'social.dart';
import 'taste.dart';

part 'music_card.dart';
part 'music_lists.dart';
part 'music_people.dart';
part 'music_community.dart';
part 'music_player.dart';
part 'music_rows.dart';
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

  @override
  Widget build(BuildContext context) {
    final h = height ?? size;
    final c = Look.tones(song?.id ?? '');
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

/// The page's background: the soft colours of the song. [deep]: the player and the lyrics, dark, with white letters.
class _Behind extends StatelessWidget {
  final bool deep;
  const _Behind({this.deep = false});

  @override
  Widget build(BuildContext context) {
    final snd = Music.I.sound, black = snd.black && (VC.dark || deep);
    return Positioned.fill(
      child: ColoredBox(
        color: black ? Colors.black : deep ? const Color(0xFF17171B) : VC.bg,
        child: black || !snd.tint ? const SizedBox.expand() : Wash(deep: deep),
      ),
    );
  }
}

/// A pane of glass. [blur]: it lies over things that move, so it is almost closed (nothing is blurred live: that is what stutters).
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool blur, deep;
  final VoidCallback? onTap;
  const Glass({super.key, required this.child, this.radius = 24, this.padding = EdgeInsets.zero, this.blur = false, this.deep = false, this.onTap});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: deep
            ? BoxDecoration(borderRadius: BorderRadius.circular(radius), color: blur ? const Color(0x8C000000) : const Color(0x24FFFFFF), border: Border.all(color: _white.withAlpha(34), width: .8))
            : glass(radius, solid: blur),
        child: Material(type: MaterialType.transparency, borderRadius: BorderRadius.circular(radius), clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child))),
      );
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
  final int n;
  final double tall;
  final Color color;
  const _Bars({required this.on, this.n = 3, this.tall = 18, this.color = _white});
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
          for (var i = 0; i < widget.n; i++) Container(width: 4, height: widget.tall * (.4 + .6 * math.sin((_c.value * 2 + i * .7) * math.pi).abs()), margin: const EdgeInsets.symmetric(horizontal: 1.5), decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2))),
        ]),
      );
}

/// Lies under every music page: the background, and the little player at the bottom.
class _Shell extends StatelessWidget {
  final WidgetBuilder page; // built again whenever the song or a list changes
  final Widget? nav; // the five tabs, only on the first page
  final bool mini; // the little player (the Songs page has its own big card)
  final Widget? over; // stays in its place while the page moves
  const _Shell(this.page, {this.nav, this.mini = true, this.over});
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
            value: barsFor(VC.dark),
            child: Scaffold(
              backgroundColor: VC.bg,
              resizeToAvoidBottomInset: false,
              body: Stack(children: [
                const _Behind(),
                Positioned.fill(child: SafeArea(bottom: false, child: page(context))),
                if (over != null) over!,
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 14 + MediaQuery.viewPaddingOf(context).bottom,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [if (m.now != null && mini) _Mini(), if (nav != null) ...[const SizedBox(height: 8), nav!]]), // the mini player is not const: built again with every change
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
      onVerticalDragEnd: (d) => (d.primaryVelocity ?? 0) < -120 ? openPlayer(context, grow: true) : null,
      child: Glass(
        radius: 32,
        blur: true,
        onTap: () => openPlayer(context, grow: true),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 9, 6, 7),
            child: Row(children: [
              Cover(s, size: 46, radius: 23),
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

  final _low = ValueNotifier(false); // the menu goes down while somebody reads down the songs

  @override
  void dispose() {
    _low.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Shell(
        (context) => NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (_tab == 0 && n.metrics.axis == Axis.vertical && n.direction != ScrollDirection.idle) _low.value = n.direction == ScrollDirection.reverse && n.metrics.pixels > 120;
            return false;
          },
          child: IndexedStack(index: _tab, children: [
            for (final (i, w) in [const _HomeTab(), const _ExploreTab(), _LibraryTab(), const _FriendsTab(), const _BoardsTab()].indexed) _made.contains(i) ? TickerMode(enabled: i == _tab, child: w) : const SizedBox.shrink(),
          ]),
        ),
        mini: _tab != 0,
        // the way back to Home is always there, also while the songs move
        over: Positioned(left: 16, top: 8 + MediaQuery.viewPaddingOf(context).top, child: GlassRound(Icons.arrow_back_ios_new_rounded, tx('Back'), () => Navigator.of(context).pop(), solid: true)),
        nav: ValueListenableBuilder<bool>(
          valueListenable: _low,
          builder: (_, low, child) => AnimatedSlide(offset: Offset(0, low && _tab == 0 ? 1.7 : 0), duration: const Duration(milliseconds: 420), curve: const Cubic(.3, 1, .25, 1), child: child),
          child: ValueListenableBuilder<int>(
            valueListenable: Social.I.unread,
            builder: (_, n, __) => PillNav(
              items: [
                PillItem(Icons.music_note_rounded, tx('Songs')),
                PillItem(Icons.explore_rounded, tx('Explore')),
                PillItem(Icons.library_music_rounded, tx('Library')),
                PillItem(Icons.people_rounded, tx('Community'), badge: n),
                PillItem(Icons.emoji_events_rounded, tx('Boards')),
              ],
              selected: _tab,
              onSelect: (i) => setState(() {
                _low.value = false;
                _tab = i;
                _made.add(i);
              }),
            ),
          ),
        ),
      );
}

typedef _Count = CountDot;

double _under(BuildContext context, {bool nav = false}) => (nav ? 176 : 108) + MediaQuery.viewPaddingOf(context).bottom;

Widget _titleRow(String t, [VoidCallback? all]) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 12, 10),
      child: Row(children: [
        Expanded(child: Text(t, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5, color: VC.text))),
        if (all != null) _Round(Icons.chevron_right_rounded, t, all, bare: true, color: VC.sub, box: 40),
      ]),
    );

Widget _shelfOf(BuildContext context, String t, List<Song> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleRow(t, () => _open(context, SongList(t, () async => l))),
      SizedBox(
        height: 202,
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

/// The songs of the first page. Another day: other songs. The search shows the first ones too.
class _Fresh {
  static final _y = DateTime.now().year;
  static final top = ValueNotifier<List<Song>?>(null);
  static Shelf trending = Shelf('Trending', const []);
  static List<Shelf> rows = const [];
  static int _day = 0;
  static Future<void>? _going;

  static Shelf _trend() => Shelf('Trending', ['new sinhala songs $_y', 'sinhala trending songs $_y', 'aluth sindu $_y', 'sinhala hit songs $_y', 'new sinhala songs this week', 'sinhala viral songs', 'sinhala top songs $_y', 'new sinhala love songs $_y', 'new sinhala rap $_y'], tongue: 'sinhala');
  static List<Shelf> _rows() => [
        Shelf('Sinhala', const ['sinhala songs', 'best sinhala songs', 'sinhala hits', 'sinhala love songs', 'sinhala old songs', 'sinhala cover songs', 'sinhala band songs', 'sinhala sad songs', 'baila songs', 'sinhala duet songs', 'sinhala acoustic songs'], tongue: 'sinhala'),
        Shelf('Tamil', ['tamil hit songs $_y', 'tamil songs', 'tamil melody songs', 'tamil love songs', 'anirudh songs', 'ar rahman tamil songs', 'tamil kuthu songs', 'yuvan shankar raja songs', 'tamil 2000s hits'], loved: true, tongue: 'tamil'),
        Shelf('Hindi', ['hindi hit songs $_y', 'bollywood songs', 'arijit singh songs', 'hindi love songs', 'bollywood dance songs', 'hindi 90s songs', 'atif aslam songs', 'hindi sad songs', 'pritam songs'], loved: true, tongue: 'hindi'),
        Shelf('English', ['top english hits $_y', 'pop hits', 'english love songs', 'ed sheeran songs', 'r&b hits', 'english songs 2010s', 'dance pop hits', 'rock classics', 'english acoustic songs'], loved: true),
      ];

  static Future<void> load({bool again = false}) {
    if (!again && top.value != null && _day == Shown.today()) return Future.value();
    return _going ??= _load().whenComplete(() => _going = null);
  }

  static Future<void> _load() async {
    if (_day != Shown.today()) Shelf.fresh();
    final t = _trend();
    await t.more(10);
    if (t.songs.isEmpty) throw Exception('empty');
    _day = Shown.today();
    trending = t;
    final l = _rows();
    rows = l;
    top.value = [...t.songs];
    for (final r in l) {
      try {
        await r.more(9);
        if (rows != l) return;
        top.value = [...t.songs]; // tells the pages
      } catch (_) {}
    }
  }
}

const _tones = [(Color(0xFFF2B33D), Color(0xFF3A2600)), (Color(0xFFCECBF6), Color(0xFF26215C)), (Color(0xFF9FE1CB), Color(0xFF04342C)), (Color(0xFFF5C4B3), Color(0xFF4A1B0C)), (Color(0xFFF4C0D1), Color(0xFF4B1528)), (Color(0xFFB5D9F4), Color(0xFF042C53))];

/// The mixes that make themselves from what is heard here.
/// The name, the sign, the covers on the card, and how the songs are found.
List<(String, IconData, List<Song>, Future<List<Song>> Function())> _mixes() => [
      (tx('Daily mix'), Icons.play_arrow_rounded, {...Music.I.liked, ...Taste.I.most(30), ...Music.I.recent}.where((s) => s.thumb.isNotEmpty).take(2).toList(), () async {
        final own = {...Music.I.liked.take(10), ...Taste.I.most(30).take(10)}.where((s) => !s.isLocal).toList()..shuffle();
        final seeds = own.isEmpty ? (_Fresh.top.value ?? await MusicApi.shelf('sinhala songs', loved: false)) : own;
        final out = <Song>{...own.take(6)};
        for (final s in seeds.take(3)) {
          out.addAll((await MusicApi.radio(s.id)).take(16));
        }
        return out.toList()..shuffle();
      }),
      (tx('Discover'), Icons.explore_rounded, [for (final r in _Fresh.rows) ...r.songs.skip(6).take(1)].take(2).toList(), () async {
        final e = Endless();
        for (var i = 0; i < 3 && e.songs.length < 40; i++) {
          await e.next(_Fresh.top.value ?? const []);
        }
        return e.songs;
      }),
      (tx('On repeat'), Icons.repeat_rounded, Taste.I.most(30).where((s) => s.thumb.isNotEmpty).skip(2).take(2).toList(), () async => Taste.I.most(30).take(40).toList()),
      (tx('Rediscover'), Icons.history_rounded, Taste.I.forgotten().where((s) => s.thumb.isNotEmpty).take(2).toList(), () async => Taste.I.forgotten()),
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
    _more.not([...top, for (final r in _Fresh.rows) ...r.songs]);
    final f = _more.next(top);
    _set();
    await f;
    _set();
  }

  @override
  Widget build(BuildContext context) {
    final top = _Fresh.top.value;
    return LayoutBuilder(builder: (context, b) {
      final h = _SongCard.height(b);
      return Stack(children: [
        Positioned.fill(
          // under the little bar the songs go away, they do not show above it
          child: ClipRect(
            clipper: _Under(_sc),
            child: RefreshIndicator(
              color: VC.green,
              edgeOffset: 110,
              onRefresh: () => _load(true),
              child: _songs(context, top, h),
            ),
          ),
        ),
        _SongCard(_sc, top: top ?? const []),
      ]);
    });
  }

  Widget _songs(BuildContext context, List<Song>? top, double h) => CustomScrollView(controller: _sc, slivers: [
        SliverList.list(children: [
          SizedBox(height: _SongCard.start + h + 4),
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
            if (top == null) const _Wait(height: 300) else _BigCards(_Fresh.trending, key: ObjectKey(_Fresh.trending)),
            _titleRow(tx('Mixes')),
            SizedBox(
              height: 132,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                for (final (i, (t, icon, art, load)) in _mixes().indexed)
                  Padding(padding: const EdgeInsets.only(right: 12), child: _ArtTile(t, icon, _tones[i].$1, _tones[i].$2, art, () => _open(context, SongList(t, load)), width: 172, height: 132)),
              ]),
            ),
            if (Music.I.recent.length > 2) _shelfOf(context, tx('Played lately'), Music.I.recent),
            for (final (i, r) in _Fresh.rows.indexed) i.isEven ? _CoverRow(r, key: ObjectKey(r)) : _TripleRow(r, key: ObjectKey(r)),
            if (_more.songs.isNotEmpty) _titleRow(tx('New for you')),
          ],
        ]),
        if (!_bad)
          SliverPadding(
            padding: EdgeInsets.zero,
            sliver: SliverList.builder(itemCount: _more.songs.length, itemBuilder: (_, i) {
                  Shown.I.saw(_more.songs[i]);
                  return _SongLine(_more.songs[i], () => Music.I.play(_more.songs, i));
                }),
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
      ]);
}

void _open(BuildContext context, Widget page) => Navigator.of(context).push(smoothRoute(page));

class _Wait extends StatelessWidget {
  final double height;
  const _Wait({required this.height});
  @override
  Widget build(BuildContext context) => SizedBox(height: height, child: Center(child: CircularProgressIndicator(color: VC.green)));
}

