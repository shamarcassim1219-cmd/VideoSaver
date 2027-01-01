import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A message from Shamar over the whole page: its photo grows out of the middle, the words come up one after the other.
/// The same file is in Shamar (the preview there is exactly this), so it knows nothing of either app.
class NoteView extends StatefulWidget {
  final String title, text, from, button, close;
  final ImageProvider? photo; // null = a moving pearl light with the Z
  final VoidCallback? onButton;
  const NoteView({super.key, required this.title, required this.text, this.photo, this.from = '', required this.button, this.onButton, required this.close});

  static Future<void> show(BuildContext c, Widget Function(BuildContext) page) => Navigator.of(c, rootNavigator: true).push(PageRouteBuilder<void>(
        opaque: false,
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 900),
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (c, _, __) => page(c),
        transitionsBuilder: (_, a, __, child) {
          if (a.status == AnimationStatus.reverse) return FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(a), child: child));
          final t = CurvedAnimation(parent: a, curve: const Cubic(.3, 1, .3, 1));
          return ClipPath(clipper: _Opens(t), child: ScaleTransition(scale: Tween(begin: 1.25, end: 1.0).animate(t), child: child));
        },
      ));

  @override
  State<NoteView> createState() => _NoteViewState();
}

class _Opens extends CustomClipper<Path> {
  final Animation<double> t;
  _Opens(this.t) : super(reclip: t);
  @override
  Path getClip(Size s) {
    final v = t.value.clamp(0.0, 1.0);
    return Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: s.center(Offset.zero), width: s.width * ui.lerpDouble(.74, 1.02, v)!, height: s.height * ui.lerpDouble(.06, 1.02, v)!), Radius.circular(54 * (1 - v))));
  }

  @override
  bool shouldReclip(_Opens old) => old.t != t;
}

class _NoteViewState extends State<NoteView> with TickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 2300));
  late final _slow = AnimationController(vsync: this, duration: const Duration(seconds: 14));
  ImageStream? _stream;
  late final ImageStreamListener _hear = ImageStreamListener((i, _) {
    final a = i.image.width / i.image.height;
    i.dispose();
    if (mounted && a != _shape) setState(() => _shape = a);
  }, onError: (_, __) {
    if (mounted) setState(() => _bad = true);
  });
  double _shape = 0; // width / height of the photo, 0 = not here yet
  bool _bad = false, _began = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.photo != null) {
      final s = widget.photo!.resolve(createLocalImageConfiguration(context));
      if (s.key != _stream?.key) {
        _stream?.removeListener(_hear);
        _stream = s..addListener(_hear);
      }
    }
    if (_began) return;
    _began = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
    } else {
      _in.forward();
      _slow.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_hear);
    _in.dispose();
    _slow.dispose();
    super.dispose();
  }

  /// Comes up between [from] and [to] (parts of the whole time).
  Widget _up(double from, double to, Widget child, {double by = 26, bool pop = false}) {
    final t = CurvedAnimation(parent: _in, curve: Interval(from, to, curve: pop ? Curves.easeOutBack : Curves.easeOutCubic));
    return AnimatedBuilder(
      animation: t,
      child: child,
      builder: (_, c) => Opacity(opacity: t.value.clamp(0.0, 1.0), child: pop ? Transform.scale(scale: .6 + .4 * t.value, child: c) : Transform.translate(offset: Offset(0, by * (1 - t.value)), child: c)),
    );
  }

  Widget _picture(Size size) {
    final p = widget.photo;
    final moves = AnimatedBuilder(
      animation: _slow,
      builder: (_, __) {
        final v = Curves.easeInOut.transform(_slow.value);
        return CustomPaint(size: Size.infinite, painter: _Light(v));
      },
    );
    if (p == null || _bad) {
      return Stack(fit: StackFit.expand, children: [
        moves,
        Align(
          alignment: const Alignment(0, -.42),
          child: _up(
            .18,
            .5,
            AnimatedBuilder(
              animation: _slow,
              builder: (_, c) => Transform.translate(offset: Offset(0, 9 - 18 * Curves.easeInOut.transform((_slow.value * 3) % 2 > 1 ? 2 - (_slow.value * 3) % 2 : (_slow.value * 3) % 2)), child: c),
              child: Container(
                width: 148,
                height: 148,
                alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(44), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFCF6EC), Color(0xFFD6C19F)]), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 50, offset: Offset(0, 22))]),
                child: const Text('Z', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 84, height: 1, fontWeight: FontWeight.w800, color: Color(0xFF221C14))),
              ),
            ),
            pop: true,
          ),
        ),
      ]);
    }
    if (_shape == 0) return moves;
    Widget img(BoxFit f) => Image(image: p, fit: f, width: size.width, gaplessPlayback: true, excludeFromSemantics: true, errorBuilder: (_, __, ___) => const SizedBox.shrink());
    final zoom = AnimatedBuilder(animation: _slow, builder: (_, c) => Transform.scale(scale: 1 + .07 * Curves.easeInOut.transform(_slow.value), child: c), child: _shape < .8 ? SizedBox.expand(child: img(BoxFit.cover)) : img(BoxFit.fitWidth));
    if (_shape < .8) return zoom; // a tall one fills the page
    // a wide one is shown whole, in its own light
    return Stack(fit: StackFit.expand, children: [
      ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 34, sigmaY: 34, tileMode: TileMode.mirror), child: img(BoxFit.cover)),
      const ColoredBox(color: Color(0x59000000)),
      Positioned(
        left: 18,
        right: 18,
        top: MediaQuery.viewPaddingOf(context).top + 78,
        child: _up(
          .12,
          .42,
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, 18))]),
            child: ClipRRect(borderRadius: BorderRadius.circular(30), child: ConstrainedBox(constraints: BoxConstraints(maxHeight: size.height * .46), child: zoom)),
          ),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), words = widget.title.trim().split(RegExp(r'\s+')), n = math.max(1, words.length), pad = MediaQuery.viewPaddingOf(context);
    final step = math.min(.045, .3 / n);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark, systemNavigationBarColor: Colors.black, systemNavigationBarIconBrightness: Brightness.light),
      child: Material(
        color: const Color(0xFF111112),
        child: Stack(fit: StackFit.expand, children: [
          _picture(size),
          const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .14, .38, .7, 1], colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0xE6000000), Color(0xFF000000)])))),
          Positioned(
            left: 24,
            right: 24,
            bottom: 24 + pad.bottom,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (widget.from.isNotEmpty)
                _up(
                  .36,
                  .56,
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0x8C221C14), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0x33FFFFFF))),
                    child: Text(widget.from, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFFCF6EC))),
                  ),
                ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                label: widget.title,
                child: ExcludeSemantics(
                  child: Wrap(spacing: 8, children: [
                    for (final (i, w) in words.indexed)
                      _up(.42 + i * step, math.min(1, .62 + i * step), Text(w, style: const TextStyle(fontSize: 32, height: 1.25, letterSpacing: -.7, fontWeight: FontWeight.w800, color: Colors.white))),
                  ]),
                ),
              ),
              const SizedBox(height: 10),
              // a long message moves under the finger, the button stays
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: size.height * .28),
                child: _up(.62, .84, SingleChildScrollView(child: Text(widget.text, style: const TextStyle(fontSize: 16.5, height: 1.5, color: Color(0xFFE8E2D8))))),
              ),
              const SizedBox(height: 22),
              _up(
                .76,
                1,
                DecoratedBox(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFCF6EC), Color(0xFFEBDDC5), Color(0xFFD6C19F)])),
                  child: Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(30),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).pop();
                        widget.onButton?.call();
                      },
                      child: SizedBox(height: 60, width: double.infinity, child: Center(child: Text(widget.button, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF221C14))))),
                    ),
                  ),
                ),
                pop: true,
              ),
            ]),
          ),
          Positioned(
            right: 16,
            top: pad.top + 12,
            child: _up(
              .3,
              .5,
              Tooltip(
                message: widget.close,
                child: Material(
                  color: const Color(0x8C000000),
                  shape: const CircleBorder(side: BorderSide(color: Color(0x40FFFFFF))),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(onTap: () => Navigator.of(context).pop(), child: const SizedBox(width: 50, height: 50, child: Icon(Icons.close_rounded, color: Colors.white, size: 25))),
                ),
              ),
              pop: true,
            ),
          ),
        ]),
      ),
    );
  }
}

/// Warm light that moves slowly, for a message without a photo.
class _Light extends CustomPainter {
  final double v;
  const _Light(this.v);
  @override
  void paint(Canvas canvas, Size s) {
    final all = Offset.zero & s;
    canvas.drawRect(all, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A2117), Color(0xFF7C6343), Color(0xFF3A2E20)]).createShader(all));
    void glow(double x, double y, double r, Color c) {
      final o = Offset(s.width * x, s.height * y), z = s.width * r;
      canvas.drawCircle(o, z, Paint()..shader = RadialGradient(colors: [c, c.withAlpha(0)]).createShader(Rect.fromCircle(center: o, radius: z)));
    }

    glow(.1 + .35 * v, .12 + .1 * v, .9, const Color(0xB3EBDDC5));
    glow(.95 - .4 * v, .3 + .12 * v, .8, const Color(0x99C98B4B));
    glow(.4, .55 - .15 * v, .7, const Color(0x66FCF6EC));
  }

  @override
  bool shouldRepaint(_Light old) => old.v != v;
}
