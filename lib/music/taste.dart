import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'music.dart';
import 'music_api.dart';

/// One time a song was played.
class Play {
  final String id;
  final int at, ms; // when it began (minutes since 1970) and how long it was heard
  const Play(this.id, this.at, this.ms);
}

/// The sum of what was played in some time.
class Wrapped {
  final int minutes, plays, streak;
  final List<(Song, int)> songs;
  final List<(String, int)> artists;
  final List<int> hours; // 24, in minutes
  const Wrapped(this.minutes, this.plays, this.streak, this.songs, this.artists, this.hours);
}

/// What this phone knows about what is liked here. It stays on the phone: the mixes, Wrapped and the endless list are made from it.
class Taste {
  Taste._();
  static final Taste I = Taste._();
  SharedPreferences? _p;
  final List<Play> _plays = [];
  final Map<String, Song> _songs = {};

  void start(SharedPreferences p) {
    if (_p != null) return;
    _p = p;
    try {
      for (final m in jsonDecode(p.getString('musicSongs') ?? '[]') as List) {
        final s = Song.of(m as Map);
        _songs[s.id] = s;
      }
      for (final x in (p.getString('musicPlays') ?? '').split(';')) {
        final v = x.split(',');
        if (v.length == 3) _plays.add(Play(v[0], int.parse(v[1]), int.parse(v[2])));
      }
    } catch (_) {}
  }

  /// [ms] more of this song were heard. The same song going on is one line.
  void add(Song s, int ms, {bool fresh = false}) {
    if (ms <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    final last = _plays.isEmpty ? null : _plays.last;
    if (!fresh && last != null && last.id == s.id && now - last.at < 90) {
      _plays[_plays.length - 1] = Play(last.id, last.at, last.ms + ms);
    } else {
      _plays.add(Play(s.id, now, ms));
    }
    _songs[s.id] = s;
    if (_plays.length > 6000) {
      _plays.removeRange(0, 1000);
      final used = {for (final p in _plays) p.id};
      _songs.removeWhere((k, _) => !used.contains(k));
    }
  }

  void save() {
    _p?.setString('musicPlays', _plays.map((p) => '${p.id},${p.at},${p.ms}').join(';'));
    _p?.setString('musicSongs', jsonEncode([for (final s in _songs.values) s.toJson()]));
  }

  /// Heard lately: not chosen again by itself.
  bool known(String id, {int days = 14}) {
    final from = DateTime.now().millisecondsSinceEpoch ~/ 60000 - days * 1440;
    return _plays.any((p) => p.id == id && p.at > from) || Music.I.recent.any((s) => s.id == id);
  }

  Map<String, int> _count(int days) {
    final from = days <= 0 ? 0 : DateTime.now().millisecondsSinceEpoch ~/ 60000 - days * 1440, out = <String, int>{};
    for (final p in _plays) {
      if (p.at >= from && p.ms > 20000) out[p.id] = (out[p.id] ?? 0) + p.ms;
    }
    return out;
  }

  List<Song> most([int days = 0]) {
    final c = _count(days).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in c) if (_songs[e.key] case final Song s) s];
  }

  /// Liked or much played once, and not heard for three weeks.
  List<Song> forgotten() => {...Music.I.liked, ...most()}.where((s) => !known(s.id, days: 21) || !_plays.any((p) => p.id == s.id)).take(50).toList();

  Wrapped wrap(int days) {
    final from = days <= 0 ? 0 : DateTime.now().millisecondsSinceEpoch ~/ 60000 - days * 1440;
    final l = _plays.where((p) => p.at >= from).toList();
    final hours = List.filled(24, 0), by = <String, int>{}, artists = <String, int>{}, dates = <int>{};
    var ms = 0;
    for (final p in l) {
      ms += p.ms;
      by[p.id] = (by[p.id] ?? 0) + p.ms;
      final d = DateTime.fromMillisecondsSinceEpoch(p.at * 60000);
      hours[d.hour] += p.ms;
      final a = (_songs[p.id]?.artist ?? '').split(RegExp(r', | & ')).first;
      if (a.isNotEmpty) artists[a] = (artists[a] ?? 0) + p.ms;
    }
    for (final p in _plays) {
      final d = DateTime.fromMillisecondsSinceEpoch(p.at * 60000);
      dates.add(DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000);
    }
    final n = DateTime.now();
    var day = DateTime.utc(n.year, n.month, n.day).millisecondsSinceEpoch ~/ 86400000, streak = 0;
    if (!dates.contains(day)) day--; // today is not over yet
    while (dates.contains(day)) {
      streak++;
      day--;
    }
    int up(MapEntry<Object, int> a, MapEntry<Object, int> b) => b.value.compareTo(a.value);
    return Wrapped(ms ~/ 60000, l.where((p) => p.ms > 20000).length, streak, [for (final e in (by.entries.toList()..sort(up)).take(5)) if (_songs[e.key] case final Song s) (s, e.value ~/ 60000)],
        [for (final e in (artists.entries.toList()..sort(up)).take(5)) (e.key, e.value ~/ 60000)], [for (final h in hours) h ~/ 60000]);
  }
}

/// What was shown on an earlier day is not shown again for three weeks: every day looks new.
class Shown {
  Shown._();
  static final Shown I = Shown._();
  static const _days = 21;
  SharedPreferences? _p;
  final Map<String, int> _day = {};
  Timer? _later;

  /// Days since 1970, by the clock of the phone.
  static int today() {
    final d = DateTime.now();
    return DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
  }

  void start(SharedPreferences p) {
    if (_p != null) return;
    _p = p;
    final t = today();
    for (final x in (p.getString('musicShown') ?? '').split(';')) {
      final v = x.split(','), d = v.length == 2 ? int.tryParse(v[1]) ?? 0 : 0;
      if (d > t - _days && d <= t) _day[v[0]] = d;
    }
  }

  bool old(String id) => (_day[id] ?? 1 << 30) < today();

  /// Called when a card with this song is on the screen.
  void saw(Song s) {
    if (s.isLocal || _day.containsKey(s.id) && !old(s.id)) return;
    _day[s.id] = today();
    _later ??= Timer(const Duration(seconds: 5), () {
      _later = null;
      if (_day.length > 4000) {
        final l = _day.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
        for (final e in l.take(1000)) {
          _day.remove(e.key);
        }
      }
      _p?.setString('musicShown', _day.entries.map((e) => '${e.key},${e.value}').join(';'));
    });
  }

  @visibleForTesting
  void put(String id, int day) => _day[id] = day;
}

/// One row of songs that goes on for as long as somebody swipes. Never the same song in two rows, never one of an earlier day.
class Shelf extends ChangeNotifier {
  final String name, tongue;
  final List<String> words;
  final bool loved;
  Shelf(this.name, this.words, {this.loved = false, this.tongue = ''});
  static final _all = <String>{};
  static void fresh() => _all.clear();

  final List<Song> songs = [];
  final _seeds = <Song>[];
  final _r = Random();
  bool busy = false, dry = false;
  int _at = 0;

  Future<void> more([int want = 12]) async {
    if (busy || dry) return;
    busy = true;
    var got = 0;
    Object? err;
    try {
      for (var turn = 0; turn < 7 && got < want; turn++) {
        List<Song> l;
        try {
          if (_at < words.length) {
            // every day begins at another place of the list
            l = await MusicApi.shelf(words[(_at + Shown.today()) % words.length], loved: loved);
            _at++;
          } else {
            if (_seeds.isEmpty) break;
            l = await MusicApi.radio(_seeds.removeAt(_r.nextInt(_seeds.length)).id);
          }
        } catch (e) {
          err = e;
          break;
        }
        final fit = [
          for (final s in l)
            if (s.ms > 60000 && s.ms < 600000 && !Shown.I.old(s.id) && !Taste.I.known(s.id) && (tongue.isEmpty || Feel.tongue(s).isEmpty || Feel.tongue(s) == tongue) && _all.add(s.id)) s
        ];
        songs.addAll(fit);
        got += fit.length;
        _seeds.addAll(([...fit]..shuffle(_r)).take(4));
        if (fit.isNotEmpty) notifyListeners();
      }
      if (got == 0 && err == null && _at >= words.length) dry = true;
    } finally {
      busy = false;
      notifyListeners();
    }
    if (got == 0 && songs.isEmpty && err != null) throw err;
  }
}

/// A list that never ends: always songs that were not shown and not heard yet, close to what is liked here.
class Endless {
  final List<Song> songs = [];
  final _seen = <String>{};
  final _seeds = <Song>[];
  final _used = <String>{};
  final _r = Random();
  bool busy = false, bad = false;
  int _words = 0;
  static const _more = ['sinhala songs', 'aluth sindu', 'sinhala love songs', 'tamil songs', 'hindi love songs', 'english pop hits', 'sinhala old songs', 'sinhala rap', 'tamil melody', 'bollywood hits', 'sinhala nonstop hits', 'edm hits', 'baila songs', 'korean pop'];

  void not(Iterable<Song> l) => _seen.addAll(l.map((s) => s.id));

  Future<void> next([Iterable<Song> start = const []]) async {
    if (busy) return;
    busy = true;
    bad = false;
    try {
      if (_seeds.isEmpty) _seeds.addAll({...Music.I.liked.take(12), ...Taste.I.most(30).take(12), ...start}.where((s) => !s.isLocal).toList()..shuffle(_r));
      var added = 0;
      for (var turn = 0; turn < 6 && added < 12; turn++) {
        // a song nearby, and now and then something from another corner
        final free = _seeds.where((s) => !_used.contains(s.id)).toList();
        List<Song> l;
        if (free.isEmpty || turn % 3 == 2) {
          l = await MusicApi.shelf('${_more[_words++ % _more.length]}${_words > _more.length ? ' ${2010 + _r.nextInt(17)}' : ''}');
        } else {
          final s = free[_r.nextInt(min(6, free.length))];
          _used.add(s.id);
          l = await MusicApi.radio(s.id);
        }
        final fresh = l.where((s) => s.ms < 900000 && !Taste.I.known(s.id) && !Shown.I.old(s.id) && _seen.add(s.id)).toList();
        songs.addAll(fresh);
        added += fresh.length;
        if (fresh.isNotEmpty) _seeds.addAll((fresh..shuffle(_r)).take(3));
      }
      if (added == 0) bad = true;
    } catch (_) {
      bad = true;
    } finally {
      busy = false;
    }
  }
}

/// How a song feels, read from its name. YouTube Music's own neighbours of a song fit already; this puts the closest first.
enum Mood { any, love, sad, party, calm }

class Feel {
  static final _love = RegExp(r'ආදර|පෙම්|සෙනෙහ|ප්‍රේම|\bada?r(e|a|ey|aya|en)\b|aadar|\bpem\b|prem|senehas|\blove|romantic|\bkiss|kadhal|kaadhal|காதல்|\bpyaa?r|ishq|mohabbat|tera |tere ', caseSensitive: false);
  static final _sad = RegExp(r'දුක|හඬ|කඳුළ|තනි|විරහ|\bduka|dukin|kandul|\bhadanna|\bthani|wiraha|viraha|\bsad\b|broken|\bcry|tears|alone|lonely|\bmiss you|goodbye|breakup|heartbreak|bewafa|judaai|\bgham|sogam|channa mereya', caseSensitive: false);
  static final _party = RegExp(r'\bdj\b|remix|nonstop|non stop|baila|dance|party|club|\bedm\b|\bmix\b|mashup|kuththu|bhangra|rabana|papare|bass|hype|\brap\b', caseSensitive: false);
  static final _calm = RegExp(r'lo-?fi|slowed|reverb|acoustic|unplugged|piano|sleep|relax|calm|instrumental|chill|melody|cover', caseSensitive: false);

  static Mood of(Song s) {
    final t = '${s.title} ${s.album}';
    if (_party.hasMatch(t)) return Mood.party;
    if (_sad.hasMatch(t)) return Mood.sad;
    if (_love.hasMatch(t)) return Mood.love;
    if (_calm.hasMatch(t)) return Mood.calm;
    return _words[s.id] ?? Mood.any;
  }

  static final _words = <String, Mood>{};

  /// The name says nothing? Then the words of the song do.
  static Future<void> learn(Song s) async {
    if (of(s) != Mood.any || _words.containsKey(s.id)) return;
    try {
      final t = (await MusicApi.lyrics(s).timeout(const Duration(seconds: 6))).map((l) => l.text).join('\n');
      final love = _love.allMatches(t).length, sad = _sad.allMatches(t).length;
      _words[s.id] = sad >= 2 && sad >= love ? Mood.sad : love >= 2 ? Mood.love : Mood.any;
    } catch (_) {}
  }

  /// Letters say it for Sinhala, Tamil and Hindi; else '' (not known).
  static String tongue(Song s) {
    final t = '${s.title} ${s.artist}';
    if (RegExp(r'[\u0D80-\u0DFF]|sinhala', caseSensitive: false).hasMatch(t)) return 'sinhala';
    if (RegExp(r'[\u0B80-\u0BFF]|tamil', caseSensitive: false).hasMatch(t)) return 'tamil';
    if (RegExp(r'[\u0900-\u097F]|hindi|bollywood', caseSensitive: false).hasMatch(t)) return 'hindi';
    return '';
  }

  static const words = {Mood.love: 'love songs', Mood.sad: 'sad songs', Mood.party: 'party dance songs', Mood.calm: 'calm acoustic songs'};

  /// The closest ones first, the order of YouTube Music inside each group. A party song never follows a sad one.
  static List<Song> near(Song now, List<Song> l, [Mood want = Mood.any]) {
    final m = want == Mood.any ? of(now) : want, lang = tongue(now), by = now.artist.split(RegExp(r', | & ')).first;
    int far(Song s) {
      final x = of(s), t = tongue(s);
      var n = 0;
      if (m != Mood.any && x != Mood.any && x != m) n += (m == Mood.party) != (x == Mood.party) ? 6 : 2;
      if (m == Mood.any && x == Mood.party) n += 1;
      if (m != Mood.any && x == m) n -= 1;
      if (lang.isNotEmpty && t.isNotEmpty && t != lang) n += 3;
      if (by.isNotEmpty && s.artist.contains(by)) n -= 1;
      return n;
    }

    final k = {for (final (i, s) in l.indexed) s: (far(s), i)};
    final out = [...l]..sort((a, b) => k[a]!.$1 != k[b]!.$1 ? k[a]!.$1.compareTo(k[b]!.$1) : k[a]!.$2.compareTo(k[b]!.$2));
    final good = out.where((s) => k[s]!.$1 < 4).toList();
    return good.length >= 6 ? good : out;
  }
}
