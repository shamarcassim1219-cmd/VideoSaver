import 'package:flutter/material.dart';

import '../core/flow.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Settings > Refund policy (English, Sinhala, Tamil).
class RefundScreen extends StatelessWidget {
  const RefundScreen({super.key});

  static const _en = [
    'Zanebot works through a third-party service (WhatsApp / Telegram). We do not control that service.',
    'If your number is banned, restricted or logged out by WhatsApp or Telegram at any time, we cannot refund your payment.',
    'Once a plan or key is activated, it cannot be refunded.',
    'We are not responsible for a wrong number, a wrong plan, a wrong payment reference or a wrong bank slip sent by you.',
    'Do not use the bot for spam, bulk messages, scams or anything that breaks the WhatsApp / Telegram rules. A plan ended for such use is not refunded.',
    'Time lost because WhatsApp / Telegram is down, slow or changes its rules cannot be refunded or exchanged. We may add extra time at our own choice.',
    'Free trials, daily rewards and invite rewards have no cash value and cannot be refunded or exchanged.',
    'If the bot did not work because of a fault on our side, contact Help Chat within 24 hours. The Local Team will fix it or extend your time.',
    'A refund (when approved) is paid only by the same method you paid with, after checking by the Local Team.',
    'By buying a plan you accept this policy. We may update it at any time.',
  ];
  static const _si = [
    'Zanebot ක්‍රියා කරන්නේ තුන්වන පාර්ශවීය සේවාවක් (WhatsApp / Telegram) හරහායි. ඒ සේවාව අපේ පාලනයට යටත් නැහැ.',
    'ඕනෑම වෙලාවක ඔයාගේ number එක WhatsApp හෝ Telegram මගින් ban කළොත්, සීමා කළොත් හෝ logout කළොත්, ගෙවපු මුදල refund කරන්න බැහැ.',
    'Plan එකක් හෝ key එකක් activate වුණාම ඒක refund කරන්න බැහැ.',
    'වැරදි number එකක්, වැරදි plan එකක්, වැරදි payment reference එකක් හෝ වැරදි bank slip එකක් ඔයා යැව්වොත් ඒකට අපි වගකියන්නේ නැහැ.',
    'Spam, bulk messages, scam හෝ WhatsApp / Telegram නීති කඩන දෙයකට bot භාවිතා කරන්න එපා. ඒ නිසා ඉවර වුණ plan එකට refund නැහැ.',
    'WhatsApp / Telegram අක්‍රීය වීම, මන්දගාමී වීම හෝ නීති වෙනස් වීම නිසා නැති වුණ කාලය refund කරන්නවත් මාරු කරන්නවත් බැහැ. අපේ කැමැත්තෙන් අමතර කාලයක් දෙන්න පුළුවන්.',
    'Free trial, දෛනික reward සහ invite reward වලට මුදල් වටිනාකමක් නැහැ. ඒවා refund කරන්නවත් මාරු කරන්නවත් බැහැ.',
    'අපේ පැත්තේ දෝෂයක් නිසා bot වැඩ නොකළොත් පැය 24ක් ඇතුළත Help Chat එකෙන් අපිට කියන්න. Local Team එක එය හදනවා, නැත්නම් කාලය දිගු කරනවා.',
    'Refund එකක් (අනුමත වුණොත්) ගෙවපු ක්‍රමයෙන්ම, Local Team එක පරීක්ෂා කළාට පසු විතරයි ගෙවන්නේ.',
    'Plan එකක් ගත්තාම මේ policy එක පිළිගන්නවා. අපිට ඕනෑම වෙලාවක මෙය යාවත්කාලීන කරන්න පුළුවන්.',
  ];
  static const _ta = [
    'Zanebot மூன்றாம் தரப்பு சேவை (WhatsApp / Telegram) மூலம் இயங்குகிறது. அந்த சேவையை நாங்கள் கட்டுப்படுத்த முடியாது.',
    'எந்த நேரத்திலும் உங்கள் எண்ணை WhatsApp அல்லது Telegram தடை செய்தாலோ, கட்டுப்படுத்தினாலோ அல்லது வெளியேற்றினாலோ, செலுத்திய பணத்தைத் திருப்பித் தர முடியாது.',
    'Plan அல்லது key செயல்படுத்தப்பட்டவுடன் அதைத் திருப்பிப் பெற முடியாது.',
    'நீங்கள் தவறான எண், தவறான plan, தவறான payment reference அல்லது தவறான bank slip அனுப்பினால் அதற்கு நாங்கள் பொறுப்பல்ல.',
    'Spam, bulk messages, மோசடி அல்லது WhatsApp / Telegram விதிகளை மீறும் செயலுக்கு bot-ஐப் பயன்படுத்த வேண்டாம். அதனால் முடிந்த plan-க்கு refund இல்லை.',
    'WhatsApp / Telegram செயலிழப்பு, மெதுவாக இருப்பது அல்லது விதி மாற்றத்தால் இழந்த நேரத்தைத் திருப்பிப் பெறவோ மாற்றவோ முடியாது. எங்கள் விருப்பப்படி கூடுதல் நேரம் தரலாம்.',
    'Free trial, தினசரி reward, invite reward ஆகியவற்றுக்குப் பண மதிப்பு இல்லை. அவற்றைத் திருப்பிப் பெறவோ மாற்றவோ முடியாது.',
    'எங்கள் பக்கத் தவறால் bot வேலை செய்யவில்லை என்றால் 24 மணி நேரத்துக்குள் Help Chat-இல் தெரிவிக்கவும். Local Team சரி செய்யும் அல்லது நேரத்தை நீட்டிக்கும்.',
    'Refund (அனுமதிக்கப்பட்டால்) நீங்கள் செலுத்திய அதே முறையில், Local Team சரிபார்த்த பிறகே வழங்கப்படும்.',
    'Plan வாங்குவதன் மூலம் இந்த policy-ஐ ஏற்கிறீர்கள். இதை எந்த நேரத்திலும் புதுப்பிக்கலாம்.',
  ];

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) {
          final items = switch (Lang.I.code) { 'si' => _si, 'ta' => _ta, _ => _en };
          return Scaffold(
            appBar: AppBar(title: Text(tr('refundPolicy'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
              FlowHero.of(const Color(0xFFE5484D), icon: Icons.policy_rounded, title: tr('refundPolicy'), sub: tx('Please read this before you pay.')),
              const SizedBox(height: 14),
              VCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var i = 0; i < items.length; i++)
                    Padding(
                      padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: VC.green.withAlpha(30), shape: BoxShape.circle),
                          child: Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VC.green)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(items[i], style: const TextStyle(fontSize: 14.5, height: 1.45))),
                      ]),
                    ),
                ]),
              ),
            ]),
          );
        },
      );
}
