import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'native.dart';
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
  }

  String get device => _device;

  // ---- this phone's own secret ----
  // The phone id is only a name (people copy it and send it in chats). The wallet, orders, Help chats and presents also
  // need this secret. It is made here once, never shown, and the server keeps only its fingerprint.
  String get deviceKey => _p.getString('devKey') ?? '';
  String get _account => _p.getString('accountEmail') ?? '';
  Future<void>? _helloing;

  /// Tells the server this phone's secret: once per install and account. Throws [BotError] when the phone is locked.
  Future<void> _hello() {
    if (_account.isEmpty || (_p.getString('devKeyFor') == _account && deviceKey.isNotEmpty)) return Future.value();
    return _helloing ??= _sayHello().whenComplete(() => _helloing = null);
  }

  Future<void> _sayHello() async {
    final who = _account;
    if (deviceKey.isEmpty) {
      final r = Random.secure();
      await _p.setString('devKey', List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join());
    }
    try {
      await _send('/api/device/hello', body: const {});
      await _p.setString('devKeyFor', who);
    } on BotError catch (e) {
      if (e.code == 'device_locked') throw BotError(e.code, '${e.message}\n+${Config.supportWhatsApp}', e.data);
      if (e.code != 'not_found') rethrow; // an older server does not know this yet: go on without it
    }
  }

  /// The parts of the server that belong to the phone, not to a number.
  static final _phoneOnly = RegExp(r'^/api/(wallet(/|$)|ff/|pay/|support/|promo/|gift/|reward/|invite/|trial/|discord/(code|unlink)$|redeem$|device/reset$)');
  String get number => _p.getString('botNumber') ?? '';
  String get token => _p.getString('botToken') ?? '';
  bool get linked => number.isNotEmpty && token.isNotEmpty;

  /// The number the user typed while not linked yet (used to pay before linking).
  String get pendingNumber => _p.getString('botPendingNumber') ?? '';
  Future<void> setPendingNumber(String n) => _p.setString('botPendingNumber', n);

  Future<void> saveLogin(String n, String t) async {
    await _p.setString('botNumber', n);
    await _p.setString('botToken', t);
  }

  Future<void> clearLogin() async {
    await _p.remove('botNumber');
    await _p.remove('botToken');
    // Pro belongs to the PHONE: unlinking a number does not take it away (the phone's answer is cached in botProCached)
    await _p.remove('proBadgeBroken');
  }

  /// Last Pro answer of the server for THIS PHONE (Pro belongs to the phone, not to a number or an email).
  bool get proCached => _p.getBool('botProCached') ?? false;
  Future<void> setProCached(bool v) => _p.setBool('botProCached', v);
  /// Asks the server whether this phone has Pro (works with no number linked) and keeps the answer.
  Future<void> refreshDevicePro() async {
    try {
      final r = await _call('/api/device/plan');
      if (r['pro'] is bool) await setProCached(r['pro'] as bool);
      if (r['feats'] is List) await setFeats(r['feats'] as List);
    } catch (_) {}
  }

  /// The parts this phone has from packages ('wa', 'tg', 'discord' and WhatsApp tool keys). Pro opens everything.
  List<String> get feats => _p.getStringList('botFeats') ?? const [];
  Future<void> setFeats(List f) => _p.setStringList('botFeats', f.map((e) => e.toString()).toList());
  /// Is this part open on this phone? The server checks it again on every request.
  bool canUse(String key) => proCached || feats.contains(key);

  // ---- the present of a new phone: one random promo code ----
  /// {present: bool, promo: {code, percent, until, pending} | null}
  Future<Map<String, dynamic>> promoStatus() => _call('/api/promo/status');
  Future<Map<String, dynamic>> promoClaim() => _call('/api/promo/claim', body: const {});
  Future<Map<String, dynamic>> promoCheck(String code) => _call('/api/promo/check', body: {'code': code});
  /// {code, linked, until}: the /redeem code for Discord, code '' when the plan has no Discord.
  Future<Map<String, dynamic>> discordCode() => _call('/api/discord/code');
  /// Disconnects the Discord account; answers like [discordCode], with a new code.
  Future<Map<String, dynamic>> discordUnlink() => _call('/api/discord/unlink', body: const {});

  /// Headers for loading the bot's pictures (Image.network).
  Map<String, String> get headers => _headers;
  String mediaUrl(String id) => '${Config.botServer}/api/media?id=${Uri.encodeQueryComponent(id)}&device=${Uri.encodeQueryComponent(_device)}';
  /// A sound-effect file of the server's library (plays with [headers]).
  String sfxUrl(String id) => '${Config.botServer}/api/soundsticker/sfxfile?id=${Uri.encodeQueryComponent(id)}&device=${Uri.encodeQueryComponent(_device)}';
  /// Profile photo of a chat/contact (WhatsApp Web style). Loads with [headers].
  String photoUrl(String jid) =>
      '${Config.botServer}/api/profile/photo?jid=${Uri.encodeQueryComponent(jid)}';
  Future<Map<String, dynamic>> profile(String jid) => api('/api/profile', query: {'jid': jid});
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
  /// Flag a number as a scam (one report per phone). Returns the new report count.
  Future<Map<String, dynamic>> reportScamNumber(String number, String reason) =>
      api('/api/numinfo/report', body: {'number': number, 'reason': reason});
  /// Notify me when this contact comes online.
  Future<Map<String, dynamic>> presenceAlert(String jid, bool on) =>
      api('/api/presence/mode', body: on ? {'alertAdd': jid} : {'alertRemove': jid});
  // ---- Freefire box (Guild Glory / Like / Level Up) ----
  /// {currency, balance, free, services:[{key,title,unit,ask,available,packs:[{id,qty,price}]}], orders:[...]}
  Future<Map<String, dynamic>> ffInfo() => _call('/api/ff/info', body: const {});
  /// Pays from the wallet and sends the order to the reseller API. Returns {order, balance}.
  Future<Map<String, dynamic>> ffOrder(String service, String pack, String uid) => _call('/api/ff/order', body: {'service': service, 'pack': pack, 'uid': uid});
  /// Looks the UID up before paying (only if the service has a check API set up). Never throws for "not found" - check `found`.
  Future<Map<String, dynamic>> ffCheck(String service, String uid) => _call('/api/ff/check', body: {'service': service, 'uid': uid});
  Future<Map<String, dynamic>> ffStatus(String id) => _call('/api/ff/status', body: {'id': id});
  /// Moves money between the two wallets: LKR into the Mini Wallet, or ([toMain]) USDT back to the main one. Returns {got, balance, ffBalance}.
  Future<Map<String, dynamic>> ffTransfer(double amount, {bool toMain = false}) => _call('/api/ff/transfer', body: {'amount': amount, if (toMain) 'dir': 'main'});
  // ---- the Bots tab boxes: on / off and logos, set by the admin ----
  static Map<String, dynamic> platformCache = const {};
  Future<Map<String, dynamic>> platforms() async =>
      platformCache = ((await _call('/api/platforms'))['platforms'] as Map).cast<String, dynamic>();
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
        if (deviceKey.isNotEmpty) 'x-dkey': deviceKey,
        // Best-effort root/Frida/debugger signals, for the server to log/flag - never a hard gate by itself.
        if (_integrity.isNotEmpty) 'x-integrity': _integrity,
      };

  Future<Map<String, dynamic>> _call(String path, {Map<String, dynamic>? body, Map<String, String> query = const {}}) async {
    if (!_phoneOnly.hasMatch(path)) {
      _hello().catchError((_) {}); // these work without it
      return _send(path, body: body, query: query);
    }
    await _hello();
    try {
      return await _send(path, body: body, query: query);
    } on BotError catch (e) {
      if (e.code != 'need_hello') rethrow; // the server has no secret of this phone (any more): register again, once
      await _p.remove('devKeyFor');
      await _hello();
      return _send(path, body: body, query: query);
    }
  }

  Future<Map<String, dynamic>> _send(String path, {Map<String, dynamic>? body, Map<String, String> query = const {}}) async {
    // the login goes in the headers: an address (with everything in it) can stay in logs
    query = {
      for (final q in query.entries)
        if (q.key != 'token' && !(q.key == 'number' && q.value == number)) q.key: q.value,
    };
    final http.Response r;
    try {
      final u = Uri.parse('${Config.botServer}$path').replace(queryParameters: {'device': _device, ...query});
      r = await (body == null
              ? http.get(u, headers: _headers)
              : http.post(u, headers: _headers, body: jsonEncode({'device': _device, 'did': _device, ...body})))
          .timeout(Duration(seconds: path == '/api/pair' || path.startsWith('/api/tgu/') ? 70 : path == '/api/logout' ? 60 : path == '/api/dl' ? 200 : path == '/api/dl/info' ? 90 : path == '/api/dl/stream' ? 110 : path == '/api/dl/link' ? 45 : path == '/api/soundsticker' ? 150 : 30));
    } catch (_) {
      throw BotError('net', tx('No internet, or the bot server is not reachable. Try again.'));
    }
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      throw BotError('server', 'Server error (${r.statusCode}). Please try again in a moment.');
    }
    if (j['error'] != null) throw BotError(j['error'].toString(), tx((j['message'] ?? 'Something went wrong. Try again.').toString()), j);
    return j;
  }

  // ---- may the Local Team see the chats? The owner decides, for 1 hour at a time ----
  /// {pending: {id}?, active: {expiresAt, openedAt?}?, requests: [...]}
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
    await clearLogin();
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
  Map<String, String> get tgHeaders => {'x-id': tgId, 'x-token': tgAppToken, if (deviceKey.isNotEmpty) 'x-dkey': deviceKey, if (tguToken.isNotEmpty) 'x-tgu': tguToken, if (_sig.isNotEmpty) 'x-sig': _sig};
  /// Files of the person's own account start with "u:" / "t:", the others belong to the bot.
  String tgFileUrl(String fileId) =>
      '${Config.botServer}/api/${fileId.startsWith('u:') || fileId.startsWith('t:') ? 'tgu' : 'tg'}/file?f=${Uri.encodeQueryComponent(fileId)}&device=${Uri.encodeQueryComponent(_device)}';
  String tguPhotoUrl(String chat) =>
      '${Config.botServer}/api/tgu/photo?chat=${Uri.encodeQueryComponent(chat)}&device=${Uri.encodeQueryComponent(_device)}';

  // ---- the person's OWN Telegram account (all chats), not the bot ----
  String get tguToken => _p.getString('tguToken') ?? '';
  Future<void> saveTgu(String t) => _p.setString('tguToken', t);
  Future<void> clearTgu() => _p.remove('tguToken');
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
  Future<Map<String, dynamic>> giftClaim() => _call('/api/gift/claim', body: const {});
  Future<Map<String, dynamic>> inviteMe() => _call('/api/invite/me');
  Future<Map<String, dynamic>> inviteJoin(String code) => _call('/api/invite/join', body: {'code': code});

  // ---- video downloader ----
  /// Title, cover, stats and the qualities for a link (nothing downloaded yet).
  Future<Map<String, dynamic>> dlMeta(String url) => _call('/api/dl/info', body: {'url': url});
  /// The server gets the chosen quality; returns {id, ext, mime, size} for [dlFileUrl].
  Future<Map<String, dynamic>> dlInfo(String url, {String? format}) =>
      _call('/api/dl', body: {'url': url, if (format != null) 'format': format});
  /// {ok, on, invite, commands:[{name, description}]} for the Discord page.
  Future<Map<String, dynamic>> dcInfo() => _call('/api/discord/info');
  /// {ok:true, url, ext, mime, size} when the phone can fetch the file from the CDN itself, otherwise {ok:false}.
  Future<Map<String, dynamic>> dlLink(String url, String format) => _call('/api/dl/link', body: {'url': url, 'format': format});
  /// Chat: send (optionally as a reply to message [reply]), edit one of our messages, delete one for everyone.
  Future<Map<String, dynamic>> chatSend(String jid, String text, {String? reply}) =>
      api('/api/chat/send', body: {'jid': jid, 'text': text, if (reply != null) 'reply': reply});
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
  Future<Map<String, dynamic>> sendMedia(String jid, String kind, List<int> bytes, {String caption = '', bool once = false, int secs = 0}) =>
      api('/api/chat/send-media', body: {
        'jid': jid, 'kind': kind, 'data': base64Encode(bytes),
        if (caption.isNotEmpty) 'caption': caption,
        if (once) 'once': true,
        if (secs > 0) 'secs': secs,
      });
  /// Disappearing messages for one chat: 0 = off, 86400 = 24 hours, 604800 = 7 days, 7776000 = 90 days.
  Future<Map<String, dynamic>> chatDisappear(String jid, int secs) => api('/api/chat/disappear', body: {'jid': jid, 'secs': secs});
  String dlFileUrl(String id) => '${Config.botServer}/api/dl/file/$id';
  /// A direct stream link for in-app playback (no download/merge, so only works when the post has one combined file).
  Future<Map<String, dynamic>> dlStream(String url) => _call('/api/dl/stream', body: {'url': url});

  // ---- wallet (the money belongs to this PHONE) ----
  /// {balance, currency, minTopup, maxTopup, offers, methods, pendingTopup, plan, history:[{id, at, type, title, amount, days, balance, status, ref, reason}]}
  Future<Map<String, dynamic>> wallet() => _call('/api/wallet');
  Future<Map<String, dynamic>> walletTopup(double amount, String ref, String slipBase64, {String method = '', bool mini = false}) =>
      _call('/api/wallet/topup', body: {'amount': amount, 'ref': ref, 'slip': slipBase64, 'method': method, if (mini) 'to': 'mini'});
  /// Pays plan #[offer] from the wallet: the days are added at once.
  Future<Map<String, dynamic>> walletBuy(int offer, {String offerId = '', String promo = ''}) =>
      _call('/api/wallet/buy', body: {'offer': offer, 'offerId': offerId, 'promo': promo});

  // ---- payments ----
  String get payNumber => linked ? number : pendingNumber;
  Future<Map<String, dynamic>> payInfo() => _call('/api/pay/info', query: {'number': payNumber, 'token': token});
  Future<Map<String, dynamic>> payStatus() => _call('/api/pay/status', query: {'number': payNumber, 'token': token});
  Future<Map<String, dynamic>> paySubmit(int offer, String ref, String slipBase64, {String method = '', String offerId = '', String promo = ''}) =>
      _call('/api/pay/submit', body: {'number': payNumber, 'token': token, 'offer': offer, 'offerId': offerId, 'promo': promo, 'ref': ref, 'slip': slipBase64, 'method': method});

  // ---- support ----
  Future<List<Map<String, dynamic>>> threads() async =>
      (((await _call('/api/support/list'))['threads'] as List?) ?? []).cast<Map<String, dynamic>>();
  Future<Map<String, dynamic>> thread(String id) async =>
      ((await _call('/api/support/thread', query: {'id': id}))['thread'] as Map).cast<String, dynamic>();
  Future<Map<String, dynamic>> newThread(String type, String subject, String text, {String info = '', String? number}) async =>
      ((await _call('/api/support/new', body: {'type': type, 'subject': subject, 'text': text, 'number': number ?? this.number, 'info': info}))['thread'] as Map)
          .cast<String, dynamic>();
  Future<Map<String, dynamic>> sendMessage(String id, String text) async =>
      ((await _call('/api/support/send', body: {'id': id, 'text': text}))['thread'] as Map).cast<String, dynamic>();
}
