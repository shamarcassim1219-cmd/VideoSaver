import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/icon_grid.dart';
import '../core/nav.dart';
import '../core/pill_nav.dart';
import '../core/account_api.dart';
import '../core/account_circle.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/christmas.dart';
import '../core/chat_lang.dart';
import '../core/downloads.dart';
import '../core/drafts.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/packages.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import '../core/wa_push.dart';
import '../core/wake.dart';
import '../widgets/chat_translate.dart';
import '../widgets/status_strip.dart';
import '../widgets/swipe_reply.dart';
import 'number_checker_screen.dart';
import 'photo_editor.dart';
import 'bot_pages.dart';
import 'chat_cards.dart';
import 'chat_links.dart';
import 'chat_panel.dart';
import 'sticker_sheet.dart';
import 'chat_video_page.dart';
import 'voice_page.dart';
import 'buy_screen.dart';
import 'call_recorder_screen.dart';
import 'download_sheet.dart';
import 'sound_sticker_page.dart';
import 'video_call_page.dart';
import 'spy_tools.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _err(Object e) => e is BotError
    ? (e.code == 'not_running'
        ? tr('botNotRunning')
        : e.code == 'tool_off'
            ? tr('toolOffAdmin')
            : e.code == 'need_pro'
                ? tr('needProTool')
                : e.message)
    : tr('dlFailed');

/// Which day it was counts, not how many times 24 hours went by: last night is "Yesterday", never "0d".
String _ago(BuildContext c, int ms) => agoText(c, ms);

@visibleForTesting
String agoText(BuildContext c, int ms, {bool clock = false, DateTime? at}) {
  if (ms <= 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(ms), now = at ?? DateTime.now(), d = now.difference(t);
  if (d.inMinutes < 1) return tr('justNow');
  if (d.inHours < 1) return '${d.inMinutes}m';
  final time = TimeOfDay.fromDateTime(t).format(c), days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  if (days == 0) return time;
  final l = MaterialLocalizations.of(c), day = days == 1 ? tx('Yesterday') : t.year == now.year || days < 180 ? l.formatShortMonthDay(t) : l.formatShortDate(t);
  return clock ? '$day\n$time' : day;
}

/// The day and the time, for a status.
String _when(BuildContext c, int ms) => agoText(c, ms, clock: true);

String _time(BuildContext c, int ms) =>
    ms <= 0 ? '' : '${MaterialLocalizations.of(c).formatShortDate(DateTime.fromMillisecondsSinceEpoch(ms))}  ${TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(ms)).format(c)}';

final RegExp _waRe = RegExp(r'```([\s\S]+?)```|(?<![\w*])\*(?=\S)([^*\n]*?\S)\*(?![\w*])|(?<![\w_])_(?=\S)([^_\n]*?\S)_(?![\w_])|(?<![\w~])~(?=\S)([^~\n]*?\S)~(?![\w~])');

/// *bold*, _slanted_, ~struck~ and ```code```, written like in WhatsApp.
/// [plain]: what is made of the words between the marks.
List<InlineSpan> waSpans(String t, [List<InlineSpan> Function(String)? plain]) {
  final out = <InlineSpan>[];
  void add(String x) => plain == null ? out.add(TextSpan(text: x)) : out.addAll(plain(x));
  var i = 0;
  for (final m in _waRe.allMatches(t)) {
    if (m.start > i) add(t.substring(i, m.start));
    if (m[1] != null) {
      out.add(TextSpan(text: m[1], style: const TextStyle(fontFamily: 'monospace')));
    } else {
      out.add(TextSpan(
        style: m[2] != null ? const TextStyle(fontWeight: FontWeight.w700) : m[3] != null ? const TextStyle(fontStyle: FontStyle.italic) : const TextStyle(decoration: TextDecoration.lineThrough),
        children: waSpans(m[2] ?? m[3] ?? m[4]!, plain),
      ));
    }
    i = m.end;
  }
  if (i < t.length) add(t.substring(i));
  return out;
}

/// Message text where every link can be tapped (opens in the browser / the matching app).
class _LinkText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color linkColor;
  final void Function(String url) onOpen;
  final void Function(String number)? onNumber; // null = numbers are only words
  final int? maxLines;
  final TextAlign? align;
  const _LinkText({required this.text, required this.style, required this.linkColor, required this.onOpen, this.onNumber, this.maxLines, this.align});
  @override
  State<_LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<_LinkText> {
  final List<TapGestureRecognizer> _rec = [];

  void _clear() {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final t = widget.text;
    final tap = widget.onNumber, plain = tap == null ? null : (String x) => phoneSpans(x, widget.linkColor, tap, _rec);
    final spans = <InlineSpan>[];
    var i = 0;
    for (final m in linkRe.allMatches(t)) {
      if (m.start > i) spans.addAll(waSpans(t.substring(i, m.start), plain));
      final raw = m.group(0)!;
      final clean = cleanLink(raw);
      final rec = TapGestureRecognizer()..onTap = () => widget.onOpen(clean);
      _rec.add(rec);
      spans.add(TextSpan(text: clean, recognizer: rec, style: TextStyle(color: widget.linkColor, decoration: TextDecoration.underline)));
      if (clean.length < raw.length) spans.add(TextSpan(text: raw.substring(clean.length)));
      i = m.end;
    }
    if (i < t.length) spans.addAll(waSpans(t.substring(i), plain));
    return Text.rich(TextSpan(style: widget.style, children: spans), textAlign: widget.align, maxLines: widget.maxLines, overflow: widget.maxLines == null ? null : TextOverflow.ellipsis);
  }
}

/// Which profile photo every contact has now. The app keeps photos on the phone, so it must be told when one changed,
/// was removed, or may not be seen any more (blocked): then the letter is shown, like in WhatsApp.
class _Photos {
  static final ValueNotifier<int> tick = ValueNotifier(0);
  static final Map<String, String> _ver = {};
  static final Map<String, DateTime> _asked = {};
  static final Set<String> _want = {};
  static String _for = '';
  static bool _planned = false, _oldServer = false;

  static String get _key => 'photo_versions_$_for';

  static void _account() {
    final n = BotApi.I.number;
    if (n == _for) return;
    _for = n;
    _ver.clear();
    _asked.clear();
    _want.clear();
    _oldServer = false;
    SharedPreferences.getInstance().then((p) {
      if (_for != n) return;
      final m = jsonDecode(p.getString(_key) ?? '{}');
      if (m is! Map) return;
      m.forEach((k, v) => _ver.putIfAbsent('$k', () => '$v'));
      tick.value++;
    }).catchError((_) {});
  }

  /// '' = no photo to show, null = not known yet.
  static String? of(String jid) {
    _account();
    return _ver[jid];
  }

  /// A photo is on the screen: ask (all of one frame together, at most once a minute per contact) if it is still the same.
  static void want(String jid) {
    _account();
    final last = _asked[jid];
    if (_oldServer || (last != null && DateTime.now().difference(last).inSeconds < 60)) return;
    _asked[jid] = DateTime.now();
    _want.add(jid);
    if (_planned) return;
    _planned = true;
    scheduleMicrotask(() {
      _planned = false;
      final all = _want.toList();
      _want.clear();
      for (var i = 0; i < all.length; i += 60) {
        _ask(all.sublist(i, i + 60 > all.length ? all.length : i + 60));
      }
    });
  }

  /// The chat or profile of this contact is open: check now.
  static Future<void> now(String jid) async {
    _account();
    if (jid.isEmpty || jid.endsWith('@g.us') || _oldServer) return;
    _asked[jid] = DateTime.now();
    await _ask([jid], open: true);
  }

  /// Blocked just now: the photo goes away at once.
  static void hide(String jid) => _put({jid: ''});

  static void _put(Map m) {
    var changed = false;
    m.forEach((k, v) {
      if (v is! String || _ver[k] == v) return;
      _ver.remove(k);
      _ver['$k'] = v;
      changed = true;
    });
    if (!changed) return;
    while (_ver.length > 800) {
      _ver.remove(_ver.keys.first);
    }
    tick.value++;
    final key = _key, text = jsonEncode(_ver);
    SharedPreferences.getInstance().then((p) => p.setString(key, text)).catchError((_) => false);
  }

  static Future<void> _ask(List<String> jids, {bool open = false, int again = 0}) async {
    final n = _for;
    try {
      final r = await BotApi.I.photoVersions(jids, open: open);
      if (_for != n) return;
      if (r['v'] is Map) _put(r['v'] as Map);
      if (r['wait'] == true && again < 4) {
        Timer(Duration(seconds: 4 + again * 4), () {
          if (_for == n) _ask(jids, again: again + 1);
        });
      }
    } on BotError catch (e) {
      if (e.code == 'not_found') _oldServer = true; // a server that is not updated yet
    } catch (_) {}
  }
}

/// Round contact photo, or a letter when there is none.
class _Avatar extends StatelessWidget {
  final String name;
  final bool group;
  final double size;
  final String? jid;
  const _Avatar(this.name, {this.group = false, this.size = 42, this.jid});
  static const _colors = [Color(0xFF7C6A50), Color(0xFF5E6D66), Color(0xFF84604F), Color(0xFF656178), Color(0xFF54697A), Color(0xFF7A5A66)];

  Widget _letter() {
    final n = name.trim();
    final letter = n.isEmpty ? '?' : n.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: _colors[n.hashCode.abs() % _colors.length], shape: BoxShape.circle),
      alignment: Alignment.center,
      child: group
          ? Icon(Icons.groups_rounded, color: Colors.white, size: size * 0.55)
          : Text(letter, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.42)),
    );
  }

  // Profile photos are kept on the phone (7 days), so lists and chats do not reload them every time.
  static final CacheManager _cache = CacheManager(Config('zaneAvatars', stalePeriod: const Duration(days: 7), maxNrOfCacheObjects: 600));
  static final Map<String, DateTime> _failed = {}; // could not be loaded: the letter for 2 minutes, then try again

  @override
  Widget build(BuildContext context) {
    final j = jid ?? '';
    if (j.isEmpty || j.endsWith('@g.us')) return _letter();
    _Photos.want(j);
    return ValueListenableBuilder<int>(
      valueListenable: _Photos.tick,
      builder: (_, __, ___) {
        final ver = _Photos.of(j);
        if (ver == '') return _letter();
        final key = 'avatar-${BotApi.I.number}-$j${ver == null ? '' : '-$ver'}';
        final bad = _failed[key];
        if (bad != null && DateTime.now().difference(bad).inMinutes < 2) return _letter();
        return ClipOval(
          child: CachedNetworkImage(
            key: ValueKey(key),
            imageUrl: BotApi.I.photoUrl(j, ver),
            cacheKey: key,
            cacheManager: _cache,
            httpHeaders: BotApi.I.headers,
            width: size,
            height: size,
            fit: BoxFit.cover,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            placeholder: (_, __) => _letter(),
            errorWidget: (_, __, ___) {
              _failed[key] = DateTime.now();
              return _letter();
            },
          ),
        );
      },
    );
  }
}

/// Which statuses were watched in this app: contact -> the time of the newest one that was played (kept on the phone).
class _StorySeen {
  static final ValueNotifier<int> tick = ValueNotifier<int>(0);
  static Map<String, int>? _m;
  static bool _loading = false;
  static String _k(String jid) => '${BotApi.I.number} $jid';

  static Future<void> _load() async {
    if (_m != null || _loading) return;
    _loading = true;
    final got = <String, int>{};
    try {
      final cut = DateTime.now().subtract(const Duration(hours: 48)).millisecondsSinceEpoch;
      (jsonDecode((await SharedPreferences.getInstance()).getString('storySeen') ?? '{}') as Map).forEach((k, v) {
        if (v is num && v > cut) got['$k'] = v.toInt();
      });
    } catch (_) {}
    _m = {...got, ...?_m};
    _loading = false;
    tick.value++;
  }

  static int of(String jid) {
    if (_m == null) _load();
    return _m?[_k(jid)] ?? 0;
  }

  static Future<void> mark(String jid, int at) async {
    await _load();
    final m = _m ??= {};
    if (at <= (m[_k(jid)] ?? 0)) return;
    m[_k(jid)] = at;
    tick.value++;
    try {
      await (await SharedPreferences.getInstance()).setString('storySeen', jsonEncode(m));
    } catch (_) {}
  }
}

/// The hearts I put on statuses, kept on the phone: still there after going back, whatever the next list from the server says.
class _StoryLiked {
  static final Map<String, int> _m = {};
  static bool _loaded = false;
  static String _k(String id) => '${BotApi.I.number} $id';

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final cut = DateTime.now().subtract(const Duration(hours: 48)).millisecondsSinceEpoch;
      (jsonDecode((await SharedPreferences.getInstance()).getString('storyLiked') ?? '{}') as Map).forEach((k, v) {
        if (v is num && v > cut) _m.putIfAbsent('$k', () => v.toInt());
      });
    } catch (_) {}
    _loaded = true;
  }

  static bool has(String id) => _m.containsKey(_k(id));

  /// The same as [set], written only when it is something new.
  static void keep(String id, bool on) {
    if (_loaded && has(id) != on) set(id, on).ignore();
  }

  static Future<void> set(String id, bool on) async {
    await load();
    on ? _m[_k(id)] = DateTime.now().millisecondsSinceEpoch : _m.remove(_k(id));
    try {
      await (await SharedPreferences.getInstance()).setString('storyLiked', jsonEncode(_m));
    } catch (_) {}
  }
}

/// The ring around a photo, when this contact has a status from the last 24 hours ([at] = the newest): green, and grey once it was watched.
class _StoryRing extends StatelessWidget {
  final int at;
  final String jid;
  final double pad, width;
  final Widget child;
  const _StoryRing({required this.at, required this.jid, required this.child, this.pad = 1.8, this.width = 2.2});
  @override
  Widget build(BuildContext context) => at <= 0
      ? child
      : ValueListenableBuilder<int>(
          valueListenable: _StorySeen.tick,
          builder: (_, __, ___) => Container(
            padding: EdgeInsets.all(pad),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _StorySeen.of(jid) >= at ? VC.chevron : VC.green, width: width),
            ),
            child: child,
          ),
        );
}

/// When the newest status of a chat came (0 = none). A server that is not updated yet only says that there is one.
int _storyAtOf(Map m) => ((m['storyAt'] as num?) ?? (m['story'] == true ? DateTime.now().millisecondsSinceEpoch : 0)).toInt();

/// "New contact", like in WhatsApp: first name, last name, the number, and whether it goes into the phone too. Null = not saved.
Future<String?> _saveContact(BuildContext c, String jid, String shown, {bool saved = false}) => showModalBottomSheet<String>(
      context: c,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ContactForm(jid: jid, shown: shown, saved: saved),
    );

Future<String?> saveContactSheet(BuildContext c, String jid, String shown, {bool saved = false}) => _saveContact(c, jid, shown, saved: saved);

class _ContactForm extends StatefulWidget {
  const _ContactForm({required this.jid, required this.shown, required this.saved});
  final String jid, shown;
  final bool saved;
  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  late final TextEditingController _first, _last;
  bool _phone = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // not saved: what they call themselves in WhatsApp ("+94... ~Kasun"), as a start
    final at = widget.shown.indexOf('~');
    final n = (widget.saved ? widget.shown : (at >= 0 ? widget.shown.substring(at + 1) : '')).trim(), cut = n.indexOf(' ');
    _first = TextEditingController(text: cut > 0 ? n.substring(0, cut) : n);
    _last = TextEditingController(text: cut > 0 ? n.substring(cut + 1).trim() : '');
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_first.text.trim().isEmpty) {
      setState(() => _error = tx('Type a name first.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = await BotApi.I.saveContact(widget.jid, _first.text.trim(), _last.text.trim(), _phone);
      if (!mounted) return;
      _toast(context, tx('Contact saved'));
      Navigator.pop(context, name);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _err(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final number = widget.jid.endsWith('@s.whatsapp.net') ? '+${widget.jid.split('@').first.split(':').first}' : '';
    InputDecoration deco(String label, IconData icon) => InputDecoration(labelText: label, prefixIcon: Icon(icon), counterText: '');
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.saved ? tx('Edit contact') : tx('New contact'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            TextField(controller: _first, autofocus: true, maxLength: 40, enabled: !_busy, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next, decoration: deco(tx('First name'), Icons.person_outline_rounded)),
            const SizedBox(height: 10),
            TextField(controller: _last, maxLength: 40, enabled: !_busy, textCapitalization: TextCapitalization.words, onSubmitted: (_) => _save(), decoration: deco(tx('Last name'), Icons.badge_outlined)),
            if (number.isNotEmpty) ...[
              const SizedBox(height: 10),
              ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 12), leading: Icon(Icons.phone_outlined, color: VC.sub), title: Text(number), subtitle: Text(tx('Phone number'), style: TextStyle(color: VC.sub, fontSize: 12.5))),
            ],
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              value: _phone,
              activeColor: VC.green,
              onChanged: _busy ? null : (v) => setState(() => _phone = v),
              title: Text(tx('Sync contact to phone')),
              subtitle: Text(tx('Also saved in the contacts of the phone your WhatsApp is on.'), style: TextStyle(color: VC.sub, fontSize: 12.5)),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: Text(_error!, style: TextStyle(color: VC.red))),
            const SizedBox(height: 10),
            GreenButton(tx('Save'), busy: _busy, onPressed: _save),
          ]),
        ),
      ),
    );
  }
}

/// Loads a list from the bot, with pull-to-refresh, loading, error and empty states.
class _ListPage extends StatefulWidget {
  final String title;
  final Future<List<Map>> Function() load;
  final Widget Function(BuildContext, Map, VoidCallback reload) item;
  final String empty;
  final List<Widget> Function(BuildContext, VoidCallback reload)? header;
  final Duration? autoRefresh;
  final bool embedded; // inside another page's tab: no app bar of its own
  final Future<List<Map>> Function()? follow; // the server holds this request until something changes: asked again right away
  final List<Map>? Function()? cached; // what was shown last time: on the screen at once, the new list comes a moment later
  final List<Widget> Function(BuildContext, List<Map> all)? top; // e.g. filter chips (sees every item)
  final List<Map> Function(List<Map> all)? view; // which items to show
  final Widget Function(BuildContext)? head; // a sliver on top that takes the place of the app bar
  const _ListPage({required this.title, required this.load, required this.item, required this.empty, this.header, this.autoRefresh, this.embedded = false, this.follow, this.cached, this.top, this.view, this.head});
  @override
  State<_ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<_ListPage> {
  List<Map>? _items;
  String? _error;
  bool _needPro = false;
  Timer? _t;

  int _run = 0;
  void _wake() {
    if (widget.follow != null) {
      _loop(true);
    } else {
      _reload(quiet: true);
    }
  }

  @override
  void initState() {
    super.initState();
    Wake.tick.addListener(_wake);
    _items = widget.cached?.call();
    _reload();
    if (widget.follow != null) {
      _loop();
    } else if (widget.autoRefresh != null) {
      _t = Timer.periodic(widget.autoRefresh!, (_) {
        final st = WidgetsBinding.instance.lifecycleState;
        if (st == null || st == AppLifecycleState.resumed) _reload(quiet: true); // nothing to refresh while the app is hidden
      });
    }
  }

  Future<void> _loop([bool now = false]) async {
    final run = ++_run; // a newer one takes the place of the one that still waits
    while (mounted) {
      if (!now) await Future<void>.delayed(const Duration(milliseconds: 500));
      now = false;
      if (!mounted || run != _run) return;
      final st = WidgetsBinding.instance.lifecycleState;
      if (st != null && st != AppLifecycleState.resumed) continue;
      final took = Stopwatch()..start();
      await _reload(quiet: true, follow: _items != null, run: run);
      if (run != _run) return;
      // not held (off screen, an older server, or a failure): do not ask again and again
      if (took.elapsedMilliseconds < 1500 && mounted) await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  @override
  void dispose() {
    Wake.tick.removeListener(_wake);
    _t?.cancel();
    super.dispose();
  }

  Future<void> _reload({bool quiet = false, bool follow = false, int? run}) async {
    if (!quiet && (_error != null || _needPro)) setState(() { _error = null; _needPro = false; });
    try {
      final l = await (follow ? widget.follow! : widget.load)();
      if (run != null && run != _run) return; // an old answer
      if (mounted && (!identical(l, _items) || _error != null)) {
        setState(() {
          _items = l;
          _error = null;
          _needPro = false;
        });
      }
    } catch (e) {
      final noPro = e is BotError && e.code == 'need_pro';
      if (mounted && (!quiet || noPro)) {
        setState(() {
          _error = _err(e);
          _needPro = noPro;
          if (noPro) _items = null; // Pro ended while the list was open: nothing stays readable
        });
      }
    }
  }

  Widget _bad(BuildContext context) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      IconBubble(_needPro ? Icons.workspace_premium_rounded : Icons.cloud_off_rounded, size: 56),
                      // without Pro only the button stands here
                      if (!_needPro) ...[const SizedBox(height: 12), Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))],
                      SizedBox(height: _needPro ? 18 : 14),
                      _needPro
                          ? GreenButton(tr('upgradeToPro'),
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen())))
                          : OutlinedButton(onPressed: _reload, child: Text(tr('retry'))),
                    ]),
                  ),
                );

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.transparent,
          appBar: widget.embedded || (widget.head != null && _items != null) ? null : AppBar(title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
          body: widget.embedded && widget.head != null && _items == null
              // the name with the arrow stays on top while the chats load, and when they cannot
              ? CustomScrollView(slivers: [
                  widget.head!(context),
                  SliverFillRemaining(hasScrollBody: false, child: Padding(padding: EdgeInsets.only(bottom: PillNav.space(context)), child: _error == null ? Center(child: CircularProgressIndicator(color: VC.green)) : _bad(context))),
                ])
              : _error != null && _items == null
              ? _bad(context)
              : _items == null
                  ? Center(child: CircularProgressIndicator(color: VC.green))
                  : RefreshIndicator(
                      color: VC.green,
                      onRefresh: _reload,
                      child: Builder(builder: (context) {
                        final shown = widget.view?.call(_items!) ?? _items!;
                        final above = [...?widget.header?.call(context, _reload), ...?widget.top?.call(context, _items!)];
                        // only the rows on the screen are built: hundreds of chats open as fast as ten
                        return CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          slivers: [
                            if (widget.head != null) widget.head!(context),
                            SliverPadding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 0), sliver: SliverList.list(children: above)),
                            if (shown.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 80),
                                  child: Column(children: [
                                    const IconBubble(Icons.inbox_rounded, size: 56),
                                    const SizedBox(height: 12),
                                    Text(widget.empty, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                                  ]),
                                ),
                              )
                            else
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(10, 0, 10, widget.embedded ? PillNav.space(context) + 14 : 24),
                                sliver: SliverList.separated(
                                  itemCount: shown.length,
                                  separatorBuilder: (_, __) => Divider(height: .6, thickness: .6, indent: 76, color: VC.rowLine),
                                  itemBuilder: (context, i) => widget.item(context, shown[i], _reload),
                                ),
                              ),
                          ],
                        );
                      }),
                    ),
        ),
      );
}

Widget _row({required Widget lead, required String title, String sub = '', Color? subColor, Widget? subLead, VoidCallback? onLongPress, String trail = '', Widget? trailing, VoidCallback? onTap, int badge = 0}) =>
    InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          lead,
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 2),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (subLead != null) Padding(padding: const EdgeInsets.only(right: 3), child: subLead),
                  Expanded(child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: subColor ?? VC.sub))),
                ]),
              ],
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (trail.isNotEmpty) Text(trail, textAlign: TextAlign.end, style: TextStyle(height: trail.contains('\n') ? 1.3 : null, fontSize: 13.5, color: badge > 0 ? VC.green : VC.sub)),
            if (badge > 0)
              Container(
                margin: const EdgeInsets.only(top: 4),
                child: CountDot(badge, size: 21),
              ),
            if (trailing != null) trailing,
          ]),
        ]),
      ),
    );

/// The ticks of one of our own messages: one = sent, two = delivered, two blue = read.
Widget _ticks(Object? st, Color grey, {double size = 15}) {
  final n = (st as num?) ?? 0;
  if (n < 0) return Icon(Icons.error_outline_rounded, size: size, color: VC.red); // not sent: a tap tries again
  return Icon(n == 0 ? Icons.schedule_rounded : n >= 3 ? Icons.done_all_rounded : Icons.done_rounded, size: size, color: n >= 4 ? const Color(0xFF53BDEB) : grey);
}

/// Copies [text]. Used by every list where a message can be held.
void _copyText(BuildContext c, String text) {
  if (text.trim().isEmpty) return;
  Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.selectionClick();
  _toast(c, tx('Copied'));
}

const _kindIcon = {
  'image': Icons.photo_rounded,
  'video': Icons.videocam_rounded,
  'audio': Icons.mic_rounded,
  'sticker': Icons.emoji_emotions_rounded,
  'document': Icons.description_rounded,
  'text': Icons.notes_rounded,
};

/// The server's own answer about Pro; older servers did not send it.
bool _proIn(Map s, Map plan) =>
    s['pro'] is bool ? s['pro'] as bool : (plan['active'] == true && plan['tier'] != null);

// ======================= The tools on Home =======================
/// The tools of WhatsApp as icons. [lead] stands in front of them.
class ToolsGrid extends StatefulWidget {
  final List<ToolIcon> lead;
  const ToolsGrid({super.key, this.lead = const []});
  @override
  State<ToolsGrid> createState() => _ToolsGridState();
}

class _ToolsGridState extends State<ToolsGrid> {
  static Set<String> _off = {'voice'}; // not shown until the server says it is on
  static Set<String> _free = {}; // tools the Local Team freed for this number specifically, Pro or not
  // Which tool keys need Pro right now, for every user — set by the Local Team admin (Bot tools page),
  // not hardcoded here. Starts at "everything except Reports" (the old default) until the real,
  // server-set list loads, so a slow/failed network call never silently unlocks everything.
  // Pro belongs to the WhatsApp number only (not the email account). Starts from the last known answer so a
  // slow/failed network call never flashes the wrong state.
  bool _isPro = BotApi.I.proCached;

  bool _locked(String key, bool pro) => pro && !_isPro && !_free.contains(key) && !BotApi.I.feats.contains(key);

  @override
  void initState() {
    super.initState();
    _loadOff();
    // Pro taken away (or given) in Shamar while this page is open: the locks follow by themselves
    _t = Timer.periodic(const Duration(seconds: 20), (_) {
      if (activeTab.value == 'home' && (ModalRoute.of(context)?.isCurrent ?? true)) _loadOff();
    });
  }

  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _loadOff() async {
    // the cached account tier can be stale (e.g. the Local Team just gave Pro from the admin panel)
    try {
      await AccountApi.I.refreshMe();
    } catch (_) {}
    try {
      final s = await BotApi.I.status();
      final plan = (s['plan'] as Map?) ?? {};
      if (mounted) {
        setState(() {
          _off = ((s['toolsOff'] as List?) ?? []).map((e) => e.toString()).toSet();
          _free = ((s['freeTools'] as List?) ?? []).map((e) => e.toString()).toSet();
          if (s['proTools'] != null) proTools = ((s['proTools'] as List?) ?? []).map((e) => e.toString()).toSet();
          _isPro = _proIn(s, plan);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isPro = BotApi.I.proCached);
    }
  }

  Future<void> _open(String key, Widget page, {bool pro = false}) async {
    if (_off.contains(key)) {
      _toast(context, tr('toolOffAdmin'));
      return;
    }
    if (_locked(key, pro)) {
      final on = await showLocked(context, key);
      if (!mounted) return;
      await _loadOff();
      // a package with this tool was just bought: carry on to it
      if (on && mounted && !_locked(key, pro)) return _open(key, page, pro: pro);
      return;
    }
    // Pro tools re-check the live plan themselves, so no route can show one to a non-Pro user
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => pro ? _ProGate(toolKey: key, child: page) : page));
    if (mounted) _loadOff();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        // Pro or free is set for each key in Shamar (Bot tools), never here: see proTools
        final tools = <(String, IconData, Color, String, Widget)>[
                ('chats', Icons.delete_rounded, const Color(0xFFF0504F), tx('Deleted'), const DeletedPage()),
                ('chats', Icons.visibility_rounded, const Color(0xFF1F95E8), tr('tViewOnce'), const ViewOncePage()),
                ('statuses', Icons.donut_large_rounded, const Color(0xFF2BA99A), tr('tStatuses'), const StatusesPage()),
                ('schedule', Icons.schedule_send_rounded, const Color(0xFFF59B23), tx('Schedule'), const RepliesPage(part: 'schedule')),
                ('bulk', Icons.campaign_rounded, const Color(0xFF4D7FF0), tx('Bulk'), const BulkPage()),
                ('chatvideo', Icons.movie_filter_rounded, const Color(0xFFE83E74), tx('Chat video'), const ChatVideoPage()),
                ('locked', Icons.lock_rounded, const Color(0xFF7C5FE6), tx('Lock chats'), const ChatsPage(locked: true)),
                ('calls', Icons.call_rounded, const Color(0xFF22B84A), tr('tCalls'), const CallsPage()),
                ('spy', Icons.enhanced_encryption_rounded, const Color(0xFF5B6378), tx('Secret'), const SecretPage()),
                ('stego', Icons.image_search_rounded, const Color(0xFF5E5CE6), tx('Hidden photo'), const StegoPage()),
                ('boom', Icons.local_fire_department_rounded, const Color(0xFFF0504F), tx('Boom'), const BoomPage()),
                ('password', Icons.key_rounded, const Color(0xFFF59B23), tx('Password'), const PasswordPage()),
                ('prank', Icons.terminal_rounded, const Color(0xFF111114), tx('Prank'), const PrankPage()),
                ('replies', Icons.do_not_disturb_on_rounded, const Color(0xFF5E5CE6), tx('Busy mode'), const RepliesPage()),
                ('statuses', Icons.auto_delete_outlined, const Color(0xFFFF6B5E), tx('Deleted statuses'), const DeletedStatusesPage()),
                ('chats', Icons.auto_delete_rounded, const Color(0xFFBF5AF2), tx('Deleted for me'), const DeletedForMePage()),
                ('lastseen', Icons.access_time_rounded, const Color(0xFF7C808C), tr('tLastSeen'), const LastSeenPage()),
                ('report', Icons.insights_rounded, const Color(0xFFAF52DE), tr('tReport'), const ReportPage()),
                ('blocked', Icons.block_rounded, const Color(0xFF8E8E93), tr('tBlocked'), const BlockedPage()),
                ('numcheck', Icons.travel_explore_rounded, const Color(0xFF007AFF), tr('tNumCheck'), const NumberCheckerScreen()),
                ('vcall', Icons.video_call_rounded, const Color(0xFF22B84A), tx('Video call'), const VideoCallPage()),
                if (!_off.contains('voice')) ('voice', Icons.record_voice_over_rounded, const Color(0xFF5E5CE6), tx('Voice changer'), const VoicePage()),
                // iOS gives no app the sound of a call, so this tool cannot exist on an iPhone
                if (!isIos) ('callrec', Icons.mic_rounded, const Color(0xFFFF453A), tr('tCallRec'), const CallRecorderScreen()),
                ('soundsticker', Icons.volume_up_rounded, const Color(0xFFFF2D55), tx('Sound sticker'), const SoundStickerPage()),
              ];
        return IconGrid([
          ...widget.lead,
          for (final t in tools)
            ToolIcon(t.$4, t.$2, t.$3, () => _open(t.$1, t.$5, pro: proTools.contains(t.$1)), locked: _locked(t.$1, proTools.contains(t.$1)), off: _off.contains(t.$1)),
        ]);
      });
}

/// Wraps a Pro tool page: asks the server for the live plan + admin Pro list before showing it.
/// Non-Pro users see a locked screen (never the tool), tools the admin made free open for everyone.
class _ProGate extends StatefulWidget {
  final String toolKey;
  final Widget child;
  const _ProGate({required this.toolKey, required this.child});
  @override
  State<_ProGate> createState() => _ProGateState();
}

class _ProGateState extends State<_ProGate> {
  bool? _ok; // null = checking

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    var pro = BotApi.I.proCached;
    var needsPro = true;
    var free = false;
    try {
      await AccountApi.I.refreshMe();
    } catch (_) {}
    try {
      final s = await BotApi.I.status();
      final plan = (s['plan'] as Map?) ?? {};
      pro = _proIn(s, plan);
      if (s['proTools'] != null) needsPro = ((s['proTools'] as List?) ?? []).map((e) => e.toString()).contains(widget.toolKey);
      free = ((s['freeTools'] as List?) ?? []).map((e) => e.toString()).contains(widget.toolKey);
    } catch (_) {}
    if (mounted) setState(() => _ok = pro || free || !needsPro || BotApi.I.feats.contains(widget.toolKey));
  }

  @override
  Widget build(BuildContext context) {
    if (_ok == true) return widget.child;
    return Scaffold(
      appBar: AppBar(),
      body: _ok == null
          ? Center(child: CircularProgressIndicator(color: VC.green))
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lock_rounded, size: 56, color: VC.sub),
                  const SizedBox(height: 14),
                  const Text('PRO', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BuyScreen(feature: widget.toolKey)));
                      if (mounted) {
                        setState(() => _ok = null);
                        _check();
                      }
                    },
                    child: Text(tr('buyPlan')),
                  ),
                ]),
              ),
            ),
    );
  }
}

// ======================= Chats =======================
/// Starred chats, kept on this phone (long-press a chat to star it). [key] keeps WhatsApp and Telegram apart.
class ChatFavs {
  static Future<Set<String>> load(String key) async => ((await SharedPreferences.getInstance()).getStringList(key) ?? const <String>[]).toSet();
  static Future<void> save(String key, Set<String> v) async => (await SharedPreferences.getInstance()).setStringList(key, v.toList());
}

/// WhatsApp-style filter chips: All / Unread / Favourites / Groups (counts shown for the last three).
class ChatFilterBar extends StatelessWidget {
  final int selected;
  final List<int> counts; // same order as [labels]; index 0 (All) is never shown with a count
  final ValueChanged<int> onSelect;
  const ChatFilterBar({super.key, required this.selected, required this.counts, required this.onSelect});
  static const labels = ['All', 'Unread', 'Favourites', 'Groups'];
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: labels.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final on = i == selected;
            final n = i < counts.length ? counts[i] : 0;
            return GestureDetector(
              onTap: () => onSelect(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? VC.green : VC.soft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(i > 0 && n > 0 ? '${tx(labels[i])}  $n' : tx(labels[i]),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: on ? VC.on : VC.text)),
              ),
            );
          },
        ),
      );
}

/// Asks first, then leaves the group on WhatsApp itself. True when it was left.
Future<bool> _leaveGroup(BuildContext c, String jid, String name) async {
  final ok = await showDialog<bool>(
    context: c,
    builder: (d) => AlertDialog(
      title: Text(tx('Leave group')),
      content: Text('$name\n\n${tx('You will leave this group in WhatsApp too. To come back, someone has to add you again.')}'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(d, true), child: Text(tx('Leave group'))),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await BotApi.I.leaveGroup(jid);
    return true;
  } catch (e) {
    if (c.mounted) _toast(c, _err(e));
    return false;
  }
}

class ChatsPage extends StatefulWidget {
  final bool locked;
  final bool archived; // the Archived folder
  final bool embedded; // it is the Chats tab itself
  final Widget? title; // the name with the arrow on the Chats tab
  const ChatsPage({super.key, this.locked = false, this.archived = false, this.embedded = false, this.title});

  /// Unread messages of all chats, for the numbers on Home and in the menu.
  static final unread = ValueNotifier<int>(0);
  static Future<void> count() async {
    if (!BotApi.I.linked) {
      unread.value = 0;
      return;
    }
    try {
      _tell(await _Again.list('/api/chats', 'chats', const {'locked': '0', 'archived': '0'}));
    } catch (_) {}
  }

  /// Up to which message a chat was read on this phone: number + chat -> the time of that message.
  static final Map<String, int> _readTo = {};

  /// The chat is on the screen with its newest message (from [at]): its count is gone at once in every list, and a list the
  /// server made a moment before does not bring it back.
  static void read(String jid, int at) {
    final k = '${BotApi.I.number} $jid';
    if (at > (_readTo[k] ?? 0)) _readTo[k] = at;
    var any = false;
    for (final e in _Again._last.entries) {
      if (e.key.startsWith('${BotApi.I.number} ') && e.key.contains(' /api/chats ')) any = clean(e.value.$2) || any;
    }
    if (!any) return;
    final l = lastList;
    if (l != null) unread.value = l.fold(0, (a, m) => a + ((m['unread'] as num?) ?? 0).toInt());
    fresh.value++;
  }

  /// Takes the count off the chats that were read here and have nothing newer. true = one was changed.
  static bool clean(List<Map> l) {
    var any = false;
    for (final m in l) {
      if (((m['unread'] as num?) ?? 0) > 0 && ((m['at'] as num?) ?? 0) <= (_readTo['${BotApi.I.number} ${m['jid']}'] ?? 0)) {
        m['unread'] = 0;
        any = true;
      }
    }
    return any;
  }

  /// The chats as they are now, for a page where one is picked.
  static Future<List<Map>> list() => _Again.list('/api/chats', 'chats', const {'locked': '0', 'archived': '0'});
  static List<Map>? get lastList => _Again.last('/api/chats', const {'locked': '0', 'archived': '0'});
  static Widget face(Map m, double size) => _Avatar(m['name'].toString(), size: size, group: m['group'] == true, jid: m['jid']?.toString());

  /// Goes up when the list of chats has changed.
  static final fresh = ValueNotifier<int>(0);
  static List<Map>? _told;
  static void _tell(List<Map> l) {
    unread.value = l.fold(0, (a, m) => a + ((m['unread'] as num?) ?? 0).toInt());
    if (identical(l, _told)) return;
    _told = l;
    fresh.value++;
  }

  /// The name of a chat, for a page that only knows its id (a tap on a notification).
  static String nameOf(String jid) {
    for (final m in lastList ?? const <Map>[]) {
      if (m['jid'] == jid) return m['name'].toString();
    }
    return jid.endsWith('@s.whatsapp.net') ? '+${jid.split('@').first}' : 'WhatsApp';
  }

  /// "5m", "yesterday": when the last message came.
  static String ago(BuildContext c, Map m) => _ago(c, ((m['at'] as num?) ?? 0).toInt());
  @override
  State<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<ChatsPage> {
  static final Set<String> _shutOff = {};
  static const _favKey = 'favChatsWa';
  int _f = 0;
  Set<String> _favs = {};
  List<Map> _stories = const [];
  Timer? _storyT;

  @override
  void initState() {
    super.initState();
    ChatFavs.load(_favKey).then((v) {
      if (mounted) setState(() => _favs = v);
    });
    if (!widget.locked && !widget.archived) {
      _loadStories();
      _storyT = Timer.periodic(const Duration(seconds: 20), (_) {
        final st = WidgetsBinding.instance.lifecycleState;
        if (st == null || st == AppLifecycleState.resumed) _loadStories();
      });
    }
    Drafts.load();
    Drafts.tick.addListener(_draftSoon);
    _StorySeen.tick.addListener(_seenChanged);
    ChatsPage.fresh.addListener(_seenChanged);
  }

  @override
  void dispose() {
    _storyT?.cancel();
    Drafts.tick.removeListener(_draftSoon);
    _StorySeen.tick.removeListener(_seenChanged);
    ChatsPage.fresh.removeListener(_seenChanged);
    super.dispose();
  }

  void _seenChanged() {
    if (mounted) setState(() {});
  }

  // a draft is also written while a chat closes, in the middle of a frame
  void _draftSoon() => scheduleMicrotask(_seenChanged);

  bool _canPost = false; // the Statuses tool is open

  Future<void> _loadStories() async {
    try {
      final l = await _Again.list('/api/statuses', 'statuses');
      if (!mounted || (_canPost && identical(l, _stories))) return;
      setState(() {
        _stories = l;
        _canPost = true;
      });
      // the first picture of the newest few is made ready
      final from = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
      int at(Map m) => ((m['at'] as num?) ?? 0).toInt();
      final first = <String, Map>{};
      for (final m in l) {
        final j = m['jid'].toString();
        if (m['me'] == true || m['del'] != null || at(m) <= from || at(m) <= _StorySeen.of(j)) continue;
        if (first[j] == null || at(m) < at(first[j]!)) first[j] = m;
      }
      for (final m in first.values.take(5)) {
        if (m['kind'] == 'image') _StoryStore.get(m['id'].toString()).ignore();
      }
    } catch (_) {
      // the Statuses tool is off or not in the package: no row
    }
  }

  /// The circles on top of the chats: mine first, then new ones, then the watched ones.
  List<StripItem> _strip(BuildContext c) {
    final from = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
    int at(Map m) => ((m['at'] as num?) ?? 0).toInt();
    final groups = StatusesPage._group(_stories.where((m) => m['del'] == null && at(m) > from).toList());
    bool seen(Map g) => _StorySeen.of(g['jid'].toString()) >= at(g);
    final others = groups.where((g) => g['me'] != true).toList()..sort((a, b) => seen(a) == seen(b) ? at(b).compareTo(at(a)) : (seen(a) ? 1 : -1));
    StripItem item(Map g) {
      final mine = g['me'] == true;
      final items = (g['items'] as List).cast<Map>();
      final got = mine ? 0 : _StorySeen.of(g['jid'].toString());
      return StripItem(
        name: mine ? tx('My status') : g['name'].toString(),
        seen: [for (final x in items.reversed) !mine && at(x) <= got],
        face: (size) => _Avatar(g['name'].toString(), size: size, jid: g['jid']?.toString()),
        add: mine,
        onAdd: mine ? () => _addStatus(c) : null,
        onTap: () => mine ? _openStories(c, tx('My status'), items) : _playStories(c, g['jid'].toString(), g['name'].toString()),
      );
    }

    final mine = groups.where((g) => g['me'] == true).toList();
    return [
      for (final g in mine) item(g),
      // nothing up yet: the circle is there all the same, to post the first one
      if (mine.isEmpty && _canPost)
        StripItem(name: tx('My status'), seen: const [], add: true, face: (size) => _Avatar(tx('My status'), size: size), onTap: () => _addStatus(c)),
      for (final g in others) item(g),
    ];
  }

  Future<void> _addStatus(BuildContext c) async {
    final kind = await showStatusSheet(c);
    if (kind == null || !c.mounted) return;
    final body = <String, dynamic>{'kind': kind};
    if (kind == 'text') {
      final t = await _askStatusText(c, tx('Text status'));
      if (t == null || t.trim().isEmpty) return;
      body['text'] = t.trim();
    } else {
      final picker = ImagePicker();
      final x = kind == 'video'
          ? await picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60))
          : await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 82);
      if (x == null || !c.mounted) return;
      final bytes = await x.readAsBytes();
      if (!c.mounted) return;
      if (bytes.length > 6500000) return _toast(c, tx('That video is too big.'));
      final cap = await _askStatusText(c, tx('Add a caption'));
      if (cap == null) return;
      body['data'] = base64Encode(bytes);
      body['caption'] = cap.trim();
    }
    if (!c.mounted) return;
    _toast(c, tx('Posting…'));
    try {
      final r = await BotApi.I.api('/api/status/post', body: body);
      if (!c.mounted) return;
      _toast(c, tx('Sent to {n} contacts').replaceAll('{n}', '${r['sent'] ?? 0}'));
      Future.delayed(const Duration(seconds: 3), _loadStories);
    } catch (e) {
      if (c.mounted) _toast(c, e is BotError ? e.message : tx('Something went wrong. Please try again.'));
    }
  }

  Map<String, String> get _q => {'locked': widget.locked ? '1' : '0', 'archived': widget.archived ? '1' : '0'};

  bool _fav(Map m) => _favs.contains(m['jid'].toString());

  String _draftOf(Map m) => Drafts.of(BotApi.I.number, '${m['jid']}').replaceAll('\n', ' ');

  String _typingOf(Map m) => switch ((m['typing'] ?? '').toString()) {
        'composing' => tx('typing…'),
        'recording' => tx('recording audio…'),
        _ => '',
      };

  Future<void> _toggleFav(Map m) async {
    final j = m['jid'].toString();
    setState(() => _favs.contains(j) ? _favs.remove(j) : _favs.add(j));
    await ChatFavs.save(_favKey, _favs);
    if (mounted) _toast(context, _favs.contains(j) ? tx('Added to favourites') : tx('Removed from favourites'));
  }

  /// Long-press a chat: favourite it, delete it, or clear every chat (like WhatsApp's chat-list menu).
  void _chatMenu(BuildContext c, Map m, VoidCallback reload) {
    final fav = _fav(m);
    showModalBottomSheet<void>(
      context: c,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(fav ? Icons.star_rounded : Icons.star_border_rounded, color: fav ? const Color(0xFFFFB300) : null),
            title: Text(fav ? tx('Remove from favourites') : tx('Add to favourites')),
            onTap: () { Navigator.pop(sheet); _toggleFav(m); },
          ),
          if (m['saved'] == false)
            ListTile(
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: Text(tx('Add to contacts')),
              onTap: () async {
                Navigator.pop(sheet);
                if (await _saveContact(c, m['jid'].toString(), m['name'].toString()) != null) reload();
              },
            ),
          ListTile(
            leading: Icon(m['archived'] == true ? Icons.unarchive_outlined : Icons.archive_outlined),
            title: Text(m['archived'] == true ? tx('Unarchive') : tx('Archive')),
            onTap: () { Navigator.pop(sheet); _archive(m, m['archived'] != true, reload); },
          ),
          ListTile(
            leading: Icon(m['muted'] == true ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
            title: Text(m['muted'] == true ? tx('Unmute') : tx('Mute')),
            onTap: () { Navigator.pop(sheet); _mute(c, m, reload); },
          ),
          if (m['group'] == true)
            ListTile(
              leading: Icon(Icons.logout_rounded, color: VC.red),
              title: Text(tx('Leave group'), style: TextStyle(color: VC.red)),
              onTap: () async {
                Navigator.pop(sheet);
                if (await _leaveGroup(c, m['jid'].toString(), m['name'].toString())) reload();
              },
            ),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: VC.red),
            title: Text(tx('Delete chat'), style: TextStyle(color: VC.red)),
            onTap: () { Navigator.pop(sheet); _deleteChat(c, m, reload); },
          ),
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined),
            title: Text(tx('Delete all chats')),
            onTap: () { Navigator.pop(sheet); _clearAll(c, reload); },
          ),
        ]),
      ),
    );
  }

  /// Like in WhatsApp: for 8 hours, a week or always. WhatsApp itself is told too.
  Future<void> _mute(BuildContext c, Map m, VoidCallback reload) async {
    final h = m['muted'] == true
        ? 0
        : await showDialog<int>(
            context: c,
            builder: (d) => SimpleDialog(title: Text(tx('Mute')), children: [
              for (final (v, t) in [(8, tx('8 hours')), (168, tx('1 week')), (-1, tx('Always'))])
                SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14), onPressed: () => Navigator.pop(d, v), child: Text(t, style: const TextStyle(fontSize: 17))),
            ]),
          );
    if (h == null) return;
    try {
      await BotApi.I.muteChat(m['jid'].toString(), h);
      reload();
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _deleteChat(BuildContext c, Map m, VoidCallback reload) async {
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(tx('Delete chat')),
        content: Text(tx('Remove this chat from the list? A new message will start it again.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(d, true), child: Text(tx('Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await BotApi.I.removeChat(m['jid'].toString());
      Drafts.set(BotApi.I.number, m['jid'].toString(), '');
      ChatKeep.drop(BotApi.I.number, m['jid'].toString());
      reload();
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _archive(Map m, bool on, VoidCallback reload) async {
    try {
      final r = await BotApi.I.archiveChat(m['jid'].toString(), on);
      reload();
      if (mounted) _toast(context, r['synced'] == false ? tx('Changed here, but WhatsApp could not be updated.') : on ? tx('Chat archived') : tx('Chat unarchived'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _clearAll(BuildContext c, VoidCallback reload) async {
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(tx('Delete all chats')),
        content: Text(tx('Remove every chat from the list? Locked chats stay. New messages will start chats again.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(d, true), child: Text(tx('Delete all'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await BotApi.I.clearChats();
      ChatKeep.drop(BotApi.I.number);
      reload();
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => _ListPage(
        embedded: widget.embedded,
        title: widget.archived ? tx('Archived') : widget.locked ? tr('tLocked') : tr('tChats'),
        head: widget.locked || widget.archived
            ? null
            : (c) => SliverPersistentHeader(
                  pinned: true,
                  delegate: StatusHeader(
                    top: MediaQuery.paddingOf(c).top,
                    big: widget.embedded,
                    back: !widget.embedded,
                    color: VC.bg,
                    text: VC.text,
                    ringOld: VC.dark ? const Color(0xFF6B7C85) : const Color(0xFFB6BEC3),
                    title: widget.title ?? Text(tr('tChats')),
                    actions: [
                      GlassRound(Icons.search_rounded, tx('Search'), () => Navigator.of(c).push(smoothRoute(const ChatSearchPage()))),
                      const SizedBox(width: 8),
                      if (widget.embedded) const AccountCircle('wa'),
                      const SizedBox(width: 10),
                    ],
                    items: _strip(c),
                  ),
                ),
        empty: tr('noItems'),
        cached: () => _Again.last('/api/chats', _q),
        load: () => _Again.list('/api/chats', 'chats', _q),
        follow: () {
          // only while this list is really on screen the server is asked to hold on, so "typing…" and new messages show at once
          final route = mounted ? ModalRoute.of(this.context) : null;
          final onScreen = route != null && route.isCurrent && (!route.isFirst || activeTab.value == 'chats');
          return _Again.list('/api/chats', 'chats', _q, onScreen ? 8 : 0, onScreen);
        },
        top: (c, all) => [
          // the Archived folder, shown only on the normal list (like WhatsApp)
          if (!widget.archived && !widget.locked)
            InkWell(
              onTap: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const ChatsPage(archived: true))),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                child: Row(children: [
                  Icon(Icons.archive_outlined, size: 22, color: VC.sub),
                  const SizedBox(width: 14),
                  Text(tx('Archived'), style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ChatFilterBar(
              selected: _f,
              onSelect: (i) => setState(() => _f = i),
              counts: [0, all.where((m) => ((m['unread'] as num?) ?? 0) > 0).length, all.where(_fav).length, all.where((m) => m['group'] == true).length],
            ),
          ),
        ],
        view: (all) {
          if (!widget.archived && !widget.locked) {
            scheduleMicrotask(() => ChatsPage._tell(all));
            ChatAhead.look(all);
          }
          // a chat that was locked is taken off this phone
          if (widget.locked) {
            for (final m in all) {
              if (_shutOff.add('${BotApi.I.number} ${m['jid']}')) ChatKeep.drop(BotApi.I.number, m['jid'].toString());
            }
          }
          // a chat with a draft stands on top, like in WhatsApp
          final l = Drafts.sort(all, BotApi.I.number, (m) => '${m['jid']}', (m) => ((m['at'] as num?) ?? 0).toInt()).where((m) => switch (_f) {
                1 => ((m['unread'] as num?) ?? 0) > 0,
                2 => _fav(m),
                3 => m['group'] == true,
                _ => true,
              }).toList();
          // starred chats stay on top (same order otherwise)
          return [...l.where(_fav), ...l.where((m) => !_fav(m))];
        },
        item: (c, m, reload) => GestureDetector(
          onLongPress: () => _chatMenu(c, m, reload),
          child: _row(
            lead: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // like in WhatsApp: a ring plays the status, a plain photo opens the profile
              onTap: _storyAtOf(m) > 0 ? () => _playStories(c, m['jid'].toString(), m['name'].toString()) : m['group'] == true ? null : () => _showProfile(c, m['jid'].toString(), m['name'].toString()),
              child: _StoryRing(at: _storyAtOf(m), jid: m['jid'].toString(), child: _Avatar(m['name'].toString(), size: _storyAtOf(m) > 0 ? 46 : 54, group: m['group'] == true, jid: m['jid']?.toString())),
            ),
            title: '${_fav(m) ? '★ ' : ''}${m['name']}',
            subLead: _typingOf(m).isEmpty && _draftOf(m).isNotEmpty ? Text(tx('Draft:'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: VC.green)) : _typingOf(m).isEmpty && m['fromMe'] == true && (m['last'] ?? '').toString().isNotEmpty ? _ticks(m['st'], VC.sub) : null,
            sub: _typingOf(m).isNotEmpty ? _typingOf(m) : _draftOf(m).isNotEmpty ? _draftOf(m) : (m['last'] ?? '').toString(),
            subColor: _typingOf(m).isNotEmpty ? VC.green : null,
            trail: _ago(c, math.max(((m['at'] as num?) ?? 0).toInt(), Drafts.at(BotApi.I.number, '${m['jid']}'))),
            badge: ((m['unread'] as num?) ?? 0).toInt(),
            onTap: () async {
              await Navigator.of(c).push(MaterialPageRoute(builder: (_) => ChatPage(jid: m['jid'].toString(), name: m['name'].toString(), locked: widget.locked)));
              reload();
            },
          ),
        ),
      );
}

/// Search like in WhatsApp: chats, contacts without a chat, and words in the messages.
class ChatSearchPage extends StatefulWidget {
  const ChatSearchPage({super.key});
  @override
  State<ChatSearchPage> createState() => _ChatSearchPageState();
}

class _ChatSearchPageState extends State<ChatSearchPage> {
  final _q = TextEditingController(), _focus = FocusNode();
  Timer? _t;
  List<Map> _all = _Again.last('/api/chats', const {'locked': '0', 'archived': '0'}) ?? const []; // searched right here, with every letter
  Map _r = const {}; // contacts and messages come from the server a moment later
  String _rFor = '';
  bool _busy = false;
  String? _error;
  int _part = 0; // All, Unread, Groups, Contacts, Messages
  int _tries = 0;
  String? _bad;

  @override
  void initState() {
    super.initState();
    _Again.list('/api/chats', 'chats', const {'locked': '0', 'archived': '0'}).then((l) {
      if (mounted) setState(() => _all = l);
    }, onError: (Object e) {
      if (mounted && _all.isEmpty) setState(() => _error = _err(e));
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _t?.cancel();
    _tries = 0;
    _bad = null;
    setState(() => _busy = v.trim().isNotEmpty);
    if (v.trim().isNotEmpty) _t = Timer(const Duration(milliseconds: 250), _find);
  }

  Future<void> _find() async {
    final q = _q.text;
    try {
      final r = await BotApi.I.api('/api/search', body: {'q': q}); // in the body: what is searched for is never in an address
      if (mounted && _q.text == q) {
        setState(() {
          _r = r;
          _rFor = q;
          _busy = false;
        });
      }
    } catch (e) {
      if (!mounted || _q.text != q) return;
      // right after another number was chosen its bot can still be starting: asked again, and what is wrong is said
      if (++_tries < 4) {
        _t = Timer(Duration(seconds: _tries * 2), _find);
      } else {
        setState(() {
          _busy = false; // the chats found on the phone stay
          _bad = _err(e);
        });
      }
    }
  }

  void _open(Map m, [String at = '']) {
    _focus.unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatPage(jid: m['jid'].toString(), name: m['name'].toString(), at: at)));
  }

  /// The words that were typed, in green.
  Widget _marked(String t, TextStyle style, {int lines = 1}) {
    final q = _q.text.trim().toLowerCase(), i = q.isEmpty ? -1 : t.toLowerCase().indexOf(q);
    if (i < 0 || i + q.length > t.length) return Text(t, maxLines: lines, overflow: TextOverflow.ellipsis, style: style);
    return Text.rich(
      TextSpan(children: [TextSpan(text: t.substring(0, i)), TextSpan(text: t.substring(i, i + q.length), style: TextStyle(color: VC.green, fontWeight: FontWeight.w700)), TextSpan(text: t.substring(i + q.length))]),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  bool _hit(Map m, String q) {
    if (m['name'].toString().toLowerCase().contains(q)) return true;
    final d = RegExp(r'^[+\d\s()-]+$').hasMatch(q) ? q.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '') : '';
    return d.length >= 3 && m['group'] != true && '${m['number'] ?? m['jid']}'.contains(d);
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase(), fresh = q.isNotEmpty && _rFor.isNotEmpty && q.startsWith(_rFor.trim().toLowerCase());
    List<Map> part(String k) => q.isEmpty || !fresh ? const [] : ((_r[k] as List?) ?? const []).cast<Map>();
    bool unread(Map m) => ((m['unread'] as num?) ?? 0) > 0;
    // the archived ones are not in the list on the phone: the server names them
    final here = {for (final m in _all) m['jid']}, all = q.isEmpty ? _all : [..._all, ...part('chats').where((m) => !here.contains(m['jid']))];
    final chats = _part > 2 ? const <Map>[] : all.where((m) => (q.isEmpty || _hit(m, q)) && (_part != 1 || unread(m)) && (_part != 2 || m['group'] == true)).take(q.isEmpty ? 40 : 60).toList();
    // while the next answer is on the way the old one is narrowed down here
    final contacts = _part == 0 || _part == 3 ? part('contacts').where((m) => _hit(m, q)).toList() : const <Map>[];
    final msgs = _part == 0 || _part == 4 ? part('messages').where((m) => m['text'].toString().toLowerCase().contains(q)).toList() : const <Map>[];
    // a whole number that is in no chat and no contact: one can still write to it
    final typed = RegExp(r'^[+\d\s()-]{9,20}$').hasMatch(q) ? phoneDigits(q) : '';
    final noChat = typed.isNotEmpty && !_busy && (_part == 0 || _part == 3) && ![...chats, ...contacts].any((m) => m['group'] != true && '${m['number'] ?? m['jid']}'.contains(typed));
    final nothing = chats.isEmpty && contacts.isEmpty && msgs.isEmpty && !noChat;
    Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(18, 14, 16, 4), child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: VC.sub)));
    final big = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: VC.text), small = TextStyle(fontSize: 13.5, color: VC.sub);
    Widget face(Map m) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: m['group'] == true || (m['jid'] ?? '').toString().isEmpty ? null : () => _showProfile(context, m['jid'].toString(), m['name'].toString()),
          child: _Avatar(m['name'].toString(), size: 48, group: m['group'] == true, jid: m['jid']?.toString()),
        );
    Widget row({Widget? lead, required Widget title, Widget? sub, String at = '', int n = 0, required VoidCallback onTap}) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(children: [
              if (lead != null) ...[lead, const SizedBox(width: 14)],
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, if (sub != null) ...[const SizedBox(height: 2), sub]])),
              if (at.isNotEmpty || n > 0) ...[
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(at, style: TextStyle(fontSize: 12, color: n > 0 ? VC.green : VC.sub)),
                  if (n > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 20),
                      decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(10)),
                      child: Text('$n', textAlign: TextAlign.center, style: TextStyle(color: VC.on, fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                ]),
              ],
            ]),
          ),
        );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          // nothing in this box may come or go while somebody types: a box that is made again loses the keyboard
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Container(
              height: 50,
              decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(26)),
              child: Row(children: [
                IconButton(tooltip: MaterialLocalizations.of(context).backButtonTooltip, icon: Icon(Icons.arrow_back_rounded, color: VC.sub), onPressed: () => Navigator.of(context).pop()),
                Expanded(
                  child: TextField(
                    controller: _q,
                    focusNode: _focus,
                    autofocus: true,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    onChanged: _typed,
                    style: TextStyle(fontSize: 16.5, color: VC.text),
                    decoration: InputDecoration(hintText: tx('Search'), hintStyle: TextStyle(color: VC.sub), border: InputBorder.none, isDense: true),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Stack(alignment: Alignment.center, children: [
                    if (_busy) SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)),
                    if (_q.text.isNotEmpty)
                      IconButton(
                        tooltip: tx('Close'),
                        icon: Icon(Icons.close_rounded, size: 20, color: VC.sub),
                        onPressed: () {
                          _q.clear();
                          _typed('');
                          _focus.requestFocus();
                        },
                      ),
                  ]),
                ),
              ]),
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), children: [
              for (final (i, t) in [tx('All'), tx('Unread'), tx('Groups'), tx('Contacts'), tx('Messages')].indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    label: Text(t),
                    selected: _part == i,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    backgroundColor: VC.card,
                    selectedColor: VC.greenSoft,
                    side: BorderSide(color: _part == i ? VC.green : VC.line),
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _part == i ? VC.green : VC.sub),
                    onSelected: (_) => setState(() => _part = i),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: nothing
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: _busy ? const SizedBox.shrink() : Text(_error != null && q.isEmpty ? _error! : q.isEmpty ? '' : _bad ?? tx('Nothing found'), textAlign: TextAlign.center, style: small),
                    ),
                  )
                : CustomScrollView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, slivers: [
                    if (noChat)
                      SliverToBoxAdapter(
                        child: row(
                          lead: CircleAvatar(radius: 24, backgroundColor: VC.greenSoft, child: Icon(Icons.person_add_alt_1_rounded, color: VC.green)),
                          title: Text('+$typed', style: big),
                          sub: Text(tx('Message or save this number'), style: small),
                          onTap: () {
                            _focus.unfocus();
                            showNumberMenu(context, '+$typed');
                          },
                        ),
                      ),
                    if (chats.isNotEmpty && q.isNotEmpty) SliverToBoxAdapter(child: head(tr('tChats'))),
                    SliverList.builder(
                      itemCount: chats.length,
                      itemBuilder: (c, i) {
                        final m = chats[i];
                        return row(
                          lead: face(m),
                          title: _marked(m['name'].toString(), big),
                          sub: Text((m['last'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                          at: _ago(c, ((m['at'] as num?) ?? 0).toInt()),
                          n: ((m['unread'] as num?) ?? 0).toInt(),
                          onTap: () => _open(m),
                        );
                      },
                    ),
                    if (contacts.isNotEmpty) SliverToBoxAdapter(child: head(tx('Contacts'))),
                    SliverList.builder(
                      itemCount: contacts.length,
                      itemBuilder: (_, i) => row(
                        lead: face(contacts[i]),
                        title: _marked(contacts[i]['name'].toString(), big),
                        sub: '${contacts[i]['number'] ?? ''}'.isEmpty ? null : Text('+${'${contacts[i]['number']}'.replaceAll('+', '')}', style: small),
                        onTap: () => _open(contacts[i]),
                      ),
                    ),
                    if (msgs.isNotEmpty) SliverToBoxAdapter(child: head(tx('Messages'))),
                    SliverList.builder(
                      itemCount: msgs.length,
                      itemBuilder: (c, i) => row(
                        title: Text(msgs[i]['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: big),
                        sub: _marked('${msgs[i]['fromMe'] == true ? '${tr('you')}: ' : ''}${msgs[i]['text']}', small, lines: 2),
                        at: _ago(c, ((msgs[i]['at'] as num?) ?? 0).toInt()),
                        onTap: () => _open(msgs[i], msgs[i]['id'].toString()),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ]),
          ),
        ]),
      ),
    );
  }
}

/// Brings the newest chats of the list to this phone before they are opened. One after the other and with a pause, so the
/// server has no more to do than for a person who reads. Nothing is marked as read.
class ChatAhead {
  static final Map<String, int> _done = {}; // chat -> the time of its last message that is here
  static bool _busy = false;

  static Future<void> look(List<Map> all) async {
    if (_busy || ChatKeep.shut || !BotApi.I.linked) return;
    _busy = true;
    final acc = BotApi.I.number;
    try {
      for (final m in all.take(15).toList()) {
        final jid = m['jid'].toString(), k = '$acc $jid', at = ((m['at'] as num?) ?? 0).toInt();
        if ((_done[k] ?? -1) >= at) continue;
        final had = await ChatKeep.get(acc, jid), l = ((had?['msgs'] as List?) ?? []).cast<Map>();
        if (l.isEmpty || ((l.last['at'] as num?) ?? 0) < at) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
          final st = WidgetsBinding.instance.lifecycleState;
          if (BotApi.I.number != acc || (st != null && st != AppLifecycleState.resumed)) return;
          final r = await BotApi.I.api('/api/chat', query: {'jid': jid, 'limit': l.isEmpty ? '200' : '60'});
          if (BotApi.I.number != acc) return;
          final came = ((r['msgs'] as List?) ?? []).cast<Map>();
          // the page itself may have brought newer ones meanwhile
          final now = ((ChatKeep.now(acc, jid)?['msgs'] as List?) ?? l).cast<Map>();
          if (came.isEmpty || ChatKeep.gap(now, came)) {
            _done[k] = at;
            continue; // the page fills the hole when it is opened
          }
          if (now.isEmpty || ((now.last['at'] as num?) ?? 0) <= ((came.last['at'] as num?) ?? 0)) {
            ChatKeep.put(acc, jid, {for (final x in r.keys) if (!const {'act', 'seen', 'ok', 'rev', 'same'}.contains(x)) x: r[x], 'msgs': ChatKeep.join(now, came)});
          }
        }
        _done[k] = at;
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }
}

class ChatPage extends StatefulWidget {
  final String jid, name;
  final String at; // the id of a message to go to (from the search)
  final bool locked; // a locked chat is never written on the phone
  final String draft; // words that stand in the box already (from a wa.me link)
  const ChatPage({super.key, required this.jid, required this.name, this.at = '', this.locked = false, this.draft = ''});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with NoSnow {
  List<Map> _msgs = [];
  final ValueNotifier<int> _msgsTick = ValueNotifier<int>(0); // an open "Message info" follows it
  bool _loading = true, _sending = false;
  String? _error;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _showDown = ValueNotifier<bool>(false);
  // voice recording
  final _rec = AudioRecorder();
  bool _recording = false;
  bool _recOnce = false;
  int _recSecs = 0;
  Timer? _recT, _ampT;
  final _levels = ValueNotifier<List<double>>(const []); // how loud the mic is, newest last (0 to 1)

  @override
  void initState() {
    super.initState();
    // the list is reversed (offset 0 = newest message), so a chat always opens at the bottom
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final far = _scroll.position.pixels > 320;
      if (far != _showDown.value) _showDown.value = far;
    });
    // on this phone already: on the screen at once, and only what is new comes from the server
    final kept = ChatKeep.now(_acc, widget.jid);
    if (kept != null) {
      _show(kept);
      _start();
    } else {
      ChatKeep.get(_acc, widget.jid).then((k) {
        if (!mounted) return;
        if (k != null) setState(() => _show(k));
        _start();
      });
    }
    Wake.tick.addListener(_wake);
    _loadSeen();
    WaPush.here(widget.jid, this);
    _text.text = widget.draft.isNotEmpty ? widget.draft : Drafts.of(_acc, widget.jid);
    _typedText = _text.text;
    Drafts.load().then((_) {
      if (mounted && !_wrote && _text.text.isEmpty) _text.text = _typedText = Drafts.of(_acc, widget.jid); // the app was just opened
    });
    _text.addListener(_onTyped);
    _text.addListener(_onTr);
    ChatLang.tick.addListener(_trCame);
    ChatLang.init().then((_) {
      if (mounted) setState(() => _tr = ChatLang.of(widget.jid));
    });
    _seenT = Timer.periodic(const Duration(seconds: 4), (_) => _loadSeen());
    _Photos.now(widget.jid);
    _photoT = Timer.periodic(const Duration(seconds: 65), (_) => _Photos.now(widget.jid));
  }

  @override
  void dispose() {
    // gone back a moment after a message came: that one was seen too
    if (!_told && BotApi.I.number == _acc) BotApi.I.api('/api/chat', query: {'jid': widget.jid, 'read': '1', 'limit': '1'}).ignore();
    WaPush.gone(this);
    Wake.tick.removeListener(_wake);
    ChatLang.tick.removeListener(_trCame);
    _keepDraft();
    _trT?.cancel();
    _typingStop?.cancel();
    _actEnd?.cancel();
    _sendTyping('paused');
    _seenT?.cancel();
    _photoT?.cancel();
    _recT?.cancel();
    _ampT?.cancel();
    _levels.dispose();
    _msgsTick.dispose();
    _rec.dispose();
    _panel.dispose();
    _focus.dispose();
    _text.dispose();
    _noCard.dispose();
    _scroll.dispose();
    _showDown.dispose();
    super.dispose();
  }

  // ---------- a chat in two languages ----------
  (String, String)? _tr; // (theirs, mine); null = off
  Turned? _pv; // what will be sent
  String _pvFor = '';
  bool _pvBad = false, _hadText = false;
  Timer? _trT;

  void _trCame() {
    if (mounted && _tr != null) setState(() {});
  }

  void _onTr() {
    final t = _text.text.trim();
    if (_tr == null || _editing != null) return;
    if (t.isNotEmpty != _hadText) setState(() => _hadText = t.isNotEmpty); // the strip comes and goes
    if (t == _pvFor) return;
    _trT?.cancel();
    if (_pvBad && t.isNotEmpty) setState(() => _pvBad = false);
    if (t.isEmpty) {
      if (_pv != null || _pvBad || _pvFor.isNotEmpty) {
        setState(() {
          _pv = null;
          _pvFor = '';
          _pvBad = false;
        });
      }
      return;
    }
    _trT = Timer(const Duration(milliseconds: 220), () => _preview(t));
  }

  Future<Turned?> _preview(String t) async {
    final tr = _tr;
    if (tr == null) return null;
    try {
      final r = await ChatLang.out(t, tr.$1, tr.$2);
      if (mounted && _tr == tr && _text.text.trim() == t) {
        setState(() {
          _pv = r;
          _pvFor = t;
          _pvBad = false;
        });
      }
      return r;
    } catch (_) {
      if (mounted && _text.text.trim() == t) {
        setState(() {
          _pv = null;
          _pvFor = '';
          _pvBad = true;
        });
      }
      return null;
    }
  }

  Future<void> _pickLang() async {
    final r = await pickChatLang(context, widget.jid);
    if (r == null || !mounted) return;
    await ChatLang.set(widget.jid, r.$1, r.$2, r.$3);
    if (!mounted) return;
    setState(() {
      _tr = ChatLang.of(widget.jid);
      _pv = null;
      _pvFor = '';
      _pvBad = false;
    });
    _onTr();
  }

  Future<void> _fixWords() async {
    final p = _pv?.pairs ?? const <(String, String)>[];
    if (p.isEmpty) return;
    if (await fixWords(context, p) && mounted) {
      setState(() => _pvFor = '');
      _preview(_text.text.trim());
    }
  }

  /// The strip over the text box: what the other person will get.
  Widget _trStrip() {
    final wait = _text.text.trim() != _pvFor && !_pvBad, p = _pv;
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 11),
      decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(22), border: Border.all(color: VC.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.arrow_forward_rounded, size: 15, color: VC.green),
          const SizedBox(width: 6),
          Expanded(child: Text(tx('Goes in {lang}', {'lang': chatLangName(_tr!.$1)}), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VC.green))),
          if (wait) SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)),
        ]),
        if (_pvBad)
          Padding(padding: const EdgeInsets.only(top: 3), child: Text(tx('Could not translate. Please try again.'), style: TextStyle(color: VC.red, fontWeight: FontWeight.w600)))
        else if (p != null) ...[
          const SizedBox(height: 3),
          Text(p.text.isEmpty ? _pvFor : p.text, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600)),
          if (p.read.isNotEmpty && p.read != p.text)
            InkWell(
              key: const ValueKey('tr-read'),
              borderRadius: BorderRadius.circular(8),
              onTap: _fixWords,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Expanded(child: Text(p.read, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.4, color: VC.sub))),
                  const SizedBox(width: 8),
                  Icon(Icons.edit_rounded, size: 16, color: VC.sub),
                ]),
              ),
            ),
        ],
      ]),
    );
  }

  /// Sends in the other language. When it cannot be translated nothing goes out and the text stays.
  Future<void> _sendTr(String t) async {
    var p = _pvFor == t ? _pv : null;
    if (p == null) {
      _trT?.cancel();
      setState(() => _sending = true);
      p = await _preview(t);
      if (!mounted) return;
      setState(() => _sending = false);
      if (p == null) return; // the strip says it, and the text stays
    }
    final x = p.text.isEmpty ? t : p.text;
    await ChatLang.remember(x, t);
    if (!mounted) return;
    final re = _takeReply();
    if (_text.text.trim() == t) _text.clear();
    return _ship({'kind': 'text', 'text': x, if (re != null) 'q': _quoteOf(re)}, () => BotApi.I.chatSend(widget.jid, x, reply: re?['id']?.toString()));
  }

  // ---------- what was just sent ----------
  // like in WhatsApp: it stands in the chat at once with a clock, and the next one can be written while it is still on its way
  final List<Map> _out = [];
  Future<void> _queue = Future.value();
  int _outN = 0;
  List<Map> get _all => _out.isEmpty ? _msgs : [..._msgs, ..._out];

  /// The message that is answered; the banner closes the moment the answer goes.
  Map? _takeReply() {
    final m = _replyTo;
    if (m != null && mounted) setState(() => _replyTo = null);
    return m;
  }

  Map? _quoteOf(Map? m) {
    if (m == null) return null;
    final k = (m['kind'] ?? 'text').toString(), t = _msgText(m);
    return {'id': m['id'], 'text': t.isEmpty ? (k == 'text' ? '' : tr('k_$k')) : t, if (k != 'text') 'k': k, 'mine': m['fromMe'] == true};
  }

  void _ship(Map m, Future<Map<String, dynamic>> Function() go) {
    m
      ..['id'] = 'out-${_outN++}'
      ..['fromMe'] = true
      ..['st'] = 0
      ..['at'] = math.max(DateTime.now().millisecondsSinceEpoch, _all.isEmpty ? 0 : ((_all.last['at'] as num?) ?? 0).toInt() + 1)
      ..['cid'] = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${math.Random().nextInt(1 << 31).toRadixString(36)}'
      ..['go'] = go;
    setState(() => _out.add(m));
    WidgetsBinding.instance.addPostFrameCallback((_) => _toBottom());
    _push(m);
  }

  void _push(Map m) {
    // one after the other, so that they arrive in the order they were written
    _queue = _queue.then((_) async {
      // the chat may be closed meanwhile: what was written still goes
      if (!_out.contains(m) || BotApi.I.number != _acc) return;
      m['way'] = true;
      try {
        final r = await BotApi.I.runOnce('${m['cid']}', m['go'] as Future<Map<String, dynamic>> Function(), () => _out.contains(m));
        if (!mounted) return;
        setState(() {
          _sameSticker(r);
          _out.remove(m);
          _set(r);
        });
      } catch (e) {
        if (!mounted || !_out.contains(m)) return;
        setState(() {
          m['st'] = -1;
          m['way'] = false;
        });
        _toast(context, _err(e));
      }
    });
  }

  void _again(Map m) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.refresh_rounded, color: VC.green), title: Text(tx('Try again')), onTap: () {
            Navigator.pop(c);
            setState(() => m['st'] = 0);
            _push(m);
          }),
          ListTile(leading: Icon(Icons.delete_outline_rounded, color: VC.red), title: Text(tx('Delete')), onTap: () {
            Navigator.pop(c);
            setState(() => _out.remove(m));
          }),
        ]),
      ),
    );
  }

  /// The chat asked by itself can bring our message before the answer to the sending does: then it is not shown twice.
  void _arrived(List<Map> next) {
    if (_out.isEmpty) return;
    final had = {for (final m in _msgs) m['id']};
    final fresh = [for (final m in next) if (m['fromMe'] == true && !had.contains(m['id'])) m];
    _out.removeWhere((o) {
      if (o['way'] != true) return false; // not sent yet
      final i = fresh.indexWhere((m) => (m['kind'] ?? 'text') == (o['kind'] ?? 'text') && _msgText(m).trim() == _msgText(o).trim());
      if (i < 0) return false;
      fresh.removeAt(i);
      return true;
    });
  }

  final String _acc = BotApi.I.number; // whose chat this is, also when another account comes to the screen
  bool _had = false; // it was on this phone

  void _show(Map k) {
    _msgs = ((k['msgs'] as List?) ?? []).cast<Map>();
    _had = _msgs.isNotEmpty;
    if (_had) _loading = false;
    _setLive({...k, 'act': null, 'seen': ''}); // "typing…" and "online" are never shown from before
  }

  void _start() {
    _load(first: true).whenComplete(() {
      if (!mounted) return;
      _goTo(widget.at);
      _live();
    });
  }

  /// The sticker that is on its way came back from the server with its own id: its picture stays the one from the tray.
  /// A photo that was sent from here keeps the picture of this phone too: it is not loaded again.
  static final Map<String, Uint8List> _pics = {};
  void _sameSticker(Map r) {
    final way = _out.where((m) => (m['kept'] != null || (m['kind'] == 'image' && m['mem'] is Uint8List && m['vo'] != true)) && m['way'] == true && m['got'] != true).firstOrNull;
    if (way == null) return;
    final had = {for (final m in _msgs) m['id']};
    final came = [for (final m in ((r['msgs'] as List?) ?? const []).cast<Map>()) if (m['fromMe'] == true && m['kind'] == way['kind'] && !had.contains(m['id']) && ((m['at'] as num?) ?? 0) > (way['at'] as num) - 120000) m];
    if (came.length != 1) return; // not sure which one it is: it is loaded like any other
    way['got'] = true;
    final id = came.first['id'].toString();
    if (way['kept'] != null) {
      StickerBubble.same[id] = way['kept'].toString();
    } else {
      if (_pics.length >= 12) _pics.remove(_pics.keys.first);
      _pics[id] = way['mem'] as Uint8List;
    }
  }

  /// What is on the screen is read: the lists behind this page know it before one goes back to them.
  void _isRead() {
    final st = WidgetsBinding.instance.lifecycleState;
    if (_msgs.isEmpty || (st != null && st != AppLifecycleState.resumed)) return;
    final at = _msgs.fold<int>(0, (a, m) => math.max(a, ((m['at'] as num?) ?? 0).toInt())), jid = widget.jid;
    scheduleMicrotask(() => ChatsPage.read(jid, at)); // the list is a page of its own: never while this one is being built
  }

  bool _told = true; // the server knows that what came last was read
  void _set(Map r) {
    _sameSticker(r);
    final atEnd = !_scroll.hasClients || _scroll.position.pixels < 60;
    final next = ChatKeep.join(_msgs, ((r['msgs'] as List?) ?? []).cast<Map>());
    // an answer that was asked for earlier can arrive later: ticks never go back
    final seen = {for (final m in _msgs) if (m['fromMe'] == true) m['id']: ((m['st'] as num?) ?? 0)};
    for (final m in next) {
      if (m['fromMe'] == true && (seen[m['id']] ?? 0) > ((m['st'] as num?) ?? 0)) m['st'] = seen[m['id']];
    }
    _arrived(next);
    _msgs = next;
    _isRead();
    // a picked message that is gone (deleted by the other side) is not picked any more
    if (_selIds.isNotEmpty) _selIds.retainAll({for (final m in next) if (m['del'] == null) m['id']?.toString() ?? ''});
    _msgsTick.value++;
    ChatKeep.shut = false;
    ChatKeep.put(_acc, widget.jid, {for (final k in r.keys) if (!const {'act', 'seen', 'ok', 'rev', 'same'}.contains(k)) k: r[k], 'msgs': next}, disk: !widget.locked);
    _setLive(r);
    if (atEnd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  // a message found by the search can be far up: then the whole kept chat is loaded
  bool _deep = false; // the whole kept chat was asked for
  // a chat that is on this phone needs only its newest part: a small, quick answer
  String get _limit => _deep || widget.at.isNotEmpty ? '800' : _had ? '60' : '200';
  final _atKey = GlobalKey();
  String _atId = ''; // this one is marked for a moment
  int _seenLow = 0; // the place (from the newest) of a message that is being built now

  /// Goes up page by page until the message is there (only what is on the screen is built).
  Future<void> _goTo(String id) async {
    if (id.isEmpty || !mounted) return;
    if (!_msgs.any((m) => m['id']?.toString() == id) && !_deep) {
      _deep = true;
      await _load();
      if (!mounted) return;
    }
    final to = _all.length - 1 - _all.indexWhere((m) => m['id']?.toString() == id);
    if (to >= _all.length) return _toast(context, tx('This message is not here any more.'));
    HapticFeedback.selectionClick();
    setState(() => _atId = id);
    for (var i = 0; i < 400; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final c = _atKey.currentContext;
      if (c != null && c.mounted) {
        await Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 200));
        break;
      }
      if (!_scroll.hasClients) break;
      // it can stand above or below what is on the screen
      final p = _scroll.position, up = _seenLow < to;
      if (up ? p.pixels >= p.maxScrollExtent : p.pixels <= 0) break;
      _scroll.jumpTo((p.pixels + (up ? 1 : -1) * p.viewportDimension * 0.9).clamp(0.0, p.maxScrollExtent));
      WidgetsBinding.instance.scheduleFrame();
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _atId = '');
  }

  void _toBottom() {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  }

  String _rev = ''; // the version of the chat on the screen

  /// Keeps one request open: the server answers it the moment a tick, a message or anything else in this chat changes.
  int _liveRun = 0;
  void _wake() {
    if (_liveRun > 0) {
      _live();
    } else {
      _load(first: true); // the first question may hang on the old line
    }
    _loadSeen();
  }

  Future<void> _live() async {
    final run = ++_liveRun; // the one before stops: it waits on a line that may be dead
    while (mounted && run == _liveRun) {
      final st = WidgetsBinding.instance.lifecycleState;
      var pause = 1000;
      if (st == null || st == AppLifecycleState.resumed) {
        final took = Stopwatch()..start();
        try {
          _told = true; // this request says it
          final r = await BotApi.I.api('/api/chat', query: {'jid': widget.jid, 'read': '1', 'limit': _limit, 'rev': _rev, 'wait': '20'});
          if (!mounted || run != _liveRun) return;
          final same = r['same'] == true;
          if (!same) {
            _told = false;
            final hole = ChatKeep.gap(_msgs, ((r['msgs'] as List?) ?? []).cast<Map>());
            if (hole) unawaited(_fill()); // the phone slept while many came
            setState(() {
              _error = null; // it could not be opened a moment ago, now it can
              _set(r);
            });
          }
          pause = r['rev'] == null ? 2500 : (same && took.elapsedMilliseconds < 2000 ? 3000 : 400); // no version: a server that is not updated yet
          _rev = (r['rev'] ?? '').toString();
        } catch (_) {
          pause = 1500;
        }
      }
      if (!mounted) return;
      await Future<void>.delayed(Duration(milliseconds: pause));
    }
  }

  Future<void> _fill() async {
    try {
      final r = await BotApi.I.api('/api/chat', query: {'jid': widget.jid, 'limit': '800'});
      if (mounted) setState(() => _set(r));
    } catch (_) {}
  }

  Future<void> _load({bool first = false}) async {
    try {
      final r = await BotApi.I.api('/api/chat', query: {'jid': widget.jid, if (first) 'read': '1', 'limit': _limit});
      if (!mounted) return;
      final came = ((r['msgs'] as List?) ?? []).cast<Map>(), all = ((r['total'] as num?) ?? 0).toInt();
      final hole = first && ChatKeep.gap(_msgs, came) && all > came.length;
      setState(() {
        _error = null;
        _set(r);
      });
      if (first) _rev = (r['rev'] ?? '').toString();
      // the older ones come after it, without a wait: the first time, or when more came than the newest part holds
      if (first && (hole || !_had && all > came.length)) unawaited(_fill());
    } catch (e) {
      if (mounted && first) {
        final shut = e is BotError && (e.code == 'need_pro' || e.code == 'tool_off'); // then nothing stays readable
        setState(() {
          if (shut) {
            _msgs = [];
            ChatKeep.shut = true;
          }
          if (_msgs.isEmpty) _error = _err(e);
        });
      }
    }
    if (mounted && _loading) setState(() => _loading = false);
  }

  // ---------- links in messages ----------
  final _noCard = ValueNotifier<String>(''); // a link that goes out without its picture

  void _tapLink(String u) {
    if (openHere(context, u)) return;
    // TikTok / Instagram / Facebook links: offer the download straight away
    Downloads.siteOf(u).isNotEmpty ? DownloadSheet.show(context, u) : _openLink(u);
  }

  Future<void> _openLink(String url) async {
    if (openHere(context, url)) return;
    final u = Uri.tryParse(url.toLowerCase().startsWith('http') ? url : 'https://$url');
    try {
      if (u == null || !await launchUrl(u, mode: LaunchMode.externalApplication)) throw 'x';
    } catch (_) {
      if (mounted) _toast(context, tx('Could not open this link.'));
    }
  }

  // ---------- reply / edit / delete for everyone / edit history ----------
  Map? _replyTo;
  Map? _editing;

  // ---------- a held message: its actions are on the top bar, the reactions float above it ----------
  // Another tap picks one more, like in WhatsApp: then they are forwarded, copied or deleted together.
  final _selIds = <String>{};
  static const _selMost = 30;
  bool _reactOn = false; // the reactions belong to one message, until the list moves or a second one is picked
  double _selY = 0; // where the finger was, inside the list
  final _listKey = GlobalKey();

  /// The picked messages, in the order of the chat.
  List<Map> get _sels => _selIds.isEmpty ? const [] : [for (final m in _msgs) if (m['del'] == null && _selIds.contains(m['id']?.toString())) m];

  void _select(Map m, [Offset? at]) {
    if (m['id'] == null) return _actions(m);
    if (_selIds.length >= _selMost) return _toast(context, tx('You can pick 30 messages at a time.'));
    HapticFeedback.selectionClick();
    final box = _listKey.currentContext?.findRenderObject() as RenderBox?;
    setState(() {
      _selIds.add(m['id'].toString());
      _reactOn = _selIds.length == 1;
      if (at != null && box != null && box.hasSize) _selY = box.globalToLocal(at).dy;
    });
  }

  void _unselect([Map? m]) {
    if (_selIds.isEmpty) return;
    setState(() {
      m == null ? _selIds.clear() : _selIds.remove(m['id']?.toString());
      _reactOn = false;
    });
  }

  static bool _canForward(Map m) => m['del'] == null && m['ph'] != true && m['vo'] != true && m['kind'] != 'poll' && !m['id'].toString().startsWith('app');

  Future<void> _forward(List<Map> l) async {
    final ids = [for (final m in l) m['id'].toString()];
    _unselect();
    final n = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _ForwardSheet(jid: widget.jid, ids: ids),
    );
    if (n != null && mounted) _toast(context, tx('Forwarded to {n}', {'n': '$n'}));
  }

  AppBar _selBar(List<Map> l) {
    final m = l.first, text = _msgText(m);
    Widget act(IconData i, String tip, VoidCallback f) => IconButton(tooltip: tip, icon: Icon(i), onPressed: f);
    final back = IconButton(tooltip: tx('Close'), icon: const Icon(Icons.arrow_back_rounded), onPressed: _unselect);
    final count = Text('${l.length}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700));
    if (l.length > 1) {
      return AppBar(leading: back, titleSpacing: 0, title: count, actions: [
        if (l.every((m) => _msgText(m).isNotEmpty))
          act(Icons.copy_rounded, tx('Copy'), () {
            final t = l.map(_msgText).join('\n');
            _unselect();
            _copyText(context, t);
          }),
        if (l.every((m) => m['fromMe'] == true)) act(Icons.delete_outline_rounded, tx('Delete for everyone'), () => _deleteAll(l)),
        if (l.every(_canForward)) act(Icons.shortcut_rounded, tx('Forward'), () => _forward(l)),
        const SizedBox(width: 6),
      ]);
    }
    return AppBar(
      leading: back,
      titleSpacing: 0,
      title: count,
      actions: [
        if (_shut.isEmpty) act(Icons.reply_rounded, tx('Reply'), () {
          _unselect();
          _startReply(m);
        }),
        if (m['kind'] == 'sticker')
          act(Icons.star_border_rounded, tx('Save to my stickers'), () {
            _unselect();
            _keepSticker(m['id'].toString());
          }),
        if (text.isNotEmpty)
          act(Icons.copy_rounded, tx('Copy'), () {
            _unselect();
            _copyText(context, text);
          }),
        act(Icons.info_outline_rounded, tx('Message info'), () {
          _unselect();
          _showInfo(m);
        }),
        if (_canForward(m)) act(Icons.shortcut_rounded, tx('Forward'), () => _forward(l)),
        if (m['fromMe'] == true)
          act(Icons.delete_outline_rounded, tx('Delete for everyone'), () {
            _unselect();
            _delete(m);
          }),
        act(Icons.more_vert_rounded, tx('More'), () {
          _unselect();
          _actions(m);
        }),
      ],
    );
  }

  Widget _reactBar(Map m) => Positioned(
        top: math.max(4, _selY - 92),
        left: 8,
        right: 8,
        child: Align(
          alignment: m['fromMe'] == true ? Alignment.centerRight : Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            key: ValueKey(m['id']),
            tween: Tween(begin: 0.6, end: 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Material(
              color: VC.dialog,
              elevation: 5,
              borderRadius: BorderRadius.circular(30),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final e in {..._quick, if (_mine(m).isNotEmpty) _mine(m)})
                      InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          _unselect();
                          _react(m, e);
                        },
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: _mine(m) == e ? BoxDecoration(color: VC.green.withAlpha(70), shape: BoxShape.circle) : null,
                          child: Text(e, style: const TextStyle(fontSize: 26)),
                        ),
                      ),
                    IconButton(
                      tooltip: tx('More emojis'),
                      icon: Icon(Icons.add_circle_outline_rounded, size: 28, color: VC.sub),
                      onPressed: () {
                        _unselect();
                        _moreEmojis(m);
                      },
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );

  String _msgText(Map m) => ((m['kind'] ?? 'text') == 'text' ? (m['text'] ?? '') : (m['caption'] ?? '')).toString();

  void _startReply(Map m) {
    if (m['del'] != null || _shut.isNotEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _replyTo = m;
      _editing = null;
    });
    _panel.type(); // the keyboard comes at once, like in WhatsApp
  }

  void _startEdit(Map m) {
    setState(() {
      _editing = m;
      _replyTo = null;
      _text.text = _msgText(m);
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    });
  }

  Future<void> _deleteAll(List<Map> l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.bg,
        title: Text(tx('Delete for everyone?')),
        content: Text(tx('{n} messages will be removed for everyone in this chat.', {'n': '${l.length}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(c, true), child: Text(tx('Delete'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _unselect();
    for (final m in l) {
      try {
        final r = await BotApi.I.chatDelete(widget.jid, m['id'].toString());
        if (!mounted) return;
        setState(() => _set(r));
      } catch (e) {
        if (mounted) _toast(context, _err(e));
        return;
      }
    }
  }

  Future<void> _delete(Map m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.bg,
        title: Text(tx('Delete for everyone?')),
        content: Text(tx('This message will be removed for everyone in this chat.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(c, true), child: Text(tx('Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await BotApi.I.chatDelete(widget.jid, m['id'].toString());
      if (mounted) setState(() => _set(r));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _keepSticker(String id) async {
    try {
      await BotApi.I.saveSticker(id);
      if (mounted) _toast(context, tx('Saved to your stickers'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _stickerToMe(String id) async {
    try {
      await BotApi.I.sendKeptSticker('${BotApi.I.number}@s.whatsapp.net', id);
      if (mounted) _toast(context, tx('Sent to your own WhatsApp chat'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  // ---------- reactions ----------
  static const _quick = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
  static const _more = [
    '😀', '😁', '🤣', '😊', '😍', '🥰', '😘', '😎', '🤩', '🥳', '😇', '🙂', '😉', '😋', '😜', '🤪', '🤔', '🤨', '😏', '🙄',
    '😴', '😷', '🤒', '😭', '🥺', '🥹', '😤', '😡', '🤬', '😱', '😳', '🤯', '😅', '🤗', '🫣', '🤭', '🤫', '💀', '💩', '🤡',
    '👎', '👏', '🙌', '💪', '👌', '✌️', '🤞', '🤝', '👋', '🫶', '💚', '💙', '💜', '🧡', '💛', '🖤', '💔', '💯', '🔥', '✨',
    '🎉', '🎂', '🎁', '🌹', '🌸', '☀️', '🌙', '⭐', '⚡', '✅', '❌', '❓', '❗', '👀', '🍀', '☕', '🍕', '⚽', '🏏', '🇱🇰',
  ];

  String _mine(Map m) => (((m['re'] as Map?)?['me'] as Map?)?['e'] ?? '').toString();

  Future<void> _react(Map m, String emoji) async {
    final old = m['re'], id = m['id'].toString();
    final e = _mine(m) == emoji ? '' : emoji; // the same emoji again takes it off
    HapticFeedback.selectionClick();
    setState(() {
      final re = Map<String, dynamic>.of((old as Map?)?.cast<String, dynamic>() ?? const {});
      if (e.isEmpty) {
        re.remove('me');
      } else {
        re['me'] = {'e': e};
      }
      m['re'] = re;
    });
    try {
      final r = await BotApi.I.chatReact(widget.jid, id, e);
      if (mounted) setState(() => _set(r));
    } catch (x) {
      if (!mounted) return;
      setState(() => m['re'] = old);
      _toast(context, _err(x));
    }
  }

  void _moreEmojis(Map m) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: VC.bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (c) => SafeArea(
          child: GridView.count(
            crossAxisCount: 8,
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            children: [for (final e in [..._quick, ..._more]) _emojiButton(c, m, e, 27)],
          ),
        ),
      );

  Widget _emojiButton(BuildContext c, Map m, String e, double size) => InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          Navigator.pop(c);
          _react(m, e);
        },
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: _mine(m) == e ? BoxDecoration(color: VC.green.withAlpha(70), shape: BoxShape.circle) : null,
          child: Text(e, style: TextStyle(fontSize: size)),
        ),
      );

  Widget _reactRow(BuildContext c, Map m) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            for (final e in {..._quick, if (_mine(m).isNotEmpty) _mine(m)}) _emojiButton(c, m, e, 28),
            IconButton(
              tooltip: tx('More emojis'),
              onPressed: () {
                Navigator.pop(c);
                _moreEmojis(m);
              },
              icon: Icon(Icons.add_circle_outline_rounded, size: 30, color: VC.sub),
            ),
          ]),
        ),
      );

  /// Who reacted with what. Tap your own to take it off.
  void _reactions(Map m) {
    final re = (m['re'] as Map?) ?? const {};
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 10), children: [
          for (final x in re.entries)
            ListTile(
              leading: Text(((x.value as Map)['e'] ?? '').toString(), style: const TextStyle(fontSize: 26)),
              title: Text(x.key == 'me'
                  ? tx('You')
                  : !widget.jid.endsWith('@g.us')
                      ? widget.name
                      : ((x.value as Map)['n'] ?? (x.key.toString().endsWith('@lid') ? tx('Someone') : '+${x.key.toString().split('@').first}')).toString()),
              subtitle: x.key == 'me' ? Text(tx('Tap to remove')) : null,
              onTap: x.key == 'me'
                  ? () {
                      Navigator.pop(c);
                      _react(m, _mine(m));
                    }
                  : null,
            ),
        ]),
      ),
    );
  }

  /// The small pill under a message.
  Widget _reactPill(Map m, bool me) {
    final re = (m['re'] as Map).values.map((x) => ((x as Map)['e'] ?? '').toString()).where((e) => e.isNotEmpty).toList();
    return Transform.translate(
      offset: const Offset(0, -5),
      child: GestureDetector(
        onTap: () => _reactions(m),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: VC.dialog,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: VC.bg, width: 1.5),
          ),
          child: Text('${re.toSet().take(4).join()}${re.length > 1 ? ' ${re.length}' : ''}', style: TextStyle(fontSize: 13.5, color: VC.sub)),
        ),
      ),
    );
  }

  void _actions(Map m) {
    final me = m['fromMe'] == true;
    final kind = (m['kind'] ?? 'text').toString();
    final age = DateTime.now().millisecondsSinceEpoch - ((m['at'] as num?) ?? 0).toInt();
    final canEdit = _shut.isEmpty && me && kind == 'text' && age < 14 * 60000;
    final hasHist = m['hist'] is List && (m['hist'] as List).isNotEmpty;
    final text = _msgText(m);
    final link = firstLink(text);
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 6),
          if (m['id'] != null && m['ph'] != true) _reactRow(c, m),
          if (_shut.isEmpty) ListTile(
            leading: const Icon(Icons.reply_rounded),
            title: Text(tx('Reply')),
            onTap: () {
              Navigator.pop(c);
              _startReply(m);
            },
          ),
          if (chatLineText(m).isNotEmpty)
            ListTile(
              leading: const Icon(Icons.movie_filter_rounded),
              title: Text(tx('Chat to video')),
              onTap: () {
                Navigator.pop(c);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatVideoPick(jid: widget.jid, name: widget.name, first: m['id']?.toString())));
              },
            ),
          if (text.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: Text(tx('Copy')),
              onTap: () {
                Navigator.pop(c);
                _copyText(context, text);
              },
            ),
          if (m['id'] != null)
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: Text(tx('Message info')),
              onTap: () {
                Navigator.pop(c);
                _showInfo(m);
              },
            ),
          if (text.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.text_fields_rounded),
              title: Text(tx('Select a part')),
              onTap: () {
                Navigator.pop(c);
                _selectText(text);
              },
            ),
          if (kind == 'sticker' && m['id'] != null) ...[
            ListTile(
              leading: const Icon(Icons.star_border_rounded),
              title: Text(tx('Save to my stickers')),
              subtitle: Text(tx('It stays in the sticker tray of your chats'), style: TextStyle(fontSize: 12, color: VC.sub)),
              onTap: () {
                Navigator.pop(c);
                _keepSticker(m['id'].toString());
              },
            ),
            ListTile(
              leading: const Icon(Icons.send_to_mobile_rounded),
              title: Text(tx('Save in WhatsApp')),
              subtitle: Text(tx('Sent to your own chat: tap it there, then "Add to favourites"'), style: TextStyle(fontSize: 12, color: VC.sub)),
              onTap: () {
                Navigator.pop(c);
                _stickerToMe(m['id'].toString());
              },
            ),
          ],
          if (const {'image', 'video', 'audio', 'document'}.contains(kind) && m['id'] != null)
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: Text(tx('Save to the phone')),
              onTap: () {
                Navigator.pop(c);
                _saveMedia(context, m['id'].toString(), kind: kind, name: (m['file'] ?? '').toString());
              },
            ),
          if (text.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: Text(link.isNotEmpty && text.trim() == link ? tx('Share link') : tx('Share')),
              onTap: () {
                Navigator.pop(c);
                const MethodChannel('zane/media').invokeMethod('shareText', {'text': text});
              },
            ),
          if (link.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.open_in_new_rounded),
              title: Text(tx('Open link')),
              onTap: () {
                Navigator.pop(c);
                _openLink(link);
              },
            ),
          if (link.isNotEmpty && Downloads.siteOf(link).isNotEmpty)
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: Text(tx('Download with Zanebot')),
              onTap: () {
                Navigator.pop(c);
                DownloadSheet.show(context, link);
              },
            ),
          if (canEdit)
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: Text(tx('Edit')),
              onTap: () {
                Navigator.pop(c);
                _startEdit(m);
              },
            ),
          if (hasHist)
            ListTile(
              leading: const Icon(Icons.history_rounded),
              title: Text(tx('See edits')),
              onTap: () {
                Navigator.pop(c);
                _showEdits(m);
              },
            ),
          if (me)
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: VC.red),
              title: Text(tx('Delete for everyone'), style: TextStyle(color: VC.red)),
              onTap: () {
                Navigator.pop(c);
                _delete(m);
              },
            ),
        ])),
      ),
    );
  }

  /// The whole message as text that can be marked, to copy only a word or a line of it.
  void _selectText(String text) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: VC.bg,
          content: SingleChildScrollView(child: SelectableText(text, style: const TextStyle(fontSize: 16, height: 1.35))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('done'))),
            FilledButton(
              onPressed: () {
                Navigator.pop(c);
                _copyText(context, text);
              },
              child: Text(tx('Copy all')),
            ),
          ],
        ),
      );

  /// When it was sent, delivered and seen (each person in a group), like WhatsApp's "Message info". Follows new receipts.
  void _showInfo(Map first) {
    String when(Object? v) {
      final ms = (v as num?)?.toInt() ?? 0;
      return ms > 0 ? _dayAt(ms) : '—';
    }

    Widget line(IconData icon, Color color, String label, String value) => ListTile(
          dense: true,
          leading: Icon(icon, color: color, size: 22),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(value, style: TextStyle(color: VC.sub)),
        );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: ValueListenableBuilder<int>(
            valueListenable: _msgsTick,
            builder: (_, __, ___) {
              final m = _msgs.firstWhere((x) => x['id'] == first['id'], orElse: () => first);
              final me = m['fromMe'] == true;
              final st = (m['st'] as num?)?.toInt() ?? 0;
              final text = _msgText(m);
              final by = ((m['by'] as Map?) ?? {}).values.cast<Map>().toList()..sort((a, b) => ((b['rt'] as num?) ?? 0).compareTo((a['rt'] as num?) ?? 0));
              return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(4, 16, 4, 16), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Text(tx('Message info'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                ),
                if (text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub)),
                  ),
                line(me ? Icons.check_rounded : Icons.south_west_rounded, VC.sub, me ? tx('Sent') : tr('rReceived'), when(m['at'])),
                if (me) line(Icons.done_all_rounded, VC.sub, tx('Delivered'), when(m['dt'])),
                if (me) line(Icons.done_all_rounded, const Color(0xFF34B7F1), tx('Seen'), when(m['rt'])),
                if (me && m['pt'] != null) line(Icons.play_circle_outline_rounded, const Color(0xFF34B7F1), tx('Played'), when(m['pt'])),
                if (((m['edited'] as num?) ?? 0) > 0) line(Icons.edit_rounded, VC.sub, tx('Now (edited)'), when(m['edited'])),
                if (me && by.isNotEmpty) const Divider(),
                for (final p in by)
                  line(Icons.person_rounded, p['rt'] != null ? const Color(0xFF34B7F1) : VC.sub, (p['n'] ?? '').toString(),
                      '${tx('Delivered')}: ${when(p['dt'])}\n${tx('Seen')}: ${when(p['rt'])}'),
                if (me && st < 4)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                    child: Text(tx('If they turned read receipts off, no seen time is shown.'), style: TextStyle(fontSize: 12, color: VC.sub)),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  /// What the message said before it was edited (oldest first), then what it says now.
  void _showEdits(Map m) {
    final hist = ((m['hist'] as List?) ?? []).cast<Map>();
    Widget row(String label, String text, int at) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$label${at > 0 ? '  ·  ${_time(context, at)}' : ''}', style: TextStyle(fontSize: 12, color: VC.sub, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(text, style: const TextStyle(fontSize: 15)),
          ]),
        );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(18), children: [
            Text(tx('Edit history'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 12),
            for (var i = 0; i < hist.length; i++)
              row(i == 0 ? tx('Original') : tx('Before edit {n}', {'n': '${i + 1}'}), (hist[i]['text'] ?? '').toString(), 0),
            row(tx('Now (edited)'), _msgText(m), ((m['edited'] as num?) ?? 0).toInt()),
          ]),
        ),
      ),
    );
  }

  Widget _composerBanner() {
    final editing = _editing != null;
    final m = (_editing ?? _replyTo)!;
    final title = editing ? tx('Editing message') : (m['fromMe'] == true ? tx('Replying to yourself') : tx('Replying to {name}', {'name': '${(m['who'] ?? '').toString().isNotEmpty ? m['who'] : widget.name}'}));
    final t = _msgText(m).isEmpty ? ((m['text'] ?? '').toString()) : _msgText(m);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
      decoration: BoxDecoration(
        color: VC.dialog,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: VC.green, width: 4)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VC.green)),
            Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub)),
          ]),
        ),
        if (!editing && _quotePic({'id': m['id'], 'k': m['kind']}) != null) _quotePic({'id': m['id'], 'k': m['kind']})!,
        IconButton(
          icon: const Icon(Icons.close_rounded, size: 20),
          onPressed: () => setState(() {
            if (editing) _text.clear();
            _replyTo = null;
            _editing = null;
          }),
        ),
      ]),
    );
  }

  Future<void> _sendPhoto(EditedPhoto e) async {
    if (!mounted) return;
    if (e.bytes.length > 6000000) return _toast(context, tr('mediaTooBig'));
    final re = _takeReply(), cap = e.caption.trim();
    _ship({'kind': 'image', 'caption': cap, 'mem': e.bytes, if (e.once) 'vo': true, if (re != null) 'q': _quoteOf(re)}, () => BotApi.I.sendMedia(widget.jid, 'image', e.bytes, caption: cap, once: e.once, reply: re?['id']?.toString()));
  }

  /// Take a photo with the camera and send it, like WhatsApp's camera button in the bar.
  Future<void> _camera() async {
    if (_sending || _recording) return;
    await _pickMedia('image', false, source: ImageSource.camera);
  }

  static bool _looksVideo(XFile x) {
    final n = x.name.toLowerCase();
    return (x.mimeType?.startsWith('video') ?? false) ||
        n.endsWith('.mp4') || n.endsWith('.mov') || n.endsWith('.mkv') || n.endsWith('.3gp') || n.endsWith('.avi') || n.endsWith('.webm') || n.endsWith('.m4v');
  }

  /// Gallery, like WhatsApp: one picker for a photo or a video.
  Future<void> _gallery(bool once) async {
    if (_sending) return;
    try {
      final x = await ImagePicker().pickMedia();
      if (x == null || !mounted) return;
      await _handlePicked(x, _looksVideo(x) ? 'video' : 'image', once);
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  /// kind: image | video | sticker. once = view-once. source = gallery (default) or camera.
  Future<void> _pickMedia(String kind, bool once, {ImageSource source = ImageSource.gallery}) async {
    if (_sending) return;
    try {
      final picker = ImagePicker();
      XFile? x;
      if (kind == 'video') {
        x = await picker.pickVideo(source: source, maxDuration: const Duration(minutes: 3));
      } else if (kind == 'sticker') {
        x = await picker.pickImage(source: source);
      } else {
        x = await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 82);
      }
      if (x == null || !mounted) return;
      await _handlePicked(x, kind, once);
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  /// Sends a photo / video / sticker that has already been picked (from the gallery, the camera, or the clip sheet).
  Future<void> _handlePicked(XFile x, String kind, bool once) async {
    try {
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      if (kind == 'image') {
        // like WhatsApp: the photo fills the screen and can be drawn on, written on and cropped before it goes
        final e = await PhotoEditor.open(context, bytes, caption: _text.text, once: once);
        if (e == null || !mounted) return;
        _text.clear();
        await _sendPhoto(e);
        return;
      }
      if (bytes.length > 6000000) {
        _toast(context, tr('mediaTooBig'));
        return;
      }
      // preview first: the picture (or video name), a caption box, and Send / Cancel
      final sent = await showDialog<(String, bool)>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _MediaPreview(kind: kind, bytes: bytes, name: x.name, once: once, caption: kind == 'sticker' ? '' : _text.text),
      );
      if (sent == null || !mounted) return;
      final (cap, view) = sent;
      if (kind != 'sticker') _text.clear();
      final re = _takeReply(), words = kind == 'sticker' ? '' : cap.trim();
      _ship({'kind': kind, 'caption': words, if (kind == 'sticker') 'mem': bytes, if (view) 'vo': true, if (re != null) 'q': _quoteOf(re)}, () => BotApi.I.sendMedia(widget.jid, kind, bytes, caption: words, once: view, reply: re?['id']?.toString()));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _sending = false);
  }

  // ---------- emoji and stickers, in the place of the keyboard ----------
  final _focus = FocusNode();
  late final _panel = PanelControl(_focus)..addListener(_panelTick);
  void _panelTick() {
    if (mounted) setState(() {});
  }

  void _sendSticker(String id) {
    if (_recording || _shut.isNotEmpty) return;
    final re = _takeReply();
    _ship({'kind': 'sticker', 'caption': '', 'kept': id, if (re != null) 'q': _quoteOf(re)}, () => BotApi.I.sendKeptSticker(widget.jid, id, reply: re?['id']?.toString()));
  }

  Future<void> _newSticker([String? from]) async {
    final id = await makeSticker(context, from: from);
    if (id != null && mounted) _sendSticker(id);
  }

  /// The clip sheet, like WhatsApp: a grid of Gallery / Camera / Document / Location / Contact / Poll.
  /// "View once" is the 1 on the photo or video before it is sent, not here.
  Future<void> _attach() async {
    if (_sending || _recording) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dark ? const Color(0xFF1B262C) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 20),
          child: Wrap(spacing: 10, runSpacing: 16, children: [
            _attachItem(Icons.photo_library_rounded, const Color(0xFF7C4DFF), tr('attachGallery'), () { Navigator.pop(sheet); _gallery(false); }),
            _attachItem(Icons.photo_camera_rounded, const Color(0xFFE91E63), tr('attachCamera'), () { Navigator.pop(sheet); _pickMedia('image', false, source: ImageSource.camera); }),
            _attachItem(Icons.insert_drive_file_rounded, const Color(0xFF5E5CE6), tr('attachDocument'), () { Navigator.pop(sheet); _document(); }),
            _attachItem(Icons.location_on_rounded, const Color(0xFF34C759), tr('attachLocation'), () { Navigator.pop(sheet); _location(); }),
            _attachItem(Icons.person_rounded, const Color(0xFF0A84FF), tr('attachContact'), () { Navigator.pop(sheet); _contact(); }),
            _attachItem(Icons.poll_rounded, const Color(0xFFFF9500), tr('attachPoll'), () { Navigator.pop(sheet); _poll(); }),
          ]),
        ),
      ),
    );
  }

  Widget _attachItem(IconData icon, Color color, String label, VoidCallback onTap) => SizedBox(
        width: 76,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 54, height: 54,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, color: Colors.white, size: 25),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );

  static const _mimes = {
    'pdf': 'application/pdf', 'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel', 'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint', 'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt': 'text/plain', 'zip': 'application/zip', 'rar': 'application/vnd.rar', 'mp3': 'audio/mpeg', 'apk': 'application/vnd.android.package-archive',
  };
  String _mimeOf(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? 'application/octet-stream' : (_mimes[name.substring(i + 1).toLowerCase()] ?? 'application/octet-stream');
  }

  /// Send any file as a document, like WhatsApp's Document attach.
  Future<void> _document() async {
    if (_sending) return;
    try {
      final x = await openFile();
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 9000000) { _toast(context, tr('mediaTooBig')); return; }
      if (!mounted) return;
      _ship({'kind': 'document', 'caption': '', 'file': x.name}, () => BotApi.I.sendDocument(widget.jid, bytes, name: x.name, mime: x.mimeType ?? _mimeOf(x.name)));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  /// Share your current location, like WhatsApp's Location attach.
  Future<void> _location() async {
    if (_sending) return;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) { if (mounted) _toast(context, tr('locationOff')); return; }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) _toast(context, tr('locationDenied'));
        return;
      }
      if (!mounted) return;
      final pos = Geolocator.getCurrentPosition().timeout(const Duration(seconds: 25));
      pos.ignore(); // read by the sending below
      _ship({'kind': 'location', 'caption': '', 'file': tr('attachLocation')}, () async {
        final p = await pos.catchError((Object _) => Geolocator.getCurrentPosition().timeout(const Duration(seconds: 25)));
        return BotApi.I.sendLocation(widget.jid, p.latitude, p.longitude);
      });
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  /// Pick a contact and share it, like WhatsApp's Contact attach.
  Future<void> _contact() async {
    if (_sending) return;
    try {
      if (!await FlutterContacts.requestPermission(readonly: true)) { if (mounted) _toast(context, tr('contactDenied')); return; }
      final picked = await FlutterContacts.openExternalPick();
      if (picked == null || !mounted) return;
      final full = await FlutterContacts.getContact(picked.id, withProperties: true, withPhoto: false);
      if (full == null || !mounted) return;
      final name = full.displayName, card = full.toVCard();
      _ship({'kind': 'contact', 'caption': '', 'file': name}, () => BotApi.I.sendContact(widget.jid, name, card));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  /// Make a poll (question + options), like WhatsApp's Poll attach.
  Future<void> _poll() async {
    if (_sending) return;
    final res = await showDialog<Map<String, Object>>(context: context, builder: (_) => const _PollDialog());
    if (res == null || !mounted) return;
    final name = res['name'] as String, options = (res['options'] as List).cast<String>();
    _ship({'kind': 'poll', 'caption': '', 'file': name}, () => BotApi.I.sendPoll(widget.jid, name, options));
  }

  DateTime _recFrom = DateTime.now();
  Future<void> _startRec({bool once = false}) async {
    if (_sending || _recording) return;
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) _toast(context, tr('micDenied'));
        return;
      }
      final dir = await Downloads.getTempDir();
      await _rec.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1),
        path: '$dir/rec-${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
      if (!mounted) { // the chat was left in this moment
        await _rec.stop();
        return;
      }
      _recT?.cancel();
      _recFrom = DateTime.now();
      setState(() {
        _recording = true;
        _recOnce = once;
        _recSecs = 0;
      });
      _sendTyping('recording');
      _recT = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recSecs++);
        _sendTyping('recording'); // repeated every few seconds by _sendTyping
      });
      _levels.value = const [];
      _ampT?.cancel();
      _ampT = Timer.periodic(const Duration(milliseconds: 90), (_) async {
        try {
          final a = await _rec.getAmplitude(); // dB: about -50 is silence, 0 is as loud as it gets
          if (!mounted || !_recording) return;
          final v = a.current.isFinite ? ((a.current + 50) / 50).clamp(0.0, 1.0).toDouble() : 0.0;
          final l = [..._levels.value, v];
          _levels.value = l.length > 60 ? l.sublist(l.length - 60) : l;
        } catch (_) {}
      });
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _stopRec({bool send = true}) async {
    if (!_recording) return;
    _recT?.cancel();
    _ampT?.cancel();
    final ms = DateTime.now().difference(_recFrom).inMilliseconds, secs = (ms / 1000).round().clamp(1, 600);
    final once = _recOnce;
    setState(() => _recording = false);
    _sendTyping('paused');
    String? path;
    try {
      path = await _rec.stop();
    } catch (_) {}
    if (path == null) return;
    final f = File(path);
    try {
      if (send && ms < 600) {
        if (mounted) _toast(context, tx('The voice message was too short.'));
      } else if (send) {
        await _sendVoice(await f.readAsBytes(), secs, once);
      }
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    } finally {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  /// Not sent (no signal, the bot is starting): the words are not lost, one tap sends them again.
  Future<void> _sendVoice(Uint8List b, int secs, bool once) async {
    if (!mounted) return;
    final re = _takeReply();
    _ship({'kind': 'audio', 'secs': secs, 'ptt': true, if (once) 'vo': true, if (re != null) 'q': _quoteOf(re)}, () => BotApi.I.sendMedia(widget.jid, 'audio', b, once: once, secs: secs, reply: re?['id']?.toString()));
  }

  Future<void> _disappearing() async {
    const opts = [(0, 'dOff'), (86400, 'd24'), (604800, 'd7'), (7776000, 'd90')];
    final v = await showDialog<int>(
      context: context,
      builder: (d) => SimpleDialog(title: Text(tr('disappearing')), children: [
        for (final o in opts) SimpleDialogOption(onPressed: () => Navigator.pop(d, o.$1), child: Text(tr(o.$2))),
      ]),
    );
    if (v == null) return;
    try {
      await BotApi.I.chatDisappear(widget.jid, v);
      if (mounted) _toast(context, tr('done'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    if (_editing == null && _tr != null) return _sendTr(t);
    if (_editing == null) {
      final re = _takeReply(), card = _noCard.value.isEmpty || _noCard.value != firstLink(t);
      _text.clear();
      return _ship({'kind': 'text', 'text': t, if (re != null) 'q': _quoteOf(re)}, () => BotApi.I.chatSend(widget.jid, t, reply: re?['id']?.toString(), card: card));
    }
    // the new words show at once; when it did not work the old ones come back
    final m = _editing!, id = m['id'].toString(), was = m['text'];
    _text.clear();
    setState(() {
      m['text'] = t;
      _msgsTick.value++;
      _replyTo = null;
      _editing = null;
    });
    try {
      final r = await BotApi.I.chatEdit(widget.jid, id, t);
      if (mounted) setState(() => _set(r));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        m['text'] = was;
        _msgsTick.value++;
      });
      _toast(context, _err(e));
    }
  }

  void _openProfile() {
    if (widget.jid.endsWith('@g.us')) return;
    _showProfile(context, widget.jid, widget.name);
  }

  Future<void> _block() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.bg,
        title: Text(tr('blockQ', {'name': widget.name})),
        content: Text(tr('blockBody')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(c, true), child: Text(tr('block'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await BotApi.I.setBlock(widget.jid, true);
      _Photos.hide(widget.jid);
      if (mounted) _toast(context, tr('blocked'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  // ---------- last seen under the name (only what WhatsApp really tells us, never a made-up time) ----------
  String _seen = '';
  Timer? _seenT, _photoT;
  bool _seenBusy = false;
  int _seenWaits = 0;

  // ---------- what the other side does right now, the moment the held request answers ----------
  String _act = '', _seenRaw = '';
  int _storyAt = 0;
  bool? _saved; // null = not known (a group, or a server that is not updated yet)
  String? _newName; // saved while this chat is open
  bool _barClosed = false;

  Future<void> _addContact() async {
    final n = await _saveContact(context, widget.jid, _newName ?? widget.name, saved: _saved == true);
    if (n != null && mounted) {
      setState(() {
        _newName = n;
        _saved = true;
      });
    }
  }

  Timer? _actEnd;

  String _shut = ''; // a group where one cannot write: 'admins' = only admins may, 'left' = not in it any more
  void _setShut(String v) {
    if (v == _shut) return;
    _shut = v;
    if (v.isEmpty) return;
    _replyTo = _editing = null;
    scheduleMicrotask(() {
      if (!mounted) return;
      _focus.unfocus();
      _panel.close();
      if (_recording) _stopRec(send: false);
    });
  }

  void _setLive(Map r) {
    if (r['group'] == true) _setShut((r['shut'] ?? '').toString());
    final a = r['act'] is Map ? (r['act']['k'] ?? '').toString() : '';
    final seen = (r['seen'] ?? '').toString();
    _storyAt = _storyAtOf(r);
    _saved = (r['number'] ?? '').toString().isEmpty || r['group'] == true || r['saved'] is! bool ? null : r['saved'] as bool;
    _actEnd?.cancel();
    if (a.isNotEmpty) {
      // never left standing if the "stopped" never arrives
      _actEnd = Timer(const Duration(seconds: 25), () {
        if (mounted) setState(() => _act = '');
      });
    }
    final changed = a != _act || seen != _seenRaw;
    _act = a;
    _seenRaw = seen;
    if (changed) _loadSeen(); // online / last seen under the name, at once too
  }

  String get _line => _act == 'composing'
      ? tx('typing…')
      : _act == 'recording'
          ? tx('recording audio…')
          : _seen.isEmpty
              ? tx('checking…')
              : _seen;

  void _stories() => _playStories(context, widget.jid, widget.name);

  // ---------- "typing…" on the other side ----------
  String _typedText = '';
  String _typingSent = 'paused';
  DateTime _typingAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _typingStop;

  void _sendTyping(String kind) {
    if (widget.jid.endsWith('@g.us')) return;
    if (kind == 'paused' && _typingSent == 'paused') return;
    if (kind == _typingSent && DateTime.now().difference(_typingAt).inSeconds < 4) return;
    _typingSent = kind;
    _typingAt = DateTime.now();
    BotApi.I.chatTyping(widget.jid, kind).catchError((_) {}); // only a hint: never an error on screen
  }

  bool _wrote = false; // something was typed since the chat was opened
  Timer? _draftT;
  void _keepDraft() {
    _draftT?.cancel();
    if (_wrote && _editing == null) Drafts.set(_acc, widget.jid, _text.text, disk: !widget.locked);
  }

  void _onTyped() {
    final t = _text.text;
    if (t == _typedText) return; // only the cursor moved
    _typedText = t;
    _wrote = true;
    _typingStop?.cancel();
    // what is not sent stays as a draft; an edited message is no draft
    _draftT?.cancel();
    if (_editing == null) _draftT = Timer(const Duration(milliseconds: 500), _keepDraft);
    if (t.trim().isEmpty || _editing != null) {
      _sendTyping('paused');
      return;
    }
    _sendTyping('composing');
    _typingStop = Timer(const Duration(seconds: 5), () => _sendTyping('paused'));
  }
  bool _seenOff = false; // "Track online / offline" is off and WhatsApp told nothing: a tap on the line turns it on

  Future<void> _turnOnSeen() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tx('Turn on last seen?')),
        content: Text(tx('Like in WhatsApp: while a chat is open you are online, so you can see the other person online too. When you close the chat you are offline again.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: () => Navigator.pop(d, true), child: Text(tx('Turn on'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await BotApi.I.allowChatOnline(widget.jid);
      if (mounted) {
        setState(() {
          _seen = '';
          _seenOff = false;
        });
      }
      await _loadSeen();
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  String _dayAt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final t = TimeOfDay.fromDateTime(d).format(context);
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return tx('today at {t}', {'t': '$t'});
    if (diff == 1) return tx('yesterday at {t}', {'t': '$t'});
    return '${MaterialLocalizations.of(context).formatShortDate(d)} at $t';
  }

  Future<void> _loadSeen() async {
    if (widget.jid.endsWith('@g.us') || _seenBusy || !mounted) return;
    // the app is in the background: the account must not look online
    final st = WidgetsBinding.instance.lifecycleState;
    if (st != null && st != AppLifecycleState.resumed) return;
    _seenBusy = true;
    String out;
    var off = false;
    try {
      Map<String, dynamic> p;
      try {
        p = await BotApi.I.chatSeen(widget.jid);
      } on BotError catch (e) {
        if (e.code != 'not_found') rethrow;
        p = await BotApi.I.profile(widget.jid); // a server that is not updated yet
      }
      if (!mounted) return;
      final presence = (p['presence'] ?? '').toString();
      final last = (p['lastSeen'] as num?)?.toInt() ?? 0;
      if (p['wait'] != true) _seenWaits = 0;
      if (presence == 'composing') {
        out = tx('typing…');
      } else if (presence == 'recording') {
        out = tx('recording audio…');
      } else if (presence == 'available') {
        out = 'online';
      } else if (last > 0) {
        out = tx('last seen {t}', {'t': _dayAt(last)});
      } else if (p['wait'] == true) {
        // WhatsApp did not say it yet. That is not "hidden": after a while the line says what WhatsApp's own line says.
        out = ++_seenWaits > 4 ? tx('tap here for contact info') : _seen;
      } else if (p['connected'] == false) {
        out = _seen;
      } else if ((p['tracking'] ?? p['trackOnline']) == false) {
        off = true;
        out = tx('tap to see last seen');
      } else {
        // WhatsApp said no: they do not show it to this number, or our own last seen is off (then WhatsApp shows nobody's)
        out = p['mine'] == true ? tx('your own last seen is off') : tx('last seen hidden');
      }
    } catch (_) {
      out = _seen;   // could not ask the server right now: keep what was shown (no wrong message)
      off = _seenOff;
    } finally {
      _seenBusy = false;
    }
    if (mounted && (out != _seen || off != _seenOff)) {
      setState(() {
        _seen = out;
        _seenOff = off;
      });
    }
  }

  static const _senderColors = [Color(0xFF2C8C9E), Color(0xFF0A84FF), Color(0xFFE08A00), Color(0xFF8E5CF6), Color(0xFFE0457B), Color(0xFF1AA6B7)];

  bool _sameDay(int a, int b) {
    final x = DateTime.fromMillisecondsSinceEpoch(a), y = DateTime.fromMillisecondsSinceEpoch(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  String _dayLabel(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final diff = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    if (diff == 0) return tx('Today');
    if (diff == 1) return tx('Yesterday');
    return MaterialLocalizations.of(context).formatMediumDate(d);
  }

  Widget _dayChip(int ms) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: VC.dark ? VC.soft : Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [BoxShadow(color: Colors.black.withAlpha(18), blurRadius: 2, offset: const Offset(0, 1))],
          ),
          child: Text(_dayLabel(ms), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VC.sub)),
        ),
      );

  /// A photo in the chat in its own shape. While it loads, its place is already as big as it will be.
  Widget _photo(Map m, Uint8List? own, double wide) {
    final w = ((m['w'] as num?) ?? 0).toDouble(), h = ((m['h'] as num?) ?? 0).toDouble();
    final most = wide * 1.6, least = wide * .52, px = (wide * MediaQuery.devicePixelRatioOf(context)).round();
    Widget none(_, __, ___) => SizedBox(width: wide, child: _photoMissing('image'));
    final pic = own != null
        ? Image.memory(own, width: wide, cacheWidth: px, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: none)
        : Image.network(
            BotApi.I.mediaUrl(m['id'].toString()),
            headers: BotApi.I.headers,
            width: wide,
            cacheWidth: px,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            loadingBuilder: (_, x, p) => p == null
                ? x
                : Container(
                    width: wide,
                    height: w > 0 && h > 0 ? (wide * h / w).clamp(least, most) : wide * .75,
                    color: Colors.black.withAlpha(VC.dark ? 70 : 14),
                    alignment: Alignment.center,
                    child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)),
                  ),
            errorBuilder: none,
          );
    return GestureDetector(
      onTap: m['go'] != null ? null : () => _showImage(context, m['id'].toString()),
      child: ConstrainedBox(constraints: BoxConstraints(minHeight: least, maxHeight: most), child: pic),
    );
  }

  Widget _photoMissing(String kind) => Container(
        width: kind == 'sticker' ? 120 : 220,
        height: kind == 'sticker' ? 120 : 150,
        decoration: BoxDecoration(color: Colors.black.withAlpha(VC.dark ? 70 : 20), borderRadius: BorderRadius.circular(8)),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(_kindIcon[kind] ?? Icons.image_rounded, size: 34, color: VC.sub),
          const SizedBox(height: 6),
          Text(tr('k_$kind'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VC.sub)),
          Text(tr('mediaGone'), style: TextStyle(fontSize: 11, color: VC.sub)),
        ]),
      );

  /// A sticker was tapped: it is shown big, with everything that can be done with it.
  void _stickerSheet(Map m) => showStickerSheet(context, m['id'].toString(),
      sound: ((m['snd'] as num?) ?? 0).toInt(), keep: !widget.locked, onReply: m['ph'] == true || _shut.isNotEmpty ? null : () => _startReply(m), onSend: _sendSticker, onMake: _newSticker);

  /// The small picture of an answered sticker, photo or video.
  Widget? _quotePic(Map q, {double size = 42}) {
    final id = q['id']?.toString() ?? '';
    final m = _msgs.where((x) => x['id']?.toString() == id).firstOrNull;
    final k = (q['k'] ?? m?['kind'] ?? '').toString();
    if (id.isEmpty || m?['del'] != null || m?['vo'] == true || !const {'sticker', 'image'}.contains(k)) {
      return _kindIcon.containsKey(k) && k != 'text' ? SizedBox(width: 24, height: size, child: Icon(_kindIcon[k], size: 20, color: VC.sub)) : null;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(k == 'image' ? 6 : 0),
      child: Image.network(
        BotApi.I.mediaUrl(id),
        headers: BotApi.I.headers,
        width: size,
        height: size,
        cacheWidth: 130,
        gaplessPlayback: true,
        fit: k == 'image' ? BoxFit.cover : BoxFit.contain,
        loadingBuilder: (_, w, p) => p == null ? w : SizedBox(width: size, height: size),
        errorBuilder: (_, __, ___) => SizedBox(width: 24, height: size, child: Icon(_kindIcon[k], size: 20, color: VC.sub)),
      ),
    );
  }

  Widget _quoteBox(Map q, Color sub, {Color? plain}) {
    final pic = _quotePic(q);
    final box = Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(color: plain ?? Colors.black.withAlpha(VC.dark ? 50 : 14), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 4, color: VC.green),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(q['mine'] == true ? tx('You') : (widget.jid.endsWith('@g.us') ? tx('Reply') : widget.name),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VC.green)),
                Text((q['text'] ?? '').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: sub)),
              ]),
            ),
          ),
          if (pic != null) Padding(padding: const EdgeInsets.all(4), child: Center(child: pic)),
        ]),
      ),
    );
    return box;
  }

  /// "Mentioned you in a status": the picture of the status, a tap opens the status itself.
  Widget _mentionCard(Map m, Color sub) {
    final kind = (m['msk'] ?? '').toString(), there = m['msj'] != null, group = widget.jid.endsWith('@g.us');
    final said = m['fromMe'] == true
        ? (group ? tx('You mentioned this group in a status') : tx('You mentioned them in a status'))
        : (group ? tx('Mentioned this group in a status') : tx('Mentioned you in a status'));
    final words = (m['mst'] ?? '').toString();
    return InkWell(
      key: ValueKey('men-${m['id']}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => _openMention(context, {...m, if (!group) 'msn': widget.name else 'msn': m['who'] ?? ''}),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 46,
            height: 46,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: there ? VC.green : sub.withAlpha(120), width: 2)),
            child: ClipOval(
              child: there && (kind == 'image' || kind == 'video')
                  ? Image.network(kind == 'video' ? thumbUrl(m['id']) : BotApi.I.mediaUrl(m['id'].toString()), headers: BotApi.I.headers, fit: BoxFit.cover, cacheWidth: 140, gaplessPlayback: true, errorBuilder: (_, __, ___) => Icon(Icons.alternate_email_rounded, size: 22, color: sub))
                  : Icon(Icons.alternate_email_rounded, size: 22, color: there ? VC.green : sub),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(said, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: VC.text)),
              if (words.isNotEmpty) Text(words, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: sub)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bubble(Map m, bool first) {
    final me = m['fromMe'] == true;
    final men = m['ms'] != null; // somebody was mentioned in a status: its own card, not a photo message
    final kind = men ? 'text' : (m['kind'] ?? 'text').toString();
    final deleted = m['del'] != null;
    final text0 = men ? '' : kind == 'text' ? (m['text'] ?? '').toString() : (m['caption'] ?? '').toString();
    // a chat in two languages: big in the reader's language, small what was written
    final other = deleted || text0.isEmpty || _tr == null ? '' : me ? ChatLang.typed(text0) : ChatLang.inOf(text0, _tr!.$2) ?? '';
    final text = deleted ? tx('🚫 You deleted this message') : other.isNotEmpty && !me ? other : text0;
    final q = m['q'] is Map ? m['q'] as Map : null;
    final hist = m['hist'] is List ? m['hist'] as List : const [];
    final edited = m['edited'] != null && !deleted;
    final at = ((m['at'] as num?) ?? 0).toInt();
    final who = (m['who'] ?? '').toString();
    // ours: a light tint of the app's colour, so that everything inside (bars, buttons, links) stays easy to see on it
    final bg = me ? VC.mine : VC.theirs;
    final ink = VC.text;
    final sub = VC.dark ? const Color(0xFFD2CEC6) : const Color(0xFF544C41);
    const r = Radius.circular(20), near = Radius.circular(7);
    // a photo or a video without words fills its bubble to the edge, and the time lies on it (like in WhatsApp)
    final bare = !deleted && text.isEmpty && q == null && (who.isEmpty || me || !first) && (kind == 'image' || (kind == 'video' && m['ptv'] != true)) && (m['go'] == null || m['mem'] is Uint8List) && m['vo'] != true;
    final shape = BorderRadius.only(topLeft: !me && !first ? near : r, topRight: me && !first ? near : r, bottomLeft: r, bottomRight: r);
    final wide = math.min(280.0, MediaQuery.sizeOf(context).width * .68);
    final own = m['mem'] is Uint8List ? m['mem'] as Uint8List : kind == 'image' ? _pics[m['id']?.toString()] : null;
    Widget stamp(Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
          if (m['vo'] == true) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.visibility_rounded, size: 12, color: c)),
          if (edited)
            GestureDetector(
              onTap: hist.isEmpty ? null : () => _showEdits(m),
              child: Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Text(hist.isEmpty ? 'edited' : tx('edited · see before'), style: TextStyle(fontSize: 11, color: hist.isEmpty ? c : VC.green, fontStyle: FontStyle.italic)),
              ),
            ),
          Text(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(at)).format(context), style: TextStyle(fontSize: 11.5, color: c)),
          if (me) ...[
            const SizedBox(width: 3),
            _ticks(m['st'], c),
          ],
        ]);
    final link = deleted || kind != 'text' || m['go'] != null ? '' : m['lp'] is Map ? '${(m['lp'] as Map)['u']}' : firstLink(text0);
    final card = m['lp'] is Map || inviteOf(link).isNotEmpty ? link : ''; // the picture and the title of a link
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.76),
      clipBehavior: bare ? Clip.antiAlias : Clip.none,
      padding: bare ? EdgeInsets.zero : kind == 'image' || kind == 'sticker' || kind == 'video' ? const EdgeInsets.fromLTRB(4, 4, 4, 5) : const EdgeInsets.fromLTRB(13, 8, 13, 6),
      decoration: BoxDecoration(
        color: kind == 'sticker' ? Colors.transparent : bg,
        borderRadius: shape,
        boxShadow: kind == 'sticker' ? null : [BoxShadow(color: Colors.black.withAlpha(20), blurRadius: 1.5, offset: const Offset(0, 1))],
      ),
      child: bare
          ? Stack(children: [
              kind == 'image' ? _photo(m, own, wide) : VideoBubble(m: m, width: wide, radius: 0, onPlay: () => _playVideo(context, m['id'].toString())),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    height: 44,
                    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0x80000000)])),
                  ),
                ),
              ),
              Positioned(right: 10, bottom: 7, child: stamp(Colors.white)),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (who.isNotEmpty && !me && first)
          Padding(
            padding: const EdgeInsets.only(bottom: 2, left: 2),
            child: Text(who, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _senderColors[who.hashCode.abs() % _senderColors.length])),
          ),
        if (m['ms'] != null && !deleted) _mentionCard(m, sub),
        if (q != null && !deleted)
          GestureDetector(
            // a tap goes to the message that was answered
            onTap: q['id'] == null ? null : () => _goTo(q['id'].toString()),
            child: _quoteBox(q, sub, plain: kind == 'sticker' ? bg : null),
          ),
        if (!deleted && kind != 'image' && own != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: ClipRRect(borderRadius: BorderRadius.circular(kind == 'sticker' ? 0 : 8), child: Image.memory(own, width: kind == 'sticker' ? StickerBubble.size : 220, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => _photoMissing(kind))),
          )
        else if (!deleted && kind == 'sticker' && m['id'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque, // also while its picture is still on the way
              onTap: m['kept'] != null ? null : () => _stickerSheet(m),
              child: StickerBubble(key: ValueKey('stk-${m['id']}'), id: (m['kept'] ?? m['id']).toString(), sound: ((m['snd'] as num?) ?? 0).toInt(), keep: !widget.locked),
            ),
          )
        else if (!deleted && m['go'] != null && kind != 'text' && (kind != 'image' || own == null))
          _mediaChip(kind, m)
        else if (!deleted && kind == 'video' && m['id'] != null)
          Padding(padding: const EdgeInsets.only(bottom: 3), child: VideoBubble(m: m, width: m['ptv'] == true ? 220 : wide, radius: 16, onPlay: () => _playVideo(context, m['id'].toString())))
        else if (!deleted && kind == 'document' && m['id'] != null)
          Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: DocBubble(m: m, ink: ink, sub: sub, onOpen: () => _saveMedia(context, m['id'].toString(), kind: kind, name: (m['file'] ?? '').toString(), open: true)))
        else if (!deleted && kind == 'location' && m['loc'] is Map)
          PlaceBubble(m: m, ink: ink, sub: sub)
        else if (!deleted && kind == 'contact' && m['ct'] is List && (m['ct'] as List).isNotEmpty)
          ContactBubble(m: m, ink: ink, sub: sub, onTap: (n, name) => showNumberMenu(context, n, name: name))
        else if (!deleted && kind == 'poll' && m['poll'] is Map)
          PollBubble(m: m, ink: ink, sub: sub)
        else if (!deleted && kind == 'image')
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: _photo(m, own, wide)),
          )
        else if (!deleted && kind == 'audio' && m['id'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: _VoiceBubble(id: m['id'].toString(), secs: ((m['secs'] as num?) ?? 0).toInt(), me: me, heard: m['pt'] != null),
          )
        else if (!deleted && kind != 'text')
          InkWell(
            onTap: m['id'] == null ? null : (kind == 'video' ? () => _playVideo(context, m['id'].toString()) : () => _saveMedia(context, m['id'].toString(), kind: kind)),
            child: _mediaChip(kind, m),
          ),
        if (card.isNotEmpty) LinkCard(m: m, link: card, width: wide, ink: ink, sub: sub, onTap: () => _tapLink(card)),
        if (text.isNotEmpty)
          Padding(
            padding: kind == 'image' || kind == 'video' ? const EdgeInsets.fromLTRB(5, 0, 5, 0) : EdgeInsets.zero,
            child: deleted
                ? Text(text, style: TextStyle(fontSize: 16, color: sub, height: 1.3, fontStyle: FontStyle.italic))
                : _LinkText(
                    text: text,
                    style: TextStyle(fontSize: 16, color: ink, height: 1.32),
                    linkColor: VC.dark ? const Color(0xFF7CCDF5) : const Color(0xFF02689A),
                    onOpen: _tapLink,
                    onNumber: (n) => showNumberMenu(context, n),
                  ),
          ),
        if (other.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.only(top: 5),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: sub.withAlpha(70)))),
            child: Text(me ? other : text0, style: TextStyle(fontSize: 14, height: 1.35, color: sub)),
          ),
        const SizedBox(height: 1),
        if (kind == 'image' || (kind == 'video' && m['ptv'] != true))
          SizedBox(width: wide, child: Padding(padding: const EdgeInsets.only(right: 6, bottom: 1), child: Align(alignment: Alignment.centerRight, child: stamp(sub))))
        else
          Align(alignment: Alignment.centerRight, widthFactor: 1, child: stamp(sub)),
      ]),
    );
    final picked = _selIds.contains(m['id']?.toString());
    final full = deleted || m['re'] is! Map || (m['re'] as Map).isEmpty
        ? bubble
        : Column(crossAxisAlignment: me ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [bubble, _reactPill(m, me)]);
    // swipe the message to the right = reply to it
    final tappable = SwipeReply(
      onReply: deleted || _shut.isNotEmpty || _selIds.isNotEmpty || m['go'] != null ? null : () => _startReply(m),
      child: GestureDetector(
        onTap: m['go'] != null && m['st'] == -1 ? () => _again(m) : null,
        onLongPressStart: deleted || m['go'] != null || picked ? null : (d) => _select(m, d.globalPosition),
        onTapUp: _selIds.isEmpty || deleted || m['go'] != null
            ? null
            : (d) => picked ? _unselect(m) : _select(m, d.globalPosition),
        // while a message is picked, a tap picks and never opens a photo or a link
        child: AbsorbPointer(absorbing: _selIds.isNotEmpty, child: full),
      ),
    );
    const tail = SizedBox(width: 8);
    // next to a photo, a video or a sticker: send it on
    final on = const {'image', 'video', 'sticker'}.contains(kind) && m['go'] == null && m['id'] != null && _canForward(m) && _selIds.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Material(
              color: Colors.black.withAlpha(VC.dark ? 70 : 28),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _forward([m]),
                child: Padding(padding: const EdgeInsets.all(7), child: Transform.flip(flipX: true, child: Icon(Icons.reply_all_rounded, size: 19, color: VC.dark ? Colors.white : VC.text, semanticLabel: tx('Forward')))),
              ),
            ),
          )
        : null;
    return Container(
      color: picked || (_atId.isNotEmpty && m['id']?.toString() == _atId) ? VC.green.withAlpha(45) : null,
      padding: EdgeInsets.only(top: first ? 6 : 1.5, bottom: 1.5),
      child: Row(
        mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: on == null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: me ? [if (on != null) on, Flexible(child: tappable), tail] : [tail, Flexible(child: tappable), if (on != null) on],
      ),
    );
  }

  Widget _mediaChip(String kind, Map m) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_kindIcon[kind] ?? Icons.attach_file_rounded, size: 20, color: VC.green),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              m['file']?.toString() ?? (m['secs'] != null ? '${tr('k_$kind')} · ${m['secs']}s' : tr('k_$kind')),
              style: TextStyle(fontSize: 13.5, color: VC.dark ? Colors.white70 : const Color(0xFF54656F), fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final group = widget.jid.endsWith('@g.us');
    final sel = _sels, shown = _all;
    return PopScope(
      canPop: sel.isEmpty && !_panel.open,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        sel.isNotEmpty ? _unselect() : _panel.back();
      },
      child: Scaffold(
      appBar: sel.isNotEmpty ? _selBar(sel) : AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: _openProfile,
          child: Row(children: [
            GestureDetector(
              onTap: _storyAt > 0 ? _stories : _openProfile,
              child: _StoryRing(at: _storyAt, jid: widget.jid, child: _Avatar(_newName ?? widget.name, group: group, size: _storyAt > 0 ? 32 : 40, jid: widget.jid)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(_newName ?? widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                if (!group)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _seenOff ? _turnOnSeen : null,
                    child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: Text(
                      _line,
                      key: ValueKey(_line),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _act.isNotEmpty || _seenOff || _seen == 'online' || _seen == tx('typing…') || _seen == tx('recording audio…') ? VC.green : VC.sub),
                    ),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [
          Tooltip(
            message: tx('Translate this chat'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Material(
                color: _tr == null ? Colors.transparent : VC.green,
                borderRadius: BorderRadius.circular(21),
                child: InkWell(
                  key: const ValueKey('tr-chat'),
                  borderRadius: BorderRadius.circular(21),
                  onTap: _pickLang,
                  child: Container(
                    height: 42,
                    constraints: const BoxConstraints(minWidth: 42),
                    padding: EdgeInsets.symmetric(horizontal: _tr == null ? 0 : 12),
                    child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.translate_rounded, size: 20, color: _tr == null ? VC.text : VC.on),
                      if (_tr != null) Padding(padding: const EdgeInsets.only(left: 6), child: Text(_tr!.$1.substring(0, 2).toUpperCase(), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: VC.on))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'profile') _openProfile();
              if (v == 'block') _block();
              if (v == 'disappear') _disappearing();
              if (v == 'contact') _addContact();
              if (v == 'leave') {
                _leaveGroup(context, widget.jid, widget.name).then((left) {
                  if (left && mounted) Navigator.of(context).pop();
                });
              }
            },
            itemBuilder: (_) => [
              if (!group) PopupMenuItem(value: 'profile', child: Text(tr('viewProfile'))),
              if (_saved != null) PopupMenuItem(value: 'contact', child: Text(_saved! ? tx('Edit contact') : tx('Add to contacts'))),
              PopupMenuItem(value: 'disappear', child: Text(tr('disappearing'))),
              if (!group) PopupMenuItem(value: 'block', child: Text(tr('block'))),
              if (group) PopupMenuItem(value: 'leave', child: Text(tx('Leave group'), style: TextStyle(color: VC.red))),
            ],
          ),
        ],
      ),
      body: SizedBox.expand(
        child: Column(children: [
          if (_saved == false && !_barClosed)
            Material(
              color: VC.card,
              child: InkWell(
                onTap: _addContact,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
                  child: Row(children: [
                    Icon(Icons.person_add_alt_1_rounded, color: VC.green, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(tx('Add to contacts'), style: TextStyle(color: VC.green, fontWeight: FontWeight.w700))),
                    IconButton(tooltip: tx('Close'), onPressed: () => setState(() => _barClosed = true), icon: Icon(Icons.close_rounded, size: 19, color: VC.sub)),
                  ]),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: VC.green))
                : _error != null
                    ? Center(child: Text(_error!, style: TextStyle(color: VC.sub)))
                    : Stack(key: _listKey, children: [
                        NotificationListener<ScrollStartNotification>(
                        onNotification: (n) {
                          if (n.dragDetails != null && _reactOn) setState(() => _reactOn = false); // the message moved away from its reactions; more can be picked
                          return false;
                        },
                        child: ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                        itemCount: shown.length,
                        itemBuilder: (_, ri) {
                          _seenLow = ri;
                          final i = shown.length - 1 - ri;
                          final m = shown[i];
                          final at = ((m['at'] as num?) ?? 0).toInt();
                          final prev = i > 0 ? shown[i - 1] : null;
                          final pAt = ((prev?['at'] as num?) ?? 0).toInt();
                          final newDay = prev == null || !_sameDay(pAt, at);
                          final first = prev == null || newDay || prev['fromMe'] != m['fromMe'] || (prev['who'] ?? '') != (m['who'] ?? '');
                          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (newDay && at > 0) _dayChip(at),
                            _atId.isNotEmpty && m['id']?.toString() == _atId ? KeyedSubtree(key: _atKey, child: _bubble(m, first)) : _bubble(m, first),
                          ]);
                        },
                      )),
                        if (_reactOn && sel.length == 1 && sel.first['ph'] != true) _reactBar(sel.first),
                        Positioned(
                          right: 12,
                          bottom: 10,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _showDown,
                            builder: (_, show, __) => AnimatedScale(
                              scale: show ? 1 : 0,
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutBack,
                              child: Material(
                                color: VC.dialog,
                                elevation: 3,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: _toBottom,
                                  child: Padding(
                                    padding: const EdgeInsets.all(9),
                                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 28, color: VC.dark ? Colors.white70 : const Color(0xFF54656F)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ]),
          ),
          if (_replyTo != null || _editing != null) _composerBanner(),
          if (_editing == null && _tr == null && !_recording && _shut.isEmpty) LinkDraft(text: _text, off: _noCard),
          if (_tr != null && _editing == null && !_recording && _text.text.trim().isNotEmpty) _trStrip(),
          if (_shut.isNotEmpty)
            Container(
              width: double.infinity,
              color: VC.card,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 17),
                  child: Text(tx(_shut == 'left' ? 'You are not in this group any more' : 'Only admins can send messages'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VC.sub)),
                ),
              ),
            )
          else SafeArea(
            top: false,
            bottom: !_panel.open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: _recording
                      ? Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(26)),
                          child: Row(children: [
                            const _BlinkDot(),
                            const SizedBox(width: 8),
                            Text('${(_recSecs ~/ 60).toString().padLeft(2, '0')}:${(_recSecs % 60).toString().padLeft(2, '0')}${_recOnce ? '  ·  1×' : ''}',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(width: 10),
                            Expanded(child: SizedBox(height: 30, child: RepaintBoundary(child: CustomPaint(painter: _WavePainter(_levels, VC.green), size: Size.infinite)))),
                            TextButton(onPressed: () => _stopRec(send: false), child: Text(tr('cancel'))),
                          ]),
                        )
                      : Container(
                    // WhatsApp-style pill: sticker/emoji on the left, then the text, then the clip and the camera on the right
                    decoration: BoxDecoration(
                      color: VC.dialog,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [BoxShadow(color: Colors.black.withAlpha(22), blurRadius: 3, offset: const Offset(0, 1))],
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      SizedBox(
                        width: 42,
                        height: 48,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          onPressed: _panel.toggle,
                          icon: Icon(_panel.open ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined, color: VC.sub, size: 24),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _text,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 5,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: tr('typeMessage'),
                            isDense: true,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 13),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 40,
                        height: 48,
                        child: IconButton(padding: EdgeInsets.zero, onPressed: _sending ? null : _attach, icon: Icon(Icons.attach_file_rounded, color: VC.sub, size: 23)),
                      ),
                      SizedBox(
                        width: 44,
                        height: 48,
                        child: IconButton(padding: EdgeInsets.zero, onPressed: _sending ? null : _camera, icon: Icon(Icons.photo_camera_rounded, color: VC.sub, size: 23)),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(width: 6),
                ListenableBuilder(
                  listenable: _text,
                  builder: (_, __) {
                    final hasText = _text.text.trim().isNotEmpty || _editing != null;
                    final mic = !hasText;
                    return GestureDetector(
                      // hold the mic = record and let go to send it as a one-time voice message
                      onLongPressStart: mic && !_sending && !_recording ? (_) => _startRec(once: true) : null,
                      onLongPressEnd: mic && _recording && _recOnce ? (_) => _stopRec() : null,
                      // the ring is always here (invisible when not recording), so holding the button is not interrupted
                      child: ValueListenableBuilder<List<double>>(
                        valueListenable: _levels,
                        builder: (_, l, button) {
                          final v = _recording && l.isNotEmpty ? l.last : 0.0;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 110),
                            decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                              BoxShadow(color: const Color(0xFFFF3B30).withAlpha(_recording ? 70 : 0), spreadRadius: _recording ? 2 + 12 * v : 0),
                            ]),
                            child: button,
                          );
                        },
                        child: SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: _recording ? const Color(0xFFFF3B30) : VC.green),
                          onPressed: _sending ? null : (mic ? (_recording ? () => _stopRec() : () => _startRec()) : _send),
                          icon: _sending
                              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on))
                              : Icon(_editing != null ? Icons.check_rounded : (mic ? (_recording ? Icons.send_rounded : Icons.mic_rounded) : Icons.send_rounded), color: VC.on, size: 22),
                        ),
                      ),
                      ),
                    );
                  },
                ),
              ]),
            ),
          ),
          ChatPanel(control: _panel, text: _text, onSticker: _sendSticker, onMake: _newSticker),
        ]),
      ),
      ),
    );
  }
}

/// Forward messages: up to 5 chats, and a few words that go as their own message under them.
class _ForwardSheet extends StatefulWidget {
  final String jid;
  final List<String> ids;
  const _ForwardSheet({required this.jid, required this.ids});
  @override
  State<_ForwardSheet> createState() => _ForwardSheetState();
}

class _ForwardSheetState extends State<_ForwardSheet> {
  List<Map>? _chats;
  final _to = <String, String>{}; // jid -> name
  final _q = TextEditingController(), _caption = TextEditingController();
  bool _busy = false;
  String? _err0;

  @override
  void initState() {
    super.initState();
    BotApi.I.api('/api/chats', query: {'locked': '0', 'archived': '0'}).then((r) {
      if (mounted) setState(() => _chats = ((r['chats'] as List?) ?? []).cast<Map>());
    }, onError: (Object e) {
      if (mounted) setState(() => _err0 = _err(e));
    });
  }

  @override
  void dispose() {
    _q.dispose();
    _caption.dispose();
    super.dispose();
  }

  void _toggle(Map m) {
    final j = m['jid'].toString();
    if (!_to.containsKey(j) && _to.length >= 5) {
      setState(() => _err0 = tx('You can forward to 5 chats at a time.'));
      return;
    }
    setState(() {
      _err0 = null;
      _to.containsKey(j) ? _to.remove(j) : _to[j] = m['name'].toString();
    });
  }

  Future<void> _send() async {
    if (_busy || _to.isEmpty) return;
    setState(() {
      _busy = true;
      _err0 = null;
    });
    try {
      final r = await BotApi.I.api('/api/chat/forward', body: {'jid': widget.jid, 'id': widget.ids.first, if (widget.ids.length > 1) 'ids': widget.ids, 'to': _to.keys.toList(), 'caption': _caption.text.trim()});
      if (mounted) Navigator.pop(context, (r['sent'] as num?)?.toInt() ?? _to.length);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err0 = _err(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final l = (_chats ?? const <Map>[]).where((m) => q.isEmpty || m['name'].toString().toLowerCase().contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: math.max(320, MediaQuery.sizeOf(context).height * 0.75 - MediaQuery.viewInsetsOf(context).bottom),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(children: [
                Expanded(child: Text(tx('Forward to'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                Text('${_to.length}/5', style: TextStyle(color: VC.sub)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                controller: _q,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: tx('Search'), prefixIcon: const Icon(Icons.search_rounded), isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none), filled: true, fillColor: VC.card),
              ),
            ),
            Expanded(
              child: _chats == null
                  ? Center(child: _err0 == null ? CircularProgressIndicator(color: VC.green) : Text(_err0!))
                  : ListView.builder(
                      itemCount: l.length,
                      itemBuilder: (_, i) {
                        final m = l[i], on = _to.containsKey(m['jid'].toString());
                        return ListTile(
                          leading: _Avatar(m['name'].toString(), size: 40, group: m['group'] == true, jid: m['jid']?.toString()),
                          title: Text(m['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Icon(on ? Icons.check_circle_rounded : Icons.circle_outlined, color: on ? VC.green : VC.chevron),
                          onTap: () => _toggle(m),
                        );
                      },
                    ),
            ),
            if (_err0 != null && _chats != null) Padding(padding: const EdgeInsets.all(6), child: Text(_err0!, textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontSize: 13))),
            if (_to.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Column(children: [
                  Align(alignment: Alignment.centerLeft, child: Text(_to.values.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub))),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _caption,
                        minLines: 1,
                        maxLines: 3,
                        maxLength: 1000,
                        decoration: InputDecoration(hintText: tx('Add a message'), counterText: '', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none), filled: true, fillColor: VC.card),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: VC.green),
                      tooltip: tr('send'),
                      onPressed: _busy ? null : _send,
                      icon: _busy ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on)) : Icon(Icons.send_rounded, color: VC.on),
                    ),
                  ]),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Make a poll, like WhatsApp: a question and 2 to 12 options. Returns {name, options}.
class _PollDialog extends StatefulWidget {
  const _PollDialog();
  @override
  State<_PollDialog> createState() => _PollDialogState();
}

class _PollDialogState extends State<_PollDialog> {
  final _q = TextEditingController();
  final _opts = [TextEditingController(), TextEditingController()];

  @override
  void dispose() {
    _q.dispose();
    for (final c in _opts) c.dispose();
    super.dispose();
  }

  void _ok() {
    final name = _q.text.trim();
    final options = _opts.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList();
    if (name.isEmpty || options.length < 2) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(tr('pollNeed'))));
      return;
    }
    Navigator.pop(context, {'name': name, 'options': options});
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('attachPoll')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _q, maxLength: 300, decoration: InputDecoration(labelText: tr('pollQuestion'))),
          for (var i = 0; i < _opts.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Expanded(child: TextField(controller: _opts[i], maxLength: 100, decoration: InputDecoration(labelText: '${tr('pollOption')} ${i + 1}', counterText: ''))),
                if (_opts.length > 2)
                  IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => setState(() => _opts.removeAt(i).dispose())),
              ]),
            ),
          if (_opts.length < 12)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 20),
                label: Text(tr('pollAddOption')),
                onPressed: () => setState(() => _opts.add(TextEditingController())),
              ),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green), onPressed: _ok, child: Text(tr('send'))),
      ],
    );
  }
}

/// The red dot that blinks while a voice message is recorded.
class _BlinkDot extends StatefulWidget {
  const _BlinkDot();
  @override
  State<_BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<_BlinkDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: 0.2, end: 1).animate(_c),
        child: const Icon(Icons.fiber_manual_record_rounded, color: Color(0xFFFF3B30), size: 16),
      );
}

/// Live sound bars while recording: the newest on the right, tall = loud. It follows the real microphone level.
class _WavePainter extends CustomPainter {
  final ValueNotifier<List<double>> levels;
  final Color color;
  _WavePainter(this.levels, this.color) : super(repaint: levels);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final l = levels.value;
    var x = size.width - 2;
    for (var i = l.length - 1; x > 1; i--, x -= 5.5) {
      final h = i >= 0 ? 3 + l[i] * (size.height - 6) : 3.0;
      p.color = color.withAlpha(i >= 0 ? 255 : 70);
      canvas.drawLine(Offset(x, (size.height - h) / 2), Offset(x, (size.height + h) / 2), p);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => old.color != color;
}

// ======================= Deleted messages =======================
class DeletedPage extends StatelessWidget {
  const DeletedPage({super.key});
  @override
  Widget build(BuildContext context) => _ListPage(
        title: tr('tDeleted'),
        empty: tr('noItems'),
        load: () async => (((await BotApi.I.api('/api/deleted'))['deleted'] as List?) ?? []).cast<Map>(),
        item: (c, m, _) {
          final kind = (m['kind'] ?? 'text').toString();
          final text = (m['text'] ?? '').toString();
          final chat = (m['chat'] ?? '').toString();
          return _row(
            lead: _Avatar(m['name'].toString(), size: 40, jid: m['who']?.toString() ?? m['jid']?.toString()),
            title: m['name'].toString() + (m['group'] == true && chat.isNotEmpty ? '  ·  $chat' : ''),
            sub: text.isNotEmpty ? text : tr('k_$kind'),
            trail: _ago(c, ((m['at'] as num?) ?? 0).toInt()),
            trailing: kind != 'text' ? Icon(_kindIcon[kind] ?? Icons.attach_file_rounded, size: 16, color: VC.sub) : Icon(Icons.copy_rounded, size: 15, color: VC.sub),
            onLongPress: text.isEmpty ? null : () => _copyText(c, text),
            onTap: kind == 'text'
                ? () => _copyText(c, text)
                : m['id'] == null
                ? null
                : kind == 'image' || kind == 'sticker'
                    ? () => _showImage(c, m['id'].toString())
                    : kind == 'video'
                        ? () => _playVideo(c, m['id'].toString())
                        : kind == 'audio'
                            ? () => _playAudio(c, m['id'].toString())
                            : kind == 'document'
                                ? () => _saveMedia(c, m['id'].toString(), kind: 'document')
                                : null,
          );
        },
      );
}

/// Messages I deleted "for me" on the phone. The bot had kept them, so they can still be read here.
class DeletedForMePage extends StatelessWidget {
  const DeletedForMePage({super.key});

  Future<void> _clear(BuildContext c, VoidCallback reload) async {
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(tx('Clear this list?')),
        content: Text(tx('These messages are removed from this list for good.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(d, true), child: Text(tx('Delete all'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await BotApi.I.api('/api/deleted', body: {'me': true, 'clear': true});
      reload();
    } catch (e) {
      if (c.mounted) _toast(c, _err(e));
    }
  }

  void _full(BuildContext c, Map m) {
    final text = (m['text'] ?? '').toString();
    final kind = (m['kind'] ?? 'text').toString();
    final id = m['id'].toString();
    final open = switch (kind) {
      'image' || 'sticker' => () => _showImage(c, id),
      'video' => () => _playVideo(c, id),
      'audio' => () => _playAudio(c, id),
      'document' => () => _saveMedia(c, id, kind: 'document'),
      _ => null,
    };
    if (text.isEmpty) {
      open?.call();
      return;
    }
    final sent = ((m['sentAt'] as num?) ?? 0).toInt();
    showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(m['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (sent > 0)
              Text(
                '${m['me'] == true ? tr('you') : (m['from'] ?? '').toString().isNotEmpty ? m['from'] : m['name']} · ${MaterialLocalizations.of(c).formatShortDate(DateTime.fromMillisecondsSinceEpoch(sent))} ${TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(sent)).format(c)}',
                style: TextStyle(color: VC.sub, fontSize: 12.5),
              ),
            const SizedBox(height: 8),
            SelectableText(text, style: const TextStyle(fontSize: 15, height: 1.4)),
          ]),
        ),
        actions: [
          if (open != null)
            TextButton(
              onPressed: () {
                Navigator.pop(d);
                open();
              },
              child: Text(tx('Open')),
            ),
          TextButton(onPressed: () => _copyText(d, text), child: Text(tr('copy'))),
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('done'))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _ListPage(
        title: tx('Deleted for me'),
        empty: tx('Nothing here yet. When you delete a message "for me" on your phone, it shows up here.'),
        autoRefresh: const Duration(seconds: 15),
        load: () async => (((await BotApi.I.api('/api/deleted', query: {'me': '1'}))['deleted'] as List?) ?? []).cast<Map>().where((m) => m.containsKey('me')).toList(),
        header: (c, reload) => [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 0, 8),
            child: Row(children: [
              Expanded(
                child: Text(tx('Messages the bot had received before you deleted them. From before the bot was linked, only those that somebody replied to.'), style: TextStyle(color: VC.sub, fontSize: 12.5)),
              ),
              IconButton(tooltip: tx('Delete all'), onPressed: () => _clear(c, reload), icon: Icon(Icons.delete_sweep_outlined, color: VC.red)),
            ]),
          ),
        ],
        item: (c, m, _) {
          final kind = (m['kind'] ?? 'text').toString();
          final text = (m['text'] ?? '').toString();
          final from = m['me'] == true ? tr('you') : (m['group'] == true ? (m['from'] ?? '').toString() : '');
          final body = text.isNotEmpty ? text : tr('k_$kind');
          return _row(
            lead: _Avatar(m['name'].toString(), size: 40, group: m['group'] == true, jid: m['jid']?.toString()),
            title: m['name'].toString(),
            sub: from.isEmpty ? body : '$from: $body',
            trail: _ago(c, ((m['at'] as num?) ?? 0).toInt()),
            trailing: m['quote'] == true ? Icon(Icons.reply_rounded, size: 16, color: VC.sub) : kind != 'text' ? Icon(_kindIcon[kind] ?? Icons.attach_file_rounded, size: 16, color: VC.sub) : null,
            onLongPress: text.isEmpty ? null : () => _copyText(c, text),
            onTap: () => _full(c, m),
          );
        },
      );
}

/// Shown after a photo / video / sticker is picked: what will be sent, an optional caption, and a Send button.
/// Pops the caption text and "view once" when Send is tapped, null when cancelled.
class _MediaPreview extends StatefulWidget {
  final String kind, name, caption;
  final Uint8List bytes;
  final bool once;
  const _MediaPreview({required this.kind, required this.bytes, required this.name, required this.once, required this.caption});
  @override
  State<_MediaPreview> createState() => _MediaPreviewState();
}

class _MediaPreviewState extends State<_MediaPreview> {
  late final TextEditingController _cap = TextEditingController(text: widget.caption);
  late bool _once = widget.once;

  @override
  void dispose() {
    _cap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.kind == 'video';
    final mb = (widget.bytes.length / 1048576).toStringAsFixed(1);
    return Dialog(
      backgroundColor: VC.dialog,
      insetPadding: const EdgeInsets.all(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: video
                  ? Container(
                      height: 160,
                      width: double.infinity,
                      color: VC.soft,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.videocam_rounded, size: 44, color: VC.green),
                        const SizedBox(height: 8),
                        Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('$mb MB', style: TextStyle(color: VC.sub, fontSize: 12.5)),
                      ]),
                    )
                  : Image.memory(widget.bytes, fit: BoxFit.contain),
            ),
          ),
          if (_once)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.filter_1_rounded, size: 16, color: VC.green),
                const SizedBox(width: 6),
                Text(tr('sendOnce'), style: TextStyle(color: VC.green, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ]),
            ),
          if (widget.kind != 'sticker') ...[
            const SizedBox(height: 10),
            TextField(
              controller: _cap,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                hintText: tx('Add a caption…'),
                filled: true,
                fillColor: VC.soft,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(children: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
            const Spacer(),
            if (widget.kind != 'sticker')
              IconButton(
                key: const ValueKey('view-once'),
                tooltip: tr('sendOnce'),
                onPressed: () => setState(() => _once = !_once),
                icon: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: _once ? VC.green : null, border: Border.all(color: _once ? VC.green : VC.sub, width: 1.8)),
                  child: Text('1', style: TextStyle(color: _once ? VC.on : VC.sub, fontSize: 13, height: 1, fontWeight: FontWeight.w800)),
                ),
              ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on),
              onPressed: () => Navigator.pop(context, (_cap.text, _once)),
              icon: const Icon(Icons.send_rounded, size: 18),
              label: Text(tx('Send')),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// A WhatsApp-style voice message inside the chat: a play/pause button, a waveform that fills as it plays, and the time.
/// It fetches the voice once with the app's login and plays it from a temp file; nothing is sent to WhatsApp.
class _VoiceBubble extends StatefulWidget {
  final String id;
  final int secs;
  final bool me, heard; // heard: the other person played it, so the microphone is blue
  const _VoiceBubble({required this.id, required this.secs, required this.me, this.heard = false});
  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble> {
  VideoPlayerController? _vc;
  File? _file;
  bool _loading = false;
  bool _gone = false;
  String? _error;

  @override
  void dispose() {
    _gone = true;
    _vc?.dispose();
    final f = _file;
    if (f != null) f.delete().catchError((_) => f);
    super.dispose();
  }

  Future<void> _toggle() async {
    final vc = _vc;
    if (vc != null) {
      if (vc.value.isPlaying) {
        await vc.pause();
      } else {
        if (vc.value.duration > Duration.zero && vc.value.position >= vc.value.duration) await vc.seekTo(Duration.zero);
        await Native.speaker();
        await vc.play();
      }
      if (mounted) setState(() {});
      return;
    }
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final res = await http.get(Uri.parse(BotApi.I.mediaUrl(widget.id)), headers: BotApi.I.headers).timeout(const Duration(minutes: 2));
      if (_gone) return;
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw Exception(res.statusCode == 404 ? tr('mediaGone') : 'HTTP ${res.statusCode}');
      final mime = (res.headers['content-type'] ?? 'audio/ogg').toLowerCase();
      final ext = mime.contains('mpeg') ? 'mp3' : (mime.contains('mp4') || mime.contains('aac')) ? 'm4a' : 'ogg';
      final dir = await Downloads.getTempDir();
      final f = File('$dir/voice-${DateTime.now().millisecondsSinceEpoch}.$ext');
      await f.writeAsBytes(res.bodyBytes);
      _file = f;
      if (_gone) {
        f.delete().catchError((_) => f);
        return;
      }
      final vc2 = VideoPlayerController.file(f);
      await vc2.initialize();
      if (_gone) {
        await vc2.dispose();
        return;
      }
      vc2.addListener(() {
        if (mounted) setState(() {});
      });
      _vc = vc2;
      await Native.speaker();
      await vc2.play();
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _error = _err(e);
      });
    }
  }

  String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final vc = _vc;
    final total = vc?.value.duration ?? Duration(seconds: widget.secs);
    final pos = vc?.value.position ?? Duration.zero;
    final playing = vc?.value.isPlaying ?? false;
    final frac = total.inMilliseconds == 0 ? 0.0 : (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final showSecs = playing || pos > Duration.zero ? pos.inSeconds : (total.inSeconds > 0 ? total.inSeconds : widget.secs);
    final wave = widget.me ? (VC.dark ? const Color(0xFFD2CEC6) : const Color(0xFF9A8258)) : VC.sub;
    return SizedBox(
      width: 218,
      child: Row(children: [
        SizedBox(
          width: 40,
          height: 40,
          child: _error != null
              ? Icon(Icons.error_outline_rounded, color: VC.red, size: 24)
              : _loading
                  ? const Padding(padding: EdgeInsets.all(9), child: CircularProgressIndicator(strokeWidth: 2.4))
                  : IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 36,
                      color: VC.green,
                      icon: Icon(playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                      onPressed: _toggle,
                    ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: 26, child: CustomPaint(size: Size.infinite, painter: _WaveBars(seed: widget.id.hashCode, progress: frac, base: wave, played: VC.green))),
            const SizedBox(height: 3),
            Row(children: [
              Expanded(child: Text(_error ?? _mmss(showSecs), style: TextStyle(fontSize: 11.5, color: _error != null ? VC.red : VC.sub))),
              if (widget.me) Icon(Icons.mic_rounded, size: 15, color: widget.heard ? const Color(0xFF53BDEB) : VC.sub),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// A pretend voice waveform: fixed bars from the message id, split into a played part and the rest.
class _WaveBars extends CustomPainter {
  final int seed;
  final double progress;
  final Color base, played;
  _WaveBars({required this.seed, required this.progress, required this.base, required this.played});

  @override
  void paint(Canvas canvas, Size size) {
    const n = 34;
    final gap = size.width / n;
    var s = seed & 0x7fffffff;
    final p = Paint()..strokeCap = StrokeCap.round..strokeWidth = (gap * 0.5).clamp(1.5, 3.0);
    for (var i = 0; i < n; i++) {
      s = (s * 1103515245 + 12345) & 0x7fffffff;
      final h = 4 + (s % 100) / 100 * (size.height - 6);
      final x = gap * (i + 0.5);
      final y0 = (size.height - h) / 2;
      p.color = (i / n) <= progress ? played : base;
      canvas.drawLine(Offset(x, y0), Offset(x, y0 + h), p);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveBars old) => old.progress != progress || old.base != base || old.played != played;
}

/// Plays a voice message the bot kept: fetched once with the app's login, played from a temp file. Nothing is sent to WhatsApp.
void _playAudio(BuildContext c, String id) => showDialog<void>(context: c, builder: (d) => _AudioViewer(id: id));

class _AudioViewer extends StatefulWidget {
  final String id;
  const _AudioViewer({required this.id});
  @override
  State<_AudioViewer> createState() => _AudioViewerState();
}

class _AudioViewerState extends State<_AudioViewer> {
  VideoPlayerController? _vc;
  File? _file;
  String? _error;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await http.get(Uri.parse(BotApi.I.mediaUrl(widget.id)), headers: BotApi.I.headers).timeout(const Duration(minutes: 2));
      if (_gone) return;
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw Exception(res.statusCode == 404 ? tr('mediaGone') : 'HTTP ${res.statusCode}');
      final mime = (res.headers['content-type'] ?? 'audio/ogg').toLowerCase();
      final ext = mime.contains('mpeg') ? 'mp3' : (mime.contains('mp4') || mime.contains('aac')) ? 'm4a' : 'ogg';
      final dir = await Downloads.getTempDir();
      final f = File('$dir/voice-${DateTime.now().millisecondsSinceEpoch}.$ext');
      await f.writeAsBytes(res.bodyBytes);
      _file = f;
      if (_gone) {
        f.delete().catchError((_) => f);
        return;
      }
      final vc = VideoPlayerController.file(f);
      await vc.initialize();
      if (_gone) {
        await vc.dispose();
        return;
      }
      vc.addListener(() {
        if (mounted) setState(() {});
      });
      _vc = vc;
      await Native.speaker();
      await vc.play();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  @override
  void dispose() {
    _gone = true;
    _vc?.dispose();
    final f = _file;
    if (f != null) {
      f.delete().catchError((_) => f);
    }
    super.dispose();
  }

  String _mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final vc = _vc;
    final total = vc?.value.duration ?? Duration.zero;
    final pos = vc?.value.position ?? Duration.zero;
    final playing = vc?.value.isPlaying ?? false;
    final ended = total > Duration.zero && pos >= total;
    return Dialog(
      backgroundColor: VC.dialog,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_error != null)
            Padding(padding: const EdgeInsets.all(12), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)))
          else if (vc == null)
            Padding(padding: const EdgeInsets.all(24), child: CircularProgressIndicator(color: VC.green))
          else ...[
            Row(children: [
              IconButton(
                iconSize: 38,
                color: VC.green,
                icon: Icon(playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                onPressed: () async {
                  if (playing) {
                    await vc.pause();
                  } else {
                    if (ended) await vc.seekTo(Duration.zero);
                    await Native.speaker();
                    await vc.play();
                  }
                },
              ),
              Expanded(
                child: Slider(
                  activeColor: VC.green,
                  value: total.inMilliseconds == 0 ? 0 : pos.inMilliseconds.clamp(0, total.inMilliseconds).toDouble(),
                  max: total.inMilliseconds == 0 ? 1 : total.inMilliseconds.toDouble(),
                  onChanged: (v) => vc.seekTo(Duration(milliseconds: v.round())),
                ),
              ),
            ]),
            Text('${_mmss(pos)} / ${_mmss(total)}', style: TextStyle(fontSize: 12.5, color: VC.sub)),
          ],
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => _saveMedia(context, widget.id, kind: 'audio'), child: Text(tr('save'))),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('Close'))),
          ]),
        ]),
      ),
    );
  }
}

/// Downloads one media file from the bot server and saves it to the phone (Pictures / Movies / Music → Zanebot).
/// Nothing is sent to WhatsApp, so the sender is never told that it was opened.
/// [name] keeps a document's own file name; [open] shows it in the phone's app for it after saving.
Future<void> _saveMedia(BuildContext c, String id, {String kind = 'image', String name = '', bool open = false}) async {
  const ext = {
    'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'image/gif': 'gif',
    'video/mp4': 'mp4', 'video/3gpp': '3gp', 'video/webm': 'webm',
    'audio/ogg': 'ogg', 'audio/mpeg': 'mp3', 'audio/mp4': 'm4a', 'audio/aac': 'aac',
    'application/pdf': 'pdf',
  };
  File? tmp;
  try {
    final res = await http.get(Uri.parse(BotApi.I.mediaUrl(id)), headers: BotApi.I.headers).timeout(const Duration(minutes: 3));
    if (res.statusCode != 200) throw Exception(res.statusCode == 404 ? tr('mediaGone') : 'HTTP ${res.statusCode}');
    final mime = (res.headers['content-type'] ?? 'image/jpeg').split(';').first.trim();
    final dir = await const MethodChannel('ms/update').invokeMethod<String>('cacheDir') ?? '';
    final e = ext[mime] ?? (mime.contains('/') ? mime.split('/').last.replaceAll(RegExp(r'[^a-z0-9]'), '') : 'bin');
    final own = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    final fileName = own.isNotEmpty && !own.startsWith('.') ? own : 'Zonara-${DateTime.now().millisecondsSinceEpoch ~/ 1000}.$e';
    tmp = File('$dir/$fileName');
    await tmp.writeAsBytes(res.bodyBytes);
    final uri = await const MethodChannel('zane/media').invokeMethod<String>('save', {'path': tmp.path, 'name': fileName, 'mime': mime});
    if (c.mounted) _toast(c, tr('saved'));
    if (open && c.mounted && (uri ?? '').isNotEmpty) await Downloads.openFile(uri!, mime).catchError((_) {}); // no app for this type: it is saved anyway
  } catch (e) {
    try {
      if (tmp != null && await tmp.exists()) await tmp.delete();
    } catch (_) {}
    if (c.mounted) _toast(c, _err(e));
  }
}

/// Plays a video the bot kept (a status, a chat video). It is fetched once with the app's login and played from a temp file.
void _playVideo(BuildContext c, String id) => showDialog<void>(
      context: c,
      barrierColor: Colors.black,
      builder: (d) => _VideoViewer(id: id),
    );

class _VideoViewer extends StatefulWidget {
  final String id;
  const _VideoViewer({required this.id});
  @override
  State<_VideoViewer> createState() => _VideoViewerState();
}

class _VideoViewerState extends State<_VideoViewer> {
  VideoPlayerController? _vc;
  ChewieController? _chewie;
  File? _file;
  String? _error;
  bool _gone = false; // the viewer was closed (back) - nothing may start playing after that

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await http.get(Uri.parse(BotApi.I.mediaUrl(widget.id)), headers: BotApi.I.headers).timeout(const Duration(minutes: 3));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw Exception(res.statusCode == 404 ? tr('mediaGone') : 'HTTP ${res.statusCode}');
      final dir = await Downloads.getTempDir();
      final f = File('$dir/view-${DateTime.now().millisecondsSinceEpoch}.mp4');
      await f.writeAsBytes(res.bodyBytes);
      _file = f;
      if (_gone) {
        f.delete().catchError((_) => f);
        return;
      }
      final vc = VideoPlayerController.file(f);
      await vc.initialize();
      if (_gone) {
        await vc.dispose();
        return;
      }
      _vc = vc;
      await Native.speaker();
      _chewie = ChewieController(videoPlayerController: vc, autoPlay: true, looping: false, allowFullScreen: true, allowMuting: true);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  @override
  void dispose() {
    _gone = true;
    _chewie?.dispose();
    _vc?.dispose();
    final f = _file;
    if (f != null) {
      f.delete().catchError((_) => f);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        Center(
          child: _error != null
              ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center))
              : _chewie == null
                  ? const CircularProgressIndicator(color: Colors.white)
                  : AspectRatio(aspectRatio: _vc!.value.aspectRatio, child: Chewie(controller: _chewie!)),
        ),
        Positioned(right: 4, top: 4, child: SafeArea(child: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.white)))),
        Positioned(
          left: 4,
          top: 4,
          child: SafeArea(child: IconButton(tooltip: tr('save'), onPressed: () => _saveMedia(context, widget.id, kind: 'video'), icon: const Icon(Icons.download_rounded, color: Colors.white))),
        ),
      ]);
}

void _showImage(BuildContext c, String id) => showDialog(
      context: c,
      builder: (d) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(children: [
          InteractiveViewer(
            child: Image.network(BotApi.I.mediaUrl(id),
                headers: BotApi.I.headers,
                fit: BoxFit.contain,
                loadingBuilder: (_, w, p) => p == null ? w : const SizedBox(height: 300, child: Center(child: CircularProgressIndicator(color: Colors.white))),
                errorBuilder: (_, __, ___) => Padding(padding: const EdgeInsets.all(40), child: Text(tr('mediaGone'), style: const TextStyle(color: Colors.white)))),
          ),
          Positioned(right: 4, top: 4, child: IconButton(onPressed: () => Navigator.pop(d), icon: const Icon(Icons.close_rounded, color: Colors.white))),
          Positioned(left: 4, top: 4, child: IconButton(tooltip: tr('save'), onPressed: () => _saveMedia(c, id), icon: const Icon(Icons.download_rounded, color: Colors.white))),
        ]),
      ),
    );

// ======================= View once =======================
class ViewOncePage extends StatelessWidget {
  const ViewOncePage({super.key});
  @override
  Widget build(BuildContext context) => _ListPage(
        title: tr('tViewOnce'),
        empty: tr('noItems'),
        load: () async => (((await BotApi.I.api('/api/viewonce'))['items'] as List?) ?? []).cast<Map>(),
        item: (c, m, reload) {
          final kind = (m['kind'] ?? 'image').toString();
          return _row(
            lead: kind == 'image'
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(BotApi.I.mediaUrl(m['id'].toString()),
                        headers: BotApi.I.headers,
                        width: 46,
                        height: 46,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const IconBubble(Icons.photo_rounded, size: 46)),
                  )
                : IconBubble(_kindIcon[kind] ?? Icons.photo_rounded, size: 46),
            title: m['name'].toString(),
            sub: '${tr('k_$kind')}${(m['who'] ?? '').toString().isNotEmpty ? '  ·  ${m['who']}' : ''}',
            trail: _ago(c, ((m['at'] as num?) ?? 0).toInt()),
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.delete_outline_rounded, color: VC.red, size: 20),
              onPressed: () async {
                try {
                  await BotApi.I.api('/api/viewonce/delete', body: {'id': m['id']});
                } catch (_) {}
                reload();
              },
            ),
            onTap: kind == 'image' ? () => _showImage(c, m['id'].toString()) : kind == 'video' ? () => _playVideo(c, m['id'].toString()) : null,
          );
        },
      );
}

/// Reply to a status, like WhatsApp: type a message, or record a voice message.
Future<void> _replyStatus(BuildContext c, String jid, String id, String name, String quote, String kind) async {
  final sent = await showModalBottomSheet<bool>(
    context: c,
    backgroundColor: Colors.transparent, // the status stays in sight behind, like in WhatsApp
    barrierColor: Colors.black54,
    isScrollControlled: true,
    builder: (_) => _StatusReplySheet(jid: jid, id: id, name: name, quote: quote, kind: kind),
  );
  if (sent == true && c.mounted) _toast(c, tx('Reply sent'));
}

class _StatusReplySheet extends StatefulWidget {
  const _StatusReplySheet({required this.jid, required this.id, required this.name, required this.quote, required this.kind});
  final String jid, id, name, quote, kind;

  @override
  State<_StatusReplySheet> createState() => _StatusReplySheetState();
}

class _StatusReplySheetState extends State<_StatusReplySheet> {
  final _ctrl = TextEditingController();
  final _rec = AudioRecorder();
  Timer? _t;
  int _secs = 0;
  bool _recording = false, _busy = false, _starting = false;
  String? _path;

  @override
  void dispose() {
    _t?.cancel();
    _ctrl.dispose();
    _discard();
    super.dispose();
  }

  Future<void> _discard() async {
    try {
      if (_recording) await _rec.stop();
      final p = _path;
      if (p != null && await File(p).exists()) await File(p).delete();
    } catch (_) {
    } finally {
      _rec.dispose();
    }
  }

  Future<void> _start() async {
    if (_busy || _recording || _starting) return;
    _starting = true;
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) _toast(context, tr('micDenied'));
        return;
      }
      final dir = await Downloads.getTempDir();
      if (!mounted) return;
      _path = '$dir/status-reply-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1), path: _path!);
      if (!mounted) return;
      setState(() {
        _recording = true;
        _secs = 0;
      });
      _t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _secs++);
        if (_secs >= 600) _send();
      });
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    } finally {
      _starting = false;
    }
  }

  Future<void> _cancel() async {
    _t?.cancel();
    setState(() => _recording = false);
    try {
      await _rec.stop();
    } catch (_) {}
  }

  Future<void> _send() async {
    if (_busy) return;
    final voice = _recording;
    final text = _ctrl.text.trim();
    if (voice ? _secs < 1 : text.isEmpty) return;
    _t?.cancel();
    setState(() => _busy = true);
    try {
      if (voice) {
        final p = await _rec.stop() ?? _path!;
        _recording = false;
        await BotApi.I.replyStatusVoice(widget.jid, widget.id, await File(p).readAsBytes(), secs: _secs);
      } else {
        await BotApi.I.replyStatus(widget.jid, widget.id, text);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _toast(context, _err(e));
      setState(() {
        _busy = false;
        _recording = false;
      });
    }
  }

  Future<void> _quick(String e) async {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      await BotApi.I.replyStatus(widget.jid, widget.id, e);
      if (mounted) Navigator.pop(context, true);
    } catch (x) {
      if (!mounted) return;
      _toast(context, _err(x));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final typed = _ctrl.text.trim().isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          reverse: true,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!_recording && !typed)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final row in const [['😍', '😂', '😮', '😢'], ['🙏', '👏', '🎉', '💯']])
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (final e in row) InkResponse(onTap: () => _quick(e), radius: 36, child: SizedBox(width: 74, height: 62, child: Center(child: Text(e, style: const TextStyle(fontSize: 38))))),
                    ]),
                ]),
              ),
            Container(
              decoration: BoxDecoration(color: VC.dialog, borderRadius: const BorderRadius.vertical(top: Radius.circular(18))),
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // the status that is answered, quoted above the text like in WhatsApp
                Container(
                  width: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: VC.bg, borderRadius: BorderRadius.circular(12)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(border: Border(left: BorderSide(color: VC.green, width: 4))),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 7, 10, 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${widget.name} · ${tx('Status')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.green, fontWeight: FontWeight.w700, fontSize: 13.5)),
                        const SizedBox(height: 2),
                        Row(children: [
                          if (widget.kind != 'text') ...[Icon(_kindIcon[widget.kind] ?? Icons.notes_rounded, size: 15, color: VC.sub), const SizedBox(width: 5)],
                          Expanded(child: Text(widget.quote, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub, fontSize: 13.5))),
                        ]),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (_recording) ...[
                    IconButton(onPressed: _busy ? null : _cancel, icon: Icon(Icons.delete_outline_rounded, color: VC.red)),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: Row(children: [
                          Icon(Icons.fiber_manual_record_rounded, color: VC.red, size: 14),
                          const SizedBox(width: 8),
                          Text('${_secs ~/ 60}:${(_secs % 60).toString().padLeft(2, '0')}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                  ] else
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: true,
                        enabled: !_busy,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 1000,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: tx('Reply'),
                          counterText: '',
                          isDense: true,
                          filled: true,
                          fillColor: VC.bg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                          disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on, minimumSize: const Size(48, 48)),
                    onPressed: _busy ? null : (_recording || typed ? _send : _start),
                    icon: _busy
                        ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on))
                        : Icon(_recording || typed ? Icons.send_rounded : Icons.mic_rounded),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

bool _storyOpening = false; // a double tap must not open two players

/// Plays the statuses of one contact from the last 24 hours at once, oldest first, like WhatsApp.
Future<void> _playStories(BuildContext c, String jid, String name, {String id = ''}) async {
  if (_storyOpening) return;
  _storyOpening = true;
  try {
    // the list is mostly here already: it opens at once
    var all = _Again.last('/api/statuses');
    if (all == null || !all.any((s) => s['jid'] == jid && s['del'] == null && (id.isEmpty || s['id'] == id))) all = await _Again.list('/api/statuses', 'statuses');
    final from = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
    int at(Map s) => ((s['at'] as num?) ?? 0).toInt();
    final l = all.where((s) => s['jid'] == jid && s['me'] != true && s['del'] == null && at(s) > from).toList()..sort((a, b) => at(a).compareTo(at(b)));
    if (!c.mounted) return;
    if (l.isEmpty || (id.isNotEmpty && !l.any((s) => s['id'] == id))) return _toast(c, tx('That status has expired.'));
    // like in WhatsApp: the others come behind this contact. Whoever has a new one is next; after a watched one the watched ones follow too.
    final people = _storyPeople(all);
    final me = people.indexWhere((g) => g.$1 == jid);
    final row = me < 0
        ? [(jid, name, l, false)]
        : !people[me].$4
            ? people.where((g) => !g.$4).toList()
            : [people[me], ...people.where((g) => !g.$4), ...people.skip(me + 1).where((g) => g.$4)];
    final at0 = math.max(0, row.indexWhere((g) => g.$1 == jid));
    unawaited(Navigator.of(c).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => _StoryPlayer(items: l, name: name, jid: jid, row: row, at: at0, first: id))));
  } catch (e) {
    if (c.mounted) _toast(c, _err(e));
  } finally {
    _storyOpening = false;
  }
}

/// The status somebody was mentioned in (the card in a chat).
Future<void> _openMention(BuildContext c, Map m) async {
  final id = m['ms'].toString();
  if (m['msj'] == null) return _toast(c, tx('That status has expired.'));
  if (m['msm'] != true) return _playStories(c, m['msj'].toString(), (m['msn'] ?? '').toString(), id: id);
  try {
    final mine = [for (final s in await _Again.list('/api/statuses', 'statuses')) if (s['id'] == id) s];
    if (!c.mounted) return;
    mine.isEmpty ? _toast(c, tx('That status has expired.')) : _openStories(c, tx('My status'), mine);
  } catch (e) {
    if (c.mounted) _toast(c, _err(e));
  }
}

/// Everybody with statuses of the last 24 hours, in the order of the circles: new ones first. (contact, name, statuses from the oldest, all watched)
List<(String, String, List<Map>, bool)> _storyPeople(List<Map> all) {
  final from = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
  int at(Map m) => ((m['at'] as num?) ?? 0).toInt();
  final l = [
    for (final g in StatusesPage._group(all.where((m) => m['del'] == null && m['me'] != true && at(m) > from).toList()))
      (g['jid'].toString(), g['name'].toString(), (g['items'] as List).cast<Map>().reversed.toList(), _StorySeen.of(g['jid'].toString()) >= at(g)),
  ];
  return [...l.where((g) => !g.$4), ...l.where((g) => g.$4)];
}

/// The same for statuses that are here already (mine, the list of all, the deleted ones).
/// What goes to the own status: a photo, a video or words.
Future<String?> showStatusSheet(BuildContext c) => showModalBottomSheet<String>(
      context: c,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          for (final (icon, name, kind) in [(Icons.photo_rounded, 'Photo', 'image'), (Icons.videocam_rounded, 'Video', 'video'), (Icons.text_fields_rounded, 'Text', 'text')])
            ListTile(leading: Icon(icon, color: VC.green), title: Text(tx(name), style: TextStyle(color: VC.text)), onTap: () => Navigator.pop(s, kind)),
          const SizedBox(height: 8),
        ]),
      ),
    );

/// A few words for a status; null = closed without posting.
Future<String?> _askStatusText(BuildContext c, String title) {
  final t = TextEditingController();
  return showDialog<String>(
    context: c,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: t, autofocus: true, maxLength: 700, maxLines: 4, minLines: 1),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(tx('Cancel'))),
        TextButton(onPressed: () => Navigator.pop(d, t.text), child: Text(tx('Post'))),
      ],
    ),
  );
}

void _openStories(BuildContext c, String name, List<Map> items) {
  if (items.isEmpty) return;
  final l = [...items]..sort((a, b) => ((a['at'] as num?) ?? 0).compareTo((b['at'] as num?) ?? 0));
  Navigator.of(c).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => _StoryPlayer(items: l, name: name, jid: (l.first['jid'] ?? '').toString(), mine: l.first['me'] == true || l.first['del'] != null)));
}

/// Statuses that were looked at or made ready, on the phone for a day: the second look needs no internet.
class _StoryStore {
  static final _all = <String, Future<(Uint8List, String)>>{};
  static final _size = <String, int>{};
  static const _kinds = {'jpg': 'image/jpeg', 'mp4': 'video/mp4', 'm4a': 'audio/mp4', 'mp3': 'audio/mpeg', 'ogg': 'audio/ogg', 'webp': 'image/webp', 'png': 'image/png'};
  static bool _tidied = false;

  static String _key(String id) => '${BotApi.I.number}-$id'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  static Future<Directory> _dir() async {
    final d = Directory('${await Downloads.getTempDir()}/stories');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// The file, when it is on the phone.
  static Future<File?> file(String id) async {
    try {
      final d = (await _dir()).path;
      for (final e in _kinds.keys) {
        final f = File('$d/${_key(id)}.$e');
        if (await f.exists()) return f;
      }
    } catch (_) {}
    return null;
  }

  static Future<(Uint8List, String)> get(String id) {
    final k = _key(id);
    final had = _all.remove(k);
    if (had != null) return _all[k] = had; // used now: it stays longest
    final f = _all[k] = _load(id);
    f.then((r) {
      _size[k] = r.$1.length;
      while (_all.length > 1 && _size.values.fold<int>(0, (a, b) => a + b) > 30 << 20) {
        final o = _all.keys.first;
        _all.remove(o);
        _size.remove(o);
      }
    }, onError: (_) {
      _all.remove(k);
    });
    return f;
  }

  static Future<(Uint8List, String)> _load(String id) async {
    final f = await file(id);
    if (f != null) {
      try {
        return (await f.readAsBytes(), _kinds[f.path.split('.').last]!);
      } catch (_) {}
    }
    final res = await http.get(Uri.parse(BotApi.I.mediaUrl(id)), headers: BotApi.I.headers).timeout(const Duration(minutes: 2));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw Exception(tr('mediaGone'));
    final mime = (res.headers['content-type'] ?? '').toLowerCase().split(';').first.trim();
    unawaited(_save(id, res.bodyBytes, mime));
    return (res.bodyBytes, mime);
  }

  static Future<void> _save(String id, Uint8List b, String mime) async {
    try {
      final ext = mime == 'audio/aac' ? 'm4a' : _kinds.entries.where((e) => e.value == mime).firstOrNull?.key;
      if (ext == null) return;
      final d = await _dir(), t = File('${d.path}/${_key(id)}.tmp');
      await t.writeAsBytes(b);
      await t.rename('${d.path}/${_key(id)}.$ext');
      if (_tidied) return;
      _tidied = true;
      final old = DateTime.now().subtract(const Duration(hours: 30));
      await for (final x in d.list()) {
        if (x is File && (await x.lastModified()).isBefore(old)) await x.delete();
      }
    } catch (_) {}
  }
}

/// Full screen: tap right = next, tap left = back, hold = pause, swipe down = close. The next one starts by itself.
class _StoryPlayer extends StatefulWidget {
  const _StoryPlayer({required this.items, required this.name, required this.jid, this.mine = false, this.row = const [], this.at = 0, this.last = false, this.first = ''});
  final List<(String, String, List<Map>, bool)> row; // everybody whose statuses come one after the other, and the place of this one
  final int at;
  final String first; // the status it begins at ('' = the first one that was not watched)
  final bool last; // somebody went back to this contact: it begins at the last one
  final bool mine; // nobody to answer
  final List<Map> items;
  final String name, jid;
  @override
  State<_StoryPlayer> createState() => _StoryPlayerState();
}

/// The colour behind a written status; one that is not known gets one of WhatsApp's, always the same.
Color _storyColor(Map m) {
  final bg = ((m['bg'] as num?) ?? 0).toInt();
  if (bg != 0) return Color(bg | 0xFF000000);
  const own = [Color(0xFF1F6F5C), Color(0xFF5B4B8A), Color(0xFF8A3B4F), Color(0xFF2F5D8C), Color(0xFF9A5B2B), Color(0xFF3E6B3A)];
  return own[(m['id'] ?? '').toString().codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xffffff) % own.length];
}

class _StoryPlayerState extends State<_StoryPlayer> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _bar = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _go(_i + 1);
    });
  int _i = 0, _run = 0; // _run: an answer that comes after moving on is ignored
  Uint8List? _image;
  VideoPlayerController? _vc;
  File? _file;
  String? _error;
  bool _ready = false, _held = false, _replying = false, _own = false; // _own: _file is only for this player
  bool _wait = false; // a video that plays while it comes has to wait for more

  Map get _m => widget.items[_i];
  String get _kind => (_m['kind'] ?? 'text').toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // starts at the first one that was not watched yet; all watched: from the beginning
    final seen = _StorySeen.of(widget.jid);
    _i = widget.last ? widget.items.length - 1 : math.max(0, widget.items.indexWhere((s) => ((s['at'] as num?) ?? 0) > seen));
    final want = widget.first.isEmpty ? -1 : widget.items.indexWhere((s) => s['id'] == widget.first);
    if (want >= 0) _i = want;
    _show();
    _StoryLiked.load().then((_) {
      if (mounted) setState(() {});
    });
    if (widget.items.first['del'] == null) {
      _hearts();
      _heartsT = Timer.periodic(const Duration(seconds: 6), (_) => _hearts());
    }
  }

  /// What the server knows counts (a heart put or taken back in WhatsApp too); the phone's own memory only where the server says nothing.
  bool get _liked => _m['like'] != null || (_m['unl'] == null && _StoryLiked.has(_m['id'].toString()));

  Timer? _heartsT;
  bool _asking = false;
  final _tapped = <String, DateTime>{}; // hearts of this moment: an older answer does not change them

  /// The hearts as they are in WhatsApp now, while the status is open.
  Future<void> _hearts() async {
    if (_asking || !mounted || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    _asking = true;
    final from = DateTime.now();
    try {
      final now = {for (final s in await _Again.list('/api/statuses', 'statuses')) s['id']: s};
      if (!mounted) return;
      var other = false;
      for (final m in widget.items) {
        final s = now[m['id']], id = m['id'].toString();
        if (s == null || identical(s, m) && _tapped[id] == null || (_tapped[id]?.isAfter(from) ?? false)) continue;
        for (final k in const ['like', 'unl', 'likes', 'views']) {
          if ('${m[k]}' == '${s[k]}') continue;
          s[k] == null ? m.remove(k) : m[k] = s[k];
          other = true;
        }
        if (s['like'] != null || s['unl'] != null) _StoryLiked.keep(id, s['like'] != null);
      }
      if (other) setState(() {});
    } catch (_) {
    } finally {
      _asking = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => s != AppLifecycleState.resumed ? _pause() : _replying ? null : _resume();

  Future<(Uint8List, String)> _get(int i) => _StoryStore.get(widget.items[i]['id'].toString());

  /// The next ones are here already when it is their turn.
  void _ahead(int i) {
    for (var k = i + 1; k <= i + 2 && k < widget.items.length; k++) {
      if (widget.items[k]['kind'] != 'text') _get(k).ignore();
    }
    // near the end: the first one of the next contact
    if (i + 1 >= widget.items.length && widget.at + 1 < widget.row.length) {
      final g = widget.row[widget.at + 1], seen = _StorySeen.of(g.$1);
      final m = g.$3.firstWhere((s) => ((s['at'] as num?) ?? 0) > seen, orElse: () => g.$3.first);
      if (m['kind'] != 'text') _StoryStore.get(m['id'].toString()).ignore();
    }
  }

  /// A video plays while the rest of it still comes, like in WhatsApp.
  Future<VideoPlayerController?> _stream(String id) async {
    final vc = VideoPlayerController.networkUrl(Uri.parse(BotApi.I.mediaUrl(id)), httpHeaders: BotApi.I.headers);
    try {
      await vc.initialize().timeout(const Duration(seconds: 25));
      return vc;
    } catch (_) {
      vc.dispose().ignore();
      return null;
    }
  }

  bool _asked = false;
  Duration _was = Duration.zero;
  void _watch() {
    final v = _vc?.value;
    if (!mounted || v == null || !_ready || !v.isInitialized || v.duration <= Duration.zero) return;
    final end = v.buffered.isEmpty ? Duration.zero : v.buffered.last.end;
    if (!_asked && end >= v.duration - const Duration(seconds: 1)) {
      _asked = true;
      _ahead(_i);
    }
    // the line on top stands still with the picture
    final moved = v.isPlaying && v.position > _was; // some phones say "loading" while it plays
    _was = v.position;
    final wait = v.isBuffering && !moved && v.position < v.duration - const Duration(milliseconds: 400);
    if (wait == _wait) return;
    setState(() => _wait = wait);
    if (wait) {
      _bar.stop();
    } else if (!_held) {
      _bar.value = (v.position.inMilliseconds / v.duration.inMilliseconds).clamp(0.0, 0.99);
      _bar.forward();
    }
  }

  void _drop() {
    final vc = _vc, f = _own ? _file : null;
    vc?.removeListener(_watch);
    _wait = false;
    _vc = null;
    _file = null;
    _image = null;
    () async {
      try {
        await vc?.dispose();
        await f?.delete();
      } catch (_) {}
    }();
  }

  Future<void> _show() async {
    final run = ++_run, i = _i;
    _bar
      ..stop()
      ..value = 0;
    _drop();
    _was = Duration.zero;
    _error = null;
    _ready = false;
    if (mounted) setState(() {});
    // opened = watched, even when somebody goes back before it has fully come
    _StorySeen.mark(widget.jid, ((_m['at'] as num?) ?? 0).toInt()).ignore();
    // a long text stays longer
    var time = Duration(milliseconds: _kind == 'text' ? (4500 + (_m['text'] ?? '').toString().length * 45).clamp(5000, 20000) : 6000);
    try {
      if (_kind == 'image') {
        final (b, _) = await _get(i);
        if (run != _run) return;
        _image = b;
      } else if (_kind == 'video' || _kind == 'audio') {
        final id = _m['id'].toString();
        var f = await _StoryStore.file(id);
        var own = false;
        var vc = f == null && _kind == 'video' ? await _stream(id) : null;
        if (vc == null) {
          if (f == null) {
            final (b, mime) = await _get(i);
            if (run != _run) return;
            final ext = _kind == 'video' ? 'mp4' : mime.contains('mpeg') ? 'mp3' : (mime.contains('mp4') || mime.contains('aac')) ? 'm4a' : 'ogg';
            f = File('${await Downloads.getTempDir()}/story-${DateTime.now().microsecondsSinceEpoch}.$ext');
            await f.writeAsBytes(b);
            own = true;
          }
          vc = VideoPlayerController.file(f);
          try {
            await vc.initialize().timeout(const Duration(seconds: 20)); // one that never opens must not hold up the next one
          } catch (_) {
            await vc.dispose();
            f.delete().ignore();
            rethrow;
          }
        }
        if (run != _run) {
          await vc.dispose();
          if (own) f?.delete().ignore();
          return;
        }
        _vc = vc..addListener(_watch);
        _file = f;
        _own = own;
        _asked = f != null;
        if (vc.value.duration > Duration.zero) time = vc.value.duration;
        await Native.speaker().timeout(const Duration(seconds: 2), onTimeout: () {});
        if (run != _run) return;
      }
    } catch (e) {
      if (run != _run) return;
      _error = _err(e);
      time = const Duration(seconds: 3); // say it, then go on to the next one
    }
    if (!mounted) return;
    setState(() => _ready = true);
    _bar.duration = time;
    if (!_held) _resume();
    if (_vc == null || _asked) _ahead(i); // a video that still comes itself is not disturbed
  }

  bool _more = false; // a long caption is open
  String? _flew; // an emoji that was just sent
  Future<void> _emoji(String e) async {
    if (_flew != null) return;
    HapticFeedback.selectionClick();
    _pause();
    setState(() => _flew = e);
    try {
      await BotApi.I.replyStatus(widget.jid, _m['id'].toString(), e);
    } catch (x) {
      if (mounted) _toast(context, _err(x));
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    setState(() => _flew = null);
    if (!_replying) _resume();
  }

  /// The heart: the other person sees it at the status, no message is written.
  Future<void> _like() async {
    final m = _m, on = !_liked, id = m['id'].toString();
    HapticFeedback.mediumImpact();
    _StoryLiked.set(id, on).ignore();
    void put(bool on) {
      _tapped[id] = DateTime.now();
      on ? m['like'] = 1 : m.remove('like');
      on ? m.remove('unl') : m['unl'] = 1;
    }

    setState(() {
      put(on);
      if (on) _flew = '💚';
    });
    if (on) {
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _flew = null);
      });
    }
    try {
      _tapped[id] = DateTime.now().add(const Duration(seconds: 60)); // until it is through
      await BotApi.I.likeStatus(widget.jid, m['id'].toString(), on);
      _tapped[id] = DateTime.now();
    } catch (e) {
      if (!mounted) return;
      _StoryLiked.set(id, !on).ignore();
      setState(() => put(!on));
      _toast(context, _err(e));
    }
  }

  /// Who put a heart on my status.
  /// Who saw my status (an older server only knows who liked it).
  List<Map> get _seenBy => (_m['views'] is List ? _m['views'] as List : _m['likes'] is List ? _m['likes'] as List : const []).whereType<Map>().toList();

  Future<void> _likedBy(List<Map> l) async {
    _more = true; // the status waits
    _pause();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(tx(_m['views'] is List ? 'Viewed by {n}' : 'Liked by {n}', {'n': '${l.length}'}), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          for (final x in l)
            ListTile(
              leading: _Avatar('${x['name']}', jid: '${x['jid']}'),
              title: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: ((x['at'] as num?) ?? 0) > 0 ? Text(_when(c, (x['at'] as num).toInt()).replaceAll('\n', ', '), style: TextStyle(color: VC.sub, fontSize: 13)) : null,
              trailing: x['t'] == null ? null : Text('${x['t']}', style: const TextStyle(fontSize: 22)),
            ),
        ]),
      ),
    );
    _more = false;
    if (mounted) _resume();
  }

  /// A link in a status. The status waits while the browser is open.
  Future<void> _link(String url) async {
    final u = Uri.tryParse(url.toLowerCase().startsWith('http') ? url : 'https://$url');
    try {
      if (u == null || !await launchUrl(u, mode: LaunchMode.externalApplication)) throw 'x';
    } catch (_) {
      if (mounted) _toast(context, tx('Could not open this link.'));
    }
  }

  Future<void> _answer() async {
    _replying = true;
    _pause();
    final text = (_m['text'] ?? '').toString();
    await _replyStatus(context, widget.jid, _m['id'].toString(), widget.name, text.isNotEmpty ? text : tr('k_$_kind'), _kind);
    _replying = false;
    if (mounted) _resume();
  }

  bool _left = false;

  /// The statuses of the contact before or after this one. False: there is nobody.
  bool _person(int step, {bool last = false}) {
    final n = widget.at + step;
    if (_left || !mounted || n < 0 || n >= widget.row.length) return false;
    _left = true;
    _pause();
    final g = widget.row[n];
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => _StoryPlayer(items: g.$3, name: g.$2, jid: g.$1, row: widget.row, at: n, last: last),
      transitionsBuilder: (_, a, __, child) => SlideTransition(position: Tween(begin: Offset(step > 0 ? 1 : -1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ));
    return true;
  }

  void _go(int i) {
    if (_left) return;
    _more = false;
    _held = false; // an open caption or a finger had stopped the one before: the next one plays
    if (i >= widget.items.length) {
      if (!_person(1)) Navigator.of(context).maybePop();
      return;
    }
    if (i < 0 && _person(-1, last: true)) return;
    _i = i < 0 ? 0 : i;
    _show();
  }

  void _pause() {
    _held = true;
    _bar.stop();
    _vc?.pause();
  }

  void _resume() {
    _held = false;
    if (!_ready) return;
    _vc?.play();
    _bar.forward();
  }

  @override
  void dispose() {
    _heartsT?.cancel();
    _run++;
    WidgetsBinding.instance.removeObserver(this);
    _bar.dispose();
    _drop();
    super.dispose();
  }

  Widget _body() {
    if (!_ready) {
      return Stack(fit: StackFit.expand, children: [
        // its small picture at once, the real one takes its place
        if (_kind == 'image' || _kind == 'video')
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Image.network(thumbUrl(_m['id']), key: ValueKey(_m['id']), headers: BotApi.I.headers, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox()),
          ),
        const Center(child: SizedBox(width: 34, height: 34, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3))),
      ]);
    }
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(28), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))));
    if (_image != null) {
      return Image.memory(_image!, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, __, ___) => Center(child: Text(tr('mediaGone'), style: const TextStyle(color: Colors.white))));
    }
    if (_vc != null && _kind == 'video') return Center(child: AspectRatio(aspectRatio: _vc!.value.aspectRatio, child: Stack(fit: StackFit.expand, children: [VideoPlayer(_vc!), if (_wait) const Center(child: CircularProgressIndicator(color: Colors.white))])));
    if (_vc != null) return const Center(child: Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 96));
    // a written status: its own colour and letters, as big as they fit
    final t = (_m['text'] ?? '').toString(), n = t.runes.length + '\n'.allMatches(t).length * 18;
    final font = ((_m['font'] as num?) ?? 0).toInt();
    var style = TextStyle(color: Color(((_m['fg'] as num?) ?? 0xFFFFFFFF).toInt() | 0xFF000000), fontSize: n < 50 ? 36 : n < 110 ? 30 : n < 220 ? 25 : n < 380 ? 21 : n < 600 ? 18 : 15, height: 1.32, fontWeight: font == 7 || font == 9 ? FontWeight.w800 : FontWeight.w600);
    if (font == 1) style = style.copyWith(fontFamily: 'serif');
    if (font == 2 || font == 6) style = style.copyWith(fontStyle: FontStyle.italic);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      color: _storyColor(_m),
      alignment: Alignment.center,
      padding: const EdgeInsets.fromLTRB(26, 110, 26, 110),
      child: LayoutBuilder(builder: (_, box) => FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: box.maxWidth, child: _LinkText(text: t, align: TextAlign.center, linkColor: style.color!, onOpen: _link, style: style)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = (_m['text'] ?? '').toString(), media = _kind != 'text';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _go(d.localPosition.dx < MediaQuery.of(context).size.width / 3 ? _i - 1 : _i + 1),
          onLongPressStart: (_) => _pause(),
          onLongPressEnd: (_) => _resume(),
          onLongPressCancel: () {
            if (_held && !_replying && !_more) _resume();
          },
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() < 250) return;
            if (!_person(v < 0 ? 1 : -1) && v < 0) Navigator.of(context).maybePop();
          },
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) > 250) Navigator.of(context).maybePop();
            if ((d.primaryVelocity ?? 0) < -250 && !widget.mine) _answer(); // swipe up = reply
          },
          child: _body(), // inside: a tap on a link in it opens the link
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black54, Colors.transparent])),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 14),
                child: Column(children: [
                  AnimatedBuilder(
                    animation: _bar,
                    builder: (_, __) => Row(children: [
                      for (var n = 0; n < widget.items.length; n++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1.5),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(value: n < _i ? 1 : (n == _i ? _bar.value : 0), minHeight: 3, color: Colors.white, backgroundColor: Colors.white30),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    IconButton(tooltip: tx('Back'), onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
                    _Avatar(widget.name, size: 36, jid: widget.jid),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15.5)),
                        Text(_when(context, ((_m['at'] as num?) ?? 0).toInt()).replaceAll('\n', ', '), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                      ]),
                    ),
                    if (media)
                      IconButton(
                        tooltip: tr('save'),
                        onPressed: () => _saveMedia(context, _m['id'].toString(), kind: _kind),
                        icon: const Icon(Icons.download_rounded, color: Colors.white),
                      ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (media && text.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    setState(() => _more = !_more);
                    _more ? _pause() : _resume();
                  },
                  child: Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black54, Colors.black87])),
                    padding: const EdgeInsets.fromLTRB(20, 30, 20, 12),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
                      child: SingleChildScrollView(
                        physics: _more ? null : const NeverScrollableScrollPhysics(),
                        child: _LinkText(text: text, maxLines: _more ? null : 3, align: TextAlign.center, linkColor: const Color(0xFF8EC5FF), onOpen: _link, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35)),
                      ),
                    ),
                  ),
                ),
              if (!widget.mine)
                Container(
                  color: media ? Colors.black87 : Colors.transparent,
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  child: Row(children: [
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: tx('Reply'),
                        child: GestureDetector(
                          onTap: _answer,
                          child: Container(
                            height: 48,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            decoration: BoxDecoration(color: Colors.white.withAlpha(38), borderRadius: BorderRadius.circular(24)),
                            child: Text(tx('Reply'), style: const TextStyle(color: Colors.white, fontSize: 16)),
                          ),
                        ),
                      ),
                    ),
                    for (final e in const ['😂', '😮'])
                      InkResponse(onTap: () => _emoji(e), radius: 26, child: SizedBox(width: 46, height: 48, child: Center(child: Text(e, style: const TextStyle(fontSize: 26))))),
                    Semantics(
                      button: true,
                      label: !_liked ? tx('Like') : tx('Liked'),
                      child: InkResponse(
                        key: const ValueKey('st-like'),
                        onTap: _like,
                        radius: 28,
                        child: SizedBox(
                          width: 50,
                          height: 48,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: c),
                            child: Icon(!_liked ? Icons.favorite_border_rounded : Icons.favorite_rounded, key: ValueKey(_liked), size: 31, color: !_liked ? Colors.white : const Color(0xFF25D366)),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              if (_m['me'] == true && _seenBy.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
                  child: Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(24),
                    child: InkWell(
                      key: const ValueKey('st-likes'),
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => _likedBy(_seenBy),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(_m['views'] is List ? Icons.visibility_rounded : Icons.favorite_rounded, size: 22, color: _m['views'] is List ? Colors.white : const Color(0xFF25D366)),
                          const SizedBox(width: 9),
                          Text('${_seenBy.length}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        if (_flew != null)
          IgnorePointer(
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutBack,
                builder: (_, v, __) => Transform.translate(offset: Offset(0, 120 * (1 - v)), child: Opacity(opacity: v.clamp(0, 1), child: Text(_flew!, style: TextStyle(fontSize: 40 + 60 * v)))),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A list that is asked for every few seconds: the server sends it again only when it changed.
class _Again {
  static final Map<String, (String, List<Map>)> _last = {};
  static String _key(String path, Map<String, String> query) => '${BotApi.I.number} ${BotApi.I.token.hashCode} $path $query';

  /// The list as it was last time, without asking (null = never loaded).
  static List<Map>? last(String path, [Map<String, String> query = const {}]) => _last[_key(path, query)]?.$2;

  /// [hold]: seconds the server may wait for a change before it answers. Only while a list is already on the screen.
  static Future<List<Map>> list(String path, String field, [Map<String, String> query = const {}, int hold = 0, bool live = false]) async {
    final key = _key(path, query);
    final old = _last[key];
    final r = await BotApi.I.api(path, query: {...query, if (live) 'live': '1', if (old != null) 'rev': old.$1, if (old != null && hold > 0) 'hold': '$hold'});
    if (r['same'] == true && old != null) return old.$2;
    final l = ((r[field] as List?) ?? []).cast<Map>();
    if (path == '/api/chats') ChatsPage.clean(l);
    if (r['rev'] != null) _last[key] = (r['rev'].toString(), l);
    return l;
  }
}

class StatusesPage extends StatelessWidget {
  const StatusesPage({super.key});

  /// One entry per contact (newest first) carrying all of that contact's statuses under 'items'.
  static List<Map> _group(List<Map> all) {
    final byKey = <String, List<Map>>{};
    for (final m in all) {
      final k = (m['jid'] ?? m['name'] ?? '').toString();
      (byKey[k] ??= <Map>[]).add(m);
    }
    final out = <Map>[];
    for (final l in byKey.values) {
      l.sort((a, b) => (((b['at'] as num?) ?? 0).toInt()).compareTo(((a['at'] as num?) ?? 0).toInt()));
      final g = Map<dynamic, dynamic>.of(l.first);
      g['items'] = l;
      out.add(g);
    }
    // my own on top, like WhatsApp, then the newest
    out.sort((a, b) => a['me'] == b['me'] ? (((b['at'] as num?) ?? 0).toInt()).compareTo(((a['at'] as num?) ?? 0).toInt()) : (a['me'] == true ? -1 : 1));
    return out;
  }

  static String _name(Map m) => m['me'] == true ? tx('My status') : m['name'].toString();
  static List<Map> _live(List<Map> l) => l.where((m) => m['del'] == null).toList();

  @override
  Widget build(BuildContext context) => _ListPage(
        autoRefresh: const Duration(seconds: 5), // a new status shows up by itself
        title: tr('tStatuses'),
        empty: tr('noItems'),
        cached: () {
          final l = _Again.last('/api/statuses');
          return l == null ? null : _group(_live(l));
        },
        load: () async => _group(_live(await _Again.list('/api/statuses', 'statuses'))),
        item: (c, m, _) {
          final items = ((m['items'] as List?) ?? [m]).cast<Map>();
          final kind = (m['kind'] ?? 'text').toString();
          return _row(
            lead: m['me'] == true
                ? _Avatar(m['name'].toString(), size: 42, jid: m['jid']?.toString())
                : _StoryRing(at: ((m['at'] as num?) ?? 0).toInt(), jid: m['jid'].toString(), child: _Avatar(m['name'].toString(), size: 38, jid: m['jid']?.toString())),
            title: _name(m),
            sub: (m['text'] ?? '').toString().isNotEmpty ? m['text'].toString() : tr('k_$kind'),
            trail: _when(c, ((m['at'] as num?) ?? 0).toInt()),
            badge: items.length > 1 ? items.length : 0,
            trailing: Icon(_kindIcon[kind] ?? Icons.notes_rounded, size: 16, color: VC.sub),
            onLongPress: () => _copyText(c, (m['text'] ?? '').toString()),
            onTap: () {
              // from here on the statuses of the others follow, in the order of this list
              final all = _Again.last('/api/statuses');
              final row = m['me'] == true || all == null ? const <(String, String, List<Map>, bool)>[] : [
                for (final g in _group(_live(all)))
                  if (g['me'] != true) (g['jid'].toString(), g['name'].toString(), (g['items'] as List).cast<Map>().reversed.toList(), false),
              ];
              final at = row.indexWhere((g) => g.$1 == m['jid']?.toString());
              if (at < 0) return _openStories(c, _name(m), items);
              Navigator.of(c).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => _StoryPlayer(items: row[at].$3, name: row[at].$2, jid: row[at].$1, row: row, at: at)));
            },
          );
        },
      );
}

// ======================= Deleted statuses =======================
/// Statuses their owner took back: kept for 2 days.
class DeletedStatusesPage extends StatelessWidget {
  const DeletedStatusesPage({super.key});
  static List<Map> _only(List<Map> l) => l.where((m) => m['del'] != null && m['me'] != true).toList()..sort((a, b) => ((b['del'] as num?) ?? 0).compareTo((a['del'] as num?) ?? 0));

  @override
  Widget build(BuildContext context) => _ListPage(
        autoRefresh: const Duration(seconds: 8),
        title: tx('Deleted statuses'),
        empty: tr('noItems'),
        load: () async => _only(await _Again.list('/api/statuses', 'statuses')),
        item: (c, m, _) {
          final kind = (m['kind'] ?? 'text').toString();
          return _row(
            lead: _Avatar(m['name'].toString(), size: 42, jid: m['jid']?.toString()),
            title: m['name'].toString(),
            sub: (m['text'] ?? '').toString().isNotEmpty ? m['text'].toString() : tr('k_$kind'),
            trail: _when(c, ((m['del'] as num?) ?? 0).toInt()),
            trailing: Icon(_kindIcon[kind] ?? Icons.notes_rounded, size: 16, color: VC.sub),
            onLongPress: () => _copyText(c, (m['text'] ?? '').toString()),
            onTap: () => _openStories(c, m['name'].toString(), [m]),
          );
        },
      );
}

// ======================= Calls =======================
class CallsPage extends StatelessWidget {
  const CallsPage({super.key});
  @override
  Widget build(BuildContext context) => _ListPage(
        title: tr('tCalls'),
        empty: tr('noItems'),
        load: () async => (((await BotApi.I.api('/api/calls'))['calls'] as List?) ?? []).cast<Map>(),
        item: (c, m, _) {
          final state = (m['state'] ?? '').toString();
          final missed = state == 'missed' || state == 'rejected';
          final secs = ((m['secs'] as num?) ?? 0).toInt();
          return _row(
            lead: _Avatar(m['name'].toString(), group: m['group'] == true, size: 42, jid: m['jid']?.toString()),
            title: m['name'].toString(),
            sub: '${tr('call_$state')}${secs > 0 ? '  ·  ${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}' : ''}',
            trail: _ago(c, ((m['at'] as num?) ?? 0).toInt()),
            trailing: Icon(m['video'] == true ? Icons.videocam_rounded : Icons.call_rounded, size: 18, color: missed ? VC.red : VC.green),
          );
        },
      );
}

// ======================= Blocked =======================
class BlockedPage extends StatelessWidget {
  const BlockedPage({super.key});
  @override
  Widget build(BuildContext context) => _ListPage(
        title: tr('tBlocked'),
        empty: tr('noItems'),
        load: () async => (((await BotApi.I.api('/api/blocked'))['blocked'] as List?) ?? []).cast<Map>(),
        item: (c, m, reload) => _row(
          lead: _Avatar(m['name'].toString(), size: 42, jid: m['jid']?.toString()),
          title: m['name'].toString(),
          sub: ((m['since'] as num?) ?? 0) > 0 ? '${tr('since')} ${_time(c, (m['since'] as num).toInt())}' : '',
          trailing: TextButton(
            onPressed: () async {
              try {
                await BotApi.I.api('/api/blocked', body: {'unblock': m['jid']});
                if (c.mounted) _toast(c, tr('saved'));
              } catch (e) {
                if (c.mounted) _toast(c, _err(e));
              }
              reload();
            },
            child: Text(tr('unblock')),
          ),
        ),
      );
}

// ======================= Report =======================
class ReportPage extends StatefulWidget {
  const ReportPage({super.key});
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  String _period = 'day';
  Map? _r;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _r = null;
      _error = null;
    });
    try {
      final r = await BotApi.I.api('/api/report', query: {'period': _period});
      if (mounted) setState(() => _r = r['report'] as Map?);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Widget _box(String label, Object? v, IconData icon, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: c, size: 20),
            const SizedBox(height: 6),
            Text('${v ?? 0}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text(label, style: TextStyle(fontSize: 12, color: VC.sub)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final msgs = (r?['msgs'] as Map?) ?? {};
    final calls = (r?['calls'] as Map?) ?? {};
    final top = ((r?['top'] as List?) ?? []).cast<Map>();
    final hour = ((msgs['busyHour'] as num?) ?? -1).toInt();
    return LangBuilder(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(tr('tReport'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 24), children: [
          SegmentedButton<String>(
            segments: [ButtonSegment(value: 'day', label: Text(tr('today'))), ButtonSegment(value: 'week', label: Text(tr('thisWeek')))],
            selected: {_period},
            onSelectionChanged: (s) {
              _period = s.first;
              _load();
            },
          ),
          const SizedBox(height: 14),
          if (_error != null)
            Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))
          else if (r == null)
            Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: VC.green)))
          else ...[
            Row(children: [
              _box(tr('rSent'), msgs['sent'], Icons.north_east_rounded, VC.green),
              const SizedBox(width: 10),
              _box(tr('rReceived'), msgs['received'], Icons.south_west_rounded, const Color(0xFF0A84FF)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              _box(tr('rChats'), msgs['chats'], Icons.chat_rounded, const Color(0xFF5E5CE6)),
              const SizedBox(width: 10),
              _box(tr('rCalls'), calls['total'], Icons.call_rounded, const Color(0xFFE08A00)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              _box(tr('rMissed'), calls['missed'], Icons.call_missed_rounded, VC.red),
              const SizedBox(width: 10),
              _box(tr('rBusyHour'), hour < 0 ? '—' : '${hour.toString().padLeft(2, '0')}:00', Icons.schedule_rounded, const Color(0xFF30B0C7)),
            ]),
            if (top.isNotEmpty) ...[
              const SizedBox(height: 16),
              SectionLabel(tr('rTop')),
              Container(
                decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
                child: Column(children: [
                  for (var i = 0; i < top.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: 66, color: VC.rowLine),
                    _row(
                      lead: _Avatar(top[i]['name'].toString(), group: top[i]['group'] == true, size: 40, jid: top[i]['jid']?.toString()),
                      title: top[i]['name'].toString(),
                      trail: '${top[i]['count']}',
                    ),
                  ],
                ]),
              ),
            ],
          ],
        ]),
      ),
    );
  }
}

void _showProfile(BuildContext c, String jid, String name) {
  showModalBottomSheet<void>(
    context: c,
    backgroundColor: VC.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _ProfileSheet(jid: jid, name: name),
  );
}

/// Contact profile: big photo, name, number, about / last seen, and Block / Unblock.
class _ProfileSheet extends StatefulWidget {
  final String jid, name;
  const _ProfileSheet({required this.jid, required this.name});
  @override
  State<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<_ProfileSheet> {
  Map<String, dynamic>? _p;
  List<Map> _statuses = []; // this contact's live statuses (for the green ring, like WhatsApp)
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    BotApi.I.profile(widget.jid).then((p) {
      if (mounted) setState(() => _p = p);
    }).catchError((_) {});
    _loadStatuses();
    _Photos.tick.addListener(_photoChanged);
    _Photos.now(widget.jid);
  }

  void _photoChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _Photos.tick.removeListener(_photoChanged);
    super.dispose();
  }

  bool get _noPhoto => _Photos.of(widget.jid) == '';
  String get _photoAt => BotApi.I.photoUrl(widget.jid, _Photos.of(widget.jid));

  Widget _letterBig() => Container(
        width: 110,
        height: 110,
        decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Text(widget.name.trim().isEmpty ? '?' : widget.name.trim().characters.first.toUpperCase(), style: TextStyle(color: VC.on, fontSize: 44, fontWeight: FontWeight.w700)),
      );

  Future<void> _loadStatuses() async {
    try {
      final all = (((await BotApi.I.api('/api/statuses'))['statuses'] as List?) ?? const []).cast<Map>();
      final from = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
      final mine = all.where((m) => (m['jid'] ?? '').toString() == widget.jid && m['me'] != true && ((m['at'] as num?) ?? 0) > from).toList()
        ..sort((a, b) => (((b['at'] as num?) ?? 0).toInt()).compareTo(((a['at'] as num?) ?? 0).toInt()));
      if (mounted) setState(() => _statuses = mine);
    } catch (_) {}
  }

  String _num() {
    final d = widget.jid.split('@').first.replaceAll(RegExp(r'[^0-9]'), '');
    return d.isEmpty ? '' : '+$d';
  }

  Future<void> _toggleBlock(bool on) async {
    setState(() => _busy = true);
    try {
      await BotApi.I.setBlock(widget.jid, on);
      if (on) _Photos.hide(widget.jid); else unawaited(_Photos.now(widget.jid));
      if (mounted) {
        setState(() => _p = {...?_p, 'blocked': on});
        _toast(context, on ? tr('blocked') : tr('unblocked'));
      }
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Saves the profile photo (full size) to the gallery, Movies/Zanebot - same place the downloader saves to.
  Future<void> _savePhoto() async {
    if (_busy) return;
    setState(() => _busy = true);
    File? tmp;
    try {
      final res = await http.get(Uri.parse(_photoAt), headers: BotApi.I.headers).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) throw Exception('empty');
      final type = (res.headers['content-type'] ?? 'image/jpeg').split(';').first.trim();
      final ext = type == 'image/png' ? 'png' : (type == 'image/webp' ? 'webp' : 'jpg');
      final safe = widget.name.replaceAll(RegExp(r'[^\w\- ]+', unicode: true), '').trim();
      final base = safe.isEmpty ? 'profile' : (safe.length > 50 ? safe.substring(0, 50) : safe);
      final name = '$base photo ${DateTime.now().millisecondsSinceEpoch ~/ 1000}.$ext';
      tmp = File('${await Downloads.getTempDir()}/$name');
      await tmp.writeAsBytes(res.bodyBytes);
      await const MethodChannel('zane/media').invokeMethod('save', {'path': tmp.path, 'name': name, 'mime': type});
      if (mounted) _toast(context, tr('dlDone'));
    } catch (_) {
      if (mounted) _toast(context, tr('dlFailed'));
    } finally {
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } catch (_) {}
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens this contact's statuses (with reply), like tapping their status ring in WhatsApp.
  void _viewStatus() {
    if (_statuses.isEmpty) {
      _toast(context, tx('No status from this contact.'));
      return;
    }
    _playStories(context, widget.jid, widget.name);
  }

  @override
  Widget build(BuildContext context) {
    final about = (_p?['about'] ?? '').toString();
    final lastSeen = (_p?['lastSeen'] as num?)?.toInt() ?? 0;
    final blocked = _p?['blocked'] == true;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          GestureDetector(
            // tap the ring to watch the status (like WhatsApp); with no status, tap opens the full photo
            onTap: _statuses.isNotEmpty
                ? _viewStatus
                : _noPhoto
                ? null
                : () => showDialog(
              context: context,
              builder: (d) => Dialog(
                backgroundColor: Colors.black,
                insetPadding: const EdgeInsets.all(12),
                child: Stack(children: [
                  InteractiveViewer(
                    child: Image.network(_photoAt, headers: BotApi.I.headers, fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Padding(padding: const EdgeInsets.all(40), child: Text(tr('mediaGone'), style: const TextStyle(color: Colors.white)))),
                  ),
                  Positioned(
                    left: 4,
                    top: 4,
                    child: IconButton(
                      onPressed: _busy ? null : _savePhoto,
                      icon: _busy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.download_rounded, color: Colors.white),
                    ),
                  ),
                  Positioned(right: 4, top: 4, child: IconButton(onPressed: () => Navigator.pop(d), icon: const Icon(Icons.close_rounded, color: Colors.white))),
                ]),
              ),
            ),
            child: Stack(clipBehavior: Clip.none, children: [
              _StoryRing(
                at: _statuses.isEmpty ? 0 : ((_statuses.first['at'] as num?) ?? 0).toInt(),
                jid: widget.jid,
                pad: 3,
                width: 3,
                child: ClipOval(
                child: _noPhoto ? _letterBig() : Image.network(
                  _photoAt,
                  headers: BotApi.I.headers,
                  width: 110,
                  height: 110,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _letterBig(),
                ),
                ),
              ),
              if (!_noPhoto) Positioned(
                right: -2,
                bottom: -2,
                child: GestureDetector(
                  onTap: _busy ? null : _savePhoto,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle, border: Border.all(color: VC.bg, width: 2)),
                    alignment: Alignment.center,
                    child: _busy
                        ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on))
                        : Icon(Icons.download_rounded, color: VC.on, size: 18),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Text(widget.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          if (_num().isNotEmpty) Text(_num(), style: TextStyle(color: VC.sub, fontSize: 14)),
          const SizedBox(height: 14),
          if (about.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('about'), style: TextStyle(fontSize: 12, color: VC.sub)),
                const SizedBox(height: 3),
                Text(about, style: const TextStyle(fontSize: 14.5)),
              ]),
            ),
          if (lastSeen > 0) ...[
            const SizedBox(height: 8),
            Text('${tr('lastSeen')} ${_time(context, lastSeen)}', style: TextStyle(color: VC.sub, fontSize: 12.5)),
          ],
          if (_statuses.isNotEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _viewStatus,
                icon: const Icon(Icons.donut_large_rounded),
                label: Text(tx('View status')),
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: blocked
                ? OutlinedButton.icon(
                    onPressed: _busy ? null : () => _toggleBlock(false),
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text(tr('unblock')),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: VC.red),
                    onPressed: _busy ? null : () => _toggleBlock(true),
                    icon: const Icon(Icons.block_rounded),
                    label: Text(tr('block')),
                  ),
          ),
        ]),
      ),
    );
  }
}

// ======================= Last seen =======================
/// Who is online / offline and when they changed, from the presence updates WhatsApp sends to the linked bot.
class LastSeenPage extends StatefulWidget {
  const LastSeenPage({super.key});
  @override
  State<LastSeenPage> createState() => _LastSeenPageState();
}

class _LastSeenPageState extends State<LastSeenPage> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _busy = false;
  String _q = '';
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 8), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _error = null);
    try {
      final d = await BotApi.I.presence();
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted && !quiet) setState(() => _error = _err(e));
    }
  }

  Future<void> _track(bool on) async {
    setState(() => _busy = true);
    try {
      await BotApi.I.presenceTrack(on);
      await _load(quiet: true);
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  List<Map> get _contacts {
    final all = ((_d?['contacts'] as List?) ?? const []).whereType<Map>().toList();
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((c) => '${c['name'] ?? ''} ${c['jid'] ?? ''}'.toLowerCase().contains(q)).toList();
  }

  int _i(dynamic v) => (v as num?)?.toInt() ?? 0;

  (String, Color) _status(Map c) {
    final state = (c['state'] ?? 'unknown').toString();
    final onlineAt = _i(c['onlineAt']), offlineAt = _i(c['offlineAt']);
    if (state == 'online') {
      return (onlineAt > 0 ? tr('lsOnlineSince', {'t': _ago(context, onlineAt)}) : tr('lsOnline'), VC.green);
    }
    if (state == 'offline' && offlineAt > 0) return (tr('lsLastOnline', {'t': _time(context, offlineAt)}), VC.sub);
    final last = (c['lastState'] ?? '').toString();
    final at = _i(c['lastEventAt']);
    if (last == 'offline' && at > 0) return (tr('lsLastOnline', {'t': _time(context, at)}), VC.sub);
    if (at > 0) return (tr('lsLastUpdate', {'t': _time(context, at)}), VC.sub);
    return (tr('lsUnknown'), VC.sub);
  }

  void _open(Map c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _LastSeenSheet(contact: Map<String, dynamic>.from(c), onChanged: () => _load(quiet: true)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = _d?['trackOnline'] == true;
    final connected = _d?['connected'] != false;
    final online = _i(_d?['onlineCount']);
    final list = _contacts;
    return LangBuilder(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(tr('tLastSeen'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
        body: _error != null && _d == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const IconBubble(Icons.cloud_off_rounded, size: 56),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                    const SizedBox(height: 14),
                    OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
                  ]),
                ),
              )
            : _d == null
                ? Center(child: CircularProgressIndicator(color: VC.green))
                : RefreshIndicator(
                    color: VC.green,
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                          decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text(tr('lsTrack'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                              Switch(value: track, onChanged: _busy ? null : _track),
                            ]),
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(tr('lsTrackSub'), style: TextStyle(fontSize: 12.5, color: VC.sub)),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        if (!connected)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                            child: Text(tr('lsReconnecting'), style: TextStyle(fontSize: 12.5, color: VC.red)),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Text(track ? tr('lsNote') : tr('lsOffNote'), style: TextStyle(fontSize: 12, color: VC.sub)),
                        ),
                        TextField(
                          onChanged: (v) => setState(() => _q = v),
                          decoration: InputDecoration(
                            hintText: tr('lsSearch'),
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            filled: true,
                            fillColor: VC.card,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                          ),
                        ),
                        if (track && online > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                            child: Text(tr('lsOnlineCount', {'n': '$online'}), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VC.green)),
                          ),
                        const SizedBox(height: 10),
                        if (list.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 60),
                            child: Column(children: [
                              const IconBubble(Icons.inbox_rounded, size: 56),
                              const SizedBox(height: 12),
                              Text(tr('lsEmpty'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
                            ]),
                          )
                        else
                          Container(
                            decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
                            child: Column(children: [
                              for (var i = 0; i < list.length; i++) ...[
                                if (i > 0) Divider(height: 1, indent: 66, color: VC.rowLine),
                                Builder(builder: (context) {
                                  final c = list[i];
                                  final st = _status(c);
                                  final isOn = (c['state'] ?? '') == 'online';
                                  final name = (c['name'] ?? '').toString();
                                  return _row(
                                    lead: _Avatar(name, jid: (c['jid'] ?? '').toString()),
                                    title: name.isEmpty ? (c['jid'] ?? '').toString().split('@').first : name,
                                    sub: st.$1,
                                    onTap: () => _open(c),
                                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                      if (c['alert'] == true) Icon(Icons.notifications_active_rounded, size: 16, color: VC.sub),
                                      if (isOn)
                                        Container(
                                          margin: const EdgeInsets.only(left: 6),
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle),
                                        ),
                                    ]),
                                  );
                                }),
                              ],
                            ]),
                          ),
                      ],
                    ),
                  ),
      ),
    );
  }
}

/// One contact: current state, online / offline history, "watch" and "notify me when online".
class _LastSeenSheet extends StatefulWidget {
  final Map<String, dynamic> contact;
  final VoidCallback onChanged;
  const _LastSeenSheet({required this.contact, required this.onChanged});
  @override
  State<_LastSeenSheet> createState() => _LastSeenSheetState();
}

class _LastSeenSheetState extends State<_LastSeenSheet> {
  late bool _alert = widget.contact['alert'] == true;
  late bool _watching = widget.contact['watching'] == true;
  bool _busy = false;

  String get _jid => (widget.contact['jid'] ?? '').toString();

  Future<void> _setAlert(bool on) async {
    setState(() => _busy = true);
    try {
      await BotApi.I.presenceAlert(_jid, on);
      _alert = on;
      widget.onChanged();
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _watch() async {
    setState(() => _busy = true);
    try {
      await BotApi.I.presenceWatch(_jid);
      _watching = true;
      widget.onChanged();
      if (mounted) _toast(context, tr('lsWatchOk'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contact;
    final name = (c['name'] ?? '').toString();
    final digits = _jid.split('@').first.replaceAll(RegExp(r'[^0-9]'), '');
    final events = ((c['events'] as List?) ?? const []).whereType<Map>().toList();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 16),
            Center(child: _Avatar(name, size: 84, jid: _jid)),
            const SizedBox(height: 10),
            Text(name.isEmpty ? '+$digits' : name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            if (name.isNotEmpty && digits.isNotEmpty) Text('+$digits', textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 14)),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(14)),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                  child: Row(children: [
                    Expanded(child: Text(tr('lsAlert'), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600))),
                    Switch(value: _alert, onChanged: _busy ? null : _setAlert),
                  ]),
                ),
                Divider(height: 1, color: VC.rowLine),
                ListTile(
                  enabled: !_busy && !_watching,
                  leading: Icon(_watching ? Icons.visibility_rounded : Icons.visibility_outlined, color: VC.green),
                  title: Text(_watching ? tr('lsWatching') : tr('lsWatch'), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  onTap: _watch,
                ),
              ]),
            ),
            const SizedBox(height: 16),
            Text(tr('lsHistory'), style: TextStyle(fontSize: 12, color: VC.sub, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (events.isEmpty)
              Text(tr('lsNoEvents'), style: TextStyle(fontSize: 13, color: VC.sub))
            else
              Container(
                decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(14)),
                child: Column(children: [
                  for (var i = 0; i < events.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: VC.rowLine),
                    Builder(builder: (context) {
                      final e = events[i];
                      final on = e['state'] == 'online';
                      final at = (e['at'] as num?)?.toInt() ?? 0;
                      return ListTile(
                        dense: true,
                        leading: Icon(Icons.circle, size: 12, color: on ? VC.green : VC.sub),
                        title: Text(on ? tr('lsOnline') : tr('lsOffline'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        subtitle: Text(_time(context, at) + (e['initial'] == true ? '  ·  ${tr('lsFirst')}' : ''), style: TextStyle(fontSize: 12, color: VC.sub)),
                      );
                    }),
                  ],
                ]),
              ),
          ],
        ),
      ),
    );
  }
}
