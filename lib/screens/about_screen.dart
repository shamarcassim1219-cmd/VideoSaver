import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'terms_screen.dart';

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
            Text('${tr('version')} ${Config.appVersion}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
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
            const SizedBox(height: 12),
            VCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_storyTitle(), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(_story(), style: const TextStyle(fontSize: 14.5, height: 1.45)),
              ]),
            ),
            const SizedBox(height: 12),
            VCard(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(termsLinkText()),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TermsScreen())),
              ),
            ),
            const SizedBox(height: 28),
            Text(tr('madeBy', {'team': Config.madeBy}), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: VC.sub)),
          ]),
        ),
      );

  String _storyTitle() => switch (Lang.I.code) { 'si' => 'අපේ ගමන', 'singlish' => tx('Ape gamana'), _ => 'Our journey' };

  String _story() => switch (Lang.I.code) {
        'si' =>
          'අපි මේ project එක පටන් ගත්තේ 2024.01.01 දින. මේක දිගු ගමනක්, අපි දිගටම වැඩි දියුණු කරනවා.\n\n'
              'ඔබේ පෞද්ගලිකත්වය අපිට වැදගත්. ඔබේ දත්ත අපි වෙන කාටවත් දෙන්නේ නැහැ. සහාය කතාබහ විතරක් පිළිතුරු දෙන්න AI සේවාවක් (Google Gemini) කියවනවා.\n\n'
              'ඔබේ WhatsApp number එක ban නොවෙන්න අපි ප්‍රවේශම් වෙනවා, ඒ අවදානම හැකි තරම් අඩු කරන දේවල් අපි කරනවා. ඒත් අවදානමක් කිසිසේත් නැහැ කියලා කිසිවෙකුටත් ඇප වෙන්න බැහැ.',
        'singlish' =>
          'Api me project eka patan gaththe 2024.01.01 dina. Meka digu gamanak, api digatama wadi diyunu karanawa.\n\n'
              'Oyage privacy apita wadagath. Oyage data api wena kawuruta denne na. Help chat eka witharak uththara denna AI sewawak (Google Gemini) kiyawanawa.\n\n'
              'Oyage WhatsApp number eka ban nowenna api prawesam wenawa, me awadanama hakitharam adu karana dewal api karanawa. Eth awadanamak kisisema naha kiyala kawuruta ape wenna ba.',
        _ =>
          'We started this project on 1 January 2024. It has been a long journey and we keep improving it.\n\n'
              'Your privacy matters to us. We do not give your data to anyone. Only the Help chat is read by an AI service (Google Gemini) to answer you.\n\n'
              'We take care so that your WhatsApp number does not get banned, and we do what we can to keep that risk as low as possible. Still, nobody can promise that the risk is zero.',
      };

  Widget _f(IconData i, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          IconBubble(i, size: 36),
          const SizedBox(width: 12),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 14.5))),
        ]),
      );
}
