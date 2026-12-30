// Only for the test on an emulated phone: this is what the "new version" of tools/phone/start.sh runs. It writes and reads the kept
// chats with the phone's own code and sends the result to the test machine. Never part of the app.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:videosaver/core/chat_keep.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('new version')))));
  final log = StringBuffer();
  const ch = MethodChannel('ms/update');
  Map chat(int n) => {'name': 'Nimali', 'msgs': [for (var i = 0; i < n; i++) {'id': 'm$i', 'at': 1000 + i, 'text': 'සිංහල 😀 hello $i'}]};
  try {
    log.writeln('version ${await ch.invokeMethod('versionCode')}');
    ChatKeep.put('94771', 'a@s', chat(800));
    ChatKeep.put('94771', 'b@s', chat(3));
    ChatKeep.put('94772', 'a@s', chat(5));
    ChatKeep.put('94771', 'locked@s', chat(5), disk: false);
    await Future.delayed(const Duration(seconds: 4));
    ChatKeep.forget();
    final w = Stopwatch()..start();
    final a = await ChatKeep.get('94771', 'a@s');
    log.writeln('read ${(a?['msgs'] as List?)?.length} in ${w.elapsedMilliseconds} ms, same ${jsonEncode(a) == jsonEncode(chat(800))}');
    log.writeln('locked on disk ${await ChatKeep.get('94771', 'locked@s') != null}');
    await ChatKeep.drop('94771', 'b@s');
    ChatKeep.forget();
    log.writeln('one dropped ${await ChatKeep.get('94771', 'b@s') == null}, other there ${await ChatKeep.get('94771', 'a@s') != null}');
    await ChatKeep.drop('94771');
    ChatKeep.forget();
    log.writeln('account dropped ${await ChatKeep.get('94771', 'a@s') == null}, other account there ${await ChatKeep.get('94772', 'a@s') != null}');
  } catch (e) {
    log.writeln('FAILED $e');
  }
  final c = HttpClient();
  final r = await c.postUrl(Uri.parse('http://10.0.2.2:8099/keep'));
  final b = utf8.encode(log.toString());
  r.contentLength = b.length;
  r.add(b);
  await (await r.close()).drain<void>();
}
