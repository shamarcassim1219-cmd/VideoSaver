import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:videosaver/screens/bots_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:videosaver/core/account_api.dart';
import 'package:videosaver/core/app_update.dart';
import 'package:videosaver/core/bot_api.dart';
import 'package:videosaver/core/christmas.dart';
import 'package:videosaver/core/lang.dart';
import 'package:videosaver/core/theme.dart';
import 'package:videosaver/core/updater.dart';
import 'package:videosaver/screens/auth_screen.dart';
import 'package:videosaver/screens/settings_screen.dart';
import 'package:videosaver/screens/video_call_page.dart';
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
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    inter.addFont(Future.value(ByteData.sublistView(File('/tmp/inter/Inter-$w.ttf').readAsBytesSync())));
  }
  await inter.load();
  HttpOverrides.global = null; // the letters come from Google Fonts, everything else from the answers below
}

ThemeData _roboto(ThemeData t) => t.copyWith(appBarTheme: t.appBarTheme.copyWith(titleTextStyle: (t.appBarTheme.titleTextStyle ?? t.textTheme.titleLarge)?.copyWith(fontFamily: 'Inter')));
final _net = IOClient(HttpClient());

Future<http.Response> _font(http.Request r) async => http.Response.fromStream(await _net.send(http.Request('GET', r.url)));
Future<void> _wait(WidgetTester t, [int n = 8]) async {
  await t.runAsync(() => GoogleFonts.pendingFonts().timeout(const Duration(seconds: 20)).catchError((_) => <void>[]));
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
bool _loggedOut = false;
final _seen = <String>[];
http.Response _j(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json; charset=utf-8'});
final _mock = MockClient((r) async {
  if (r.url.host.contains('gstatic')) return _font(r);
  final p = r.url.path, now = DateTime.now().millisecondsSinceEpoch;
  _seen.add(p);
  if (p == '/api/device/plan') {
    return _j({'ok': true, 'account': true, 'pro': !_loggedOut, 'feats': [], 'packages': {}, if (!_loggedOut) 'bots': {'wa': {'number': '94711234567', 'token': 't'}},
      'plan': {'type': _loggedOut ? 'new' : 'paid', 'until': _loggedOut ? 0 : now + (16 * 24 + 4) * 3600000 + 60000, 'now': now, 'active': true, 'tier': _loggedOut ? null : 'pro'}});
  }
  if (p == '/api/videocall') return _j({'ok': true, 'jobs': [], 'history': [{'to': '94771234567', 'at': now - 900000, 'ok': true, 'why': ''}, {'to': '94771234567', 'at': now - 4000000, 'ok': false, 'why': 'no_answer'}], 'call': {'to': '94771234567', 'state': 'playing'}, 'last': null});
  if (p == '/api/wallet') {
    return _j({'ok': true, 'balance': 1300, 'currency': 'Rs.', 'minTopup': 100, 'maxTopup': 100000, 'offers': [], 'methods': [], 'pendingTopup': false, 'plan': {}, 'history': [
      {'id': 'a', 'at': now - 3600000, 'type': 'topup', 'title': 'Wallet top-up', 'amount': 1500, 'days': 0, 'balance': 1300, 'status': 'done', 'ref': 'FT2239981'},
    ]});
  }
  if (p == '/api/account/me') return _j({'ok': true, 'account': {'email': 'nimal@gmail.com', 'tier': 'pro'}});
  if (p == '/api/pair/cancel') return _j({'ok': true});
  if (p == '/api/status') return _j({'status': 'pairing', 'code': 'K7QM-4XRD', 'pairLeft': 161000, 'plan': {'type': 'new', 'until': 0, 'now': now, 'active': true}});
  if (p == '/api/link/check') return _j({'state': 'ok', 'trial': false});
  if (p == '/api/ios/config') return _j({'ok': true, 'on': true, 'latest': {'build': _latest, 'name': '1.0.1', 'url': 'https://github.com/x/y/Zanebot.ipa'}});
  if (p == '/api/support/list') return _j({'threads': []});
  return _j({'ok': true});
});

Future<void> _start(WidgetTester t, {bool login = true}) async {
  _size(t);
  GoogleFonts.config.allowRuntimeFetching = true;
  SharedPreferences.setMockInitialValues(login ? {'accountToken': 'x', 'accountEmail': 'nimal@gmail.com', 'accountProvider': 'google'} : {});
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('vidro/native'), (c) async => switch (c.method) { 'versionCode' => 14, 'verify' => true, 'isOnline' => true, 'iosSign' => <String, String>{}, _ => 'phone-123456' });
  for (final n in ['zane/media', 'ms/update', 'zane/running', 'plugins.flutter.io/google_sign_in']) {
    m.setMockMethodCallHandler(MethodChannel(n), (c) async => null);
  }
  await Lang.I.init();
  await ThemeCtl.I.init();
  await AccountApi.I.init();
  await BotApi.I.init();
}

Widget _app(Widget w) => MaterialApp(debugShowCheckedModeBanner: false, theme: _roboto(appTheme()), builder: (c, child) => SnowLayer(child: child!), home: w);

void main() {
  setUpAll(_fonts);
  void shot(String name, Widget Function() page, {bool login = true, Future<void> Function(WidgetTester)? then}) => testWidgets(name, (t) => http.runWithClient(() async {
        final old = FlutterError.onError;
        FlutterError.onError = (d) => debugPrint('PAGE-ERROR $name ${d.exceptionAsString().split('\n').first}');
        try {
          await _start(t, login: login);
          await t.pumpWidget(_app(page()));
          await t.runAsync(() => precacheImage(const AssetImage('assets/google.png'), t.element(find.byType(MaterialApp))));
          await _wait(t);
          if (then != null) await then(t);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
          await t.pumpWidget(const SizedBox());
        } finally {
          FlutterError.onError = old;
        }
      }, () => _mock));

  shot('1_login', () => AuthScreen(onDone: () {}), login: false);
  shot('2_settings', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    expect(BotApi.I.number, '94711234567');
    expect(ThemeCtl.I.dark, true);
  });
  shot('3_logout', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await t.ensureVisible(find.text('Log out').first);
    await _wait(t, 2);
    await t.tap(find.text('Log out').first);
    await _wait(t, 3);
  });
  shot('7_delete', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await t.ensureVisible(find.text('Delete account').first);
    await _wait(t, 2);
    await t.tap(find.text('Delete account').first);
    await _wait(t, 3);
  });
  shot('9_code', () => const Scaffold(body: BotsScreen()), then: (t) async {
    await BotApi.I.saveLogin('94711234567', 't');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: BotsScreen(key: ValueKey('b')))));
    await _wait(t);
    expect(find.text('K7QM-4XRD'), findsOneWidget);
  });
  shot('9_invite_row', () => const Scaffold(body: SettingsScreen()), then: (t) async {
    await t.ensureVisible(find.byIcon(Icons.card_giftcard_rounded).first);
    await _wait(t, 3);
    expect(find.textContaining('Telegram bot reward'), findsNothing);
  });
  shot('8_call', () => const VideoCallPage());
  shot('4_wallet', () => const WalletScreen());
  shot('5_update_new', () => IphoneUpdatePage(updater: appUpdater));
  shot('6_update_none', () {
    _latest = 14;
    return IphoneUpdatePage(updater: appUpdater);
  });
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
      await _wait(t, 60);
      expect(find.textContaining('0%'), findsNothing);
      await t.tap(find.byType(FilledButton));
      await _wait(t, 90);
      debugPrint('UPDATE asked: $asked');
      expect(done, isNotNull);
      expect(File(done!).readAsBytesSync(), data);
      await t.pumpWidget(const SizedBox());
      await _wait(t, 5);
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
}
