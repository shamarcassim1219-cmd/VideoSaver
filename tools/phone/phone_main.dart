// Only for the test on an Android emulator (.github/workflows/preview.yml): cuts real videos with the phone's own code,
// sends the results to the test machine and then shows the call page with a video. Never part of the app.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:videosaver/core/bot_api.dart';
import 'package:videosaver/core/lang.dart';
import 'package:videosaver/core/native.dart';
import 'package:videosaver/core/theme.dart';
import 'package:videosaver/screens/photo_editor.dart';
import 'package:videosaver/screens/video_call_page.dart';

const _pc = 'http://10.0.2.2:8000';
Future<void> _put(String name, List<int> data) async {
  final c = HttpClient();
  final r = await c.putUrl(Uri.parse('$_pc/$name'));
  r.add(data);
  await (await r.close()).drain<void>();
  c.close();
}

Future<File> _get(String name) async {
  final c = HttpClient();
  final r = await (await c.getUrl(Uri.parse('$_pc/$name'))).close();
  final f = File('${Directory.systemTemp.path}/$name');
  await r.pipe(f.openWrite());
  c.close();
  return f;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = StringBuffer();
  Future<void> say(String m) async {
    log.writeln(m);
    await _put('phone.txt', utf8.encode(log.toString()));
  }

  runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('testing')))));
  if (const bool.fromEnvironment('PHOTO')) {
    // packing a photo: four fields of colour must come back as they were
    const w = 640, h = 480;
    final px = Uint8List(w * h * 4);
    const cols = [[230, 40, 30], [30, 200, 60], [20, 60, 220], [250, 240, 230]];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final c = cols[(y < h ~/ 2 ? 0 : 2) + (x < w ~/ 2 ? 0 : 1)], o = (y * w + x) * 4;
        px[o] = c[0]; px[o + 1] = c[1]; px[o + 2] = c[2]; px[o + 3] = 255;
      }
    }
    final j = await Native.jpeg(px, w, h);
    await say('JPEG ${j?.length}');
    if (j != null) await _put('fields.jpg', j);
    await Lang.I.init();
    await ThemeCtl.I.init();
    final f = await _get('photo.jpg');
    final nav = GlobalKey<NavigatorState>();
    runApp(MaterialApp(navigatorKey: nav, debugShowCheckedModeBanner: false, theme: appTheme(), home: const Scaffold()));
    await say('PAGE');
    await Future.delayed(const Duration(seconds: 1));
    final e = await PhotoEditor.open(nav.currentContext!, await f.readAsBytes(), caption: 'hello');
    await say('SENT ${e?.bytes.length} ${e?.caption}');
    if (e != null) await _put('sent.jpg', e.bytes);
    return;
  }
  try {
    for (final (name, from, to, side) in [('up.mp4', 0, 0, 640), ('up.mp4', 3000, 9000, 640), ('turned.mp4', 2000, 7000, 640), ('wide.mp4', 1500, 4500, 640), ('silent.mp4', 1000, 4000, 640), ('up.mp4', 4000, 12000, 512), ('small.mp4', 1000, 3000, 640)]) {
      final f = await _get(name), t = DateTime.now();
      var top = 0;
      final job = Native.clipVideo(f.path, startMs: from, endMs: to, side: side);
      var over = false;
      job.whenComplete(() => over = true);
      while (!over) {
        await Future.delayed(const Duration(milliseconds: 100));
        final p = await Native.clipProgress();
        if (p > top) top = p;
      }
      final out = await job, ms = DateTime.now().difference(t).inMilliseconds;
      await say('CLIP $name $from-$to side$side: ${out == null ? 'FAILED' : 'ok'} ${ms}ms seen $top% ${await f.length()} -> ${out == null ? 0 : await File(out).length()}');
      if (out != null) await _put('out_${name.split('.').first}_${from}_$side.mp4', await File(out).readAsBytes());
    }
    final f = await _get('up.mp4');
    final a = Native.clipVideo(f.path, startMs: 0, endMs: 0);
    await Future.delayed(const Duration(milliseconds: 400));
    final b = await Native.clipVideo(f.path, startMs: 1000, endMs: 3000);
    await say('SECOND STOPS FIRST: first ${await a == null}, second ${b != null}');
    final bad = File('${Directory.systemTemp.path}/bad.mp4')..writeAsBytesSync(List.filled(5000, 7));
    await say('NOT A VIDEO: ${await Native.clipVideo(bad.path, startMs: 0, endMs: 1000) == null}, pictures ${(await Native.videoFrames(bad.path, 4)).length}');
    final pics = await Native.videoFrames(f.path, 8);
    await say('PICTURES: ${pics.length}, ${pics.map((e) => e.length).join(' ')}');
    // the small pictures of what was saved before
    const media = MethodChannel('zane/media');
    for (final (name, mime) in [('up.mp4', 'video/mp4'), ('turned.mp4', 'video/mp4'), ('photo.jpg', 'image/jpeg')]) {
      final uri = await media.invokeMethod<String>('save', {'path': (await _get(name)).path, 'name': 'saved_$name', 'mime': mime});
      final b = await media.invokeMethod<Uint8List>('thumb', {'uri': uri, 'mime': mime});
      await say('THUMB $name $uri ${b?.length}');
      if (b != null) await _put('thumb_${name.split('.').first}.jpg', b);
    }
    await say('THUMB of nothing: ${await media.invokeMethod<Uint8List>('thumb', {'uri': 'content://media/external/video/media/999999', 'mime': 'video/mp4'})}');
    await Lang.I.init();
    await ThemeCtl.I.init();
    await BotApi.I.init();
  } catch (e, s) {
    await say('ERROR $e\n$s');
  }
  final asked = <String>[];
  final srv = MockClient.streaming((r, body) async {
    final n = await body.fold<int>(0, (a, b) => a + b.length);
    asked.add('${r.url.path}${r.url.hasQuery ? '?${r.url.queryParameters.keys.join(',')}' : ''} $n');
    await say('ASKED ${asked.last}');
    final o = r.url.path.endsWith('/file') ? {'ok': true, 'id': 'abc'} : {'ok': true, 'maxMinutes': 1, 'jobs': [], 'history': [], 'call': null, 'last': null};
    return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(o))), 200);
  });
  final f = await _get('up.mp4');
  http.runWithClient(() => runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: appTheme(), home: VideoCallPage(video: XFile(f.path)))), () => srv);
  await say('PAGE');
}
