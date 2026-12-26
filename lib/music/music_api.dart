import 'dart:convert';

import 'package:http/http.dart' as http;

/// One song as the lists give it.
class Song {
  final String id, title, artist, album, thumb;
  final int ms, plays;
  const Song({required this.id, required this.title, this.artist = '', this.album = '', this.thumb = '', this.ms = 0, this.plays = 0});

  /// A song that is on this phone, not from the internet.
  bool get isLocal => id.startsWith('L_');

  /// The cover about [px] wide. Song covers can be asked for in any size, video pictures only as they are.
  String cover(int px) {
    if (thumb.contains('googleusercontent.com')) return thumb.replaceFirst(RegExp(r'=w\d+-h\d+.*$'), '=w$px-h$px-l90-rj');
    if (thumb.contains('i.ytimg.com')) return 'https://i.ytimg.com/vi/$id/${px > 320 ? 'hq720' : 'mqdefault'}.jpg';
    return thumb;
  }

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'artist': artist, 'album': album, 'thumb': thumb, 'ms': ms};
  Map<String, Object?> toPlayer() => {...toJson(), 'art': cover(544)};
  factory Song.of(Map m) => Song(
        id: '${m['id'] ?? ''}',
        title: '${m['title'] ?? ''}',
        artist: '${m['artist'] ?? ''}',
        album: '${m['album'] ?? ''}',
        thumb: '${m['thumb'] ?? ''}',
        ms: (m['ms'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) => other is Song && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// An artist or a playlist in the search.
class MusicPage {
  final String id, title, sub, thumb;
  const MusicPage(this.id, this.title, this.sub, this.thumb);
}

enum Find { songs, artists, playlists }

/// The words of a song; [at] of a line is -1 when it has no time.
class LyricLine {
  final int at;
  final String text;
  const LyricLine(this.at, this.text);
}

/// Names, covers and lists come from YouTube Music, straight to the phone. The sound itself: MusicStreams.kt.
class MusicApi {
  MusicApi._();
  static const _base = 'https://music.youtube.com/youtubei/v1/';
  static const _filter = {
    Find.songs: 'EgWKAQIIAWoMEA4QChADEAQQCRAF',
    Find.artists: 'EgWKAQIgAWoMEA4QChADEAQQCRAF',
    Find.playlists: 'EgeKAQQoAEABagwQDhAKEAMQBBAJEAU=',
  };

  /// Is there a way to the internet now?
  static Future<bool> line() async {
    try {
      final r = await http.get(Uri.parse('https://music.youtube.com/generate_204')).timeout(const Duration(seconds: 5));
      return r.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  static Future<Map> _ask(String what, Map<String, Object?> body) async {
    final d = DateTime.now().toUtc().subtract(const Duration(days: 2));
    final v = '1.${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}.01.00';
    Future<http.Response> ask() => http
        .post(Uri.parse('$_base$what?prettyPrint=false'),
            headers: const {
              'content-type': 'application/json',
              'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0',
              'origin': 'https://music.youtube.com',
              'referer': 'https://music.youtube.com/',
            },
            body: jsonEncode({
              'context': {
                'client': {'clientName': 'WEB_REMIX', 'clientVersion': v, 'hl': 'en', 'gl': 'LK'}
              },
              ...body
            }))
        .timeout(const Duration(seconds: 20));
    http.Response r;
    try {
      r = await ask();
    } catch (_) {
      r = await ask(); // a VPN cuts a line now and then: once more
    }
    if (r.statusCode != 200) throw Exception('music ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map;
  }

  // ---- reading the answers: the wanted parts are looked for by name, so a changed wrapper around them does not matter
  static Iterable<Map> _all(Object? o, String key) sync* {
    if (o is Map) {
      for (final e in o.entries) {
        if (e.key == key && e.value is Map) yield e.value as Map;
        yield* _all(e.value, key);
      }
    } else if (o is List) {
      for (final x in o) {
        yield* _all(x, key);
      }
    }
  }

  static List<Map> _runs(Object? o) => ((o is Map ? o['runs'] : null) as List? ?? const []).whereType<Map>().toList();
  static String _text(Object? o) => _runs(o).map((r) => '${r['text'] ?? ''}').join();
  static String _pageOf(Map run) => '${((run['navigationEndpoint'] as Map?)?['browseEndpoint'] as Map?)?['browseId'] ?? ''}';

  static String _thumb(Object? o) {
    for (final t in _all(o, 'thumbnail')) {
      final l = t['thumbnails'];
      if (l is List && l.isNotEmpty) {
        final u = '${(l.last as Map)['url'] ?? ''}';
        return u.startsWith('//') ? 'https:$u' : u;
      }
    }
    return '';
  }

  static int lengthMs(String t) {
    if (!RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(t.trim())) return 0;
    return t.trim().split(':').fold<int>(0, (a, b) => a * 60 + int.parse(b)) * 1000;
  }

  static int _plays(String t) {
    final m = RegExp(r'([\d.]+)\s*([KMB]?)\s*(plays|views)').firstMatch(t);
    if (m == null) return 0;
    return ((double.tryParse(m[1]!) ?? 0) * switch (m[2]) { 'K' => 1e3, 'M' => 1e6, 'B' => 1e9, _ => 1 }).round();
  }

  static Song? _row(Map m) {
    final cols = [for (final c in (m['flexColumns'] as List? ?? const [])) ((c as Map)['musicResponsiveListItemFlexColumnRenderer'] as Map?)?['text']];
    if (cols.isEmpty) return null;
    final id = '${(m['playlistItemData'] as Map?)?['videoId'] ?? _all(cols.first, 'watchEndpoint').map((w) => w['videoId']).firstWhere((x) => x != null, orElse: () => '')}';
    if (!RegExp(r'^[\w-]{11}$').hasMatch(id)) return null;
    var artist = '', album = '', ms = 0, plays = 0;
    for (final c in cols.skip(1)) {
      final runs = _runs(c), whole = _text(c);
      plays = plays > 0 ? plays : _plays(whole);
      for (final r in runs) {
        final p = _pageOf(r), t = '${r['text'] ?? ''}';
        if (p.startsWith('UC')) {
          artist += '${artist.isEmpty ? '' : ', '}$t';
        } else if (p.startsWith('MPRE')) {
          album = t;
        } else if (ms == 0) {
          ms = lengthMs(t);
        }
      }
      if (artist.isEmpty && !whole.contains(RegExp(r'\d (plays|views)$'))) {
        artist = whole.split(' • ').firstWhere((x) => x != 'Song' && x != 'Video' && lengthMs(x) == 0, orElse: () => '');
      }
    }
    for (final f in (m['fixedColumns'] as List? ?? const [])) {
      if (ms == 0) ms = lengthMs(_text(((f as Map)['musicResponsiveListItemFixedColumnRenderer'] as Map?)?['text']));
    }
    return Song(id: id, title: _text(cols.first), artist: artist, album: album, thumb: _thumb(m['thumbnail']), ms: ms, plays: plays);
  }

  static List<Song> songsIn(Object? j) {
    final seen = <String>{};
    return [
      for (final m in _all(j, 'musicResponsiveListItemRenderer'))
        if (_row(m) case final Song s when s.title.isNotEmpty && seen.add(s.id)) s
    ];
  }

  static List<MusicPage> pagesIn(Object? j) => [
        for (final m in _all(j, 'musicResponsiveListItemRenderer'))
          if ('${((m['navigationEndpoint'] as Map?)?['browseEndpoint'] as Map?)?['browseId'] ?? ''}' case final id when id.isNotEmpty)
            MusicPage(
              id,
              _text(((m['flexColumns'] as List).first as Map)['musicResponsiveListItemFlexColumnRenderer']?['text']),
              (m['flexColumns'] as List).length < 2 ? '' : _text(((m['flexColumns'] as List)[1] as Map)['musicResponsiveListItemFlexColumnRenderer']?['text']).replaceFirst(RegExp(r'^(Artist|Playlist) • '), ''),
              _thumb(m['thumbnail']),
            )
      ];

  static Future<List<Song>> songs(String q) async => songsIn(await _ask('search', {'query': q, 'params': _filter[Find.songs]}));
  static Future<List<MusicPage>> pages(String q, Find f) async => pagesIn(await _ask('search', {'query': q, 'params': _filter[f]}));

  /// The songs of a playlist or an artist.
  static Future<List<Song>> open(String id) async => songsIn(await _ask('browse', {'browseId': id}));

  static Future<List<String>> suggest(String q) async {
    final j = await _ask('music/get_search_suggestions', {'input': q});
    return [for (final s in _all(j, 'searchSuggestionRenderer')) _text(s['suggestion'])].where((s) => s.isNotEmpty).take(8).toList();
  }

  /// Every playlist or album in an answer, with its picture.
  static List<MusicPage> cardsIn(Object? j) => [
        for (final m in _all(j, 'musicTwoRowItemRenderer'))
          if ('${((m['navigationEndpoint'] as Map?)?['browseEndpoint'] as Map?)?['browseId'] ?? ''}' case final id when id.startsWith('VL') || id.startsWith('MPRE'))
            MusicPage(id, _text(m['title']), _text(m['subtitle']), _thumb(m['thumbnailRenderer']))
      ];
  static Future<List<MusicPage>> newAlbums() async => cardsIn(await _ask('browse', {'browseId': 'FEmusic_new_releases'}));

  /// A playlist somebody shared: YouTube, YouTube Music or Spotify. The name, and the songs (of Spotify only their names: they
  /// are looked for one by one).
  static Future<(String, List<Song>, bool)> shared(String link) async {
    final u = Uri.tryParse(RegExp(r'https?://\S+').firstMatch(link)?.group(0) ?? link.trim());
    if (u == null || u.host.isEmpty) throw const FormatException('link');
    if (RegExp(r'(^|\.)(youtube\.com|youtu\.be)$').hasMatch(u.host)) {
      final l = u.queryParameters['list'] ?? '';
      if (!RegExp(r'^[\w-]{10,60}$').hasMatch(l)) throw const FormatException('link');
      final j = await _ask('browse', {'browseId': l.startsWith('VL') ? l : 'VL$l'});
      final h = [..._all(j, 'musicResponsiveHeaderRenderer'), ..._all(j, 'musicDetailHeaderRenderer')];
      return (h.isEmpty ? 'YouTube Music' : _text(h.first['title']), songsIn(j), true);
    }
    final m = RegExp(r'/(?:playlist|album)/([A-Za-z0-9]{16,30})').firstMatch(u.path);
    if (u.host != 'open.spotify.com' || m == null) throw const FormatException('link');
    final r = await http.get(Uri.https('open.spotify.com', '/embed/${u.path.contains('/album/') ? 'album' : 'playlist'}/${m[1]}')).timeout(const Duration(seconds: 15));
    final data = RegExp(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', dotAll: true).firstMatch(utf8.decode(r.bodyBytes))?.group(1);
    if (r.statusCode != 200 || data == null) throw Exception('spotify ${r.statusCode}');
    Map? find(Object? o) {
      if (o is Map) {
        if (o['trackList'] is List) return o;
        for (final v in o.values) {
          if (find(v) case final Map x) return x;
        }
      } else if (o is List) {
        for (final v in o) {
          if (find(v) case final Map x) return x;
        }
      }
      return null;
    }

    final e = find(jsonDecode(data));
    if (e == null) throw Exception('spotify empty');
    return (
      '${e['name'] ?? e['title'] ?? 'Spotify'}',
      [for (final t in (e['trackList'] as List).whereType<Map>()) Song(id: '', title: '${t['title'] ?? ''}', artist: '${t['subtitle'] ?? ''}'.replaceAll('\u00a0', ' '), ms: (t['duration'] as num?)?.toInt() ?? 0)],
      false
    );
  }

  /// The same song on YouTube Music: the name fits and it is about as long.
  static Future<Song?> match(Song s) async {
    final l = await songs('${s.title} ${s.artist.split(',').first}');
    String flat(String x) => x.toLowerCase().replaceAll(RegExp(r'[\(\[].*?[\)\]]|[^\p{L}\p{N}]+', unicode: true), '');
    final want = flat(s.title);
    for (final x in l.where((x) => x.id != s.id).take(6)) {
      final t = flat(x.title);
      if ((t.contains(want) || want.contains(t)) && (s.ms == 0 || x.ms == 0 || (x.ms - s.ms).abs() < 9000)) return x;
    }
    return null;
  }

  /// Songs that go well after [id] (the radio of YouTube Music): this is what plays next.
  static Future<List<Song>> radio(String id) async {
    final j = await _ask('next', {'videoId': id, 'playlistId': 'RDAMVM$id', 'isAudioOnly': true});
    final seen = {id};
    final out = <Song>[];
    for (final m in _all(j, 'playlistPanelVideoRenderer')) {
      final v = '${m['videoId'] ?? ''}';
      if (v.length != 11 || !seen.add(v)) continue;
      final by = _runs(m['longBylineText']);
      final names = [for (final r in by) if (_pageOf(r).startsWith('UC')) '${r['text']}'];
      out.add(Song(
        id: v,
        title: _text(m['title']),
        artist: names.isEmpty ? _text(m['longBylineText']).split(' • ').first : names.join(', '),
        album: by.where((r) => _pageOf(r).startsWith('MPRE')).map((r) => '${r['text']}').firstOrNull ?? '',
        thumb: _thumb({'thumbnail': m['thumbnail']}),
        ms: lengthMs(_text(m['lengthText'])),
      ));
    }
    return out;
  }

  /// A row of the first page, without the long mixes. [loved]: the ones people play most come first. Not for Sinhala: there the
  /// far bigger Indian songs among the answers would push the Sinhala ones away.
  static Future<List<Song>> shelf(String q, {bool loved = true}) async {
    final l = (await songs(q)).where((s) => s.ms > 90000 && s.ms < 480000).toList();
    if (loved) l.sort((a, b) => b.plays.compareTo(a.plays));
    return l;
  }

  // ---- lyrics (lrclib.net)
  static String _plain(String t) => t.replaceAll(RegExp(r'\s*[\(\[][^)\]]*(feat|ft\.|official|video|audio|lyric|remaster|version)[^)\]]*[\)\]]', caseSensitive: false), '').trim();

  static Future<List<LyricLine>> lyrics(Song s) async {
    final r = await http.get(Uri.https('lrclib.net', '/api/search', {'track_name': _plain(s.title), 'artist_name': s.artist.split(RegExp(r', | & ')).first}),
        headers: const {'user-agent': 'Zanebot (https://zanebot.online)'}).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('lyrics ${r.statusCode}');
    final l = (jsonDecode(utf8.decode(r.bodyBytes)) as List).whereType<Map>().toList();
    int off(Map m) => ((((m['duration'] as num?) ?? 0) * 1000) - s.ms).abs().round();
    // the same song, not another recording of it: about the same length. The timed ones first.
    final near = l.where((m) => s.ms == 0 || off(m) < 6000).toList()..sort((a, b) => off(a).compareTo(off(b)));
    for (final m in near) {
      final t = parse('${m['syncedLyrics'] ?? ''}');
      if (t.length > 2) return t;
    }
    for (final m in near) {
      final t = '${m['plainLyrics'] ?? ''}'.trim();
      if (t.isNotEmpty) return [for (final x in t.split('\n')) LyricLine(-1, x.trim())];
    }
    return const [];
  }

  static List<LyricLine> parse(String lrc) {
    final out = <LyricLine>[];
    for (final line in lrc.split('\n')) {
      final tags = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]').allMatches(line).toList();
      if (tags.isEmpty) continue;
      final text = line.substring(tags.last.end).trim();
      for (final t in tags) {
        final f = t[3] ?? '0';
        out.add(LyricLine(int.parse(t[1]!) * 60000 + int.parse(t[2]!) * 1000 + int.parse(f.padRight(3, '0')), text));
      }
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }
}
