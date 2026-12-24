import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'contact_screen.dart';
import 'terms_screen.dart';

typedef _Text = List<String>; // [English, Sinhala, Tamil]
String _in(_Text t) => switch (Lang.I.code) { 'si' => t[1], 'ta' => t[2], _ => t[0] };

/// Settings > About us: a few plain words, nothing more.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const _what = [
    'Zanebot makes everyday things on your phone easier. Everything is in one simple app, and we keep making it better.',
    'ඔයාගේ දවසේ වැඩ ලේසි කරන්න තමයි Zanebot තියෙන්නේ. ඔක්කොම එකම සරල යෙදුමක. අපි ඒක දිගටම වැඩි දියුණු කරනවා.',
    'உங்கள் அன்றாட வேலைகளை Zanebot எளிதாக்குகிறது. எல்லாம் ஒரே எளிய ஆப்பில். அதை நாங்கள் தொடர்ந்து மேம்படுத்துகிறோம்.',
  ];
  static const _points = <(IconData, _Text, _Text)>[
    (Icons.touch_app_rounded, ['Easy to use', 'පාවිච්චි කරන්න ලේසියි', 'பயன்படுத்த எளிது'], ['Made for everybody', 'හැමෝටම තේරෙන විදිහට හදලා', 'அனைவருக்கும் ஏற்றது']),
    (Icons.schedule_rounded, ['Day and night', 'දවල් රෑ දෙකේම', 'இரவும் பகலும்'], ['It works while your phone is asleep', 'ෆෝන් එක පැත්තක තිබුණත් වැඩ', 'போன் ஓய்வில் இருந்தாலும் இயங்கும்']),
    (Icons.system_update_rounded, ['New things often', 'නිතරම අලුත් දේවල්', 'அடிக்கடி புதியவை'], ['Updates come right in the app', 'යාවත්කාලීන යෙදුමටම එනවා', 'புதுப்பிப்புகள் ஆப்பிலேயே வரும்']),
    (Icons.support_agent_rounded, ['Help when you need it', 'ඕන වෙලාවට උදව්', 'தேவைப்படும்போது உதவி'], ['Write to us in the live chat', 'සජීවී චැට් එකෙන් අපිට ලියන්න', 'நேரடி அரட்டையில் எங்களுக்கு எழுதுங்கள்']),
  ];

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('aboutTitle'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 32), children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF1FA67A), Color(0xFF0E6B52)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: Colors.white.withAlpha(50), shape: BoxShape.circle),
                  child: const AppLogo(size: 72),
                ),
                const SizedBox(height: 10),
                const Text(Config.appName, textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text('${tr('version')} ${Config.appVersion}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
              ]),
            ),
            const SizedBox(height: 14),
            VCard(child: Text(_in(_what), style: const TextStyle(fontSize: 15, height: 1.5))),
            const SizedBox(height: 14),
            _list(_points),
            const SizedBox(height: 16),
            GreenButton(tx('Contact us'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ContactScreen()))),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TermsScreen())),
                child: Text(termsLinkText(), textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(height: 8),
            Text(tr('madeBy', {'team': Config.madeBy}), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: VC.sub)),
          ]),
        ),
      );

  Widget _list(List<(IconData, _Text, _Text)> items) => VCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(children: [
          for (final (i, title, sub) in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(children: [
                IconBubble(i, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_in(title), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 1),
                    Text(_in(sub), style: TextStyle(fontSize: 13, height: 1.35, color: VC.sub)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}
