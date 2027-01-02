import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:videosaver/core/game_mode.dart';
import 'package:videosaver/core/remote.dart';
import 'package:videosaver/core/account_circle.dart';
import 'package:videosaver/core/chat_keep.dart';
import 'package:videosaver/core/drafts.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:videosaver/core/look.dart';
import 'package:videosaver/core/wake.dart';
import 'package:videosaver/screens/steady_page.dart';
import 'package:videosaver/core/steady.dart';
import 'package:videosaver/core/nav_hide.dart';
import 'package:videosaver/core/steady_ios.dart';
import 'package:videosaver/screens/chat_cards.dart' show StickerBubble;
import 'package:videosaver/core/nav.dart';
import 'package:videosaver/screens/chats_tab.dart';
import 'package:videosaver/screens/cmd_page.dart';
import 'package:videosaver/screens/home_screen.dart';
import 'package:videosaver/screens/shell.dart';
import 'package:videosaver/screens/pro_page.dart';
import 'package:videosaver/core/packages.dart';
import 'package:videosaver/screens/splash_screen.dart';
import 'package:videosaver/core/plan_badge.dart';
import 'package:videosaver/screens/drop_gift.dart';
import 'package:videosaver/screens/poll_sheet.dart';
import 'package:videosaver/screens/v2ray_page.dart';
import 'package:videosaver/screens/tg_connect.dart';
import 'package:videosaver/screens/tg_chat.dart';
import 'package:videosaver/screens/tg_tools.dart';
import 'package:videosaver/screens/contact_screen.dart';
import 'package:videosaver/screens/welcome_page.dart';
import 'package:videosaver/screens/game_access.dart';
import 'package:videosaver/screens/game_page.dart';
import 'package:videosaver/screens/game_practice.dart';
import 'package:videosaver/screens/game_tools.dart';
import 'package:videosaver/screens/profile_page.dart';
import 'package:videosaver/screens/whats_new.dart';
import 'package:videosaver/screens/bot_pages.dart';
import 'package:videosaver/screens/buy_screen.dart';
import 'package:videosaver/screens/pay_parts.dart';
import 'package:videosaver/widgets/plan_party.dart';
import 'package:videosaver/screens/forgot_password_screen.dart';
import 'package:videosaver/screens/invite_screen.dart';
import 'package:videosaver/screens/offline_screen.dart';
import 'package:videosaver/screens/signup_otp_screen.dart';
import 'package:videosaver/screens/support_screen.dart';
import 'package:videosaver/screens/days_card.dart';
import 'package:videosaver/screens/promo_code_screen.dart';
import 'package:videosaver/screens/tools_pages.dart';
import 'package:videosaver/screens/whatsapp_manage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:videosaver/core/account_api.dart';
import 'package:videosaver/core/app_update.dart';
import 'package:videosaver/core/bot_api.dart';
import 'package:videosaver/core/christmas.dart';
import 'package:videosaver/core/lang.dart';
import 'package:videosaver/core/session.dart';
import 'package:videosaver/core/pill_nav.dart';
import 'package:videosaver/core/theme.dart';
import 'package:videosaver/core/updater.dart';
import 'package:videosaver/screens/auth_screen.dart';
import 'package:videosaver/screens/blocked_screen.dart';
import 'package:videosaver/screens/login_ask.dart';
import 'package:videosaver/screens/login_wait_screen.dart';
import 'package:videosaver/screens/photo_editor.dart';
import 'package:videosaver/screens/howto_page.dart';
import 'package:videosaver/screens/settings_screen.dart';
import 'package:videosaver/screens/notify_page.dart';
import 'package:videosaver/core/wa_push.dart';
import 'package:videosaver/screens/chat_video_page.dart';
import 'package:videosaver/screens/voice_page.dart';
import 'package:videosaver/screens/chat_links.dart';
import 'package:videosaver/core/note_ask.dart';
import 'package:videosaver/widgets/note_view.dart';
import 'package:videosaver/music/music.dart';
import 'package:videosaver/music/latin.dart';
import 'package:videosaver/music/music_api.dart';
import 'package:videosaver/music/music_page.dart';
import 'package:videosaver/music/lock.dart';
import 'package:videosaver/music/social.dart';
import 'package:videosaver/music/taste.dart';
import 'package:cryptography/cryptography.dart' as x;
import 'package:videosaver/screens/video_call_page.dart';
import 'package:videosaver/core/downloads.dart';
import 'package:videosaver/screens/downloads_page.dart';
import 'package:videosaver/screens/telegram_manage.dart';
import 'package:videosaver/screens/spy_tools.dart';
import 'package:videosaver/screens/number_checker_screen.dart';
import 'package:videosaver/screens/sound_sticker_page.dart';
import 'package:videosaver/screens/tg_account.dart';
import 'package:videosaver/screens/wallet_screen.dart';
import 'package:videosaver/widgets/trim_bar.dart';

Future<void> _fonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      final x = File('$dir/bin/cache/artifacts/material_fonts/$f');
      if (x.existsSync()) l.addFont(Future.value(ByteData.sublistView(x.readAsBytesSync())));
    }
    await l.load();
  }
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
  const r = ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf'];
  await load('Roboto', r);
  final inter = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await inter.load();
  final em = File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
  if (em.existsSync()) await (FontLoader('NotoEmoji')..addFont(Future.value(ByteData.sublistView(em.readAsBytesSync())))).load();
  for (final (name, file) in const [('NotoSi', 'NotoSansSinhala'), ('NotoTa', 'NotoSansTamil')]) {
    final l = FontLoader(name);
    for (final w in ['Regular', 'Bold']) {
      final x = File('/usr/share/fonts/truetype/noto/$file-$w.ttf');
      if (x.existsSync()) l.addFont(Future.value(ByteData.sublistView(x.readAsBytesSync())));
    }
    await l.load();
  }
  HttpOverrides.global = null; // the letters come from Google Fonts, everything else from the answers below
}

ThemeData _roboto(ThemeData t) => t.copyWith(textTheme: t.textTheme.apply(fontFamilyFallback: const ['NotoSi', 'NotoTa', 'NotoEmoji']), appBarTheme: t.appBarTheme.copyWith(titleTextStyle: (t.appBarTheme.titleTextStyle ?? t.textTheme.titleLarge)?.copyWith(fontFamily: 'Poppins', fontFamilyFallback: const ['NotoSi', 'NotoTa', 'NotoEmoji'])));
final _net = IOClient(HttpClient());

bool _savedNow = false;
bool _sleepy = false; // the battery saver is on
var _gate = Completer<http.Response>();
bool _stuck = false; // the server does not answer about chats
int _fail = 0; // the next chats answer 502
final _t0 = DateTime.now().millisecondsSinceEpoch; // statuses keep their time between two requests
bool _pick = false; // a chat with many messages
bool _noPro = false; // a free account with a linked number
List<Map>? _how; // the videos of Settings > How to use
Map? _fwd, _seenA; // what was forwarded; what the server says about a last seen
bool _rt = false; // chats with somebody typing, a status ring, a group
Future<http.Response> _font(http.Request r) async => http.Response.fromStream(await _net.send(http.Request('GET', r.url)));
Future<void> _wait(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 250));
  }
}
void _size(WidgetTester t) {
  t.view.physicalSize = const Size(780, 1688);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}
int _latest = 15;
bool _loggedOut = false, _cvDone = false;
bool _full = false; // as many bots as Shamar allows are connected
final _seen = <String>[];
Map<String, Object?>? _ask; // the device that wants to log in
String _answered = '';
int _waits = 0;
http.Response _j(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json; charset=utf-8'});
var _skips = 0;
int _nameNext = 0; // when my name can be changed again
String _gameShell = 'none';
int _gameDev = 0;
bool _gameOver = true;
final _gameDid = <String>[];
bool _zenNew = false; // not in Zen Chat yet
final _zenSent = <Map>[];
bool _linkedNow = false; // the number under the pairing code is linked now
var _code = false;
Map<String, dynamic> _paid = {};
bool _musicDown = false;
/// A friend's phone, written here once more with the plain functions: what it locks the app has to open, and the other way round.
Future<x.SimpleKeyPair> get _friend => x.X25519().newKeyPairFromSeed(List.generate(32, (i) => i + 7));
Future<String> _friendPub() async => base64Encode((await (await _friend).extractPublicKey()).bytes);
Future<x.SecretKey> _friendKey(String app, List<int> salt) async => x.Hkdf(hmac: x.Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: await x.X25519().sharedSecretKey(keyPair: await _friend, remotePublicKey: x.SimplePublicKey(base64Decode(app), type: x.KeyPairType.x25519)), nonce: salt, info: utf8.encode('zane-music-text'));
Future<String> _friendBox(Map m) async {
  await Lock.I.start();
  final app = Lock.I.pub, mine = await _friendPub(), salt = List.generate(16, (i) => i), nonce = List.generate(12, (i) => i);
  final b = await x.AesGcm.with256bits().encrypt(utf8.encode(jsonEncode(m)), secretKey: await _friendKey(app, salt), nonce: nonce, aad: utf8.encode('$mine|$app'));
  return '1.$mine.$app.${base64Encode(salt)}.${base64Encode(nonce)}.${base64Encode([...b.cipherText, ...b.mac.bytes])}';
}

Future<Map> _friendOpens(String box) async {
  final p = box.split('.'), raw = base64Decode(p[5]);
  return jsonDecode(utf8.decode(await x.AesGcm.with256bits().decrypt(x.SecretBox(raw.sublist(0, raw.length - 16), nonce: base64Decode(p[4]), mac: x.Mac(raw.sublist(raw.length - 16))), secretKey: await _friendKey(p[1], base64Decode(p[3])), aad: utf8.encode('${p[1]}|${p[2]}')))) as Map;
}

Map<String, Object?> _s1(int i) => MusicApi.songsIn(jsonDecode(File('tools/preview/music/s_song.json').readAsStringSync()))[i].toJson();
bool _jamOn = false;
bool _comIn = true;
int _comAll = 0, _comNew = 0; // a channel was asked for whole / only what is new
final _comSent = <Map>[];
Future<http.Response> _social(http.Request r, int now) async {
  final p = r.url.path.split('/').skip(2).join('/');
  Map u(String id, String n, [bool on = true]) => {'id': id, 'name': n, 'pv': 0, 'online': on, if (const {'a1', 'a5'}.contains(id)) 'pl': 'premium', if (const {'a2', 'a4'}.contains(id)) 'pl': 'pro'};
  final me = {...u('me1', 'shamar'), 'pub': Lock.I.pub, 'nameNext': _nameNext};
  if (p == 'friends/me') return _j({'ok': true, 'me': _zenNew ? null : me});
  if (p == 'friends/join') return r.body.contains('kasun') ? http.Response(jsonEncode({'error': 'taken', 'message': 'That name is taken.', 'names': ['kasun1', 'kasun_lk']}), 409) : _j({'ok': true, 'free': true, 'me': me});
  if (p == 'friends/list') return _j({'ok': true, 'me': me, 'pairs': [{...u('a1', 'nimali'), 'at': now, 'new': 2, 'last': {'id': 'l1', 'k': 'box', 'me': false, 'box': await _friendBox({'t': 'song', 's': _s1(1)})}}, {...u('a2', 'ravi_', false), 'at': now - 90000, 'new': 0, 'last': {'id': 'l2', 'k': 'box', 'me': false, 'box': 'x'}}]});
  if (p == 'friends/news') return _j({'ok': true, 'items': [{'id': 'n2', 'k': 'request', 'at': now, 'user': u('pm', 'malith_long_name')}]});
  if (p == 'friends/people') return _j({'ok': true, 'people': [u('a1', 'nimali'), u('a4', 'sahan99', false)]});
  if (p == 'friends/profile') {
    final own = r.url.queryParameters['u'] == 'me1';
    return _j({'ok': true, 'user': own ? me : u('a1', 'nimali'), 'followers': 12, 'following': 3, 'isFollowing': false, 'requested': false, 'priv': false, 'blocked': false, 'link': '0123456789abcdef'});
  }
  if (p == 'friends/send') { _zenSent.add(jsonDecode(r.body) as Map); return _j({'ok': true, 'msg': {'id': 's${_zenSent.length}', 'at': now, 'seq': now, 'me': true, 'k': 'box', 'box': _zenSent.last['box']}}); }
  if (p == 'friends/chat') {
    if (r.url.queryParameters['after'] != null) { await Future.delayed(const Duration(seconds: 15)); return _j({'ok': true, 'msgs': [], 'sig': 's', 'online': true, 'read': now}); }
    return _j({'ok': true, 'more': false, 'sig': 's', 'online': true, 'read': now, 'typing': [{'name': 'nimali', 'kind': 'typing'}], 'other': {...u('a1', 'nimali'), 'pub': await _friendPub()}, 'msgs': [
      {'id': '1', 'at': now - 500000, 'seq': 1, 'me': false, 'k': 'box', 'box': await _friendBox({'t': 'text', 'x': 'මේක අහලා බලන්න'})},
      {'id': '2', 'at': now - 400000, 'seq': 2, 'me': false, 'k': 'box', 'box': await _friendBox({'t': 'song', 's': _s1(1)})},
      {'id': '3', 'at': now - 300000, 'seq': 3, 'me': true, 'k': 'box', 'box': await Lock.I.close({'t': 'text', 'x': 'Wow!'}, await _friendPub()), 're': {'id': '1', 'name': 'nimali'}},
      {'id': '4', 'at': now - 200000, 'seq': 4, 'me': false, 'k': 'box', 'box': await _friendBox({'t': 'voice', 'secs': 12})},
      {'id': '5', 'at': now - 100000, 'seq': 5, 'me': false, 'k': 'box', 'box': (await _friendBox({'t': 'text', 'x': 'changed on the way'})).replaceRange(200, 204, 'AAAA')},
      {'id': '6', 'at': now - 50000, 'seq': 6, 'me': true, 'k': 'gone'},
    ]});
  }
  if (p.startsWith('music/community')) {
    final role = {'a4': 'helper'};
    if (p == 'music/community' || p.endsWith('/join') || p.endsWith('/leave')) {
      if (p.endsWith('/join')) _comIn = true;
      Map ch(String id, int n, String name, String text, int min) => {'id': id, 'new': _comIn ? n : 0, 'last': {'name': name, 'text': text, 'at': now - min * 60000}};
      return _j({'ok': true, 'member': _comIn, 'role': '', 'members': 1248, 'online': 36, 'faces': [u('a1', 'nimali'), u('a2', 'ravi_'), u('a5', 'dilini'), u('a6', 'tharu'), u('a4', 'sahan99')],
        'channels': [ch('news', 1, 'Shamzzz', 'Zonara 1.3 is here', 260), ch('general', 12, 'nimali', 'හැමෝටම සුබ සන්ධ්‍යාවක්', 2), ch('music', 4, 'ravi_', '🎵 Hitha Nambara', 5), ch('help', 0, 'sahan99', 'It works now, thank you', 70), ch('ideas', 0, 'dilini', 'A sleep timer', 190), {'id': 'bugs', 'last': null, 'new': 0}]});
    }
    if (p.endsWith('/members')) return _j({'ok': true, 'total': 7, 'people': [{...u('a9', 'shamzzz_lk'), 'role': 'team'}, {...u('a4', 'sahan99'), 'role': 'helper', 'follows': true, 'back': true}, {...u('a1', 'nimali'), 'follows': true, 'back': true}, {...u('a5', 'dilini'), 'follows': true, 'back': false}, u('a6', 'tharu'), {...u('a2', 'ravi_', false), 'asked': true}, {...me, 'me': true}]});
    if (p.endsWith('/like')) { final b = jsonDecode(r.body) as Map; return _j({'ok': true, 'msg': {'id': b['mid'], 'at': now - 90000, 'seq': now, 'from': 'a2', 'me': false, 'k': 'text', 'text': 'liked now', 'likes': [{'e': b['e'], 'n': 1, 'me': true}]}}); }
    if (p.endsWith('/send')) { final b = jsonDecode(r.body) as Map; _comSent.add(b); return _j({'ok': true, 'msg': {'id': 'n${_comSent.length}', 'at': now, 'seq': now, 'from': 'me1', 'me': true, 'k': b['song'] == null ? 'text' : 'song', 'text': b['text'], 'song': b['song']}}); }
    if (p.endsWith('/chat')) {
      final news = r.url.queryParameters['ch'] == 'news';
      final st = {'ok': true, 'sig': 's', 'online': 36, 'member': _comIn, 'write': _comIn && !news, 'role': '', 'typing': [], 'pin': {'id': '1', 'name': 'Shamzzz', 'text': 'Be kind. No links to other groups.'}};
      if (r.url.queryParameters['after'] != null && r.url.queryParameters['sig'] != 's') { _comNew++; return _j({...st, 'msgs': [], 'people': {}}); }
      if (r.url.queryParameters['after'] == null) _comAll++;
      if (r.url.queryParameters['after'] != null) { await Future.delayed(const Duration(seconds: 15)); return _j({...st, 'msgs': [], 'people': {}}); }
      Map m(String id, String from, int min, Map more) => {'id': id, 'at': now - min * 60000, 'seq': now - min * 60000, 'from': from, 'me': from == 'me1', ...more};
      return _j({...st, 'more': false, 'people': {'team': {'id': 'team', 'name': 'Shamzzz', 'role': 'team'}, for (final (i, n) in const [('a1', 'nimali'), ('a2', 'ravi_'), ('a4', 'sahan99')]) i: {...u(i, n), 'role': role[i] ?? ''}, 'me1': me}, 'msgs': [
        m('1', 'team', 40, {'k': 'text', 'text': 'What are you all listening to tonight? https://zanebot.online', 'likes': [{'e': '❤️', 'n': 21}, {'e': '🔥', 'n': 8}]}),
        if (!news) ...[
          m('2', 'a2', 22, {'k': 'text', 'text': 'මේක අහලා බලන්න'}), m('3', 'a2', 21, {'k': 'song', 'song': _s1(1), 'likes': [{'e': '❤️', 'n': 8, 'me': true}]}),
          m('4', 'a1', 14, {'k': 'voice', 'secs': 12}), m('5', 'me1', 6, {'k': 'text', 'text': '@ravi_ this one is so good', 're': {'id': '3', 'name': 'ravi_', 'text': '🎵 Hitha Nambara Thaleta'}}),
          m('6', 'a4', 3, {'k': 'gone'}), m('7', 'a4', 2, {'k': 'text', 'text': 'Update the app when the VPN is on'}),
        ],
      ]});
    }
    return _j({'ok': true});
  }
  if (p == 'music/open') return _j({'ok': true, 'open': true});
  if (p == 'music/see') return _j({'ok': true, 'see': {'board': true, 'now': true}});
  if (p == 'music/friends') return _j({'ok': true, 'friends': [{...u('a1', 'nimali'), 'follows': true, 'back': true, 'song': _s1(0)}, {...u('a5', 'dilini'), 'follows': true, 'back': false, 'song': _s1(2)}, {...u('a6', 'tharu', false), 'follows': false, 'back': true}]});
  if (p == 'music/person') return _j({'ok': true, 'rank': 4, 'ms': 11200000, 'song': _s1(1), 'mine': {'song': _s1(3), 'at': 42000}});
  if (p == 'music/jams') return _j({'ok': true, 'jams': _zenNew ? [] : [{'id': 'j1', 'title': "nimali's Jam", 'count': 3, 'mine': false, 'people': [u('a1', 'nimali'), u('a5', 'dilini'), u('a6', 'tharu')]}]});
  if (p.startsWith('music/jam')) {
    if (p == 'music/jam') await Future.delayed(const Duration(seconds: 15));
    if (!_jamOn) return http.Response('{"error":"jam_over","message":"x"}', 404);
    return _j({'ok': true, 'jam': {'id': 'j1', 'title': "nimali's Jam", 'code': '482913', 'v': 3, 'mine': true, 'open': true, 'perms': {'add': true, 'control': true}, 'playing': true, 'index': 0, 'pos': 60000,
      'members': [{...me, 'host': true}, u('a1', 'nimali'), u('a5', 'dilini'), u('a6', 'tharu')], 'queue': [for (var i = 0; i < 4; i++) {'qid': 'q$i', 'song': _s1(i), 'by': 'nimali'}], 'lines': [{'k': 'joined', 'name': 'tharu'}, {'k': 'text', 'name': 'dilini', 'text': 'supiri!'}]}});
  }
  if (p == 'music/board') return _j({'ok': true, 'cat': 'all', 'ends': now + 300000000, 'me': {'rank': 4, 'ms': 11200000, 'named': true, 'next': 700000}, 'top': [for (final (i, n) in ['nimali', 'kasun', 'tharu', 'shamar', 'dilini', 'ravi_'].indexed) {'rank': i + 1, 'ms': 20000000 - i * 2900000, 'user': u(n == 'shamar' ? 'me1' : 'a$i', n)}]});
  return _j({'ok': true});
}

/// Real answers of YouTube Music, made small (tools/preview/music/*.json).
Future<http.Response> _music(http.Request r) async {
  if (_musicDown) return http.Response('', 503);
  if (r.url.host == 'lrclib.net') {
    return _j([{'duration': 262, 'syncedLyrics': '[00:10.00] හුළං හමනවා කන්ද උඩින්\n[00:16.50] මං තාම බලාගෙන ඉන්නවා\n[00:22.00] ඔයා එනකම් මේ පාරේ\n[00:28.00] රෑ එළියත් එක්ක යමු අපි\n[00:34.00] ආයෙත් ඒ සින්දුව කියමු\n[00:40.00] හුළං හමනවා කන්ද උඩින්'}]);
  }
  final b = r.body, f = r.url.path.contains('suggestions') ? 'sug' : r.url.path.endsWith('next') ? 'next' : r.url.path.endsWith('browse') ? 's_song' : b.contains('EgWKAQIgAW') ? 's_art' : b.contains('sinhala') ? 's_si' : 's_song';
  return http.Response(File('tools/preview/music/$f.json').readAsStringSync(), 200, headers: {'content-type': 'application/json; charset=utf-8'});
}

final _mock = MockClient((r) async {
  if (r.url.host.contains('gstatic')) return _font(r);
  if (r.url.host == 'music.youtube.com' || r.url.host == 'lrclib.net') return _music(r);
  if (r.url.host == 'translate.googleapis.com') return _j([[['හෙට උදේ 7ට වැඩට ', ''], ['එන්න පුළුවන්ද?', '']], null, 'en']);
  final p = r.url.path, now = DateTime.now().millisecondsSinceEpoch;
  _seen.add(p);
  if (p == '/api/device/plan' && _onePack) return _j({'ok': true, 'account': true, 'pro': false, 'feats': ['wa'], 'packages': {'wa': now + 9 * 86400000}, 'plan': {'type': 'new', 'until': 0, 'now': now, 'active': true, 'tier': null}});
  if (p == '/api/device/plan') {
    return _j({'ok': true, 'account': true, 'pro': !_loggedOut, 'feats': [], 'packages': {}, if (!_loggedOut) 'bots': {'wa': {'number': '94711234567', 'token': 't'}},
      'plan': {'type': _loggedOut ? 'new' : 'paid', 'until': _loggedOut ? 0 : now + (16 * 24 + 4) * 3600000 + 60000, 'now': now, 'active': true, 'tier': _loggedOut ? null : 'pro'}});
  }
  if (p == '/api/wallet/buy') { _paid = (jsonDecode(r.body) as Map).cast<String, dynamic>(); return _j({'ok': true, 'balance': 900, 'days': 7, 'price': 126}); }
  if (p == '/api/promo/status') return _j({'ok': true, 'present': false, 'promo': null, 'ask': true});
  if (p == '/api/promo/skip') { _skips++; return _j({'ok': true}); }
  if (p == '/api/promo/code') {
    if (!r.body.contains('kasun10')) return http.Response(jsonEncode({'error': 'bad_promo', 'message': 'This promo code is not valid.'}), 400);
    return _j({'ok': true, 'code': 'KASUN10', 'percent': 10, 'until': now + 7 * 86400000});
  }
  if (p == '/api/videocall') return _j({'ok': true, 'jobs': [], 'history': [{'to': '94771234567', 'at': now - 900000, 'ok': true, 'why': ''}, {'to': '94771234567', 'at': now - 4000000, 'ok': false, 'why': 'no_answer'}], 'call': {'to': '94771234567', 'state': 'playing'}, 'last': null});
  if (p == '/api/wallet' && _rich) {
    return _j({'ok': true, 'balance': 1252, 'currency': 'Rs.', 'minTopup': 100, 'maxTopup': 100000, 'offers': [], 'methods': _richWays, 'pendingTopup': false, 'plan': {}, 'history': [
      {'id': 'a', 'at': now - 600000, 'type': 'topup', 'amount': 1000, 'days': 0, 'balance': 1252, 'status': 'done'},
      {'id': 'b', 'at': now - 26 * 3600000, 'type': 'purchase', 'title': 'WhatsApp', 'amount': -350, 'days': 30, 'balance': 252, 'status': 'done'},
      {'id': 'c', 'at': now - 26 * 3600000 - 60000, 'type': 'topup', 'amount': 500, 'days': 0, 'balance': 602, 'status': 'done'},
      {'id': 'd', 'at': now - 9 * 86400000, 'type': 'gift', 'amount': 0, 'days': 7, 'status': 'done'},
    ]});
  }
  if (p == '/api/wallet') {
    return _j({'ok': true, 'balance': 1300, 'currency': 'Rs.', 'minTopup': 100, 'maxTopup': 100000, 'offers': [], 'methods': [], 'pendingTopup': false, 'plan': {}, 'history': [
      {'id': 'a', 'at': now - 3600000, 'type': 'topup', 'title': 'Wallet top-up', 'amount': 1500, 'days': 0, 'balance': 1300, 'status': 'done', 'ref': 'FT2239981'},
    ]});
  }
  if (p == '/api/account/asks') {
    if (_answered == 'true') return http.Response(jsonEncode({'error': 'bad_token', 'out': true, 'message': 'You were logged out: this account is in use on another device.'}), 401);
    return _j({'ok': true, 'ask': _ask});
  }
  if (p == '/api/account/answer') {
    _answered = '${(jsonDecode(r.body) as Map)['yes']}';
    _ask = null;
    return _j({'ok': true});
  }
  if (p == '/api/account/login/wait') {
    _waits++;
    if (_waits == 1) return _j({'ok': true, 'wait': 'email', 'left': 880, 'againIn': 41, 'email': 'ni••••@gmail.com'});
    return _j({'ok': true, 'accountToken': 'new', 'account': {'email': 'nimal@gmail.com', 'tier': 'pro', 'provider': 'google'}});
  }
  if (p == '/api/account/google') return _j({'ok': true, 'wait': 'device', 'left': 180, 'email': 'ni••••@gmail.com', 'poll': 'p' * 64});
  if (p == '/api/account/me') return _j({'ok': true, 'account': {'email': 'nimal@gmail.com', 'tier': 'pro'}});
  if (p == '/api/howto') return _how == null ? http.Response('x', 502) : _j({'ok': true, 'videos': _how});
  if (p == '/api/platforms') return _j({'ok': true, 'platforms': {'wa': {'on': true, 'logo': 0, 'full': _full}, 'tg': {'on': true, 'logo': 0, 'full': false}}});
  if (p == '/api/status' && _managing) return _j({'status': 'connected', 'settings': {'download': true}, 'stats': {}, 'texts': {}, 'plan': {'type': 'paid', 'until': now + 86400000, 'now': now, 'active': true}});
  if (p == '/api/status') return _j({'status': 'pairing', 'code': 'K7QM-4XRD', 'pairLeft': 161000, 'plan': {'type': 'new', 'until': 0, 'now': now, 'active': true}});
  if (p == '/api/link/check') return _j({'state': 'ok', 'trial': false});
  if (p == '/api/ios/config') return _j({'ok': true, 'on': true, 'latest': {'build': _latest, 'name': '1.0.1', 'url': 'https://github.com/x/y/Zanebot.ipa'}});
  if (p == '/api/deleted') {
    return _j({'ok': true, 'deleted': [
      {'id': '1', 'jid': 'a@s.whatsapp.net', 'name': 'Nimal', 'me': true, 'kind': 'text', 'text': 'හෙට උදේ 9ට හම්බවෙමු', 'sentAt': now - 9000000, 'at': now - 60000, 'group': false},
      {'id': '2', 'jid': 'b@g.us', 'name': 'Family', 'me': false, 'from': 'Kamal', 'kind': 'image', 'text': '', 'sentAt': now - 9900000, 'at': now - 600000, 'group': true},
    ]});
  }
  if (p == '/api/chatvideo') {
    final b = jsonDecode(r.body) as Map;
    Directory('test/shots').createSync(recursive: true);
    for (final (i, f) in (b['frames'] as List).indexed) {
      File('test/shots/cvframe_$i.png').writeAsBytesSync(base64Decode(f as String));
    }
    debugPrint('CV-STEPS ${jsonEncode(b['steps'])}');
    _cvDone = true;
    return http.Response(jsonEncode({'error': 'cv_busy', 'message': 'Another video is being made. Try again in a moment.'}), 429);
  }
  if (p == '/api/chat/leave' || p == '/api/chat/archive' || (p == '/api/chat/seen' && r.method == 'POST')) {
    debugPrint('CHAT-POST $p ${r.body}');
    return _j({'ok': true, 'synced': true});
  }
  if (_noPro && (p == '/api/chats' || p == '/api/statuses')) return http.Response(jsonEncode({'error': 'need_pro', 'message': 'x'}), 402, headers: {'content-type': 'application/json'});
  if (_stuck && (p == '/api/chats' || p == '/api/chat')) return _gate.future;
  if (_fail > 0 && p == '/api/chat') {
    _fail--;
    return http.Response('<html>502</html>', 502);
  }
  if (_rt && p == '/api/chats') {
    debugPrint('LIST ${r.url.queryParameters}');
    return _j({'ok': true, 'rev': 'l1', 'chats': [
      {'jid': '94770000009@s.whatsapp.net', 'name': 'Sahan', 'last': 'Hello', 'at': now - 60000, 'unread': 0, 'typing': 'composing', 'story': true, 'storyAt': _t0 - 600000},
      {'jid': '94770000007@s.whatsapp.net', 'name': '+94770000007 ~Ruwan Silva', 'last': 'Hello', 'at': now - 80000, 'unread': 0, 'saved': false, 'story': true, 'storyAt': _t0 - 700000},
      {'jid': '94770000008@s.whatsapp.net', 'name': 'Dilini', 'last': 'Hello', 'at': now - 90000, 'unread': 2, 'typing': 'recording', 'story': false},
      {'jid': '12036300000@g.us', 'name': 'Office', 'last': 'Hello', 'at': now - 120000, 'unread': 0, 'group': true, 'story': false},
    ]});
  }
  if (_rt && p == '/api/statuses') {
    return _j({'ok': true, 'statuses': [
      {'id': 'stk', 'jid': '94770000009@s.whatsapp.net', 'name': 'Sahan', 'at': _t0 - 600000, 'kind': 'image', 'text': 'Second one'},
      {'id': 's1', 'jid': '94770000009@s.whatsapp.net', 'name': 'Sahan', 'at': _t0 - 3600000, 'kind': 'text', 'text': 'හෙට උදේ කොහෙද යන්නේ? 😄'},
      {'id': 's0', 'jid': '94770000009@s.whatsapp.net', 'name': 'Sahan', 'at': _t0 - 90000000, 'kind': 'text', 'text': 'too old'},
      {'id': 's9', 'jid': '94770000008@s.whatsapp.net', 'name': 'Dilini', 'at': _t0 - 600000, 'kind': 'text', 'text': 'other person https://zanebot.online/x'},
    ]});
  }
  if (p == '/api/chat/contact') {
    debugPrint('CONTACT ${r.body}');
    return _j({'ok': true, 'name': 'Ruwan Silva'});
  }
  if (_rt && p == '/api/chat' && r.url.queryParameters['jid']!.contains('07@')) {
    return _j({'ok': true, 'rev': 'y', 'same': r.url.queryParameters['rev'] == 'y', 'number': '94770000007', 'group': false, 'saved': _savedNow, 'msgs': [
      {'id': 'q', 'kind': 'text', 'text': 'Hello', 'fromMe': false, 'at': now - 500000},
    ]});
  }
  if (p == '/api/chat/seen' && r.method == 'GET' && _seenA != null) return _j(_seenA!);
  if (_pick && p == '/api/chat') {
    return _j({'ok': true, 'rev': 'p', 'same': r.url.queryParameters['rev'] == 'p', 'msgs': [
      for (var i = 1; i < 15; i++) {'id': 'k$i', 'kind': 'text', 'text': 'Message $i', 'fromMe': i.isEven, 'st': 4, 'at': now - 500000 + i * 1000},
    ]});
  }
  if (_rt && p == '/api/chat') {
    return _j({'ok': true, 'rev': 'x', 'same': r.url.queryParameters['rev'] == 'x', 'act': {'k': 'composing', 'at': now}, 'seen': 'composing', 'story': true, 'msgs': [
      {'id': 'mi', 'kind': 'text', 'text': 'Info please', 'fromMe': true, 'st': 4, 'at': now - 500000, 'dt': now - 400000, 'rt': now - 300000},
    ]});
  }
  if (p.startsWith('/api/tgu/') && r.method == 'POST') _tgSaid.addAll((jsonDecode(r.body) as Map).cast<String, dynamic>());
  if (_tgIn.isNotEmpty) {
    if (p == '/api/tgu/status') return _j({'ok': true, 'ready': true, 'linked': false, 'step': '', 'name': ''});
    if (p == '/api/tgu/start') return _j({'ok': true, 'step': 'code', 'token': 'x'});
    if (p == '/api/tgu/code') return _j({'ok': true, 'step': 'password'});
    if (p == '/api/tgu/password') return _j({'ok': true, 'step': 'done'});
  }
  if (p.startsWith('/api/tgu/') && p != '/api/tgu/chats' && p != '/api/tgu/status') {
    final b = r.method == 'POST' ? jsonDecode(r.body) as Map : const {};
    Map m(int i, int o, String x, [Map more = const {}]) => {'m': i, 'o': o, 'n': 'Sahan', 't': x, 'at': now - 9000000 + i * 60000, ...more};
    return _j({'ok': true, ...switch (p.substring(9)) {
      'log' => {'on': true, 'list': b['tab'] == 'edits' ? [{'id': 'e', 'c': '1', 'm': 2, 'n': 'Sahan', 'g': '', 'old': 'I am at home', 't': 'I am at work', 'at': now, 'ed': now}] : [{'id': 'd1', 'c': '1', 'm': 2, 'n': 'Sahan', 'g': '', 't': 'Do not tell anybody', 'k': '', 'at': now, 'del': now}, {'id': 'd2', 'c': '-5', 'm': 3, 'n': 'Nimali', 'g': 'Family', 't': 'Wrong group, sorry', 'k': '', 'at': now, 'del': now - 90000000}]},
      'find' => {'list': [{'c': '55', 'n': 'Kavindu', 'u': 'kavindu', 'type': 'private'}, {'c': '-100900', 'n': 'Lanka News', 'u': 'lankanews', 'type': 'channel'}]},
      'info' => {'n': 'Sahan', 'u': 'sahan99', 'phone': '+94771234567', 'about': 'Live your life', 'same': 2, 'on': true, 'cnt': 0},
      'mark' => {},
      'plus' => {'set': {'ghost': true, 'notes': false}, 'n': {}},
      'online' || 'watch' => {'list': [{'id': '1', 'n': 'Sahan', 'bell': true, 'on': true, 'log': [{'on': now - 300000, 'off': 0}, {'on': now - 9000000, 'off': now - 8000000}]}, {'id': '2', 'n': 'Nimali', 'bell': true, 'on': false, 'log': []}]},
      'words' => {'words': ['zonara', 'price'], 'list': [{'k': 'price', 'c': '-5', 'n': 'Kasun', 'g': 'Phones for sale', 't': 'What is the price?', 'at': now}]},
      'auto' => {'auto': {'on': true, 'text': 'I am busy now.', 'from': '22:00', 'to': '07:00', 'rules': [{'w': 'price', 't': 'Rs. 500 a month'}]}},
      'strangers' => {'on': true, 'list': [{'c': '9', 'n': 'Crypto Anna', 't': 'Hello dear', 'at': now, 'cnt': 3}]},
      'search' => {'list': []},
      'stories' => {'list': [{'c': '1', 'n': 'Sahan', 'cnt': 2, 'new': true, 'at': now - 3600000}]},
      'cleaner' => {'list': [{'c': '-7', 'n': 'Old class group', 'type': 'group', 'at': now - 86400000 * 200}]},
      'stats' => {'sent': 214, 'got': 530, 'chats': 18, 'deleted': 2, 'top': [{'c': '1', 'n': 'Sahan', 's': 90, 'r': 140}, {'c': '-5', 'n': 'Family', 's': 20, 'r': 75}], 'days': [for (var i = 1; i <= 7; i++) {'d': '2026-12-2$i', 's': 10 * i, 'r': 90 - 9 * i}]},
      'chat' => {'more': false, 'ghost': true, 'msgs': [m(1, 0, 'Are you coming tonight?'), m(2, 1, 'Yes, at 8', {'r': {'m': 1, 't': 'Are you coming tonight?'}, 'rx': [['🔥', 2, 0]]}), m(3, 0, 'Do not tell anybody', {'x': 1}), m(4, 1, 'OK', {'ed': 1})]},
      _ => {'list': []},
    }});
  }
  if (p == '/api/poll') return _j({'ok': true, 'poll': _poll});
  if (p == '/api/v2ray') return _j(_v2ray);
  if (p == '/api/v2ray/make') { _v2rayMade.add(jsonDecode(r.body) as Map); return _j(_v2rayAfterMake ?? _v2ray); }
  if (p == '/api/poll/vote') { _votes.add(jsonDecode(r.body) as Map); return _j({'ok': true}); }
  if (p == '/api/drop/status') return _j({'ok': true, 'now': now, 'drop': null, 'next': 0});
  if (p == '/api/drop/claim') return _j({'ok': true, 'days': 3, 'what': 'all', 'plan': {'type': 'paid', 'until': now + 3 * 86400000, 'now': now}});
  if (p == '/api/tgu/chats') {
    return _j({'ok': true, 'chats': [
      for (final (i, n) in ['Family', 'Sahan'].indexed) {'id': '$i', 'title': n, 'type': i == 0 ? 'group' : 'private', 'last': 'Hi', 'at': now - 60000 * (i + 1), 'unread': i * 5},
    ]});
  }
  if (p == '/api/chats') {
    return _j({'ok': true, 'rev': 'c1', 'same': r.url.queryParameters['rev'] == 'c1', 'chats': [
      for (final (i, n) in ['Kasun', 'Nimali', 'Blocked one'].indexed)
        {'jid': '9477000000$i@s.whatsapp.net', 'name': n, 'last': 'Hello', 'text': 'Hello', 'at': now - 60000 * (i + 1), 'unread': i},
    ]});
  }
  if (p == '/api/photos') {
    final b = jsonDecode(r.body) as Map;
    debugPrint('PHOTOS-ASKED ${b['jids']} open=${b['open']}');
    return _j({'ok': true, 'v': {for (final j in b['jids'] as List) j: '$j'.contains('00@') ? 'v1' : ''}, 'wait': false});
  }
  if (p == '/api/profile/photo') {
    debugPrint('PHOTO-LOADED ${r.url.queryParameters['v']}');
    return http.Response.bytes(File('assets/google.png').readAsBytesSync(), 200, headers: {'content-type': 'image/png'});
  }
  if (p == '/api/status/post') {
    debugPrint('STATUS-POST ${r.body.length}');
    return _j({'ok': true, 'sent': 342, 'all': true});
  }
  if (p == '/api/statuses') {
    if (_likes) return _j({'ok': true, 'rev': 'lk', 'statuses': [
      {'id': 'm1', 'jid': '94711234567@s.whatsapp.net', 'name': 'x', 'at': now - 3600000, 'kind': 'text', 'text': 'My status', 'me': true, 'likes': [{'jid': '94770000009@s.whatsapp.net', 'name': 'Sahan', 't': '💚'}, {'jid': '94770000008@s.whatsapp.net', 'name': 'Dilini', 't': '💚'}], 'views': [{'jid': '94770000009@s.whatsapp.net', 'name': 'Sahan', 'at': now - 60000, 't': '💚'}, {'jid': '94770000007@s.whatsapp.net', 'name': 'Nethmi', 'at': now - 900000}, {'jid': '94770000008@s.whatsapp.net', 'name': 'Dilini', 'at': now - 1800000, 't': '💚'}]},
    ]});
    return _j({'ok': true, 'rev': 's1', 'statuses': [
      {'id': 's1', 'jid': '94771234567@s.whatsapp.net', 'name': 'Nimali', 'at': now - 60000, 'kind': 'text', 'text': 'Good morning'},
      {'id': 's2', 'jid': '94711234567@s.whatsapp.net', 'name': 'x', 'at': now - 3600000, 'kind': 'text', 'text': 'Mine', 'me': true},
    ]});
  }
  if (p == '/api/command/run') { _ran = jsonDecode(r.body) as Map; return _j({'ok': true, 'jid': '94711234567@s.whatsapp.net', 'sent': _ran['to']}); }
  if (p == '/api/info') {
    return _j({'name': 'Zanebot', 'prefix': '.', 'auto': [], 'groups': [
      {'key': 'download', 'title': 'YouTube Music', 'desc': 'Songs and videos', 'items': [{'cmd': '.song <name or link>', 'desc': 'Download a song', 'run': {'names': ['song'], 'hint': '<name or link>'}}, {'cmd': '.joke / .quote / .fact', 'desc': 'Random', 'run': {'names': ['joke', 'quote', 'fact'], 'hint': ''}}, {'cmd': '.sticker', 'desc': 'Photo to sticker'}]},
    ]});
  }
  if (p == '/api/search') {
    return _j({'ok': true, 'chats': [{'jid': '94770000001@s.whatsapp.net', 'name': 'Nimali', 'last': 'Hello', 'at': now}],
      'contacts': [{'jid': '94770000055@s.whatsapp.net', 'name': 'Nimal Perera', 'number': '94770000055'}],
      'messages': [{'jid': '94770000001@s.whatsapp.net', 'name': 'Nimali', 'id': 'm', 'text': 'I met Nimal today at the shop', 'at': now - 90000, 'fromMe': false}]});
  }
  if (p == '/api/chat/react') {
    final b = jsonDecode(r.body) as Map;
    debugPrint('REACT ${b['id']} "${b['emoji']}"');
    return _j({'ok': true, 'rev': 'r2', 'msgs': [{'id': 'm', 'kind': 'text', 'text': 'Hi', 'fromMe': true, 'st': 4, 'at': now - 5000, 're': {'me': {'e': b['emoji']}, 'x@s.whatsapp.net': {'e': '😂'}}}]});
  }
  if (p == '/api/media') {
    if (r.url.queryParameters['id'] == 'stk' || r.url.queryParameters['thumb'] == '1') return http.Response.bytes(File('assets/google.png').readAsBytesSync(), 200, headers: {'content-type': 'image/png'});
    return http.Response('', 404);
  }
  if (p == '/api/note') return _j({'ok': true, 'note': _note});
  if (p == '/api/numinfo') return _j({'ok': true, 'valid': true, 'e164': '+94771234567', 'whatsapp': {'onWa': true, 'business': false}});
  if (p == '/api/chat/invite') {
    final b = jsonDecode(r.body) as Map;
    return _j(b['join'] == true ? {'ok': true, 'jid': '120363000000000066@g.us', 'name': 'Zonara users'} : {'ok': true, 'jid': '', 'name': 'Zonara users', 'size': 212, 'about': 'Help, news and new things of the app', 'ask': false, 'pic': ''});
  }
  if (p == '/api/chat/link') return _j({'ok': true, 't': 'Zonara', 'd': 'Free songs', 'pic': ''});
  if (p == '/api/chat' && r.url.queryParameters['jid']!.contains('66@')) {
    return _j({'ok': true, 'rev': 'lk', 'same': r.url.queryParameters['rev'] == 'lk', 'msgs': [
      {'id': 'l1', 'kind': 'text', 'text': 'Get it here https://zanebot.online/', 'fromMe': false, 'at': now - 60000, 'lp': {'u': 'https://zanebot.online/', 't': 'Zonara: free songs, WhatsApp bot and more', 'd': 'One app for songs, chats and downloads', 'p': 2}},
      {'id': 'l2', 'kind': 'text', 'text': 'https://youtu.be/abc', 'fromMe': true, 'st': 4, 'at': now - 50000, 'lp': {'u': 'https://youtu.be/abc', 't': 'Noyanu Hitha Ma', 'p': 1}},
      {'id': 'l3', 'kind': 'text', 'text': 'https://chat.whatsapp.com/AbCdEf1234567890123456', 'fromMe': false, 'at': now - 40000},
      {'id': 'l4', 'kind': 'text', 'text': 'Call *077 123 4567* today', 'fromMe': false, 'at': now - 30000},
    ]});
  }
  if (p == '/api/chat' && r.url.queryParameters['jid']!.contains('00@')) {
    return _j({'ok': true, 'rev': 'c1', 'same': r.url.queryParameters['rev'] == 'c1', 'msgs': [
      {'id': 'v', 'kind': 'video', 'text': 'x', 'caption': 'Beach', 'fromMe': false, 'at': now - 60000, 'secs': 34, 'w': 1280, 'h': 720, 'th': true},
      {'id': 'd', 'kind': 'document', 'text': 'x', 'caption': '', 'fromMe': true, 'st': 4, 'at': now - 50000, 'file': 'Invoice December 2026.pdf', 'size': 1258291, 'pages': 4, 'mime': 'application/pdf'},
      {'id': 'l', 'kind': 'location', 'text': 'x', 'caption': '', 'fromMe': false, 'at': now - 40000, 'loc': {'la': 6.92712, 'lo': 79.84431, 'n': 'Galle Face Green', 'a': 'Colombo 03'}},
      {'id': 'c', 'kind': 'contact', 'text': 'x', 'caption': '', 'fromMe': true, 'st': 3, 'at': now - 30000, 'ct': [{'n': 'Amal Perera', 'p': '94771234567'}]},
      {'id': 'stk', 'kind': 'sticker', 'text': 'x', 'caption': '', 'fromMe': true, 'st': 3, 'at': now - 20000, 'snd': 3},
    ]});
  }
  if (p == '/api/chat' && r.url.queryParameters['jid']!.contains('01@')) {
    final q = r.url.queryParameters, rev = q['rev'];
    if (rev != null) debugPrint('CHAT-LIVE rev=$rev wait=${q['wait']}');
    if (rev == 'r2') return _j({'ok': true, 'same': true, 'rev': 'r2'});
    return _j({'ok': true, 'rev': rev == null ? 'r1' : 'r2', 'msgs': [{'id': 'm', 'kind': 'text', 'text': 'Hi', 'fromMe': true, 'st': rev == null ? 2 : 4, 'at': now - 5000}]});
  }
  if (p == '/api/chat/tr') {
    final b = jsonDecode(r.body) as Map;
    _trAsk.add(b);
    if (_trDown) return http.Response('{}', 502);
    return _j({'ok': true, 'list': [for (final x in b['texts'] as List) b['out'] == true ? {'text': 'Can you pay the salary in two days?', 'read': 'salary එක දවස් දෙකකින් දෙන්න පුළුවන්ද', 'pairs': [['eka', 'එක'], ['dawas', 'දවස්'], ['dekakin', 'දෙකකින්'], ['denna', 'දෙන්න'], ['puluwanda', 'පුළුවන්ද']]} : {'text': '$x'.startsWith('Can you') ? 'හෙට උදේ 7ට වැඩට එන්න පුළුවන්ද?' : ''}]});
  }
  if (p == '/api/status/like') {
    _trAsk.add({'like': jsonDecode(r.body)});
    return _j({'ok': true});
  }
  if (p == '/api/chat/forward') { _fwd = jsonDecode(r.body) as Map; return _j({'ok': true, 'sent': 1, 'of': 1}); }
  if (p == '/api/chat/send') _trAsk.add({'sent': (jsonDecode(r.body) as Map)['text']});
  if (p == '/api/chat' && r.url.queryParameters['jid']!.contains('05@')) return _j({'ok': true, 'msgs': [{'id': 'a', 'kind': 'text', 'text': 'Can you come to work at 7 tomorrow?', 'fromMe': false, 'at': 1}, {'id': 'b', 'kind': 'text', 'text': 'ඔව්', 'fromMe': true, 'at': 2}]});
  if (p == '/api/chat') {
    return _j({'ok': true, 'msgs': [
      {'id': '1', 'kind': 'text', 'text': 'කෝ මචං උඹ?', 'fromMe': false, 'at': 1}, {'id': '2', 'kind': 'text', 'text': 'එන ගමන්, විනාඩි 5යි', 'fromMe': true, 'at': 2},
      {'id': '3', 'kind': 'text', 'text': 'පැයකට කලිනුත් ඕකම කිව්වා 😒', 'fromMe': false, 'at': 3}, {'id': '4', 'kind': 'image', 'caption': '', 'fromMe': true, 'at': 4},
    ]});
  }
  if (p == '/api/promo/offer') { _claimed = true; return _j({'ok': true, 'code': 'NEWYEAR', 'percent': 20, 'until': now + 5 * 86400000}); }
  if (p == '/api/account/exists') return _j({'ok': true, 'exists': r.body.contains('kasun'), 'google': false});
  if (p == '/api/support/new') { return _j({'ok': true, 'thread': {'id': 'r1', 'no': '482915', 'type': 'report', 'subject': 'Bot not working', 'status': 'open', 'updated': now, 'messages': [{'from': 'user', 'text': 'Song & video stops', 'at': now}]}}); }
  if (p == '/api/support/send') { _sent++; return http.Response(jsonEncode({'error': 'x', 'message': 'No line'}), 500); }
  if (p == '/api/pay/info' && _rich) {
    Map o(String id, String n, int d, int a, [List<String>? f]) => {'id': id, 'name': n, 'days': d, 'price': 'Rs. $a', 'amount': a, 'tier': 'pro', if (f != null) 'feats': f};
    final wa = ['wa', ...proKnown];
    return _j({'offers': [o('a', 'Weekly', 7, 150, wa), o('b', 'Monthly', 30, 350, wa), o('c', '3 months', 90, 900, wa), o('t', 'Monthly', 30, 300, ['tg']), o('d', 'Weekly', 7, 220), o('e', 'Monthly', 30, 500), o('f', '3 months', 90, 1300)], 'methods': _richWays, 'bank': {}});
  }
  if (p == '/api/pay/info') {
    if (_kinds3) return _j({'offers': [{'id': 'k1', 'name': 'WhatsApp', 'days': 30, 'price': 'Rs. 350', 'amount': 350, 'tier': 'pro', 'feats': ['wa', 'chats', 'busy']}, {'id': 'k2', 'name': 'Telegram', 'days': 30, 'price': 'Rs. 300', 'amount': 300, 'tier': 'pro', 'feats': ['tg']}, {'id': 'k3', 'name': 'Everything', 'days': 30, 'price': 'Rs. 500', 'amount': 500, 'tier': 'premium'}], 'methods': [], 'bank': {}});
    return _j({'offers': [{'id': 'd1', 'name': 'DAILY', 'days': 1, 'price': 'Rs. 50', 'amount': 50, 'tier': 'pro', 'maxDays': 6}, {'id': 'w1', 'name': 'WEEKLY', 'days': 7, 'price': 'Rs. 350', 'amount': 350, 'tier': 'pro', 'maxDays': 29}, {'id': 'o1', 'name': 'MONTHLY', 'days': 30, 'price': 'Rs. 500', 'amount': 500, 'tier': 'pro', 'maxDays': 90}], 'bank': {}, 'methods': [
      if (_ways) {'id': 'bank', 'name': 'Bank transfer', 'kind': 'bank', 'needSlip': true, 'fields': [{'label': 'Name', 'value': 'Shamzzz'}, {'label': 'Account number', 'value': '0012 3456 789'}, {'label': 'Bank', 'value': 'BOC'}]},
      if (_ways) {'id': 'ez', 'name': 'eZ Cash', 'kind': 'wallet', 'needSlip': false, 'note': 'Write your email as the reason', 'fields': [{'label': 'Number', 'value': '077 123 4567'}]},
    ], if (_ways && !_claimed) 'promoOffer': {'code': 'NEWYEAR', 'title': 'New year offer', 'percent': 20, 'until': 0}, if (_code) 'promo': {'code': 'KASUN10', 'percent': 10, 'until': now + 7 * 86400000, 'pending': false}});
  }
  if (p.startsWith('/api/friends/') || p.startsWith('/api/music/')) return _social(r, now);
  if (p == '/api/links') return _j({'ok': true, 'links': [{'kind': 'email', 'url': 'mailto:help@example.com'}, {'kind': 'whatsapp', 'url': 'https://whatsapp.com/channel/x'}, {'kind': 'youtube', 'url': 'https://youtube.com/@x'}, {'kind': 'facebook', 'url': 'https://facebook.com/x'}, {'kind': 'tiktok', 'url': 'https://tiktok.com/@x'}, {'kind': 'web', 'url': 'https://zanebot.online/'}]});
  if (p == '/api/pair/cancel') return _linkedNow ? http.Response(jsonEncode({'error': 'linked', 'message': 'x'}), 409) : _j({'ok': true});
  if (p == '/api/support/list') return _j({'threads': []});
  if (p == '/api/support/thread' && _help == 'line') {
    return _j({'thread': {'id': 'x', 'type': 'help', 'subject': 'Help', 'status': 'open', 'ai': true, 'queue': {'n': 3, 'here': false}, 'messages': [
      {'from': 'user', 'at': now - 90000, 'text': 'bot එක link වෙන්නේ නෑ'},
      {'from': 'admin', 'ai': true, 'at': now - 80000, 'text': 'මෙහෙම කරලා බලන්න:\n1. WhatsApp එකේ Linked devices අරින්න.\n2. පරණ Zanebot එක අයින් කරන්න.\n3. අලුත් code එකක් ගන්න.'},
      {'from': 'user', 'at': now - 70000, 'text': 'agent කෙනෙක් ඕන'},
      {'from': 'admin', 'ai': true, 'at': now - 60000, 'text': 'හරි, ඔයා ඉන්නේ 3 වෙනියට. ආපු ගමන් මෙතනින්ම කතා කරනවා.'},
    ]}});
  }
  if (p == '/api/support/thread' && _help == 'live') {
    return _j({'thread': {'id': 'x', 'type': 'help', 'subject': 'Help', 'status': 'open', 'ai': false, 'live': true, 'typing': true, 'messages': [
      {'from': 'admin', 'ai': true, 'joined': true, 'at': now - 90000, 'text': 'x'}, {'from': 'admin', 'at': now - 80000, 'text': 'ආයුබෝවන්! මොකක්ද වුණේ?'}, {'from': 'user', 'at': now - 70000, 'text': 'වැරදි package එකක් ගත්තා'},
      {'from': 'admin', 'at': now - 60000, 'text': '🎤 Voice message (0:12). Update Zonara to hear it.', 'snd': 'voice-1.m4a', 'secs': 12, 'agent': {'id': 'h1', 'name': 'Nimali'}}, {'from': 'admin', 'at': now - 50000, 'text': '▶ How to link a bot', 'vid': {'id': 'v1', 'title': 'How to link a bot', 'cover': 'https://x.invalid/c.jpg'}, 'agent': {'id': 'h1', 'name': 'Nimali'}},
    ]}});
  }
  if (p == '/api/support/thread') {
    return _j({'thread': {'id': 'x', 'type': 'help', 'subject': 'Help', 'status': 'open', 'ai': true, 'messages': [
      {'from': 'admin', 'ai': true, 'at': now - 90000, 'text': 'ආයුබෝවන්! මම Zanebot AI සහායකයා. මෙතනම පිළිතුරු දෙන්නම්.'},
      {'from': 'user', 'at': now - 80000, 'text': 'මගේ බොට් එක සම්බන්ධ වෙන්නේ නැහැ'},
      {'from': 'admin', 'ai': true, 'at': now - 70000, 'text': '1. Bots ටැබ් එකට ගිහින් අංකය දාන්න.\n2. WhatsApp එකේ Linked devices අරින්න.\n3. කේතය ගහන්න.'},
      {'from': 'user', 'at': now - 5000, 'text': 'හරි, තව එකක් අහන්න තියෙනවා'},
    ]}});
  }
  return _j({'ok': true});
});

bool _managing = false;
String _help = '';
final _trAsk = <Map>[];
bool _trDown = false, _likes = false;
String _tgIn = '';
final _tgSaid = <String, dynamic>{};
/// Everything as usual, and the newest version is [code].
class _Newest extends http.BaseClient {
  final int Function() code;
  _Newest(this.code);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async => r.url.path.contains('app-update')
      ? http.StreamedResponse(Stream.value(utf8.encode(jsonEncode({'code': code(), 'name': '1.5.4', 'notes': '', 'force': false, 'min': 0, 'size': 24624240, 'url': 'https://worker.test/apk'}))), 200)
      : _mock.send(r);
}

const _richWays = [
  {'id': 'bank', 'name': 'Bank transfer', 'kind': 'bank', 'needSlip': true, 'fields': [{'label': 'Name', 'value': 'Example name'}, {'label': 'Account number', 'value': '0000 0000 000'}, {'label': 'Bank', 'value': 'Example bank'}]},
  {'id': 'ez', 'name': 'eZ Cash', 'kind': 'wallet', 'needSlip': false, 'fields': [{'label': 'Number', 'value': '077 000 0000'}]},
];
bool _onePack = false, _rich = false, _kinds3 = false, _ways = false, _claimed = false;
int _sent = 0;
const _known = ['schedule', 'replies', 'vcall', 'auto', 'numcheck']; // the risk popups that were answered
Future<void> _start(WidgetTester t, {bool login = true}) async {
  _size(t);
  SharedPreferences.setMockInitialValues(login ? {for (final k in _known) '${k}Risk': true, 'accountToken': 'x', 'accountEmail': 'nimal@gmail.com', 'accountProvider': 'google'} : {});
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => Directory.systemTemp.path);
  m.setMockMethodCallHandler(const MethodChannel('vidro/native'), (c) async => switch (c.method) { 'versionCode' => 14, 'verify' => true, 'isOnline' => true, 'iosSign' => <String, String>{}, _ => 'phone-123456' });
  Music.I.test([]);
  for (final n in ['zane/music', 'zane/music/events', 'zane/media', 'ms/update', 'zane/running', 'plugins.flutter.io/google_sign_in']) {
    m.setMockMethodCallHandler(MethodChannel(n), (c) async => null);
  }
  m.setMockMethodCallHandler(const MethodChannel('zane/game'), (c) async => switch (c.method) {
        'view' => {'temp': 36.4, 'battery': 82, 'free': 3170, 'total': 7600, 'overlay': _gameOver, 'shizuku': _gameShell, 'connected': _gameShell == 'ready', 'sdk': 34, 'dev': _gameDev > 0, 'wireless': _gameDev > 1, 'wifi': _gameWifi, 'vpn': !_gameWifi, 'brand': _gameBrand, 'on': '', 'sessions': jsonEncode([{'name': 'Free Fire', 'ms': 5040000, 'battery': 21, 'temps': [34, 35, 36.2, 37, 38.1, 39, 40.2, 41, 42.4, 43.6, 43.1, 41.8, 40.9], 'top': 43.6, 'ping': 52, 'fps': 58, 'nets': [for (var i = 0; i < 40; i++) i == 23 ? -1 : 44 + (i * 37 % 29) + (i == 22 || i == 24 ? 150 : 0)], 'lost': 2, 'jitter': 9, 'stuck': 1, 'videos': 2}]),
          'set': {'stats': true, 'heat': true, 'heatAt': 43, 'rest': 0, 'cross': false, 'crossStyle': 0, 'crossColor': 0, 'crossSize': 50, 'zoom': 2, 'silence': false, 'quality': 1}},
        'ping' => 48,
        'stay' => ['a.b'],
        'games' => <Map>[{'id': 'a.b', 'name': 'Free Fire'}, {'id': 'c.d', 'name': 'PUBG MOBILE'}],
        _ => (() { _gameDid.add('${c.method} ${c.arguments ?? ''}'); return true; })(),
      });
  m.setMockMethodCallHandler(const MethodChannel('zane/steady'), (c) async {
    if (c.method == 'set') {
      for (final e in (c.arguments as Map).entries) {
        _steadySet['${e.key}'] = e.value;
      }
      return true;
    }
    if (c.method == 'games') return <Map>[{'id': 'a.b', 'name': 'Free Fire'}, {'id': 'c.d', 'name': 'PUBG MOBILE'}];
    if (c.method != 'view') { _steadyDid.add(c.method); return true; }
    return {..._steady, 'pings': [for (var i = 0; i < 34; i++) i == 21 ? -1 : 38 + (i * 37) % 60], 'log': [for (var i = 0; i < 20; i++) {'at': 1767180000000 - i * 5000, 't': i == 4 ? 'stuck' : '${40 + i} ms'}],
      'days': [{'d': '2026-12-30', 'stuck': 4, 'self': 1, 'fixed': 3, 'sum': 9000, 'n': 200}, {'d': '2026-12-31', 'stuck': 2, 'self': 1, 'fixed': 1, 'sum': 5200, 'n': 110}]};
  });
  m.setMockMethodCallHandler(const MethodChannel('zane/media'), (c) async => switch (c.method) {
        'thumb' => '${(c.arguments as Map)['uri']}'.endsWith('gone') ? null : File('tools/preview/pics/box_wa.png').readAsBytesSync(),
        'galleryAsk' => true,
        'awake' => _sleepy ? {'battery': true, 'start': true} : null,
        'galleryList' => ['1', '2', '3', '4', '5', '6', '7'],
        'galleryThumb' || 'galleryPhoto' => File('tools/preview/pics/box_wa.png').readAsBytesSync(),
        _ => null,
      });
  await Lang.I.init();
  await t.runAsync(() => ThemeCtl.I.init()); // the soft picture is made outside the pretend clock
  await AccountApi.I.init();
  await BotApi.I.init();
  Social.I.me = null;
}

Widget _app(Widget w) => MaterialApp(debugShowCheckedModeBanner: false, theme: _roboto(appTheme()), builder: (c, child) => Smaller(child: SnowLayer(child: child!)), home: Backdrop(child: w));

Map? _poll;
final _votes = <Map>[];
final _v2rayMade = <Map>[];
Map? _v2rayAfterMake;
final _now2 = DateTime.now().millisecondsSinceEpoch;
Map<String, Object?> _v2ray = {'ok': true, 'on': false};
const _v2rayConnected = {'ok': true, 'on': true, 'config': 'vless://11111111-2222-3333-4444-555555555555@vpn.example.com:443?encryption=none&security=tls&type=ws&host=vpn.example.com&path=%2F&sni=vpn.example.com#Nimal', 'protocol': 'vless', 'name': 'Nimal', 'package': 'zoom', 'sim': 'mobitel', 'usedBytes': 7730941132, 'cap': 21474836480, 'off': false, 'pro': false, 'free': {'gb': 20, 'days': 14}, 'proPlan': {'gb': 100, 'days': 30}};
const _v2rayUsedUp = {'ok': true, 'on': true, 'config': null, 'off': true, 'offWhy': 'data', 'name': 'Nimal', 'package': 'normal', 'usedBytes': 21474836480, 'cap': 21474836480, 'pro': false, 'free': {'gb': 20, 'days': 14}, 'proPlan': {'gb': 100, 'days': 30}};
const _pollNow = {'id': 'p1', 'q': 'What should come next?', 'other': true, 'options': [{'k': 'o0', 'icon': 'vpn', 'text': 'V2Ray', 'sub': 'Your own fast VPN'}, {'k': 'o1', 'icon': 'theme', 'text': 'New themes', 'sub': ''}, {'k': 'o2', 'icon': 'chat', 'text': 'More for chats', 'sub': ''}]};
bool _gameWifi = true;
String _gameBrand = 'google';
Map<String, Object?> _steady = {'on': false, 'state': 'off', 'ping': -1, 'speed': 5, 'auto': false, 'screen': false, 'address': '', 'touch': false, 'tile': false, 'sdk': 34};
final _steadySet = <String, Object?>{}, _steadyDid = <String>[];
List<Song> songsNow() => MusicApi.songsIn(jsonDecode(File('tools/preview/music/s_song.json').readAsStringSync()));
Map _ran = const {};
Map<String, Object?>? _note;

Future<List<Song>> _none() => MusicApi.songs('x');

void main() {
  setUpAll(_fonts);
  void shot(String name, Widget Function() page, {bool login = true, Future<void> Function(WidgetTester)? then}) => testWidgets(name, (t) => http.runWithClient(() async {
        final old = FlutterError.onError;
        FlutterError.onError = (d) => debugPrint('PAGE-ERROR $name ${d.exceptionAsString().split('\n').first}');
        try {
          await _start(t, login: login);
          await t.pumpWidget(_app(page()));
          await t.runAsync(() async {
            final e = t.element(find.byType(MaterialApp));
            for (final a in const ['assets/google.png']) {
              await precacheImage(AssetImage(a), e);
            }
          });
          await _wait(t);
          if (then != null) await then(t);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 32));
        } finally {
          FlutterError.onError = old;
        }
      }, () => _mock));

  // the first one with photos: the photo store lives in the test that uses it first
  shot('9_chats', () => const ChatsPage(), then: (t) async {
    int shown() => find.byType(RawImage).evaluate().where((e) => (e.widget as RawImage).image != null && (e.widget as RawImage).image!.width != 48).length; // 48 = the soft picture behind the page
    for (var i = 0; i < 150 && shown() == 0; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 16));
    }
    debugPrint('PHOTO-SHOWN ${shown()}');
    await t.pump(const Duration(seconds: 11)); // the photo store tidies up after 10 seconds
    expect(shown(), 1); // Kasun has a photo; the two others are blocked / have none: a letter
  });
  shot('1_login', () => AuthScreen(onDone: () {}), login: false);
  const w1 = LoginWait(poll: 'x', byEmail: false, left: 172, email: 'ni••••@gmail.com'), w2 = LoginWait(poll: 'x', byEmail: true, left: 871, againIn: 34, email: 'ni••••@gmail.com');
  shot('L1_wait', () => LoginWaitScreen(wait: w1, onDone: () {}), login: false, then: (t) async {
    expect(t.getCenter(find.byType(IconBubble)).dx, closeTo(195, 1)); // in the middle of the 390 wide page
  });
  shot('L2_email', () => LoginWaitScreen(wait: w2, onDone: () {}), login: false, then: (t) async {
    expect(t.getCenter(find.byType(IconBubble)).dx, closeTo(195, 1)); // in the middle of the 390 wide page
  });
  shot('L3_paused', () => BlockedScreen(kind: BlockKind.stopped, message: 'Zanebot is being updated. Back in 20 minutes.', onRetry: () {}));
  shot('L4_note', () {
    loginNote = 'You were logged out: this account is in use on another device.';
    return AuthScreen(onDone: () {});
  }, login: false);
  shot('L5_ask', () => const Scaffold(body: HomeScreen()), then: (t) async {
    _answered = '';
    _ask = {'id': 'q1', 'label': 'Galaxy A54'};
    LoginAsks.I.start(t.state<NavigatorState>(find.byType(Navigator).first));
    await _wait(t, 4);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Galaxy A54'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/L5_ask_first.png'));
    await t.tap(find.text('?'));
    await _wait(t, 3);
    expect(find.text('If you accept, you are logged out here.'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/L6_ask_why.png'));
    // the other device gave up: the window goes away by itself
    _ask = null;
    await LoginAsks.I.look();
    await _wait(t, 3);
    expect(find.text('Accept'), findsNothing);
    // decline: nothing changes here
    _ask = {'id': 'q2', 'label': 'Chrome · Windows'};
    await LoginAsks.I.look();
    await _wait(t, 3);
    await t.tap(find.text('Decline'));
    await _wait(t, 3);
    expect(_answered, 'false');
    expect(AccountApi.I.loggedIn, true);
    // accept: this phone is logged out and says why
    _ask = {'id': 'q3', 'label': 'iPhone'};
    await LoginAsks.I.look();
    await _wait(t, 3);
    await t.tap(find.text('Accept'));
    await _wait(t, 16); // the phone looks again after 1.4 seconds
    expect(_answered, 'true');
    expect(AccountApi.I.loggedIn, false);
    expect(loginNote.isNotEmpty, true);
    LoginAsks.I.stop();
    loginNote = '';
    debugPrint('ASK-FLOW ok');
  });
  shot('L7_in', () => const Scaffold(body: Text('start')), login: false, then: (t) async {
    _answered = '';
    _waits = 0;
    LoginWait? w;
    try {
      await AccountApi.I.loginWithGoogle('t');
    } on LoginWait catch (e) {
      w = e;
    }
    expect(w?.byEmail, false);
    expect(AccountApi.I.loggedIn, false);
    expect(AccountApi.I.openWait?.poll, 'p' * 64);
    var done = false;
    t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => LoginWaitScreen(wait: w!, onDone: () => done = true)));
    await _wait(t, 16);
    expect(find.text('Check your email'), findsOneWidget);
    await _wait(t, 16);
    expect(done, true);
    expect(AccountApi.I.loggedIn, true);
    expect(AccountApi.I.openWait, isNull);
    debugPrint('WAIT-FLOW ok');
  });
  shot('2_settings', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    expect(BotApi.I.number, '94711234567');
    expect(ThemeCtl.I.dark, true); // black until somebody chooses the light one
    expect(find.textContaining('@gmail'), findsOneWidget); // the email of the account stands under the name
  });
  shot('3_logout', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await t.ensureVisible(find.text('Log out').first);
    await _wait(t, 2);
    await t.tap(find.text('Log out').first);
    await _wait(t, 3);
  });
  shot('gm_howto', () { _how = [{'id': 'a', 'title': 'Other', 'text': '', 'w': 9, 'h': 16, 'secs': 30, 'cover': 'x', 'files': []}, {'id': 'b', 'title': 'Game Mode', 'text': '', 'game': true, 'w': 9, 'h': 16, 'secs': 90, 'cover': 'x', 'files': []}]; return const GamePage(); }, then: (t) async {
    addTearDown(() => _how = null);
    await _wait(t, 4);
    expect(find.text('How to use'), findsOneWidget);
  });
  shot('gm_home', () => const GamePage(), then: (t) async {
    await _wait(t, 8);
    expect(find.text('36°'), findsOneWidget);
    await t.tap(find.text('Play').first);
    await _wait(t, 4);
    expect(_gameDid.join('|'), contains('play {id: a.b}'));
  });
  shot('gm_overlay', () { _gameOver = false; return const GamePage(); }, then: (t) async {
    addTearDown(() => _gameOver = true);
    await _wait(t, 8);
    await t.tap(find.text('Play').first);
    await _wait(t, 8);
    await t.tap(find.text('Open settings'));
    await _wait(t, 4);
    expect(_gameDid.join('|'), contains('open {what: overlay}'));
  });
  for (final k in ['macro', 'cross', 'heat', 'zoom', 'record']) {
    shot('gm_tool_$k', () => const GameTools(shizuku: false, set: {'stats': true, 'heat': true, 'heatAt': 43, 'crossStyle': 0, 'crossColor': 0, 'crossSize': 50, 'zoom': 2, 'quality': 1}), then: (t) async {
      await _wait(t, 4);
      await t.ensureVisible(find.byKey(ValueKey('tool-$k')));
      await _wait(t, 2);
      await t.tap(find.byKey(ValueKey('tool-$k')));
      await _wait(t, 26);
      if (k == 'macro') expect(find.text('Set up Shizuku first'), findsOneWidget);
      if (k == 'heat') {
        await t.tap(find.text('45°'));
        await _wait(t, 2);
        expect(_gameDid.join('|'), contains('set {heatAt: 45}'));
      }
    });
  }
  shot('gm_tools', () => const GameTools(shizuku: true, set: {}), then: (t) async => _wait(t, 4));
  for (final (i, n) in [(0, 'none'), (1, 'stopped'), (2, 'stopped'), (3, 'stopped'), (4, 'ask'), (5, 'ready')]) {
    shot('gm_guide$i', () { _gameShell = n; _gameDev = i - 1; return const GameAccessPage(); }, then: (t) async {
      addTearDown(() { _gameShell = 'none'; _gameDev = 0; });
      await _wait(t, 24);
      expect(find.text(const ['Open Play Store', 'Open About phone', 'Open settings', 'Open Shizuku', 'Allow', 'Done'][i]), findsOneWidget);
    });
  }
  // Wireless debugging that does not stay on: the page says why, and a phone that does not tell can go on
  shot('gm_nowifi', () { _gameShell = 'stopped'; _gameDev = 1; _gameWifi = false; _gameBrand = 'samsung'; return const GameAccessPage(); }, then: (t) async {
    addTearDown(() { _gameShell = 'none'; _gameDev = 0; _gameWifi = true; _gameBrand = 'google'; });
    await _wait(t, 24);
    expect(find.text('Connect to Wi-Fi'), findsOneWidget);
    expect(find.text('Open Security'), findsOneWidget);
  });
  shot('gm_said', () { _gameShell = 'stopped'; _gameDev = 0; return const GameAccessPage(); }, then: (t) async {
    addTearDown(() { _gameShell = 'none'; _gameDev = 0; });
    for (var n = 0; n < 2; n++) {
      await _wait(t, 12);
      await t.ensureVisible(find.text('It is already on'));
      await _wait(t, 3);
      await t.tap(find.text('It is already on'));
    }
    await _wait(t, 12);
    expect(find.text('Open Wireless debugging'), findsOneWidget);
  });
  // the admin's list: a Pro tool asks for Pro, one that is off is not there
  shot('gm_rules', () { GameMode.take({'on': true, 'tools': {'macro': 'off', 'data': 'pro', 'wifi': 'free'}}); return const GameTools(shizuku: true, set: {}); }, then: (t) async {
    addTearDown(() => GameMode.take({'on': true, 'tools': {'data': 'pro', 'wifi': 'pro', 'stuck': 'pro'}}));
    await _wait(t, 4);
    expect(find.byKey(const ValueKey('tool-macro')), findsNothing);
    await t.ensureVisible(find.byKey(const ValueKey('tool-data')));
    await _wait(t, 3);
    await t.tap(find.byKey(const ValueKey('tool-data')));
    await _wait(t, 10);
    expect(find.text('Get Pro'), findsOneWidget);
  });
  shot('gm_net', () => const GameTools(shizuku: true, set: {'steady': true}), then: (t) async {
    await _wait(t, 4);
    await t.tap(find.byKey(const ValueKey('tool-net')));
    await _wait(t, 10);
    _gameDid.clear();
    await t.tap(find.text('Off'));
    await _wait(t, 2);
    expect(_gameDid.join('|'), contains('set {steady: false}'));
  });
  shot('gm_stay', () => const GameStay(), then: (t) async {
    await _wait(t, 4);
    expect(find.text('PUBG MOBILE'), findsOneWidget);
  });
  shot('gm_report', () => const GamePage(), then: (t) async {
    await _wait(t, 8);
    await t.ensureVisible(find.text('1 h 24 min'));
    await _wait(t, 2);
    await t.tap(find.text('1 h 24 min'));
    await _wait(t, 10);
    expect(find.text('21%'), findsOneWidget);
  });
  shot('gm_aim', () => const AimPage(track: false), then: (t) async {
    await _wait(t, 3);
    await t.tap(find.text('Start'));
    await _wait(t, 3);
    await t.tapAt(t.getCenter(find.byType(Listener).last));
    await _wait(t, 3);
  });
  shot('gm_touch', () => const TouchTest(), then: (t) async {
    final g = await t.startGesture(const Offset(40, 100));
    for (var i = 0; i < 20; i++) {
      await g.moveBy(const Offset(14, 9));
    }
    await g.up();
    await _wait(t, 3);
    expect(find.textContaining('Fingers at once: 1'), findsOneWidget);
  });
  shot('pf_page', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await _wait(t, 4);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pf_set.png'));
    await t.tap(find.byKey(const ValueKey('pf-edit')));
    await _wait(t, 8);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Change username'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
  });
  shot('pf_name', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await _wait(t, 4);
    await t.tap(find.byKey(const ValueKey('pf-edit')));
    await _wait(t, 8);
    await t.tap(find.byKey(const ValueKey('pf-name')));
    await _wait(t, 6);
    await t.enterText(find.byKey(const ValueKey('pf-field')), 'kasun');
    await _wait(t, 8);
    expect(find.text('@kasun_lk'), findsOneWidget); // taken: other names
    await t.enterText(find.byKey(const ValueKey('pf-field')), 'shamar_lk');
    await _wait(t, 8);
    expect(find.text('You can change it once in 7 days.'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pf_free.png'));
    await t.tap(find.byKey(const ValueKey('pf-save')));
    await _wait(t, 8);
    expect(find.byKey(const ValueKey('pf-field')), findsNothing);
  });
  shot('pf_locked', () { _nameNext = DateTime.now().millisecondsSinceEpoch + 5 * 86400000 - 60000; return const Scaffold(body: SettingsScreen()); }, then: (t) async {
    addTearDown(() => _nameNext = 0);
    await _wait(t, 4);
    await t.tap(find.byKey(const ValueKey('pf-edit')));
    await _wait(t, 8);
    expect(find.text('You can change it again in 5 days'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pf_lockrow.png'));
    await t.tap(find.byKey(const ValueKey('pf-name')));
    await _wait(t, 6);
    expect(find.byKey(const ValueKey('pf-field')), findsNothing);
  });
  shot('pf_ways', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await _wait(t, 4);
    await t.tap(find.byKey(const ValueKey('pf-edit')));
    await _wait(t, 8);
    await t.tap(find.byKey(const ValueKey('pf-photo')));
    await _wait(t, 6);
    expect(find.byKey(const ValueKey('pf-way-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pf-way-2')), findsOneWidget);
  });
  shot('pf_crop', () => RoundCrop(File('tools/preview/pics/note_wide.jpg').readAsBytesSync()), then: (t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await _wait(t, 6);
    await t.tap(find.byIcon(Icons.rotate_right_rounded));
    await _wait(t, 4);
    await t.tap(find.byIcon(Icons.rotate_right_rounded));
    await _wait(t, 4);
    expect(find.byType(RawImage), findsWidgets);
  });
  shot('7_delete', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await t.tap(find.byKey(const ValueKey('pf-edit')));
    await _wait(t, 8);
    await t.ensureVisible(find.text('Delete account').first);
    await _wait(t, 2);
    await t.tap(find.text('Delete account').first);
    await _wait(t, 3);
  });
  shot('B1_full', () {
    _full = true;
    _loggedOut = true;
    return const Scaffold(body: HomeScreen());
  }, then: (t) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/B1_full_first.png'));
    await t.tap(find.text('WhatsApp').last);
    await _wait(t, 3);
    expect(find.text('Not available right now.'), findsOneWidget);
    _full = false;
    _loggedOut = false;
    debugPrint('FULL-FLOW ok');
  });
  shot('9_code', () => const Scaffold(body: HomeScreen()), then: (t) async {
    await BotApi.I.saveLogin('94711234567', 't');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: HomeScreen(key: ValueKey('b')))));
    await _wait(t, 20);
    expect(find.bySemanticsLabel('K7QM-4XRD'), findsOneWidget);
  });
  shot('c1_contact', () => const ContactScreen(), then: (t) async {
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('help@example.com'), findsNothing); // the email is not shown
    expect(find.text('Hi! How can we help?'), findsOneWidget);
    expect(find.text('Report a problem'), findsNothing); // told in the chat, the AI passes it on
    expect(find.text('My messages'), findsOneWidget);
    await _wait(t, 3);
  });
  shot('c2_new_chat', () => const HelpChatScreen(), then: (t) async {
    expect(find.text('How can I help?'), findsOneWidget);
    expect(find.text('Talk to a person'), findsNothing);
  });
  shot('c3_edit', () => const Scaffold(body: HomeScreen()), then: (t) async {
    await BotApi.I.saveLogin('94711234567', 't');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: HomeScreen(key: ValueKey('e')))));
    await _wait(t, 20);
    _linkedNow = true;   // linked just before the tap: nothing may be thrown away
    await t.tap(find.text('Edit'));
    await _wait(t, 2);
    expect(BotApi.I.linked, true);
    _linkedNow = false;
    await t.pump(const Duration(seconds: 5));
  });
  shot('c4_edited', () => const Scaffold(body: HomeScreen()), then: (t) async {
    await BotApi.I.saveLogin('94711234567', 't');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: HomeScreen(key: ValueKey('f')))));
    await _wait(t, 20);
    await t.tap(find.text('Edit'));
    await _wait(t, 4);
    expect(BotApi.I.linked, false);
    expect(find.text('94711234567'), findsOneWidget);
  });
  shot('zc6_box', () { _loggedOut = true; return const Scaffold(body: HomeScreen()); }, then: (t) async {
    expect(find.text('Zen Chat'), findsNothing);
    expect(find.text('Music'), findsOneWidget);
    _loggedOut = false;
  });
  shot('zd4_search', () => const ChatsPage(), then: (t) async {
    await t.tap(find.byTooltip('Search'));
    await _wait(t, 6);
    // letter by letter: the box must keep the keyboard, and the chats are there with the first letter
    final box = t.state<EditableTextState>(find.byType(EditableText));
    for (final w in ['n', 'ni', 'nim', 'nima', 'nimal']) {
      t.testTextInput.updateEditingValue(TextEditingValue(text: w, selection: TextSelection.collapsed(offset: w.length)));
      await t.pump(const Duration(milliseconds: 120));
      expect(t.state<EditableTextState>(find.byType(EditableText)), same(box));
      expect(box.widget.focusNode.hasFocus, true);
      expect(find.textContaining('Nimali', findRichText: true), findsWidgets);
    }
    await _wait(t, 8);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/zd4_results.png'));
    expect(find.text('Nimal Perera', findRichText: true), findsOneWidget);
    await t.tap(find.textContaining('I met', findRichText: true));
    await _wait(t, 14);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('Hi'), findsOneWidget);
  });
  shot('zd5_commands', () { _managing = true; return const CmdPage(); }, then: (t) async {
    addTearDown(() => _managing = false);
    await _wait(t, 6);
    expect(find.text('YouTube Music'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/zd5_list.png'));
    await t.tap(find.text('.joke / .quote / .fact'));
    await _wait(t, 10);
    await t.tap(find.text('quote'));
    await _wait(t, 3);
    expect(find.text('.quote'), findsOneWidget);
    await t.tap(find.text('Kasun'));
    await t.tap(find.text('Nimali'));
    await _wait(t, 3);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/zd5_who.png'));
    await t.tap(find.text('Run'));
    await _wait(t, 3);
    expect(_ran['text'], '.quote');
    expect(_ran['to'], ['94770000000@s.whatsapp.net', '94770000001@s.whatsapp.net']); // the own chat went away by itself
    expect(find.text('Sent'), findsOneWidget);
    await _wait(t, 30);
    expect(find.text('Sent'), findsNothing); // it closes by itself, and the command is on top now
  });
  // ---- the new look ----
  shot('Z0_splash', () => const SplashScreen());
  shot('Z1_home', () { _managing = true; Music.I.test(MusicApi.songsIn(jsonDecode(File('tools/preview/music/s_song.json').readAsStringSync())), position: 61000); return const Scaffold(body: HomeScreen()); }, then: (t) async {
    addTearDown(() => _managing = false);
    await _wait(t, 1);
    activeTab.value = 'home';
    Downloads.I.items.addAll([
      for (final (i, (title, mime)) in const [('CMB Kella 🥹 #viral #foryoupage #foryou #fyp', 'video/mp4'), ('A photo', 'image/jpeg'), ('A song', 'audio/mpeg'), ('This one was deleted', 'video/mp4')].indexed)
        DlItem(uri: i == 3 ? 'content://gone' : 'content://$i', title: title, mime: mime, site: 'TikTok', size: 1, at: 1),
    ]);
    addTearDown(Downloads.I.items.clear);
    for (final (k, n) in const [('WhatsApp', 'wa'), ('Telegram', 'tg'), ('Downloads', 'dl')]) {
      if (n != 'wa') await _wait(t, 1);
      await t.tap(find.text(k).first);
      await _wait(t, 16);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z1_$n.png'));
      if (n == 'wa') {
        expect(find.text('Boom'), findsOneWidget); // the private tools are here now
        final y = t.getTopLeft(find.text('Statuses')).dy;
        await t.drag(find.text('Statuses'), const Offset(0, -60)); // pulled up: more room
        await _wait(t, 8);
        expect(t.getTopLeft(find.text('Statuses')).dy, lessThan(y - 70));
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z1_tall.png'));
      }
      if (n == 'tg') expect(find.text('Downloads').hitTestable(), findsOneWidget); // not under the panel that was pulled up
    }
    expect(find.text('Paste a link'), findsOneWidget);
    expect(find.descendant(of: find.byType(DownloadsPanel), matching: find.byType(Image)), findsNWidgets(2)); // the video and the photo
    await t.tap(find.text('Downloads').first); // the same again: they go away
    await _wait(t, 16);
    expect(find.text('Paste a link'), findsNothing);
  });
  shot('Z1_other', () { _managing = true; Music.I.test([]); Music.I.liked = []; Music.I.recent = songsNow().take(6).toList(); return const Scaffold(body: HomeScreen()); }, then: (t) async {
    Music.I.recent = songsNow().take(6).toList(); // after the start, which reads what is kept
    Music.I.setSound((_) {});
    await _wait(t, 9);
    final first = Music.I.recent.first.title;
    expect(find.text('Last played'), findsOneWidget);
    var was = first;
    for (var i = 0; i < 4; i++) {
      activeTab.value = 'chats';
      await _wait(t, 2);
      activeTab.value = 'home';
      await _wait(t, 9);
      final now = Music.I.recent.map((s) => s.title).firstWhere((x) => x != was && find.text(x).evaluate().isNotEmpty);
      expect(now, isNot(was)); // another one each time
      was = now;
    }
    addTearDown(() { Music.I.recent = []; SongStage.pick = null; _managing = false; });
  });
  shot('Z1_light', () { _managing = true; VC.apply(false); Music.I.test(songsNow(), position: 61000); return const Scaffold(body: HomeScreen()); }, then: (t) async => addTearDown(() => _managing = false));
  shot('Z1_dark', () { _managing = true; VC.apply(true); Music.I.test(songsNow(), position: 61000); return const Scaffold(body: HomeScreen()); }, then: (t) async {
    addTearDown(() => _managing = false);
    await t.runAsync(() => ThemeCtl.I.set(true));
    await _wait(t, 1);
    await t.tap(find.text('WhatsApp').first);
    await _wait(t, 16);
    expect(find.text('.Cmd'), findsOneWidget);
    await t.runAsync(() => ThemeCtl.I.set(false));
  });
  shot('Z2_chats', () { _managing = true; activeTab.value = 'chats'; return const Scaffold(body: ChatsTab()); }, then: (t) async {
    addTearDown(() => _managing = false);
    await t.runAsync(() => BotApi.I.refreshDevicePro());
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: ChatsTab(key: ValueKey('again')))));
    await _wait(t, 1);
    await _wait(t, 10);
    expect(find.text('Kasun'), findsWidgets);
    await t.tap(find.text('WhatsApp'));
    await _wait(t, 8);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z2_pick.png'));
    await t.tap(find.text('Telegram'));
    await _wait(t, 10);
    expect(find.text('Telegram'), findsOneWidget);
    await t.runAsync(() async => (await SharedPreferences.getInstance()).remove('chatsApp'));
  });
  shot('Z3_songs', () { Music.I.test(songsNow(), position: 61000); return const MusicPageHome(); }, then: (t) async {
    await _wait(t, 1);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z3_top.png'));
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -170));
    await _wait(t, 8);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z3_half.png'));
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await _wait(t, 10);
    expect(find.byTooltip('Back'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z3_bar.png'));
    await t.tapAt(const Offset(130, 806)); // the little player came down, the tabs are away: the big one grows out of it
    await t.pump();
    await t.pump(const Duration(milliseconds: 160));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z3_grow.png'));
    await _wait(t, 10);
    expect(find.byType(PlayerPage), findsOneWidget);
  });
  shot('Z4_toolback', () { _managing = true; return const Shell(); }, then: (t) async {
    addTearDown(() => _managing = false);
    await _wait(t, 20);
    for (var i = 0; i < 6 && find.byTooltip('Chats').evaluate().isEmpty; i++) {
      t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
      await _wait(t, 8);
    }
    double menu() => t.widget<Opacity>(find.descendant(of: find.byType(NavSink), matching: find.byType(Opacity)).first).opacity;
    for (final how in ['back', 'tile']) {
      await t.tap(find.text('WhatsApp').first);
      await _wait(t, 14);
      for (var i = 0; i < 3; i++) {
        await t.drag(find.byKey(const ValueKey('panel')), const Offset(0, -260));
        await _wait(t, 6);
      }
      expect(menu(), 0, reason: 'reading in the tool sends the menu away');
      if (how == 'back') {
        await t.binding.handlePopRoute();
      } else {
        await t.tapAt(t.getTopLeft(find.byKey(const ValueKey('panel'))) + const Offset(170, 12));
      }
      await _wait(t, 14);
      expect(menu(), 1, reason: 'the menu is there again ($how)');
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z4_toolback1.png'));
  });
  shot('Z4_shell', () { _managing = true; Music.I.test(songsNow(), position: 61000); return const Shell(); }, then: (t) async {
    addTearDown(() => _managing = false);
    await _wait(t, 1);
    await _wait(t, 20);
    for (var i = 0; i < 6 && find.byTooltip('Chats').evaluate().isEmpty; i++) {
      t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
      await _wait(t, 8);
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z4_first.png'));
    await t.tap(find.byTooltip('Chats').last);
    await _wait(t, 8);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z4_chats.png'));
    await t.tap(find.byTooltip('Settings').last);
    await _wait(t, 8);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z4_settings.png'));
    await t.tap(find.byTooltip('Music').last);
    await _wait(t, 12);
    expect(find.text('Explore'), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z4_music.png'));
    await t.tap(find.byTooltip('Back').first);
    await _wait(t, 12);
    expect(find.text('Notifications'), findsOneWidget); // back where he was
    _skips = 0;
  });
  shot('Z5_about', () => Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showAbout(c), child: const Text('go')))), then: (t) async {
    await t.tap(find.text('go'));
    await _wait(t, 8);
    expect(find.text('Developed by Shamzzz'), findsOneWidget);
  });
  shot('Z7_telegram', () { _managing = true; return const Scaffold(body: HomeScreen()); }, then: (t) async {
    addTearDown(() => _managing = false);
    await t.runAsync(() => BotApi.I.saveTgu('x'));
    chatsNow.value = 'tg';
    await _wait(t, 8);
    expect(find.text('5'), findsWidgets);
    expect(find.text('Family'), findsOneWidget);
    expect(find.text('Kasun'), findsNothing);
    chatsNow.value = 'wa';
    await t.runAsync(() => BotApi.I.clearTgu());
    await _wait(t, 2);
  });
  for (final l in const ['si', 'light']) {
    shot('p4_two_$l', () { _kinds3 = true; if (l == 'si') Lang.I.code = 'si'; else VC.apply(false); return const BuyScreen(); }, then: (t) async => addTearDown(() { _kinds3 = false; Lang.I.code = 'en'; }));
  }
  for (final k in const ['none', 'pro', 'premium']) {
    shot('pl_$k', () => const Scaffold(body: SettingsScreen()), then: (t) async {
      final p = await SharedPreferences.getInstance();
      await BotApi.I.setProCached(k == 'premium');
      await p.setString('accountTier', k == 'premium' ? 'premium' : '');
      await p.setStringList('botPacks', k == 'pro' ? const ['wa'] : const []);
      await p.setInt('planUntil', k == 'none' ? 0 : DateTime.now().millisecondsSinceEpoch + 167 * 3600000);
      await p.setString('planType', k == 'none' ? 'new' : 'paid');
      BotApi.I.plan_.value++;
      await _wait(t, 4);
      expect(find.byKey(const ValueKey('go-premium')), k == 'pro' ? findsOneWidget : findsNothing);
    });
  }
  for (final (n, light) in const [('d', false), ('l', true)]) {
    shot('nw_$n', () {
      _rich = true;
      if (light) VC.apply(false);
      return const BuyScreen();
    }, then: (t) async {
      addTearDown(() => _rich = false);
      Future<void> pic(String k) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/nw_${n}_$k.png'));
      await pic('premium');
      await t.tap(find.byKey(const ValueKey('side-pro')));
      await _wait(t, 4);
      await pic('pro');
      await t.tap(find.text('Continue'));
      await _wait(t, 5);
      await pic('pay');
      await t.tap(find.text('Bank transfer'));
      await _wait(t, 4);
      await pic('bank');
      await t.pumpWidget(_app(const WalletScreen()));
      await _wait(t, 6);
      await pic('wallet');
      await t.tap(find.byKey(const ValueKey('add-1000')));
      await _wait(t, 8);
      expect(find.textContaining('2,252'), findsOneWidget); // 1,252 and the 1,000
      await pic('add');
    });
  }
  for (final gold in const [true, false]) {
    for (final light in const [false, true]) {
      shot('pt_${gold ? 'premium' : 'pro'}${light ? '_l' : ''}', () {
        if (light) VC.apply(false);
        return Scaffold(body: PlanParty(premium: gold, title: gold ? 'Premium is on!' : 'Pro is on!', sub: '+ 30 days', button: 'Done', onDone: () {}));
      }, then: (t) async {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(_app(Scaffold(body: PlanParty(premium: gold, title: gold ? 'Premium is on!' : 'Pro is on!', sub: '+ 30 days', button: 'Done', onDone: () {}))));
        for (var i = 0; i < 5; i++) {
          await t.pump(Duration(milliseconds: const [160, 260, 380, 500, 900][i]));
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pt_${gold ? 'premium' : 'pro'}${light ? '_l' : ''}_$i.png'));
        }
      });
    }
  }
  shot('p4_kinds', () {
    _kinds3 = true;
    return const BuyScreen();
  }, then: (t) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/p4_two.png'));
    expect(find.text('Rs. 500'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('kind-wa')), findsNothing); // Premium stands first
    for (final k in const ['wa', 'tg', 'both']) {
      if (k == 'wa') {
        await t.tap(find.byKey(const ValueKey('side-pro')));
        await _wait(t, 4);
      } else if (k == 'both') {
        await t.ensureVisible(find.byKey(const ValueKey('side-both')));
        await t.tap(find.byKey(const ValueKey('side-both')));
        await _wait(t, 4);
      }
      if (k != 'both') await t.tap(find.byKey(ValueKey('kind-$k')));
      await _wait(t, 4);
      expect(find.byType(PlanBadge), findsWidgets);
      expect(find.text(k == 'wa' ? 'Rs. 350' : k == 'tg' ? 'Rs. 300' : 'Rs. 500'), findsNWidgets(2)); // its card, and the line below
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/p4_$k.png'));
    }
    _kinds3 = false;
  });
  for (final (n, w) in <(String, Widget Function())>[
    ('deleted', () => const TgLogPage('deleted')), ('edits', () => const TgLogPage('edits')), ('ghost', () => const TgGhostPage()), ('online', () => const TgOnlinePage()), ('words', () => const TgWordsPage()), ('auto', () => const TgAutoPage()),
    ('strangers', () => const TgStrangersPage()), ('search', () => const TgSearchPage()), ('stories', () => const TgStoriesPage()), ('cleaner', () => const TgCleanerPage()), ('stats', () => const TgStatsPage()),
  ]) {
    shot('tg_$n', w);
  }
  shot('tr_chat', () => const ChatPage(jid: '94770000005@s.whatsapp.net', name: 'Ahmed (Boss)'), then: (t) async {
    Future<void> pic(int i) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/tr_$i.png'));
    expect(_trAsk.where((x) => x['texts'] != null), isEmpty); // off: nothing is asked
    await t.tap(find.byKey(const ValueKey('tr-chat')));
    await _wait(t, 4);
    await pic(1);
    await t.tap(find.text('English').last);
    await _wait(t, 8);
    expect(find.text('හෙට උදේ 7ට වැඩට එන්න පුළුවන්ද?'), findsOneWidget);
    expect(find.text('Can you come to work at 7 tomorrow?'), findsOneWidget);
    final box = find.byType(TextField).last;
    await t.enterText(box, 'salary eka dawas dekakin denna puluwanda');
    await _wait(t, 12);
    expect(find.text('Can you pay the salary in two days?'), findsOneWidget);
    await pic(2);
    await t.tap(find.byKey(const ValueKey('tr-read')));
    await _wait(t, 4);
    await pic(3);
    await t.enterText(find.byType(TextField).last, 'පුළුවන් ද');
    await t.tap(find.text('Save'));
    await _wait(t, 8);
    expect((_trAsk.last['fix'] as Map)['puluwanda'], 'පුළුවන් ද');
    // it cannot be translated: nothing goes out and the text stays
    _trDown = true;
    _trAsk.clear();
    await t.enterText(find.byType(TextField).last, 'mama heta enne na');
    await t.tap(find.byIcon(Icons.send_rounded));
    await _wait(t, 10);
    expect(_trAsk.where((x) => x['sent'] != null), isEmpty);
    expect(find.text('mama heta enne na'), findsOneWidget);
    expect(find.text('Could not translate. Please try again.'), findsOneWidget);
    await pic(4);
    _trDown = false;
    await t.pump(const Duration(seconds: 3));
    await t.tap(find.byIcon(Icons.send_rounded));
    await _wait(t, 8);
    expect(_trAsk.where((x) => x['sent'] != null).single['sent'], 'Can you pay the salary in two days?');
  });
  // logging in with the own account: number, code, 2-step password, chats
  for (final light in const [true, false]) {
    final n = light ? 'light' : 'dark';
    shot('tl_${n}_4', () {
      VC.apply(!light);
      _tgIn = 'x';
      return Scaffold(body: TgAccountPage(title: Text('Telegram', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: VC.text))));
    }, then: (t) async {
      Future<void> pic(int i) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/tl_${n}_$i.png'));
      await pic(0);
      await t.enterText(find.byKey(const ValueKey('phone')), light ? '+971501234567' : '0771234567');
      await _wait(t, 2);
      if (light) expect(find.text('+971'), findsOneWidget); // the flag follows a pasted number
      _tgSaid.clear();
      await t.tap(find.text('Continue'));
      await _wait(t, 2);
      expect(_tgSaid, isEmpty); // not before "my own account"
      await t.tap(find.byKey(const ValueKey('mine')));
      await _wait(t, 3);
      await pic(1);
      await t.tap(find.text('Continue'));
      await _wait(t, 5);
      expect(_tgSaid['phone'], light ? '971501234567' : '94771234567');
      await t.enterText(find.byKey(const ValueKey('code')), '123');
      await _wait(t, 3);
      await pic(2);
      await t.enterText(find.byKey(const ValueKey('code')), '12345'); // the fifth number sends it
      await _wait(t, 6);
      expect(_tgSaid['code'], '12345');
      await t.enterText(find.byKey(const ValueKey('password')), 'secret');
      await _wait(t, 3);
      await pic(3);
      await t.tap(find.text('Continue'));
      await _wait(t, 6);
      expect(find.text('Sahan'), findsOneWidget);
      await t.tap(find.text('Groups'));
      await _wait(t, 2);
      expect(find.text('Sahan'), findsNothing);
      expect(find.text('Family'), findsOneWidget);
      await t.tap(find.text('All'));
      await _wait(t, 2);
      await t.longPress(find.text('Sahan'));
      await _wait(t, 4);
      expect(find.text('Mark as read'), findsOneWidget);
      await pic(5);
      await t.tap(find.text('Mute'));
      await _wait(t, 4);
      expect(_tgSaid['act'], 'mute');
      _tgIn = '';
    });
  }
  shot('tl_find', () => const TgFindPage(), then: (t) async {
    await t.enterText(find.byType(TextField), 'kav');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await _wait(t, 4);
    expect(find.text('Lanka News'), findsOneWidget);
  });
  shot('tl_profile', () => const TguChatPage(id: '1', title: 'Sahan', type: 'private'), then: (t) async {
    await t.tap(find.text('Sahan').first);
    await _wait(t, 5);
    expect(find.text('@sahan99'), findsOneWidget);
    expect(find.byIcon(Icons.verified_rounded), findsNothing);
  });
  test('tl_numbers', () {
    for (final x in const ['0771234567', '771234567', '+94 77 123 4567', '0094771234567', '94771234567', '077-123 4567']) {
      expect(tgNumber('94', x), '94771234567', reason: x);
    }
  });
  shot('tg_chat', () => const TguChatPage(id: '1', title: 'Sahan', type: 'private'), then: (t) async {
    expect(find.text('Deleted'), findsOneWidget);
    await t.longPress(find.text('Yes, at 8'));
    await _wait(t, 4);
    expect(find.text('Forward without the name'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/tg_chat_menu.png'));
    await t.tapAt(const Offset(20, 60));
    await _wait(t, 4);
  });
  for (final l in const ['newyear', 'party', 'love', 'snow']) {
    shot('dr_$l', () => DropPage({'id': 'g', 'title': 'Happy New Year!', 'text': 'Thank you for this year with Zonara. This is our gift for you.', 'days': 3, 'what': 'all', 'look': l}), then: (t) async {
      await _wait(t, 10); // the box falls, then the words come
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/dr_${l}_w.png'));
      expect(find.text('Claim now'), findsOneWidget);
      if (l != 'newyear') return;
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/dr_0.png'));
      await t.tap(find.text('Claim now'));
      await _wait(t, 9);
      expect(find.text('It is yours!'), findsOneWidget);
      expect(find.text('Claim now'), findsNothing);
    });
  }
  shot('Z8_awake', () { _sleepy = true; return const NotifyPage(); }, then: (t) async {
    addTearDown(() => _sleepy = false);
    expect(find.text('Notifications without delay'), findsOneWidget);
    expect(find.text('Allow auto start'), findsOneWidget);
    await t.runAsync(() => BotApi.I.saveLogin('94711234567', 't'));
    askAwake(t.element(find.byType(NotifyPage)));
    await _wait(t, 8);
    expect(find.text('Allow'), findsOneWidget);
  });
  shot('Z6_notify', () => const NotifyPage(), then: (t) async {
    expect(find.text('Show message text'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z6_on.png'));
    await t.tap(find.descendant(of: find.byType(ListView), matching: find.text('Notifications')));
    await _wait(t, 4);
    expect(WaPush.I.on, false);
    await t.tap(find.text('Groups'), warnIfMissed: false); // grey: nothing happens
    await _wait(t, 2);
    expect(WaPush.I.grp, true);
    await t.runAsync(() => WaPush.I.set(on: true));
    await _wait(t, 3);
    await t.scrollUntilVisible(find.text('Test notification'), 120, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Test notification'));
    await _wait(t, 10);
    expect(find.byType(AlertDialog), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/Z6_test.png'));
    await t.tap(find.text('OK'));
    await _wait(t, 3);
  });
  shot('c6_notg', () {
    BotApi.platformCache = {'tg': {'on': false}};
    return const WhatsNewPage();
  }, then: (t) async {
    for (var i = 1; i < 3; i++) {
      expect(find.text('All of Telegram'), findsNothing);
      expect(find.text('Pro and Premium'), findsNothing);
      await t.tap(find.text('Next'));
      await _wait(t, 14);
    }
    expect(find.text('Start'), findsOneWidget);
  });
  shot('c6_whatsnew', () {
    BotApi.platformCache = {'tg': {'on': true}};
    return const WhatsNewPage();
  }, then: (t) async {
    for (var i = 1; i < 3; i++) {
      await t.tap(find.text('Next'));
      await _wait(t, 14);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/c6_whatsnew$i.png'));
    }
    expect(find.text('Start'), findsOneWidget);
  });
  shot('c6_dark', () { VC.apply(true); return const WhatsNewPage(); }, then: (t) async {
    addTearDown(() => VC.apply(false));
    await t.tap(find.text('Next'));
    await _wait(t, 14);
  });
  Widget pollPage() => Scaffold(body: Align(alignment: Alignment.bottomCenter, child: PollSheet(Map.of(_pollNow))));
  shot('pl1_ask', () { _votes.clear(); return pollPage(); }, then: (t) async {
    await t.tap(find.text('Vote'));
    await _wait(t, 2);
    expect(_votes, isEmpty); // nothing is chosen by itself
    await t.tap(find.text('V2Ray'));
    await _wait(t, 3);
  });
  shot('pl2_thanks', () { _votes.clear(); return pollPage(); }, then: (t) async {
    await t.tap(find.text('V2Ray'));
    await _wait(t, 2);
    await t.tap(find.text('Vote'));
    await t.tap(find.text('Vote'), warnIfMissed: false); // twice, quickly
    await _wait(t, 6);
    expect(_votes, hasLength(1));
    expect(_votes.first, containsPair('k', 'o0'));
    expect(find.text('Thank you'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });
  shot('pl3_dark', () { VC.apply(true); _votes.clear(); return pollPage(); }, then: (t) async {
    addTearDown(() => VC.apply(false));
    await t.ensureVisible(find.text('Something else'));
    await t.tap(find.text('Something else'));
    await _wait(t, 3);
    await t.ensureVisible(find.text('Vote'));
    await t.tap(find.text('Vote'));
    await _wait(t, 2);
    expect(_votes, isEmpty);
    await t.enterText(find.byType(TextField), 'Bigger text in chats');
    await _wait(t, 2);
    expect(find.text('Write your idea').hitTestable(), findsNothing); // the red line is gone
  });
  testWidgets('the poll comes up once, and once more after three days', (t) => http.runWithClient(() async {
    await _start(t);
    addTearDown(() => _poll = null);
    late BuildContext c;
    await t.pumpWidget(_app(Scaffold(body: Builder(builder: (x) { c = x; return const SizedBox.expand(); }))));
    Future<bool> look() async {
      final f = PollAsk.check(() => c, () => true);
      await _wait(t, 6);
      final up = find.byType(PollSheet).evaluate().isNotEmpty;
      if (up) {
        await t.tap(find.byIcon(Icons.close_rounded));
        await _wait(t, 4);
        await f;
      }
      return up;
    }
    _poll = null;
    expect(await look(), false);
    _poll = _pollNow;
    PollAsk.later = true;
    expect(await look(), false);
    PollAsk.later = false;
    expect(await look(), true);
    expect(await look(), false);
    final p = await SharedPreferences.getInstance();
    await p.setString('poll_p1', '1 ${DateTime.now().millisecondsSinceEpoch - 4 * 86400000}');
    expect(await look(), true);
    await p.setString('poll_p1', '2 0');
    expect(await look(), false); // never a third time
    _poll = null;
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 32));
  }, () => _mock));
  shot('v2ray_pick', () { _v2rayMade.clear(); _v2rayAfterMake = null; _v2ray = {'ok': true, 'on': true, 'config': null, 'pro': false, 'free': {'gb': 20, 'days': 14}, 'proPlan': {'gb': 100, 'days': 30}, 'now': _now2}; return const V2RayPage(); }, then: (t) async {
    expect(find.text('Your package'), findsOneWidget);
    await t.tap(find.text('Zoom'));
    _v2rayAfterMake = {..._v2rayConnected, 'now': _now2, 'endsAt': _now2 + 9 * 86400000};
    await t.enterText(find.byType(TextField), 'Nimal');
    await t.tap(find.text('Start'));
    await _wait(t, 5);
    expect(_v2rayMade.single, containsPair('package', 'zoom'));
    expect(_v2rayMade.single, containsPair('name', 'Nimal'));
  });
  shot('v2ray_connected', () { _v2ray = {..._v2rayConnected, 'now': _now2, 'endsAt': _now2 + 9 * 86400000}; return const V2RayPage(); }, then: (t) async {
    expect(find.text('Copy for NetMod'), findsOneWidget);
    expect(find.text('VLESS'), findsOneWidget);
    expect(find.textContaining('9'), findsWidgets);
  });
  shot('v2ray_usedup', () { VC.apply(true); _v2ray = {..._v2rayUsedUp, 'now': _now2, 'endsAt': _now2 - 1000}; return const V2RayPage(); }, then: (t) async {
    addTearDown(() => VC.apply(false));
    expect(find.text('Data is used up'), findsOneWidget);
    expect(find.text('Get Premium'), findsOneWidget);
  });
  shot('v2ray_notready', () { _v2ray = {'ok': true, 'on': false}; return const V2RayPage(); }, then: (t) async {
    expect(find.text('Coming soon'), findsOneWidget);
  });
  shot('c5_welcome', () => const WelcomePage());
  shot('9_invite_row', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await t.ensureVisible(find.byIcon(Icons.card_giftcard_rounded).first);
    await _wait(t, 3);
    expect(find.textContaining('Telegram bot reward'), findsNothing);
  });
  shot('8_call', () => const VideoCallPage());
  shot('9_statuses', () => const StatusesPage());
  shot('rt_list', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    expect(find.text('typing…'), findsOneWidget);
    expect(find.text('recording audio…'), findsOneWidget);
  });
  shot('rt_story2', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.tapAt(t.getTopLeft(find.text('Sahan').last) + const Offset(-40, 14)); // the ring
    await _wait(t, 8);
    expect(find.text('හෙට උදේ කොහෙද යන්නේ? 😄'), findsOneWidget); // plays at once, the oldest first
    expect(find.text('too old'), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_story1.png'));
    await t.pump(const Duration(seconds: 6)); // the next one comes by itself
    await _wait(t, 8);
    expect(find.text('Second one'), findsOneWidget);
  });
  shot('rt_like', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    _trAsk.clear();
    await t.tapAt(t.getTopLeft(find.text('Sahan').last) + const Offset(-40, 14));
    await _wait(t, 8);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('st-like')));
    await _wait(t, 4);
    expect((_trAsk.last['like'] as Map)['on'], true);
    await t.pump(const Duration(milliseconds: 900));
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_like1.png'));
    await t.tap(find.byKey(const ValueKey('st-like')));
    await _wait(t, 3);
    expect((_trAsk.last['like'] as Map)['on'], false);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
  });
  // the heart and "watched" stay after going back, although the list from the server says nothing about them
  shot('rt_kept', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    Future<void> open() async {
      await t.tapAt(t.getTopLeft(find.text('Sahan').last) + const Offset(-40, 14));
      await _wait(t, 8);
    }
    await open();
    await t.tap(find.byKey(const ValueKey('st-like')));
    await _wait(t, 4);
    await t.pump(const Duration(milliseconds: 900));
    await t.tap(find.byIcon(Icons.arrow_back_rounded));
    await _wait(t, 5);
    await open();
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    await t.tap(find.text('Reply').last);
    await _wait(t, 6);
    expect(find.text('🙏'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_reply.png'));
    await t.tapAt(const Offset(20, 60)); // outside: closed
    await _wait(t, 4);
    await t.tap(find.byKey(const ValueKey('st-like'))); // taken back, so the other tests start clean
    await _wait(t, 3);
  });
  shot('rt_likes', () { _likes = true; return const StatusesPage(); }, then: (t) async {
    addTearDown(() => _likes = false);
    await t.tap(find.textContaining('My status').first);
    await _wait(t, 8);
    await t.tap(find.byKey(const ValueKey('st-likes')));
    await _wait(t, 5);
    expect(find.text('Sahan'), findsOneWidget);
    expect(find.text('Dilini'), findsOneWidget);
    expect(find.text('Nethmi'), findsOneWidget); // saw it without a heart
    expect(find.text('Viewed by 3'), findsOneWidget);
  });
  shot('sw_strip', () => const ChatsPage(), then: (t) async {
    await _wait(t, 6);
    expect(find.byIcon(Icons.add_rounded), findsWidgets);
  });
  shot('sw_plus', () => const ChatsPage(), then: (t) async {
    await _wait(t, 6);
    await t.tap(find.byIcon(Icons.add_rounded).first);
    await _wait(t, 6);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
  });
  shot('sw_text', () => const ChatsPage(), then: (t) async {
    await _wait(t, 6);
    await t.tap(find.byIcon(Icons.add_rounded).first);
    await _wait(t, 6);
    await t.tap(find.text('Text'));
    await _wait(t, 6);
    await t.enterText(find.byType(TextField).last, 'Hello Zonara');
    await t.tap(find.text('Post'));
    await _wait(t, 3);
    expect(find.text('Sent to 342 contacts'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/sw_sent.png'));
    await _wait(t, 40); // the row is read again
  });
  shot('rt_story_end', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.tapAt(t.getTopLeft(find.text('Sahan').last) + const Offset(-40, 14));
    await _wait(t, 8);
    await t.tapAt(const Offset(350, 400)); // next
    await _wait(t, 8);
    expect(find.text('Second one'), findsOneWidget);
    await t.tapAt(const Offset(30, 400)); // back
    await _wait(t, 8);
    expect(find.text('Second one'), findsNothing);
    await t.tapAt(const Offset(350, 400));
    await _wait(t, 8);
    await t.tapAt(const Offset(350, 400)); // after the last one the next contact's begin
    await _wait(t, 8);
    expect(find.text('Dilini'), findsOneWidget);
    expect(find.textContaining('other person', findRichText: true), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_story_other.png'));
    // the link in it opens, and the status stays
    final opened = <String>[];
    t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(const BasicMessageChannel<Object?>('dev.flutter.pigeon.url_launcher_android.UrlLauncherApi.launchUrl', StandardMessageCodec()), (m) async { opened.add('$m'); return [true]; });
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (c) async { opened.add('${c.arguments}'); return true; });
    TextSpan? link;
    for (final w in t.widgetList<RichText>(find.byType(RichText))) {
      w.text.visitChildren((s) { if (s is TextSpan && s.recognizer != null) link = s; return true; });
    }
    expect(link?.text, 'https://zanebot.online/x');
    final box = t.renderObject<RenderParagraph>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith('other person')));
    final r = box.getBoxesForSelection(const TextSelection(baseOffset: 13, extentOffset: 37)).first.toRect();
    await t.tapAt(box.localToGlobal(r.center));
    await _wait(t, 4);
    debugPrint('LINK-OPENED $opened');
    expect(opened.join(), contains('zanebot.online/x'));
    expect(find.textContaining('other person', findRichText: true), findsOneWidget);
    await t.tapAt(const Offset(30, 200)); // back: the last one of the contact before
    await _wait(t, 8);
    expect(find.text('Second one'), findsOneWidget);
    await t.tapAt(const Offset(350, 400));
    await _wait(t, 8);
    await t.pump(const Duration(seconds: 7)); // nobody is left: it closes by itself
    await _wait(t, 30);
    expect(find.text('Archived'), findsOneWidget);
    // Sahan was watched: grey. Ruwan was not: green
    final rings = t.widgetList<Container>(find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).shape == BoxShape.circle && (w.decoration as BoxDecoration).border != null)).map((w) => ((w.decoration as BoxDecoration).border as Border).top.color).toList();
    debugPrint('RINGS $rings');
    expect(rings.first, isNot(VC.green));
    expect(rings.last, VC.green);
  });
  shot('p1_pro', () { Lang.I.code = 'si'; return const ProPage(); }, then: (t) async {
    addTearDown(() => Lang.I.code = 'en');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/p1_pro_1.png'));
    await t.tap(find.text('Double tick නොවැටී'));
    await _wait(t, 3);
    expect(find.textContaining('Force stop'), findsOneWidget);
  });
  for (final l in const ['en', 'si', 'ta']) {
    shot('p3_buy_$l', () { Lang.I.code = l; return const BuyScreen(); }, then: (t) async {
      addTearDown(() => Lang.I.code = 'en');
      expect(find.byKey(const ValueKey('side-both')), findsNothing); // only Premium is sold here: no switch
      expect(find.byType(PlanBadge), findsWidgets);
      if (l != 'en') expect(find.text('No double tick'), findsNothing);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/p3_buy_${l}_1.png'));
    });
    shot('p4_pro_$l', () { Lang.I.code = l; return const ProPage(); }, then: (t) async => addTearDown(() => Lang.I.code = 'en'));
  }
  shot('p2_pro_free', () { proTools = {'vcall', 'voice', 'bulk'}; toolsOff = {'voice'}; return const ProPage(feature: 'bulk'); }, then: (t) async {
    addTearDown(() { proTools = {for (final k in proKnown) if (k != 'report') k}; toolsOff = {}; });
    expect(find.text('Free'), findsOneWidget);
    // what Shamar made free stands on the free side, what is off nowhere
    expect(t.getTopLeft(find.text('Chats in the app')).dy, lessThan(t.getTopLeft(find.text('Video call')).dy));
    expect(find.text('Voice changer'), findsNothing);
    await t.ensureVisible(find.text('Bulk message'));
    if (find.text('Get Pro').evaluate().isNotEmpty) {
      await t.tap(find.text('Get Pro'));
      await _wait(t, 6);
      expect(find.byType(BuyScreen), findsOneWidget);
    }
  });
  shot('rt_face', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.tapAt(t.getTopLeft(find.text('Dilini').last) + const Offset(-40, 14)); // no ring: the photo opens the profile, not the chat
    await _wait(t, 12);
    expect(find.byType(ChatPage), findsNothing);
    expect(find.text('+94770000008'), findsOneWidget);
  });
  shot('rt_back', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() { _rt = false; _stuck = false; });
    await t.tap(find.text('Sahan').last);
    await _wait(t, 12);
    expect(find.text('Info please'), findsOneWidget);
    _stuck = true; // from now on the server says nothing: what was loaded must show at once all the same
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const ChatsPage()));
    await t.pump();
    expect(find.text('Sahan'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await _wait(t, 4);
    await t.tap(find.text('Sahan').last);
    await _wait(t, 12);
    expect(find.text('Info please'), findsOneWidget);
    _stuck = false;
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_back_stuck.png'));
    _gate.complete(http.Response('{"error":"x"}', 500, headers: {'content-type': 'application/json'}));
    await _wait(t, 6);
  });
  shot('rt_502', () { _rt = true; _fail = 2; return const ChatsPage(); }, then: (t) async {
    addTearDown(() { _rt = false; _fail = 0; });
    await t.tap(find.text('+94770000007 ~Ruwan Silva'));
    for (var i = 0; i < 12; i++) { await t.pump(const Duration(milliseconds: 500)); }
    await _wait(t, 6);
    expect(find.textContaining('502'), findsNothing); // it recovers by itself
    expect(find.text('Hello'), findsOneWidget);
  });
  shot('rt_saved', () { _rt = true; _savedNow = false; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.tap(find.text('+94770000007 ~Ruwan Silva'));
    await _wait(t, 12);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_unsaved.png'));
    await t.tap(find.text('Add to contacts'));
    await _wait(t, 10);
    expect(find.text('Ruwan'), findsOneWidget);
    expect(find.text('Silva'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_contact.png'));
    _savedNow = true;
    await t.tap(find.text('Save'));
    await _wait(t, 12);
    expect(find.text('Ruwan Silva'), findsOneWidget);
    expect(find.text('Add to contacts'), findsNothing);
  });
  shot('rt_info', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.tap(find.text('Sahan').last);
    await _wait(t, 12);
    expect(find.text('typing…'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'hello');
    await _wait(t, 4);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_chat.png'));
    await t.enterText(find.byType(TextField).last, '');
    await _wait(t, 4);
    await t.longPress(find.text('Info please'));
    await _wait(t, 6);
    await t.tap(find.byTooltip('Message info'));
    await _wait(t, 8);
    expect(find.text('Seen'), findsOneWidget);
  });
  shot('rt_forward', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.tap(find.text('Sahan').last);
    await _wait(t, 12);
    await t.drag(find.text('Info please'), const Offset(120, 0)); // swipe to reply
    await _wait(t, 6);
    expect(find.text('Info please'), findsNWidgets(2)); // the message and the reply bar above the keyboard
    await t.longPress(find.text('Info please').first);
    await _wait(t, 6);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_selected.png'));
    await t.tap(find.byTooltip('Forward'));
    await _wait(t, 8);
    await t.tap(find.text('Office'));
    await _wait(t, 3);
    expect(find.text('1/5'), findsOneWidget);
  });
  shot('rt_pick', () { _rt = _pick = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() { _rt = _pick = false; _fwd = null; });
    await t.tap(find.text('Sahan').last);
    await _wait(t, 12);
    await t.longPress(find.text('Message 12'));
    await _wait(t, 4);
    expect(find.text('1'), findsOneWidget);
    // another tap picks one more, the reactions go away, and the count is on the bar
    await t.tapAt(t.getCenter(find.text('Message 11')));
    await _wait(t, 4);
    expect(find.text('2'), findsOneWidget);
    expect(find.byTooltip('Reply'), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_pick2.png'));
    await t.drag(find.text('Message 9'), const Offset(0, 60)); // the list moves: they stay picked
    await _wait(t, 4);
    await t.tapAt(t.getCenter(find.text('Message 8')));
    await t.tapAt(t.getCenter(find.text('Message 12')));   // and one is taken out again
    await _wait(t, 4);
    expect(find.text('2'), findsOneWidget);
    expect(find.byTooltip('Delete for everyone'), findsNothing);
    await t.tap(find.byTooltip('Forward'));
    await _wait(t, 8);
    await t.tap(find.text('Office'));
    await _wait(t, 3);
    await t.tap(find.byTooltip('Send'));
    await _wait(t, 8);
    expect(_fwd?['ids'], ['k8', 'k11']);
    expect(find.text('2'), findsNothing);
  });
  for (final (n, a, w) in [('wait', {'ok': true, 'connected': false, 'tracking': true, 'wait': true}, 'checking…'), ('hidden', {'ok': true, 'connected': true, 'tracking': true, 'hidden': true}, 'last seen hidden'),
    ('mine', {'ok': true, 'connected': true, 'tracking': true, 'hidden': true, 'mine': true}, 'your own last seen is off')]) {
    shot('rt_seen_$n', () { _rt = _pick = true; _seenA = a; return const ChatsPage(); }, then: (t) async {
      addTearDown(() { _rt = _pick = false; _seenA = null; });
      await t.tap(find.text('Sahan').last);
      await _wait(t, 12);
      expect(find.text(w), findsOneWidget);
    });
  }
  // messages in the light look, and the same chat in the dark one: both must be easy to read
  for (final light in const [true, false]) {
    shot('rt_read_${light ? 'light' : 'dark'}', () { _rt = _pick = true; VC.apply(!light); return const ChatsPage(); }, then: (t) async {
      addTearDown(() { _rt = _pick = false; VC.apply(true); });
      await t.tap(find.text('Sahan').last);
      await _wait(t, 12);
      expect(SnowLayer.clear.value, 1); // no snow over messages
      await t.pageBack();
      await _wait(t, 6);
      expect(SnowLayer.clear.value, 0);
      await t.tap(find.text('Sahan').last);
      await _wait(t, 12);
    });
  }
  shot('bd_badges', () => Scaffold(body: Column(children: [
        for (final c in [VC.bg, const Color(0xFFF8F4ED), const Color(0xFFEADCC6)])
          Expanded(child: ColoredBox(color: c, child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final h in const [23.0, 60.0]) for (final p in const [false, true]) Padding(padding: const EdgeInsets.all(9), child: PlanBadge(premium: p, size: h)),
          ])))),
      ])));
  // a free account: the card on Home stays the normal one, without a word about buying
  shot('ho_free', () { _managing = _noPro = true; return const Scaffold(body: HomeScreen()); }, then: (t) async {
    addTearDown(() => _managing = _noPro = false);
    await _wait(t, 10);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.textContaining('Upgrade'), findsNothing);
    expect(find.textContaining('Buy'), findsNothing);
    expect(find.descendant(of: find.byType(LogoPic), matching: find.byType(Icon)).evaluate().length, find.byType(LogoPic).evaluate().length);
  });
  // music is switched off by the admin: the messages stand on top again
  shot('ho_nomusic', () { _managing = true; Remote.I.toolsOff = {'music'}; return const Scaffold(body: HomeScreen()); }, then: (t) async {
    addTearDown(() { _managing = false; Remote.I.toolsOff = {}; });
    await _wait(t, 10);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.byType(SongStage), findsNothing);
  });
  // Pro (a package with some parts) or Premium: never the "Get Pro" page, always the packages
  shot('pro_part', () => const Scaffold(body: SizedBox()), then: (t) async {
    late SharedPreferences p;
    String? tier;
    await t.runAsync(() async {
      p = await SharedPreferences.getInstance();
      tier = p.getString('accountTier');
      await p.remove('accountTier');
      await p.setBool('botProCached', false);
      await p.setStringList('botPacks', ['chats']);
    });
    expect(BotApi.I.proCached, false);
    expect(hasPro, true);
    openPro(t.element(find.byType(Scaffold).first), feature: 'chats');
    await _wait(t, 10);
    expect(find.byType(BuyScreen), findsOneWidget);
    expect(find.byType(ProPage), findsNothing);
    await t.runAsync(() async {
      await p.setStringList('botPacks', []);
      if (tier != null) await p.setString('accountTier', tier!);
    });
  });
  // a chat of this phone: old messages stay, the newest part comes from the server, and it stands there with no wait
  shot('ck_open', () => const Scaffold(body: SizedBox()), then: (t) async {
    Map m(int i, [String x = '']) => {'id': 'k$i', 'at': 1000 + i, 'text': 'old $i$x', 'kind': 'text', 'fromMe': false};
    final had = [for (var i = 0; i < 100; i++) m(i)], came = [for (var i = 80; i < 105; i++) m(i, '!')];
    final all = ChatKeep.join(had, came);
    expect(all.length, 105);
    expect(all[79]['text'], 'old 79');
    expect(all[80]['text'], 'old 80!');
    expect(ChatKeep.gap(had, came), false);
    expect(ChatKeep.gap(had, [m(200)]), true);
    expect(ChatKeep.join(had, const []), had);
    _stuck = true; // the server says nothing
    addTearDown(() => _stuck = false);
    ChatKeep.shut = false;
    ChatKeep.put(BotApi.I.number, 'kept@s.whatsapp.net', {'name': 'Kept', 'msgs': [m(1)]}, disk: false);
    await t.pumpWidget(_app(const ChatPage(jid: 'kept@s.whatsapp.net', name: 'Kept')));
    await t.pump(); // the very first picture
    expect(find.textContaining('old 1', findRichText: true), findsWidgets);
    await _wait(t, 6);
    await t.pumpWidget(_app(const Scaffold(body: SizedBox())));
    await _wait(t, 3);
  });
  shot('ac_circle', () { _managing = true; activeTab.value = 'chats'; return const Scaffold(body: SizedBox()); }, then: (t) async {
    addTearDown(() => _managing = false);
    final was = BotApi.I.number, wasToken = BotApi.I.token;
    await t.runAsync(() async {
      await BotApi.I.saveLogin('94770000011', 'a');
      await BotApi.I.saveLogin('94770000022', 'b');
    });
    // three at most, and unlinking one keeps the others
    await t.runAsync(() async {
      await BotApi.I.saveLogin('94770000033', 'c');
      await BotApi.I.newWa();
      expect(BotApi.I.number, '94770000033');
      await BotApi.I.clearLogin();
      expect(BotApi.I.waList.where((a) => a.id == '94770000033'), isEmpty);
      await BotApi.I.switchWa('94770000022');
      await BotApi.I.newWa();
      if (BotApi.I.waList.length < 3) expect(BotApi.I.linked, false);
      await BotApi.I.switchWa('94770000011');
      expect(BotApi.I.number, '94770000011');
    });
    await t.pumpWidget(_app(const Scaffold(body: ChatsTab(key: ValueKey('acc')))));
    await _wait(t, 10);
    expect(find.byType(AccountCircle), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/ac_head.png'));
    await t.tap(find.byType(AccountCircle));
    await _wait(t, 6);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/ac_open.png'));
    await t.tapAt(const Offset(20, 600));
    await _wait(t, 4);
    // with Pro (or nothing) one more number leads to Premium; with Premium to the place where it is typed
    for (final premium in const [false, true]) {
      _onePack = !premium;
      await t.runAsync(() async {
        final p = await SharedPreferences.getInstance();
        await p.remove('accountTier');
        await BotApi.I.setProCached(premium);
        await p.setStringList('botPacks', const ['wa']);
      });
      await t.pumpWidget(const SizedBox()); // the page that was opened goes too
      await t.pumpWidget(_app(Scaffold(body: ChatsTab(key: ValueKey('acc$premium')))));
      await _wait(t, 8);
      await t.tap(find.byType(AccountCircle));
      await _wait(t, 5);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/ac_plus_$premium.png'));
      await t.tap(find.byTooltip('Add account'));
      await _wait(t, 10);
      expect(find.byType(BuyScreen), premium ? findsNothing : findsOneWidget);
      expect(BotApi.I.waList.length, 2);
      await t.runAsync(() => BotApi.I.switchWa('94770000011'));
    }
    _onePack = false;
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: ChatsTab(key: ValueKey('acc2')))));
    await _wait(t, 8);
    // the other account comes to the screen
    await t.runAsync(() => BotApi.I.switchWa('94770000022'));
    await _wait(t, 8);
    expect(BotApi.I.number, '94770000022');
    await t.runAsync(() async {
      final p = await SharedPreferences.getInstance();
      await p.remove('waAccounts');
      if (was.isEmpty) { await p.remove('botNumber'); await p.remove('botToken'); } else { await p.setString('botNumber', was); await p.setString('botToken', wasToken); }
    });
  });
  shot('tg_free', () { activeTab.value = 'chats'; return const Scaffold(body: ChatsTab()); }, then: (t) async {
    await t.runAsync(() async {
      final p = await SharedPreferences.getInstance();
      await p.remove('accountTier'); await p.setBool('botProCached', false); await p.setStringList('botFeats', []);
      await p.setString('chatsApp', 'tg');
    });
    chatsApp.value = 'tg';
    await _wait(t, 8);
    // Upgrade goes to the packages at once
    await t.tap(find.byType(BigButton));
    await _wait(t, 10);
    expect(find.byType(BuyScreen), findsOneWidget);
    expect(find.text('Telegram is locked'), findsNothing);
    await t.runAsync(() async {
      final p = await SharedPreferences.getInstance();
      await p.remove('chatsApp'); await p.setString('accountTier', 'pro');
    });
  });
  List<Map> how() => [
        {'id': 'a', 'title': 'WhatsApp link කරන හැටි', 'text': 'Number එක දාලා code එක WhatsApp එකට දෙන්න. තත්පර 30යි යන්නේ.\n\nWhatsApp > Linked devices', 'w': 720, 'h': 1280, 'secs': 74.2, 'cover': 'https://x.test/a.jpg', 'files': [{'q': 720, 'url': 'https://x.test/a.mp4', 'size': 1}, {'q': 480, 'url': 'https://x.test/b.mp4', 'size': 1}]},
        {'id': 'b', 'title': 'Songs', 'text': '', 'w': 1280, 'h': 720, 'secs': 9, 'cover': 'https://x.test/b.jpg', 'files': [{'q': 720, 'url': 'https://x.test/c.mp4', 'size': 1}]},
      ];
  shot('ht_list', () { _how = how(); return const Scaffold(body: SettingsScreen()); }, then: (t) async {
    addTearDown(() => _how = null);
    await t.tap(find.text('How to use'));
    await _wait(t, 8);
    expect(find.text('Songs'), findsOneWidget);
    expect(find.text('1:14'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/ht_list0.png'));
    await t.tap(find.text('WhatsApp link කරන හැටි'));
    await _wait(t, 8);
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget); // there is no player in this test: it says so and can be tried again
    expect(find.textContaining('Linked devices'), findsOneWidget);
  });
  shot('ht_empty', () { _how = []; return const HowToPage(); }, then: (t) async {
    addTearDown(() => _how = null);
    expect(find.text('Videos will come here soon'), findsOneWidget);
  });
  shot('rt_leave', () { _rt = true; return const ChatsPage(); }, then: (t) async {
    addTearDown(() => _rt = false);
    await t.longPress(find.text('Office'));
    await _wait(t, 6);
    await t.tap(find.text('Leave group'));
    await _wait(t, 6);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/rt_leave_ask.png'));
    await t.tap(find.widgetWithText(FilledButton, 'Leave group'));
    await _wait(t, 6);
  });
  shot('9_cards', () => const ChatsPage(), then: (t) async {
    await t.tap(find.text('Kasun'));
    await _wait(t, 12);
    debugPrint('CARDS ${find.text('Galle Face Green').evaluate().length} ${find.text('Invoice December 2026.pdf').evaluate().length} ${find.text('+94771234567').evaluate().length} ${find.byIcon(Icons.volume_down_rounded).evaluate().length}');
  });
  shot('9_chat_live', () => const ChatsPage(), then: (t) async {
    await t.tap(find.text('Nimali').last);
    await _wait(t, 12);
    debugPrint('CHAT-ICONS ${find.byIcon(Icons.done_all_rounded).evaluate().map((e) => (e.widget as Icon).color).toList()}');
    await t.longPress(find.text('Hi'));
    await _wait(t, 4);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/9_react_row.png'));
    await t.tap(find.text('❤️'));
    await _wait(t, 4);
    expect(find.text('❤️😂 2'), findsOneWidget);
  });
  shot('9_cvpick', () => const ChatVideoPick(jid: 'a@s.whatsapp.net', name: 'Kasun', first: '2'));
  shot('9_cvstudio', () => ChatVideoStudio(lines: [ChatLine(false, 'කෝ මචං උඹ?'), ChatLine(true, 'එන ගමන්, විනාඩි 5යි'), ChatLine(false, 'පැයකට කලිනුත් ඕකම කිව්වා 😒')]));
  shot('9_cvmade', () => ChatVideoStudio(lines: [ChatLine(false, 'කෝ මචං උඹ?'), ChatLine(true, 'එන ගමන්, විනාඩි 5යි'), ChatLine(false, 'පැයකට කලිනුත් ඕකම කිව්වා 😒')]), then: (t) async {
    await t.runAsync(() async {
      t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton).last).onPressed!();
    });
    for (var i = 0; i < 400 && !_cvDone; i++) {
      await t.pump(const Duration(milliseconds: 16));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 15)));
    }
    debugPrint('CV-REQUEST $_cvDone');
  });
  test('music answers', () {
    Map j(String f) => jsonDecode(File('tools/preview/music/$f.json').readAsStringSync()) as Map;
    final l = MusicApi.songsIn(j('s_song'));
    expect(l.length, greaterThan(5));
    expect(l.first.id, 'ADZM3ZcY-DY');
    expect(l.first.title, 'Hitha Nambara Thaleta');
    expect(l.first.artist, 'Bathiya and Santhush');
    expect(l.first.album, 'Shaheena');
    expect(l.first.ms, 262000);
    expect(l.first.plays, 7400000);
    expect(l.first.cover(544), contains('=w544-h544'));
    expect(MusicApi.pagesIn(j('s_art')).first.id, startsWith('UC'));
    expect(MusicApi.lengthMs('1:02:03'), 3723000);
    expect(MusicApi.lengthMs('2022'), 0);
    final w = MusicApi.parse('[00:10.5]a\n[ar:x]\n[00:05.00][01:00.00]b');
    expect(w.map((x) => '${x.at}${x.text}').toList(), ['5000b', '10500a', '60000b']);
  });
  test('music list', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('zane/music'), (c) async { calls.add(c.method); return null; });
    Song s(int i) => Song(id: 'song0000$i'.padRight(11, 'x'), title: '$i', ms: 1000);
    final m = Music.I..repeat = 1;
    await m.play([for (var i = 0; i < 6; i++) s(i)], 1);
    expect(m.now!.title, '1');
    await m.setShuffle();
    expect(m.now!.title, '1');
    expect(m.queue.map((x) => x.title).toSet().length, 6);
    await m.setShuffle();
    expect(m.queue.map((x) => x.title).join(), '012345');
    await m.move(2, 4);
    expect(m.queue.map((x) => x.title).join(), '013425');
    await m.remove(3);
    expect(m.queue.map((x) => x.title).join(), '01325');
    await m.remove(0); // a played one stays
    await m.add(s(9));
    expect(m.queue.map((x) => x.title).join(), '019325');
    await m.skip();
    expect(m.now!.title, '9');
    await m.back();
    expect(m.now!.title, '1');
    expect(m.recent.first.title, '1');
    expect(calls, containsAll(['set', 'tail', 'remove', 'add', 'jump']));
    m..repeat = 0..test([]);
  });
  List<Song> songs() => songsNow();
  // ignore: unused_element
  List<Song> songs0() => MusicApi.songsIn(jsonDecode(File('tools/preview/music/s_song.json').readAsStringSync()));
  shot('m1_artists', () {
    testArtists([for (final n in ['Mihiran', 'Dilu Beats', 'Bathiya and Santhush', 'Raveen Tharuka', 'Yasas']) MusicPage('UC$n', n, '1M', '')]);
    Music.I.test(songs(), position: 61000);
    return const MusicPageHome();
  }, then: (t) async {
    expect(find.text('Mihiran'), findsWidgets);
    expect(find.text('Made for you'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m1_top.png'));
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -560));
    await _wait(t, 8);
    expect(find.text('More like'), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m1_like.png'));
    testArtists(const []);
  });
  shot('m1_home', () { Music.I.test(songs(), position: 61000); return const MusicPageHome(); });
  shot('m1_home_light', () { VC.apply(false); Music.I.test(songs(), i: 1, position: 61000); return const MusicPageHome(); });
  for (final k in const ['none', 'wide', 'tall']) {
    shot('nt_$k', () => Scaffold(body: Builder(builder: (c) => Center(child: TextButton(child: const Text('go'), onPressed: () => NoteAsk.show(c, {'id': 'a', 'title': 'අලුත් update එක ආවා! 🎉', 'text': k == 'wide' ? 'A long message. ' * 31 : 'අලුත් music player එක, mix cards, WhatsApp link photos... ඔක්කොම දැන් Zonara එකේ.', 'act': k == 'tall' ? 'update' : ''}, k == 'none' ? null : MemoryImage(File('tools/preview/pics/note_$k.jpg').readAsBytesSync())))))), then: (t) async {
      await t.tap(find.text('go'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      if (k == 'tall') await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/nt_opens.png'));
      await _wait(t, 16);
      expect(find.byType(NoteView), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/nt_${k}_open.png'));
      await t.tap(find.byTooltip('Close'));
      await _wait(t, 4);
      expect(find.byType(NoteView), findsNothing);
    });
  }
  shot('nt_once', () { _note = {'id': 'n1', 'title': 'Hello all', 'text': 'Words', 'act': '', 'img': ''}; return const Scaffold(body: SizedBox.expand()); }, then: (t) async {
    addTearDown(() => _note = null);
    final c = t.element(find.byType(SizedBox).last);
    (await SharedPreferences.getInstance()).remove('noteSeen');
    NoteAsk.check(() => c, () => true, tapped: true).ignore();
    await _wait(t, 14);
    expect(find.byType(NoteView), findsOneWidget);
    await t.tap(find.text('OK'));
    await _wait(t, 4);
    expect(find.byType(NoteView), findsNothing);
    NoteAsk.check(() => c, () => true).ignore(); // seen already
    await _wait(t, 8);
    expect(find.byType(NoteView), findsNothing);
  });
  for (final dark in [true, false]) {
    final n = dark ? '' : '_light';
    shot('mx_mix$n', () { VC.apply(dark); Music.I.test(songs(), position: 61000); return const MusicPageHome(); }, then: (t) async {
      await _wait(t, 10);
      await t.tap(find.text('Sinhala mix').first);
      await _wait(t, 20);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.byType(SongRow), findsWidgets);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/mx_open$n.png'));
      VC.apply(false);
    });
    shot('lk_chat$n', () { VC.apply(dark); return const ChatPage(jid: '94770000066@s.whatsapp.net', name: 'Nethmi'); }, then: (t) async {
      await _wait(t, 8);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/lk_cards$n.png'));
      await t.tapOnText(find.textRange.ofSubstring('077 123 4567'));
      await _wait(t, 8);
      expect(find.text('+94771234567'), findsOneWidget);
      expect(find.text('On WhatsApp'), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/lk_number$n.png'));
      await t.tap(find.text('Save'));
      await _wait(t, 8);
      expect(find.text('New contact'), findsOneWidget);
      await t.tapAt(const Offset(20, 20));
      await _wait(t, 8);
      await t.tap(find.text('View group'));
      await _wait(t, 8);
      expect(find.text('212 members'), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/lk_group$n.png'));
      await t.tap(find.text('Join'));
      await _wait(t, 10);
      expect(find.text('Zonara users'), findsWidgets);
      expect(find.byType(ChatPage), findsOneWidget);
      VC.apply(false);
    });
  }
  shot('lk_draft', () => const ChatPage(jid: '94770000066@s.whatsapp.net', name: 'Nethmi'), then: (t) async {
    await t.enterText(find.byType(TextField).first, 'https://zanebot.online');
    await t.pump(const Duration(milliseconds: 700));
    await _wait(t, 6);
    expect(find.byType(LinkDraft), findsOneWidget);
    expect(find.text('Zonara'), findsOneWidget);
  });
  shot('lk_search', () => const ChatSearchPage(), then: (t) async {
    await t.enterText(find.byType(TextField), '077 765 4321');
    await t.pump(const Duration(milliseconds: 400));
    await _wait(t, 8);
    expect(find.text('+94777654321'), findsOneWidget);
  });
  testWidgets('how long ago', (t) async {
    late BuildContext c;
    await t.pumpWidget(_app(Builder(builder: (x) { c = x; return const SizedBox(); })));
    final now = DateTime(2027, 1, 1, 18, 58);
    String f(DateTime d, [bool clock = false]) => agoText(c, d.millisecondsSinceEpoch, at: now, clock: clock);
    expect(f(DateTime(2027, 1, 1, 18, 40)), '18m');
    expect(f(DateTime(2027, 1, 1, 8, 15)), contains('8:15'));
    expect(f(DateTime(2026, 12, 31, 20, 15)), 'Yesterday'); // 22 hours ago: it said "0d"
    expect(f(DateTime(2026, 12, 31, 20, 15), true), allOf(startsWith('Yesterday'), contains('8:15')));
    expect(f(DateTime(2026, 12, 31, 1, 0)), 'Yesterday');
    expect(f(DateTime(2026, 12, 30, 23, 0)), 'Dec 30');
  });
  test('links and numbers in a message', () {
    List<String> n(String t) => [for (final m in phoneRe.allMatches(t)) m[0]!];
    expect(n('call 0771234567 or +94 77 123 4567, 94771234567.'), ['0771234567', '+94 77 123 4567', '94771234567']);
    expect(n('order 12345678 on 2026-12-31 at 10.30, Rs 1500.00, id A0771234567, 07712345678'), isEmpty);
    expect(inviteOf('https://chat.whatsapp.com/AbCdEf1234567890123456?mode=ac'), 'AbCdEf1234567890123456');
    expect(writeTo('https://wa.me/94771234567?text=Hi%20there'), ('94771234567', 'Hi there'));
    expect(writeTo('wa.me/+94771234567'), ('94771234567', ''));
    expect(writeTo('https://api.whatsapp.com/send?phone=94771234567'), ('94771234567', ''));
    expect(writeTo('https://wa.me/message/ABCDEFGH'), isNull);
    expect(writeTo('https://x.com/94771234567'), isNull);
    expect(firstLink('a (https://x.com/a).'), 'https://x.com/a');
  });
  shot('m2_search', () { Music.I.test([]); return const MusicSearch(); }, then: (t) async {
    expect(t.testTextInput.isVisible, true); // the keyboard is there without another tap
    await t.enterText(find.byType(TextField), 'bathiya santhush');
    await _wait(t);
    expect(find.text('Hitha Nambara Thaleta'), findsOneWidget);
  });
  shot('m2_search_light', () { VC.apply(false); Music.I.test([]); return const MusicSearch(); }, then: (t) async {
    await t.enterText(find.byType(TextField), 'bathiya santhush');
    await _wait(t);
  });
  shot('m2_artists', () { Music.I.test(songs()); return const MusicSearch(); }, then: (t) async {
    await t.enterText(find.byType(TextField), 'bathiya santhush');
    await _wait(t);
    await t.tap(find.text('Artists'));
    await _wait(t);
    expect(find.text('Bathiya Santhush'), findsOneWidget);
  });
  shot('m1_deck', () { Music.I.test(songs(), position: 61000); return const MusicPageHome(); }, then: (t) async {
    addTearDown(() { for (final s in songs()) { if (Music.I.isLiked(s)) Music.I.like(s); } });
    await _wait(t, 8);
    for (final s in songs()) { if (!Music.I.isLiked(s)) Music.I.like(s); }
    await t.fling(find.byType(CustomScrollView).first, const Offset(0, 420), 1200); // pulled down: made again, now with what is liked
    await _wait(t, 24);
    expect(find.text('Daily mix 1'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m1_deck0.png'));
    await t.drag(find.byType(PageView).first, const Offset(-290, 0));
    await _wait(t, 10);
    expect(find.text('Daily mix 1'), findsNothing); // the next one is in the middle now
    expect(find.text('Play'), findsOneWidget);
  });
  shot('m1_notch', () { Music.I.test(songs(), position: 61000); return const MusicPageHome(); }, then: (t) async {
    final r = t.view.devicePixelRatio;
    t.view.padding = t.view.viewPadding = FakeViewPadding(top: 47 * r, bottom: 34 * r);
    addTearDown(() { t.view.resetPadding(); t.view.resetViewPadding(); });
    await _wait(t, 10);
    final glow = find.descendant(of: find.byType(MusicPageHome), matching: find.byType(SongGlow)).first;
    expect(t.getTopLeft(glow).dy, lessThanOrEqualTo(0.5)); // the colours go up behind the clock, without an edge
  });
  shot('m3_next', () { Music.I..test(songs(), position: 84000)..setLook(PlayerLook.vinyl); return const PlayerPage(); }, then: (t) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m3_pile.png'));
    Music.I.test(songs(), i: 1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 110));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m3_moves.png'));
    await _wait(t, 8);
    Music.I.test(songs(), i: 0); // and back
    await t.pump();
    await t.pump(const Duration(milliseconds: 110));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m3_back.png'));
    await _wait(t, 8);
    Music.I.test([songs().first, songs().first, songs().last]); // the same song twice in the list
    await _wait(t, 4);
    Music.I.test([songs().first]); // nothing after it
    await _wait(t, 4);
  });
  shot('m3_black', () { Music.I..test(songs(), i: 3, position: 84000)..setLook(PlayerLook.vinyl)..setSound((x) => x.black = true); return const PlayerPage(); }, then: (t) async => Music.I.setSound((x) => x.black = false));
  shot('m3_paused', () { Music.I..test(songs(), i: 4, position: 84000, on: false)..setLook(PlayerLook.vinyl); return const PlayerPage(); });
  shot('m3_card', () { Music.I..test(songs(), position: 84000)..setLook(PlayerLook.card); return const PlayerPage(); });
  shot('m3_full', () { Music.I..test(songs(), i: 1, position: 84000)..setLook(PlayerLook.full); return const PlayerPage(); });
  shot('m3_vinyl', () { Music.I..test(songs(), i: 2, position: 84000)..setLook(PlayerLook.vinyl); return const PlayerPage(); }, then: (t) async {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m3_record.png'));
    await t.drag(find.byType(PageView), const Offset(-300, 0)); // to the side: the big cover
    await _wait(t, 8);
    expect(Music.I.look, PlayerLook.full);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m3_swiped.png'));
    await t.tap(find.text('Lyrics'));
    await _wait(t, 8);
    await t.tap(find.text('Lyrics'));
    await _wait(t, 4);
    expect(find.byTooltip('Like'), findsOneWidget);
    Music.I.setLook(PlayerLook.vinyl);
  });
  shot('m4_lyrics', () { Music.I.test(songs(), position: 24000, on: false); return const PlayerPage(tab: 1); });
  shot('xa_lyrics_abc', () { Music.I.test(songs(), position: 24000, on: false); return const PlayerPage(tab: 1); }, then: (t) async {
    await t.tap(find.byKey(const ValueKey('abc')));
    await t.pumpAndSettle();
    expect(find.textContaining('hulan'), findsWidgets);
    expect(find.byIcon(Icons.mic_rounded), findsWidgets);
  });
  shot('xa_karaoke', () { Music.I.test(songs(), position: 24000, on: false); return const KaraokePage(); }, then: (t) async {
    await t.tap(find.byKey(const ValueKey('abc'))); // back to Sinhala letters
    await t.pumpAndSettle();
  });
  shot('xa_karaoke_wait', () { Music.I.test(songs(), position: 7600, on: false); return const KaraokePage(); });
  shot('xa_lyric_pick', () { Music.I.test(songs(), position: 24000, on: false); return const PlayerPage(tab: 1); }, then: (t) async {
    await t.tap(find.byIcon(Icons.ios_share_rounded).last);
    await t.pumpAndSettle();
    expect(find.textContaining('1/4'), findsOneWidget);
    await t.tap(find.textContaining('හුළං').last);
    await t.pumpAndSettle();
    expect(find.textContaining('2/4'), findsOneWidget);
  });
  shot('xa_lyric_photo', () { Music.I.test(songs(), position: 24000, on: false); return const PlayerPage(tab: 1); }, then: (t) async {
    await t.tap(find.byIcon(Icons.ios_share_rounded).last);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('හුළං').last);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('2/4'));
    await t.pumpAndSettle();
    expect(find.byType(PicturePage), findsOneWidget);
  });
  shot('xa_sleep', () { Music.I.test(songs(), position: 24000, on: false); return const PlayerPage(); }, then: (t) async {
    addTearDown(() => Music.I.setSleep(null));
    await t.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Sleep timer'));
    await t.pumpAndSettle();
    await t.tap(find.text('30 min'));
    await t.pumpAndSettle();
    expect(Music.I.sleep.value?.minutes, 30);
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
    Music.I.setSleep(null);
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await t.pumpAndSettle();
  });
  test('the music stops when this song ends', () {
    Music.I.test(songs(), position: 20000);
    Music.I.setSleep(0);
    Music.I.pos.value = Music.I.dur - 5000;
    expect(Music.I.sleep.value, isNotNull);
    Music.I.pos.value = Music.I.dur - 500;
    expect(Music.I.sleep.value, isNull);
    expect(Music.I.playing, false);
  });
  test('the words in Latin letters', () {
    for (final (a, b) in [('මං තාම බලාගෙන ඉන්නවා', 'man thaama balaagena innawaa'), ('ආදරෙයි', 'aadareyi'), ('ශ්‍රී ලංකා', 'shree lankaa'), ('வணக்கம்', 'vanakkam'), ('प्यार है', 'pyaar hai'), ('दिल', 'dil'), ('사랑해', 'saranghae'), ('きょう がっこう', 'kyou gakkou'), ('Привет мир', 'Privet mir'), ('Hello 123', 'Hello 123')]) {
      expect(Latin.of(a), b);
    }
    expect(Latin.can('Hello'), false);
  });
  shot('xa_mysound', () { Music.I.test(songs(), position: 61000, on: false); Music.I.sound.use('Bass'); return const SoundPage(); }, then: (t) async {
    await t.scrollUntilVisible(find.textContaining('+ '), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.textContaining('+ '));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'My car');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    if (find.byType(AlertDialog).evaluate().isNotEmpty) { await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).last); await t.pumpAndSettle(); }
    expect(Music.I.mySounds.single['name'], 'My car');
    Music.I.setSound((s) => s.use('Flat'));
    await t.pumpAndSettle();
    await t.tap(find.text('My car'));
    await t.pumpAndSettle();
    expect(Music.I.sound.preset, 'My car');
    expect(Music.I.sound.bass, greaterThan(0));
    addTearDown(() => Music.I..dropSound('My car')..sound.use('Flat')..sound.on = false);
  });
  shot('m5_queue', () { Music.I.test(songs(), position: 24000, on: false); return const PlayerPage(tab: 2); });
  shot('m6_liked', () { Music.I.test([]); for (final s in songs().take(4)) { if (!Music.I.isLiked(s)) Music.I.like(s); } return const SongList.liked(); });
  shot('m2_search_open', () { Music.I.test([]); return const MusicSearch(); }, then: (t) async {
    await _wait(t, 8);
    expect(find.text('Trending'), findsOneWidget); // there at once, before anything is typed
    expect(find.byType(SongRow), findsWidgets);
  });
  for (final (i, n) in const [(1, 'explore'), (2, 'library'), (3, 'friends'), (4, 'boards')]) {
    shot('n${i}_$n', () { Music.I.test(songs(), position: 61000); return MusicPageHome(tab: i); }, then: (t) async => _wait(t, 20));
  }
  shot('n3_friends_light', () { VC.apply(false); return const MusicPageHome(tab: 3); }, then: (t) async {
    await _wait(t, 30);
    expect(find.text('News'), findsOneWidget);
    expect(find.text('1248 members'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/k1_community.png'));
    await t.tap(find.text('Friends'));
    await _wait(t, 8);
    expect(find.text('Chats'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/k2_friends.png'));
    await t.tap(find.text('Community').at(1));
    await _wait(t, 6);
  });
  shot('dr_channel', () => const ChannelPage('general'), then: (t) async {
    await _wait(t, 12);
    await t.enterText(find.byType(TextField), 'මම පස්සේ මේක');
    await _wait(t, 8);
    final all = _comAll;
    await t.pumpWidget(const SizedBox());
    await _wait(t, 12);
    // back in the channel: the words and the messages are there, and only the new ones are asked for
    await t.pumpWidget(_app(const ChannelPage('general')));
    await _wait(t, 2);
    expect(find.text('මම පස්සේ මේක'), findsOneWidget);
    expect(find.textContaining('this one is so good', findRichText: true), findsOneWidget);
    await _wait(t, 8);
    expect(_comAll, all);
    expect(_comNew, greaterThan(0));
    // in the list the channel stands on top with its draft
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const MusicPageHome(tab: 3)));
    await _wait(t, 30);
    expect(find.textContaining('Draft: මම පස්සේ මේක', findRichText: true), findsOneWidget);
    addTearDown(() => Drafts.set('com', 'general', ''));
  });
  shot('dr_chats', () { _rt = true; return const ChatPage(jid: '94770000007@s.whatsapp.net', name: 'Ruwan'); }, then: (t) async {
    addTearDown(() => _rt = false);
    await _wait(t, 8);
    await t.enterText(find.byType(TextField).first, 'හෙට එනවා කියලා');
    await _wait(t, 3);
    await t.pumpWidget(const SizedBox()); // gone back before anything was sent
    await _wait(t, 3);
    expect(Drafts.of(BotApi.I.number, '94770000007@s.whatsapp.net'), 'හෙට එනවා කියලා');
    await t.pumpWidget(_app(const ChatsPage()));
    await _wait(t, 10);
    expect(find.text('Draft:'), findsOneWidget);
    expect(t.getTopLeft(find.textContaining('Ruwan Silva').last).dy, lessThan(t.getTopLeft(find.text('Sahan').last).dy)); // above the newest chat
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/dr_list.png'));
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const ChatPage(jid: '94770000007@s.whatsapp.net', name: 'Ruwan')));
    await _wait(t, 8);
    expect(find.text('හෙට එනවා කියලා'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '');
    await _wait(t, 8);
    expect(Drafts.of(BotApi.I.number, '94770000007@s.whatsapp.net'), '');
  });
  shot('k1_community_dark', () { VC.apply(true); return const MusicPageHome(tab: 3); }, then: (t) async => _wait(t, 30));
  shot('k3_channel', () => const ChannelPage('general'), then: (t) async {
    await _wait(t, 12);
    expect(find.textContaining('this one is so good', findRichText: true), findsOneWidget);
    expect(find.text('Team'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/k3_channel_1.png'));
    _comSent.clear();
    await t.enterText(find.byType(TextField), 'hello all');
    await _wait(t, 2);
    await t.tap(find.byIcon(Icons.send_rounded));
    await _wait(t, 10);
    expect(_comSent.single['text'], 'hello all');
    expect(find.textContaining('hello all', findRichText: true), findsOneWidget);
    await t.longPress(find.textContaining('Update the app', findRichText: true));
    await _wait(t, 8);
    expect(find.text('Reply'), findsOneWidget);
    expect(find.text('Report'), findsOneWidget);
    expect(find.text('Pin'), findsNothing); // only for the team
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/k4_hold.png'));
    await t.tap(find.text('Reply'));
    await _wait(t, 8);
    expect(find.textContaining('sahan99: Update the app'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });
  shot('k3_channel_dark', () { VC.apply(true); return const ChannelPage('music'); }, then: (t) async => _wait(t, 12));
  shot('k5_news', () => const ChannelPage('news'), then: (t) async { await _wait(t, 12); expect(find.byType(TextField), findsNothing); });
  shot('k6_out', () { _comIn = false; return const ChannelPage('general'); }, then: (t) async {
    await _wait(t, 12);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.text('Join'));
    await _wait(t, 20);
    expect(find.byType(TextField), findsOneWidget);
    _comIn = true;
  });
  for (final pro in const ['a1', 'a2']) { shot('mk_person_$pro', () => PersonPage(pro)); }
  shot('mk_members_l', () { VC.apply(false); return const MembersPage(); });
  shot('k7_members', () => const MembersPage(), then: (t) async { await _wait(t, 8); expect(find.text('Helper'), findsOneWidget); expect(find.text('Chat'), findsNWidgets(2)); });
  shot('k8_picksong', () { Music.I.test(songs()); return const PickSong(); });
  for (final d in const [false, true]) {
    shot('r1_songs${d ? '_dark' : ''}', () { VC.apply(d); Music.I.test(songs(), position: 61000); return const MusicPageHome(); }, then: (t) async {
      await _wait(t, 20);
      for (final (i, y) in const [(1, 420.0), (2, 620.0), (3, 620.0)]) {
        await t.dragFrom(const Offset(20, 560), Offset(0, -y));
        await _wait(t, 8);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/r1_songs${d ? '_dark' : ''}_$i.png'));
      }
    });
  }
  test('rows that never end, and nothing of yesterday', () => http.runWithClient(() async {
    SharedPreferences.setMockInitialValues({'musicShown': 'AAAAAAAAAAA,${Shown.today() - 2};BBBBBBBBBBB,${Shown.today() - 40}'});
    Shown.I.start(await SharedPreferences.getInstance());
    expect(Shown.I.old('AAAAAAAAAAA') || Shown.I.old('ADZM3ZcY-DY') == false, true);
    Shelf.fresh();
    final a = Shelf('x', const ['one', 'two']);
    await a.more();
    expect(a.songs, isNotEmpty);
    final first = a.songs.first, b = Shelf('y', const ['one']);
    await b.more();
    expect(b.songs.where(a.songs.contains), isEmpty); // not in two rows
    for (var i = 0; i < 40 && !a.dry; i++) {
      await a.more();
    }
    expect(a.songs.map((s) => s.id).toSet().length, a.songs.length);
    Shelf.fresh();
    Shown.I.put(first.id, Shown.today() - 1); // seen yesterday
    final c = Shelf('z', const ['one', 'two']);
    await c.more();
    expect(c.songs.contains(first), false);
    Shown.I.put(first.id, Shown.today());
    Shelf.fresh();
    final d = Shelf('z', const ['one', 'two']);
    await d.more();
    expect(d.songs.contains(first), true); // seen today: it stays today
  }, () => _mock));
  shot('n5_join', () { _zenNew = true; return const MusicPageHome(tab: 3); }, then: (t) async {
    await _wait(t, 6);
    await t.enterText(find.byType(TextField), 'kasun');
    await _wait(t, 6);
    expect(find.text('That name is taken.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'shamar_s');
    await _wait(t, 6);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    _zenNew = false;
  });
  shot('n6_chat', () => const FriendChat({'id': 'a1', 'name': 'nimali', 'pv': 0}), then: (t) async {
    await _wait(t, 60);
    expect(find.text('මේක අහලා බලන්න'), findsWidgets);
    expect(find.text('Wow!'), findsOneWidget);
    expect(find.text('For your old phone'), findsOneWidget); // the one that was changed on the way does not open
    expect(find.text('changed on the way'), findsNothing);
    _zenSent.clear();
    await t.enterText(find.byType(TextField), 'secret words');
    await _wait(t, 1);
    await t.tap(find.byIcon(Icons.send_rounded));
    await _wait(t, 30);
    expect(jsonEncode(_zenSent.single), isNot(contains('secret'))); // the server never sees it
    expect((await _friendOpens('${_zenSent.single['box']}'))['x'], 'secret words');
    expect(find.text('secret words'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });
  shot('n7_profile', () => const PersonPage('a1'), then: (t) async => expect(find.text('@nimali'), findsOneWidget));
  shot('n8_jam', () { _jamOn = true; Music.I.test(songs(), position: 61000); return const Scaffold(body: Text('jam')); }, then: (t) async {
    await Jam.I.join(jam: 'j1');
    t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => const JamPage()));
    await _wait(t, 8);
    expect(find.text('482913'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/n8_jam_in.png'));
    _jamOn = false;
    Jam.I.over();
    await t.pump(const Duration(seconds: 20));
  });
  shot('n9_sound', () { Music.I.test(songs(), position: 61000, on: false); Music.I.sound.use('8D'); return const SoundPage(); }, then: (t) async => Music.I.sound..use('Flat')..on = false);
  shot('n9_mix', () { Music.I.test(songs()); Music.I.sound.mix = 'cross'; return const MixPage(); }, then: (t) async => Music.I.sound.mix = 'off');
  shot('n9_settings', () { Music.I.test([]); return const MusicSettings(); });
  shot('xa_wrapped_photo', () {
    for (final (i, s) in songs().take(6).indexed) {
      Taste.I.add(s, 3000000 - i * 400000, fresh: true);
    }
    return const WrappedPage();
  }, then: (t) async {
    await t.tap(find.byIcon(Icons.ios_share_rounded));
    await t.pumpAndSettle();
    expect(find.byType(PicturePage), findsOneWidget);
  });
  shot('n9_wrapped', () {
    for (final (i, s) in songs().take(6).indexed) {
      Taste.I.add(s, 3000000 - i * 400000, fresh: true);
    }
    return const WrappedPage();
  });
  shot('n9_bring', () => const BringList());
  test('mood', () async {
    Song s(String t, [String a = 'x']) => Song(id: t, title: t, artist: a);
    expect(Feel.of(s('Mage Adare')), Mood.love);
    expect(Feel.of(s('Sad Song')), Mood.sad);
    expect(Feel.of(s('Baila Nonstop')), Mood.party);
    final l = Feel.near(s('Dukin Inna'), [s('DJ Remix'), s('A'), s('Kandulu sad'), s('B'), s('C'), s('D'), s('E'), s('F')]);
    expect(l.first.title, 'Kandulu sad');
    expect(l.any((x) => x.title == 'DJ Remix'), false); // no party song after a sad one
  });
  test('a message goes again when the net was gone, never twice', () async {
    var knows = false, dead = 0;
    final cids = <String>[];
    final c = MockClient((r) async {
      final b = jsonDecode(r.body) as Map;
      if (r.url.path == '/api/chat/send') cids.add('${b['cid']}');
      if (dead > 0) {
        dead--;
        throw const SocketException('gone');
      }
      return http.Response('{"ok":true}', 200, headers: {'content-type': 'application/json', if (knows) 'x-once': '1'});
    });
    await http.runWithClient(() async {
      dead = 1;
      await expectLater(BotApi.I.runOnce('m0', () => BotApi.I.chatSend('a@s', 'x'), () => true), throwsA(isA<BotError>())); // an older server: not again
      expect(cids, ['m0']);
      knows = true;
      await BotApi.I.runOnce('m1', () => BotApi.I.chatSend('a@s', 'x'), () => true);
      cids.clear();
      dead = 2;
      expect((await BotApi.I.runOnce('m2', () => BotApi.I.chatSend('a@s', 'x'), () => true))['ok'], true);
      expect(cids, ['m2', 'm2', 'm2']);
      cids.clear();
      dead = 9;
      await expectLater(BotApi.I.runOnce('m3', () => BotApi.I.chatSend('a@s', 'x'), () => cids.length < 2), throwsA(isA<BotError>())); // deleted meanwhile
      expect(cids.length, 2);
    }, () => c);
  });
  test('the own vibe', () async {
    Song s(String t, String a) => Song(id: t.padRight(11, '_'), title: t, artist: a, ms: 200000);
    SharedPreferences.setMockInitialValues({});
    final was = Vibe.make(DateTime.now().millisecondsSinceEpoch ~/ 60000);
    for (var i = 0; i < 12; i++) {
      Taste.I.add(s('V$i', 'Vibe Singer'), 900000, fresh: true);
      Taste.I.add(s('N$i', 'Other Man'), 4000, fresh: true); // skipped every time
    }
    Taste.I.add(s('end', 'x'), 900000, fresh: true);
    final v = Vibe.make(DateTime.now().millisecondsSinceEpoch ~/ 60000);
    expect(was.of(s('new', 'Vibe Singer')), 0);
    expect(v.of(s('new', 'Vibe Singer')), greaterThan(.5));
    expect(v.of(s('new', 'Other Man')), lessThan(0));
    expect(v.of(s('N1', 'Other Man')), lessThan(-2));
    final l = v.order([s('o', 'Other Man'), s('p', 'P'), s('q', 'Q'), s('a', 'Vibe Singer'), s('b', 'Vibe Singer'), s('r', 'R')]);
    expect(l.length, 6);
    expect(l.first.artist, 'Vibe Singer');
    expect(l[1].artist, isNot('Vibe Singer')); // never twice in a row
    expect(l.last.artist, 'Other Man');
    expect(Feel.tongue(s('Kabira', 'Arijit Singh')), 'hindi');
    expect(Feel.tongue(s('Manike', 'Yohani')), 'sinhala');
    expect(Feel.tongueOf('aluth sindu 2026'), 'sinhala');
    Vibe.forget();
  });
  test('Trending is new every time', () => http.runWithClient(() async {
    Shelf.fresh();
    Shelf t(int turn) => Shelf('Trending', const ['new sinhala songs', 'viral hits', 'new tamil songs'], turn: turn, quick: true);
    final a = t(0), b = t(1);
    await a.more(4);
    await b.more(4);
    expect(a.songs, isNotEmpty);
    expect(b.songs, isNotEmpty);
    expect(b.songs.where(a.songs.contains), isEmpty);
    final hot = [for (var i = 0; i < 5; i++) Song(id: 'hot_______$i', title: 'Hot $i', artist: 'H', thumb: 'x', ms: 200000)];
    b.put(hot);
    expect(b.songs.where(hot.contains).length, 3);
    expect(b.songs.first, hot.first);
  }, () => _mock));
  final steadyOff = Map.of(_steady);
  shot('sn1_off', () { Steady.proTest = false; _steady = Map.of(steadyOff); return const SteadyPage(); }, then: (t) async {
    await t.tap(find.text('10s'));
    await _wait(t, 3);
    expect(_steadySet['speed'], 10);
    _steadyDid.clear();
    await t.tap(find.byIcon(Icons.power_settings_new_rounded));
    await _wait(t, 8);
    expect(_steadyDid, isEmpty); // the first time it says that it costs battery
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/sn1_popup.png'));
    await t.tap(find.text('Turn on'));
    await _wait(t, 8);
    expect(_steadyDid, ['start']);
  });
  shot('sn2_on', () { _steady = {...steadyOff, 'on': true, 'state': 'live', 'ping': 46, 'down': 2430000, 'up': 86000}; return const SteadyPage(); }, then: (t) async => expect(find.text('46'), findsOneWidget));
  shot('sn2_pro', () { _steady = {...steadyOff, 'on': true, 'state': 'live', 'ping': 46, 'down': 2430000, 'up': 86000, 'auto': true, 'speed': 0}; Steady.proTest = true; return const SteadyPage(); }, then: (t) async {
    addTearDown(() => Steady.proTest = null);
    expect(find.text('Get Pro'), findsNothing);
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
  });
  testWidgets('Pro (one app) opens SteadyNet, not only Premium', (t) async {
    SharedPreferences.setMockInitialValues({'botPacks': <String>['wa']});
    await BotApi.I.init();
    await AccountApi.I.init();
    Steady.proTest = null;
    expect(Steady.pro, true);
    await (await SharedPreferences.getInstance()).setStringList('botPacks', const []);
    expect(Steady.pro, false);
  });
  shot('sn2_light', () { Steady.proTest = false; VC.apply(false); _steady = {...steadyOff, 'on': true, 'state': 'live', 'ping': 46}; return const SteadyPage(); }, then: (t) async {
    await t.scrollUntilVisible(find.text('Get Pro'), 120, scrollable: find.byType(Scrollable).first);
  });
  shot('sn3_stuck', () { Steady.proTest = null; VC.apply(true); _steady = {...steadyOff, 'on': true, 'state': 'stuck'}; return const SteadyPage(); }, then: (t) async { expect(find.text('The net is stuck'), findsOneWidget); });
  shot('sn4_allow', () { _steady = Map.of(steadyOff); return const SteadyTouchPage(); }, then: (t) async { _steadyDid.clear(); await t.tap(find.text('Open settings')); expect(_steadyDid, ['touch']); });
  shot('sn5_games', () => const SteadyGames(), then: (t) async => expect(find.text('Free Fire'), findsOneWidget));
  shot('sn6_report', () => SteadyReport({'days': [{'d': '2026-12-30', 'stuck': 4, 'self': 1, 'fixed': 3, 'sum': 9000, 'n': 200}, {'d': '2026-12-31', 'stuck': 2, 'self': 1, 'fixed': 1, 'sum': 5200, 'n': 110}]}), then: (t) async => expect(find.text('6'), findsNWidgets(2)));
  void apple(List<int> answers) {
    Steady.ios = true;
    SteadyIos.I.reset();
    var i = 0;
    SteadyIos.fake = () async => answers[(i++).clamp(0, answers.length - 1)];
    addTearDown(() { Steady.ios = false; SteadyIos.fake = null; SteadyIos.I.reset(); });
  }
  shot('sn8_iphone', () { apple([52, 48, 61, -1, -1, 44]); return const SteadyPage(); }, then: (t) async {
    expect(find.text('Works while Zonara is open'), findsOneWidget);
    for (final x in ['Smart', 'Game mode', 'Auto refresh', 'Own address', 'Last 7 days', 'Download']) {
      expect(find.text(x), findsNothing); // an iPhone cannot do these
    }
    await t.tap(find.byIcon(Icons.power_settings_new_rounded));
    await _wait(t, 20);
    expect(find.text('Net is on'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/sn8_iphone_on.png'));
    for (var i = 0; i < 25; i++) { await t.pump(const Duration(seconds: 1)); }
    final v = await SteadyIos.I.view();
    expect((v['pings'] as List).length, greaterThan(4));
    expect([for (final x in v['log'] as List) (x as Map)['t']], contains('stuck'));
    expect(v['state'], 'live'); // it came back
    await SteadyIos.I.power(false);
    await _wait(t, 3);
    expect((await SteadyIos.I.view())['state'], 'off');
  });
  shot('sn9_shortcut', () { apple([50]); return const SteadyShortcutPage(); }, then: (t) async => expect(find.text('Name it Zonara'), findsOneWidget));
  shot('sn7_log', () { _steady = {...steadyOff, 'on': true}; return const SteadyLog(); });
  shot('m8_home_down', () { _musicDown = true; Music.I.test(songsNow(), position: 61000); Music.I.recent = songsNow(); SharedPreferences.setMockInitialValues({'accountToken': 'x', 'accountEmail': 'nimal@gmail.com', 'accountProvider': 'google', 'musicRecent': jsonEncode([for (final x in songsNow()) x.toJson()])}); return const MusicPageHome(); }, then: (t) async {
    addTearDown(() => _musicDown = false);
    await _wait(t, 12);
    expect(find.text('No internet. Try again.'), findsNothing); // his own songs stand there instead
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/m8_home_down1.png'));
    _musicDown = false;
  });
  shot('m7_down', () { _musicDown = true; Music.I.test([]); return const SongList('Hindi', _none); }, then: (t) async { expect(find.text('Try again'), findsOneWidget); _musicDown = false; });
  shot('9_voice', () => const VoicePage());
  shot('8_line', () { _help = 'line'; return const ThreadScreen(threadId: 'x', helpMode: true); }, then: (t) async {
    addTearDown(() => _help = '');
    expect(find.text('Your number is 3'), findsOneWidget);
  });
  shot('8_live', () { _help = 'live'; return const ThreadScreen(threadId: 'x', helpMode: true); }, then: (t) async {
    addTearDown(() => _help = '');
    expect(find.text('Shamzzz team is in the chat'), findsOneWidget);
  });
  shot('8_support', () => const ThreadScreen(threadId: 'x', helpMode: true));
  shot('4_wallet', () => const WalletScreen());
  shot('5_offer', () { appUpdater.available.value = {'code': 999, 'name': '9.9.9', 'notes': '', 'url': 'https://worker.test/apk'}; return Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => appUpdater.offer(c), child: const Text('go'))))); }, then: (t) async {
    addTearDown(() => appUpdater.available.value = null);
    final p = await SharedPreferences.getInstance();
    await p.remove('upd_later_at');
    Future<void> go() async { await t.tap(find.text('go'), warnIfMissed: false); await _wait(t, 6); }
    await go();
    expect(find.byType(UpdateAsk), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/5_offer_open.png'));
    await t.tap(find.text('Later'));
    await _wait(t, 6);
    await go();
    expect(find.byType(UpdateAsk), findsNothing); // not at once again
    await p.setInt('upd_later_at', DateTime.now().millisecondsSinceEpoch - 31 * 60000);
    await go();
    expect(find.byType(UpdateAsk), findsOneWidget); // after 30 minutes
    await t.tap(find.text('Later'));
    await _wait(t, 6);
  });
  shot('5_update_new', () => IphoneUpdatePage(updater: appUpdater));
  shot('6_update_none', () {
    _latest = 14;
    return IphoneUpdatePage(updater: appUpdater);
  });
  // every page on a small phone, an iPhone 8 Plus and a phone with big letters, in both languages: nothing may run out of its place
  final pages = <String, Widget Function()>{
    'steady': () => const SteadyPage(),
    'steadyAllow': () => const SteadyTouchPage(),
    'steadyShortcut': () => const SteadyShortcutPage(),
    'auth': () => AuthScreen(onDone: () {}),
    'wait': () => LoginWaitScreen(wait: w1, onDone: () {}),
    'email': () => LoginWaitScreen(wait: w2, onDone: () {}),
    'mailfail': () => LoginWaitScreen(wait: const LoginWait(poll: 'x', byEmail: true, left: 871, againIn: 0, failed: true, email: 'ni••••@gmail.com'), onDone: () {}),
    'ask': () => const Scaffold(body: LoginAskBox(device: 'Samsung Galaxy S23 Ultra 5G')),
    'paused': () => BlockedScreen(kind: BlockKind.stopped, message: 'Zanebot is being updated. We will be back in about 20 minutes. Thank you for waiting.', onRetry: () {}),
    'banned': () => BlockedScreen(kind: BlockKind.banned, message: '', onRetry: () {}),
    'old': () => BlockedScreen(kind: BlockKind.update, message: '', onRetry: () {}),
    'offline': () => OfflineScreen(onRetry: () {}),
    'bots': () => const Scaffold(body: HomeScreen()),
    'settings': () => const Scaffold(body: SettingsScreen()),
    'game': () => const GamePage(),
    'gametools': () => const GameTools(shizuku: false, set: {}),
    'gametools': () => const GameTools(shizuku: true, set: {}),
    'gameguide': () => const GameAccessPage(),
    'wallet': () => const WalletScreen(),
    'topup': () => const TopUpScreen(),
    'buy': () => const BuyScreen(),
    'pro': () => const ProPage(),
    'invite': () => const InviteScreen(),
    'forgot': () => const ForgotPasswordScreen(),
    'code': () => SignupOtpScreen(email: 'nimal.perera.colombo@gmail.com', onDone: () {}),
    'manage': () => const WhatsAppManagePage(),
    'homesong': () { _managing = true; Music.I.test(songsNow(), position: 61000); return const Scaffold(body: HomeScreen()); },
    'homewa': () { _managing = true; homeOpen.value = 'wa'; Music.I.test(songsNow(), position: 61000); return const Scaffold(body: HomeScreen()); },
    'homelink': () { _loggedOut = true; homeOpen.value = 'wa'; return const Scaffold(body: HomeScreen()); },
    'chats': () { _loggedOut = false; return const Scaffold(body: ChatsTab()); },
    'cmd': () => const CmdPage(),
    'player': () { Music.I.test(songsNow(), position: 61000); return const PlayerPage(); },
    'auto': () => const AutomaticPage(),
    'help': () => const HelpChatScreen(),
    'about': () => Scaffold(body: Builder(builder: (c) { WidgetsBinding.instance.addPostFrameCallback((_) => showAbout(c)); return const SizedBox.expand(); })),
    'splash': () => const SplashScreen(),
    'contact': () => const ContactScreen(),
    'welcome': () => const WelcomePage(),
    'search': () => const ChatSearchPage(),
    'whatsnew': () => const WhatsNewPage(),
    'poll': () => Scaffold(body: Align(alignment: Alignment.bottomCenter, child: PollSheet(Map.of(_pollNow)))),
    'v2ray': () { _v2ray = {..._v2rayConnected, 'now': _now2, 'endsAt': _now2 + 9 * 86400000}; return const V2RayPage(); },
    'mhome': () => const MusicPageHome(),
    'mexplore': () => const MusicPageHome(tab: 1),
    'mlibrary': () => const MusicPageHome(tab: 2),
    'mfriends': () => const MusicPageHome(tab: 3),
    'mboards': () => const MusicPageHome(tab: 4),
    'mjoin': () { _zenNew = true; return const MusicPageHome(tab: 3); },
    'mchat': () => const FriendChat({'id': 'a1', 'name': 'nimali', 'pv': 0}),
    'mperson': () => const PersonPage('a1'),
    'mchannel': () => const ChannelPage('general'),
    'mmembers': () => const MembersPage(),
    'mpick': () => const PickSong(),
    'msound': () => const SoundPage(),
    'mmix': () => const MixPage(),
    'mset': () => const MusicSettings(),
    'mwrap': () => const WrappedPage(),
    'mkaraoke': () { Music.I.test(songsNow(), position: 24000, on: false); return const KaraokePage(); },
    'mlines': () => LyricPick(songsNow().first, const [LyricLine(1, 'හුළං හමනවා කන්ද උඩින්'), LyricLine(2, 'A long line of a song that goes on and on until the end of the page')], from: 1),
    'mbring': () => const BringList(),
    'code2': () => const PromoCodeScreen(),
    'iupdate': () => IphoneUpdatePage(updater: appUpdater),
  };
  // the tools of the bot: the same looks, and the keyboard below
  final tools = <String, Widget Function()>{
    't_telegram': () => const TelegramManagePage(),
    't_secret': () => const SecretPage(),
    't_stego': () => const StegoPage(),
    't_boom': () => const BoomPage(),
    't_prank': () => const PrankPage(),
    't_password': () => const PasswordPage(),
    't_bulk': () => const BulkPage(),
    't_replies': () => const RepliesPage(),
    't_commands': () => const CommandsPage(),
    't_check': () => const NumberCheckerScreen(),
    't_sound': () => const SoundStickerPage(),
    't_video': () => const ChatVideoPage(),
    't_call': () => const VideoCallPage(),
    't_seen': () => const LastSeenPage(),
    't_report': () => const ReportPage(),
    't_tg': () => const TgAccountPage(),
    't_deleted': () => const DeletedPage(),
    't_once': () => const ViewOncePage(),
    't_status': () => const StatusesPage(),
    't_calls': () => const CallsPage(),
    't_blocked': () => const BlockedPage(),
    't_mine': () => const MyMessagesScreen(),
    't_chat': () => const ChatPage(jid: '94770000000@s.whatsapp.net', name: 'Kasun'),
  };
  pages.addAll(tools);
  for (final e in pages.entries) {
    testWidgets('size ${e.key}', (t) => http.runWithClient(() async {
          final old = FlutterError.onError;
          var at = '';
          final said = <String>{};
          FlutterError.onError = (d) {
            final m = d.exceptionAsString().split('\n').first;
            if (said.add('$at$m')) debugPrint('SIZE-ERROR ${e.key} $at: $m ${d.context ?? ''}');
          };
          try {
            for (final (w, h, scale) in const [(320.0, 568.0, 1.0), (414.0, 736.0, 1.0), (360.0, 640.0, 1.3)]) {
              for (final l in const ['en', 'ta']) {
                at = '${w.toInt()} x$scale $l';
                await _start(t, login: !const ['auth', 'wait', 'email', 'mailfail', 'forgot', 'code'].contains(e.key));
                Lang.I.code = l;
                t.view.physicalSize = Size(w * 2, h * 2);
                t.platformDispatcher.textScaleFactorTestValue = scale;
                await t.pumpWidget(_app(e.value()));
                await _wait(t, e.key == 'mchat' || e.key == 'mfriends' ? 40 : e.key.startsWith('home') || e.key == 'about' || e.key == 'splash' ? 24 : 6);
                for (final x in const ['wait', 'email', 'mailfail', 'paused', 'banned', 'old', 'offline']) {
                  if (x != e.key) continue;
                  final f = find.byType(IconBubble);
                  if (f.evaluate().isNotEmpty && (t.getCenter(f.first).dx - w / 2).abs() > 1) debugPrint('SIZE-ERROR ${e.key} $at: not in the middle');
                }
                if (l == 'en' || w == 320) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/z_${e.key}_${w.toInt()}_$l.png'));
                await t.pumpWidget(const SizedBox());
                await _wait(t, 1);
              }
            }
            _zenNew = _managing = _loggedOut = false;
            await t.pump(const Duration(seconds: 32)); // a waiting request
            debugPrint('SIZES ${e.key} seen');
          } finally {
            t.platformDispatcher.clearTextScaleFactorTestValue();
            Lang.I.code = 'en';
            FlutterError.onError = old;
          }
        }, () => _mock));
  }
  // the keyboard comes up in every box that can be written in: the box must keep it, and must not lie under it
  for (final e in pages.entries) {
    testWidgets('keyboard ${e.key}', (t) => http.runWithClient(() async {
          final old = FlutterError.onError;
          final bad = <String>[];
          FlutterError.onError = (d) => debugPrint('KEYS ${e.key} threw ${d.exceptionAsString().split('\n').first}');
          try {
            for (final (w, h) in const [(360.0, 640.0), (360.0, 720.0), (360.0, 800.0), (412.0, 915.0)]) {
              if (h != 800 && !e.key.startsWith('home')) continue;
              await _start(t, login: !const ['auth', 'wait', 'email', 'mailfail', 'forgot', 'code'].contains(e.key));
              t.view.physicalSize = Size(w * 2, h * 2);
              t.view.devicePixelRatio = 2;
              t.view.padding = const FakeViewPadding(top: 48);
              await t.pumpWidget(_app(e.value()));
              await _wait(t, e.key.startsWith('home') ? 24 : 8);
              final f = find.byType(EditableText).hitTestable();
              for (var i = 0; i < f.evaluate().length && i < 3; i++) {
                final box = t.state<EditableTextState>(f.at(i));
                await t.tapAt(t.getCenter(f.at(i)));
                await t.pump(const Duration(milliseconds: 50));
                final first = box.widget.focusNode.hasFocus;
                for (final k in const [80.0, 180.0, 300.0]) { // it slides up
                  t.view.viewInsets = FakeViewPadding(bottom: k * 2);
                  await t.pump(const Duration(milliseconds: 60));
                }
                await _wait(t, 5);
                final now = find.byType(EditableText).evaluate().map((x) => (x as StatefulElement).state as EditableTextState).where((x) => x.widget.focusNode.hasFocus).firstOrNull;
                final low = now == null ? 0.0 : (now.context.findRenderObject()! as RenderBox).localToGlobal(Offset(0, (now.context.findRenderObject()! as RenderBox).size.height)).dy;
                final good = first && now != null && box.mounted && t.testTextInput.isVisible && low <= h - 300 + 1;
                debugPrint('KEYS ${e.key} ${w.toInt()}x${h.toInt()} box $i: ${good ? 'fine' : 'BAD'} (focus at the tap $first, after $now, same box ${box.mounted}, keyboard ${t.testTextInput.isVisible}, bottom ${low.round()} of ${(h - 300).round()})'.replaceAll(RegExp(r'EditableTextState#\w+\([^)]*\)*'), 'yes'));
                if (!good) bad.add('${e.key} $i');
                if (!good && e.key.startsWith('home')) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/keys_${e.key}_${h.toInt()}.png'));
                FocusManager.instance.primaryFocus?.unfocus();
                t.view.viewInsets = FakeViewPadding.zero;
                await _wait(t, 5);
              }
              await t.pumpWidget(const SizedBox());
              await _wait(t, 1);
            }
            _zenNew = _managing = _loggedOut = false;
            await t.pump(const Duration(seconds: 32));
          } finally {
            t.view.resetViewInsets();
            t.view.resetPadding();
            FlutterError.onError = old;
            if (e.key.startsWith('home')) expect(bad, isEmpty);
          }
        }, () => _mock));
  }
  testWidgets('promo code', (t) => http.runWithClient(() async {
        for (final l in const ['en']) {
          await _start(t);
          Lang.I.code = l;
          await t.pumpWidget(_app(Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => askPromoCodeIfNew(c), child: const Text('go'))))));
          await t.tap(find.text('go'));
          await _wait(t, 5);
          expect(find.byType(PromoCodeScreen), findsOneWidget);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pc_ask_$l.png'));
          await t.enterText(find.byType(TextField), 'nope');
          await t.tap(find.byType(FilledButton));
          await _wait(t, 4);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pc_bad_$l.png'));
          await t.enterText(find.byType(TextField), 'kasun10');
          await t.tap(find.byType(FilledButton));
          await _wait(t, 4);
          expect(find.text('KASUN10'), findsOneWidget);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pc_ok_$l.png'));
          await t.tap(find.byType(FilledButton));
          await _wait(t, 4);
          expect(find.text('go'), findsOneWidget);
          expect(_skips, 0);
          await t.tap(find.text('go'));
          await _wait(t, 4);
          await t.tap(find.byType(TextButton));
          await _wait(t, 4);
          expect(find.text('go'), findsOneWidget);
          expect(_skips, 1);
          _skips = 0;
          await t.pumpWidget(const SizedBox());
          await _wait(t, 1);
        }
        Lang.I.code = 'en';
      }, () => _mock));
  testWidgets('log out with a bot', (t) => http.runWithClient(() async {
        for (final l in const ['en']) {
          await _start(t);
          Lang.I.code = l;
          await t.runAsync(() => BotApi.I.refreshDevicePro());
          await t.pumpWidget(_app(const Scaffold(body: SettingsScreen())));
          await _wait(t, 4);
          await t.scrollUntilVisible(find.byIcon(Icons.logout_rounded), 300, scrollable: find.byType(Scrollable).first);
          await _wait(t, 1);
          await t.ensureVisible(find.byIcon(Icons.logout_rounded));
          await _wait(t, 1);
          await t.tap(find.byIcon(Icons.logout_rounded));
          await _wait(t, 3);
          expect(find.byIcon(Icons.link_off_rounded), findsOneWidget);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/lo_$l.png'));
          await t.pumpWidget(const SizedBox());
          await _wait(t, 1);
        }
        Lang.I.code = 'en';
      }, () => _mock));
  testWidgets('days inside a package', (t) => http.runWithClient(() async {
        for (final l in const ['en']) {
          await _start(t);
          Lang.I.code = l;
          t.view.physicalSize = const Size(780, 2300);
          t.view.devicePixelRatio = 2;
          await t.pumpWidget(_app(const BuyScreen()));
          await _wait(t, 5);
          String total() => (t.widget(find.byKey(const ValueKey('total'))) as Text).data!;
          expect(total(), 'Rs. 50'); // the first package is chosen
          expect(find.byType(DaysPicker), findsOneWidget);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pk_${l}0.png'));
          for (var k = 0; k < 2; k++) {
            await t.tap(find.byIcon(Icons.add_rounded));
            await _wait(t, 1);
          }
          expect(total(), 'Rs. 150'); // 3 days x 50
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pk_${l}1.png'));
          await t.tap(find.byKey(const ValueKey('pack-1')));
          await _wait(t, 3);
          expect(find.byType(DaysPicker), findsOneWidget);
          expect(total(), 'Rs. 350'); // it starts at its own days
          for (var k = 0; k < 3; k++) {
            await t.tap(find.byIcon(Icons.add_rounded));
            await _wait(t, 1);
          }
          expect(total(), 'Rs. 500'); // 10 days x 50
          expect(find.textContaining('MONTHLY gives you'), findsOneWidget);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pk_${l}2.png'));
          await t.tap(find.textContaining('MONTHLY gives you')); // a tap on it takes that one
          await _wait(t, 3);
          expect(total(), 'Rs. 500');
          expect(find.text('30 days'), findsOneWidget);
          await t.pumpWidget(const SizedBox());
          await _wait(t, 1);
        }
        Lang.I.code = 'en';
        _code = true;
        await _start(t);
        t.view.physicalSize = const Size(780, 2300);
        t.view.devicePixelRatio = 2;
        await t.pumpWidget(_app(const BuyScreen()));
        await _wait(t, 5);
        await t.tap(find.byKey(const ValueKey('pack-1')));
        await _wait(t, 3);
        await t.tap(find.byIcon(Icons.add_rounded));
        await _wait(t, 2);
        expect((t.widget(find.byKey(const ValueKey('total'))) as Text).data, 'Rs. 360'); // 8 days = 400, minus 10%
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pk_code.png'));
        await t.tap(find.textContaining('Continue'));
        await _wait(t, 4);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pk_pay.png'));
        await t.tap(find.descendant(of: find.byType(PlanButton), matching: find.textContaining('360')));
        await _wait(t, 3);
        await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).last);
        await _wait(t, 4);
        expect([_paid['days'], _paid['price'], _paid['offerId'], _paid['promo']], [8, 360, 'w1', 'KASUN10']);
        _code = false;
        await t.pumpWidget(const SizedBox());
        await _wait(t, 1);
      }, () => _mock));
  testWidgets('claim, then pay', (t) => http.runWithClient(() async {
        _ways = true;
        await _start(t);
        t.view.physicalSize = const Size(780, 1690);
        t.view.devicePixelRatio = 2;
        await t.pumpWidget(_app(const BuyScreen()));
        await _wait(t, 5);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/py_1.png'));
        expect(find.text('Rs. 350'), findsOneWidget);
        await t.tap(find.text('Claim'));
        await _wait(t, 5);
        expect(find.text('Rs. 280'), findsOneWidget); // 20% off at once
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/py_2.png'));
        await t.ensureVisible(find.byKey(const ValueKey('pack-1')));
        await t.tap(find.byKey(const ValueKey('pack-1')));
        await _wait(t, 3);
        await t.tap(find.textContaining('Continue'));
        await _wait(t, 5);
        await t.tap(find.text('Bank transfer'));
        await _wait(t, 5);
        expect(find.byIcon(Icons.add_photo_alternate_rounded), findsOneWidget);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/py_3.png'));
        await t.ensureVisible(find.text('eZ Cash'));
        await t.tap(find.text('eZ Cash'));
        await _wait(t, 5);
        expect(find.byIcon(Icons.add_photo_alternate_rounded), findsNothing); // the admin switched the slip off
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/py_4.png'));
        await t.pumpWidget(_app(const TopUpScreen()));
        await _wait(t, 5);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/py_5.png'));
        _ways = _claimed = false;
        await t.pumpWidget(const SizedBox());
        await _wait(t, 1);
      }, () => _mock));
  testWidgets('a song that does not play is left out', (t) => http.runWithClient(() async {
        await _start(t);
        const ch = MethodChannel('zane/music');
        final asked = <int>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
          if (c.method == 'jump') asked.add((c.arguments as Map)['at'] as int);
          return null;
        });
        final m = Music.I..repeat = 0;
        m.test([for (var i = 0; i < 8; i++) Song(id: 'dead$i', title: 'Song $i', artist: 'A')]);
        void bad(String why) => m.testEvent({'at': m.at, 'id': m.queue[m.at].id, 'play': false, 'load': false, 'pos': 0, 'err': why});
        void good() => m.testEvent({'at': m.at, 'id': m.queue[m.at].id, 'play': true, 'load': false, 'pos': 4000});
        bad('song');
        await _wait(t, 100);
        expect(asked, [1]);
        good();
        bad('vpn');
        await _wait(t, 100);
        expect(asked, [1, 2]); // some songs are given to a busy VPN server: the next one is tried
        good();
        bad('net'); // the line is there, so it is the song
        await _wait(t, 80);
        expect(asked, [1, 2, 3]);
        good();
        for (var i = 0; i < 12; i++) {
          bad('vpn');
          await _wait(t, 100);
        }
        final n = asked.length;
        expect(n, greaterThan(3));
        expect(n, lessThan(10)); // none of them is given: it does not run through the whole list, it says why
        expect(m.note, contains('VPN server. Choose'));
        bad('vpn');
        await _wait(t, 100);
        expect(asked.length, n);
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
        m.test([]);
        await t.pumpWidget(const SizedBox());
        await _wait(t, 1);
      }, () => _mock));
  testWidgets('help chat sends at once', (t) => http.runWithClient(() async {
        await _start(t);
        await t.pumpWidget(_app(const ThreadScreen(threadId: 'x', helpMode: true)));
        await _wait(t, 5);
        await t.enterText(find.byType(TextField), 'Hello there');
        await t.tap(find.byIcon(Icons.send_rounded));
        await t.pump();
        expect(find.text('Hello there'), findsOneWidget); // in the chat, and the box is empty
        await _wait(t, 5);
        expect(find.byIcon(Icons.error_rounded), findsOneWidget); // it did not go: it stays, a tap tries again
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/hs_1.png'));
        final n = _sent;
        await t.tap(find.text('Hello there'), warnIfMissed: false);
        await _wait(t, 5);
        expect(_sent, greaterThan(n));
        await t.pumpWidget(const SizedBox());
        await _wait(t, 1);
        await t.pumpWidget(_app(AuthScreen(onDone: () {})));
        await _wait(t, 2);
        await t.enterText(find.byType(TextField).first, 'kasun@gmail.com');
        await _wait(t, 8);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/hs_2.png'));
        expect(find.text('This email has an account'), findsOneWidget);
        await t.enterText(find.byType(TextField).first, 'nobody@gmail.com');
        await _wait(t, 8);
        expect(find.text('No account with this email'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await _wait(t, 1);
      }, () => _mock));
  testWidgets('update goes on after breaks', (t) async {
    final data = List<int>.generate(600000, (i) => i % 251), asked = <String>[];
    var n = 0;
    String? done;
    final srv = MockClient.streaming((r, body) async {
      if (r.url.host.contains('gstatic')) return http.StreamedResponse(const Stream.empty(), 404);
      if (r.url.path.contains('app-update')) {
        return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode({'code': 999, 'name': '9.9.9', 'notes': '', 'size': data.length, 'url': 'https://worker.test/apk'}))), 200);
      }
      asked.add('${r.url.host} ${r.headers['Range'] ?? r.headers['range'] ?? 'all'}');
      final m = RegExp(r'bytes=(\d+)-').firstMatch(r.headers['Range'] ?? r.headers['range'] ?? '');
      final from = m == null ? 0 : int.parse(m[1]!);
      n++;
      final to = n < 3 ? from + 200000 : data.length; // two breaks
      return http.StreamedResponse(Stream.value(data.sublist(from, to)), m == null ? 200 : 206);
    });
    await http.runWithClient(() async {
      await _start(t);
      final dir = Directory.systemTemp.createTempSync('upd');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ms/update'), (c) async {
        switch (c.method) {
          case 'dlStatus': return {'state': 'running', 'code': 999, 'got': 0, 'total': -1}; // Android's downloader never begins
          case 'dlStart': return true;
          case 'versionCode': return 1;
          case 'cacheDir': return dir.path;
          case 'verifyApk': done = (c.arguments as Map)['path'].toString(); return true;
          case 'canInstall': return true;
        }
        return null;
      });
      await t.pumpWidget(_app(Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => appUpdater.check(c, force: true), child: const Text('go'))))));
      await t.tap(find.text('go'));
      // no second button to tap: opening it is asking for it
      await _wait(t, 150);
      debugPrint('UPDATE asked: $asked');
      expect(done, isNotNull);
      expect(File(done!).readAsBytesSync(), data);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 5);
    }, () => srv);
  });
  testWidgets('a new version is asked about on Home', (t) async {
    var out = 704; // the newest one on the server
    await http.runWithClient(() async {
      await _start(t);
      appUpdater.available.value = null;
      appUpdater.forgetLook();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ms/update'), (c) async => switch (c.method) {
            'dlStatus' => {'state': 'none'},
            'versionCode' => 704,
            'versionName' => '1.5.4',
            'abi' => 'arm64-v8a',
            _ => null,
          });
      final p = await SharedPreferences.getInstance();
      await p.setBool('inviteChecked', true);
      await p.setInt('upd_later_at', DateTime.now().millisecondsSinceEpoch); // "Later" to the version before, a moment ago
      await p.setInt('upd_later_code', 704);
      _managing = true;
      await t.pumpWidget(_app(const Shell()));
      await _wait(t, 40);
      // what comes at the start is closed
      for (var i = 0; i < 6 && !(ModalRoute.of(t.element(find.byType(Shell, skipOffstage: false)))?.isCurrent ?? true); i++) {
        t.state<NavigatorState>(find.byType(Navigator).first).pop();
        await _wait(t, 8);
      }
      await _wait(t, 60);
      expect(find.byType(UpdateAsk), findsNothing);
      Future<void> back() async {
        for (final s in const [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          t.binding.handleAppLifecycleStateChanged(s);
        }
        await _wait(t, 20);
      }
      out = 705;
      appUpdater.forgetLook();
      await back(); // the app was open all the time and comes back to the front
      expect(find.byType(UpdateAsk), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/5_ask_home.png'));
      await t.tap(find.text('Later'));
      await _wait(t, 6);
      appUpdater.forgetLook();
      await back();
      expect(find.byType(UpdateAsk), findsNothing); // 30 minutes
      out = 706;
      appUpdater.forgetLook();
      await back();
      expect(find.byType(UpdateAsk), findsOneWidget); // a newer one does not wait for them
      await t.tap(find.text('Later'));
      await _wait(t, 6);
      _managing = false;
      appUpdater.available.value = null;
      await t.pumpWidget(const SizedBox());
      await _wait(t, 5);
    }, () => _Newest(() => out));
  });
  testWidgets('update with one tap in Settings', (t) => http.runWithClient(() async {
        await _start(t);
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ms/update'), (c) async {
          calls.add(c.method);
          return switch (c.method) {
            'dlStatus' => calls.contains('dlStart') ? {'state': 'ready', 'code': 999, 'path': '/x.apk'} : {'state': 'running', 'code': 999, 'wait': 'wifi', 'got': 0, 'total': -1},
            'dlStart' || 'verifyApk' || 'canInstall' => true,
            _ => null,
          };
        });
        appUpdater.available.value = {'code': 999, 'name': '9.9.9', 'notes': '', 'url': 'https://worker.test/apk'};
        await t.pumpWidget(_app(const Scaffold(body: SettingsScreen())));
        await _wait(t, 10);
        await t.tap(find.textContaining('9.9.9'));
        await _wait(t, 40);
        debugPrint('UPDATE-TAP $calls');
        expect(calls, containsAllInOrder(['dlStart', 'verifyApk', 'canInstall', 'install']));
        appUpdater.available.value = null;
        await t.pumpWidget(const SizedBox());
        await _wait(t, 5);
      }, () => _mock));
  testWidgets('a small update waits in Settings with its size and starts nothing by itself', (t) => http.runWithClient(() async {
        await _start(t);
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ms/update'), (c) async {
          calls.add(c.method);
          return switch (c.method) {
            'dlStatus' => {'state': 'none'},
            'versionCode' => 1,
            'versionName' => '1.5.3',
            _ => null,
          };
        });
        appUpdater.available.value = {'code': 999, 'name': '1.5.3', 'notes': '', 'url': 'https://worker.test/apk', 'small': true, 'bytes': 1320823};
        await t.pumpWidget(_app(const Scaffold(body: SettingsScreen())));
        await _wait(t, 10);
        expect(find.text('1.3 MB'), findsOneWidget);
        expect(calls, isNot(contains('dlStart')));
        appUpdater.available.value = null;
        await t.pumpWidget(const SizedBox());
        await _wait(t, 5);
      }, () => _mock));
  testWidgets('a tool with a risk says so once', (t) => http.runWithClient(() async {
        await _start(t);
        final p = await SharedPreferences.getInstance();
        await p.remove('numcheckRisk');
        Widget page() => _app(Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const NumberCheckerScreen())), child: const Text('go')))));
        await t.pumpWidget(page());
        await t.tap(find.text('go'));
        await _wait(t, 6);
        expect(find.text('I understand'), findsOneWidget);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/risk.png'));
        await t.tap(find.text('Cancel'));
        await _wait(t, 6);
        expect(find.byType(NumberCheckerScreen), findsNothing); // Cancel leaves the tool
        await t.tap(find.text('go'));
        await _wait(t, 6);
        await t.tap(find.text('I understand'));
        await _wait(t, 4);
        expect(p.getBool('numcheckRisk'), true);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(page());
        await t.tap(find.text('go'));
        await _wait(t, 6);
        expect(find.text('I understand'), findsNothing); // never again
        expect(find.byType(NumberCheckerScreen), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await _wait(t, 3);
      }, () => _mock));
  testWidgets('pages stand there at once with what the phone keeps', (t) async {
    final disk = <String, String>{};
    var asleep = Completer<void>(); // the server does not answer until this is done
    final slow = MockClient((r) async {
      if (const {'/api/wallet', '/api/pay/info', '/api/support/list', '/api/support/thread'}.contains(r.url.path)) await asleep.future;
      if (r.url.path == '/api/support/list') return _j({'threads': [{'id': 'h1', 'type': 'help', 'status': 'open', 'unread': 0}]});
      if (r.url.path == '/api/support/thread') return _j({'thread': {'id': 'h1', 'type': 'help', 'subject': 'Help', 'status': 'open', 'messages': [{'from': 'user', 'at': 1700000000000, 'text': 'my bot stopped'}]}});
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      ChatKeep.forget();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ms/update'), (c) async {
        if (c.method != 'keep') return null;
        final a = c.arguments as Map, k = '${a['acc']} ${a['chat']}';
        if (a['what'] == 'put') disk[k] = '${a['text']}';
        if (a['what'] == 'drop') disk.removeWhere((x, _) => '${a['acc']}'.isEmpty || x.startsWith('${a['acc']}'));
        return a['what'] == 'get' ? disk[k] : null;
      });
      // the first time: from the server
      asleep.complete();
      for (final w in [const WalletScreen(), const BuyScreen(), const HelpChatScreen()]) {
        await t.pumpWidget(_app(w));
        await _wait(t, 10);
        await t.pumpWidget(const SizedBox());
        await _wait(t, 3);
      }
      expect(find.byType(WalletScreen), findsNothing);
      // the app was closed, the server is slow
      ChatKeep.forget();
      WalletInfo.I.value = '';
      asleep = Completer<void>();
      await t.pumpWidget(_app(const WalletScreen()));
      await _wait(t, 4);
      expect(find.textContaining('1,300').evaluate().isNotEmpty || find.textContaining('1300').evaluate().isNotEmpty, true, reason: 'the balance is there');
      await t.pumpWidget(_app(const BuyScreen()));
      await _wait(t, 6);
      expect(find.textContaining('MONTHLY'), findsWidgets);
      await t.tap(find.textContaining('MONTHLY').first);
      await _wait(t, 6);
      final go = find.textContaining('Continue');
      await t.ensureVisible(go.first);
      await _wait(t, 2);
      await t.tap(go.first);
      await _wait(t, 4);
      expect(find.byType(LinearProgressIndicator), findsWidgets); // it waits: no payment with old prices
      expect(find.textContaining('MONTHLY'), findsWidgets);
      asleep.complete();
      await _wait(t, 8);
      expect(find.textContaining('Continue  ·'), findsNothing, reason: 'the payment is open now');
      await t.pumpWidget(const SizedBox());
      await _wait(t, 3);
      // log out: nothing stays
      expect(disk, isNotEmpty);
      await BotApi.I.forgetAccount();
      await _wait(t, 3);
      expect(disk, isEmpty);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
    }, () => slow);
  });
  testWidgets('a mention opens the status, and a heart follows WhatsApp', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch, sent = <String>[];
    Map<String, Object> heart = {};
    var rev = 0;
    const who = '94770000009@s.whatsapp.net';
    final srv = MockClient((r) async {
      final p = r.url.path;
      if (p == '/api/status/like') {
        final on = (jsonDecode(r.body) as Map)['on'] != false;
        sent.add('$on');
        heart = on ? {'like': 1} : {'unl': 1};
        rev++;
        return _j({'ok': true});
      }
      if (p == '/api/statuses') {
        return _j({'ok': true, 'rev': 'r$rev', 'statuses': [
          {'id': 'sB', 'jid': who, 'name': 'Sahan', 'at': now - 60000, 'kind': 'text', 'text': 'Party with you', ...heart},
          {'id': 'sA', 'jid': who, 'name': 'Sahan', 'at': now - 900000, 'kind': 'text', 'text': 'First one'},
        ]});
      }
      if (p == '/api/chat') {
        return _j({'ok': true, 'msgs': [
          {'id': 'M0', 'kind': 'text', 'text': 'hi', 'fromMe': false, 'at': now - 100000},
          {'id': 'M1', 'kind': 'text', 'text': '🟢 Mentioned you in a status', 'fromMe': false, 'at': now - 50000, 'ms': 'sB', 'msj': who, 'msk': 'text', 'mst': 'Party with you'},
          {'id': 'M2', 'kind': 'text', 'text': '🟢 Mentioned you in a status', 'fromMe': false, 'at': now - 40000, 'ms': 'gone'},
        ]});
      }
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatPage(jid: who, name: 'Sahan')));
      await _wait(t, 8);
      expect(find.text('Mentioned you in a status'), findsNWidgets(2));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/mention.png'));
      await t.tap(find.byKey(const ValueKey('men-M2')));
      await _wait(t, 4);
      expect(find.byKey(const ValueKey('st-like')), findsNothing); // over: it only says so
      await t.pump(const Duration(seconds: 5));
      await t.tap(find.byKey(const ValueKey('men-M1')));
      await _wait(t, 6);
      expect(find.byKey(const ValueKey('st-like')), findsOneWidget);
      expect(find.text('First one'), findsNothing); // at once the one with the mention
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
      // a heart in WhatsApp
      heart = {'like': 1};
      rev++;
      Future<void> ask() async {
        for (var i = 0; i < 4 && find.byKey(const ValueKey('st-like')).evaluate().isEmpty; i++) {
          await _wait(t, 1);
        }
        final hold = await t.startGesture(const Offset(200, 420)); // held: the status waits
        await t.pump(const Duration(seconds: 7));
        await _wait(t, 4);
        await hold.up();
        await _wait(t, 1);
      }
      await ask();
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      // taken back in WhatsApp
      heart = {'unl': 1};
      rev++;
      await ask();
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
      // and from here
      await t.tap(find.byKey(const ValueKey('st-like')));
      await _wait(t, 3);
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('st-like')));
      await _wait(t, 3);
      expect(sent, ['true', 'false']);
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 5);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
    }, () => srv);
  });
  testWidgets('emoji and stickers in the place of the keyboard', (t) async {
    final did = <String>[];
    final box = <String, dynamic>{'fav': false, 'packs': <Map>[{'id': 'p1', 'name': 'Cats', 's': ['sv-${'a' * 32}']}]};
    final srv = MockClient((r) async {
      final p = r.url.path, b = r.method == 'POST' && r.body.startsWith('{') ? jsonDecode(r.body) as Map : const {};
      if (p == '/api/chat/stickers') return _j({'ok': true, 'stickers': [if (box['fav'] == true) 'sv-${'b' * 32}', 'arr1', 'arr2', 'arr3'], 'sounds': ['arr2'], 'packs': box['packs']});
      if (p == '/api/chat/sticker-info') return _j({'ok': true, 'name': 'Funny people', 'by': 'Nimal', 'id': 'sv-${'b' * 32}', 'fav': box['fav'], 'moving': false, 'same': ['arr1', 'arr2']});
      if (p == '/api/chat/save-sticker') {
        did.add(b['remove'] != null ? 'unfav' : 'fav');
        box['fav'] = b['remove'] == null;
        return _j({'ok': true, 'id': 'sv-${'b' * 32}'});
      }
      if (p == '/api/chat/sticker-pack') {
        did.add('${b['op']} ${b['pack'] ?? b['name']} ${b['id']}');
        if (b['op'] == 'new') (box['packs'] as List).add({'id': 'p2', 'name': b['name'], 's': [if (b['id'] != null) 'sv-${'b' * 32}']});
        return _j({'ok': true, 'packs': box['packs']});
      }
      if (p == '/api/chat/send-sticker') did.add('send ${b['id']} ${b['reply']}');
      if (p == '/api/chat/send-sticker' || p == '/api/chat') {
        final n = DateTime.now().millisecondsSinceEpoch;
        return _j({'ok': true, 'msgs': [{'id': '1', 'kind': 'text', 'text': 'Hello there', 'fromMe': false, 'at': n - 90000}, {'id': 'STK', 'kind': 'sticker', 'fromMe': false, 'at': n - 60000}, {'id': '2', 'kind': 'text', 'text': 'See you', 'fromMe': true, 'st': 3, 'at': n - 30000}]});
      }
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    Future<void> pic(String n) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/panel_$n.png'));
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatPage(jid: '94770000009@s.whatsapp.net', name: 'Sahan')));
      await _wait(t, 8);
      final field = find.byType(TextField).first;
      TextField f() => t.widget<TextField>(field);
      double y() => t.getTopLeft(field).dy;
      // a swipe answers, and the keyboard comes by itself
      expect(f().focusNode!.hasFocus, false);
      await t.drag(find.text('Hello there'), const Offset(120, 0));
      await _wait(t, 3);
      expect(f().focusNode!.hasFocus, true);
      expect(t.testTextInput.isVisible, true);
      addTearDown(t.view.resetViewInsets);
      for (final k in [100.0, 220.0, 310.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: k * 2);
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.pump(const Duration(milliseconds: 400));
      final up = y();
      // the panel takes the place of the keyboard: the message box stays where it is
      await t.tap(find.byIcon(Icons.emoji_emotions_outlined).last);
      await t.pump();
      expect(f().focusNode!.hasFocus, false);
      for (final k in [310.0, 220.0, 100.0, 0.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: k * 2);
        await t.pump(const Duration(milliseconds: 16));
        expect((y() - up).abs() < 1.5, true, reason: 'the message box jumps to ${y()} from $up at $k');
      }
      await _wait(t, 4);
      expect((y() - up).abs() < 1.5, true);
      await pic('emoji');
      await t.enterText(field, 'Hi '); // the box has the keyboard again
      await _wait(t, 5);
      expect(find.byIcon(Icons.emoji_emotions_outlined), findsWidgets);
      await t.tap(find.byIcon(Icons.emoji_emotions_outlined).last);
      await _wait(t, 3);
      await t.tap(find.text('😀').first);
      await t.pump();
      await t.tap(find.text('😃').first);
      await t.pump();
      expect(f().controller!.text, 'Hi 😀😃');
      await t.tap(find.byIcon(Icons.backspace_outlined));
      await t.pump();
      expect(f().controller!.text, 'Hi 😀');
      // the last group, and a hand that is held
      await t.tap(find.byIcon(Icons.flag_outlined));
      await _wait(t, 2);
      expect(find.text('🏁'), findsWidgets);
      await t.tap(find.byIcon(Icons.search_rounded).last);
      await _wait(t, 2);
      await t.enterText(find.byType(TextField).last, 'waving hand');
      await _wait(t, 2);
      expect(find.text('👋'), findsOneWidget);
      await pic('search');
      await t.longPress(find.text('👋'));
      await _wait(t, 2);
      await t.tap(find.text('👋🏽'));
      await _wait(t, 2);
      expect(f().controller!.text, 'Hi 😀👋🏽');
      await t.tap(find.byIcon(Icons.backspace_outlined).evaluate().isEmpty ? find.byIcon(Icons.arrow_back_rounded).last : find.byIcon(Icons.backspace_outlined));
      await _wait(t, 2);
      // pulled up, and down again
      final before = y();
      await t.drag(find.text('Emoji'), const Offset(0, -260));
      await _wait(t, 3);
      debugPrint('TALL $before -> ${y()}');
      expect(y() < before - 60, true);
      await pic('tall');
      await t.drag(find.text('Emoji'), const Offset(0, 300));
      await _wait(t, 3);
      expect((y() - before).abs() < 2, true);
      // stickers
      await t.tap(find.text('Sticker').last);
      await _wait(t, 6);
      expect(find.text('Create sticker'), findsOneWidget);
      await pic('stickers');
      await t.tap(find.byKey(const ValueKey('stk-arr2')));
      await _wait(t, 5);
      expect(did.last, 'send arr2 1'); // the answer to the message that was swiped
      expect(f().controller!.text, 'Hi 😀👋🏽'); // what is being written stays
      // held: the sheet with everything
      await t.longPress(find.byKey(const ValueKey('stk-arr1')));
      await _wait(t, 5);
      expect(find.text('Funny people'), findsOneWidget);
      await pic('sheet');
      await t.tap(find.text('Add to Favourites'));
      await _wait(t, 5);
      expect(did.last, 'fav');
      await t.longPress(find.byKey(const ValueKey('stk-arr1')));
      await _wait(t, 5);
      await t.tap(find.text('Add to sticker pack'));
      await _wait(t, 4);
      expect(find.text('Cats'), findsOneWidget);
      await pic('packs');
      await t.tap(find.text('New pack'));
      await _wait(t, 4);
      await t.enterText(find.byType(TextField).last, 'Dogs');
      await _wait(t, 2);
      await t.tap(find.text('Save'));
      await _wait(t, 5);
      expect(did.last, 'new Dogs arr1');
      // the sheet of a sticker in the chat, and the others of its pack
      expect(find.byIcon(Icons.keyboard_alt_outlined), findsOneWidget);
      await t.binding.handlePopRoute(); // back closes the panel, not the chat
      await _wait(t, 3);
      expect(find.byIcon(Icons.keyboard_alt_outlined), findsNothing);
      expect(find.byType(ChatPage), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.tap(find.byType(StickerBubble).first);
      await _wait(t, 5);
      expect(find.text('Remove from Favourites'), findsOneWidget);
      expect(find.text('Reply'), findsOneWidget);
      await pic('tapped');
      await t.tap(find.text('View sticker pack'));
      await _wait(t, 5);
      expect(find.byType(GridView), findsOneWidget);
      await pic('view');
      await t.pumpWidget(const SizedBox());
      await _wait(t, 3);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
      debugPrint('PANEL KEEP $did');
    }, () => srv);
  });
  testWidgets('an open chat asks again at once when the app comes back', (t) async {
    final n = DateTime.now().millisecondsSinceEpoch;
    var replied = false;
    final srv = MockClient((r) async {
      if (r.url.path == '/api/chat') {
        final old = r.url.queryParameters['rev'] == (replied ? 'r2' : 'r1');
        if (r.url.queryParameters['wait'] != null && old) return Completer<http.Response>().future; // the line under it died: never an answer
        return _j({'ok': true, 'rev': replied ? 'r2' : 'r1', 'msgs': [
          {'id': '1', 'kind': 'text', 'text': 'Where are you', 'fromMe': false, 'at': n - 60000},
          if (replied) {'id': '2', 'kind': 'text', 'text': 'On my way', 'fromMe': true, 'st': 2, 'at': n},
        ]});
      }
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatPage(jid: '94770000077@s.whatsapp.net', name: 'Kasun')));
      await _wait(t, 12);
      expect(find.textContaining('Where are you'), findsWidgets);
      replied = true; // answered from the notification
      await _wait(t, 6);
      expect(find.textContaining('On my way'), findsNothing);
      Wake.now();
      await _wait(t, 6);
      expect(find.textContaining('On my way'), findsWidgets, reason: 'the reply is not on the screen');
      expect(find.textContaining('Where are you'), findsWidgets);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 40));
    }, () => srv);
  });
  testWidgets('a chat that was read has no count when one goes back', (t) async {
    final n = DateTime.now().millisecondsSinceEpoch;
    var slow = false, came = false;
    final srv = MockClient((r) async {
      final p = r.url.path;
      // a server that still says "unread", and answers late
      if (p == '/api/chats') {
        if (slow) await Future<void>.delayed(const Duration(seconds: 3));
        return _j({'ok': true, 'rev': 'x$slow$came', 'chats': [{'jid': '94770000031@s.whatsapp.net', 'name': 'Sahan', 'number': '94770000031', 'last': 'Hello there', 'at': came ? n + 90000 : n - 60000, 'unread': came ? 1 : 3, 'fromMe': false}]});
      }
      if (p == '/api/chat') return _j({'ok': true, 'rev': 'r', 'msgs': [{'id': '1', 'kind': 'text', 'text': 'Hello there', 'fromMe': false, 'at': n - 60000}]});
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatsPage()));
      await _wait(t, 8);
      expect(find.widgetWithText(CountDot, '3'), findsOneWidget);
      slow = true;
      await t.tap(find.text('Sahan').last);
      await _wait(t, 8);
      expect(find.byType(ChatPage), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(CountDot), findsNothing, reason: 'the count is still there when the list comes back');
      expect(ChatsPage.unread.value, 0);
      await _wait(t, 20);
      expect(find.byType(CountDot), findsNothing, reason: 'the count came back with an old answer');
      came = true; // a new message counts again
      slow = false;
      await _wait(t, 30);
      expect(find.widgetWithText(CountDot, '1'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 3);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
    }, () => srv);
  });
  testWidgets('a group where only admins write has no message box', (t) async {
    var shut = 'admins', rev = 0;
    final srv = MockClient((r) async {
      if (r.url.path == '/api/chat') return _j({'ok': true, 'group': true, 'number': '', 'rev': '${rev++}', 'shut': shut, 'msgs': [{'id': '1', 'kind': 'text', 'text': 'The shop is closed today', 'who': 'Nimal', 'fromMe': false, 'at': DateTime.now().millisecondsSinceEpoch - 60000}]});
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatPage(jid: '120363000000000077@g.us', name: 'Shop news')));
      await _wait(t, 8);
      expect(find.text('Only admins can send messages'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byIcon(Icons.mic_rounded), findsNothing);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/photo_admins.png'));
      await t.drag(find.text('The shop is closed today'), const Offset(120, 0));
      await _wait(t, 3);
      expect(find.textContaining('Replying to'), findsNothing);
      shut = ''; // made an admin, or opened for everybody: the box is there without going out and in
      await _wait(t, 20);
      expect(find.byType(TextField), findsOneWidget);
      await t.tap(find.byIcon(Icons.emoji_emotions_outlined).last);
      await _wait(t, 3);
      shut = 'left';
      await _wait(t, 20);
      expect(find.text('You are not in this group any more'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Emoji'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 3);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
    }, () => srv);
  });
  testWidgets('photos lie in the chat like in WhatsApp', (t) async {
    Future<List<int>> draw(double w, double h) async {
      final rec = ui.PictureRecorder(), c = Canvas(rec);
      c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w, h), const [Color(0xFFE8D9B8), Color(0xFF6E8CA8)]));
      c.drawCircle(Offset(w / 2, h / 2), w / 4, Paint()..color = const Color(0xFFB5533C));
      final i = await rec.endRecording().toImage(w.toInt(), h.toInt());
      return (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    }

    final tall = (await t.runAsync(() => draw(300, 540)))!, flat = (await t.runAsync(() => draw(500, 300)))!;
    // pictures do not go through the client below: they come from a small server on this computer
    final pics = (await t.runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0)))!;
    pics.listen((q) {
      q.response
        ..headers.contentType = ContentType('image', 'png')
        ..add('${q.uri}'.contains('TALL') ? tall : flat)
        ..close();
    });
    debugNetworkImageHttpClientProvider = () => HttpClient()..connectionFactory = (_, __, ___) => Socket.startConnect(InternetAddress.loopbackIPv4, pics.port);
    final srv = MockClient((r) async {
      final p = r.url.path, n = DateTime.now().millisecondsSinceEpoch;
      if (p == '/api/chat') {
        return _j({'ok': true, 'msgs': [
          {'id': 'TALL', 'kind': 'image', 'fromMe': true, 'st': 4, 'at': n - 90000, 'w': 300, 'h': 540, 'caption': ''},
          {'id': 'FLAT', 'kind': 'image', 'fromMe': false, 'at': n - 60000, 'w': 500, 'h': 300, 'caption': ''},
          {'id': 'WORDS', 'kind': 'image', 'fromMe': true, 'st': 3, 'at': n - 50000, 'w': 500, 'h': 300, 'caption': 'At the beach'},
        ]});
      }
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatPage(jid: '94770000009@s.whatsapp.net', name: 'Sahan')));
      await _wait(t, 12);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/photo_chat.png'));
      debugNetworkImageHttpClientProvider = null;
      expect(find.byIcon(Icons.reply_all_rounded), findsNWidgets(3));
      await t.tap(find.byIcon(Icons.reply_all_rounded).last);
      await _wait(t, 5);
      expect(find.byType(BottomSheet), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 3);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
    }, () => srv);
  });
  testWidgets('a sticker from the tray keeps its picture', (t) async {
    final asked = <String>[];
    var sent = false;
    final srv = MockClient((r) async {
      final p = r.url.path;
      if (p == '/api/chat/stickers') return _j({'ok': true, 'stickers': ['tray1'], 'sounds': []});
      if (p == '/api/chat/send-sticker' || p == '/api/chat') {
        if (p != '/api/chat') sent = true;
        return _j({'ok': true, 'msgs': [{'id': '1', 'kind': 'text', 'text': 'hi', 'fromMe': false, 'at': 1}, if (sent) {'id': 'REAL', 'kind': 'sticker', 'fromMe': true, 'st': 1, 'at': DateTime.now().millisecondsSinceEpoch}]});
      }
      if (p.contains('media')) asked.add('${r.url}');
      return r.method == 'GET' ? _mock.get(r.url, headers: r.headers) : _mock.post(r.url, headers: r.headers, body: r.body);
    });
    await http.runWithClient(() async {
      await _start(t);
      await t.runAsync(() => BotApi.I.refreshDevicePro());
      await t.pumpWidget(_app(const ChatPage(jid: '94770000009@s.whatsapp.net', name: 'Sahan')));
      await _wait(t, 8);
      await t.tap(find.byIcon(Icons.emoji_emotions_outlined).first);
      await _wait(t, 8);
      await t.tap(find.text('Sticker').last);
      await _wait(t, 8);
      await t.tap(find.byKey(const ValueKey('stk-tray1')));
      await _wait(t, 10);
      debugPrint('STICKER sent=$sent same=${StickerBubble.same} asked=$asked');
      expect(sent, true);
      expect(StickerBubble.same['REAL'], 'tray1');
      expect(asked.where((u) => u.contains('REAL')), isEmpty);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 5);
      await t.pump(const Duration(seconds: 300));
      await _wait(t, 3);
    }, () => srv);
  });
  testWidgets('forget', (t) => http.runWithClient(() async {
        await _start(t);
        await t.runAsync(() => BotApi.I.refreshDevicePro());
        expect(BotApi.I.linked && BotApi.I.proCached, true);
        await t.runAsync(() => AccountApi.I.logout());
        expect(BotApi.I.linked || BotApi.I.proCached || BotApi.I.planUntil != null, false);
      }, () => _mock));
  test('the two ends', () {
    (double, double) p(bool left, double to, double a, double b, {double len = 100, double max = 60}) => TrimBar.pull(left: left, to: to, start: a, end: b, length: len, max: max);
    expect(p(true, 10, 0, 60), (10, 60));
    expect(p(true, 80, 0, 60), (80, 81)); // pushes the other end on
    expect(p(true, 0, 30, 80), (0, 60)); // never longer than allowed
    expect(p(false, 90, 0, 60), (30, 90));
    expect(p(false, 5, 20, 60), (4, 5));
    expect(p(false, 500, 50, 60), (50, 100));
    expect(p(true, -5, 3, 9), (0, 9));
    expect(p(true, .4, 0, .6, len: .6), (0, .6)); // shorter than a second
  });
  testWidgets('the player lost its songs, or has another list', (t) async {
    final b = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger, got = <String>[];
    const ch = MethodChannel('zane/music');
    var empty = true;
    b.setMockMethodCallHandler(ch, (c) async {
      got.add(c.method);
      if (c.method == 'play' && empty) throw PlatformException(code: 'empty');
      if (c.method == 'set') empty = false;
      return true;
    });
    const a = Song(id: 'aaaaaaaaaaa', title: 'A'), z = Song(id: 'zzzzzzzzzzz', title: 'Z');
    Music.I.test(const [a, z], i: 1, position: 9000, on: false);
    await Music.I.toggle();
    debugPrint('EMPTY $got');
    expect(got, ['play', 'set']);
    b.setMockMethodCallHandler(ch, null);
    Music.I.test(const [], on: false);
  });
  testWidgets('iPhone: back with a swipe', (t) async {
    _size(t);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(navigatorKey: nav, theme: appTheme().copyWith(platform: TargetPlatform.iOS), home: const Scaffold(body: Center(child: Text('first')))));
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Center(child: Text('second'))))));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('second'), findsOneWidget);
    await t.timedDragFrom(const Offset(4, 400), const Offset(300, 0), const Duration(milliseconds: 250));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    debugPrint('SWIPE ${find.text('second').evaluate().isEmpty}');
    expect(find.text('second'), findsNothing);
  });
  testWidgets('the bar is pulled', (t) async {
    _size(t);
    var a = 0.0, b = 20.0, done = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: StatefulBuilder(builder: (_, set) => Padding(padding: const EdgeInsets.all(20), child: TrimBar(length: 20, start: a, end: b, max: 60, onChanged: (x, y, _) => set(() { a = x; b = y; }), onDone: () => done++)))))));
    final r = t.getRect(find.byType(TrimBar));
    await t.dragFrom(r.centerLeft + const Offset(9, 0), Offset(r.width / 4, 0));
    await t.pump();
    await t.dragFrom(r.centerRight - const Offset(9, 0), Offset(-r.width / 4, 0));
    await t.pump();
    debugPrint('BAR $a $b $done');
    expect(a, closeTo(5, 1.6));
    expect(b, closeTo(15, 1.6));
    final n = b - a;
    await t.dragFrom(r.center, Offset(-r.width / 2, 0));
    await t.pump();
    expect(a, closeTo(0, .01));
    expect(b - a, closeTo(n, .01));
    expect(done, 3);
  });
  test('the crop frame', () {
    const s = Size(400, 800);
    const all = Rect.fromLTWH(0, 0, 400, 800), r = Rect.fromLTWH(100, 200, 200, 300);
    expect(PhotoEditor.pull(all, (-1, -1), const Offset(50, 80), s), const Rect.fromLTRB(50, 80, 400, 800));
    expect(PhotoEditor.pull(r, (0, 0), const Offset(-500, 900), s), const Rect.fromLTWH(0, 500, 200, 300)); // stays inside
    expect(PhotoEditor.pull(r, (1, 0), const Offset(-500, 0), s).width, 60); // not smaller than this
    expect(PhotoEditor.pull(r, (1, 1), const Offset(9000, 9000), s), const Rect.fromLTRB(100, 200, 400, 800));
    for (final side in [(-1, -1), (1, -1), (-1, 1), (1, 1), (1, 0), (0, 1), (-1, 0), (0, -1)]) {
      for (final by in [const Offset(700, 20), const Offset(-30, -900), const Offset(15, 12), const Offset(-15, 40)]) {
        for (final q in [1.0, 4 / 5, 9 / 16, 16 / 9]) {
          final x = PhotoEditor.pull(PhotoEditor.biggest(s, q).deflate(0), side, by, s, ratio: q);
          expect(x.width / x.height, closeTo(q, .01), reason: '$side $by $q');
          expect(x.left >= -.01 && x.top >= -.01 && x.right <= 400.01 && x.bottom <= 800.01, true, reason: '$side $by $q $x');
        }
      }
    }
  });

  Future<Uint8List> photo(WidgetTester t) async => (await t.runAsync(() async {
        const w = 900.0, h = 1200.0;
        final r = ui.PictureRecorder(), c = Canvas(r);
        c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 800), const [Color(0xFF2B4C8C), Color(0xFFF7A76C)]));
        c.drawCircle(const Offset(640, 520), 90, Paint()..color = const Color(0xFFFFE3A3));
        for (final (y, col) in [(640.0, 0xFF5B4B7A), (760.0, 0xFF3C3560), (900.0, 0xFF1E2140)]) {
          final p = Path()..moveTo(0, y);
          for (var x = 0.0; x <= w; x += 150) {
            p.quadraticBezierTo(x + 40, y - 120 + (x % 300) * .3, x + 150, y + (x % 300) * .2);
          }
          c.drawPath(p..lineTo(w, h)..lineTo(0, h)..close(), Paint()..color = Color(col));
        }
        final i = await r.endRecording().toImage(w.toInt(), h.toInt());
        return (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      }))!;

  testWidgets('photo editor', (t) => http.runWithClient(() async {
        await _start(t);
        final old = FlutterError.onError;
        FlutterError.onError = (d) => debugPrint('PAGE-ERROR editor ${d.exceptionAsString().split('\n').first}');
        try {
        final bytes = await photo(t);
        EditedPhoto? got;
        await t.pumpWidget(_app(Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () async => got = await PhotoEditor.open(c, bytes, caption: 'hello'), child: const Text('go')))))));
        Future<void> shot(String n) async {
          await _wait(t, 3);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$n.png'));
        }

        Future<void> open() async {
          got = null;
          await t.tap(find.text('go'));
          await _wait(t);
        }

        Future<ui.Image> sent() async {
          await t.tap(find.byIcon(Icons.send_rounded));
          await _wait(t, 10);
          expect(got, isNotNull);
          return (await t.runAsync(() async => (await (await ui.instantiateImageCodec(got!.bytes)).getNextFrame()).image))!;
        }

        Future<Color> at(ui.Image i, int x, int y) async {
          final d = (await t.runAsync(() => i.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
          final o = (y * i.width + x) * 4;
          return Color.fromARGB(255, d.getUint8(o), d.getUint8(o + 1), d.getUint8(o + 2));
        }

        // nothing changed: the photo itself goes
        await open();
        await shot('e1_editor');
        await t.tap(find.text('1'));
        await _wait(t, 2);
        await sent();
        expect(identical(got!.bytes, bytes), true);
        expect((got!.caption, got!.once), ('hello', true));

        // draw, write, take one step back
        await open();
        await t.tap(find.byIcon(Icons.edit_rounded));
        await _wait(t, 2);
        final box = t.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_LookPainter'));
        final g = await t.startGesture(box.center + const Offset(-110, -40));
        for (var i = 1; i <= 44; i++) {
          await g.moveBy(Offset(5, 9 * (i % 12 < 6 ? 1 : -1).toDouble()));
          await t.pump(const Duration(milliseconds: 8));
        }
        await g.up();
        final h = await t.startGesture(box.center + const Offset(-60, 120));
        await h.moveBy(const Offset(120, 0));
        await h.moveBy(const Offset(20, 0));
        await h.up();
        await shot('e2_draw');
        await t.tap(find.byIcon(Icons.undo_rounded)); // the second line goes
        await _wait(t, 2);
        await t.tap(find.byIcon(Icons.title_rounded));
        await _wait(t, 4);
        await t.enterText(find.byType(TextField).last, 'Good morning');
        await shot('e3_text');
        await t.tap(find.text('Done'));
        await _wait(t, 4);
        // the text is carried up
        await t.timedDragFrom(box.center, const Offset(0, -170), const Duration(milliseconds: 400));
        await shot('e4_moved');
        // text and line are both still there; the text is away from the middle now
        final near = await t.startGesture(box.center + const Offset(0, -170));
        await near.moveBy(const Offset(0, 30));
        await near.moveBy(const Offset(0, -30));
        await t.pump();
        expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
        await near.up();
        await _wait(t, 2);
        // crop: turn, square, pull a corner
        await t.tap(find.byIcon(Icons.crop_rotate_rounded));
        await _wait(t, 3);
        await shot('e5_crop');
        await t.tap(find.text('1:1'));
        await _wait(t, 2);
        await shot('e6_square');
        await t.tap(find.text('Done'));
        await _wait(t, 6);
        await shot('e7_done');
        var i = await sent();
        debugPrint('EDITOR square ${i.width}x${i.height} ${got!.bytes.length}');
        expect((i.width, i.height), (900, 900));

        // turned to the right: what was at the left is at the top
        await open();
        await t.tap(find.byIcon(Icons.edit_rounded));
        await _wait(t, 2);
        final fit = 900 / 1200 > box.width / box.height ? box.width / 900 : box.height / 1200;
        Offset on(double x, double y) => box.center + Offset((x - 450) * fit, (y - 600) * fit);
        final l = await t.startGesture(on(100, 300));
        await l.moveTo(on(100, 420));
        await l.moveTo(on(100, 500));
        await l.up();
        await _wait(t, 2);
        await t.tap(find.byIcon(Icons.crop_rotate_rounded));
        await _wait(t, 3);
        await t.tap(find.byIcon(Icons.rotate_90_degrees_cw_rounded));
        await _wait(t, 6);
        await shot('e8_turned');
        await t.tap(find.text('Done'));
        await _wait(t, 6);
        i = await sent();
        expect((i.width, i.height), (1200, 900));
        final red = await at(i, 1200 - 400, 100); // (100, 400) -> (h - y, x)
        debugPrint('EDITOR turned ${i.width}x${i.height} line $red');
        expect((red.r * 255).round() > 230 && (red.g * 255).round() < 90, true);

        // leaving asks when something was changed
        await open();
        await t.tap(find.byIcon(Icons.edit_rounded));
        await _wait(t, 2);
        final d = await t.startGesture(box.center);
        await d.moveBy(const Offset(40, 0));
        await d.up();
        await _wait(t, 2);
        await t.tap(find.byIcon(Icons.close_rounded));
        await _wait(t, 3);
        await t.tap(find.text('Leave'));
        await _wait(t, 5);
        expect(got, isNull);
        expect(find.text('go'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        } catch (e, s) {
          debugPrint('EDITOR-FAILED $e\n${s.toString().split('\n').where((l) => l.contains('preview_test')).join('\n')}');
          rethrow;
        } finally {
          FlutterError.onError = old;
        }
      }, () => _mock));
}
