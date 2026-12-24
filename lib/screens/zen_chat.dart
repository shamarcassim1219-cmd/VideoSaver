import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import '../core/bot_api.dart';
import '../core/config.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'photo_editor.dart';
import 'contact_screen.dart';

/// Zen Chat: one public room for everybody on Zanebot, and private messages. The rules (who may write, what is hidden) are on the
/// server, zenchat.js; these pages only show them.
class Zen {
  Zen._();
  /// Shown on the Bots tab? null = not asked yet. Only true once the server said so for this account.
  static final open = ValueNotifier<bool>(false);
  static final online = ValueNotifier<int>(0);

  static Future<Map<String, dynamic>> get(String p, [Map<String, String> q = const {}]) => BotApi.I.api('/api/zen/$p', query: q);
  static Future<Map<String, dynamic>> post(String p, Map<String, dynamic> b) => BotApi.I.api('/api/zen/$p', body: b);
  static String url(String p, Map<String, String> q) =>
      Uri.parse('${Config.botServer}/api/zen/$p').replace(queryParameters: {'device': BotApi.I.device, ...q}).toString();

  static Future<void> look() async {
    try {
      final d = await get('me');
      online.value = (d['count'] as num?)?.toInt() ?? 0;
      open.value = true;
    } on BotError catch (e) {
      if (e.code != 'net' && e.code != 'server') open.value = false; // no connection: it stays as it was
    } catch (_) {}
  }

  /// No screenshots and no screen recording while [on] (Android; an iPhone has no such switch).
  static int _secure = 0;
  static void secure(bool on) {
    _secure += on ? 1 : -1;
    const MethodChannel('zane/media').invokeMethod('secure', {'on': _secure > 0}).catchError((_) => null);
  }
}

void _say(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));
String _why(Object e) => e is BotError ? tx(e.message) : tr('retry');

const _faces = [Color(0xFF4AA3FF), Color(0xFFE8648C), Color(0xFFE09A2B), Color(0xFF9B7BFF), Color(0xFF2FB4A2), Color(0xFFE0625F), Color(0xFF6A8CF0), Color(0xFF3FA66B)];
Color _colorOf(String id) => _faces[id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xffff) % _faces.length];
String _time(num ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
String _when(num ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt()), n = DateTime.now();
  return d.year == n.year && d.month == n.month && d.day == n.day ? _time(ms) : '${d.day}/${d.month}';
}

String _dayName(num ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt()), n = DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inHours / 24;
  return days.round() == 0 ? tx('Today') : days.round() == 1 ? tx('Yesterday') : '${d.day}/${d.month}/${d.year}';
}

/// A quiet pattern behind the messages.
class _Dots extends CustomPainter {
  final Color color;
  const _Dots(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    var odd = false;
    for (var y = 12.0; y < size.height; y += 26, odd = !odd) {
      for (var x = odd ? 25.0 : 12.0; x < size.width; x += 26) {
        canvas.drawCircle(Offset(x, y), 1.4, p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}

/// Three dots that move while somebody writes.
class _Writing extends StatefulWidget {
  const _Writing();
  @override
  State<_Writing> createState() => _WritingState();
}

class _WritingState extends State<_Writing> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: VC.dark ? const Color(0xFF1D2824) : Colors.white,
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomRight: Radius.circular(18), bottomLeft: Radius.circular(5)),
        ),
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++)
              Container(
                margin: EdgeInsets.only(right: i < 2 ? 5 : 0),
                width: 7,
                height: 7,
                decoration: BoxDecoration(shape: BoxShape.circle, color: VC.green.withAlpha(70 + (185 * (1 - (((_a.value * 3 - i) % 3) / 1.5 - 1).abs().clamp(0.0, 1.0))).round())),
              ),
          ]),
        ),
      );
}

/// Photo or first letter, with the green dot of somebody who is here.
class ZenFace extends StatelessWidget {
  final String id, name;
  final int pv;
  final bool online;
  final double size;
  const ZenFace({super.key, required this.id, required this.name, this.pv = 0, this.online = false, this.size = 44});
  ZenFace.of(Map u, {super.key, this.size = 44})
      : id = (u['id'] ?? '').toString(),
        name = (u['name'] ?? '').toString(),
        pv = (u['pv'] as num?)?.toInt() ?? 0,
        online = u['online'] == true;

  @override
  Widget build(BuildContext context) {
    final letter = Center(child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: TextStyle(color: Colors.white, fontSize: size * 0.4, fontWeight: FontWeight.w800)));
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: _colorOf(id), shape: BoxShape.circle),
          clipBehavior: Clip.antiAlias,
          child: pv <= 0
              ? letter
              : CachedNetworkImage(
                  imageUrl: Zen.url('photo', {'u': id, 'v': '$pv'}),
                  cacheKey: 'zenface-$id-$pv',
                  httpHeaders: BotApi.I.headers,
                  fit: BoxFit.cover,
                  memCacheWidth: size > 60 ? 512 : 160,
                  placeholder: (_, __) => letter,
                  errorWidget: (_, __, ___) => letter,
                ),
        ),
        if (online)
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.3,
              height: size * 0.3,
              decoration: BoxDecoration(color: const Color(0xFF2ECC71), shape: BoxShape.circle, border: Border.all(color: VC.dialog, width: 2)),
            ),
          ),
      ]),
    );
  }
}

/// The first page: asks who this is, then shows the name form or the chats.
class ZenChatPage extends StatefulWidget {
  const ZenChatPage({super.key});
  @override
  State<ZenChatPage> createState() => _ZenChatPageState();
}

class _ZenChatPageState extends State<ZenChatPage> {
  Map<String, dynamic>? _me;
  bool _ready = false;
  BotError? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _err = null;
      _ready = false;
    });
    try {
      final d = await Zen.get('me');
      _me = (d['me'] as Map?)?.cast<String, dynamic>();
    } on BotError catch (e) {
      _err = e;
    } catch (_) {
      _err = BotError('net', tr('retry'));
    }
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        if (_ready && _err == null) return _me == null ? _ZenJoin(onDone: _load) : const _ZenHome();
        return Scaffold(
          appBar: AppBar(title: const Text('Zen Chat', style: TextStyle(fontWeight: FontWeight.w700))),
          body: !_ready
              ? Center(child: CircularProgressIndicator(color: VC.green))
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      IconBubble(_err!.code == 'net' ? Icons.wifi_off_rounded : Icons.lock_rounded, size: 72),
                      const SizedBox(height: 14),
                      Text(_why(_err!), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.4)),
                      const SizedBox(height: 18),
                      if (_err!.code == 'zen_out')
                        OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ContactScreen())), child: Text(tx('Contact us')))
                      else
                        OutlinedButton(onPressed: _load, child: Text(tr('retry'))),
                    ]),
                  ),
                ),
        );
      });
}

/// Name (also used to change it later), the rules and the age question.
class _ZenJoin extends StatefulWidget {
  final VoidCallback onDone;
  const _ZenJoin({required this.onDone});
  @override
  State<_ZenJoin> createState() => _ZenJoinState();
}

class _ZenJoinState extends State<_ZenJoin> {
  final _name = TextEditingController();
  Timer? _t;
  String? _bad;
  List<String> _suggest = const []; // free names to offer when the one asked for is taken
  bool _free = false, _adult = false, _busy = false;
  Uint8List? _photo; // sent right after the name was taken

  @override
  void dispose() {
    _t?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _t?.cancel();
    setState(() {
      _bad = null;
      _free = false;
      _suggest = const [];
    });
    if (v.trim().length < 4) return;
    _t = Timer(const Duration(milliseconds: 600), () async {
      try {
        await Zen.post('join', {'name': v, 'check': true, 'adult': true});
        if (mounted && _name.text == v) setState(() => _free = true);
      } on BotError catch (e) {
        if (mounted && _name.text == v) {
          setState(() {
            _bad = _why(e);
            _suggest = ((e.data['names'] as List?) ?? const []).map((x) => x.toString()).toList();
          });
        }
      } catch (_) {}
    });
  }

  void _useName(String s) {
    _name.value = TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));
    _changed(s);
  }

  Future<void> _pick() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 85);
      final b = await x?.readAsBytes();
      if (b != null && mounted) setState(() => _photo = b);
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Zen.post('join', {'name': _name.text, 'adult': _adult});
      if (_photo != null) {
        try {
          await Zen.post('photo', {'image': base64Encode(_photo!)});
        } catch (e) {
          if (mounted) _say(context, _why(e)); // he is in; the photo can be added again on the profile
        }
      }
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) {
        setState(() {
          _bad = _why(e);
          if (e is BotError) _suggest = ((e.data['names'] as List?) ?? const []).map((x) => x.toString()).toList();
        });
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _rule(IconData i, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          IconBubble(i, size: 36),
          const SizedBox(width: 12),
          Expanded(child: Text(tx(t), style: const TextStyle(fontSize: 13.5, height: 1.35))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final n = _name.text.trim(), line = _bad ?? (_free ? tx('This name is free') : tx('English letters and numbers'));
    final edge = _bad != null ? VC.red : _free ? VC.green : VC.line;
    return Scaffold(
      appBar: AppBar(title: const Text('Zen Chat', style: TextStyle(fontWeight: FontWeight.w700))),
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 16), children: [
            Center(
              child: Semantics(
                button: true,
                label: tx('Add a photo'),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _busy ? null : _pick,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.green, width: 2.5)),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        transitionBuilder: (w, a) => ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: w)),
                        child: _photo != null
                            ? ClipOval(key: const ValueKey('p'), child: Image.memory(_photo!, width: 104, height: 104, fit: BoxFit.cover))
                            : n.isEmpty
                                ? IconBubble(Icons.person_rounded, key: const ValueKey('e'), size: 104, bg: VC.card)
                                : ZenFace(key: ValueKey(n[0].toLowerCase()), id: n[0].toLowerCase(), name: n, size: 104),
                      ),
                    ),
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle, border: Border.all(color: VC.bg, width: 3)),
                        child: const Icon(Icons.photo_camera_rounded, size: 17, color: Colors.white),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(tx('Choose your name'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 20),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: edge, width: 1.6)),
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              child: Row(children: [
                Text('@', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: VC.green)),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _name,
                    onChanged: _changed,
                    maxLength: 20,
                    autocorrect: false,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]'))],
                    decoration: InputDecoration(hintText: tx('Your name'), counterText: '', border: InputBorder.none, hintStyle: TextStyle(color: VC.sub, fontWeight: FontWeight.w500)),
                  ),
                ),
                if (_bad != null) Icon(Icons.error_rounded, color: VC.red) else if (_free) Icon(Icons.check_circle_rounded, color: VC.green),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(line, style: TextStyle(fontSize: 12.5, height: 1.35, color: _bad != null ? VC.red : _free ? VC.green : VC.sub)),
            ),
            if (_suggest.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in _suggest)
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: _busy ? null : () => _useName(s),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(20), border: Border.all(color: VC.green.withAlpha(90))),
                          child: Text('@$s', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VC.green)),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            VCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(children: [
                _rule(Icons.favorite_rounded, 'Be kind to everybody'),
                _rule(Icons.shield_rounded, 'Do not send money or passwords'),
                _rule(Icons.flag_rounded, 'Hold a bad message to report it'),
              ]),
            ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _adult = !_adult),
                child: Row(children: [
                  Checkbox(value: _adult, activeColor: VC.green, onChanged: (v) => setState(() => _adult = v ?? false)),
                  Expanded(child: Text(tx('I am 18 or older'), style: const TextStyle(fontSize: 13.5, height: 1.3))),
                ]),
              ),
              const SizedBox(height: 8),
              GreenButton(tx('Start'), busy: _busy, onPressed: _adult && n.length >= 4 && _bad == null ? _go : null),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The public room and the private chats.
class _ZenHome extends StatefulWidget {
  const _ZenHome();
  @override
  State<_ZenHome> createState() => _ZenHomeState();
}

class _ZenHomeState extends State<_ZenHome> with WidgetsBindingObserver {
  static Map<String, dynamic>? _last; // the list of before is there at once
  Map<String, dynamic>? _d = _last;
  Timer? _t;
  bool _asking = false, _front = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _t = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_front && ModalRoute.of(context)?.isCurrent == true) _load();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => _front = s == AppLifecycleState.resumed;

  Future<void> _load() async {
    if (_asking) return;
    _asking = true;
    try {
      final d = await Zen.get('list');
      _last = d;
      if (mounted) setState(() {
        _d = d;
        _err = null;
      });
    } catch (e) {
      if (mounted && _d == null) setState(() => _err = _why(e));
    } finally {
      _asking = false;
    }
  }

  void _open(Widget w) => Navigator.of(context).push(smoothRoute(w)).then((_) {
        if (mounted) _load();
      });

  Widget _count(int n) => n <= 0
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(12)),
          child: Text(n > 98 ? '99+' : '$n', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
        );

  String _line(Map? m, {bool room = false}) {
    if (m == null) return tx('Say hello!');
    final who = m['me'] == true ? '${tr('you')}: ' : room ? '@${m['name']}: ' : '';
    return who + switch (m['k']) { 'photo' => tx('Photo'), 'voice' => tx('Voice message'), 'gone' => tx('Deleted'), 'hidden' => tx('Hidden'), _ => (m['text'] ?? '').toString().replaceAll('\n', ' ') };
  }

  @override
  Widget build(BuildContext context) {
    final d = _d, me = (d?['me'] as Map?) ?? const {}, room = (d?['room'] as Map?) ?? const {}, pairs = ((d?['pairs'] as List?) ?? const []).cast<Map>();
    final count = (d?['count'] as num?)?.toInt() ?? 0, here = ((d?['here'] as List?) ?? const []).cast<Map>();
    return Scaffold(
      appBar: AppBar(title: const Text('Zen Chat', style: TextStyle(fontWeight: FontWeight.w700)), actions: [
        IconButton(tooltip: tx('Search a name'), onPressed: () => _open(const _ZenPeople()), icon: const Icon(Icons.search_rounded)),
        if (d != null)
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Semantics(button: true, label: tx('My profile'), child: InkWell(customBorder: const CircleBorder(), onTap: () => _open(_ZenMe(d: d)), child: ZenFace.of({...me, 'online': false}, size: 34))),
          ),
      ]),
      body: d == null
          ? Center(
              child: _err == null
                  ? CircularProgressIndicator(color: VC.green)
                  : Padding(padding: const EdgeInsets.all(30), child: Text(_err!, textAlign: TextAlign.center)))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 6, 16, 28), children: [
                Material(
                  color: Colors.transparent,
                  child: Ink(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFF1FA67A), Color(0xFF0E6B52)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _open(const ZenRoom()),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(children: [
                          Container(width: 52, height: 52, decoration: BoxDecoration(color: Colors.white.withAlpha(45), shape: BoxShape.circle), child: const Icon(Icons.groups_rounded, color: Colors.white, size: 30)),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(tx('Everybody'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 2),
                              Text(_line(room['last'] as Map?, room: true), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          if (((room['new'] as num?)?.toInt() ?? 0) > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                              child: Text('${room['new']}', style: const TextStyle(color: Color(0xFF0E6B52), fontSize: 12, fontWeight: FontWeight.w800)),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _open(const _ZenPeople()),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 0, 6),
                    child: Row(children: [
                      const Icon(Icons.circle, size: 10, color: Color(0xFF2ECC71)),
                      const SizedBox(width: 7),
                      Expanded(child: Text(tx('{n} here now', {'n': '$count'}), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                      Icon(Icons.chevron_right_rounded, color: VC.chevron),
                    ]),
                  ),
                ),
                if (here.isNotEmpty)
                  SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: here.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, i) => InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => zenPerson(context, here[i].cast<String, dynamic>()),
                        child: SizedBox(
                          width: 68,
                          child: Column(children: [
                            ZenFace.of(here[i], size: 54),
                            const SizedBox(height: 5),
                            Text('${here[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11.5, color: VC.sub)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                SectionLabel(tx('Private messages')),
                if (pairs.isEmpty)
                  VCard(
                    child: Row(children: [
                      const IconBubble(Icons.chat_bubble_rounded, size: 40),
                      const SizedBox(width: 12),
                      Expanded(child: Text(tx('No private messages yet'), style: TextStyle(color: VC.sub, height: 1.4))),
                    ]),
                  )
                else
                  VCard(
                    padding: EdgeInsets.zero,
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(children: [
                        for (final u in pairs)
                          InkWell(
                            onTap: () => _open(ZenRoom(other: u.cast<String, dynamic>())),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              child: Row(children: [
                                ZenFace.of(u),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text('@${u['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 1),
                                    Text(_line(u['last'] as Map?), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub)),
                                  ]),
                                ),
                                const SizedBox(width: 8),
                                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                  Text(_when(u['at'] as num? ?? 0), style: TextStyle(fontSize: 11.5, color: VC.sub)),
                                  const SizedBox(height: 4),
                                  _count((u['new'] as num?)?.toInt() ?? 0),
                                ]),
                              ]),
                            ),
                          ),
                      ]),
                    ),
                  ),
              ]),
            ),
    );
  }
}

/// Who is here now, and the search.
class _ZenPeople extends StatefulWidget {
  const _ZenPeople();
  @override
  State<_ZenPeople> createState() => _ZenPeopleState();
}

class _ZenPeopleState extends State<_ZenPeople> {
  final _q = TextEditingController();
  List<Map>? _l;
  int _count = 0;
  Timer? _t, _typeT;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 6), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    _typeT?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final q = _q.text;
    try {
      final d = await Zen.get('people', {'q': q});
      if (!mounted || _q.text != q) return;
      setState(() {
        _l = ((d['people'] as List?) ?? const []).cast<Map>();
        _count = (d['count'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      if (mounted && _l == null) setState(() => _l = const []);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('{n} here now', {'n': '$_count'}), style: const TextStyle(fontWeight: FontWeight.w700))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _q,
              autocorrect: false,
              onChanged: (_) {
                _typeT?.cancel();
                _typeT = Timer(const Duration(milliseconds: 350), _load);
              },
              decoration: InputDecoration(
                hintText: tx('Search a name'),
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: VC.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: _l == null
                ? Center(child: CircularProgressIndicator(color: VC.green))
                : _l!.isEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Text(_q.text.isEmpty ? tx('Nobody else is here right now.') : tx('Nobody has this name.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))))
                    : ListView.builder(
                        itemCount: _l!.length,
                        itemBuilder: (_, i) => ListTile(
                          leading: ZenFace.of(_l![i], size: 42),
                          title: Text('@${_l![i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: _l![i]['online'] == true ? Text(tx('Online'), style: TextStyle(fontSize: 12.5, color: VC.green)) : null,
                          onTap: () => zenPerson(context, _l![i].cast<String, dynamic>()),
                        ),
                      ),
          ),
        ]),
      );
}

/// Photo, name, blocked people.
class _ZenMe extends StatefulWidget {
  final Map<String, dynamic> d;
  const _ZenMe({required this.d});
  @override
  State<_ZenMe> createState() => _ZenMeState();
}

class _ZenMeState extends State<_ZenMe> {
  late Map _me = (widget.d['me'] as Map?) ?? const {};
  late final List<Map> _blocked = ((widget.d['blocked'] as List?) ?? const []).cast<Map>().toList();
  bool _busy = false;

  Future<void> _run(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final d = await f();
      if (mounted && d['me'] is Map) setState(() => _me = d['me'] as Map);
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _photo() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 85);
      if (x == null || !mounted) return;
      final b = await x.readAsBytes();
      await _run(() => Zen.post('photo', {'image': base64Encode(b)}));
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: (_me['name'] ?? '').toString());
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Change the name')),
        content: TextField(
          controller: c,
          maxLength: 20,
          autofocus: true,
          autocorrect: false,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]'))],
          decoration: InputDecoration(prefixText: '@', helperText: tx('The name can be changed once in 7 days.'), helperMaxLines: 2),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('save'))),
        ],
      ),
    );
    if (v != null && v.isNotEmpty && v.toLowerCase() != _me['name'] && mounted) await _run(() => Zen.post('join', {'name': v}));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('My profile'), style: const TextStyle(fontWeight: FontWeight.w700))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 28), children: [
          Center(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _busy ? null : _photo,
              child: Stack(alignment: Alignment.center, children: [
                ZenFace.of({..._me, 'online': false}, size: 116),
                if (_busy) const CircularProgressIndicator(color: Colors.white),
                Positioned(right: 0, bottom: 0, child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: const Icon(Icons.photo_camera_rounded, size: 18, color: Colors.white))),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Text('@${_me['name'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 18),
          VCard(
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: Column(children: [
                ListTile(leading: Icon(Icons.edit_rounded, color: VC.green), title: Text(tx('Change the name')), onTap: _busy ? null : _rename),
                if (((_me['pv'] as num?) ?? 0) > 0)
                  ListTile(leading: Icon(Icons.no_photography_rounded, color: VC.red), title: Text(tx('Remove the photo')), onTap: _busy ? null : () => _run(() => Zen.post('photo', {'remove': true}))),
              ]),
            ),
          ),
          if (_blocked.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionLabel(tx('Blocked')),
            VCard(
              padding: EdgeInsets.zero,
              child: Material(
                type: MaterialType.transparency,
                child: Column(children: [
                  for (final u in [..._blocked])
                    ListTile(
                      leading: ZenFace.of(u, size: 38),
                      title: Text('@${u['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: TextButton(
                        onPressed: () => _run(() async {
                          final r = await Zen.post('block', {'user': u['id'], 'on': false});
                          _blocked.remove(u);
                          return r;
                        }),
                        child: Text(tx('Unblock')),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ]),
      );
}

/// A person's card: photo, write, block, report.
Future<void> zenPerson(BuildContext context, Map<String, dynamic> u, {bool inChat = false}) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (s) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            InkWell(
              customBorder: const CircleBorder(),
              onTap: ((u['pv'] as num?) ?? 0) > 0
                  ? () => Navigator.of(context).push(smoothRoute(ZenPhoto(url: Zen.url('photo', {'u': '${u['id']}', 'v': '${u['pv']}'}), cacheKey: 'zenface-${u['id']}-${u['pv']}', title: '@${u['name']}')))
                  : null,
              child: ZenFace.of(u, size: 92),
            ),
            const SizedBox(height: 10),
            Text('@${u['name']}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            if (!inChat)
              GreenButton(tx('Message'), onPressed: () {
                Navigator.pop(s);
                Navigator.of(context).push(smoothRoute(ZenRoom(other: u)));
              }),
            const SizedBox(height: 4),
            ListTile(
              leading: Icon(Icons.flag_rounded, color: VC.red),
              title: Text(tx('Report')),
              onTap: () {
                Navigator.pop(s);
                zenReport(context, '${u['id']}');
              },
            ),
            ListTile(
              leading: Icon(Icons.block_rounded, color: VC.red),
              title: Text(tx('Block')),
              onTap: () async {
                Navigator.pop(s);
                try {
                  await Zen.post('block', {'user': u['id']});
                  if (context.mounted) _say(context, tx('Blocked'));
                } catch (e) {
                  if (context.mounted) _say(context, _why(e));
                }
              },
            ),
          ]),
        ),
      ),
    );

const _reasons = [('spam', 'Spam or advertising'), ('rude', 'Rude or hateful'), ('sexual', 'Sexual things'), ('scam', 'A scam'), ('child', 'Somebody under 18 is in danger'), ('other', 'Something else')];
Future<void> zenReport(BuildContext context, String user, {String? mid}) async {
  final why = await showDialog<String>(
    context: context,
    builder: (d) => SimpleDialog(
      backgroundColor: VC.dialog,
      title: Text(tx('What is wrong?')),
      children: [
        for (final (k, t) in _reasons) SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13), onPressed: () => Navigator.pop(d, k), child: Text(tx(t), style: const TextStyle(fontSize: 15))),
      ],
    ),
  );
  if (why == null || !context.mounted) return;
  try {
    await Zen.post('report', {'user': user, 'why': why, if (mid != null) 'mid': mid});
    if (context.mounted) _say(context, tx('Report sent'));
  } catch (e) {
    if (context.mounted) _say(context, _why(e));
  }
}

/// One photo on the whole screen. No screenshots here (Android).
class ZenPhoto extends StatefulWidget {
  final String url, cacheKey, title;
  const ZenPhoto({super.key, required this.url, required this.cacheKey, this.title = ''});
  @override
  State<ZenPhoto> createState() => _ZenPhotoState();
}

class _ZenPhotoState extends State<ZenPhoto> {
  @override
  void initState() {
    super.initState();
    Zen.secure(true);
  }

  @override
  void dispose() {
    Zen.secure(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 17))),
        body: Center(
          child: InteractiveViewer(
            maxScale: 5,
            child: CachedNetworkImage(
              imageUrl: widget.url,
              cacheKey: widget.cacheKey,
              httpHeaders: BotApi.I.headers,
              placeholder: (_, __) => const CircularProgressIndicator(color: Colors.white),
              errorWidget: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
            ),
          ),
        ),
      );
}

/// One chat: [other] == null is the public room.
class ZenRoom extends StatefulWidget {
  final Map<String, dynamic>? other;
  const ZenRoom({super.key, this.other});
  @override
  State<ZenRoom> createState() => _ZenRoomState();
}

class _ZenRoomState extends State<ZenRoom> with WidgetsBindingObserver {
  static final _kept = <String, List<Map<String, dynamic>>>{}; // the last messages of every chat opened now: there at once
  static bool _numberOk = false; // asked once: a phone number in the public room
  late final String _with = (widget.other?['id'] ?? 'all').toString();
  late final List<Map<String, dynamic>> _msgs = [...?_kept[_with]];
  final _people = <String, Map>{};
  final _text = TextEditingController(), _scroll = ScrollController(), _rec = AudioRecorder();
  late Map<String, dynamic>? _other = widget.other;
  Map<String, dynamic> _st = const {};
  String _sig = '';
  int _count = 0, _run = 0;
  bool _more = false, _loadingOld = false, _loaded = false, _sending = false, _front = true, _gone = false;
  String? _err;
  Map<String, dynamic>? _re;
  // recording
  bool _recording = false;
  int _secs = 0;
  Timer? _recT;
  DateTime _told = DateTime(2000);
  Timer? _quiet;

  bool get _room => widget.other == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _older();
    });
    _listen();
  }

  @override
  void dispose() {
    _gone = true;
    _run++;
    WidgetsBinding.instance.removeObserver(this);
    _recT?.cancel();
    _quiet?.cancel();
    _endRec(_recording);
    _kept[_with] = _msgs.length > 40 ? _msgs.sublist(_msgs.length - 40) : _msgs;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The page was closed: a voice message that was being recorded is thrown away.
  Future<void> _endRec(bool on) async {
    try {
      final p = on ? await _rec.stop() : null;
      if (p != null) await File(p).delete();
    } catch (_) {}
    try {
      await _rec.dispose();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      if (!_front) {
        _front = true;
        _listen();
      }
    } else if (s == AppLifecycleState.paused) {
      _front = false;
      _run++; // nobody looks: no waiting request, not online, nothing is marked as read
      if (_recording) _stopRec(send: false);
    }
  }

  void _take(Map<String, dynamic> d) {
    for (final e in ((d['people'] as Map?) ?? const {}).entries) {
      _people[e.key.toString()] = e.value as Map;
    }
    for (final m in ((d['msgs'] as List?) ?? const [])) {
      final x = (m as Map).cast<String, dynamic>(), i = _msgs.indexWhere((o) => o['id'] == x['id']);
      i < 0 ? _msgs.add(x) : _msgs[i] = x;
    }
    _msgs.sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
  }

  /// Asks and waits: the server answers as soon as something changes. One loop at a time ([_run]).
  Future<void> _listen() async {
    final run = ++_run;
    var after = 0, fails = 0; // starting: the newest page, whatever was kept
    while (!_gone && run == _run) {
      try {
        final d = await Zen.get('chat', {'with': _with, if (after > 0) ...{'after': '$after', 'wait': '20', 'sig': _sig}});
        if (_gone || run != _run) return;
        fails = 0;
        if (after == 0) {
          _msgs.clear();
          _more = d['more'] == true;
        }
        setState(() {
          _take(d);
          _st = d;
          _sig = (d['sig'] ?? '').toString();
          _count = (d['count'] as num?)?.toInt() ?? 0;
          if (d['other'] is Map) _other = (d['other'] as Map).cast<String, dynamic>();
          _loaded = true;
          _err = null;
        });
        for (final m in ((d['msgs'] as List?) ?? const [])) {
          final s = ((m as Map)['seq'] as num).toInt();
          if (s > after) after = s;
        }
        // an empty room: there is nothing to wait after yet
        if (after == 0) after = 1;
      } on BotError catch (e) {
        if (_gone || run != _run) return;
        if (!const ['net', 'server', 'too_many'].contains(e.code)) return setState(() => _err = _why(e));
        if (!_loaded) setState(() => _err = _why(e));
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 6)));
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: (++fails).clamp(1, 6)));
      }
    }
  }

  Future<void> _older() async {
    if (_loadingOld || !_more || _msgs.isEmpty) return;
    _loadingOld = true;
    try {
      final d = await Zen.get('chat', {'with': _with, 'before': '${_msgs.first['at']}'});
      if (mounted) setState(() {
        _more = d['more'] == true;
        _take(d);
      });
    } catch (_) {}
    _loadingOld = false;
  }

  void _typing(String kind) {
    if (kind != 'stop' && DateTime.now().difference(_told).inMilliseconds < 2500) return;
    _told = kind == 'stop' ? DateTime(2000) : DateTime.now();
    Zen.post('typing', {'with': _with, 'kind': kind}).then((_) {}, onError: (_) {});
  }

  void _typed(String v) {
    setState(() {}); // microphone or send
    _quiet?.cancel();
    if (v.trim().isEmpty) return _typing('stop');
    _typing('typing');
    _quiet = Timer(const Duration(seconds: 4), () => _typing('stop'));
  }

  void _down() {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<bool> _send(Map<String, dynamic> b) async {
    if (_sending) return false;
    setState(() => _sending = true);
    try {
      final d = await Zen.post('send', {'with': _with, ...b, if (_re != null) 're': _re!['id']});
      if (!mounted) return true;
      setState(() {
        _take({'msgs': [d['msg']]});
        _re = null;
      });
      _down();
      return true;
    } catch (e) {
      if (mounted) _say(context, _why(e));
      return false;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendText() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    if (_room && !_numberOk && RegExp(r'\d(?:[\s-]?\d){8,}').hasMatch(t)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: VC.dialog,
          title: Text(tx('Share this number?')),
          content: Text(tx('Everybody can see it.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
            TextButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('send'))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      _numberOk = true;
    }
    _quiet?.cancel();
    if (await _send({'text': t}) && mounted && _text.text.trim() == t) setState(_text.clear);
  }

  Future<void> _photo() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      if (x == null || !mounted) return;
      final b = await x.readAsBytes();
      // like WhatsApp: the photo opens big, with a caption box, and goes only on Send. No view-once in Zen Chat.
      final e = await PhotoEditor.open(context, b, caption: _text.text.trim(), allowOnce: false);
      if (e == null || !mounted) return;
      if (e.bytes.length > 3400000) {
        if (mounted) _say(context, tr('mediaTooBig'));
        return;
      }
      final t = e.caption.trim(), had = _text.text.trim();
      if (await _send({'image': base64Encode(e.bytes), if (t.isNotEmpty) 'text': t}) && mounted && _text.text.trim() == had) setState(_text.clear);
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
  }

  Future<void> _startRec() async {
    if (_sending || _recording) return;
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) _say(context, tr('micDenied'));
        return;
      }
      final dir = await Downloads.getTempDir();
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 48000, sampleRate: 44100, numChannels: 1), path: '$dir/zen-${DateTime.now().millisecondsSinceEpoch}.m4a');
      if (!mounted) return;
      setState(() {
        _recording = true;
        _secs = 0;
      });
      _typing('recording');
      _recT = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _secs++);
        _typing('recording');
        if (_secs >= 120) _stopRec();
      });
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
  }

  Future<void> _stopRec({bool send = true}) async {
    if (!_recording) return;
    _recT?.cancel();
    final secs = _secs;
    if (mounted) setState(() => _recording = false);
    _typing('stop');
    try {
      final path = await _rec.stop();
      if (path == null) return;
      final f = File(path);
      if (send && secs >= 1) await _send({'audio': base64Encode(await f.readAsBytes()), 'secs': secs});
      await f.delete();
    } catch (_) {}
  }

  Future<void> _delete(Map m) async {
    try {
      final d = await Zen.post('delete', {'with': _with, 'mid': m['id']});
      if (mounted) setState(() => _take({'msgs': [d['msg']]}));
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
  }

  Map<String, dynamic> _person(Map m) {
    final id = m['from'].toString();
    return {'id': id, ...?(_people[id]?.cast<String, dynamic>()), if (!_room) ...?_other};
  }

  void _hold(Map<String, dynamic> m) {
    if (m['k'] == 'gone' || m['k'] == 'hidden') return;
    HapticFeedback.selectionClick();
    final me = m['me'] == true;
    Widget row(IconData i, String t, VoidCallback f, {bool red = false}) => ListTile(
          leading: Icon(i, color: red ? VC.red : VC.green),
          title: Text(tx(t)),
          onTap: () {
            Navigator.pop(context);
            f();
          },
        );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            row(Icons.reply_rounded, 'Reply', () => setState(() => _re = m)),
            if ((m['text'] ?? '').toString().isNotEmpty)
              row(Icons.copy_rounded, 'Copy', () {
                Clipboard.setData(ClipboardData(text: m['text'].toString()));
                _say(context, tr('copied'));
              }),
            if (!me && _room) row(Icons.chat_bubble_rounded, 'Write to this person alone', () => Navigator.of(context).push(smoothRoute(ZenRoom(other: _person(m))))),
            if (me) row(Icons.delete_rounded, 'Delete for everybody', () => _delete(m), red: true),
            if (!me) row(Icons.flag_rounded, 'Report', () => zenReport(context, m['from'].toString(), mid: m['id'].toString()), red: true),
            const SizedBox(height: 6),
          ]),
        ),
      ),
    );
  }

  String _status() {
    final who = ((_st['typing'] as List?) ?? const []).cast<Map>();
    if (who.isNotEmpty) {
      final t = who.first['kind'] == 'recording' ? tx('recording…') : tx('typing…');
      return _room ? (who.length > 1 ? tx('{n} people are writing…', {'n': '${who.length}'}) : '@${who.first['name']} $t') : t;
    }
    if (_room) return _count > 0 ? tx('{n} here now', {'n': '$_count'}) : '';
    return _st['online'] == true ? tx('Online') : '';
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        final status = _status(), blocked = _st['blocked'] == true;
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: InkWell(
              onTap: _room || _other == null ? () => Navigator.of(context).push(smoothRoute(const _ZenPeople())) : () => zenPerson(context, _other!, inChat: true),
              child: Row(children: [
                if (_room)
                  Container(width: 38, height: 38, decoration: const BoxDecoration(color: Color(0xFF1FA67A), shape: BoxShape.circle), child: const Icon(Icons.groups_rounded, color: Colors.white, size: 22))
                else
                  ZenFace.of({...?_other, 'online': _st['online'] == true}, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_room ? tx('Everybody') : '@${_other?['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    if (status.isNotEmpty) Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.green, fontWeight: FontWeight.w500)),
                  ]),
                ),
              ]),
            ),
          ),
          body: Column(children: [
            Expanded(
              child: CustomPaint(
              painter: _Dots(VC.sub.withAlpha(VC.dark ? 20 : 26)),
              child: !_loaded && _msgs.isEmpty
                  ? Center(child: _err == null ? CircularProgressIndicator(color: VC.green) : Padding(padding: const EdgeInsets.all(30), child: Text(_err!, textAlign: TextAlign.center)))
                  : _msgs.isEmpty
                      ? Center(child: Text(tx('Say hello!'), style: TextStyle(color: VC.sub, fontSize: 15)))
                      : ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          itemCount: _msgs.length,
                          itemBuilder: (_, i) {
                            final k = _msgs.length - 1 - i;
                            return _bubble(_msgs[k], k > 0 ? _msgs[k - 1] : null, i > 0 ? _msgs[k + 1] : null);
                          },
                        ),
            )),
            if (((_st['typing'] as List?) ?? const []).isNotEmpty) const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.fromLTRB(12, 0, 0, 4), child: _Writing())),
            if (_err != null && _loaded)
              Container(width: double.infinity, color: VC.red.withAlpha(30), padding: const EdgeInsets.all(12), child: Text(_err!, textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontSize: 13)))
            else if (blocked)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: OutlinedButton(
                    onPressed: () async {
                      try {
                        await Zen.post('block', {'user': _with, 'on': false});
                        _listen();
                      } catch (e) {
                        if (context.mounted) _say(context, _why(e));
                      }
                    },
                    child: Text(tx('Unblock')),
                  ),
                ),
              )
            else
              _input(),
          ]),
        );
      });

  Widget _bubble(Map<String, dynamic> m, Map<String, dynamic>? before, Map<String, dynamic>? next) {
    final me = m['me'] == true, k = m['k'], from = m['from'].toString();
    final first = before == null || before['from'] != from || (m['at'] as num) - (before['at'] as num) > 300000;
    final day = before == null || DateTime.fromMillisecondsSinceEpoch((before['at'] as num).toInt()).day != DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()).day;
    // the last one of a row gets the small corner, like a speech bubble
    final end = next == null || next['from'] != from || (next['at'] as num) - (m['at'] as num) > 300000;
    final p = _people[from], off = k == 'gone' || k == 'hidden';
    final read = !_room && me && ((_st['read'] as num?) ?? 0) >= (m['at'] as num);
    final re = m['re'] as Map?;
    final box = GestureDetector(
      onLongPress: () => _hold(m),
      child: Container(
        margin: EdgeInsets.only(top: first ? 8 : 2),
        padding: k == 'photo' ? const EdgeInsets.all(5) : const EdgeInsets.fromLTRB(12, 8, 12, 6),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.74),
        decoration: BoxDecoration(
          color: me ? (VC.dark ? const Color(0xFF0B5D45) : const Color(0xFFD7F5E3)) : (VC.dark ? const Color(0xFF1D2824) : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(!me && end ? 5 : 18),
            bottomRight: Radius.circular(me && end ? 5 : 18),
          ),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(22), blurRadius: 3, offset: const Offset(0, 1))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (_room && !me && first)
            Padding(
              padding: EdgeInsets.fromLTRB(k == 'photo' ? 6 : 0, 0, 0, 3),
              child: Text('@${p?['name'] ?? ''}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _colorOf(from))),
            ),
          if (re != null)
            Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.fromLTRB(9, 5, 9, 5),
              decoration: BoxDecoration(color: Colors.black.withAlpha(VC.dark ? 50 : 16), borderRadius: BorderRadius.circular(9), border: Border(left: BorderSide(color: VC.green, width: 3))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('@${re['name']}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VC.green)),
                Text('${re['text']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
              ]),
            ),
          if (k == 'photo')
            GestureDetector(
              onTap: () => Navigator.of(context).push(smoothRoute(ZenPhoto(url: Zen.url('file', {'with': _with, 'mid': '${m['id']}'}), cacheKey: 'zen-${m['id']}'))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: Zen.url('file', {'with': _with, 'mid': '${m['id']}'}),
                  cacheKey: 'zen-${m['id']}',
                  httpHeaders: BotApi.I.headers,
                  width: 230,
                  height: 230,
                  fit: BoxFit.cover,
                  memCacheWidth: 700,
                  placeholder: (_, __) => Container(width: 230, height: 230, color: Colors.black12, alignment: Alignment.center, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)),
                  errorWidget: (_, __, ___) => Container(width: 230, height: 120, color: Colors.black12, alignment: Alignment.center, child: Icon(Icons.broken_image_outlined, color: VC.sub)),
                ),
              ),
            ),
          if (k == 'voice') _ZenVoice(key: ValueKey(m['id']), url: Zen.url('file', {'with': _with, 'mid': '${m['id']}'}), secs: (m['secs'] as num?)?.toInt() ?? 0),
          if (off)
            Text(k == 'gone' ? tx('Deleted') : tx('Hidden'), style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: VC.sub))
          else if ((m['text'] ?? '').toString().isNotEmpty)
            Padding(padding: k == 'photo' ? const EdgeInsets.fromLTRB(6, 6, 6, 0) : EdgeInsets.zero, child: Text(m['text'].toString(), style: const TextStyle(fontSize: 15, height: 1.32))),
          Padding(
            padding: EdgeInsets.only(top: 2, left: k == 'photo' ? 6 : 0),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(_time(m['at'] as num), style: TextStyle(fontSize: 10.5, color: VC.sub)),
              if (me && !_room && !off) ...[const SizedBox(width: 4), Icon(read ? Icons.done_all_rounded : Icons.done_rounded, size: 14, color: read ? const Color(0xFF4AA3FF) : VC.sub)],
            ]),
          ),
        ]),
      ),
    );
    return Column(children: [
      if (day)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
            decoration: BoxDecoration(color: VC.dark ? const Color(0xFF1D2824) : Colors.white, borderRadius: BorderRadius.circular(12)),
            child: Text(_dayName(m['at'] as num), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VC.sub)),
          ),
        ),
      Row(mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (_room && !me)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: end
                ? InkWell(customBorder: const CircleBorder(), onTap: () => zenPerson(context, _person(m)), child: ZenFace(id: from, name: (p?['name'] ?? '').toString(), pv: (p?['pv'] as num?)?.toInt() ?? 0, size: 32))
                : const SizedBox(width: 32),
          ),
        Flexible(child: box),
      ]),
    ]);
  }

  Widget _input() {
    final has = _text.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_re != null)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(14), border: Border(left: BorderSide(color: VC.green, width: 3))),
              child: Row(children: [
                Expanded(
                  child: Text(switch (_re!['k']) { 'photo' => tx('Photo'), 'voice' => tx('Voice message'), _ => (_re!['text'] ?? '').toString() }, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VC.sub)),
                ),
                IconButton(onPressed: () => setState(() => _re = null), icon: const Icon(Icons.close_rounded, size: 19)),
              ]),
            ),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(color: VC.dark ? const Color(0xFF1D2824) : Colors.white, borderRadius: BorderRadius.circular(25)),
                child: _recording
                    ? Row(children: [
                        const SizedBox(width: 16),
                        Icon(Icons.fiber_manual_record_rounded, color: VC.red, size: 16),
                        const SizedBox(width: 8),
                        Expanded(child: Text('${_secs ~/ 60}:${(_secs % 60).toString().padLeft(2, '0')}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                        TextButton(onPressed: () => _stopRec(send: false), child: Text(tr('cancel'))),
                      ])
                    : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        const SizedBox(width: 18),
                        Expanded(
                          child: TextField(
                            controller: _text,
                            onChanged: _typed,
                            minLines: 1,
                            maxLines: 5,
                            maxLength: 1000,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(hintText: tr('typeMessage'), counterText: '', border: InputBorder.none),
                          ),
                        ),
                        IconButton(tooltip: tx('Add a photo'), onPressed: _sending ? null : _photo, icon: Icon(Icons.photo_camera_outlined, color: VC.sub)),
                      ]),
              ),
            ),
            const SizedBox(width: 7),
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: VC.green),
                tooltip: has || _recording ? tr('send') : tx('Voice message'),
                onPressed: _sending ? null : _recording ? () => _stopRec() : has ? _sendText : _startRec,
                icon: _sending
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(has || _recording ? Icons.send_rounded : Icons.mic_rounded, color: Colors.white),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// A voice message: loaded with the login when it is tapped, played from a temporary file.
class _ZenVoice extends StatefulWidget {
  final String url;
  final int secs;
  const _ZenVoice({super.key, required this.url, required this.secs});
  @override
  State<_ZenVoice> createState() => _ZenVoiceState();
}

class _ZenVoiceState extends State<_ZenVoice> {
  static VideoPlayerController? _playing; // one at a time
  VideoPlayerController? _vc;
  File? _file;
  bool _loading = false, _bad = false;

  @override
  void dispose() {
    if (_playing == _vc) _playing = null;
    _vc?.dispose();
    _file?.delete().then((_) {}, onError: (_) {});
    super.dispose();
  }

  Future<void> _tap() async {
    if (_loading) return;
    if (_vc == null) {
      setState(() {
        _loading = true;
        _bad = false;
      });
      VideoPlayerController? vc;
      try {
        final r = await http.get(Uri.parse(widget.url), headers: BotApi.I.headers).timeout(const Duration(seconds: 60));
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('HTTP ${r.statusCode}');
        final f = File('${await Downloads.getTempDir()}/zenv-${DateTime.now().microsecondsSinceEpoch}.m4a');
        await f.writeAsBytes(r.bodyBytes);
        if (!mounted) {
          await f.delete();
          return;
        }
        _file = f;
        vc = VideoPlayerController.file(f);
        await vc.initialize();
        if (!mounted) {
          await vc.dispose();
          return;
        }
        vc.addListener(() {
          if (mounted) setState(() {});
        });
        _vc = vc;
      } catch (_) {
        await vc?.dispose();
        if (mounted) setState(() => _bad = true);
      }
      if (!mounted) return;
      setState(() => _loading = false);
    }
    final vc = _vc;
    if (vc == null) return;
    if (vc.value.isPlaying) return vc.pause();
    if (_playing != null && _playing != vc) await _playing!.pause();
    _playing = vc;
    if (vc.value.position >= vc.value.duration) await vc.seekTo(Duration.zero);
    await Native.speaker();
    if (mounted) await vc.play();
  }

  @override
  Widget build(BuildContext context) {
    final v = _vc?.value, total = v?.duration.inMilliseconds ?? 0, at = v?.position.inMilliseconds ?? 0;
    final s = v != null && (v.isPlaying || at > 0) ? at ~/ 1000 : (total > 0 ? total ~/ 1000 : widget.secs);
    return SizedBox(
      width: 200,
      child: Row(children: [
        SizedBox(
          width: 42,
          height: 42,
          child: _loading
              ? Padding(padding: const EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2.4, color: VC.green))
              : IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 36,
                  color: _bad ? VC.red : VC.green,
                  onPressed: _tap,
                  icon: Icon(_bad ? Icons.error_outline_rounded : v?.isPlaying == true ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: total == 0 ? 0 : (at / total).clamp(0.0, 1.0), minHeight: 5, color: VC.green, backgroundColor: VC.sub.withAlpha(70))),
        ),
        const SizedBox(width: 10),
        Text('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}', style: TextStyle(fontSize: 12, color: VC.sub)),
      ]),
    );
  }
}
