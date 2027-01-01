import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/config.dart';
import '../core/lang.dart';
import 'lock.dart';
import 'music.dart';
import 'music_api.dart';

/// The parts of Zane Music that need our server: friends, messages, the boards. The songs themselves do not.
class Social {
  Social._();
  static final Social I = Social._();

  /// Closed in Shamar? Only when the server says so: without internet, or with an older server, the music still plays.
  final closed = ValueNotifier<bool>(false);
  Map<String, dynamic>? _me;
  String? _mail;

  /// Null = no name chosen yet. Another account on this phone starts from nothing.
  Map<String, dynamic>? get me => _mail == AccountApi.I.email ? _me : null;
  set me(Map<String, dynamic>? v) {
    _mail = AccountApi.I.email;
    _me = v;
  }

  /// [me] is from this phone and the server was not asked yet.
  bool old = false;
  void keep(Map<String, dynamic> v) {
    if (me != null || !AccountApi.I.loggedIn) return;
    me = {...v}..remove('pub');
    old = true;
  }

  final unread = ValueNotifier<int>(0);

  static Future<Map<String, dynamic>> get(String p, [Map<String, String> q = const {}]) => BotApi.I.api('/api/friends/$p', query: q);
  static Future<Map<String, dynamic>> post(String p, Map<String, dynamic> b) => BotApi.I.api('/api/friends/$p', body: b);
  static Future<Map<String, dynamic>> music(String p, [Map<String, String> q = const {}]) => BotApi.I.api('/api/music/$p', query: q);
  static Future<Map<String, dynamic>> musicPost(String p, Map<String, dynamic> b) => BotApi.I.api('/api/music/$p', body: b);
  static String url(String p, Map<String, String> q) => Uri.parse('${Config.botServer}/api/friends/$p').replace(queryParameters: {'device': BotApi.I.device, ...q}).toString();

  static String why(Object e) => e is BotError && e.message.isNotEmpty ? (e.code == 'not_found' && e.data.isEmpty ? tx('Not open yet. Try again later.') : tx(e.message)) : tx('Something went wrong. Try again.');

  Future<void> look() async {
    try {
      final d = await music('open');
      closed.value = d['open'] == false;
    } catch (_) {}
  }

  /// Who am I here. Sends this phone's open key, so that friends can lock their messages for it.
  Future<Map<String, dynamic>?> who() async {
    if (!AccountApi.I.loggedIn) return me = null;
    final d = await get('me');
    me = (d['me'] as Map?)?.cast<String, dynamic>();
    old = false;
    if (me != null) unawaited(sendKey());
    return me;
  }

  /// What is heard most in Zonara now. Nothing without a login, without internet or with an older server.
  Future<List<Song>> trend() async {
    if (!AccountApi.I.loggedIn || closed.value) return const [];
    try {
      final d = await music('trend').timeout(const Duration(seconds: 5));
      return [for (final m in (d['songs'] as List? ?? const []).whereType<Map>()) Song.of(m)].where((s) => RegExp(r'^[\w-]{11}$').hasMatch(s.id)).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> sendKey() async {
    try {
      await Lock.I.start();
      if (me?['pub'] == Lock.I.pub) return;
      await post('key', {'pub': Lock.I.pub});
      me?['pub'] = Lock.I.pub;
    } catch (_) {}
  }

  // ---- what was listened to goes to the server once a minute (for the boards, and what friends see) ----
  Future<void> heard(List<(Song, int, bool)> l, Song? now, bool playing) async {
    if (!AccountApi.I.loggedIn || closed.value) return;
    Map<String, Object?> clean(Song s) => {'id': s.id, 'title': s.title, 'artist': s.artist, 'album': s.album, 'thumb': s.thumb, 'ms': s.ms};
    await musicPost('heard', {
      'items': [for (final (s, ms, jam) in l) if (!s.isLocal) {'song': clean(s), 'ms': ms, if (jam) 'jam': true}],
      if (now != null && !now.isLocal) 'now': clean(now),
      'playing': playing,
    });
  }
}

/// Listening together: the list and the place in the song are on the server, every phone follows them.
class Jam extends ChangeNotifier {
  Jam._();
  static final Jam I = Jam._();
  Map<String, dynamic>? now;
  int _run = 0;
  bool get on => now != null;
  bool get mine => now?['mine'] == true;
  bool get leads => mine || (now?['perms'] as Map?)?['control'] == true;
  List<Map> get queue => ((now?['queue'] as List?) ?? const []).cast<Map>();
  int get index => (now?['index'] as num?)?.toInt() ?? 0;

  Future<void> start(List<Song> songs, {int pos = 0, bool open = true, bool all = false}) async {
    final d = await Social.musicPost('jam/start', {'songs': [for (final s in songs.where((s) => !s.isLocal).take(50)) s.toJson()], 'pos': pos, 'open': open, 'all': all});
    _in((d['jam'] as Map).cast<String, dynamic>());
  }

  Future<void> join({String jam = '', String code = ''}) async {
    final d = await Social.musicPost('jam/join', {if (jam.isNotEmpty) 'jam': jam, if (code.isNotEmpty) 'code': code});
    _in((d['jam'] as Map).cast<String, dynamic>());
  }

  void _in(Map<String, dynamic> j) {
    _take(j);
    unawaited(_listen(++_run));
  }

  void _take(Map<String, dynamic> j) {
    now = j;
    notifyListeners();
    unawaited(Music.I.follow(j));
  }

  Future<void> act(String a, [Map<String, dynamic> more = const {}]) async {
    final j = now;
    if (j == null) return;
    final d = await Social.musicPost('jam/act', {'jam': j['id'], 'act': a, ...more});
    if (d['jam'] is Map && now?['id'] == j['id']) _take((d['jam'] as Map).cast<String, dynamic>());
  }

  Future<void> leave() async {
    final j = now;
    over();
    if (j == null) return;
    try {
      await Social.musicPost('jam/act', {'jam': j['id'], 'act': j['mine'] == true && ((j['members'] as List?)?.length ?? 1) < 2 ? 'end' : 'leave'});
    } catch (_) {}
  }

  void over() {
    _run++;
    now = null;
    notifyListeners();
    Music.I.setSound((_) {}); // the own mix and speed again
  }

  Future<void> _listen(int run) async {
    var fails = 0;
    while (run == _run && now != null) {
      try {
        final d = await Social.music('jam', {'jam': '${now!['id']}', 'v': '${now!['v']}', 'wait': '20'});
        if (run != _run) return;
        fails = 0;
        final j = (d['jam'] as Map).cast<String, dynamic>();
        if (j['v'] != now?['v']) _take(j);
      } on BotError catch (e) {
        if (run != _run) return;
        if (e.code == 'jam_over' || e.code == 'music_off') {
          Music.I.say(tx('The Jam has ended.'));
          return over();
        }
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 8)));
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 8)));
      }
    }
  }
}
