import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'terms_screen.dart';

typedef _Text = List<String>; // [English, Sinhala, Tamil]
String _in(_Text t) => switch (Lang.I.code) { 'si' => t[1], 'ta' => t[2], _ => t[0] };

/// Settings > About us: who we are, what the two bots do, and what happens with people's data.
/// Everything here must stay true: change it together with what the server and Shamar really do.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const _who = [
    'We are a team from Sri Lanka. We started Zanebot on 1 January 2024 to make WhatsApp and Telegram easier for everybody. '
        'You do not need a computer or any code: link your number, and your own bot works for you day and night.',
    'අපි ශ්‍රී ලංකාවේ කණ්ඩායමක්. WhatsApp සහ Telegram වැඩ හැමෝටම ලේසි කරන්න 2024 ජනවාරි 1 වෙනිදා Zanebot පටන් ගත්තා. '
        'පරිගණකයක්වත් කේත දැනුමක්වත් ඕන නැහැ. ඔයාගේ අංකය සම්බන්ධ කරන්න, ඔයාගේම බොට් එක දවල් රෑ දෙකේම ඔයා වෙනුවෙන් වැඩ කරනවා.',
    'நாங்கள் இலங்கையைச் சேர்ந்த ஒரு குழு. WhatsApp மற்றும் Telegram-ஐ அனைவருக்கும் எளிதாக்க 2024 ஜனவரி 1 அன்று Zanebot-ஐத் தொடங்கினோம். '
        'கணினியோ குறியீட்டு அறிவோ தேவையில்லை. உங்கள் எண்ணை இணைத்தால், உங்கள் சொந்த பாட் இரவும் பகலும் உங்களுக்காக வேலை செய்யும்.',
  ];

  static const _wa = <(IconData, _Text, _Text)>[
    (Icons.quickreply_rounded, ['Replies by itself', 'ඉබේම පිළිතුරු', 'தானியங்கி பதில்கள்'], ['Answers people while you are busy', 'ඔයා වැඩ ඇති වෙලාවට පිළිතුරු යවනවා', 'நீங்கள் வேலையாக இருக்கும்போது பதிலளிக்கும்']),
    (Icons.schedule_send_rounded, ['Sends at a chosen time', 'නියම වෙලාවට යවනවා', 'குறித்த நேரத்தில் அனுப்பும்'], ['Write a message now, it goes out later', 'පණිවිඩය දැන් ලියන්න, වෙලාවට ඉබේම යනවා', 'இப்போது எழுதுங்கள், பிறகு தானாகச் செல்லும்']),
    (Icons.restore_from_trash_rounded, ['Keeps deleted messages', 'මකපු පණිවිඩ තියාගන්නවා', 'நீக்கிய செய்திகளை வைத்திருக்கும்'], ['Those that came while the bot was connected', 'බොට් එක සම්බන්ධ වෙලා තියෙද්දි ආපු ඒවා', 'பாட் இணைந்திருந்தபோது வந்தவை']),
    (Icons.groups_rounded, ['Looks after groups', 'සමූහ බලාගන්නවා', 'குழுக்களைக் கவனிக்கும்'], ['Welcomes people, blocks links, spam and bad words', 'අලුත් අය පිළිගන්නවා, සබැඳි සහ නරක වචන නවත්තනවා', 'வரவேற்கும், இணைப்புகளையும் தவறான சொற்களையும் தடுக்கும்']),
    (Icons.auto_fix_high_rounded, ['Stickers, photos and videos', 'ස්ටිකර්, පින්තූර සහ වීඩියෝ', 'ஸ்டிக்கர், படம், வீடியோ'], ['Make stickers, clear up photos, turn a chat into a video', 'ස්ටිකර් හදන්න, පින්තූර පැහැදිලි කරන්න, චැට් එක වීඩියෝවක් කරන්න', 'ஸ்டிக்கர் உருவாக்கு, படத்தைத் தெளிவாக்கு, அரட்டையை வீடியோவாக்கு']),
  ];
  static const _tg = <(IconData, _Text, _Text)>[
    (Icons.smart_toy_rounded, ['Your own Telegram bot', 'ඔයාගේම Telegram බොට් එකක්', 'உங்கள் சொந்த Telegram பாட்'], ['With the name and photo you give it', 'ඔයා දෙන නමෙන් සහ පින්තූරයෙන්', 'நீங்கள் தரும் பெயர் மற்றும் படத்துடன்']),
    (Icons.admin_panel_settings_rounded, ['Group tools', 'සමූහ මෙවලම්', 'குழு கருவிகள்'], ['Works as an admin in your groups', 'ඔයාගේ සමූහ වල ඇඩ්මින් කෙනෙක් විදිහට වැඩ කරනවා', 'உங்கள் குழுக்களில் நிர்வாகியாக வேலை செய்யும்']),
    (Icons.forum_rounded, ['Chats in the app', 'චැට් යෙදුම ඇතුළෙම', 'அரட்டைகள் ஆப்பிலேயே'], ['Read and answer without opening Telegram', 'Telegram අරින්නේ නැතුව කියවන්න, පිළිතුරු දෙන්න', 'Telegram திறக்காமல் படித்துப் பதிலளிக்கவும்']),
  ];
  static const _data = <(IconData, _Text, _Text)>[
    (Icons.money_off_rounded, ['We do not sell it', 'විකුණන්නේ නැහැ', 'விற்பதில்லை'], ['Your data is not sold to anyone', 'ඔයාගේ දත්ත කාටවත් විකුණන්නේ නැහැ', 'உங்கள் தரவை யாருக்கும் விற்பதில்லை']),
    (Icons.lock_rounded, ['Messages are encrypted', 'පණිවිඩ සංකේතනය කරලා', 'செய்திகள் குறியாக்கப்படும்'], ['That is how the bot keeps them on our server', 'අපේ සේවාදායකයේ බොට් එක පණිවිඩ තියාගන්නේ එහෙමයි', 'எங்கள் சர்வரில் பாட் அவற்றை அப்படியே வைத்திருக்கும்']),
    (Icons.support_agent_rounded, ['Our team can open the chats', 'අපේ කණ්ඩායමට චැට් බලන්න පුළුවන්', 'எங்கள் குழுவால் அரட்டைகளைத் திறக்க முடியும்'], ['When a number is linked, the team is also able to open the chats of that bot', 'අංකයක් සම්බන්ධ කළාම, ඒ බොට් එකේ චැට් විවෘත කරන්න කණ්ඩායමටත් පුළුවන්', 'எண் இணைக்கப்பட்டால், அந்த பாட்டின் அரட்டைகளை குழுவாலும் திறக்க முடியும்']),
    (Icons.delete_outline_rounded, ['You decide', 'තීරණය ඔයාගේ', 'முடிவு உங்களுடையது'], ['Unlink the bot or delete your account at any time', 'ඕන වෙලාවක බොට් එක විසන්ධි කරන්න, ගිණුම මකන්න', 'எப்போது வேண்டுமானாலும் பாட்டை நீக்கலாம், கணக்கை அழிக்கலாம்']),
  ];
  static const _honest = [
    'We take care to keep the risk of a WhatsApp ban as low as we can. Still, nobody can promise that the risk is zero.',
    'WhatsApp අංකය තහනම් වෙන අවදානම අඩු කරන්න අපි ප්‍රවේශම් වෙනවා. ඒත් අවදානම බිංදුවයි කියලා කාටවත් පොරොන්දු වෙන්න බැහැ.',
    'WhatsApp தடையின் அபாயத்தை முடிந்தவரை குறைக்க கவனமாக இருக்கிறோம். ஆனாலும் அபாயமே இல்லை என்று யாராலும் உறுதியளிக்க முடியாது.',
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
                Text(_in(const ['Your own WhatsApp and Telegram bot', 'ඔයාගේම WhatsApp සහ Telegram බොට් එක', 'உங்கள் சொந்த WhatsApp, Telegram பாட்']),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
              ]),
            ),
            const SizedBox(height: 12),
            VCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _num('2024', const ['Started', 'පටන් ගත්තා', 'தொடக்கம்']),
                _num('24/7', const ['Bots at work', 'බොට් වැඩ', 'பாட் இயங்கும்']),
                _num('${Lang.codes.length}', const ['Languages', 'භාෂා', 'மொழிகள்']),
              ]),
            ),
            _label(const ['Who we are', 'අපි කවුද', 'நாங்கள் யார்']),
            VCard(child: Text(_in(_who), style: const TextStyle(fontSize: 14.5, height: 1.5))),
            _label(const ['WhatsApp bot', 'WhatsApp බොට් එක', 'WhatsApp பாட்']),
            _list(_wa),
            _label(const ['Telegram bot', 'Telegram බොට් එක', 'Telegram பாட்']),
            _list(_tg),
            _label(const ['Your data', 'ඔයාගේ දත්ත', 'உங்கள் தரவு']),
            _list(_data),
            _label(const ['To be honest', 'අපි අවංකව කියනවා', 'உண்மையைச் சொன்னால்']),
            VCard(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline_rounded, color: Color(0xFFE08A00), size: 22),
                const SizedBox(width: 12),
                Expanded(child: Text(_in(_honest), style: const TextStyle(fontSize: 14, height: 1.45))),
              ]),
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TermsScreen())),
                child: Text(termsLinkText(), textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(height: 8),
            Text('${tr('version')} ${Config.appVersion}', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: VC.sub)),
            const SizedBox(height: 4),
            Text(tr('madeBy', {'team': Config.madeBy}), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: VC.sub)),
          ]),
        ),
      );

  Widget _label(_Text t) => Padding(padding: const EdgeInsets.only(top: 20), child: SectionLabel(_in(t)));

  Widget _num(String n, _Text t) => Expanded(
        child: Column(children: [
          Text(n, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: VC.green)),
          const SizedBox(height: 2),
          Text(_in(t), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: VC.sub)),
        ]),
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
