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
                Text(_in(_moreTitle), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(_in(_moreSub), style: TextStyle(fontSize: 13.5, height: 1.35, color: VC.sub)),
                const SizedBox(height: 8),
                for (final (i, title, sub) in _more) _m(i, _in(title), _in(sub)),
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

  String _storyTitle() => switch (Lang.I.code) { 'si' => 'අපේ ගමන', 'singlish' => tx('Ape gamana'), 'ta' => 'எங்கள் பயணம்', _ => 'Our journey' };

  // what people get on top of WhatsApp: [English, Sinhala, Singlish, Tamil]
  static String _in(List<String> t) => switch (Lang.I.code) { 'si' => t[1], 'singlish' => t[2], 'ta' => t[3], _ => t[0] };
  static const _moreTitle = ['More than WhatsApp', 'WhatsApp එකටත් වඩා දේවල්', 'WhatsApp ekatath wada dewal', 'WhatsApp-ஐ விட அதிகம்'];
  static const _moreSub = ['Extra things you can do with Zanebot', 'Zanebot එකෙන් කරන්න පුළුවන් අමතර දේවල්', 'Zanebot eken karanna puluwan amathara dewal', 'Zanebot மூலம் செய்யக்கூடிய கூடுதல் வசதிகள்'];
  static const _more = <(IconData, List<String>, List<String>)>[
    (
      Icons.restore_from_trash_rounded,
      ['See deleted messages', 'මකපු පණිවිඩ බලන්න', 'Makapu messages balanna', 'நீக்கப்பட்ட செய்திகளைப் பாருங்கள்'],
      ['Messages that came while your bot was connected', 'බොට් සම්බන්ධ වෙලා තියෙද්දි ආපු පණිවිඩ', 'Bot connect wela thiyeddi apu messages', 'பாட் இணைந்திருந்தபோது வந்த செய்திகள்'],
    ),
    (
      Icons.schedule_send_rounded,
      ['Send at a chosen time', 'නියමිත වෙලාවට යවන්න', 'Kiyana welawata yawanna', 'குறித்த நேரத்தில் அனுப்புங்கள்'],
      ['Write it now, it goes out by itself later', 'දැන් ලියලා තියන්න, වෙලාවට ඉබේම යනවා', 'Dan liyala thiyanna, welawata ibema yanawa', 'இப்போது எழுதுங்கள், நேரம் வந்ததும் தானாகச் செல்லும்'],
    ),
    (
      Icons.quickreply_rounded,
      ['Automatic replies', 'ඉබේම පිළිතුරු', 'Ibema reply', 'தானியங்கி பதில்கள்'],
      ['Answers for you while you are busy', 'ඔයා කාර්යබහුල වෙලාවට පිළිතුරු යවනවා', 'Oya busy welawata reply yawanawa', 'நீங்கள் பிஸியாக இருக்கும்போது பதிலளிக்கும்'],
    ),
    (
      Icons.visibility_rounded,
      ['Online times', 'සබැඳිව හිටපු වෙලාවල්', 'Online hitapu welawal', 'ஆன்லைன் நேரங்கள்'],
      ['Only for contacts who do not hide them', 'ඒක හංගලා නැති අයගේ විතරයි', 'Eka hangala nathi ayage witharai', 'அதை மறைக்காதவர்களுக்கு மட்டும்'],
    ),
    (
      Icons.music_note_rounded,
      ['Stickers with sound', 'සද්දෙත් එක්ක ස්ටිකර්', 'Saddeth ekka stickers', 'ஒலியுடன் ஸ்டிக்கர்கள்'],
      ['Make your own from a video or photo', 'ඔයාගේම වීඩියෝවකින් හෝ පින්තූරයකින් හදන්න', 'Oyagema video ekakin ho photo ekakin hadanna', 'உங்கள் வீடியோ அல்லது படத்திலிருந்து உருவாக்குங்கள்'],
    ),
    (
      Icons.movie_creation_rounded,
      ['Chat to video', 'චැට් එක වීඩියෝවක් කරන්න', 'Chat eka video ekak karanna', 'அரட்டையை வீடியோவாக்குங்கள்'],
      ['Messages appear one by one, with sounds', 'පණිවිඩ එකින් එක සද්දෙත් එක්ක එනවා', 'Messages ekin eka saddeth ekka enawa', 'செய்திகள் ஒவ்வொன்றாக ஒலியுடன் தோன்றும்'],
    ),
    (
      Icons.video_call_rounded,
      ['Play a video as a call', 'වීඩියෝවක් ඇමතුමක් විදියට', 'Video ekak call ekak widiyata', 'வீடியோவை அழைப்பாக அனுப்புங்கள்'],
      ['To yourself or people who wrote to you', 'ඔයාටම හෝ ඔයාට පණිවිඩ එවපු අයට', 'Oyatama ho oyata message ewapu ayata', 'உங்களுக்கோ உங்களுக்கு எழுதியவர்களுக்கோ'],
    ),
    (
      Icons.enhanced_encryption_rounded,
      ['Secret messages', 'රහස් පණිවිඩ', 'Rahas messages', 'ரகசிய செய்திகள்'],
      ['Locked with a password, or hidden in a photo', 'මුරපදයකින් අගුලු දාලා, නැත්නම් පින්තූරයක හංගලා', 'Password ekakin lock karala, nathnam photo ekaka hangala', 'கடவுச்சொல்லால் பூட்டி அல்லது படத்தில் மறைத்து'],
    ),
    (
      Icons.travel_explore_rounded,
      ['Number checker', 'අංක පරීක්ෂාව', 'Number check', 'எண் சரிபார்ப்பு'],
      ['Country, line type and scam reports', 'රට, මාර්ගයේ වර්ගය සහ වංචා වාර්තා', 'Rata, line eke wargaya saha scam reports', 'நாடு, இணைப்பு வகை மற்றும் மோசடி புகார்கள்'],
    ),
    (
      Icons.insights_rounded,
      ['Chat reports', 'චැට් වාර්තා', 'Chat reports', 'அரட்டை அறிக்கைகள்'],
      ['Your day or your week at a glance', 'ඔයාගේ දවස හෝ සතිය එක බැල්මට', 'Oyage dawasa ho sathiya eka balmata', 'உங்கள் நாள் அல்லது வாரம் ஒரே பார்வையில்'],
    ),
  ];

  Widget _m(IconData i, String title, String sub) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          IconBubble(i, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 1),
              Text(sub, style: TextStyle(fontSize: 13, height: 1.35, color: VC.sub)),
            ]),
          ),
        ]),
      );

  String _story() => switch (Lang.I.code) {
        'si' =>
          'අපි මේ project එක පටන් ගත්තේ 2024.01.01 දින. මේක දිගු ගමනක්, අපි දිගටම වැඩි දියුණු කරනවා.\n\n'
              'ඔබේ පෞද්ගලිකත්වය අපිට වැදගත්. ඔබේ දත්ත අපි වෙන කාටවත් දෙන්නේ නැහැ. සහාය කතාබහ විතරක් පිළිතුරු දෙන්න AI සේවාවක් (Cloudflare AI) කියවනවා.\n\n'
              'ඔබේ WhatsApp number එක ban නොවෙන්න අපි ප්‍රවේශම් වෙනවා, ඒ අවදානම හැකි තරම් අඩු කරන දේවල් අපි කරනවා. ඒත් අවදානමක් කිසිසේත් නැහැ කියලා කිසිවෙකුටත් ඇප වෙන්න බැහැ.',
        'singlish' =>
          'Api me project eka patan gaththe 2024.01.01 dina. Meka digu gamanak, api digatama wadi diyunu karanawa.\n\n'
              'Oyage privacy apita wadagath. Oyage data api wena kawuruta denne na. Help chat eka witharak uththara denna AI sewawak (Cloudflare AI) kiyawanawa.\n\n'
              'Oyage WhatsApp number eka ban nowenna api prawesam wenawa, me awadanama hakitharam adu karana dewal api karanawa. Eth awadanamak kisisema naha kiyala kawuruta ape wenna ba.',
        'ta' =>
          'இந்தத் திட்டத்தை 2024 ஜனவரி 1 அன்று தொடங்கினோம். இது நீண்ட பயணம், தொடர்ந்து மேம்படுத்தி வருகிறோம்.\n\n'
              'உங்கள் தனியுரிமை எங்களுக்கு முக்கியம். உங்கள் தரவை யாருக்கும் கொடுப்பதில்லை. உதவி அரட்டையை மட்டும் பதிலளிக்க ஒரு AI சேவை (Cloudflare AI) படிக்கிறது.\n\n'
              'உங்கள் WhatsApp எண் தடை செய்யப்படாமல் இருக்க கவனமாக இருக்கிறோம், அந்த அபாயத்தை முடிந்தவரை குறைக்கிறோம். ஆனாலும் அபாயமே இல்லை என்று யாராலும் உறுதியளிக்க முடியாது.',
        _ =>
          'We started this project on 1 January 2024. It has been a long journey and we keep improving it.\n\n'
              'Your privacy matters to us. We do not give your data to anyone. Only the Help chat is read by an AI service (Cloudflare AI) to answer you.\n\n'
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
