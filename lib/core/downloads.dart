import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bot_api.dart';
import 'config.dart';

/// One saved video.
class DlItem {
  final String uri, title, mime, site;
  final int size, at;
  DlItem({required this.uri, required this.title, required this.mime, required this.site, required this.size, required this.at});
  Map<String, dynamic> toJson() => {'uri': uri, 'title': title, 'mime': mime, 'site': site, 'size': size, 'at': at};
  factory DlItem.fromJson(Map m) => DlItem(
        uri: m['uri'].toString(),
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

  /// Step 1: the server gets the video. Returns {id, title, thumb, duration, by, ext, size, mime}.
  Future<Map<String, dynamic>> prepare(String url) async {
    try {
      final info = await BotApi.I.dlInfo(url);
      return {...info, 'url': url, 'site': siteOf(url)};
    } on BotError catch (e) {
      throw DownloadError(e.message);
    } catch (_) {
      throw DownloadError('');
    }
  }

  /// Plays the prepared video (streams from the server) in a video player or the browser.
  Future<void> play(Map<String, dynamic> info) =>
      _ch.invokeMethod('play', {'uri': BotApi.I.dlFileUrl(info['id'].toString()), 'mime': (info['mime'] ?? 'video/mp4').toString()});

  /// Step 2: download the prepared video to the phone and save it to the gallery.
  Future<DlItem> save(Map<String, dynamic> info) async {
    if (busy) throw DownloadError('…');
    busy = true;
    progress = 0;
    notifyListeners();
    File? tmp;
    try {
      final id = info['id'].toString();
      final mime = (info['mime'] ?? 'video/mp4').toString();
      final ext = (info['ext'] ?? 'mp4').toString();
      final title = (info['title'] ?? 'video').toString();
      final total = ((info['size'] as num?) ?? 0).toInt();

      final dir = await getTempDir();
      tmp = File('$dir/dl-$id.$ext');
      final req = http.Request('GET', Uri.parse(BotApi.I.dlFileUrl(id)))..headers['x-app-key'] = Config.botAppKey;
      final res = await http.Client().send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode == 404) throw DownloadError('This download expired. Get the link again.');
      if (res.statusCode != 200) throw DownloadError('HTTP ${res.statusCode}');
      final sink = tmp.openWrite();
      var got = 0;
      await for (final c in res.stream) {
        sink.add(c);
        got += c.length;
        if (total > 0) {
          progress = got / total;
          notifyListeners();
        }
      }
      await sink.close();

      final safe = title.replaceAll(RegExp(r'[^\w\- ]+', unicode: true), '').trim();
      final name = '${safe.isEmpty ? 'video' : (safe.length > 50 ? safe.substring(0, 50) : safe)} ${DateTime.now().millisecondsSinceEpoch ~/ 1000}.$ext';
      final uri = await _ch.invokeMethod<String>('save', {'path': tmp.path, 'name': name, 'mime': mime}) ?? '';
      final item = DlItem(
          uri: uri, title: title, mime: mime, site: (info['site'] ?? '').toString(), size: got, at: DateTime.now().millisecondsSinceEpoch);
      items.insert(0, item);
      if (items.length > 300) items.removeRange(300, items.length);
      await _store();
      return item;
    } on PlatformException catch (e) {
      throw DownloadError(e.message == 'permission' ? 'Allow storage access, then tap Download again.' : (e.message ?? 'Could not save the video.'));
    } on DownloadError {
      rethrow;
    } catch (_) {
      throw DownloadError('');
    } finally {
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } catch (_) {}
      busy = false;
      progress = null;
      notifyListeners();
    }
  }

  static Future<String> getTempDir() async => (await const MethodChannel('ms/update').invokeMethod<String>('cacheDir')) ?? Directory.systemTemp.path;

  Future<bool> exists(DlItem i) async => (await _ch.invokeMethod<bool>('exists', {'uri': i.uri})) ?? false;
  Future<void> open(DlItem i) => _ch.invokeMethod('open', {'uri': i.uri, 'mime': i.mime});
  Future<void> share(DlItem i) => _ch.invokeMethod('share', {'uri': i.uri, 'mime': i.mime});
  Future<void> remove(DlItem i) async {
    items.remove(i);
    await _store();
    notifyListeners();
  }
}
