import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_api.dart';
import 'bot_api.dart';
import 'chat_keep.dart';
import 'lang.dart';

/// The stickers of the linked number: favourites, own packs, and the ones that were sent or arrived last.
/// They stand on the phone, so the tray is there at once; the bot server's answer takes their place.
class Stickers extends ChangeNotifier {
  Stickers._();
  static final I = Stickers._();

  String _for = '';
  List<String>? _ids;
  List<Map> _packs = const [];
  List<String> _sent = const [];
  bool hasPacks = false; // the bot server knows packs
  String error = '';

  bool get ready => _ids != null;
  List<Map> get packs => _packs;
  List<String> get favourites => [for (final x in _ids ?? const <String>[]) if (x.startsWith('sv-')) x];
  static List<String> of(Map pack) => [for (final x in (pack['s'] as List?) ?? const []) '$x'];

  /// The sent ones first, then what arrived in the chats.
  List<String> get recent {
    final all = _ids ?? const <String>[], known = {...all, for (final p in _packs) ...of(p)};
    return <String>{..._sent.where(known.contains), ...all.where((x) => !x.startsWith('sv-'))}.toList();
  }

  void _take(List<String> ids, List<Map>? packs) {
    _ids = ids;
    hasPacks = packs != null;
    _packs = packs ?? const [];
    error = '';
    notifyListeners();
  }

  Future<void> load() async {
    final acc = AccountApi.I.email, number = BotApi.I.number;
    if (_for != number) {
      _for = number;
      _ids = null;
      _packs = const [];
      _sent = const [];
      error = '';
      try {
        final s = (await SharedPreferences.getInstance()).getStringList('stkSent $number');
        if (_for == number && s != null) _sent = s;
      } catch (_) {}
    }
    if (_ids == null) {
      final k = await PageKeep.get('stickers $number');
      if (k != null && _ids == null && _for == number) {
        BotApi.I.stickerSounds = {for (final x in (k['sounds'] as List?) ?? const []) '$x'};
        _take([for (final x in (k['ids'] as List?) ?? const []) '$x'], (k['packs'] as List?)?.map((e) => e as Map).toList());
      }
    }
    try {
      final l = await BotApi.I.myStickers();
      if (_for != number || BotApi.I.number != number) return;
      PageKeep.put('stickers $number', {'ids': l, 'sounds': [...BotApi.I.stickerSounds], if (BotApi.I.stickerPacks != null) 'packs': BotApi.I.stickerPacks}, acc: acc);
      _take(l, BotApi.I.stickerPacks);
    } catch (e) {
      if (_ids != null || _for != number) return;
      error = e is BotError ? e.message : tx('Could not load your stickers.');
      notifyListeners();
    }
  }

  /// [id] was sent: it is the first of the recent ones the next time the tray opens.
  void sent(String id) {
    if (_for != BotApi.I.number) return;
    _sent = <String>{id, ..._sent}.take(40).toList();
    SharedPreferences.getInstance().then((p) => p.setStringList('stkSent $_for', _sent)).catchError((_) => false);
  }
}
