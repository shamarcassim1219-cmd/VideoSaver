import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// The colours of the app come from the cover of the song that plays: one strong colour for buttons and marks, and a soft
/// picture behind every page. Nothing is blurred while the app runs (that is what makes phones stutter): the soft picture
/// is worked out once for each song, 48 x 48 points, and only stretched.
class Look extends ChangeNotifier {
  Look._();
  static final Look I = Look._();

  static const _n = 6; // the soft picture is made of 6 x 6 colours
  // before the first song: a calm evening sky
  static const _first = [
    0xFF8FB4F2, 0xFF9DB9F5, 0xFFB1BDF6, 0xFFC7C4F6, 0xFFDCCBF4, 0xFFEFD3EE, //
    0xFF93B6F3, 0xFFA3BCF5, 0xFFB8C1F6, 0xFFCFC9F5, 0xFFE4D1F1, 0xFFF4D9E9,
    0xFF9CBCF4, 0xFFAEC2F6, 0xFFC4C8F6, 0xFFDACFF3, 0xFFECD7EE, 0xFFF8DFE4,
    0xFFA9C4F5, 0xFFBCCAF6, 0xFFD0D0F5, 0xFFE3D7F1, 0xFFF1DFEA, 0xFFFBE6E0,
    0xFFB9CEF6, 0xFFCAD3F6, 0xFFDCD9F4, 0xFFEBE0EF, 0xFFF6E7E8, 0xFFFDEDDF,
    0xFFCAD9F7, 0xFFD8DEF6, 0xFFE6E3F4, 0xFFF1E9EF, 0xFFF9EFE9, 0xFFFEF3E3,
  ];
  static const _firstSeed = Color(0xFF2B62D9);

  List<int> _soft = _first;
  Color _seed = _firstSeed;
  String _for = '';
  SharedPreferences? _p;

  /// The soft picture, light or dark, fading out to the bottom. Null for a moment at the start.
  final wash = ValueNotifier<ui.Image?>(null);

  /// The same picture, dark and closed: behind the player.
  final deep = ValueNotifier<ui.Image?>(null);

  /// The colours of a song that has no cover.
  static List<Color> tones(String id) {
    const t = [
      [Color(0xFF7A5BD0), Color(0xFF2B2358)],
      [Color(0xFFE8704A), Color(0xFF7A2A1C)],
      [Color(0xFF4A7FE0), Color(0xFF16305F)],
      [Color(0xFF1C8AA0), Color(0xFF07323C)],
      [Color(0xFFE0A02B), Color(0xFF7A4A10)],
      [Color(0xFFD9497B), Color(0xFF6C1838)],
    ];
    return t[id.codeUnits.fold<int>(0, (a, b) => a + b) % t.length];
  }

  /// Read before the first page, so that the app opens in the colours it was closed with.
  Future<void> init() async {
    final p = _p = await SharedPreferences.getInstance();
    try {
      final l = (p.getString('look') ?? '').split(',').map(int.parse).toList();
      if (l.length == _n * _n + 1) {
        _seed = Color(l.first);
        _soft = l.sublist(1);
      }
    } catch (_) {}
    VC.seed = _seed;
    await paint();
  }

  /// Another song: its cover gives the colours.
  Future<void> song(String id, String cover) async {
    final tones = Look.tones(id);
    if (id == _for) return;
    _for = id;
    var c = <int>[];
    if (cover.isNotEmpty) {
      try {
        c = await _small(cover);
      } catch (_) {}
    }
    if (_for != id) return;
    // no cover (a song of the phone, no internet): the colours of the drawn one
    if (c.isEmpty) c = [for (var i = 0; i < _n * _n; i++) Color.lerp(tones.first, tones.last, (i ~/ _n + i % _n) / (2 * _n - 2))!.toARGB32()];
    _soft = c;
    _seed = strong(c);
    unawaited(_p?.setString('look', [_seed.toARGB32(), ..._soft].join(',')));
    VC.seed = _seed;
    await paint();
    ThemeCtl.I.recolour();
    notifyListeners();
  }

  /// The cover, 6 x 6.
  static Future<List<int>> _small(String url) {
    final done = Completer<List<int>>();
    final s = ResizeImage(CachedNetworkImageProvider(url), width: 24, height: 24).resolve(ImageConfiguration.empty);
    late final ImageStreamListener l;
    l = ImageStreamListener((i, _) async {
      s.removeListener(l);
      try {
        final b = (await i.image.toByteData(format: ui.ImageByteFormat.rawRgba))!, w = i.image.width, h = i.image.height, out = <int>[];
        for (var y = 0; y < _n; y++) {
          for (var x = 0; x < _n; x++) {
            var r = 0, g = 0, u = 0, k = 0;
            for (var yy = y * h ~/ _n; yy < math.max((y + 1) * h ~/ _n, y * h ~/ _n + 1); yy++) {
              for (var xx = x * w ~/ _n; xx < math.max((x + 1) * w ~/ _n, x * w ~/ _n + 1); xx++) {
                final o = (yy * w + xx) * 4;
                r += b.getUint8(o);
                g += b.getUint8(o + 1);
                u += b.getUint8(o + 2);
                k++;
              }
            }
            out.add(0xFF000000 | (r ~/ k) << 16 | (g ~/ k) << 8 | u ~/ k);
          }
        }
        i.dispose();
        if (!done.isCompleted) done.complete(out);
      } catch (e) {
        if (!done.isCompleted) done.completeError(e);
      }
    }, onError: (e, _) {
      s.removeListener(l);
      if (!done.isCompleted) done.completeError(e);
    });
    s.addListener(l);
    return done.future.timeout(const Duration(seconds: 12));
  }

  /// The colour that stands out most.
  static Color strong(List<int> c) {
    final w = List.filled(12, 0.0), x = List.filled(12, 0.0), y = List.filled(12, 0.0), sat = List.filled(12, 0.0);
    for (final v in c) {
      final h = HSVColor.fromColor(Color(v)), k = (h.hue / 30).floor() % 12, m = h.saturation * h.saturation * (0.25 + h.value);
      w[k] += m;
      x[k] += m * math.cos(h.hue * math.pi / 180);
      y[k] += m * math.sin(h.hue * math.pi / 180);
      sat[k] += m * h.saturation;
    }
    var b = 0;
    for (var i = 1; i < 12; i++) {
      if (w[i] > w[b]) b = i;
    }
    if (w[b] < 0.12) return const Color(0xFF3E4A63); // a cover without colour
    final hue = (math.atan2(y[b], x[b]) * 180 / math.pi + 360) % 360;
    return HSLColor.fromAHSL(1, hue, (sat[b] / w[b] * 0.55 + 0.35).clamp(0.45, 0.82), 0.45).toColor();
  }

  /// [c] as light or dark as it must be to read well as text on the page, and with white words on it.
  static Color readable(Color c, bool dark) {
    var h = HSLColor.fromColor(c);
    final want = dark ? 0.24 : 0.155;
    for (var i = 0; i < 60; i++) {
      final l = h.toColor().computeLuminance();
      if (dark ? (l - want).abs() < 0.02 : l <= want) break;
      h = h.withLightness((h.lightness + (l > want ? -0.012 : 0.012)).clamp(0.05, 0.95));
    }
    return h.toColor();
  }

  Future<void> paint() async {
    const s = 48;
    final d = Uint8List(s * s * 4), f = Uint8List(s * s * 4), dark = VC.dark;
    double ch(int v, int k) => ((v >> (16 - 8 * k)) & 0xFF).toDouble();
    double ease(double t) => t * t * (3 - 2 * t);
    // a dark cover still gives clear colours on white, not grey
    int clear(int c) {
      final top = math.max(c >> 16 & 0xFF, math.max(c >> 8 & 0xFF, c & 0xFF)), k = top == 0 ? 1.0 : (205 / top).clamp(1.0, 4.0);
      int up(int v) => (v * k).round().clamp(0, 255);
      return 0xFF000000 | up(c >> 16 & 0xFF) << 16 | up(c >> 8 & 0xFF) << 8 | up(c & 0xFF);
    }

    final light = [for (final c in _soft) dark ? c : clear(c)];
    for (var y = 0; y < s; y++) {
      final fy = y / (s - 1) * (_n - 1), y0 = fy.floor().clamp(0, _n - 2), ty = ease(fy - y0);
      // strong on top, nothing below two thirds
      final a = (1 - ease(((y / (s - 1) - 0.12) / 0.88).clamp(0.0, 1.0))) * (dark ? 0.5 : 0.62);
      for (var x = 0; x < s; x++) {
        final fx = x / (s - 1) * (_n - 1), x0 = fx.floor().clamp(0, _n - 2), tx = ease(fx - x0), o = (y * s + x) * 4;
        for (var k = 0; k < 3; k++) {
          final p = y0 * _n + x0;
          final v = (ch(_soft[p], k) * (1 - tx) + ch(_soft[p + 1], k) * tx) * (1 - ty) + (ch(_soft[p + _n], k) * (1 - tx) + ch(_soft[p + _n + 1], k) * tx) * ty;
          final u = (ch(light[p], k) * (1 - tx) + ch(light[p + 1], k) * tx) * (1 - ty) + (ch(light[p + _n], k) * (1 - tx) + ch(light[p + _n + 1], k) * tx) * ty;
          f[o + k] = (v * 0.5).round().clamp(0, 255);
          d[o + k] = ((dark ? v * 0.72 : u + (255 - u) * 0.14) * a).round().clamp(0, 255); // the points carry their own see-through
        }
        d[o + 3] = (a * 255).round();
        f[o + 3] = 255;
      }
    }
    Future<ui.Image> make(Uint8List x) {
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(x, s, s, ui.PixelFormat.rgba8888, c.complete);
      return c.future;
    }

    wash.value = await make(d);
    deep.value = await make(f);
  }

  /// The strong and the soft colours as a gradient, for a card.
  List<Color> get card {
    final a = readable(_seed, false);
    return [Color.lerp(a, Color(_soft[_n * 2 + 1]), 0.35)!, a, Color.lerp(a, const Color(0xFF000000), 0.35)!];
  }
}

/// What lies behind a page: the page colour and the soft picture on top of it.
class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: VC.bg,
        child: Stack(fit: StackFit.passthrough, children: [
          const Positioned.fill(child: Wash()),
          child,
        ]),
      );
}

/// The soft picture alone. [deep]: the dark one that fills the whole page.
class Wash extends StatelessWidget {
  final bool deep;
  const Wash({super.key, this.deep = false});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: Align(
            alignment: Alignment.topCenter,
            child: FractionallySizedBox(
              heightFactor: deep ? 1 : 0.72,
              widthFactor: 1,
              child: ValueListenableBuilder<ui.Image?>(
                valueListenable: deep ? Look.I.deep : Look.I.wash,
                builder: (_, i, __) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 900),
                  layoutBuilder: (c, p) => Stack(fit: StackFit.expand, children: [...p, if (c != null) c]),
                  child: i == null ? const SizedBox.expand() : RawImage(key: ObjectKey(i), image: i, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                ),
              ),
            ),
          ),
        ),
      );
}
