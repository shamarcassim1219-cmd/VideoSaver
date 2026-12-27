import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// The app has one colour, the same everywhere and all the time. The page itself is plain (VC.bg); the picture made here is the deep
/// one behind the player. It is worked out once, 48 x 48 points, and only stretched, so nothing is blurred while the app runs.
class Look {
  Look._();
  static final Look I = Look._();

  static const _n = 6; // the soft picture is made of 6 x 6 colours
  // the one colour of the app, a little lighter and darker: behind the player and on the coloured cards
  static const _soft = [
    0xFF5A8BF5, 0xFF5686ED, 0xFF5381E6, 0xFF4F7CDF, 0xFF4C77D8, 0xFF4872D1,
    0xFF4F7CDF, 0xFF4C77D8, 0xFF4872D1, 0xFF456DCA, 0xFF4169C2, 0xFF3E64BB,
    0xFF456DCA, 0xFF4169C2, 0xFF3E64BB, 0xFF3A5FB4, 0xFF375AAD, 0xFF3355A6,
    0xFF3A5FB4, 0xFF375AAD, 0xFF3355A6, 0xFF30509F, 0xFF2C4B98, 0xFF294790,
    0xFF30509F, 0xFF2C4B98, 0xFF294790, 0xFF254289, 0xFF223D82, 0xFF1E387B,
    0xFF254289, 0xFF223D82, 0xFF1E387B, 0xFF1B3374, 0xFF172E6D, 0xFF142A66,
  ];
  static const seed = Color(0xFF2B62D9);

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

  /// Before the first page.
  Future<void> init() async {
    unawaited(SharedPreferences.getInstance().then((p) => p.remove('look'))); // colours of songs, kept by older versions
    await paint();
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
    if (deep.value != null) return;
    const s = 48;
    final f = Uint8List(s * s * 4);
    double ch(int v, int k) => ((v >> (16 - 8 * k)) & 0xFF).toDouble();
    double ease(double t) => t * t * (3 - 2 * t);
    for (var y = 0; y < s; y++) {
      final fy = y / (s - 1) * (_n - 1), y0 = fy.floor().clamp(0, _n - 2), ty = ease(fy - y0);
      for (var x = 0; x < s; x++) {
        final fx = x / (s - 1) * (_n - 1), x0 = fx.floor().clamp(0, _n - 2), tx = ease(fx - x0), o = (y * s + x) * 4, p = y0 * _n + x0;
        for (var k = 0; k < 3; k++) {
          final v = (ch(_soft[p], k) * (1 - tx) + ch(_soft[p + 1], k) * tx) * (1 - ty) + (ch(_soft[p + _n], k) * (1 - tx) + ch(_soft[p + _n + 1], k) * tx) * ty;
          f[o + k] = (v * 0.5).round().clamp(0, 255);
        }
        f[o + 3] = 255;
      }
    }
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(f, s, s, ui.PixelFormat.rgba8888, c.complete);
    deep.value = await c.future;
  }

  /// The strong and the soft colours as a gradient, for a card.
  List<Color> get card {
    final a = readable(seed, false);
    return [Color.lerp(a, Color(_soft[_n * 2 + 1]), 0.35)!, a, Color.lerp(a, const Color(0xFF000000), 0.35)!];
  }
}

/// What lies behind a page: the one page colour.
class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: VC.bg,
        child: child,
      );
}

/// [deep]: the dark picture behind the player. Without it there is only the page colour.
class Wash extends StatelessWidget {
  final bool deep;
  const Wash({super.key, this.deep = false});
  @override
  Widget build(BuildContext context) => !deep ? const SizedBox.shrink() : IgnorePointer(
        child: RepaintBoundary(
          child: Align(
            alignment: Alignment.topCenter,
            child: FractionallySizedBox(
              heightFactor: 1,
              widthFactor: 1,
              child: ValueListenableBuilder<ui.Image?>(
                valueListenable: Look.I.deep,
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
