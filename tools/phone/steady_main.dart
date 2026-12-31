// Only for the test on an Android emulator (.github/workflows/preview.yml). Never part of the app.
import 'package:flutter/material.dart';
import 'package:videosaver/core/account_api.dart';
import 'package:videosaver/core/bot_api.dart';
import 'package:videosaver/core/lang.dart';
import 'package:videosaver/core/steady.dart';
import 'package:videosaver/core/theme.dart';
import 'package:videosaver/screens/steady_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.I.init();
  await ThemeCtl.I.init();
  await AccountApi.I.init();
  await BotApi.I.init();
  runApp(MaterialApp(theme: appTheme(), home: const SteadyPage()));
  // ignore: avoid_print
  void say(String t) => print('STEADYTEST $t');
  await Future<void>.delayed(const Duration(seconds: 6));
  await Steady.set({'pro': true, 'proUntil': 0, 'speed': 2});
  say('start ${await Steady.start()}');
  var tick = 0;
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
    tick++;
    final v = await Steady.view();
    say('$tick ${v['state']} ping ${v['ping']} gap ${v['gap']} air ${v['airplane']} touch ${v['touch']} auto ${v['auto']} days ${v['days']}');
    if (tick == 22) say('smart ${await Steady.set({'speed': 0})}');
    if (tick == 45) say('refresh ${await Steady.refresh()}');
    if (tick == 85) say('auto ${await Steady.set({'auto': true, 'speed': 2})}');
    if (tick == 90) say('games ${(await Steady.games()).length}');
    if (tick == 92) say('bad address ${await Steady.set({'address': 'x y'})} good ${await Steady.set({'address': 'one.one.one.one'})}');
    if (tick == 98) await Steady.set({'address': ''});
  }
}
