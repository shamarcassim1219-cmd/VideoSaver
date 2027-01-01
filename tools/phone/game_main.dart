// Only for the test on an Android emulator (.github/workflows/preview.yml). Never part of the app.
import 'package:flutter/material.dart';
import 'package:videosaver/core/account_api.dart';
import 'package:videosaver/core/bot_api.dart';
import 'package:videosaver/core/game_mode.dart';
import 'package:videosaver/core/lang.dart';
import 'package:videosaver/core/theme.dart';
import 'package:videosaver/screens/game_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.I.init();
  await ThemeCtl.I.init();
  await AccountApi.I.init();
  await BotApi.I.init();
  runApp(MaterialApp(theme: appTheme(), home: const GamePage()));
  // ignore: avoid_print
  void say(String t) => print('GAMETEST $t');
  var asked = false, played = false;
  for (var i = 0;; i++) {
    await Future<void>.delayed(const Duration(seconds: 2));
    try {
      final v = await GameMode.view();
      say('${v['shizuku']} connected ${v['connected']} overlay ${v['overlay']} on ${v['on']} temp ${v['temp']} dev ${v['dev']} sessions ${v['sessions']}');
      if (v['shizuku'] == 'ask' && !asked) {
        asked = true;
        say('asking ${await GameMode.ask()}');
      }
      if (v['connected'] == true && v['overlay'] == true && !played) {
        played = true;
        say('games ${[for (final g in await GameMode.games()) g['name']]} all ${(await GameMode.games(all: true)).length}');
        await Future<void>.delayed(const Duration(seconds: 4));
        say('play ${await GameMode.play('test.fakegame')}');
      }
    } catch (e) {
      say('error $e');
    }
  }
}
