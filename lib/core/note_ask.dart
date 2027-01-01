import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/note_view.dart';
import 'bot_api.dart';
import 'lang.dart';
import 'app_update.dart';

/// The message that Shamar sends to everybody: over the whole page, once on each phone, the next time the app is open.
class NoteAsk {
  NoteAsk._();
  static const _key = 'noteSeen';
  static bool _busy = false;
  static DateTime _last = DateTime(2000);

  /// [tapped]: its notification was tapped, so it is shown even when it was seen. [fresh]: a new install, for which nothing old is new.
  static Future<void> check(BuildContext Function() ctx, bool Function() alive, {bool tapped = false, bool fresh = false}) async {
    if (_busy || !tapped && DateTime.now().difference(_last).inSeconds < 45) return;
    _busy = true;
    _last = DateTime.now();
    try {
      final d = ((await BotApi.I.note())['note'] as Map?)?.cast<String, dynamic>();
      if (d == null || '${d['id'] ?? ''}'.isEmpty || '${d['title'] ?? ''}'.isEmpty) return;
      final p = await SharedPreferences.getInstance();
      if (!tapped && p.getString(_key) == '${d['id']}') return;
      if (fresh && !tapped) {
        await p.setString(_key, '${d['id']}');
        return;
      }
      if (!alive()) return;
      var c = ctx();
      if (!c.mounted || !(ModalRoute.of(c)?.isCurrent ?? true)) return; // something else is open: the next look shows it
      ImageProvider? photo;
      final img = '${d['img'] ?? ''}';
      if (img.isNotEmpty) {
        photo = CachedNetworkImageProvider(BotApi.I.noteUrl(img), headers: BotApi.I.headers);
        // it opens with its photo, not before it; a slow net gets it a moment later
        await precacheImage(photo, c, onError: (_, __) {}).timeout(const Duration(seconds: 6), onTimeout: () {});
        if (!alive()) return;
        c = ctx();
        if (!c.mounted || !(ModalRoute.of(c)?.isCurrent ?? true)) return;
      }
      await p.setString(_key, '${d['id']}');
      if (!c.mounted) return;
      await show(c, d, photo);
    } catch (_) {
      // no net, or a server that does not have it yet
    } finally {
      _busy = false;
    }
  }

  static Future<void> show(BuildContext c, Map<String, dynamic> d, ImageProvider? photo) {
    final url = '${d['url'] ?? ''}', act = '${d['act'] ?? ''}', own = '${d['btn'] ?? ''}';
    final link = act == 'link' && url.startsWith('https://') || act == 'link' && url.startsWith('http://');
    return NoteView.show(
      c,
      (_) => NoteView(
        title: '${d['title']}',
        text: '${d['text'] ?? ''}',
        photo: photo,
        from: 'Zonara',
        button: own.isNotEmpty ? own : act == 'update' ? tx('Update') : link ? tx('Open') : tx('OK'),
        close: tx('Close'),
        onButton: act == 'update'
            ? () {
                if (c.mounted) appUpdater.check(c, force: true, tellIfNone: true);
              }
            : link
                ? () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).ignore()
                : null,
      ),
    );
  }
}
