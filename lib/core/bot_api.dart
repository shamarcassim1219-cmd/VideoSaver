import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'chat_keep.dart';
import 'config.dart';
import 'ios_gate.dart';
import 'native.dart';
import 'session.dart';
import 'lang.dart';

class BotError implements Exception {
  final String code;
  final String message;
  final Map<String, dynamic> data;
  BotError(this.code, this.message, [this.data = const {}]);
  @override
  String toString() => message;
}

/// The bot server: linking the WhatsApp bot, its plan, payments and in-app support.
class BotApi {
  BotApi._();
  static final BotApi I = BotApi._();

  late SharedPreferences _p;
  String _device = '';
  String _sig = '';
  String _integrity = '';

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    _device = await Native.deviceId();
    _sig = await Native.sigHash();
    // best-effort tamper signals (root/Frida/debugger); sent as a header, never used to gate anything in-app
    try { _integrity = await Native.integrityFlags(); } catch (_) {}
    // older builds saved numbers like 0712345678: keep them with the country code
    for (final k in ['botNumber', 'botPendingNumber']) {
      final v = _p.getString(k) ?? '';
      if (v.isNotEmpty && fixNumber(v) != v) await _p.setString(k, fixNumber(v));
    }
    await _backToOne();
  }

  String get device => _device;
  String get number => _p.getString('botNumber') ?? '';
  String get token => _p.getString('botToken') ?? '';
  bool get linked => number.isNotEmpty && token.isNotEmpty;

  /// The number the user typed while not linked yet (used to pay before linking).
  String get pendingNumber => _p.getString('botPendingNumber') ?? '';
  Future<void> setPendingNumber(String n) => _p.setString('botPendingNumber', n);

  Future<void> saveLogin(String n, String t) async {
    final l = waList;
    await _p.setString('botNumber', n);
    await _p.setString('botToken', t);
    final i = l.indexWhere((a) => a.id == n);
    i < 0 ? l.add(Acc(n, t)) : l[i] = Acc(n, t);
    await _keepWa(l);
  }

  // ---- several accounts on one phone ----
  /// The app was closed while no account was on the screen: the first one comes back.
  Future<void> _backToOne() async {
    if (!linked && waList.isNotEmpty) await switchWa(waList.first.id);
    if (tguToken.isEmpty && tgList.isNotEmpty) await switchTg(tgList.first.token);
  }

  /// The WhatsApp numbers of this phone, in the order they were added. The one on the screen is among them.
  List<Acc> get waList {
    final l = [
      for (final s in _p.getStringList('waAccounts') ?? const <String>[])
        if (s.split('|').length == 2) Acc(s.split('|')[0], s.split('|')[1])
    ];
    if (linked && !l.any((a) => a.id == number)) l.add(Acc(number, token));
    return l;
  }

  Future<void> _keepWa(List<Acc> l) => _p.setStringList('waAccounts', [for (final a in l) '${a.id}|${a.token}']);

  Future<void> switchWa(String n) async {
    final l = waList, i = l.indexWhere((a) => a.id == n);
    if (i < 0 || n == number) return;
    await _keepWa(l);
    await _p.setString('botNumber', l[i].id);
    await _p.setString('botToken', l[i].token);
    await _p.remove('botPendingNumber');
    Accounts.switched.value++;
  }

  /// No number on the screen, so the next one can be linked. The others stay.
  Future<void> newWa() async {
    final l = waList;
    if (l.length >= Accounts.max) return;
    await _keepWa(l);
    await _p.remove('botNumber');
    await _p.remove('botToken');
    await _p.remove('botPendingNumber');
    Accounts.switched.value++;
  }

  /// The Telegram accounts of this phone.
  List<Acc> get tgList => [
        for (final s in _p.getStringList('tgAccounts') ?? const <String>[])
          if (s.contains('|')) Acc(s.substring(0, s.indexOf('|')).split('.').first, s.substring(0, s.indexOf('|')), s.substring(s.indexOf('|') + 1))
      ];
  Future<void> _keepTgList(List<Acc> l) => _p.setStringList('tgAccounts', [for (final a in l) '${a.token}|${a.name}']);

  /// The Telegram login on the screen is complete: it goes into the list.
  Future<void> keepTgu([String name = '']) async {
    if (tguToken.isEmpty) return;
    final l = tgList, i = l.indexWhere((a) => a.token == tguToken);
    if (i < 0) {
      l.add(Acc(tguToken.split('.').first, tguToken, name));
    } else if (name.isNotEmpty) {
      l[i] = Acc(l[i].id, l[i].token, name);
    }
    await _keepTgList(l);
  }

  Future<void> switchTg(String t) async {
    if (t == tguToken) return;
    await _p.setString('tguToken', t);
    Accounts.switched.value++;
  }

  Future<void> newTg() async {
    if (tgList.length >= Accounts.max) return;
    await _p.remove('tguToken');
    Accounts.switched.value++;
  }

  /// Unread messages of an account that is not on the screen.
  Future<int> unreadOf(String app, Acc a) async {
    try {
      final r = app == 'wa'
          ? await http.get(Uri.parse('${Config.botServer}/api/chats').replace(queryParameters: {'device': _device, 'locked': '0', 'archived': '0'}), headers: {..._headers, 'x-number': a.id, 'x-token': a.token}).timeout(const Duration(seconds: 15))
          : await http.post(Uri.parse('${Config.botServer}/api/tgu/chats').replace(queryParameters: {'device': _device}), headers: {..._headers, 'x-tgu': a.token}, body: jsonEncode({'device': _device, 'did': _device, 'limit': 40})).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) return 0;
      final l = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['chats'] as List? ?? const [];
      return l.fold<int>(0, (s, m) => s + (((m as Map)['unread'] as num?) ?? 0).toInt());
    } catch (_) {
      return 0;
    }
  }

  /// The headers that show the photo of [a]'s own WhatsApp.
  Map<String, String> headersOf(Acc a) => {..._headers, 'x-number': a.id, 'x-token': a.token};

  /// The notification wishes of this phone, for one of its numbers.
  Future<Map<String, dynamic>> pushPhoneFor(Acc a, Map<String, dynamic> want) => _call('/api/push/phone', body: {'number': a.id, 'token': a.token, ...want});

  Future<void> clearLogin() async {
    final rest = [for (final a in waList) if (a.id != number) a];
    await _keepWa(rest);
    await _p.remove('botNumber');
    await _p.remove('botToken');
    // Pro belongs to the account: unlinking a number does not take it away
    await _p.remove('proBadgeBroken');
  }

  /// The server keeps plan, wallet and number with the account. An older server does not: then a bot has to be unlinked before log out.
  bool get planByAccount => _p.getBool('planByAccount') ?? false;

  /// After log out: this phone keeps nothing of the account (its Pro, its number, its Telegram bot).
  Future<void> forgetAccount() async {
    await ChatKeep.drop();
    await clearLogin();
    await clearTg();
    await clearTgu();
    await _p.remove('waAccounts');
    await _p.remove('tgAccounts');
    for (final k in ['botProCached', 'botFeats', 'planUntil', 'planType', 'botPendingNumber']) {
      await _p.remove(k);
    }
    plan_.value++;
  }

  /// Last Pro answer of the server for the account this phone is logged in with.
  bool get proCached => _p.getBool('botProCached') ?? false;
  Future<void> setProCached(bool v) => _p.setBool('botProCached', v);
  /// Asks the server for the account's plan (works with no number linked) and keeps the answer. The number and the Telegram
  /// bot of the account link by themselves on a phone that has none.
  Future<void> refreshDevicePro() async {
    try {
      final mail = _p.getString('accountEmail') ?? '';
      final r = await _call('/api/device/plan', body: {'lang': Lang.I.code, if (tguToken.isEmpty && tgList.isEmpty) 'tgu': 1});
      if ((_p.getString('accountEmail') ?? '') != mail) return; // logged out meanwhile
      await _p.setBool('planByAccount', r['account'] == true);
      final bots = r['bots'];
      if (bots is Map) {
        final wa = bots['wa'], tg = bots['tg'];
        if (wa is Map && !linked && waList.isEmpty) await saveLogin(wa['number'].toString(), wa['token'].toString());
        if ((bots['tgu'] ?? '').toString().isNotEmpty && tguToken.isEmpty && tgList.isEmpty) await saveTgu(bots['tgu'].toString());
        if (tg is Map && !tgLinked) await saveTg(tg['id'].toString(), tg['token'].toString());
      }
      if (r['pro'] is bool) await setProCached(r['pro'] as bool);
      if (r['feats'] is List) await setFeats(r['feats'] as List);
      await _p.setStringList('botPacks', r['packages'] is Map ? [for (final k in (r['packages'] as Map).keys) '$k'] : const []);
      // when it ends, in this phone's own time (its clock may be wrong): Settings counts down to it
      final plan = r['plan'], packs = r['packages'];
      if (plan is Map) {
        final now = (plan['now'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
        var until = (plan['until'] as num?)?.toInt() ?? 0;
        if (packs is Map && r['pro'] != true) {
          for (final u in packs.values) {
            if (u is num && u > until) until = u.toInt();
          }
        }
        await _p.setInt('planUntil', until <= 0 ? 0 : DateTime.now().millisecondsSinceEpoch + until - now);
        await _p.setString('planType', (plan['type'] ?? '').toString());
      }
      plan_.value++;
    } catch (_) {}
  }

  /// Goes up each time the server told the plan of this phone.
  final ValueNotifier<int> plan_ = ValueNotifier(0);
  /// 'paid', 'trial', 'expired', 'new' or 'free' (the plan of the account).
  String get planType => _p.getString('planType') ?? '';
  DateTime? get planUntil {
    final t = _p.getInt('planUntil') ?? 0;
    return t > 0 ? DateTime.fromMillisecondsSinceEpoch(t) : null;
  }

  /// The December offer opens by itself one time on a phone. After "Not now" it waits in Settings.
  bool get giftAsked => _p.getBool('giftAsked') ?? false;
  Future<void> setGiftAsked() => _p.setBool('giftAsked', true);

  /// The parts this phone has from packages ('wa', 'tg' and WhatsApp tool keys). Pro opens everything.
  /// The parts that were really bought (feats also has what is open for everybody).
  List<String> get packs => _p.getStringList('botPacks') ?? const [];
  List<String> get feats => _p.getStringList('botFeats') ?? const [];
  Future<void> setFeats(List f) => _p.setStringList('botFeats', f.map((e) => e.toString()).toList());
  /// Is this part open on this phone? The server checks it again on every request.
  bool canUse(String key) => proCached || feats.contains(key);

  // ---- the present of a new phone: one random promo code ----
  /// {present: bool, promo: {code, percent, until, pending} | null}
  Future<Map<String, dynamic>> promoStatus() => _call('/api/promo/status');
  Future<Map<String, dynamic>> promoClaim() => _call('/api/promo/claim', body: const {});
  /// A code of the Local Team, typed by a new account: {code, percent, until}
  Future<Map<String, dynamic>> promoCode(String code) => _call('/api/promo/code', body: {'code': code});
  Future<void> promoSkip() async {
    try {
      await _call('/api/promo/skip', body: const {});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> promoOffer(String code) => _call('/api/promo/offer', body: {'code': code});
  Future<Map<String, dynamic>> promoCheck(String code) => _call('/api/promo/check', body: {'code': code});

  /// Headers for loading the bot's pictures (Image.network).
  Map<String, String> get headers => _headers;
  String mediaUrl(String id) => '${Config.botServer}/api/media?id=${Uri.encodeQueryComponent(id)}&device=${Uri.encodeQueryComponent(_device)}';
  /// A sound-effect file of the server's library (plays with [headers]).
  String sfxUrl(String id) => '${Config.botServer}/api/soundsticker/sfxfile?id=${Uri.encodeQueryComponent(id)}&device=${Uri.encodeQueryComponent(_device)}';
  /// Profile photo of a chat/contact (WhatsApp Web style). Loads with [headers].
  /// [ver] is the photo's version: a changed photo has another address, so an old copy is never shown for it.
  String photoUrl(String jid, [String? ver]) =>
      '${Config.botServer}/api/profile/photo?jid=${Uri.encodeQueryComponent(jid)}&device=${Uri.encodeQueryComponent(_device)}${ver == null || ver.isEmpty ? '' : '&v=$ver'}';
  /// The photo versions of these contacts: {v: {jid: version, '' = no photo, null = not known yet}, wait}.
  /// [open]: this contact is on the screen now, so WhatsApp is asked right away.
  Future<Map<String, dynamic>> photoVersions(List<String> jids, {bool open = false}) => api('/api/photos', body: {'jids': jids, if (open) 'open': true});
  Future<Map<String, dynamic>> profile(String jid) => api('/api/profile', query: {'jid': jid});
  /// Which notifications this phone wants, {on: false} = none. Answer: {key}.
  Future<Map<String, dynamic>> pushPhone(Map<String, dynamic> want) => api('/api/push/phone', body: want);
  /// hours: 0 = not muted any more, -1 = always.
  Future<void> muteChat(String jid, int hours) => api('/api/chat/mute', body: {'jid': jid, 'hours': hours});
  /// Online for others while a chat is open here; null = only ask.
  Future<bool> chatOnline([bool? show]) async => (await api('/api/chat/seen', body: {'show': show ?? '?'}))['show'] == true;
  /// Be online while a chat is open (for someone who had switched tracking off).
  Future<void> allowChatOnline(String jid) => api('/api/chat/seen', body: {'jid': jid, 'on': true});
  /// Online / typing / last seen of one contact: {presence, lastSeen, tracking, connected}.
  Future<Map<String, dynamic>> chatSeen(String jid) => api('/api/chat/seen', query: {'jid': jid});
  /// Shows the other side that I am typing / recording ('composing', 'recording', 'paused').
  Future<void> chatTyping(String jid, String kind) => api('/api/chat/seen', body: {'jid': jid, 'typing': kind});
  Future<void> setBlock(String jid, bool block) => api('/api/blocked', body: {if (block) 'block': jid else 'unblock': jid});
  // ---- last seen (contact online / offline history) ----
  /// {connected, trackOnline, onlineCount, watchingCount, contacts: [{jid, name, state, lastState, lastEventAt, onlineAt, offlineAt, alert, watching, events}]}
  Future<Map<String, dynamic>> presence() => api('/api/presence');
  /// Ask WhatsApp to send this contact's online / offline updates.
  Future<Map<String, dynamic>> presenceWatch(String jid) => api('/api/presence', body: {'jid': jid});
  /// Track online / offline on or off (the bot stays "available" while this is on).
  Future<Map<String, dynamic>> presenceTrack(bool on) => api('/api/presence/mode', body: {'online': on});
  // ---- Number checker ----
  /// Facts about a number: {valid, e164, country, line, carrier, foreign, whatsapp, scam:{reports,lastReason}, risk:{level,reasons}}.
  Future<Map<String, dynamic>> numInfo(String number) => api('/api/numinfo', body: {'number': number});
  /// Chat to video: the pictures (PNG, base64) and the steps [[picture, ms, sound]]; returns the MP4.
  Future<Uint8List> chatVideo(List<String> frames, List<List<int>> steps, {bool sound = true}) async =>
      base64Decode((await api('/api/chatvideo', body: {'frames': frames, 'steps': steps, 'sound': sound}))['video'].toString());
  /// Flag a number as a scam (one report per phone). Returns the new report count.
  Future<Map<String, dynamic>> reportScamNumber(String number, String reason) =>
      api('/api/numinfo/report', body: {'number': number, 'reason': reason});
  /// Notify me when this contact comes online.
  Future<Map<String, dynamic>> presenceAlert(String jid, bool on) =>
      api('/api/presence/mode', body: on ? {'alertAdd': jid} : {'alertRemove': jid});
  /// Is the app stopped in Shamar right now? Asked where it cannot be faked: the server that does the work.
  Future<bool> stopped() async {
    try {
      await _call('/api/platforms').timeout(const Duration(seconds: 7));
    } on BotError catch (e) {
      return e.code == 'paused';
    } catch (_) {}
    return false;
  }

  // ---- the Bots tab boxes: on / off and logos, set by the admin ----
  static Map<String, dynamic> platformCache = const {};
  Future<Map<String, dynamic>> platforms() async =>
      platformCache = ((await _call('/api/platforms'))['platforms'] as Map).cast<String, dynamic>();
  /// Game Mode: which tool is free, Pro or off.
  Future<Map<String, dynamic>> game() => _call('/api/game');
  // ---- the Contact page: links set by the admin ----
  static List<Map<String, dynamic>> linkCache = const [];
  Future<List<Map<String, dynamic>>> links() async =>
      linkCache = [for (final l in ((await _call('/api/links'))['links'] as List?) ?? const []) (l as Map).cast<String, dynamic>()];
  /// Settings > How to use: videos from Shamar, with title, text and thumbnail.
  Future<List<Map<String, dynamic>>> howTo() async => [for (final v in ((await _call('/api/howto'))['videos'] as List?) ?? const []) (v as Map).cast<String, dynamic>()];
  /// The pairing code stops working, so another number can be typed. The server refuses when the number is linked already.
  Future<void> cancelPair() => api('/api/pair/cancel', body: const {});
  String platformLogoUrl(String key, num v) => '${Config.botServer}/api/platforms/logo?k=$key&v=$v';
  /// Any bot route (tools pages).
  Future<Map<String, dynamic>> api(String path, {Map<String, dynamic>? body, Map<String, String> query = const {}}) =>
      _call(path, body: body == null ? null : {'number': number, 'token': token, ...body}, query: query);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (number.isNotEmpty) 'x-number': number,
        if (token.isNotEmpty) 'x-token': token,
        if (tguToken.isNotEmpty) 'x-tgu': tguToken,
        // Pro can also come from the account: the server checks it itself
        if ((_p.getString('accountToken') ?? '').isNotEmpty) 'x-account-token': _p.getString('accountToken')!,
        // Client-reported SHA-256 certificate fingerprint. The production server requires an
        // approved value; this is a compatibility gate, not cryptographic attestation.
        if (_sig.isNotEmpty) 'x-sig': _sig,
        ...IosGate.headers,
        // Best-effort root/Frida/debugger signals, for the server to log/flag - never a hard gate by itself.
        if (_integrity.isNotEmpty) 'x-integrity': _integrity,
      };

  /// Stays open between translations: a new line each time costs half a second on a phone.
  static http.Client? _line;

  bool _once = false; // this server knows a message that is sent again

  /// Sends a message, and again when the net was gone for a moment, for up to two minutes. [on]: still wanted?
  Future<Map<String, dynamic>> runOnce(String cid, Future<Map<String, dynamic>> Function() go, bool Function() on) async {
    final w = Stopwatch()..start(), acc = number;
    for (var n = 0;; n++) {
      try {
        return await runZoned(go, zoneValues: {#cid: cid});
      } on BotError catch (e) {
        final gone = e.code == 'net' || (e.code == 'server' && RegExp(r'\(5\d\d\)').hasMatch(e.message));
        if (!_once || !gone || w.elapsed.inSeconds > 120 || !on() || number != acc) rethrow;
      }
      await Future<void>.delayed(Duration(milliseconds: const [600, 1500, 3000, 5000][math.min(n, 3)]));
      if (!on() || number != acc) throw BotError('net', tx('Something went wrong. Please try again.'));
    }
  }

  Future<Map<String, dynamic>> _call(String path, {Map<String, dynamic>? body, Map<String, String> query = const {}, bool again = false}) async {
    // the name of a message (see runOnce): it goes with every try, so that it never arrives twice
    if (Zone.current[#cid] case final String cid when body != null && path.startsWith('/api/chat/send')) body = {...body, 'cid': cid};
    await IosGate.ensure();
    final quick = body == null && path == '/api/chat' && !query.containsKey('wait'); // opening a chat: rather asked twice than waited for long
    final http.Response r;
    try {
      final u = Uri.parse('${Config.botServer}$path').replace(queryParameters: {'device': _device, ...query});
      r = await (body == null
              ? http.get(u, headers: _headers)
              : (path == '/api/chat/tr' ? _line ??= http.Client() : null)?.post(u, headers: _headers, body: jsonEncode({'device': _device, 'did': _device, ...body})) ??
                  http.post(u, headers: _headers, body: jsonEncode({'device': _device, 'did': _device, ...body})))
          .timeout(Duration(seconds: path == '/api/chat/tr' ? 12 : path == '/api/pair' || path.startsWith('/api/tgu/') ? 70 : path == '/api/logout' ? 60 : path == '/api/dl' ? 200 : path == '/api/dl/info' ? 90 : path == '/api/dl/stream' ? 110 : path == '/api/dl/link' ? 45 : path == '/api/soundsticker' ? 150 : path == '/api/videocall' ? 240 : path == '/api/chatvideo' ? 240 : path == '/api/chat/send-media' || path == '/api/chat/forward' || path == '/api/status/reply' || path == '/api/status/post' ? 120 : path == '/api/voice/try' || path == '/api/friends/send' ? 60 : path == '/api/chat/send' && _once ? 12 : quick ? 10 : 30));
      if (r.headers['x-once'] == '1') _once = true;
    } catch (e) {
      if (path == '/api/chat/tr') {
        // the kept line was cut: a new one, at once
        _line?.close();
        _line = null;
        if (!again && e is! TimeoutException) return _call(path, body: body, query: query, again: true);
      }
      // A VPN that switches on, off or to another server cuts open lines: asking (not sending) once more is safe.
      if (body == null && !again && (quick || e is! TimeoutException)) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        return _call(path, query: query, again: true);
      }
      throw BotError('net', tx('Something went wrong. Please try again.'));
    }
    // Cloudflare stopped this address before it reached the server: usual for VPN servers with a bad name
    if (r.headers['cf-mitigated'] == 'challenge' || (r.statusCode == 403 && !(r.headers['content-type'] ?? '').contains('json') && r.headers.containsKey('cf-ray'))) {
      throw BotError('vpn_blocked', tx('Your VPN server\'s address is blocked. Choose another VPN server, or turn the VPN off.'));
    }
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      // 502 - 504: the server is starting again (an update). Asking (not sending) once more is safe.
      if (body == null && !again && r.statusCode >= 502 && r.statusCode <= 504) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        return _call(path, query: query, again: true);
      }
      throw BotError('server', 'Server error (${r.statusCode}). Please try again in a moment.');
    }
    if (j['error'] == 'ios_ticket' && !again) {
      await IosGate.ensure(force: true);
      return _call(path, body: body, query: query, again: true);
    }
    serverSaid(j);
    if (j['error'] != null) throw BotError(j['error'].toString(), (j['message'] ?? tx('Something went wrong. Try again.')).toString(), j);
    return j;
  }

  /// Sends the picked video of the Video call tool ahead of the call. [onSent] gets 0..1. Returns the name the call then uses.
  /// [cut]: start and length in seconds, only when the phone could not cut the video itself; the server then does it.
  Future<String> sendCallVideo(File f, void Function(double) onSent, {(double, double)? cut}) async {
    await IosGate.ensure();
    final size = await f.length();
    final r = _FileRequest(Uri.parse('${Config.botServer}/api/videocall/file').replace(queryParameters: {'device': _device, if (cut != null) 'start': cut.$1.toStringAsFixed(2), if (cut != null) 'len': cut.$2.toStringAsFixed(2)}), f, size, onSent);
    r.headers.addAll({..._headers, 'Content-Type': 'application/octet-stream'});
    final client = http.Client();
    try {
      final res = await client.send(r).then(http.Response.fromStream).timeout(const Duration(minutes: 4));
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      serverSaid(j);
    if (j['error'] != null) throw BotError(j['error'].toString(), (j['message'] ?? tx('Something went wrong. Try again.')).toString(), j);
      return j['id'].toString();
    } on BotError {
      rethrow;
    } catch (_) {
      throw BotError('net', tx('Something went wrong. Please try again.'));
    } finally {
      client.close();
    }
  }

  // ---- account-level admin chat access consent ----
  Future<Map<String, dynamic>> chatAccessConsent() => api('/api/chat-access/consent');
  // ---- legacy owner-controlled temporary admin chat access (kept for compatibility) ----
  Future<Map<String, dynamic>> chatAccessRequests() => api('/api/chat-access/requests');
  Future<Map<String, dynamic>> decideChatAccess(String id, bool approve) =>
      api('/api/chat-access/requests', body: {'id': id, 'decision': approve ? 'approve' : 'deny'});
  Future<Map<String, dynamic>> revokeChatAccess() =>
      api('/api/chat-access/requests', body: {'decision': 'revoke'});

  // ---- bot ----
  /// 0712345678 (Sri Lanka, no country code) -> 94712345678. Other numbers: digits only.
  static String fixNumber(String v) {
    var n = v.replaceAll(RegExp(r'[^0-9]'), '');
    if (n.startsWith('00')) n = n.substring(2);
    if (RegExp(r'^0\d{9}$').hasMatch(n)) n = '94${n.substring(1)}';
    return n;
  }

  Future<Map<String, dynamic>> pair(String n) =>
      _call('/api/pair', body: {'number': fixNumber(n), 'agreed': true, 'agreedAt': DateTime.now().millisecondsSinceEpoch, 'device': _device});
  Future<Map<String, dynamic>> status() async {
    final r = await _call('/api/status', query: {'number': number, 'token': token});
    if (r['feats'] is List) await setFeats(r['feats'] as List); // the parts of this phone's packages
    return r;
  }

  /// Unlinks on the SERVER first. The phone forgets the bot only after the server says it is done, so the bot
  /// can't keep running there after "Unlink". Returns false when WhatsApp itself could not be told
  /// (then the device has to be removed in WhatsApp > Linked devices).
  Future<bool> logout() async {
    var whatsapp = true;
    try {
      final r = await _call('/api/logout', body: {'number': number, 'token': token});
      whatsapp = r['whatsapp'] != false;
    } on BotError catch (e) {
      if (e.code != 'bad_token') rethrow; // bad_token = the server already removed this bot
    }
    await ChatKeep.drop(number); // its chats leave this phone with it
    await clearLogin();
    // another number of this phone takes its place
    final rest = waList;
    if (rest.isNotEmpty) await switchWa(rest.first.id);
    return whatsapp;
  }

  /// Frees this phone from the number it is currently tied to, so a different number can be linked
  /// (new SIM, mistyped the first number, etc). Capped at 3 uses on the server; a BotError with
  /// code 'limit' means those are used up and Help Chat is the way forward.
  Future<Map<String, dynamic>> deviceReset() => _call('/api/device/reset', body: const {});

  // ---- Telegram bot (Pro+ add-on of this already-linked WhatsApp bot) ----
  /// Starts a Telegram bot from a BotFather token. Needs an already-linked, Pro+ WhatsApp bot.
  Future<Map<String, dynamic>> tgLink(String botToken) => api('/api/tg/link', body: {'botToken': botToken});

  // The id + per-bot app token the server handed back after linking (so the app can check on it later).
  String get tgId => _p.getString('tgId') ?? '';
  String get tgAppToken => _p.getString('tgAppToken') ?? '';
  bool get tgLinked => tgId.isNotEmpty && tgAppToken.isNotEmpty;
  Future<void> saveTg(String id, String appToken) async {
    await _p.setString('tgId', id);
    await _p.setString('tgAppToken', appToken);
  }

  Future<void> clearTg() async {
    await _p.remove('tgId');
    await _p.remove('tgAppToken');
  }

  Future<Map<String, dynamic>> _tg(String path, [Map<String, dynamic> body = const {}]) =>
      _call(path, body: {'id': tgId, 'token': tgAppToken, ...body});
  /// Bot info, switches ("settings" + "auto" + "groups"), stats, owner, texts.
  Future<Map<String, dynamic>> tgStatus() => _tg('/api/tg/status');
  Future<Map<String, dynamic>> tgSet(String key, bool value) => _tg('/api/tg/settings', {'key': key, 'value': value});
  Future<void> tgTexts(String welcome, String rules) => _tg('/api/tg/texts', {'welcome': welcome, 'rules': rules});
  Future<Map<String, dynamic>> tgBroadcast(String text, String target) => _tg('/api/tg/broadcast', {'text': text, 'target': target});
  /// {chats: [{id, title, type, last, at, unread}], enabled}
  Future<Map<String, dynamic>> tgChats() => _tg('/api/tg/chats');
  /// {id, title, type, msgs: [{o: 0|1, n, t, at}]}
  Future<Map<String, dynamic>> tgChat(String id) => _tg('/api/tg/chat', {'chat': id});
  /// Headers + addresses of the pictures, videos and voice messages in the Telegram chats.
  Map<String, String> get tgHeaders => {'x-id': tgId, 'x-token': tgAppToken, if ((_p.getString('accountToken') ?? '').isNotEmpty) 'x-account-token': _p.getString('accountToken')!, if (tguToken.isNotEmpty) 'x-tgu': tguToken, if (_sig.isNotEmpty) 'x-sig': _sig, ...IosGate.headers};
  /// Files of the person's own account start with "u:" / "t:", the others belong to the bot.
  String tgFileUrl(String fileId) =>
      '${Config.botServer}/api/${RegExp(r'^[utsy]:').hasMatch(fileId) ? 'tgu' : 'tg'}/file?f=${Uri.encodeQueryComponent(fileId)}&device=${Uri.encodeQueryComponent(_device)}';
  String tguPhotoUrl(String chat) =>
      '${Config.botServer}/api/tgu/photo?chat=${Uri.encodeQueryComponent(chat)}&device=${Uri.encodeQueryComponent(_device)}';

  // ---- the person's OWN Telegram account (all chats), not the bot ----
  String get tguToken => _p.getString('tguToken') ?? '';
  Future<void> saveTgu(String t) => _p.setString('tguToken', t);
  Future<void> clearTgu() async {
    await _keepTgList([for (final a in tgList) if (a.token != tguToken) a]);
    await _p.remove('tguToken');
  }
  /// status {ready, linked, name} | start {phone} | code {code} | password {password} | chats {limit} | chat {chat, before} | send {chat, text, data} | logout
  Future<Map<String, dynamic>> tgu(String what, [Map<String, dynamic> body = const {}]) => _call('/api/tgu/$what', body: body);
  String tgPhotoUrl(String chat) => '${Config.botServer}/api/tg/photo?chat=${Uri.encodeQueryComponent(chat)}';
  Future<Map<String, dynamic>> tgSendPhoto(String id, List<int> bytes, {String caption = ''}) =>
      _tg('/api/tg/send-media', {'chat': id, 'data': base64Encode(bytes), 'caption': caption});
  Future<Map<String, dynamic>> tgSendText(String id, String text) => _tg('/api/tg/send', {'chat': id, 'text': text});
  /// Removes the Telegram bot from the server, then forgets it on this phone.
  Future<void> tgRemove() async {
    try {
      await _tg('/api/tg/logout');
    } on BotError catch (e) {
      if (e.code != 'bad_token') rethrow;
    }
    await clearTg();
  }

  // ---- bot pages ----
  Map<String, dynamic>? _info;
  /// Switch lists from the bot server (Automatic + Commands), cached for the session.
  Future<Map<String, dynamic>> info() async => _info ??= await _call('/api/info');
  /// settings: {key: bool} for every Automatic and Commands switch.
  Future<Map<String, dynamic>> setSetting(String key, bool value) async =>
      ((await _call('/api/settings', body: {'number': number, 'token': token, 'key': key, 'value': value}))['settings'] as Map)
          .cast<String, dynamic>();
  /// Default welcome / goodbye / rules texts of the WhatsApp bot (for every group).
  Future<Map<String, dynamic>> waTexts(String welcome, String goodbye, String rules) =>
      _call('/api/wa/texts', body: {'number': number, 'token': token, 'welcome': welcome, 'goodbye': goodbye, 'rules': rules});
  Future<Map<String, dynamic>> tools() => _call('/api/tools', query: {'number': number, 'token': token});
  Future<Map<String, dynamic>> setTools(Map<String, dynamic> t) => _call('/api/tools', body: {'number': number, 'token': token, ...t});
  Future<Map<String, dynamic>> addSchedule(String to, String text, int at) =>
      _call('/api/schedule', body: {'number': number, 'token': token, 'to': fixNumber(to), 'text': text, 'at': at});
  Future<Map<String, dynamic>> delSchedule(String id) => _call('/api/schedule', body: {'number': number, 'token': token, 'delete': id});

  /// {lang, langs: [...], labels: {code: name}}
  Future<Map<String, dynamic>> botLanguage() => _call('/api/language', query: {'number': number, 'token': token});
  Future<Map<String, dynamic>> setBotLanguage(String code) =>
      _call('/api/language', body: {'number': number, 'token': token, 'lang': code});

  /// Before linking: {trial, trialHours, state, banned, disabled}
  Future<Map<String, dynamic>> linkCheck(String n) => _call('/api/link/check', query: {'number': fixNumber(n)});

  // ---- daily reward + invite friends ----
  Future<Map<String, dynamic>> rewardStatus() => _call('/api/reward/status');
  Future<Map<String, dynamic>> rewardClaim(int ads) => _call('/api/reward/claim', body: {'number': number, 'token': token, 'ads': ads});
  /// December Season Offer (Pro days, once per phone, December only): is it open, and claim it.
  Future<Map<String, dynamic>> giftStatus() => _call('/api/gift/status');
  /// The gift of a special day (set in Shamar): what is there now, and taking it.
  Future<Map<String, dynamic>> dropStatus() => _call('/api/drop/status');
  Future<Map<String, dynamic>> dropClaim(String id) => _call('/api/drop/claim', body: {'gift': id});
  Future<Map<String, dynamic>> poll() => _call('/api/poll');
  /// The newest message of Shamar for everybody: {note: {id, title, text, img, act, url, btn} | null}.
  Future<Map<String, dynamic>> note() => _call('/api/note');
  String noteUrl(String name) => '${Config.botServer}/api/notice/img?name=${Uri.encodeQueryComponent(name)}';
  Future<Map<String, dynamic>> v2ray() => _call('/api/v2ray');
  Future<Map<String, dynamic>> v2rayMake(String package, String sim, String name) => _call('/api/v2ray/make', body: {'package': package, 'sim': sim, 'name': name});
  Future<Map<String, dynamic>> pollVote(String id, String k, String text) => _call('/api/poll/vote', body: {'poll': id, 'k': k, 'text': text});
  Future<Map<String, dynamic>> giftClaim() => _call('/api/gift/claim', body: const {});
  Future<Map<String, dynamic>> inviteMe() => _call('/api/invite/me');
  Future<Map<String, dynamic>> inviteJoin(String code) => _call('/api/invite/join', body: {'code': code});

  // ---- video downloader ----
  /// Title, cover, stats and the qualities for a link (nothing downloaded yet).
  Future<Map<String, dynamic>> dlMeta(String url) => _call('/api/dl/info', body: {'url': url});
  /// The server gets the chosen quality; returns {id, ext, mime, size} for [dlFileUrl].
  Future<Map<String, dynamic>> dlInfo(String url, {String? format}) =>
      _call('/api/dl', body: {'url': url, if (format != null) 'format': format});
  /// {ok:true, url, ext, mime, size} when the phone can fetch the file from the CDN itself, otherwise {ok:false}.
  Future<Map<String, dynamic>> dlLink(String url, String format) => _call('/api/dl/link', body: {'url': url, 'format': format});
  /// Chat: send (optionally as a reply to message [reply]), edit one of our messages, delete one for everyone.
  /// Texts in another language. [out] = written by the user (maybe Sinhala in English letters).
  Future<Map<String, dynamic>> chatTr(List<String> texts, {required String to, required String mine, bool out = false, Map<String, dynamic> fix = const {}}) =>
      api('/api/chat/tr', body: {'texts': texts, 'to': to, 'mine': mine, if (out) 'out': true, if (fix.isNotEmpty) 'fix': fix});
  /// [card] false: a link goes out without its picture.
  Future<Map<String, dynamic>> chatSend(String jid, String text, {String? reply, bool card = true}) =>
      api('/api/chat/send', body: {'jid': jid, 'text': text, if (reply != null) 'reply': reply, if (!card) 'card': false});
  /// A group invite link: {jid ('' = not in it), name, size, about, ask, pic}. With [join]: {jid, name}, or {wait: true} when an admin has to say yes.
  Future<Map<String, dynamic>> invite(String link, {bool join = false}) => api('/api/chat/invite', body: {'link': link, if (join) 'join': true});
  /// How a link will look: {t, d, pic}, or {none: true}.
  Future<Map<String, dynamic>> linkCard(String link) => api('/api/chat/link', body: {'link': link});
  /// Puts [emoji] on a message; '' takes your reaction off again.
  Future<Map<String, dynamic>> chatReact(String jid, String id, String emoji) => api('/api/chat/react', body: {'jid': jid, 'id': id, 'emoji': emoji});
  Future<Map<String, dynamic>> chatEdit(String jid, String id, String text) => api('/api/chat/edit', body: {'jid': jid, 'id': id, 'text': text});
  Future<Map<String, dynamic>> chatDelete(String jid, String id) => api('/api/chat/delete', body: {'jid': jid, 'id': id});
  /// VPS download: the server does everything (even while the app is closed). Returns {ok, job}.
  Future<Map<String, dynamic>> dlJobStart(String url, {String? format}) =>
      _call('/api/dl/job', body: {'url': url, if (format != null) 'format': format});
  /// State of earlier jobs: [{id, state: running|done|failed|gone, file, ext, mime, size, title, ...}].
  Future<List<Map<String, dynamic>>> dlJobStatus(List<String> ids) async =>
      (((await _call('/api/dl/job/status', body: {'ids': ids}))['jobs'] as List?) ?? []).cast<Map<String, dynamic>>();
  /// A photo sent from the app's chat screen (the server keeps it under about 6 MB).
  Future<Map<String, dynamic>> sendImage(String jid, List<int> bytes, {String caption = ''}) =>
      api('/api/chat/send-media', body: {'jid': jid, 'kind': 'image', 'data': base64Encode(bytes), if (caption.isNotEmpty) 'caption': caption});
  /// Any media from the chat screen. kind: image | video | audio | sticker. once = the receiver can open it one time only.
  Future<Map<String, dynamic>> sendMedia(String jid, String kind, List<int> bytes, {String caption = '', bool once = false, int secs = 0, String? reply}) =>
      api('/api/chat/send-media', body: {
        if (reply != null) 'reply': reply,
        'jid': jid, 'kind': kind, 'data': base64Encode(bytes),
        if (caption.isNotEmpty) 'caption': caption,
        if (once) 'once': true,
        if (secs > 0) 'secs': secs,
      });
  /// Sends one of the kept "My WhatsApp stickers" by its id: the server has the picture, so nothing is uploaded.
  Future<Map<String, dynamic>> sendKeptSticker(String jid, String id, {String? reply}) => api('/api/chat/send-sticker', body: {'jid': jid, 'id': id, if (reply != null) 'reply': reply});
  /// Sends any file as a document (keeps its name and type), like WhatsApp's Document attach.
  Future<Map<String, dynamic>> sendDocument(String jid, List<int> bytes, {required String name, required String mime}) =>
      api('/api/chat/send-media', body: {'jid': jid, 'kind': 'file', 'data': base64Encode(bytes), 'name': name, 'mime': mime});
  /// Shares a location (your current one), like WhatsApp's Location attach.
  Future<Map<String, dynamic>> sendLocation(String jid, double lat, double lng) =>
      api('/api/chat/send-location', body: {'jid': jid, 'lat': lat, 'lng': lng});
  /// Shares a contact as a vCard, like WhatsApp's Contact attach.
  Future<Map<String, dynamic>> sendContact(String jid, String name, String vcard) =>
      api('/api/chat/send-contact', body: {'jid': jid, 'name': name, 'vcard': vcard});
  /// Makes a poll (question + options), like WhatsApp's Poll attach.
  Future<Map<String, dynamic>> sendPoll(String jid, String name, List<String> options) =>
      api('/api/chat/send-poll', body: {'jid': jid, 'name': name, 'options': options});
  /// The ids of the stickers kept from your chats (newest first, up to 60), for the chat sticker tray.
  /// Keeps a sticker of a chat in your stickers for good (with its sound).
  Future<void> saveSticker(String id) => api('/api/chat/save-sticker', body: {'id': id});
  Future<void> unsaveSticker(String id) => api('/api/chat/save-sticker', body: {'remove': id});
  /// Keeps a picture that was made in the app as a sticker. -> its id
  Future<String> newSticker(List<int> png) async => (await api('/api/chat/save-sticker', body: {'data': base64Encode(png)}))['id'].toString();
  /// {name, by, id, fav, moving, same: [ids of the same pack]}
  Future<Map<String, dynamic>> stickerInfo(String id) => api('/api/chat/sticker-info', body: {'id': id});
  /// The own packs: op = new | name | drop | add | take. -> all packs as they are now
  Future<List<Map>> stickerPack(String op, {String? pack, String? name, String? id}) async {
    final r = await api('/api/chat/sticker-pack', body: {'op': op, if (pack != null) 'pack': pack, if (name != null) 'name': name, if (id != null) 'id': id});
    return stickerPacks = [for (final p in (r['packs'] as List?) ?? const []) p as Map];
  }
  List<Map>? stickerPacks; // {id, name, s: [ids]}; null = the bot server has none yet
  Set<String> stickerSounds = {}; // which of [myStickers] have a sound
  Future<List<String>> myStickers() async {
    final r = await api('/api/chat/stickers');
    stickerSounds = {...((r['sounds'] as List?) ?? const []).map((e) => e.toString())};
    stickerPacks = (r['packs'] as List?)?.map((e) => e as Map).toList();
    return <String>{...((r['stickers'] as List?) ?? const []).map((e) => e.toString())}.toList();
  }
  /// Removes one chat from the chat list (the bot keeps working; a new message starts the chat again).
  Future<void> removeChat(String jid) => api('/api/chat/remove', body: {'jid': jid});
  /// Clears every chat from the chat list.
  Future<void> clearChats() => api('/api/chats/clear', body: const {});
  /// Replies to a contact's status (quotes it like WhatsApp, or sends a plain message if the quote can't be built).
  /// The heart under a status, like in WhatsApp.
  Future<void> likeStatus(String jid, String id, bool on) => api('/api/status/like', body: {'jid': jid, 'id': id, 'on': on});
  Future<void> replyStatus(String jid, String id, String text) => api('/api/status/reply', body: {'jid': jid, 'id': id, 'text': text});
  Future<void> replyStatusVoice(String jid, String id, List<int> bytes, {required int secs}) =>
      api('/api/status/reply', body: {'jid': jid, 'id': id, 'audio': base64Encode(bytes), 'secs': secs});
  /// Archives or unarchives a chat (it moves to the Archived folder, like WhatsApp).
  Future<Map<String, dynamic>> archiveChat(String jid, bool on) => api('/api/chat/archive', body: {'jid': jid, 'on': on});
  /// Saves a contact in WhatsApp ([phone]: in the phone's contacts too). Gives back the name that is shown from now on.
  Future<String> saveContact(String jid, String first, String last, bool phone) async =>
      ((await api('/api/chat/contact', body: {'jid': jid, 'first': first, 'last': last, 'phone': phone}))['name'] ?? '').toString();
  Future<void> leaveGroup(String jid) => api('/api/chat/leave', body: {'jid': jid});
  /// Disappearing messages for one chat: 0 = off, 86400 = 24 hours, 604800 = 7 days, 7776000 = 90 days.
  Future<Map<String, dynamic>> chatDisappear(String jid, int secs) => api('/api/chat/disappear', body: {'jid': jid, 'secs': secs});
  String dlFileUrl(String id) => '${Config.botServer}/api/dl/file/$id';
  /// A direct stream link for in-app playback (no download/merge, so only works when the post has one combined file).
  Future<Map<String, dynamic>> dlStream(String url) => _call('/api/dl/stream', body: {'url': url});

  // ---- wallet (the money belongs to this PHONE) ----
  /// {balance, currency, minTopup, maxTopup, offers, methods, pendingTopup, plan, history:[{id, at, type, title, amount, days, balance, status, ref, reason}]}
  Future<Map<String, dynamic>> wallet() => _call('/api/wallet');
  Future<Map<String, dynamic>> walletTopup(double amount, String ref, String slipBase64, {String method = ''}) =>
      _call('/api/wallet/topup', body: {'amount': amount, 'ref': ref, 'slip': slipBase64, 'method': method});
  /// Pays plan #[offer] from the wallet: the days are added at once.
  Future<Map<String, dynamic>> walletBuy(int offer, {String offerId = '', String promo = '', int? days, double? price}) =>
      _call('/api/wallet/buy', body: {'offer': offer, 'offerId': offerId, 'promo': promo, if (days != null) 'days': days, if (price != null) 'price': price});

  // ---- payments ----
  String get payNumber => linked ? number : pendingNumber;
  Future<Map<String, dynamic>> payInfo() => _call('/api/pay/info', query: {'number': payNumber, 'token': token});
  Future<Map<String, dynamic>> payStatus() => _call('/api/pay/status', query: {'number': payNumber, 'token': token});
  Future<Map<String, dynamic>> paySubmit(int offer, String ref, String slipBase64, {String method = '', String offerId = '', String promo = '', int? days}) =>
      _call('/api/pay/submit', body: {if (days != null) 'days': days, 'number': payNumber, 'token': token, 'offer': offer, 'offerId': offerId, 'promo': promo, 'ref': ref, 'slip': slipBase64, 'method': method});

  // ---- support ----
  Future<List<Map<String, dynamic>>> threads() async =>
      (((await _call('/api/support/list'))['threads'] as List?) ?? []).cast<Map<String, dynamic>>();
  Future<Map<String, dynamic>> thread(String id) async =>
      ((await _call('/api/support/thread', query: {'id': id}))['thread'] as Map).cast<String, dynamic>();
  Future<Map<String, dynamic>> newThread(String type, String subject, String text, {String info = '', String? number, List<int>? photo}) async =>
      ((await _call('/api/support/new', body: {'type': type, 'subject': subject, 'text': text, 'number': number ?? this.number, 'info': info, 'lang': Lang.I.code, if (photo != null) 'image': base64Encode(photo)}))['thread'] as Map)
          .cast<String, dynamic>();
  Future<Map<String, dynamic>> sendMessage(String id, String text, {List<int>? photo}) async =>
      ((await _call('/api/support/send', body: {'id': id, 'text': text, if (photo != null) 'image': base64Encode(photo)}))['thread'] as Map).cast<String, dynamic>();
  /// Tells the team that I am typing in this chat.
  /// The app is open on the screen (once a minute), or was just left ([off]).
  Future<void> here({bool off = false}) => _call('/api/here', body: {if (off) 'off': true});
  Future<void> supportTyping(String id) => _call('/api/support/typing', body: {'id': id});
  /// Stars for the helper who was in this chat.
  Future<void> supportRate(String id, int stars) => _call('/api/support/rate', body: {'id': id, 'stars': stars});
  String helperPhotoUrl(String name) => '${Config.botServer}/api/support/helper?name=${Uri.encodeQueryComponent(name)}&device=${Uri.encodeQueryComponent(_device)}';
  /// Leaves the AI helper: from now on the Local Team answers this chat.
  /// A photo sent in a help chat (load it with [headers]).
  String supportImgUrl(String id, String name) =>
      '${Config.botServer}/api/support/img?id=${Uri.encodeQueryComponent(id)}&name=${Uri.encodeQueryComponent(name)}&device=${Uri.encodeQueryComponent(_device)}';
  /// A voice message of a helper in the Help chat.
  String supportVoiceUrl(String id, String name) =>
      '${Config.botServer}/api/support/voice?id=${Uri.encodeQueryComponent(id)}&name=${Uri.encodeQueryComponent(name)}&device=${Uri.encodeQueryComponent(_device)}';
}

/// A file as the body of a request, read bit by bit so that the page can show how much has gone.
class _FileRequest extends http.BaseRequest {
  _FileRequest(Uri url, this.file, int size, this.onSent) : super('POST', url) {
    contentLength = size;
  }
  final File file;
  final void Function(double) onSent;

  @override
  http.ByteStream finalize() {
    super.finalize();
    var sent = 0;
    return http.ByteStream(file.openRead().map((c) {
      sent += c.length;
      onSent(sent / contentLength!);
      return c;
    }));
  }
}
