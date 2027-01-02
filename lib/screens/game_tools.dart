import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/game_mode.dart';
import '../core/steady.dart';
import 'pro_page.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/pill_nav.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'game_access.dart';

class _Tool {
  final String id, name, what;
  final IconData icon;
  final List<String> how; // short steps
  final bool shell; // needs Shizuku
  const _Tool(this.id, this.name, this.icon, this.what, this.how, {this.shell = false});
}

const _open = 'In the game, tap Z.';

/// The tools, each with a small moving picture and how it is used.
class GameTools extends StatefulWidget {
  final bool shizuku;
  final Map set;
  const GameTools({super.key, required this.shizuku, required this.set});
  @override
  State<GameTools> createState() => _GameToolsState();
}

class _GameToolsState extends State<GameTools> {
  late final Map _s = {...widget.set};
  late bool _ok = widget.shizuku;

  static const _l = [
    _Tool('stats', 'Numbers', Icons.speed_rounded, 'FPS, ping, heat and battery on top of the screen.', ['They are there when the game starts.', 'FPS needs Shizuku. Ping is your internet line, not the server of the game.']),
    _Tool('net', 'Steady network', Icons.network_check_rounded, 'Keeps your network awake while you play, and shows how good it is.', ['It begins with the game and ends with it.', 'Tap Z, then Network, to see ping, changes and lost answers.', 'It is your line to the internet, not the server of the game.']),
    _Tool('wifi', 'Wi-Fi low latency', Icons.wifi_rounded, 'Your Wi-Fi does not sleep between two answers.', ['It works by itself while you play on Wi-Fi.', 'Not every phone can do it.']),
    _Tool('record', 'Record', Icons.fiber_manual_record_rounded, 'Records the screen and the sound of the game.', [_open, 'Tap Record and say yes to Android.', 'Tap Z and Stop. The video is in Movies/Zonara.']),
    _Tool('cross', 'Crosshair', Icons.filter_center_focus_rounded, 'A sign in the middle of the screen.', [_open, 'Tap Crosshair and choose shape, colour and size.']),
    _Tool('zoom', 'Magnifier', Icons.zoom_in_rounded, 'Shows the middle of the screen larger.', [_open, 'Tap Magnifier and say yes to Android.', 'Tap it again to close it. Not while you record.']),
    _Tool('heat', 'Heat alert', Icons.thermostat_rounded, 'Tells you when the phone gets too hot.', ['Choose the heat below.', 'A small card comes over the game.']),
    _Tool('rest', 'Break time', Icons.timer_rounded, 'Tells you when you played long enough.', ['Choose the time below.']),
    _Tool('sound', 'Sound', Icons.volume_up_rounded, 'Volume, clearer sound or more bass.', [_open, 'Tap Sound and choose one.', 'Some phones do not allow it.']),
    _Tool('data', 'Game data first', Icons.data_saver_on_rounded, 'Other apps wait with their mobile data while you play.', ['It begins with the game and ends with it.', 'Calls and chats go on. You choose which apps.', 'It works on mobile data, not on Wi-Fi.'], shell: true),
    _Tool('macro', 'Macro', Icons.touch_app_rounded, 'One button that taps some places for you.', [_open, 'Tap Macro, then + Macro.', 'Tap the places in order and press Save.', 'A small button stays on the screen. Hold it to move it.'], shell: true),
    _Tool('combo', 'Combo', Icons.gesture_rounded, 'Records your fingers once and plays them again.', [_open, 'Tap Combo and touch the screen like in the game.', 'Press Save. Its button stays on the screen.'], shell: true),
    _Tool('shot', 'Screenshot', Icons.photo_camera_rounded, 'A picture of the game without the buttons.', [_open, 'Tap Screenshot. It is in Pictures/Zonara.'], shell: true),
    _Tool('silence', 'Silence', Icons.notifications_off_rounded, 'No messages drop down over the game.', [_open, 'Tap Silence. It is switched off again when the game ends.'], shell: true),
    _Tool('clean', 'Clean RAM', Icons.cleaning_services_rounded, 'Closes other apps that wait in the background.', [_open, 'Tap Clean RAM. You see how much is free now.'], shell: true),
    _Tool('hz', 'Refresh rate', Icons.sync_rounded, 'A smoother picture, when the screen can do it.', [_open, 'Tap Refresh rate and choose. Higher uses more battery.'], shell: true),
    _Tool('size', 'Screen size', Icons.aspect_ratio_rounded, 'Fewer pixels for a lighter game, or a wide picture.', [_open, 'Tap Screen size and choose.', 'Tap Keep. If not, it goes back by itself.'], shell: true),
    _Tool('dns', 'DNS', Icons.language_rounded, 'Finds addresses faster with Cloudflare.', [_open, 'Tap DNS. The ping of the game stays the same.'], shell: true),
  ];

  Future<void> _set(String k, Object v) async {
    setState(() => _s[k] = v);
    await GameMode.set(k, v);
  }

  Future<void> _show(_Tool t) async {
    HapticFeedback.selectionClick();
    final go = await cardSheet<bool>(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GameDemo(t.id),
          const SizedBox(height: 16),
          SheetTitle(tx(t.name)),
          const SizedBox(height: 4),
          Text(tx(t.what), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.35, color: VC.sub)),
          const SizedBox(height: 16),
          for (final (i, h) in t.how.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 26, height: 26, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: VC.soft), child: Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VC.text))),
                const SizedBox(width: 11),
                Expanded(child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(tx(h), style: TextStyle(fontSize: 15.5, height: 1.35, color: VC.text)))),
              ]),
            ),
          if (!GameMode.needsPro(t.id)) ..._settings(t, (k, v) async {
            await _set(k, v);
            if (c.mounted) set(() {});
          }),
          if (t.id == 'macro' || t.id == 'combo') Text(tx('Some games do not allow macros.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: VC.sub)),
          if (GameMode.needsPro(t.id)) BigButton(tx('Get Pro'), () => Navigator.pop(c, false)) else if (t.shell && !_ok) BigButton(tx('Set up Shizuku first'), () => Navigator.pop(c, true)) else BigButton(tx('OK'), () => Navigator.pop(c), soft: true),
        ]),
      ),
    );
    if (go == null || !mounted) return;
    if (!go) {
      await openPro(context);
      await Steady.tellPro();
      if (mounted) setState(() {});
      return;
    }
    await Navigator.of(context).push(smoothRoute(const GameAccessPage()));
    final v = await GameMode.view();
    if (mounted) setState(() => _ok = v['shizuku'] == 'ready');
  }

  List<Widget> _settings(_Tool t, Future<void> Function(String, Object) set) {
    Widget chips(String k, List<(Object, String)> l) => Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            for (final (v, n) in l)
              ChoiceChip(
                label: Text(n),
                selected: _s[k] == v,
                showCheckmark: false,
                selectedColor: VC.green,
                labelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _s[k] == v ? VC.on : VC.text),
                onSelected: (_) => set(k, v),
              ),
          ]),
        );
    return switch (t.id) {
      'stats' => [chips('stats', [(true, tx('On')), (false, tx('Off'))])],
      'heat' => [chips('heatAt', [(41, '41°'), (43, '43°'), (45, '45°')]), chips('heat', [(true, tx('On')), (false, tx('Off'))])],
      'rest' => [chips('rest', [(0, tx('Off')), (30, '30 min'), (45, '45 min'), (60, '60 min'), (90, '90 min')])],
      'net' => [chips('steady', [(true, tx('On')), (false, tx('Off'))])],
      'wifi' => [chips('boost', [(true, tx('On')), (false, tx('Off'))])],
      'data' => [chips('saver', [(true, tx('On')), (false, tx('Off'))]), BigButton(tx('Apps that go on'), () => Navigator.of(context).push(smoothRoute(const GameStay())), soft: true)],
      'zoom' => [chips('zoom', [(2, '2x'), (3, '3x'), (4, '4x')])],
      'record' => [chips('quality', [(0, '540p'), (1, '720p'), (2, '1080p')])],
      'silence' => [chips('silence', [(true, tx('On with every game')), (false, tx('Only when I tap it'))])],
      'cross' => [
          chips('cross', [(true, tx('On')), (false, tx('Off'))]),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 6; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: GestureDetector(
                    onTap: () => set('crossStyle', i),
                    child: Container(width: 44, height: 44, decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), color: VC.soft, border: Border.all(width: 2, color: _s['crossStyle'] == i ? VC.green : Colors.transparent)), child: CustomPaint(painter: CrossPaint(i, VC.icon))),
                  ),
                ),
            ]),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (i, k) in crossColors.indexed)
              GestureDetector(
                onTap: () => set('crossColor', i),
                child: Container(width: 32, height: 32, margin: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(shape: BoxShape.circle, color: k, border: Border.all(width: 3, color: _s['crossColor'] == i ? VC.text : Colors.transparent))),
              ),
          ]),
          Slider(value: ((_s['crossSize'] as num?) ?? 50).toDouble(), max: 100, activeColor: VC.green, onChanged: (v) => set('crossSize', v.round())),
        ],
      _ => const [],
    };
  }

  Widget _tile(_Tool t) {
    final pro = GameMode.needsPro(t.id), no = pro || (t.shell && !_ok);
    return VCard(
      padding: EdgeInsets.zero,
      radius: 24,
      child: InkWell(
        key: ValueKey('tool-${t.id}'),
        onTap: () => _show(t),
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Opacity(opacity: no ? .6 : 1, child: AppIcon(t.icon, VC.icon, size: 46)),
                const SizedBox(height: 8),
                Text(tx(t.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: no ? VC.sub : VC.text)),
              ]),
            ),
          ),
          if (pro)
            Positioned(right: 9, top: 9, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(9)), child: Text('Pro', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: VC.on))))
          else if (no)
            Positioned(right: 10, top: 10, child: Icon(Icons.lock_rounded, size: 14, color: VC.chevron)),
        ]),
      ),
    );
  }

  Widget _grid(Iterable<_Tool> l) => LayoutBuilder(builder: (_, b) {
        final w = (b.maxWidth - 20) / 3;
        return Wrap(spacing: 10, runSpacing: 10, children: [for (final t in l) SizedBox(width: w, height: math.max(104, w * .94), child: _tile(t))]);
      });

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tx('Tools'))),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
            Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: Text(tx('Tap a tool to see how it is used.'), style: TextStyle(fontSize: 15, color: VC.sub))),
            _grid(_l.where((t) => !t.shell && !GameMode.isOff(t.id))),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 22, 4, 12),
              child: Row(children: [
                Expanded(child: Text(_ok ? tx('With Shizuku') : tx('Needs Shizuku'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: VC.text))),
                if (!_ok)
                  TextButton(
                    onPressed: () async {
                      await Navigator.of(context).push(smoothRoute(const GameAccessPage()));
                      final v = await GameMode.view();
                      if (mounted) setState(() => _ok = v['shizuku'] == 'ready');
                    },
                    child: Text(tx('Set up')),
                  )
                else
                  Icon(Icons.check_circle_rounded, color: VC.green),
              ]),
            ),
            _grid(_l.where((t) => t.shell && !GameMode.isOff(t.id))),
          ]),
        ),
      );
}

/// Which apps go on with their mobile data while a game runs.
class GameStay extends StatefulWidget {
  const GameStay({super.key});
  @override
  State<GameStay> createState() => _GameStayState();
}

class _GameStayState extends State<GameStay> {
  List<Map>? _l;
  Set<String> _on = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = (await GameMode.stay()).toSet(), l = await GameMode.games(all: true);
    if (!mounted) return;
    setState(() {
      _on = on;
      _l = [...l.where((a) => on.contains(a['id'])), ...l.where((a) => !on.contains(a['id']))];
    });
  }

  void _set(String id, bool v) {
    setState(() => v ? _on.add(id) : _on.remove(id));
    GameMode.stay(_on.toList());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Apps that go on'))),
        body: _l == null
            ? Center(child: CircularProgressIndicator(color: VC.green))
            : ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 28), children: [
                for (final a in _l!)
                  SwitchListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                    secondary: a['icon'] is Uint8List ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(a['icon'] as Uint8List, width: 42, height: 42, gaplessPlayback: true)) : Icon(Icons.apps_rounded, color: VC.icon, size: 42),
                    title: Text('${a['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: VC.text)),
                    value: _on.contains(a['id']),
                    onChanged: (v) => _set('${a['id']}', v),
                  ),
              ]),
      );
}

const crossColors = [Color(0xFF3CFF6B), Color(0xFFFF4040), Color(0xFF35D6FF), Color(0xFFFFE23C), Color(0xFFFF58D0), Colors.white];

/// The same signs as GameCross in GameViews.kt.
class CrossPaint extends CustomPainter {
  final int kind;
  final Color color;
  const CrossPaint(this.kind, this.color);
  @override
  void paint(Canvas c, Size s) {
    final m = s.center(Offset.zero), r = s.shortestSide * .3;
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    void line(double a, double b, double x, double y) => c.drawLine(m + Offset(a * r, b * r), m + Offset(x * r, y * r), p);
    void plus({bool up = true}) {
      line(-1, 0, -.35, 0);
      line(1, 0, .35, 0);
      if (up) line(0, -1, 0, -.35);
      line(0, 1, 0, .35);
    }

    final dot = Paint()..color = color, ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    switch (kind) {
      case 0:
        plus();
      case 1:
        c.drawCircle(m, r * .3, dot);
      case 2:
        c.drawCircle(m, r * .85, ring);
        c.drawCircle(m, r * .14, dot);
      case 3:
        plus();
        c.drawCircle(m, r * .12, dot);
      case 4:
        plus(up: false);
        c.drawCircle(m, r * .12, dot);
      default:
        for (final (x, y) in const [(-1.0, -1.0), (1.0, 1.0), (-1.0, 1.0), (1.0, -1.0)]) {
          line(x * .75, y * .75, x * .28, y * .28);
        }
    }
  }

  @override
  bool shouldRepaint(CrossPaint o) => o.kind != kind || o.color != color;
}

/// A small phone that shows what a tool does, over and over.
class GameDemo extends StatefulWidget {
  final String kind;
  const GameDemo(this.kind, {super.key});
  @override
  State<GameDemo> createState() => _GameDemoState();
}

class _GameDemoState extends State<GameDemo> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _c.value = .62 : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Center(
          child: SizedBox(width: 250, height: 124, child: RepaintBoundary(child: CustomPaint(painter: _DemoPaint(widget.kind, _c)))),
        ),
      );
}

class _DemoPaint extends CustomPainter {
  final String kind;
  final Animation<double> t;
  _DemoPaint(this.kind, this.t) : super(repaint: t);
  static const _ink = Color(0xFF17171A);

  @override
  void paint(Canvas c, Size s) {
    final v = t.value, r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(22));
    double part(double a, double b) => ((v - a) / (b - a)).clamp(0.0, 1.0);
    c.drawRRect(r, Paint()..color = const Color(0xFF3A3A3E));
    final screen = RRect.fromRectAndRadius((Offset.zero & s).deflate(5), const Radius.circular(17)), box = screen.outerRect;
    c.save();
    c.clipRRect(screen);
    // a simple game: sky, hills, a little figure
    final wide = kind == 'size' ? 1 + .35 * (part(.25, .45) - part(.85, .97)) : 1.0;
    c.drawRect(box, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5B6B7C), Color(0xFF9A9C8E)]).createShader(box));
    final ground = box.top + box.height * .62;
    c.drawRect(Rect.fromLTRB(box.left, ground, box.right, box.bottom), Paint()..color = const Color(0xFF59634B));
    c.drawOval(Rect.fromCenter(center: Offset(box.left + 60, ground + 4), width: 120 * wide, height: 40), Paint()..color = const Color(0xFF6B7559));
    final mid = box.center;
    void man(Offset o, double k) {
      final p = Paint()..color = const Color(0xFF2B2A28);
      c.drawCircle(o + Offset(0, -15 * k), 5 * k, p);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: 11 * k * wide, height: 20 * k), Radius.circular(4 * k)), p);
    }

    man(Offset(mid.dx, ground + 2), 1);

    void finger(Offset o, double down) {
      c.drawCircle(o, 13 - 3 * down, Paint()..color = Colors.white.withAlpha(150));
      if (down > 0) c.drawCircle(o, 12 + 12 * down, Paint()
        ..color = Look.pearl.withAlpha((180 * (1 - down)).round())
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }

    void text(String w, Offset o, double size, Color k, {bool bold = true}) {
      final p = TextPainter(text: TextSpan(text: w, style: TextStyle(fontFamily: 'Poppins', fontSize: size, color: k, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)), textDirection: TextDirection.ltr)..layout();
      p.paint(c, o - Offset(p.width / 2, p.height / 2));
      p.dispose();
    }

    void chip(Rect q, Color k, [double rad = 9]) => c.drawRRect(RRect.fromRectAndRadius(q, Radius.circular(rad)), Paint()..color = k);
    final z = Offset(box.left + 20, mid.dy);
    void ball(Offset o, String w, double rad) {
      c.drawCircle(o, rad, Paint()..color = Look.pearl);
      text(w, o, rad * 1.05, Look.ink);
    }

    final top = Rect.fromCenter(center: Offset(mid.dx, box.top + 14), width: 116, height: 17);
    switch (kind) {
      case 'open':
        ball(z, 'Z', 13);
        final up = part(.3, .42) - part(.9, .97);
        if (up > 0) {
          final w = Rect.fromLTWH(z.dx + 24, mid.dy - 40, 128, 80);
          c.save();
          c.translate(w.left, w.center.dy);
          c.scale(.8 + .2 * up);
          c.translate(-w.left, -w.center.dy);
          chip(w, _ink.withAlpha((240 * up).round()), 14);
          for (var i = 0; i < 8; i++) {
            chip(Rect.fromLTWH(w.left + 11 + (i % 4) * 28, w.top + 11 + (i ~/ 4) * 32, 22, 22), (i == 2 ? Look.pearl : const Color(0xFF3A3A3E)).withAlpha((255 * up).round()), 7);
          }
          c.restore();
        }
        finger(Offset.lerp(Offset(mid.dx + 50, box.bottom), z, Curves.easeOut.transform(part(.05, .25)))!, part(.25, .36));
      case 'net' || 'wifi' || 'data':
        // the lines get calm
        for (var i = 0; i < 18; i++) {
          final calm = v > i / 18 * .8, h = calm ? 9.0 + (i * 7 % 4) : 12.0 + (i * 37 % 29);
          final x = box.left + 16 + i * (box.width - 32) / 17;
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x - 2.5, mid.dy + 18 - h, x + 2.5, mid.dy + 18), const Radius.circular(2.5)), Paint()..color = calm ? Look.pearl : (i % 5 == 2 ? const Color(0xFFE0705F) : const Color(0xFF8D8880)));
        }
      case 'stats':
        final n = (v * 12).floor();
        chip(top, _ink.withAlpha(225));
        text('${58 + n % 3} fps   ${44 + n % 5} ms   37°', top.center, 9.5, const Color(0xFFFFFDF9));
      case 'record' || 'shot':
        if (kind == 'record') {
          final on = (v * 4).floor().isEven;
          chip(Rect.fromLTWH(box.left + 10, box.top + 8, 54, 18), _ink.withAlpha(225));
          c.drawCircle(Offset(box.left + 21, box.top + 17), 4, Paint()..color = on ? const Color(0xFFE0705F) : const Color(0x55E0705F));
          text('0:${'${(v * 14).floor()}'.padLeft(2, '0')}', Offset(box.left + 43, box.top + 17), 9.5, Colors.white);
        } else {
          final f = part(.3, .36) - part(.36, .55);
          if (f > 0) c.drawRect(box, Paint()..color = Colors.white.withAlpha((220 * f).round()));
          final small = part(.45, .62);
          if (small > 0) chip(Rect.fromLTWH(box.right - 62 * small, box.bottom - 42, 52, 32), Look.pearl, 8);
        }
      case 'cross':
        final k = (v * 6).floor() % 6;
        c.save();
        c.translate(mid.dx - 22, mid.dy - 22);
        CrossPaint(k, crossColors[k]).paint(c, const Size(44, 44));
        c.restore();
      case 'zoom':
        final up = part(.15, .3) - part(.9, .97), o = Offset(box.left + 62, mid.dy - 12);
        if (up > 0) {
          c.save();
          c.clipPath(Path()..addOval(Rect.fromCircle(center: o, radius: 33 * up)));
          c.drawRect(box, Paint()..color = const Color(0xFF9A9C8E));
          c.drawRect(Rect.fromLTRB(box.left, o.dy + 12, box.right, box.bottom), Paint()..color = const Color(0xFF59634B));
          man(Offset(o.dx, o.dy + 14), 2.1);
          c.restore();
          c.drawCircle(o, 33 * up, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Look.pearl);
        }
      case 'heat':
        final h = .3 + .7 * Curves.easeInOut.transform(part(.05, .5)) - .5 * part(.8, 1);
        final bar = Rect.fromLTWH(box.left + 22, box.top + 16, 12, box.height - 34);
        chip(bar, _ink, 6);
        chip(Rect.fromLTRB(bar.left + 2, bar.bottom - (bar.height - 4) * h, bar.right - 2, bar.bottom - 2), h > .8 ? const Color(0xFFE0705F) : Look.pearl, 5);
        final down = part(.52, .62) - part(.9, .97);
        if (down > 0) {
          final q = Rect.fromCenter(center: Offset(mid.dx + 20, box.top + 24 - 40 * (1 - down)), width: 122, height: 26);
          chip(q, _ink, 13);
          text('44°', q.center, 12, const Color(0xFFE0705F));
        }
      case 'rest':
        final o = Offset(mid.dx, mid.dy - 12);
        c.drawCircle(o, 30, Paint()..color = _ink.withAlpha(225));
        c.drawArc(Rect.fromCircle(center: o, radius: 24), -math.pi / 2, math.pi * 2 * v, false, Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5
          ..color = Look.pearl);
        text('${(v * 60).floor()}', o, 15, Colors.white);
      case 'sound':
        for (var i = 0; i < 11; i++) {
          final h = 10 + 34 * (.5 + .5 * math.sin(v * math.pi * 6 + i * .9)).abs();
          chip(Rect.fromCenter(center: Offset(mid.dx - 65 + i * 13, mid.dy - 6), width: 7, height: h), Look.pearl, 4);
        }
      case 'macro':
        final places = [Offset(box.left + 70, mid.dy + 16), Offset(box.left + 118, mid.dy - 22), Offset(box.left + 168, mid.dy + 20)];
        for (var i = 0; i < 3; i++) {
          final a = part(.06 + i * .1, .14 + i * .1);
          if (a > 0 && v < .5) ball(places[i], '${i + 1}', 11 * a);
          if (v < .5) finger(places[i], part(.06 + i * .1, .14 + i * .1) * (v > .06 + i * .1 && v < .16 + i * .1 ? 1 : 0));
        }
        if (v > .5) {
          final m = Offset(box.right - 26, mid.dy);
          ball(m, 'M1', 13);
          finger(m, part(.58, .66));
          for (var i = 0; i < 3; i++) {
            final a = part(.68 + i * .07, .8 + i * .07);
            if (a > 0 && a < 1) c.drawCircle(places[i], 6 + 18 * a, Paint()..color = Look.pearl.withAlpha((230 * (1 - a)).round()));
          }
        }
      case 'combo':
        Offset at(double x) => Offset(box.left + 60 + 120 * x, mid.dy + 18 - 44 * math.sin(x * math.pi));
        final a = part(.08, .42), b = part(.62, .92), x = v < .5 ? a : b;
        final line = Path()..moveTo(at(0).dx, at(0).dy);
        for (var i = 1; i <= 24; i++) {
          line.lineTo(at(x * i / 24).dx, at(x * i / 24).dy);
        }
        c.drawPath(line, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = Look.pearl);
        if (v < .5) finger(at(a), 0);
        if (v > .5) {
          ball(Offset(box.right - 24, mid.dy + 20), 'C1', 13);
          c.drawCircle(at(b), 7, Paint()..color = Look.pearl);
        }
      case 'silence':
        final a = part(.12, .28), gone = part(.34, .5);
        final q = Rect.fromCenter(center: Offset(mid.dx, box.top - 16 + 34 * a - 40 * gone), width: 130, height: 24);
        chip(q, Colors.white.withAlpha(235), 12);
        chip(Rect.fromLTWH(q.left + 9, q.top + 9, 74, 6), const Color(0xFF9A958B), 3);
        if (v > .5) {
          c.drawCircle(Offset(mid.dx, mid.dy - 12), 20, Paint()..color = _ink.withAlpha(225));
          final p = Paint()
            ..color = Look.pearl
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round;
          c.drawLine(Offset(mid.dx - 8, mid.dy - 20), Offset(mid.dx + 8, mid.dy - 4), p);
          c.drawCircle(Offset(mid.dx, mid.dy - 12), 9, p..style = PaintingStyle.stroke);
        }
      case 'clean':
        for (var i = 0; i < 5; i++) {
          final k = i == 2 ? 0.0 : Curves.easeIn.transform(part(.25 + i * .07, .45 + i * .07));
          final q = Rect.fromCenter(center: Offset(mid.dx - 72 + i * 36, mid.dy - 8 + 90 * k), width: 28, height: 28);
          chip(q, i == 2 ? Look.pearl : const Color(0xFF3A3A3E), 9);
        }
      case 'hz':
        final slow = (v * 14).floor() / 14;
        for (final (i, x) in [slow, v].indexed) {
          final y = box.top + 26 + i * 30.0;
          c.drawCircle(Offset(box.left + 56 + (box.width - 80) * x, y), 9, Paint()..color = i == 0 ? const Color(0xFFBDB8AE) : Look.pearl);
          chip(Rect.fromCenter(center: Offset(box.left + 26, y), width: 32, height: 17), _ink);
          text(i == 0 ? '60' : '120', Offset(box.left + 26, y), 9.5, Colors.white);
        }
      case 'size':
        final q = Rect.fromCenter(center: Offset(mid.dx, box.top + 20), width: 96, height: 22);
        chip(q, _ink, 11);
        text(v > .35 && v < .9 ? 'Stretch' : 'Normal', q.center, 10.5, Look.pearl);
      case 'dns':
        final o = Offset(mid.dx, mid.dy - 8);
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Look.pearl;
        c.drawCircle(o, 28, Paint()..color = _ink.withAlpha(215));
        c.drawCircle(o, 21, p);
        c.drawOval(Rect.fromCenter(center: o, width: 42 * (math.cos(v * math.pi * 4)).abs(), height: 42), p);
        c.drawLine(o + const Offset(-21, 0), o + const Offset(21, 0), p);
      default:
        _page(c, box, v, part, chip, text, finger);
    }
    c.restore();
  }

  /// The pages of the Shizuku guide.
  void _page(Canvas c, Rect b, double v, double Function(double, double) part, void Function(Rect, Color, [double]) chip, void Function(String, Offset, double, Color, {bool bold}) text, void Function(Offset, double) finger) {
    c.drawRect(b, Paint()..color = const Color(0xFF1C1C1F));
    void row(int i, String w, {bool hot = false, Widget? end}) {
      final q = Rect.fromLTWH(b.left + 12, b.top + 10 + i * 31, b.width - 24, 26);
      chip(q, hot ? const Color(0xFF4A453C) : const Color(0xFF2B2B2F), 10);
      final p = TextPainter(text: TextSpan(text: w, style: TextStyle(fontFamily: 'Poppins', fontSize: 11, color: hot ? Look.pearl : const Color(0xFFB9B4AB), fontWeight: FontWeight.w600)), textDirection: TextDirection.ltr)..layout(maxWidth: q.width - 60);
      p.paint(c, Offset(q.left + 11, q.center.dy - p.height / 2));
      p.dispose();
    }

    Offset at(int i) => Offset(b.right - 42, b.top + 23 + i * 31);
    switch (kind) {
      case 'g_install':
        row(0, 'Shizuku', hot: true);
        chip(Rect.fromLTWH(b.left + 12, b.top + 52, (b.width - 24), 10), const Color(0xFF2B2B2F), 5);
        chip(Rect.fromLTWH(b.left + 12, b.top + 52, (b.width - 24) * part(.25, .8), 10), Look.pearl, 5);
        finger(at(0), part(.12, .25));
        if (v > .8) text('✓', Offset(b.center.dx, b.bottom - 24), 20, Look.pearl);
      case 'g_dev':
        row(0, 'Android version');
        row(1, 'Build number', hot: true);
        final n = (part(.1, .8) * 7).floor().clamp(0, 7);
        row(2, n < 7 ? '$n / 7' : 'You are now a developer');
        finger(at(1), (part(.1, .8) * 7) % 1);
      case 'g_wifi':
        row(0, 'USB debugging');
        row(1, 'Wireless debugging', hot: true);
        row(2, 'Pair device with pairing code');
        final on = part(.4, .5), q = Rect.fromCenter(center: at(1), width: 30, height: 17);
        chip(q, Color.lerp(const Color(0xFF55555A), Look.pearl, on)!, 9);
        c.drawCircle(Offset(q.left + 8.5 + 13 * on, q.center.dy), 6, Paint()..color = on > .5 ? Look.ink : Colors.white);
        finger(at(1), part(.3, .42));
      case 'g_pair':
        row(0, v < .5 ? 'Pairing code  482 915' : 'Shizuku:  482 915', hot: true);
        row(1, 'Pairing');
        row(2, 'Start', hot: v > .7);
        finger(v < .7 ? at(0) : at(2), v < .7 ? part(.45, .6) : part(.76, .88));
      case 'g_allow':
        final q = Rect.fromCenter(center: b.center, width: 170, height: 78);
        chip(q, const Color(0xFF2B2B2F), 16);
        text('Allow Zonara?', Offset(q.center.dx, q.top + 20), 12, Colors.white);
        final k = Rect.fromLTWH(q.left + 14, q.bottom - 36, q.width - 28, 25);
        chip(k, Look.pearl, 13);
        text('Allow all the time', k.center, 10.5, Look.ink);
        finger(k.center + const Offset(52, 4), part(.4, .6));
    }
  }

  @override
  bool shouldRepaint(_DemoPaint o) => o.kind != kind;
}
