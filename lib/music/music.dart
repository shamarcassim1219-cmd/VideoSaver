import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/native.dart';
import 'music_api.dart';

enum PlayerLook { card, full, vinyl }

/// What plays now, what comes next, liked and played songs. The sound itself is played by the phone (MusicService.kt).
class Music extends ChangeNotifier {
  Music._();
  static final Music I = Music._();
  static const _ch = MethodChannel('zane/music');
  static const _ev = EventChannel('zane/music/events');

  /// The iPhone gets its own player later; until then the box is not shown there.
  static bool get here => !isIos;

  List<Song> queue = [];
  int at = 0;
  bool playing = false, loading = false, shuffle = false;
  int repeat = 0; // 0 off, 1 the whole list, 2 this song
  int dur = 0;
  final pos = ValueNotifier<int>(0);
  String? note; // one line for the person, shown once
  PlayerLook look = PlayerLook.card;
  List<Song> liked = [], recent = [];
  List<Song>? _unshuffled; // the songs after this one, as they were before shuffle

  Song? get now => at >= 0 && at < queue.length ? queue[at] : null;
  List<Song> get next => at + 1 < queue.length ? queue.sublist(at + 1) : const [];
  bool isLiked(Song s) => liked.contains(s);

  StreamSubscription? _sub;
  SharedPreferences? _p;
  bool _started = false;
  Timer? _clock;
  int _basePos = 0;
  final _since = Stopwatch();
  String _radioFor = '';
  int _bad = 0; // songs in a row that could not be played

  Future<void> start() async {
    if (_started) return;
    _started = true;
    final p = _p = await SharedPreferences.getInstance();
    List<Song> read(String k) {
      try {
        return [for (final m in jsonDecode(p.getString(k) ?? '[]') as List) Song.of(m as Map)];
      } catch (_) {
        return [];
      }
    }
    liked = read('musicLiked');
    recent = read('musicRecent');
    look = PlayerLook.values[(p.getInt('musicLook') ?? 0).clamp(0, 2)];
    notifyListeners();
    if (!here) return;
    _sub ??= _ev.receiveBroadcastStream().listen((e) => _event(e as Map), onError: (_) {});
    try {
      // Zanebot was closed while the music went on: the list is still in the player
      final s = await _ch.invokeMapMethod<String, Object?>('state').timeout(const Duration(seconds: 6));
      if (s != null && queue.isEmpty) {
        queue = [for (final m in (s['songs'] as List? ?? const [])) Song.of(m as Map)];
        _event(s);
      }
    } catch (_) {}
  }

  String _last = '';

  void _event(Map e) {
    final i = (e['at'] as num?)?.toInt() ?? 0, was = now;
    final id = '${e['id'] ?? ''}';
    // an answer about the list before this one
    if (id.isNotEmpty && (i >= queue.length || queue[i].id != id)) return;
    if (id.isNotEmpty) at = i;
    playing = e['play'] == true;
    loading = e['load'] == true;
    final d = (e['dur'] as num?)?.toInt() ?? 0;
    dur = d > 0 ? d : (now?.ms ?? 0);
    repeat = (e['repeat'] as num?)?.toInt() ?? repeat;
    _basePos = (e['pos'] as num?)?.toInt() ?? 0;
    _since.reset();
    pos.value = _basePos;
    playing && !loading ? _run() : _halt();
    if (playing && !loading && _basePos > 1500) _bad = 0;
    if (now != null && now != was) _changed(now!);
    final err = e['err'];
    if (err != null) unawaited(_failed('$err'));
    // the time alone has its own listeners: the pages are built again only when something else is new
    final sum = '$at $id $playing $loading $dur $repeat ${queue.length} $note';
    if (sum == _last) return;
    _last = sum;
    notifyListeners();
  }

  /// Between two messages from the player the time goes on here, so that the bar and the lyrics move smoothly.
  void _run() {
    _since.start();
    _clock ??= Timer.periodic(const Duration(milliseconds: 200), (_) {
      final p = _basePos + _since.elapsedMilliseconds;
      pos.value = dur > 0 ? min(p, dur) : p;
    });
  }

  void _halt() {
    _since.stop();
    _clock?.cancel();
    _clock = null;
  }

  Future<void> _failed(String why) async {
    if (why == 'net') {
      note = tx('No internet. Try again.');
      return;
    }
    note = tx('This song cannot be played now.');
    // the next one is tried by itself, but not for ever
    if (++_bad < 3 && at + 1 < queue.length) await jump(at + 1);
  }

  void _changed(Song s) {
    recent = [s, ...recent.where((x) => x != s)].take(60).toList();
    _save('musicRecent', recent);
    unawaited(_more());
  }

  void _save(String k, List<Song> l) => _p?.setString(k, jsonEncode([for (final s in l) s.toJson()]));

  Future<void> _do(String m, [Map<String, Object?> a = const {}]) async {
    if (!here) return;
    try {
      await _ch.invokeMethod(m, a);
    } catch (_) {
      note = tx('Something went wrong. Try again.');
      playing = loading = false;
      _halt();
      notifyListeners();
    }
  }

  /// Plays [list] from [i]. One song alone goes on with songs like it.
  Future<void> play(List<Song> list, [int i = 0]) async {
    if (list.isEmpty) return;
    queue = [...list];
    at = i.clamp(0, list.length - 1);
    _unshuffled = null;
    _radioFor = '';
    _bad = 0;
    note = null;
    playing = loading = true;
    dur = now!.ms;
    pos.value = _basePos = 0;
    _halt();
    if (shuffle) {
      _unshuffled = next;
      queue = [...queue.sublist(0, at + 1), ...([...next]..shuffle())];
    }
    notifyListeners();
    await _do('set', {'songs': [for (final s in queue) s.toPlayer()], 'at': at});
    _changed(now!);
  }

  /// Near the end of the list: more songs like the last one.
  Future<void> _more() async {
    if (queue.isEmpty || next.length > 2 || repeat != 0) return;
    final from = queue.last.id;
    if (_radioFor == from) return;
    _radioFor = from;
    try {
      final l = (await MusicApi.radio(from)).where((s) => !queue.contains(s)).take(25).toList();
      if (l.isEmpty || queue.isEmpty || queue.last.id != from) return;
      queue = [...queue, ...l];
      notifyListeners();
      await _do('add', {'songs': [for (final s in l) s.toPlayer()]});
    } catch (_) {
      _radioFor = ''; // asked again with the next song
    }
  }

  Future<void> toggle() async {
    if (now == null) return;
    playing = !playing;
    if (!playing) _halt();
    notifyListeners();
    await _do(playing ? 'play' : 'pause');
  }

  Future<void> jump(int i) async {
    if (i < 0 || i >= queue.length) return;
    at = i;
    _basePos = pos.value = 0;
    dur = now!.ms;
    playing = loading = true;
    _halt();
    notifyListeners();
    await _do('jump', {'at': i});
  }

  Future<void> skip() async {
    if (at + 1 < queue.length) return jump(at + 1);
    if (repeat == 1) return jump(0);
    await _more();
    if (at + 1 < queue.length) await jump(at + 1);
  }

  /// Like every player: first back to the start of the song, then to the one before.
  Future<void> back() async => pos.value > 4000 || at == 0 ? seek(0) : jump(at - 1);

  Future<void> seek(int ms) async {
    _basePos = pos.value = ms;
    _since.reset();
    await _do('seek', {'ms': ms});
  }

  Future<void> add(Song s) async {
    if (queue.isEmpty) return play([s]);
    if (next.contains(s)) return;
    // right after this song and the ones added before
    queue.insert(at + 1, s);
    notifyListeners();
    await _do('add', {'songs': [s.toPlayer()], 'at': at + 1});
  }

  Future<void> remove(int i) async {
    if (i <= at || i >= queue.length) return;
    queue.removeAt(i);
    notifyListeners();
    await _do('remove', {'at': i});
  }

  Future<void> move(int from, int to) async {
    if (from <= at || to <= at || from >= queue.length || to >= queue.length || from == to) return;
    queue.insert(to, queue.removeAt(from));
    notifyListeners();
    await _tail();
  }

  Future<void> _tail() => _do('tail', {'songs': [for (final s in next) s.toPlayer()]});

  Future<void> setShuffle() async {
    shuffle = !shuffle;
    final rest = next;
    if (shuffle) {
      _unshuffled = rest;
      queue = [...queue.sublist(0, min(at + 1, queue.length)), ...([...rest]..shuffle())];
    } else if (_unshuffled != null) {
      final old = _unshuffled!.where(rest.contains).toList();
      queue = [...queue.sublist(0, at + 1), ...old, ...rest.where((s) => !old.contains(s))];
      _unshuffled = null;
    }
    notifyListeners();
    if (rest.isNotEmpty) await _tail();
  }

  Future<void> setRepeat() async {
    repeat = (repeat + 1) % 3;
    notifyListeners();
    await _do('repeat', {'mode': repeat});
    if (repeat == 0) unawaited(_more());
  }

  void like(Song s) {
    liked = isLiked(s) ? liked.where((x) => x != s).toList() : [s, ...liked];
    _save('musicLiked', liked);
    HapticFeedback.lightImpact();
    notifyListeners();
  }

  void setLook(PlayerLook l) {
    look = l;
    _p?.setInt('musicLook', l.index);
    notifyListeners();
  }

  @visibleForTesting
  void test(List<Song> q, {int i = 0, int position = 0, bool on = true}) {
    queue = [...q];
    at = i;
    playing = on;
    loading = false;
    dur = now?.ms ?? 0;
    pos.value = _basePos = position;
    notifyListeners();
  }
}
