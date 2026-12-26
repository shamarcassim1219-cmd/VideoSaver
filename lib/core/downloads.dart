import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';

/// TikTok / Instagram / Facebook CDNs reject a bare hotlink (no Referer) with a 403 — this is why
/// a cover picture or a slideshow photo used to fail to download ("not found"/403) even though the
/// link itself was fine. Any direct fetch from one of their CDNs needs this.
Map<String, String> refererFor(String site) => switch (site) {
      'TikTok' => const {'Referer': 'https://www.tiktok.com/'},
      'Instagram' => const {'Referer': 'https://www.instagram.com/'},
      'Facebook' => const {'Referer': 'https://www.facebook.com/'},
      _ => const {},
    };

/// Downloads run on the VPS (the phone only collects the finished file), so the app need not stay open.
const bool kVpsOnlyDownloads = true;

/// One saved video.
class DlItem {
  final String uri, title, mime, site, src, thumb;
  final int size, at;
  DlItem({required this.uri, required this.title, required this.mime, required this.site, required this.size, required this.at, this.src = '', this.thumb = ''});
  Map<String, dynamic> toJson() => {'uri': uri, 'title': title, 'mime': mime, 'site': site, 'size': size, 'at': at, 'src': src, 'thumb': thumb};

  /// Cover pictures on TikTok / Instagram / Facebook CDNs reject a bare hotlink (no Referer) with a 403,
  /// which is why the saved thumbnail used to fail to load even though the URL itself was fine.
  Map<String, String> get thumbHeaders => refererFor(site);
  factory DlItem.fromJson(Map m) => DlItem(
        uri: m['uri'].toString(),
        src: (m['src'] ?? '').toString(),
        thumb: (m['thumb'] ?? '').toString(),
        title: (m['title'] ?? 'video').toString(),
        mime: (m['mime'] ?? 'video/mp4').toString(),
        site: (m['site'] ?? '').toString(),
        size: ((m['size'] as num?) ?? 0).toInt(),
        at: ((m['at'] as num?) ?? 0).toInt(),
      );
}

class DownloadError implements Exception {
  final String message;
  DownloadError(this.message);
  @override
  String toString() => message;
}

/// Video downloader: the bot server gets the video (yt-dlp), the app downloads it and saves it to the gallery.
class Downloads extends ChangeNotifier {
  Downloads._();
  static final I = Downloads._();
  static const _ch = MethodChannel('zane/media');

  final List<DlItem> items = [];
  bool busy = false;
  double? progress; // null = getting the video on the server, 0..1 = downloading
  late SharedPreferences _p;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    try {
      items
        ..clear()
        ..addAll(((jsonDecode(_p.getString('downloads') ?? '[]') as List).map((e) => DlItem.fromJson(e as Map))));
    } catch (_) {}
  }

  Future<void> _store() => _p.setString('downloads', jsonEncode(items.map((e) => e.toJson()).toList()));

  static String siteOf(String url) {
    final h = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (h.contains('tiktok')) return 'TikTok';
    if (h.contains('instagram')) return 'Instagram';
    if (h.contains('facebook') || h.contains('fb.')) return 'Facebook';
    return '';
  }

  // ---- auto-detect copied links (Settings) ----
  bool get clipAuto => _p.getBool('clipAuto') ?? true;
  Future<void> setClipAuto(bool v) async {
    await _p.setBool('clipAuto', v);
    notifyListeners();
  }

  /// A TikTok / Instagram / Facebook link on the clipboard that was not shown before, or null.
  Future<String?> newClipLink() async {
    if (!clipAuto) return null;
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    final url = RegExp(r'https?://\S+').firstMatch(t)?.group(0) ?? '';
    if (url.isEmpty || siteOf(url).isEmpty || url == _p.getString('lastClip')) return null;
    await _p.setString('lastClip', url);
    return url;
  }

  Future<void> markClipSeen(String url) => _p.setString('lastClip', url);

  /// Same link downloaded before (newest first), or null.
  DlItem? downloadedBefore(String url) {
    for (final i in items) {
      if (i.src.isNotEmpty && i.src == url) return i;
    }
    return null;
  }

  /// Step 1: title, cover, stats and qualities: {title, by, thumb, duration, views, likes, video: [...], audio: [...]}.
  Future<Map<String, dynamic>> meta(String url) async {
    try {
      final info = await BotApi.I.dlMeta(url);
      return {...info, 'url': url, 'site': siteOf(url)};
    } on BotError catch (e) {
      throw DownloadError(e.message);
    } catch (_) {
      throw DownloadError('');
    }
  }

  void _set(bool b, double? p) {
    busy = b;
    progress = p;
    notifyListeners();
  }

  // ---- a real Android notification for the download in progress, so it is visible even if the
  // person switches away from the app (the fields above only drive the in-app progress bar). ----
  Future<void> _notifyProgress(String title, double? pct) async {
    try { await _ch.invokeMethod('dlProgress', {'title': title, 'pct': pct == null ? -1 : (pct * 100).round()}); } catch (_) {}
  }

  Future<void> _notifyDone(String title, String text, String uri, String mime) async {
    try { await _ch.invokeMethod('dlDone', {'title': title, 'text': text, 'uri': uri, 'mime': mime}); } catch (_) {}
  }

  Future<void> _notifyFailed(String title, String text) async {
    try { await _ch.invokeMethod('dlFailed', {'title': title, 'text': text}); } catch (_) {}
  }

  /// Step 2: the server gets the chosen quality ([option] from meta video / audio), then it is saved to the phone.
  Future<DlItem> save(Map<String, dynamic> info, Map option) async {
    if (busy) throw DownloadError('…');
    final title = (info['title'] ?? 'video').toString();
    _set(true, null); // server is getting it
    _notifyProgress(title, null);
    File? tmp;
    http.Client? client;
    try {
      final url = info['url'].toString();
      // Phone-first: if the server says this quality is one plain file on the CDN, the phone downloads it itself
      // (its own data, nothing goes through the VPS). Any problem at all -> null -> the normal server path below.
      final direct = kVpsOnlyDownloads ? null : await _tryDirect(url, info, option, title);
      if (direct != null) {
        try {
          final item = await _keep(direct.$1, info, direct.$2, direct.$3, direct.$4);
          _notifyDone(item.title, 'Saved to Zanora', item.uri, item.mime);
          return item;
        } finally {
          try {
            if (await direct.$1.exists()) await direct.$1.delete();
          } catch (_) {}
        }
      }
      final r = await _runJob(info, option);
      final id = r['file'].toString();
      final mime = (r['mime'] ?? 'video/mp4').toString();
      final ext = (r['ext'] ?? 'mp4').toString();
      final total = ((r['size'] as num?) ?? 0).toInt();
      _set(true, 0);

      final dir = await getTempDir();
      tmp = File('$dir/dl-$id.$ext');
      final req = http.Request('GET', Uri.parse(BotApi.I.dlFileUrl(id)));
      client = http.Client();
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw DownloadError('HTTP ${res.statusCode}');
      final sink = tmp.openWrite();
      var got = 0;
      var lastPct = -1;
      // Without this, a stream that goes quiet mid-download (network stalls, doesn't drop) never
      // errors and never completes: busy stays true forever and no further download can start.
      // Timing out if 30s pass with no new chunk (not a single deadline for the whole file) lets a
      // slow-but-moving download keep going while still catching a truly stuck one.
      await for (final c in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(c);
        got += c.length;
        if (total > 0) {
          _set(true, got / total);
          final pct = (got / total * 100).round();
          if (pct != lastPct) {
            lastPct = pct;
            _notifyProgress(title, got / total);
          }
        }
      }
      await sink.close();
      final item = await _keep(tmp, info, mime, ext, got);
      await _forgetJob(r['id'].toString());
      _notifyDone(item.title, 'Saved to Zanora', item.uri, item.mime);
      return item;
    } on BotError catch (e) {
      _notifyFailed(title, e.message.isEmpty ? 'Could not download this.' : e.message);
      throw DownloadError(e.message);
    } on PlatformException catch (e) {
      final msg = e.message == 'permission' ? 'Allow storage access, then tap Download again.' : (e.message ?? 'Could not save it.');
      _notifyFailed(title, msg);
      throw DownloadError(msg);
    } on DownloadError catch (e) {
      _notifyFailed(title, e.message.isEmpty ? 'Could not save it.' : e.message);
      rethrow;
    } catch (_) {
      _notifyFailed(title, 'Could not save it.');
      throw DownloadError('');
    } finally {
      client?.close();
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } catch (_) {}
      _set(false, null);
    }
  }


  // ---------- VPS jobs: the server downloads, the phone only collects the finished file ----------
  Map<String, Map<String, dynamic>> _jobs() {
    try {
      final m = jsonDecode(_p.getString('dlJobs') ?? '{}') as Map;
      return m.map((k, v) => MapEntry(k.toString(), (v as Map).cast<String, dynamic>()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _rememberJob(String id, Map<String, dynamic> info) async {
    final m = _jobs();
    m[id] = {'title': info['title'], 'thumb': info['thumb'], 'url': info['url'], 'at': DateTime.now().millisecondsSinceEpoch};
    while (m.length > 20) {
      m.remove(m.keys.first);
    }
    await _p.setString('dlJobs', jsonEncode(m));
  }

  Future<void> _forgetJob(String id) async {
    final m = _jobs();
    if (m.remove(id) != null) await _p.setString('dlJobs', jsonEncode(m));
  }

  /// Starts the job on the VPS and waits for it while the app is open. Returns the finished job
  /// ({id, file, ext, mime, size, ...}). If the app is closed meanwhile, [resumeJobs] collects it later.
  Future<Map<String, dynamic>> _runJob(Map<String, dynamic> info, Map option) async {
    final start = await BotApi.I.dlJobStart(info['url'].toString(), format: option['id'].toString());
    final jobId = start['job'].toString();
    await _rememberJob(jobId, info);
    final t0 = DateTime.now();
    while (DateTime.now().difference(t0) < const Duration(minutes: 8)) {
      await Future.delayed(const Duration(seconds: 2));
      List<Map<String, dynamic>> list;
      try {
        list = await BotApi.I.dlJobStatus([jobId]);
      } on BotError catch (e) {
        if (e.code == 'net') continue; // brief network drop: keep waiting
        rethrow;
      }
      if (list.isEmpty) continue;
      final st = list.first;
      final state = st['state'].toString();
      if (state == 'done') return st;
      if (state == 'failed' || state == 'gone') {
        await _forgetJob(jobId);
        throw DownloadError("Couldn't download this video. It may be private or deleted.");
      }
    }
    throw DownloadError('The server is still working on it. It will be saved when you open Zanora again.');
  }

  bool _resuming = false;

  /// Collects downloads the VPS finished while the app was closed (called when the app opens / comes back).
  Future<void> resumeJobs() async {
    if (_resuming || busy) return;
    _resuming = true;
    try {
      final jobs = _jobs();
      if (jobs.isEmpty) return;
      final list = await BotApi.I.dlJobStatus(jobs.keys.toList());
      for (final st in list) {
        final jid = st['id'].toString();
        final info = jobs[jid];
        if (info == null) continue;
        final state = st['state'].toString();
        if (state == 'gone' || state == 'failed') {
          await _forgetJob(jid);
          continue;
        }
        if (state != 'done') continue;
        File? tmp;
        http.Client? client;
        busy = true;
        notifyListeners();
        try {
          final fid = st['file'].toString();
          final ext = (st['ext'] ?? 'mp4').toString();
          final mime = (st['mime'] ?? 'video/mp4').toString();
          final dir = await getTempDir();
          tmp = File('$dir/dl-$fid.$ext');
          client = http.Client();
          final res = await client.send(http.Request('GET', Uri.parse(BotApi.I.dlFileUrl(fid)))).timeout(const Duration(seconds: 30));
          if (res.statusCode != 200) {
            if (res.statusCode == 404) await _forgetJob(jid);
            continue;
          }
          final sink = tmp.openWrite();
          var got = 0;
          await for (final c in res.stream.timeout(const Duration(seconds: 30))) {
            sink.add(c);
            got += c.length;
          }
          await sink.close();
          final item = await _keep(tmp, info, mime, ext, got);
          await _forgetJob(jid);
          _notifyDone(item.title, 'Saved to Zanora', item.uri, item.mime);
        } catch (_) {
          // try again the next time the app opens
        } finally {
          client?.close();
          try {
            if (tmp != null && await tmp.exists()) await tmp.delete();
          } catch (_) {}
          busy = false;
          notifyListeners();
        }
      }
    } catch (_) {
    } finally {
      _resuming = false;
    }
  }

  /// Tries to download [option] straight from the CDN. Returns (file, mime, ext, bytes) or null when anything is off
  /// (feature switched off on the server, not a single file, blocked, wrong content type, network error, ...).
  /// The temp file is deleted here when it returns null; save() deletes it after saving otherwise.
  Future<(File, String, String, int)?> _tryDirect(String url, Map<String, dynamic> info, Map option, String title) async {
    if ((option['kind'] ?? '').toString() != 'video') return null;
    File? f;
    http.Client? c;
    try {
      final l = await BotApi.I.dlLink(url, option['id'].toString());
      if (l['ok'] != true) return null;
      final link = (l['url'] ?? '').toString();
      if (!link.startsWith('https://')) return null;
      final ext = (l['ext'] ?? 'mp4').toString();
      final mime = (l['mime'] ?? 'video/mp4').toString();
      final total = ((l['size'] as num?) ?? 0).toInt();
      _set(true, 0);
      f = File('${await getTempDir()}/dl-direct-${DateTime.now().millisecondsSinceEpoch}.$ext');
      c = http.Client();
      final req = http.Request('GET', Uri.parse(link))..headers.addAll(refererFor(siteOf(url)));
      final res = await c.send(req).timeout(const Duration(seconds: 30));
      final type = (res.headers['content-type'] ?? '').toLowerCase();
      if (res.statusCode != 200 || !(type.startsWith('video/') || type.startsWith('application/octet-stream') || type.startsWith('binary/'))) return null;
      final sink = f.openWrite();
      var got = 0;
      var lastPct = -1;
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) {
          _set(true, got / total);
          final pct = (got / total * 100).round();
          if (pct != lastPct) {
            lastPct = pct;
            _notifyProgress(title, got / total);
          }
        }
      }
      await sink.close();
      // an empty or tiny answer is an error page, not a video
      if (got < 10 * 1024) {
        await f.delete();
        return null;
      }
      return (f, mime, ext, got);
    } catch (_) {
      try {
        if (f != null && await f.exists()) await f.delete();
      } catch (_) {}
      return null;
    } finally {
      c?.close();
    }
  }

  /// Saves the video's cover picture.
  Future<DlItem> saveCover(Map<String, dynamic> info) async {
    if (busy) throw DownloadError('…');
    final thumb = (info['thumb'] ?? '').toString();
    if (thumb.isEmpty) throw DownloadError('');
    final title = (info['title'] ?? 'video').toString();
    _set(true, null);
    _notifyProgress(title, null);
    File? tmp;
    try {
      final res = await http.get(Uri.parse(thumb), headers: refererFor(siteOf((info['url'] ?? '').toString()))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw DownloadError('');
      final type = (res.headers['content-type'] ?? 'image/jpeg').split(';').first.trim();
      final (mime, ext) = switch (type) {
        'image/png' => ('image/png', 'png'),
        'image/webp' => ('image/webp', 'webp'),
        _ => ('image/jpeg', 'jpg'),
      };
      tmp = File('${await getTempDir()}/cover-${DateTime.now().millisecondsSinceEpoch}.$ext');
      await tmp.writeAsBytes(res.bodyBytes);
      final item = await _keep(tmp, info, mime, ext, res.bodyBytes.length, tag: ' cover', recordSrc: false);
      _notifyDone(item.title, 'Saved to Zanora', item.uri, item.mime);
      return item;
    } on PlatformException catch (e) {
      final msg = e.message == 'permission' ? 'Allow storage access, then try again.' : (e.message ?? 'Could not save it.');
      _notifyFailed(title, msg);
      throw DownloadError(msg);
    } on DownloadError catch (e) {
      _notifyFailed(title, e.message.isEmpty ? 'Could not save it.' : e.message);
      rethrow;
    } catch (_) {
      _notifyFailed(title, 'Could not save it.');
      throw DownloadError('');
    } finally {
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } catch (_) {}
      _set(false, null);
    }
  }

  /// [tag] (e.g. ' cover', ' photo 2') marks the file as something other than the main video:
  /// it is added to the file name and shown in parens in the title, and [recordSrc] is turned off
  /// for it so it is never treated as "downloaded before" the next time the same post link is opened.
  Future<DlItem> _keep(File f, Map<String, dynamic> info, String mime, String ext, int size, {String tag = '', bool recordSrc = true}) async {
    final title = (info['title'] ?? 'video').toString();
    // \w only matches ASCII letters/digits, so a Sinhala (or other non-Latin) title was stripped to
    // nothing and every download fell back to the generic "video" name. \p{L}/\p{M}/\p{N} (letters,
    // combining marks — needed for Sinhala vowel signs, and \p{N} digits) keep any script's title.
    final safe = title.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_\- ]+', unicode: true), '').trim();
    final base = safe.isEmpty ? 'video' : (safe.length > 50 ? safe.substring(0, 50) : safe);
    final name = '$base$tag ${DateTime.now().millisecondsSinceEpoch ~/ 1000}.$ext';
    final uri = await _ch.invokeMethod<String>('save', {'path': f.path, 'name': name, 'mime': mime}) ?? '';
    final item = DlItem(
        uri: uri,
        title: tag.isEmpty ? title : '$title (${tag.trim()})',
        mime: mime,
        // there is no 'site' field in the /api/dl/info response — work it out from the post's own
        // URL (same as the rest of the app does), so the Referer header above actually gets used.
        site: siteOf((info['url'] ?? '').toString()),
        size: size,
        at: DateTime.now().millisecondsSinceEpoch,
        // keep the cover picture so the downloads list can show a thumbnail
        thumb: (info['thumb'] ?? '').toString(),
        src: recordSrc ? (info['url'] ?? '').toString() : '');
    items.insert(0, item);
    if (items.length > 300) items.removeRange(300, items.length);
    await _store();
    return item;
  }

  /// Downloads one picture of a photo post (slideshow) and saves it to the gallery.
  Future<DlItem> _fetchAndKeepImage(Map<String, dynamic> info, String url, int index) async {
    final res = await http.get(Uri.parse(url), headers: refererFor(siteOf((info['url'] ?? '').toString()))).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw DownloadError('');
    final type = (res.headers['content-type'] ?? 'image/jpeg').split(';').first.trim();
    final (mime, ext) = switch (type) {
      'image/png' => ('image/png', 'png'),
      'image/webp' => ('image/webp', 'webp'),
      _ => ('image/jpeg', 'jpg'),
    };
    final tmp = File('${await getTempDir()}/photo-$index-${DateTime.now().millisecondsSinceEpoch}.$ext');
    try {
      await tmp.writeAsBytes(res.bodyBytes);
      return await _keep(tmp, info, mime, ext, res.bodyBytes.length, tag: ' photo $index', recordSrc: false);
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  /// Saves every picture of a photo post (TikTok slideshow / IG / FB photo), in order.
  /// Keeps going if one picture fails; throws only if none of them could be saved.
  Future<List<DlItem>> saveAllImages(Map<String, dynamic> info) async {
    if (busy) throw DownloadError('…');
    final urls = ((info['images'] as List?) ?? []).cast<String>();
    if (urls.isEmpty) throw DownloadError('');
    final title = (info['title'] ?? 'photos').toString();
    _set(true, 0);
    _notifyProgress(title, 0);
    final out = <DlItem>[];
    try {
      for (var n = 0; n < urls.length; n++) {
        try {
          out.add(await _fetchAndKeepImage(info, urls[n], n + 1));
        } on PlatformException catch (e) {
          final msg = e.message == 'permission' ? 'Allow storage access, then try again.' : (e.message ?? 'Could not save it.');
          _notifyFailed(title, msg);
          throw DownloadError(msg);
        } catch (_) {
          // keep going: one bad slide should not stop the rest of the set
        }
        _notifyProgress(title, (n + 1) / urls.length);
        if (n + 1 < urls.length) _set(true, (n + 1) / urls.length);
      }
      if (out.isEmpty) {
        _notifyFailed(title, 'Could not save any of the photos.');
        throw DownloadError('');
      }
      _notifyDone(title, 'Saved ${out.length} photo${out.length == 1 ? '' : 's'} to Zanora', out.last.uri, out.last.mime);
      return out;
    } finally {
      _set(false, null);
    }
  }

  static Future<String> getTempDir() async => (await const MethodChannel('ms/update').invokeMethod<String>('cacheDir')) ?? Directory.systemTemp.path;

  Future<bool> exists(DlItem i) async => (await _ch.invokeMethod<bool>('exists', {'uri': i.uri})) ?? false;

  /// A small picture out of the saved file itself: the addresses of the covers on TikTok and Instagram stop working after some days.
  final _pics = <String, Future<Uint8List?>>{};
  Future<Uint8List?> pic(DlItem i) => !i.mime.startsWith('video/') && !i.mime.startsWith('image/')
      ? Future.value()
      : _pics[i.uri] ??= _ch.invokeMethod<Uint8List>('thumb', {'uri': i.uri, 'mime': i.mime}).then<Uint8List?>((b) => b, onError: (_) => null);

  Future<void> open(DlItem i) => openFile(i.uri, i.mime);
  static Future<void> openFile(String uri, String mime) => _ch.invokeMethod('open', {'uri': uri, 'mime': mime});
  Future<void> share(DlItem i) => _ch.invokeMethod('share', {'uri': i.uri, 'mime': i.mime});
  Future<void> remove(DlItem i) async {
    items.remove(i);
    await _store();
    notifyListeners();
  }
}
