import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// The one colour of the app, pearl, the same everywhere and all the time. The player alone takes its background from the cover
/// of the song (see SongGlow in the music pages).
class Look {
  Look._();
  static const pearl = Color(0xFFEADCC6), ink = Color(0xFF221C14);

  /// The big cards (new messages, the plan, the head of a page): pearl, with dark words on them.
  static const card = [Color(0xFFFCF6EC), Color(0xFFEBDDC5), Color(0xFFD6C19F)];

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
  static Future<void> init() async => unawaited(SharedPreferences.getInstance().then((p) => p.remove('look'))); // colours of songs, kept by older versions
}

/// What lies behind a page: the page colour, a little warmer in one corner.
BoxDecoration pageBack() => BoxDecoration(
      color: VC.bg,
      gradient: RadialGradient(
        center: const Alignment(.9, -1.15),
        radius: 1.15,
        colors: VC.dark ? const [Color(0xFF332D24), Color(0xFF111112)] : const [Color(0xFFF1E2C8), Color(0xFFF8F4ED)],
      ),
    );

class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) => DecoratedBox(decoration: pageBack(), child: child);
}
