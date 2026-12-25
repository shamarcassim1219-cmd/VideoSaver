import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/theme.dart';
import 'refund_screen.dart';

/// The words next to the "I agree" box that open the Terms & Conditions page.
String termsLinkText() => switch (Lang.I.code) {
      'si' => 'නීති සහ කොන්දේසි කියවන්න',
      'singlish' => 'Niti saha kondesi (Terms & Conditions) kiyawanna',
      _ => 'Read the Terms & Conditions',
    };

/// The page's own title, in the app language (the Settings row).
String termsTitle() => _terms().$1;

/// (title, intro, [(heading, text)]) in the app language. Tamil falls back to English.
(String, String, List<(String, String)>) _terms() {
  switch (Lang.I.code) {
    case 'si':
      return (
        'නීති සහ කොන්දේසි',
        'Zanora bot එක භාවිත කිරීමට පෙර මේවා කියවන්න. Bot එක link කිරීමෙන් ඔබ මේවාට එකඟ වෙනවා.',
        [
          ('ඔබේම number එක', 'Bot එක භාවිත කළ යුත්තේ ඔබේම WhatsApp number එකෙන් සහ ඔබටම අයිති දේවල් සඳහා පමණයි.'),
          ('දැඩි ලෙස තහනම් දේ', 'වෙන කෙනෙකුගේ පෞද්ගලික chat, status, photo හෝ දත්ත ඔවුන්ගේ අවසරයක් නැතිව බැලීම; hack කිරීම, ඔත්තු බැලීම (spying), පසුපස හැඹිලීම; spam හෝ මහා පරිමාණ පණිවිඩ යැවීම; හිරිහැර කිරීම; වංචා; නීතිවිරෝධී ඕනෑම දෙයක් — මේ සියල්ල දැඩි ලෙස තහනම්.'),
          ('WhatsApp ban වීමේ අවදානම', 'Bot වැනි linked-device ක්‍රම නිසා WhatsApp විසින් number එකක් සීමා කිරීමට හෝ ban කිරීමට පුළුවන්. තහනම් දේවල් කළොත් ඒ අවදානම ගොඩක් වැඩියි. ban වීමේ අවදානම අඩු කරගන්න අපි ප්‍රවේශම් වෙනවා, ඒත් ban නොවන බවට ඇපයක් දෙන්න බැහැ.'),
          ('ඔබේ වගකීම', 'ඔබේ number එකෙන් යවන සියලු පණිවිඩ සහ ඔබ කරන ක්‍රියා ඔබේම වගකීමක්. WhatsApp එක ඔබේ number එක block කළොත් ඒක ඔබේම වගකීමක්.'),
          ('පෞද්ගලිකත්වය', 'ඔබේ messages encrypt කරලා තියෙන්නේ. Zanora Music එකේ අපේ team එකට පේන්නේ report කරපු messages විතරයි. අපි ඔබේ දත්ත වෙන කාටවත් විකුණන්නේ නැහැ. සහාය කතාබහට පිළිතුරු දෙන්නේ AI සහායකයෙක්. ඒකට එතන ලියන සහ එවන දේවල් පිටත තාක්ෂණික සේවාවකින් සකසනවා. දත්ත භාවිත වෙන්නේ ඔබ භාවිත කරන features වැඩ කරවන්න පමණයි. ඕනෑම වෙලාවක number එක unlink කරන්න පුළුවන්.'),
          ('සේවාව නැවැත්වීම', 'මේ කොන්දේසි කඩ කරන, හෝ අනිකුත් අයට හානි කරන භාවිතයක් දැක්කොත් අපිට ඒ ගිණුම/number එක සීමා කරන්න හෝ block කරන්න පුළුවන්.'),
          ('වෙනස්කම්', 'මේ කොන්දේසි කාලයත් සමඟ වෙනස් වෙන්න පුළුවන්. Bot එක දිගටම භාවිත කිරීමෙන් අලුත් කොන්දේසි වලට එකඟ වෙනවා.'),
        ]
      );
    case 'singlish':
      return (
        'Niti saha kondesi',
        'Zanora bot eka use karanna kalin me tika kiyawanna. Bot eka link kirimen oya me walata ekangai.',
        [
          ('Oyage ma number eka', 'Bot eka use karanna ona oyage ma WhatsApp number ekakin, oyata ma ayithi dewal walata witharai.'),
          ('Dadi lesa thahanam de', 'Wena kenekge private chat, status, photo ho data eyage awasaraya nathuwa balanna; hack karanna, spy karanna, pasupasa yanna; spam ho mass messages yawanna; hirihera karanna; wanchawa; nithi wirodhi ona de — meka okkoma dadi lesa thahanam.'),
          ('WhatsApp ban wena awadanama', 'Bot wage linked-device kramawalin WhatsApp eken number ekak restrict karanna ho ban karanna puluwan. Thahanam dewal karoth me awadanama godak wadi. Ban wena awadanama adu karaganna api prawesam wenawa, eth ban nowena bawata apata ape dennath ba.'),
          ('Oyage wagakeema', 'Oyage number ekin yawana okkoma messages walata saha oya karana dewal walata oya ma wagakiya yuthuyi. WhatsApp eken number eka block karoth eka oyage ma wagakeema.'),
          ('Privacy', 'Oyage messages encrypt karala thiyenne. Zanora Music eke ape team ekata penne report karapu messages witharai. Api oyage data wena kisima kenekuta wikunanne na. Help chat ekata uththara denne AI assistant kenek. Ekata ethana liyana saha ewana dewal pita technical sewawakin process karanawa. Data use wenne oya use karana features wada karanna witharai. Oyata ona welawakata number eka unlink karanna puluwan.'),
          ('Sewawa nawaththana', 'Me kondesi kadanna, ho anunta hani karana use ekak dutuwoth api eka account/number eka restrict ho block karanna puluwan.'),
          ('Wenaskam', 'Me kondesi kalayath ekka wenas wenna puluwan. Bot eka ithuru use karana eka aluth kondesi walata ekangai.'),
        ]
      );
    default:
      return (
        'Terms & Conditions',
        'Please read these before using the Zanora bot. By linking the bot you agree to them.',
        [
          ('Your own number', 'Use the bot only with your own WhatsApp number and for things that belong to you.'),
          ('Strictly prohibited', "Looking into another person's private chats, statuses, photos or data without their permission; hacking, spying or stalking; spam or mass messaging; harassment; scams; and anything illegal. All of this is strictly prohibited."),
          ('Risk of a WhatsApp ban', 'Linked-device tools such as bots can lead WhatsApp to restrict or ban a number. Doing anything prohibited makes this risk much higher. We take care to keep the risk of a ban as low as we can, but we cannot promise that a number will never be banned.'),
          ('Your responsibility', 'You are responsible for the messages sent from your number and for what you do with the bot. If WhatsApp blocks your number, that is your own responsibility.'),
          ('Privacy', 'Your messages are encrypted. In Zanora Music our team sees only messages that were reported. We do not sell your data to anyone. The Help chat is answered by an AI assistant. For that, what you write or send there is processed by an outside technical service. Data is used only to run the features you use. You can unlink your number at any time.'),
          ('Stopping the service', 'If we see use that breaks these terms or harms other people, we may restrict or block that account or number.'),
          ('Changes', 'These terms may change over time. Continuing to use the bot means you accept the new terms.'),
        ]
      );
  }
}

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) {
          final (title, intro, items) = _terms();
          return Scaffold(
            appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
            body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
              Text(intro, style: TextStyle(color: VC.sub, height: 1.4)),
              const SizedBox(height: 14),
              for (var i = 0; i < items.length; i++) ...[
                VCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i + 1}. ${items[i].$1}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(items[i].$2, style: const TextStyle(fontSize: 14.5, height: 1.45)),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
              VCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                  title: Text(tr('refundPolicy'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: VC.text)),
                  trailing: Icon(Icons.chevron_right_rounded, color: VC.chevron),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RefundScreen())),
                ),
              ),
            ]),
          );
        },
      );
}
