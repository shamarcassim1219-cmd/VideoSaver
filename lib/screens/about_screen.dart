import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/theme.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('aboutTitle'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
            const SizedBox(height: 8),
            const Center(child: AppLogo(size: 88)),
            const SizedBox(height: 14),
            const Text(Config.appName, textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            Text('${tr('version')} ${Config.appVersion}', textAlign: TextAlign.center, style: const TextStyle(color: VC.sub)),
            const SizedBox(height: 20),
            VCard(child: Text(tr('aboutDesc'), style: const TextStyle(fontSize: 15, height: 1.45))),
            const SizedBox(height: 12),
            VCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                _f(Icons.download_rounded, tr('aboutF1')),
                _f(Icons.smart_toy_rounded, tr('aboutF2')),
                _f(Icons.translate_rounded, tr('aboutF3')),
              ]),
            ),
            const SizedBox(height: 28),
            Text(tr('madeBy', {'team': Config.madeBy}), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr('rights'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: VC.sub)),
          ]),
        ),
      );

  Widget _f(IconData i, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          IconBubble(i, size: 36),
          const SizedBox(width: 12),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 14.5))),
        ]),
      );
}
