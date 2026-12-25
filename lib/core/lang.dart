import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'strings2.dart';
import 'strings3.dart';
import 'strings4.dart';
import 'strings5.dart';
import 'strings_ta.dart';
import 'ios_gate.dart';
import 'native.dart';

/// One language for the whole app AND the WhatsApp bot. The app offers English, Sinhala and Tamil only
/// (the server still understands the older Singlish / Tanglish codes, an old saved choice is moved to Sinhala / Tamil).
class Lang extends ChangeNotifier {
  Lang._();
  static final Lang I = Lang._();

  static const codes = ['en', 'si', 'ta'];
  static const labels = {
    'en': 'English',
    'si': 'සිංහල',
    'singlish': 'Singlish',
    'ta': 'தமிழ்',
    'tanglish': 'Tanglish',
  };
  static const hints = {
    'en': 'English',
    'si': 'Sinhala',
    'singlish': 'Sinhala in English letters',
    'ta': 'Tamil',
    'tanglish': 'Tamil in English letters',
  };

  late SharedPreferences _p;
  String code = 'en';

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    var saved = _p.getString('lang');
    if (saved == 'singlish' || saved == 'tanglish') {
      saved = saved == 'singlish' ? 'si' : 'ta';
      await _p.setString('lang', saved);
      await _p.setBool('botLangPending', true); // tell the bot too
    }
    if (saved != null && codes.contains(saved)) {
      code = saved;
    } else {
      final sys = PlatformDispatcher.instance.locale.languageCode;
      code = sys == 'si' ? 'si' : (sys == 'ta' ? 'ta' : 'en');
    }
  }

  /// Changes the app's language only. The WhatsApp bot has its own language (Bots > Automatic).
  Future<void> set(String c) async {
    if (!codes.contains(c)) return;
    code = c;
    await _p.setString('lang', c);
    notifyListeners();
    // Screens built as `const` (or kept alive in a tab / the route stack) do not rebuild by themselves, so some texts kept the old
    // language until the app was reopened. Mark every element dirty once, after this frame: state is kept, only the texts refresh.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void dirty(Element e) {
        e.markNeedsBuild();
        e.visitChildren(dirty);
      }
      WidgetsBinding.instance.rootElement?.visitChildren(dirty);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<bool> syncBot() async {
    final creds = await _botCreds();
    if (creds == null) {
      // No bot linked: nothing to tell. The bot gets this language when it is linked.
      await _p.setBool('botLangPending', false);
      return true;
    }
    try {
      final sig = await Native.sigHash();
      await IosGate.ensure();
      final r = await http
          .post(Uri.parse('${Config.botServer}/api/language'),
              headers: {
                'Content-Type': 'application/json',
                if (sig.isNotEmpty) 'x-sig': sig,
                if ((_p.getString('accountToken') ?? '').isNotEmpty) 'x-account-token': _p.getString('accountToken')!,
                ...IosGate.headers,
              },
              body: jsonEncode({'number': creds.$1, 'token': creds.$2, 'lang': code}))
          .timeout(const Duration(seconds: 15));
      final ok = r.statusCode == 200 && (jsonDecode(r.body) as Map)['ok'] == true;
      if (ok) await _p.setBool('botLangPending', false);
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// (number, token) of the linked WhatsApp bot: saved by this app, or left by the old app.
  Future<(String, String)?> _botCreds() async {
    var n = _p.getString('botNumber') ?? '', t = _p.getString('botToken') ?? '';
    if (n.isEmpty || t.isEmpty) {
      final old = await Native.oldBot();
      n = old['number'] ?? '';
      t = old['token'] ?? '';
    }
    return (n.isEmpty || t.isEmpty) ? null : (n, t);
  }
}

/// Rebuilds its part of the screen when the language changes.
class LangBuilder extends StatelessWidget {
  final WidgetBuilder builder;
  const LangBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Lang.I, builder: (c, _) => builder(c));
}

/// Text in the chosen language. {name} parts are filled from [args].
String tr(String key, [Map<String, String> args = const {}]) {
  final row = _strings[key] ?? moreStrings[key] ?? pageStrings[key] ?? extraStrings[key];
  var s = row?[Lang.I.code] ?? (Lang.I.code == 'ta' ? tamilStrings[key] : null) ?? row?['en'] ?? key;
  args.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return named(s);
}

// en, si, singlish, ta, tanglish
const Map<String, Map<String, String>> _strings = {
  'enterKey': {
    'en': 'Enter your license key to continue',
    'si': 'ඉදිරියට යන්න ඔයාගේ license key එක දාන්න',
    'singlish': 'Issarahata yanna oyage license key eka danna',
    'ta': 'தொடர உங்கள் license key-ஐ உள்ளிடவும்',
    'tanglish': 'Continue panna unga license key-a podunga',
  },
  'licenseKey': {'en': 'License key', 'si': 'License key', 'singlish': 'License key', 'ta': 'License key', 'tanglish': 'License key'},
  'paste': {'en': 'Paste', 'si': 'Paste', 'singlish': 'Paste', 'ta': 'ஒட்டு', 'tanglish': 'Paste'},
  'activate': {
    'en': 'Activate',
    'si': 'Activate කරන්න',
    'singlish': 'Activate karanna',
    'ta': 'செயல்படுத்து',
    'tanglish': 'Activate pannunga',
  },
  'freeTrial': {'en': 'Free trial', 'si': 'නොමිලේ trial', 'singlish': 'Free trial', 'ta': 'இலவச trial', 'tanglish': 'Free trial'},
  'freeTrialSub': {
    'en': 'Watch ads to get a free key',
    'si': 'Ads බලලා free key එකක් ගන්න',
    'singlish': 'Ads balala free key ekak ganna',
    'ta': 'விளம்பரங்களைப் பார்த்து இலவச key பெறுங்கள்',
    'tanglish': 'Ads paathu free key vaangunga',
  },
  'freeTrialSoon': {
    'en': 'Free trial with ads comes in the next update.',
    'si': 'Ads එක්ක free trial එක ඊළඟ update එකේ එනවා.',
    'singlish': 'Ads ekka free trial eka ilanga update eke enawa.',
    'ta': 'விளம்பரங்களுடன் இலவச trial அடுத்த update-ல் வரும்.',
    'tanglish': 'Ads oda free trial next update-la varum.',
  },
  'buyKey': {'en': 'Buy a key', 'si': 'Key එකක් ගන්න', 'singlish': 'Key ekak ganna', 'ta': 'Key வாங்கு', 'tanglish': 'Key vaangu'},
  'buyKeySub': {
    'en': 'Message us on WhatsApp',
    'si': 'WhatsApp එකෙන් අපිට message කරන්න',
    'singlish': 'WhatsApp eken apita message karanna',
    'ta': 'WhatsApp-ல் எங்களுக்கு message செய்யுங்கள்',
    'tanglish': 'WhatsApp-la engalukku message pannunga',
  },
  'pasteKeyErr': {
    'en': 'Paste your license key',
    'si': 'ඔයාගේ license key එක paste කරන්න',
    'singlish': 'Oyage license key eka paste karanna',
    'ta': 'உங்கள் license key-ஐ ஒட்டவும்',
    'tanglish': 'Unga license key-a paste pannunga',
  },
  'serverErr': {
    'en': 'Server error. Please try again in a moment.',
    'si': 'Server error එකක්. ටිකකින් ආයෙත් try කරන්න.',
    'singlish': 'Server error ekak. Tikakin aye try karanna.',
    'ta': 'Server பிழை. சிறிது நேரம் கழித்து மீண்டும் முயலவும்.',
    'tanglish': 'Server error. Konja neram kazhichu try pannunga.',
  },
  'noNetErr': {
    'en': 'No internet. Check your connection.',
    'si': 'Internet නෑ. Connection එක check කරන්න.',
    'singlish': 'Internet na. Connection eka check karanna.',
    'ta': 'இணையம் இல்லை. இணைப்பைச் சரிபார்க்கவும்.',
    'tanglish': 'Internet illa. Connection-a check pannunga.',
  },
  'requestCode': {
    'en': 'Request code: {req}\nSend this to us to move the key to this phone.',
    'si': 'Request code: {req}\nKey එක මේ phone එකට ගන්න මේක අපිට එවන්න.',
    'singlish': 'Request code: {req}\nKey eka me phone ekata ganna meka apita evanna.',
    'ta': 'Request code: {req}\nKey-ஐ இந்த phone-க்கு மாற்ற இதை எங்களுக்கு அனுப்புங்கள்.',
    'tanglish': 'Request code: {req}\nKey-a indha phone-ku maatha idha engalukku anuppunga.',
  },
  'keyExpired': {
    'en': 'Your key has expired. Enter a new key to continue.',
    'si': 'ඔයාගේ key එක ඉවරයි. ඉදිරියට යන්න අලුත් key එකක් දාන්න.',
    'singlish': 'Oyage key eka iwarai. Issarahata yanna aluth key ekak danna.',
    'ta': 'உங்கள் key காலாவதியாகிவிட்டது. தொடர புதிய key-ஐ உள்ளிடவும்.',
    'tanglish': 'Unga key expire aayiduchu. Continue panna pudhu key podunga.',
  },
  'noInternet': {'en': 'No internet', 'si': 'Internet නෑ', 'singlish': 'Internet na', 'ta': 'இணையம் இல்லை', 'tanglish': 'Internet illa'},
  'noInternetSub': {
    'en': '{app} needs internet to open. Turn on mobile data or Wi-Fi and try again.',
    'si': '{app} open වෙන්න internet ඕන. Mobile data හරි Wi-Fi හරි on කරලා ආයෙත් try කරන්න.',
    'singlish': '{app} open wenna internet one. Mobile data hari Wi-Fi hari on karala aye try karanna.',
    'ta': '{app} திறக்க இணையம் தேவை. Mobile data அல்லது Wi-Fi-ஐ இயக்கி மீண்டும் முயலவும்.',
    'tanglish': '{app} open aaga internet venum. Mobile data illa Wi-Fi on panni thirumba try pannunga.',
  },
  'tryAgain': {'en': 'Try again', 'si': 'ආයෙත් try කරන්න', 'singlish': 'Aye try karanna', 'ta': 'மீண்டும் முயல்', 'tanglish': 'Thirumba try pannu'},
  'tabHome': {'en': 'Home', 'si': 'මුල් පිටුව', 'singlish': 'Home', 'ta': 'முகப்பு', 'tanglish': 'Home'},
  'tabDownloads': {'en': 'Downloads', 'si': 'Downloads', 'singlish': 'Downloads', 'ta': 'பதிவிறக்கங்கள்', 'tanglish': 'Downloads'},
  'tabBots': {'en': 'Home', 'si': 'Home', 'singlish': 'Home', 'ta': 'Home', 'tanglish': 'Home'},
  'tabSettings': {'en': 'Settings', 'si': 'සැකසුම්', 'singlish': 'Settings', 'ta': 'அமைப்புகள்', 'tanglish': 'Settings'},
  'active': {'en': 'Active', 'si': 'Active', 'singlish': 'Active', 'ta': 'செயலில்', 'tanglish': 'Active'},
  'keyExpiresIn': {
    'en': 'Key expires in',
    'si': 'Key එක ඉවර වෙන්න',
    'singlish': 'Key eka iwara wenna',
    'ta': 'Key முடிய',
    'tanglish': 'Key mudiya',
  },
  'ends': {'en': 'Ends {date}', 'si': '{date} ඉවරයි', 'singlish': '{date} iwarai', 'ta': '{date} முடியும்', 'tanglish': '{date} mudiyum'},
  'days': {'en': 'days', 'si': 'දින', 'singlish': 'dawas', 'ta': 'நாள்', 'tanglish': 'naal'},
  'hours': {'en': 'hours', 'si': 'පැය', 'singlish': 'paya', 'ta': 'மணி', 'tanglish': 'mani'},
  'min': {'en': 'min', 'si': 'විනාඩි', 'singlish': 'min', 'ta': 'நிமி', 'tanglish': 'nimi'},
  'sec': {'en': 'sec', 'si': 'තත්පර', 'singlish': 'sec', 'ta': 'வினாடி', 'tanglish': 'sec'},
  'lifetimeKey': {'en': 'Lifetime key', 'si': 'Lifetime key', 'singlish': 'Lifetime key', 'ta': 'வாழ்நாள் key', 'tanglish': 'Lifetime key'},
  'pasteLink': {
    'en': 'Paste a video link',
    'si': 'Video link එකක් paste කරන්න',
    'singlish': 'Video link ekak paste karanna',
    'ta': 'Video link-ஐ ஒட்டவும்',
    'tanglish': 'Video link paste pannunga',
  },
  'linkHint': {
    'en': 'TikTok, Instagram or Facebook link',
    'si': 'TikTok, Instagram හෝ Facebook link',
    'singlish': 'TikTok, Instagram hari Facebook link',
    'ta': 'TikTok, Instagram அல்லது Facebook link',
    'tanglish': 'TikTok, Instagram illa Facebook link',
  },
  'search': {'en': 'Search', 'si': 'Search', 'singlish': 'Search', 'ta': 'தேடு', 'tanglish': 'Search'},
  'downloaderSoon': {
    'en': 'The downloader comes in the next update.',
    'si': 'Downloader එක ඊළඟ update එකේ එනවා.',
    'singlish': 'Downloader eka ilanga update eke enawa.',
    'ta': 'Downloader அடுத்த update-ல் வரும்.',
    'tanglish': 'Downloader next update-la varum.',
  },
  'downloadsSoon': {
    'en': 'Your downloaded videos will show here.\nComing in the next update.',
    'si': 'ඔයා download කරපු videos මෙතන පෙන්නනවා.\nඊළඟ update එකේ එනවා.',
    'singlish': 'Oya download karapu videos methana pennanawa.\nIlanga update eke enawa.',
    'ta': 'நீங்கள் பதிவிறக்கிய videos இங்கே தெரியும்.\nஅடுத்த update-ல் வரும்.',
    'tanglish': 'Neenga download panna videos inga theriyum.\nNext update-la varum.',
  },
  'botsSoon': {
    'en': 'WhatsApp and Telegram bots.\nComing in a later update.',
    'si': 'WhatsApp සහ Telegram bots.\nඉස්සරහට එන update එකක එනවා.',
    'singlish': 'WhatsApp saha Telegram bots.\nIssarahata ena update ekaka enawa.',
    'ta': 'WhatsApp மற்றும் Telegram bots.\nவரும் update-ல் வரும்.',
    'tanglish': 'WhatsApp matrum Telegram bots.\nVara pora update-la varum.',
  },
  'general': {'en': 'General', 'si': 'පොදු', 'singlish': 'General', 'ta': 'பொது', 'tanglish': 'General'},
  'language': {'en': 'Language', 'si': 'භාෂාව', 'singlish': 'Language', 'ta': 'மொழி', 'tanglish': 'Language'},
  'help': {'en': 'Help', 'si': 'උදව්', 'singlish': 'Help', 'ta': 'உதவி', 'tanglish': 'Help'},
  'support': {'en': 'Support', 'si': 'සහාය', 'singlish': 'Support', 'ta': 'ஆதரவு', 'tanglish': 'Support'},
  'report': {
    'en': 'Report a problem',
    'si': 'ප්‍රශ්නයක් කියන්න',
    'singlish': 'Prashnayak kiyanna',
    'ta': 'சிக்கலைப் புகாரளி',
    'tanglish': 'Problem report pannu',
  },
  'about': {'en': 'About', 'si': 'App එක ගැන', 'singlish': 'About', 'ta': 'பற்றி', 'tanglish': 'About'},
  'aboutText': {
    'en': 'Video downloader and WhatsApp / Telegram bots.',
    'si': 'Video downloader එකයි WhatsApp / Telegram bots.',
    'singlish': 'Video downloader ekai WhatsApp / Telegram bots.',
    'ta': 'Video downloader மற்றும் WhatsApp / Telegram bots.',
    'tanglish': 'Video downloader matrum WhatsApp / Telegram bots.',
  },
  'logout': {'en': 'Log out', 'si': 'Log out', 'singlish': 'Log out', 'ta': 'வெளியேறு', 'tanglish': 'Log out'},
  'logoutQ': {
    'en': 'Log out?',
    'si': 'Log out කරන්නද?',
    'singlish': 'Log out karannada?',
    'ta': 'வெளியேறவா?',
    'tanglish': 'Log out pannava?',
  },
  'logoutBody': {
    'en': 'Your key will be removed from this phone. You can enter it again later.',
    'si': 'ඔයාගේ key එක මේ phone එකෙන් අයින් වෙනවා. පස්සේ ආයෙත් දාන්න පුළුවන්.',
    'singlish': 'Oyage key eka me phone eken ain wenawa. Passe aye danna puluwan.',
    'ta': 'உங்கள் key இந்த phone-லிருந்து நீக்கப்படும். பிறகு மீண்டும் உள்ளிடலாம்.',
    'tanglish': 'Unga key indha phone-la irundhu remove aagum. Apparam thirumba podalaam.',
  },
  'cancel': {'en': 'Cancel', 'si': 'එපා', 'singlish': 'Epa', 'ta': 'ரத்து', 'tanglish': 'Cancel'},
  'renew': {'en': 'Renew', 'si': 'Renew', 'singlish': 'Renew', 'ta': 'புதுப்பி', 'tanglish': 'Renew'},
  'left': {'en': '{time} left', 'si': '{time} ඉතුරුයි', 'singlish': '{time} ithuru', 'ta': '{time} மீதம்', 'tanglish': '{time} meetham'},
  'appError': {
    'en': 'App error. Please try again in a moment.',
    'si': 'App error එකක්. ටිකකින් ආයෙත් try කරන්න.',
    'singlish': 'App error ekak. Tikakin aye try karanna.',
    'ta': 'App பிழை. சிறிது நேரம் கழித்து மீண்டும் முயலவும்.',
    'tanglish': 'App error. Konja neram kazhichu try pannunga.',
  },
  'languageSub': {
    'en': 'Changes the app and your WhatsApp bot.',
    'si': 'App එකයි ඔයාගේ WhatsApp bot එකයි දෙකම මාරු වෙනවා.',
    'singlish': 'App ekai oyage WhatsApp bot ekai dekama maru wenawa.',
    'ta': 'App மற்றும் உங்கள் WhatsApp bot இரண்டும் மாறும்.',
    'tanglish': 'App-um unga WhatsApp bot-um rendum maarum.',
  },
  'appAndBot': {'en': 'App + bot', 'si': 'App + bot', 'singlish': 'App + bot', 'ta': 'App + bot', 'tanglish': 'App + bot'},
  'botLangDone': {
    'en': 'Language changed for the app and the bot.',
    'si': 'App එකේයි bot එකේයි භාෂාව මාරු වුණා.',
    'singlish': 'App ekeyi bot ekeyi language eka maru una.',
    'ta': 'App மற்றும் bot இரண்டின் மொழியும் மாற்றப்பட்டது.',
    'tanglish': 'App-ku bot-ku rendukkum language maariduchu.',
  },
  'botLangFail': {
    'en': 'App language changed. The bot will change when it is online.',
    'si': 'App එකේ භාෂාව මාරු වුණා. Bot එක online වුණාම ඒකත් මාරු වෙනවා.',
    'singlish': 'App eke language eka maru una. Bot eka online unama eketh maru wenawa.',
    'ta': 'App மொழி மாறியது. Bot online ஆனதும் அதுவும் மாறும்.',
    'tanglish': 'App language maariduchu. Bot online aanadhum adhuvum maarum.',
  },
  'stopTitle': {'en': 'App paused', 'si': 'App එක නවත්තලා', 'singlish': 'App eka nawaththala', 'ta': 'App நிறுத்தப்பட்டுள்ளது', 'tanglish': 'App niruthi irukku'},
  'stopBody': {
    'en': 'Zanebot is being updated. Please try again in a little while.',
    'si': 'Zanebot update කරමින් ඉන්නවා. ටිකකින් ආයෙත් try කරන්න.',
    'singlish': 'Zanebot update karamin innawa. Tikakin aye try karanna.',
    'ta': 'Zanebot புதுப்பிக்கப்படுகிறது. சிறிது நேரம் கழித்து மீண்டும் முயலவும்.',
    'tanglish': 'Zanebot update aagudhu. Konja neram kazhichu try pannunga.',
  },
  'bannedTitle': {'en': 'Phone blocked', 'si': 'Phone එක block කරලා', 'singlish': 'Phone eka block karala', 'ta': 'Phone தடுக்கப்பட்டது', 'tanglish': 'Phone block panniyachu'},
  'bannedBody': {
    'en': 'This phone can no longer use Zanebot. Contact support if you think this is a mistake.',
    'si': 'මේ phone එකට තවදුරටත් Zanebot use කරන්න බෑ. මේක වැරැද්දක් නම් support එකට කතා කරන්න.',
    'singlish': 'Me phone ekata thawa Zanebot use karanna ba. Meka waraddak nam support ekata katha karanna.',
    'ta': 'இந்த phone-ல் இனி Zanebot பயன்படுத்த முடியாது. இது தவறு என்றால் support-ஐ தொடர்பு கொள்ளவும்.',
    'tanglish': 'Indha phone-la ini Zanebot use panna mudiyadhu. Thappu-na support-a contact pannunga.',
  },
  'updateTitle': {'en': 'Update needed', 'si': 'Update එකක් ඕන', 'singlish': 'Update ekak one', 'ta': 'Update தேவை', 'tanglish': 'Update venum'},
  'updateBody': {
    'en': 'This version of Zanebot is too old. Install the new version to continue.',
    'si': 'මේ Zanebot version එක පරණයි. ඉදිරියට යන්න අලුත් version එක install කරන්න.',
    'singlish': 'Me Zanebot version eka paranai. Issarahata yanna aluth version eka install karanna.',
    'ta': 'இந்த Zanebot பதிப்பு பழையது. தொடர புதிய பதிப்பை நிறுவவும்.',
    'tanglish': 'Indha Zanebot version pazhasu. Continue panna pudhu version install pannunga.',
  },
  'getUpdate': {'en': 'Get the update', 'si': 'Update එක ගන්න', 'singlish': 'Update eka ganna', 'ta': 'Update பெறு', 'tanglish': 'Update edunga'},
  'toolOff': {
    'en': 'This part is turned off right now. Please try again later.',
    'si': 'මේ කොටස දැනට off කරලා. පස්සේ ආයෙත් try කරන්න.',
    'singlish': 'Me kotasa danata off karala. Passe aye try karanna.',
    'ta': 'இந்தப் பகுதி இப்போது அணைக்கப்பட்டுள்ளது. பிறகு முயலவும்.',
    'tanglish': 'Indha part ippo off-la irukku. Apparam try pannunga.',
  },
  'madeBy': {'en': 'Developed by {team}', 'si': 'Developed by {team}', 'singlish': 'Developed by {team}', 'ta': 'Developed by {team}', 'tanglish': 'Developed by {team}'},
};

/// The app's own screens: the English text is the key (see strings5.dart). {name} parts are filled from [args].
String tx(String en, [Map<String, String>? args]) {
  final i = Lang.I.code == 'si' ? 0 : (Lang.I.code == 'ta' ? 1 : -1);
  var s = i < 0 ? en : (kUi[en]?[i] ?? en);
  args?.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return named(s);
}

/// The app was called Zanebot before. Older texts, and the messages of the server, still say so.
String named(String s) => s.contains('Zanora') ? s : s.contains('Zane') || s.contains('Local Team') ? s.replaceAll('Zanebot', 'Zanora').replaceAll('Zane Music', 'Zanora Music').replaceAll('Local Team', 'Shamzzz team') : s;
