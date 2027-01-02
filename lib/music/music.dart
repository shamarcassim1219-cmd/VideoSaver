import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lang.dart';
import '../core/native.dart';
import 'ios_sound.dart';
import 'music_api.dart';
import 'social.dart';
import 'taste.dart';

enum PlayerLook { card, full, vinyl }

/// An own playlist.
class MyList {
  String name;
  List<Song> songs;
  MyList(this.name, this.songs);
  Map<String, Object?> toJson() => {'name': name, 'songs': [for (final s in songs) s.toJson()]};
}

/// The choices of the Sound, Mix and Settings pages.
/// The music stops by itself: after some minutes, or (0) when the song that plays now ends.
class Sleep {
  final int minutes;
  final DateTime at;
  const Sleep(this.minutes, this.at);
}

class Sound {
  bool on = false, orbit = false, level = false, silence = false, tint = true, black = false, near = true;
  String preset = 'Flat', mix = 'off', wifi = 'high', mobile = 'high';
  List<double> eq = [0, 0, 0, 0, 0];
  double bass = 0, reverb = 0, rpm = 8, speed = 1, pitch = 1;
  int secs = 6;

  static const names = ['8D', 'Bass', 'Slowed', 'Nightcore', 'Lo-fi', 'Vocals', 'Rock', 'Electronic', 'Hall'];
  void use(String p) {
    preset = p;
    on = true;
    orbit = p == '8D';
    eq = switch (p) { 'Bass' => [5, 3, 0, 0, 1], 'Slowed' => [2, 1, 0, -1, -2], 'Nightcore' => [0, 0, 1, 2, 2], 'Lo-fi' => [2, 1, 0, -4, -9], 'Vocals' => [-3, -1, 3, 4, 1], 'Rock' => [4, 2, -1, 2, 4], 'Electronic' => [5, 2, -1, 2, 4], 'Hall' => [0, 0, 0, 1, 1], '8D' => [2, 0, 0, 1, 2], _ => [0, 0, 0, 0, 0] };
    bass = switch (p) { 'Bass' => 6, '8D' => 2, _ => 0 };
    reverb = switch (p) { 'Slowed' => .45, 'Hall' => .6, '8D' => .2, 'Lo-fi' => .12, _ => 0 };
    speed = switch (p) { 'Slowed' => .85, 'Nightcore' => 1.22, 'Lo-fi' => .95, _ => 1 };
    pitch = switch (p) { 'Slowed' => .88, 'Nightcore' => 1.24, 'Lo-fi' => .97, _ => 1 };
    rpm = 8;
  }

  Map<String, Object?> toJson() => {'on': on, 'orbit': orbit, 'level': level, 'silence': silence, 'tint': tint, 'black': black, 'near': near, 'preset': preset, 'mix': mix, 'wifi': wifi, 'mobile': mobile, 'eq': eq, 'bass': bass, 'reverb': reverb, 'rpm': rpm, 'speed': speed, 'pitch': pitch, 'secs': secs};
  void read(Map m) {
    double n(String k, double d) => (m[k] as num?)?.toDouble() ?? d;
    on = m['on'] == true;
    orbit = m['orbit'] == true;
    level = m['level'] == true;
    silence = m['silence'] == true;
    tint = m['tint'] != false;
    black = m['black'] == true;
    near = m['near'] != false;
    preset = '${m['preset'] ?? 'Flat'}';
    mix = const ['fade', 'cross', 'auto'].contains(m['mix']) ? m['mix'] as String : 'off';
    wifi = m['wifi'] == 'low' ? 'low' : 'high';
    mobile = m['mobile'] == 'low' ? 'low' : 'high';
    if (m['eq'] case final List l when l.length == 5) eq = [for (final x in l) (x as num).toDouble()];
    bass = n('bass', 0);
    reverb = n('reverb', 0);
    rpm = n('rpm', 8);
    speed = n('speed', 1);
    pitch = n('pitch', 1);
    secs = n('secs', 6).round();
  }
}

/// What plays now, what comes next, liked and played songs. The sound itself is played by the phone (MusicService.kt).
class Music extends ChangeNotifier {
  Music._();
  static final Music I = Music._();
  static const _ch = MethodChannel('zane/music');
  Future<String> notes() async => (await _ch.invokeListMethod<String>('notes').catchError((_) => null) ?? const []).join('\n');
  static const _ev = EventChannel('zane/music/events');

  static bool get here => true;

  List<Song> queue = [];
  int at = 0;
  bool playing = false, loading = false, shuffle = false;
  int repeat = 0; // 0 off, 1 the whole list, 2 this song
  int dur = 0;
  final pos = ValueNotifier<int>(0);
  String? note; // one line for the person, shown once
  PlayerLook look = PlayerLook.card;
  List<Song> liked = [], recent = [];
  List<MyList> lists = [];
  final sound = Sound();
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
  int _vpn = 0; // how often in a row YouTube refused a song to the VPN server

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
    try {
      mySounds = (jsonDecode(p.getString('musicMine') ?? '[]') as List).cast<Map>();
    } catch (_) {}
    try {
      lists = [for (final m in jsonDecode(p.getString('musicLists') ?? '[]') as List) MyList('${(m as Map)['name']}', [for (final x in m['songs'] as List) Song.of(x as Map)])];
      sound.read(jsonDecode(p.getString('musicSound') ?? '{}') as Map);
    } catch (_) {}
    Taste.I.start(p);
    Shown.I.start(p);
    look = PlayerLook.values[(p.getInt('musicLook') ?? 0).clamp(0, 2)];
    notifyListeners();
    if (isIos) IosSound.start();
    unawaited(_sendSound());
    unawaited(Social.I.look());
    warm(recent.take(1));
    _sub ??= _ev.receiveBroadcastStream().listen((e) => _event(e as Map), onError: (_) {});
    try {
      // Zanebot was closed while the music went on: the list is still in the player
      final s = await _ch.invokeMapMethod<String, Object?>('state').timeout(const Duration(seconds: 6));
      if (s != null && queue.isEmpty) {
        queue = [for (final m in (s['songs'] as List? ?? const [])) Song.of(m as Map)];
        final z = s['sleep'];
        if (z is List && z.length == 2) _sleepIs((z[0] as num).toInt(), Duration(milliseconds: max(0, (z[1] as num).toInt())));
        _event(s);
      }
    } catch (_) {}
  }

  /// These songs are looked at now: their addresses are asked for before the tap, so that they begin at once.
  void warm(Iterable<Song> l) {
    if (isIos) return;
    unawaited(_ch.invokeMethod<void>('warm', {'ids': [for (final s in l.take(3)) if (!s.isLocal) s.id]}).catchError((_) {}));
  }

  @visibleForTesting
  void testEvent(Map e) => _event(e);

  String _last = '';
  int _odd = 0;

  /// The pages and the player do not have the same list any more: the player is right.
  Future<void> _again() async {
    _odd = 0;
    if (Jam.I.on) return;
    try {
      final s = await _ch.invokeMapMethod<String, Object?>('state').timeout(const Duration(seconds: 6));
      final l = [for (final m in (s?['songs'] as List? ?? const [])) Song.of(m as Map)];
      if (l.isEmpty) return;
      queue = l;
      _unshuffled = null;
      _event(s!);
      notifyListeners();
    } catch (_) {}
  }

  void _event(Map e) {
    final i = (e['at'] as num?)?.toInt() ?? 0, was = now;
    final id = '${e['id'] ?? ''}';
    // an answer about the list before this one
    if (id.isNotEmpty && (i >= queue.length || queue[i].id != id)) {
      if (++_odd >= 5) unawaited(_again()); // the player really has another list
      return;
    }
    _odd = 0;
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
    if (playing && !loading && _basePos > 1500) _bad = _vpn = 0;
    if (now != null && now != was) {
      if (was != null && sleep.value?.minutes == 0) _asleep(); // it went over before the last second was seen
      _changed(now!);
      if (Jam.I.on && was != null && i == _jamAt + 1) unawaited(_jamDone());
    }
    _count();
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

  final _swapped = <String>{};

  int _touch = 0; // whatever was asked of the player last
  String _netId = '';

  /// A song that does not play is left out and the next one comes. Only without internet the same one is waited for.
  Future<void> _failed(String why) async {
    if (why == 'net') {
      note = tx('No internet. Try again.');
      final id = now?.id ?? '', touch = _touch, first = _netId != id;
      _netId = id;
      // the player tries the same song again by itself first (the VPN changed its server, the signal was gone for a moment)
      if (first) await Future<void>.delayed(const Duration(seconds: 5));
      if (now?.id != id || touch != _touch || playing && first || !await MusicApi.line()) return;
      if (now?.id != id || touch != _touch) return;
    }
    if (why == 'vpn') {
      // YouTube refuses some songs to a busy VPN server and gives others: another version, then the next songs. After a few it stops and says why.
      if (Jam.I.on || ++_vpn > 6) {
        note = tx('YouTube gives no songs to this VPN server. Choose another server.');
        notifyListeners();
        return;
      }
    }
    // the same song is often there a second time, and that one can be played
    final s = now;
    if (s != null && !s.isLocal && !Jam.I.on && _swapped.add(s.id)) {
      try {
        final o = await MusicApi.match(s).timeout(const Duration(seconds: 8));
        if (now != s) return;
        if (o != null && _swapped.add(o.id)) {
          queue[at] = Song(id: o.id, title: s.title, artist: s.artist, album: s.album, thumb: o.thumb, ms: o.ms);
          playing = loading = true;
          notifyListeners();
          await _do('set', {'songs': [for (final x in queue) x.toPlayer()], 'at': at, if (pos.value > 8000) 'pos': pos.value});
          return;
        }
      } catch (_) {}
      if (now != s) return;
    }
    note = tx(why == 'vpn' ? 'Not given to this VPN server. Trying the next song.' : 'This song cannot be played now.');
    notifyListeners();
    await _skip();
  }

  Future<void> _skip() async {
    if (++_bad >= 8) return; // not for ever
    final touch = _touch;
    if (at + 1 >= queue.length && repeat == 0) {
      _radioFor = '';
      await _more(); // the last one of the list: songs like it come behind it
    }
    if (touch != _touch) return;
    if (at + 1 < queue.length) return jump(at + 1);
    if (repeat != 0 && queue.length > 1) return jump(0);
  }

  void _changed(Song s) {
    _fresh = true;
    recent = [s, ...recent.where((x) => x != s)].take(150).toList();
    _save('musicRecent', recent);
    unawaited(_more());
  }

  // ---- how long was listened: for Wrapped (on the phone) and the boards (once a minute) ----
  final _ticks = Stopwatch();
  Song? _counting;
  bool _fresh = true, _wasOn = false;
  final _send = <String, (Song, int, bool)>{};
  DateTime _sent = DateTime.now();

  void _count() {
    final on = playing && !loading, ms = _ticks.elapsedMilliseconds, s = _counting;
    _ticks.reset();
    // a gap of more than a few seconds was not listening (the phone slept, another app had the sound)
    if (_wasOn && s != null && ms > 0 && ms < 5000) {
      Taste.I.add(s, (ms * (sound.on ? sound.speed : 1)).round(), fresh: _fresh);
      _fresh = false;
      final o = _send[s.id];
      _send[s.id] = (s, (o?.$2 ?? 0) + ms, Jam.I.on);
    }
    _counting = now;
    on ? _ticks.start() : _ticks.stop();
    if (_wasOn != on || DateTime.now().difference(_sent).inSeconds >= 60) {
      if (_wasOn != on && DateTime.now().difference(_sent).inSeconds < 5 && _send.isEmpty) {
        _wasOn = on;
        return;
      }
      _sent = DateTime.now();
      Taste.I.save();
      final l = _send.values.toList();
      _send.clear();
      // no internet: the time is not lost, it goes with the next one
      unawaited(Social.I.heard(l, now, on).catchError((_) {
        for (final (s, ms, jam) in l) {
          _send[s.id] = (s, (_send[s.id]?.$2 ?? 0) + ms, jam);
        }
      }));
    }
    _wasOn = on;
  }

  // ---- own playlists ----
  void saveLists() {
    _p?.setString('musicLists', jsonEncode([for (final l in lists) l.toJson()]));
    notifyListeners();
  }

  void addTo(MyList l, Song s) {
    if (!l.songs.contains(s)) l.songs.add(s);
    saveLists();
  }

  // ---- sound ----
  Future<void> _sendSound() => _do('sound', {...sound.toJson(), if (Jam.I.on) 'mix': 'off', if (Jam.I.on) 'speed': 1.0, if (Jam.I.on) 'silence': false});
  // ---- sleep timer ----
  final sleep = ValueNotifier<Sleep?>(null);
  Timer? _sleepT;
  void setSleep(int? minutes) {
    // the player of Android keeps it too: these pages may be swiped away by then
    if (!isIos) unawaited(_ch.invokeMethod<void>('sleep', {'min': minutes ?? -1}).catchError((_) {}));
    _sleepIs(minutes, Duration(minutes: minutes ?? 0));
  }

  void _sleepIs(int? minutes, Duration left) {
    _sleepT?.cancel();
    pos.removeListener(_songEnd);
    sleep.value = minutes == null ? null : Sleep(minutes, DateTime.now().add(left));
    if (minutes == null) return;
    if (minutes == 0) {
      pos.addListener(_songEnd);
    } else {
      _sleepT = Timer(left, _asleep);
    }
  }

  void _songEnd() {
    if (playing && dur > 5000 && dur - pos.value < 900) _asleep();
  }

  void _asleep() {
    setSleep(null);
    if (playing) unawaited(toggle());
  }

  // ---- sounds of one's own ----
  List<Map> mySounds = [];
  void keepSound(String name) {
    mySounds = [for (final m in mySounds) if (m['name'] != name) m, {...sound.toJson(), 'name': name}];
    if (mySounds.length > 6) mySounds.removeAt(0);
    _p?.setString('musicMine', jsonEncode(mySounds));
    setSound((s) => s.preset = name);
  }

  void dropSound(String name) {
    mySounds = [for (final m in mySounds) if (m['name'] != name) m];
    _p?.setString('musicMine', jsonEncode(mySounds));
    if (sound.preset == name) setSound((s) => s.preset = 'Flat');
    notifyListeners();
  }

  void useSound(Map m) => setSound((s) {
        // only how it sounds: quality and the look stay as they are
        final keep = s.toJson();
        s.read({...keep, for (final k in const ['orbit', 'eq', 'bass', 'reverb', 'rpm', 'speed', 'pitch']) k: m[k], 'preset': m['name'], 'on': true});
      });

  void setSound(void Function(Sound s) f) {
    f(sound);
    _p?.setString('musicSound', jsonEncode(sound.toJson()));
    notifyListeners();
    unawaited(_sendSound());
  }

  Future<List<Song>?> local() async {
    if (await _ch.invokeMethod<bool>('localAsk') != true) return null;
    final l = await _ch.invokeListMethod<Map>('local') ?? const [];
    return [for (final m in l) Song.of(m)];
  }

  Future<int> cacheSize() async => (await _ch.invokeMethod<int>('cacheSize')) ?? 0;
  Future<void> cacheClear() => _ch.invokeMethod('cacheClear');

  void say(String t) {
    note = t;
    notifyListeners();
  }

  // ---- Jam: this phone follows the list on the server ----
  int _jamAt = 0;
  Future<void> follow(Map j) async {
    final q = [for (final x in j['queue'] as List) Song.of((x as Map)['song'] as Map)];
    final i = ((j['index'] as num?) ?? 0).toInt(), p = ((j['pos'] as num?) ?? 0).toInt(), on = j['playing'] == true;
    if (q.isEmpty) return;
    final same = queue.length <= q.length && queue.isNotEmpty && List.generate(queue.length, (k) => queue[k] == q[k]).every((x) => x);
    _jamAt = i;
    if (!same) {
      queue = q;
      at = i;
      playing = on;
      loading = on;
      _unshuffled = null;
      shuffle = false;
      dur = now!.ms;
      pos.value = _basePos = p;
      _halt();
      notifyListeners();
      await _sendSound();
      await _do('set', {'songs': [for (final s in queue) s.toPlayer()], 'at': at, 'pos': p, 'play': on});
      return;
    }
    if (queue.length < q.length) {
      final add = q.sublist(queue.length);
      queue = q;
      await _do('add', {'songs': [for (final s in add) s.toPlayer()]});
    }
    if (at != i) {
      at = i;
      await _do('jump', {'at': i});
      if (p > 1500) await _do('seek', {'ms': p});
      if (!on) await _do('pause');
    } else {
      // a little apart is not heard; jumping all the time is
      if ((pos.value - p).abs() > 2500) await _seek(p);
      if (playing != on) await _do(on ? 'play' : 'pause');
    }
    playing = on;
    notifyListeners();
  }

  Future<void> _jamDone() async {
    final q = Jam.I.queue;
    if (_jamAt < q.length) {
      try {
        await Jam.I.act('done', {'qid': q[_jamAt]['qid']});
      } catch (_) {}
    }
  }

  /// In a Jam a button asks the server. True = that was it.
  bool _jam(String a, [Map<String, dynamic> m = const {}]) {
    if (!Jam.I.on) return false;
    if (!Jam.I.leads) {
      say(tx('Only the host can do this.'));
      return true;
    }
    unawaited(Jam.I.act(a, m).catchError((e) => say(Social.why(e as Object))));
    return true;
  }

  void _save(String k, List<Song> l) => _p?.setString(k, jsonEncode([for (final s in l) s.toJson()]));

  Future<void> _do(String m, [Map<String, Object?> a = const {}]) async {
    if (const {'pause', 'play', 'jump', 'set', 'toggle', 'stop'}.contains(m)) _touch++;
    try {
      await _ch.invokeMethod(m, a);
    } catch (e) {
      // the player was closed by the phone: it gets the list again and goes on from here
      if (e is PlatformException && e.code == 'empty' && queue.isNotEmpty && m != 'set') {
        return _do('set', {'songs': [for (final s in queue) s.toPlayer()], 'at': at, 'pos': pos.value, 'play': true});
      }
      note = tx('Something went wrong. Try again.');
      playing = loading = false;
      _halt();
      notifyListeners();
    }
  }

  /// Plays [list] from [i]. One song alone goes on with songs like it.
  Future<void> play(List<Song> list, [int i = 0]) async {
    if (list.isEmpty) return;
    if (Jam.I.on) {
      // in a Jam a song that is tapped goes to the list of everybody
      unawaited(Jam.I.act('add', {'songs': [list[i.clamp(0, list.length - 1)].toJson()]}).then((_) => say(tx('Added')), onError: (Object e) => say(Social.why(e))));
      return;
    }
    queue = [...list];
    at = i.clamp(0, list.length - 1);
    _unshuffled = null;
    _radioFor = '';
    mood = Mood.any;
    _bad = _vpn = 0;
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
    if (queue.isEmpty || next.length > 2 || repeat != 0 || Jam.I.on || !sound.near) return;
    final from = queue.last.id;
    if (_radioFor == from) return;
    _radioFor = from;
    try {
      // never one that was heard already: when there are too few new ones, the songs near another song are asked for
      final l = <Song>[], asked = <String>{};
      var seed = queue.last.isLocal ? (recent.where((s) => !s.isLocal).firstOrNull?.id ?? '') : from;
      for (var turn = 0; turn < 4 && l.length < 8 && seed.isNotEmpty; turn++) {
        asked.add(seed);
        final got = await MusicApi.radio(seed);
        l.addAll(got.where((s) => !queue.contains(s) && !l.contains(s) && !Taste.I.known(s.id) && (s.ms == 0 || s.ms < 900000)));
        seed = got.reversed.map((s) => s.id).firstWhere((x) => !asked.contains(x), orElse: () => '');
      }
      // the neighbours of a song this person loves come in between: the list keeps to the own vibe and does not drift away
      final love = mood == Mood.any && !queue.last.isLocal ? Vibe.now.anchor(queue.last) : null;
      if (love != null && !asked.contains(love.id)) {
        final more = (await MusicApi.radio(love.id).catchError((_) => <Song>[])).where((s) => !queue.contains(s) && !l.contains(s) && !Taste.I.known(s.id) && (s.ms == 0 || s.ms < 900000)).take(12).toList();
        for (final (i, s) in more.indexed) {
          l.insert(min(2 + i * 3, l.length), s);
        }
      }
      if (mood != Mood.any) l.addAll((await _moodSongs()).where((s) => !queue.contains(s) && !l.contains(s) && !Taste.I.known(s.id)));
      if (mood == Mood.any && !queue.last.isLocal) await Feel.learn(queue.last);
      if (queue.isEmpty) return;
      final close = Vibe.now.order(Feel.near(queue.last, l, mood).take(40).toList());
      l
        ..clear()
        ..addAll(close.take(15)); // not too many: a skip changes what comes after them
      if (l.isEmpty || queue.isEmpty || queue.last.id != from) return;
      queue = [...queue, ...l];
      notifyListeners();
      await _do('add', {'songs': [for (final s in l) s.toPlayer()]});
    } catch (_) {
      _radioFor = ''; // asked again with the next song
    }
  }

  /// The mood of what comes next. any = the mood of the song that plays.
  Mood mood = Mood.any;
  int _moodTurn = 0;
  Future<List<Song>> _moodSongs() async {
    final n = now, lang = n == null ? '' : Feel.tongue(n);
    return MusicApi.shelf('${lang.isEmpty ? '' : '$lang '}${n != null && lang.isEmpty ? n.artist.split(RegExp(r', | & ')).first : ''} ${Feel.words[mood]}${_moodTurn++ % 2 == 1 ? ' ${2012 + _moodTurn % 14}' : ''}'.trim(), loved: false);
  }

  /// Another mood: what comes next is chosen again.
  Future<void> setMood(Mood m) async {
    if (Jam.I.on || now == null) return;
    mood = m;
    notifyListeners();
    final n = now!;
    try {
      final got = <Song>{...(await MusicApi.radio(n.isLocal ? (recent.where((s) => !s.isLocal).firstOrNull?.id ?? '') : n.id).catchError((_) => <Song>[])), if (m != Mood.any) ...await _moodSongs()};
      if (now != n || mood != m) return;
      final l = Feel.near(n, got.where((s) => s != n && !Taste.I.known(s.id) && (s.ms == 0 || s.ms < 900000)).toList(), m).take(40).toList();
      l.replaceRange(0, l.length, Vibe.now.order(l).take(25).toList());
      if (l.isEmpty) return;
      queue = [...queue.sublist(0, at + 1), ...l];
      _unshuffled = null;
      _radioFor = '';
      notifyListeners();
      await _tail();
    } catch (_) {
      say(tx('No internet. Try again.'));
    }
  }

  Future<void> toggle() async {
    if (now == null || _jam(playing ? 'pause' : 'play')) return;
    playing = !playing;
    if (!playing) _halt();
    notifyListeners();
    await _do(playing ? 'play' : 'pause');
  }

  Future<void> jump(int i) async {
    if (i < 0 || i >= queue.length || (Jam.I.on && i < Jam.I.queue.length && _jam('go', {'qid': Jam.I.queue[i]['qid']}))) return;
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
    if (_jam('seek', {'pos': ms})) return;
    await _seek(ms);
  }

  Future<void> _seek(int ms) async {
    _basePos = pos.value = ms;
    _since.reset();
    await _do('seek', {'ms': ms});
  }

  Future<void> add(Song s) async {
    if (queue.isEmpty || Jam.I.on) return play([s]);
    if (next.contains(s)) return;
    // right after this song and the ones added before
    queue.insert(at + 1, s);
    notifyListeners();
    await _do('add', {'songs': [s.toPlayer()], 'at': at + 1});
  }

  Future<void> remove(int i) async {
    if (i <= at || i >= queue.length) return;
    if (Jam.I.on) {
      if (i < Jam.I.queue.length) unawaited(Jam.I.act('remove', {'qid': Jam.I.queue[i]['qid']}).catchError((Object e) => say(Social.why(e))));
      return notifyListeners();
    }
    queue.removeAt(i);
    notifyListeners();
    await _do('remove', {'at': i});
  }

  Future<void> move(int from, int to) async {
    if (from <= at || to <= at || from >= queue.length || to >= queue.length || from == to || Jam.I.on) return;
    queue.insert(to, queue.removeAt(from));
    notifyListeners();
    await _tail();
  }

  Future<void> _tail() => _do('tail', {'songs': [for (final s in next) s.toPlayer()]});

  Future<void> setShuffle() async {
    if (Jam.I.on) return;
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
    if (Jam.I.on) return;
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
