// Only for the test on an Android emulator (.github/workflows/preview.yml). Never part of the app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:videosaver/core/lang.dart';
import 'package:videosaver/core/theme.dart';
import 'package:videosaver/music/music.dart';
import 'package:videosaver/music/music_api.dart';
import 'package:videosaver/music/music_page.dart';
import 'package:videosaver/music/taste.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.I.init();
  await ThemeCtl.I.init();
  final nav = GlobalKey<NavigatorState>();
  runApp(MaterialApp(navigatorKey: nav, theme: appTheme(), home: const MusicPageHome()));
  // ignore: avoid_print
  void say(String t) => print('MUSICTEST $t');
  await Future<void>.delayed(const Duration(seconds: 9));
  await Music.I.start();
  try {
    final l = await MusicApi.songs('bathiya santhush');
    say('search ${l.length} ${l.firstOrNull?.title}');
    say('radio ${(await MusicApi.radio(l.first.id)).length}');
    say('lyrics ${(await MusicApi.lyrics(const Song(id: 'dQw4w9WgXcQ', title: 'Never Gonna Give You Up', artist: 'Rick Astley', ms: 213000))).length}');
  } catch (e) {
    say('lists failed $e');
  }
  // from one song to another: how long is it quiet?
  Future<int> sounds(String id) async {
    final w = Stopwatch()..start();
    while (w.elapsed.inSeconds < 20) {
      final m = Music.I;
      if (m.now?.id == id && m.playing && !m.loading && m.pos.value > 100) return w.elapsedMilliseconds;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return -1;
  }

  const tops = ['dQw4w9WgXcQ', '9bZkp7q19f0', 'kJQP7kiw5Fk', 'JGwWNGJdvx8', 'RgKAFK5djSk', 'OPf0YbXqDm0', 'fJ9rUzIMcZQ', 'hTWKbfoikeg'];
  await Music.I.play([for (final i in tops) Song(id: i, title: 'Top $i', artist: 'Test', thumb: 'https://i.ytimg.com/vi/$i/mqdefault.jpg')]);
  say('NEXT cold ${await sounds(tops[0])}');
  for (var k = 1; k < 6; k++) {
    await Future<void>.delayed(Duration(seconds: k < 3 ? 10 : 5));
    final i = Music.I.at + 1;
    if (i >= Music.I.queue.length) break;
    final id = Music.I.queue[i].id;
    await Music.I.jump(i);
    say('NEXT $k $id ${await sounds(id)} note ${Music.I.note}');
  }
  await Future<void>.delayed(const Duration(seconds: 4));
  await Music.I.seek(Music.I.dur - 7000);
  final was = Music.I.now?.id, clock = Stopwatch()..start();
  var quiet = 0, seen = -1, since = 0;
  while (clock.elapsed.inSeconds < 16) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    final m = Music.I;
    if (m.loading || m.pos.value == seen) {
      if (clock.elapsedMilliseconds > 3000) quiet = quiet > clock.elapsedMilliseconds - since ? quiet : clock.elapsedMilliseconds - since;
    } else {
      seen = m.pos.value;
      since = clock.elapsedMilliseconds;
    }
  }
  say('NEXT by itself $was -> ${Music.I.now?.id}, longest stop $quiet ms');
  // GitHub's machines are refused by YouTube for most songs: one that is let through, again and again
  const ids = ['dQw4w9WgXcQ', 'dQw4w9WgXcQ', 'dQw4w9WgXcQ', 'dQw4w9WgXcQ'];
  await Music.I.play([for (final i in ids) Song(id: i, title: 'Song $i', artist: 'Test', thumb: 'https://i.ytimg.com/vi/$i/mqdefault.jpg')]);
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(const Duration(seconds: 2));
    final m = Music.I;
    say('at ${m.at} play ${m.playing} load ${m.loading} pos ${m.pos.value} dur ${m.dur} list ${m.queue.length} note ${m.note}');
    if (i == 6 && nav.currentContext != null && nav.currentContext!.mounted) openPlayer(nav.currentState!.context);
    if (i == 9) await m.seek(60000);
    if (i == 17) m.setSound((s) => s.use('8D'));
    if (i == 20) m.setSound((s) => s.use('Nightcore'));
    if (i == 24) m.setSound((s) => (s..use('Bass')..mix = 'cross'..secs = 6).silence = true);
    if (i == 26) await m.seek(m.dur - 16000);
    if (i == 38) m.setSound((s) => (s..use('Flat')..on = false).mix = 'auto');
    if (i == 39) await m.seek(m.dur - 20000);
    if (i == 52) say('kept ${await m.cacheSize()}');
    if (i == 14) Music.I.setLook(PlayerLook.vinyl);
  }
  // the sleep timer of the player itself, as when the pages were swiped away
  const ch = MethodChannel('zane/music');
  Music.I.setSound((s) => s.mix = 'cross');
  await ch.invokeMethod('sleep', {'min': 0});
  final on = Music.I.at;
  await Music.I.play([for (var i = 0; i < 3; i++) Song(id: ids[0], title: 'Sleep $i', artist: 'Test')]);
  await sounds(ids[0]);
  await Music.I.seek(Music.I.dur - 9000);
  await Future<void>.delayed(const Duration(seconds: 14));
  say('SLEEP end: play ${Music.I.playing} at ${Music.I.at} left ${Music.I.dur - Music.I.pos.value} (was $on)');
  await Music.I.toggle();
  await Future<void>.delayed(const Duration(seconds: 5));
  say('SLEEP goes on: play ${Music.I.playing} at ${Music.I.at} pos ${Music.I.pos.value}');
  await ch.invokeMethod('sleep', {'min': 1});
  say('SLEEP state ${(await ch.invokeMapMethod<String, Object?>('state'))?['sleep']}');
  await Future<void>.delayed(const Duration(seconds: 55));
  say('SLEEP before: play ${Music.I.playing}');
  await Future<void>.delayed(const Duration(seconds: 8));
  say('SLEEP after: play ${Music.I.playing}');
  Music.I.setSound((s) => s.mix = 'off');
  try {
    final f = File('${Directory.systemTemp.path}/z.png');
    await f.writeAsBytes((await rootBundle.load('assets/google.png')).buffer.asUint8List());
    say('PICTURE ${await const MethodChannel('zane/media').invokeMethod('save', {'path': f.path, 'name': 'Zonara-1.png', 'mime': 'image/png'})}');
  } catch (e) {
    say('PICTURE failed $e');
  }
  // the line breaks (tools/phone/music.sh turns the network off), like a VPN that changes its server: the song must start by itself after it
  say('LINE cut');
  await Future<void>.delayed(const Duration(seconds: 5));
  await Music.I.cacheClear();
  await Music.I.play([const Song(id: 'dQw4w9WgXcQ', title: 'After the break', artist: 'Test')]);
  for (var i = 0; i < 26; i++) {
    await Future<void>.delayed(const Duration(seconds: 2));
    final m = Music.I;
    say('line $i play ${m.playing} load ${m.loading} pos ${m.pos.value}');
  }
  // the network drops the open lines without a word (tools/phone/music.sh), as mobile networks do: the next song must not wait for them
  await Music.I.cacheClear();
  await Music.I.play([const Song(id: 'dQw4w9WgXcQ', title: 'Before', artist: 'Test')]);
  await Future<void>.delayed(const Duration(seconds: 6));
  say('STALE now');
  await Future<void>.delayed(const Duration(seconds: 7));
  Music.I.setSound((s) => (s..wifi = 'low').mobile = 'low'); // another file of the same song
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final w = Stopwatch()..start();
  await Music.I.play([const Song(id: 'dQw4w9WgXcQ', title: 'Dead lines', artist: 'Test')]);
  while (w.elapsed.inSeconds < 70) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (Music.I.playing && !Music.I.loading && Music.I.pos.value > 300) break;
  }
  say('stale: plays after ${w.elapsedMilliseconds} ms, pos ${Music.I.pos.value}, load ${Music.I.loading}, note ${Music.I.note}');
  Music.I.setSound((s) => (s..wifi = 'high').mobile = 'high');
  // the pages with real covers, for pictures
  try {
    final l = [for (final q in const ['sinhala songs', 'yohani', 'wayo', 'sanuka']) ...(await MusicApi.songs(q)).take(4)];
    for (final (i, s) in l.indexed) {
      if (i.isEven) Music.I.like(s);
      Taste.I.add(s, 200000, fresh: true);
    }
    Music.I.recent = [...l.reversed, ...Music.I.recent];
    Music.I.lists.addAll([MyList('Road trip', l.take(6).toList()), MyList('Night', l.skip(8).toList())]);
  } catch (e) {
    say('tour $e');
  }
  for (var t = 0; t < 3; t++) {
    nav.currentState!.pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => MusicPageHome(tab: t)), (_) => false);
    await Future<void>.delayed(const Duration(seconds: 12));
    say('TOUR $t');
    await Future<void>.delayed(const Duration(seconds: 16));
  }
  say('END');
}
