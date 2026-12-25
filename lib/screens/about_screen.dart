import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/theme.dart';

typedef _Text = List<String>; // [English, Sinhala, Tamil]
String _in(_Text t) => switch (Lang.I.code) { 'si' => t[1], 'ta' => t[2], _ => t[0] };

/// Settings > About us: a few plain words, nothing more.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const _what = ['Everything in one simple app.', 'ඔක්කොම එකම simple app එකක.', 'எல்லாம் ஒரே எளிய ஆப்பில்.'];
  static const _points = <(IconData, _Text)>[
    (Icons.lock_rounded, ['Your messages are encrypted', 'ඔයාගේ messages encrypt කරලා', 'உங்கள் செய்திகள் குறியாக்கம் செய்யப்படுகின்றன']),
    (Icons.touch_app_rounded, ['Easy to use', 'පාවිච්චි කරන්න ලේසියි', 'பயன்படுத்த எளிது']),
    (Icons.schedule_rounded, ['Works day and night', 'දවල් රෑ දෙකේම වැඩ', 'இரவும் பகலும் இயங்கும்']),
    (Icons.system_update_rounded, ['New things often', 'නිතරම අලුත් දේවල්', 'அடிக்கடி புதியவை']),
    (Icons.support_agent_rounded, ['Help when you need it', 'ඕන වෙලාවට උදව්', 'தேவைப்படும்போது உதவி']),
  ];

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('aboutTitle'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
            const SizedBox(height: 8),
            const Center(child: AppLogo(size: 88)),
            const SizedBox(height: 14),
            const Text(Config.appName, textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            Text('${tr('version')} ${Config.appVersion}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
            const SizedBox(height: 6),
            const SizedBox(height: 14),
            Text(_in(_what), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 20),
            _list(_points),
            const SizedBox(height: 28),
            Text(tr('madeBy', {'team': Config.madeBy}), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: VC.sub)),
          ]),
        ),
      );

  Widget _list(List<(IconData, _Text)> items) => VCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(children: [
          for (final (i, title) in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                IconBubble(i, size: 38),
                const SizedBox(width: 12),
                Expanded(child: Text(_in(title), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
              ]),
            ),
        ]),
      );
}
