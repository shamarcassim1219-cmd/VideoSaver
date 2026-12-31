import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/christmas.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/theme.dart';

/// What the editor gives back: the picture to send, its caption and whether it can be opened only once.
class EditedPhoto {
  const EditedPhoto(this.bytes, this.caption, this.once);
  final Uint8List bytes;
  final String caption;
  final bool once;
}

/// The page between picking a photo and sending it: draw on it, write on it, crop, turn and mirror it, add a caption, send.
/// Everything is kept in the picture's own pixels, so what is sent is as sharp as the photo.
class PhotoEditor extends StatefulWidget {
  const PhotoEditor({super.key, required this.bytes, this.caption = '', this.once = false, this.allowOnce = true, this.sticker = false});
  final Uint8List bytes;
  final String caption;
  final bool once;
  final bool sticker; // for a sticker: no caption, and it comes back as a 512 x 512 picture that is see-through where nothing is
  final bool allowOnce; // false hides the "view once" button (Zen Chat has no view-once)

  /// Null = closed without sending.
  static Future<EditedPhoto?> open(BuildContext context, Uint8List bytes, {String caption = '', bool once = false, bool allowOnce = true, bool sticker = false}) => Navigator.of(context)
      .push<EditedPhoto>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PhotoEditor(bytes: bytes, caption: caption, once: once, allowOnce: allowOnce, sticker: sticker)));

  /// The crop frame after its [side] was pulled by [by]. side: -1 / 0 / 1 for left / none / right and top / none / bottom;
  /// (0, 0) moves the whole frame. ratio = width / height, 0 = free.
  static Rect pull(Rect r, (int, int) side, Offset by, Size size, {double ratio = 0, double min = 60}) {
    final (sx, sy) = side;
    if (sx == 0 && sy == 0) {
      return r.shift(Offset(by.dx.clamp(-r.left, size.width - r.right), by.dy.clamp(-r.top, size.height - r.bottom)));
    }
    final least = math.min(min, math.min(size.width, size.height));
    if (ratio <= 0) {
      return Rect.fromLTRB(
        sx < 0 ? (r.left + by.dx).clamp(0.0, r.right - least) : r.left,
        sy < 0 ? (r.top + by.dy).clamp(0.0, r.bottom - least) : r.top,
        sx > 0 ? (r.right + by.dx).clamp(r.left + least, size.width) : r.right,
        sy > 0 ? (r.bottom + by.dy).clamp(r.top + least, size.height) : r.bottom,
      );
    }
    // a fixed shape: the corner that is not pulled stays, the width leads
    final right = sx >= 0, down = sy >= 0;
    final fix = Offset(right ? r.left : r.right, down ? r.top : r.bottom);
    final room = Size(right ? size.width - fix.dx : fix.dx, down ? size.height - fix.dy : fix.dy);
    final wx = r.width + (sx == 0 ? 0 : (right ? by.dx : -by.dx)), wy = (r.height + (sy == 0 ? 0 : (down ? by.dy : -by.dy))) * ratio;
    final most = math.min(room.width, room.height * ratio), small = math.min(most, least * math.max(1.0, ratio));
    final w = (sx == 0 ? wy : sy == 0 ? wx : (wx + wy) / 2).clamp(small, most).toDouble(), h = w / ratio;
    return Rect.fromLTWH(right ? fix.dx : fix.dx - w, down ? fix.dy : fix.dy - h, w, h);
  }

  /// The biggest frame of a shape in the middle of a picture.
  static Rect biggest(Size s, double ratio) {
    if (ratio <= 0) return Offset.zero & s;
    final w = math.min(s.width, s.height * ratio);
    return Rect.fromCenter(center: s.center(Offset.zero), width: w, height: w / ratio);
  }

  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

// ---- what lies on the picture, in picture pixels ----
abstract class _Item {
  const _Item();
  void paint(Canvas c);

  /// After a crop, a turn or a mirror: [at] moves a point, [turn] is added to the angle, [mirror] swaps left and right.
  _Item moved(Offset Function(Offset) at, {double turn = 0, bool mirror = false});
}

class _Stroke extends _Item {
  const _Stroke(this.points, this.color, this.width);
  final List<Offset> points;
  final Color color;
  final double width;

  @override
  void paint(Canvas c) {
    final p = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    if (points.length < 3) {
      c.drawLine(points.first, points.last + const Offset(.01, 0), p);
      return;
    }
    // round corners: every point only bends the line, which runs through the middles between them
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final m = (points[i] + points[i + 1]) / 2;
      path.quadraticBezierTo(points[i].dx, points[i].dy, m.dx, m.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    c.drawPath(path, p..style = PaintingStyle.stroke);
  }

  @override
  _Item moved(Offset Function(Offset) at, {double turn = 0, bool mirror = false}) => _Stroke([for (final p in points) at(p)], color, width);
}

class _Label extends _Item {
  const _Label(this.text, this.color, this.center, this.size, {this.angle = 0, required this.wide, this.font});
  final String text;
  final String? font;
  final Color color;
  final Offset center;
  final double size, angle, wide; // letters, turn, the longest line

  TextPainter _lay() => TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: font, color: color, fontSize: size, height: 1.2, fontWeight: FontWeight.w700, shadows: [Shadow(color: Colors.black45, blurRadius: size * .12)])),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: wide);

  @override
  void paint(Canvas c) {
    final t = _lay();
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(angle);
    t.paint(c, Offset(-t.width / 2, -t.height / 2));
    c.restore();
    t.dispose();
  }

  bool hit(Offset p, double more) {
    final t = _lay(), d = p - center, a = -angle;
    final q = Offset(d.dx * math.cos(a) - d.dy * math.sin(a), d.dx * math.sin(a) + d.dy * math.cos(a));
    final yes = q.dx.abs() <= t.width / 2 + more && q.dy.abs() <= t.height / 2 + more;
    t.dispose();
    return yes;
  }

  _Label at({String? text, Color? color, Offset? center, double? size, double? angle, double? wide}) =>
      _Label(text ?? this.text, color ?? this.color, center ?? this.center, size ?? this.size, angle: angle ?? this.angle, wide: wide ?? this.wide, font: font);

  // letters are never mirrored, only their place
  @override
  _Item moved(Offset Function(Offset) to, {double turn = 0, bool mirror = false}) => at(center: to(center), angle: (mirror ? -angle : angle) + turn);
}

/// One state of the picture. Never changed, only replaced: that is all "undo" needs.
class _Look {
  const _Look(this.image, [this.items = const []]);
  final ui.Image image;
  final List<_Item> items;
  Size get size => Size(image.width.toDouble(), image.height.toDouble());

  void paint(Canvas c, [_Item? live]) {
    c.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    for (final i in items) {
      i.paint(c);
    }
    live?.paint(c);
  }

  static Future<ui.Image> _draw(Size s, void Function(Canvas) f) async {
    final r = ui.PictureRecorder(), c = Canvas(r);
    f(c);
    final p = r.endRecording();
    try {
      return await p.toImage(s.width.round(), s.height.round());
    } finally {
      p.dispose();
    }
  }

  Future<_Look> cropped(Rect r) async {
    final b = Rect.fromLTRB(r.left.roundToDouble(), r.top.roundToDouble(), r.right.roundToDouble(), r.bottom.roundToDouble());
    final i = await _draw(b.size, (c) => c.drawImage(image, -b.topLeft, Paint()));
    return _Look(i, [for (final x in items) x.moved((p) => p - b.topLeft)]);
  }

  Future<_Look> turned() async {
    final s = size;
    final i = await _draw(Size(s.height, s.width), (c) {
      c.translate(s.height, 0);
      c.rotate(math.pi / 2);
      c.drawImage(image, Offset.zero, Paint());
    });
    return _Look(i, [for (final x in items) x.moved((p) => Offset(s.height - p.dy, p.dx), turn: math.pi / 2)]);
  }

  Future<_Look> mirrored() async {
    final s = size;
    final i = await _draw(s, (c) {
      c.translate(s.width, 0);
      c.scale(-1, 1);
      c.drawImage(image, Offset.zero, Paint());
    });
    return _Look(i, [for (final x in items) x.moved((p) => Offset(s.width - p.dx, p.dy), mirror: true)]);
  }

  /// In the middle of a see-through square.
  Future<ui.Image> square(double side) => _draw(Size.square(side), (c) {
        final k = side / size.longestSide;
        c.translate((side - size.width * k) / 2, (side - size.height * k) / 2);
        c.scale(k);
        c.clipRect(Offset.zero & size);
        paint(c);
      });
  Future<ui.Image> flat() => _draw(size, (c) {
        c.drawRect(Offset.zero & size, Paint()..color = Colors.white);
        c.clipRect(Offset.zero & size);
        paint(c);
      });
}

const _colors = [Color(0xFFFFFFFF), Color(0xFF111111), Color(0xFFFF3B30), Color(0xFFFF9500), Color(0xFFFFD60A), Color(0xFF34C759), Color(0xFF00C7BE), Color(0xFF0A84FF), Color(0xFFAF52DE), Color(0xFFFF2D88)];
const _bar = Color(0xFF1F2C34);

enum _Mode { look, draw, crop }

class _PhotoEditorState extends State<PhotoEditor> {
  late final _cap = TextEditingController(text: widget.caption);
  late bool _once = widget.once;
  _Look? _look;
  final _undo = <_Look>[];
  _Mode _mode = _Mode.look;
  Color _color = _colors[2];
  int _thick = 1; // 0..2
  List<Offset>? _line; // the line that is drawn now
  int? _finger;
  int _held = -1; // the text that is moved now
  _Label? _heldAt; // how it was when the fingers came down
  Offset _from = Offset.zero, _touch = Offset.zero; // _touch: where the first finger came down
  int _fingers = 0;
  bool _onBin = false;
  // cropping works on a copy: "Cancel" throws it away
  _Look? _cut;
  Rect _frame = Rect.zero;
  double _ratio = 0;
  (int, int)? _side;
  bool _busy = false, _bad = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => SnowLayer.clear.value++);
    _open();
  }

  Future<void> _open() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final f = await codec.getNextFrame();
      codec.dispose();
      if (mounted) setState(() => _look = _Look(f.image));
    } catch (_) {
      if (mounted) setState(() => _bad = true); // not a picture this phone can open: it can still be sent as it is
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => SnowLayer.clear.value--);
    _cap.dispose();
    for (final i in {for (final l in [..._undo, _look, _cut]) if (l != null) l.image}) {
      i.dispose();
    }
    super.dispose();
  }

  void _set(_Look next) => setState(() {
        _undo.add(_look!);
        _look = next;
      });

  void _back() => setState(() {
        if (_undo.isNotEmpty) _look = _undo.removeLast();
      });

  // ---- places on the screen <-> pixels of the picture ----
  static Rect _fit(Size box, Size pic, [double pad = 0]) {
    final b = Size(math.max(1, box.width - 2 * pad), math.max(1, box.height - 2 * pad));
    final k = math.min(b.width / pic.width, b.height / pic.height);
    return Rect.fromCenter(center: box.center(Offset.zero), width: pic.width * k, height: pic.height * k);
  }

  double _penWidth(Rect fit) => [4.0, 8.0, 16.0][_thick] * _look!.size.width / fit.width;

  // ---- text ----
  Future<void> _write([int at = -1]) async {
    final old = at < 0 ? null : _look!.items[at] as _Label;
    FocusScope.of(context).unfocus();
    final r = await Navigator.of(context).push<(String, Color)>(PageRouteBuilder(opaque: false, pageBuilder: (_, __, ___) => _TextPage(text: old?.text ?? '', color: old?.color ?? _colors[0])));
    if (r == null || !mounted) return;
    final (t, c) = r;
    final s = _look!.size, items = [..._look!.items];
    if (old == null) {
      if (t.isEmpty) return;
      items.add(_Label(t, c, s.center(Offset.zero), math.min(s.width, s.height) * .085, wide: s.width * .9, font: Theme.of(context).textTheme.bodyLarge?.fontFamily));
    } else if (t.isEmpty) {
      items.removeAt(at);
    } else {
      items[at] = old.at(text: t, color: c);
    }
    _set(_Look(_look!.image, items));
  }

  int _labelAt(Offset p, double more) {
    final l = _look!.items;
    for (var i = l.length - 1; i >= 0; i--) {
      final x = l[i];
      if (x is _Label && x.hit(p, more)) return i;
    }
    return -1;
  }

  // ---- crop ----
  void _startCrop() => setState(() {
        FocusScope.of(context).unfocus();
        _mode = _Mode.crop;
        _cut = _look;
        _ratio = 0;
        _frame = Offset.zero & _look!.size;
      });

  Future<void> _change(Future<_Look> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final n = await f();
      if (!mounted) return n.image.dispose();
      final before = _cut;
      setState(() {
        _cut = n;
        _frame = PhotoEditor.biggest(n.size, _ratio);
      });
      if (before != null && before != _look) before.image.dispose();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _endCrop() {
    if (_cut != null && _cut != _look) _cut!.image.dispose();
    setState(() {
      _cut = null;
      _mode = _Mode.look;
    });
  }

  Future<void> _doCrop() async {
    final c = _cut!, all = (Offset.zero & c.size);
    final whole = (_frame.width - all.width).abs() < 2 && (_frame.height - all.height).abs() < 2;
    if (whole && c == _look) return _endCrop();
    if (_busy) return;
    setState(() => _busy = true);
    final n = whole ? c : await c.cropped(_frame);
    if (!mounted) return n.image.dispose();
    if (!whole && c != _look) c.image.dispose();
    _set(n);
    setState(() {
      _busy = false;
      _cut = null;
      _mode = _Mode.look;
    });
  }

  // ---- send ----
  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    var out = widget.bytes;
    try {
      if (widget.sticker && _look != null) {
        final i = await _look!.square(512);
        out = (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        i.dispose();
      } else if (_undo.isNotEmpty) {
        final i = await _look!.flat();
        final raw = await i.toByteData(format: ui.ImageByteFormat.rawRgba);
        final jpg = raw == null ? null : await Native.jpeg(raw.buffer.asUint8List(), i.width, i.height);
        out = jpg ?? (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        i.dispose();
      }
      if (mounted) Navigator.pop(context, EditedPhoto(out, _cap.text, _once));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Something went wrong. Try again.'))));
      }
    }
  }

  Future<void> _leave() async {
    if (_mode == _Mode.crop) return _endCrop();
    if (_undo.isNotEmpty) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tx('Leave without sending?')),
          content: Text(tx('What you changed on the photo will be lost.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Leave'), style: TextStyle(color: VC.red))),
          ],
        ),
      );
      if (yes != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _leave();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: _mode == _Mode.crop
                ? Column(children: [Expanded(child: _cropView()), _shapes(), _cropBar()])
                : Column(children: [_top(), Expanded(child: _canvas()), if (_mode == _Mode.draw) _pens(), _bottom()]),
          ),
        ),
      );

  Widget _tool(IconData i, String tip, VoidCallback? f, {bool on = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: IconButton(
          tooltip: tip,
          onPressed: f,
          style: IconButton.styleFrom(backgroundColor: on ? VC.green : _bar, foregroundColor: on ? VC.on : Colors.white, disabledForegroundColor: Colors.white30, disabledBackgroundColor: _bar.withAlpha(120)),
          icon: Icon(i, size: 23),
        ),
      );

  Widget _top() {
    final f = _look == null || _busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(children: [
        _tool(Icons.close_rounded, tx('Close'), _busy ? null : _leave),
        const Spacer(),
        if (_undo.isNotEmpty) _tool(Icons.undo_rounded, tx('Undo'), f ? null : _back),
        _tool(Icons.crop_rotate_rounded, tx('Crop and turn'), f ? null : _startCrop),
        _tool(Icons.title_rounded, tx('Text'), f ? null : () { setState(() => _mode = _Mode.look); _write(); }),
        _tool(Icons.edit_rounded, tx('Draw'), f ? null : () => setState(() => _mode = _mode == _Mode.draw ? _Mode.look : _Mode.draw), on: _mode == _Mode.draw),
      ]),
    );
  }

  Widget _canvas() {
    final look = _look;
    if (_bad) return Center(child: Image.memory(widget.bytes, errorBuilder: (_, __, ___) => const Icon(Icons.image_rounded, color: Colors.white38, size: 64)));
    if (look == null) return const Center(child: CircularProgressIndicator(color: Colors.white54));
    return LayoutBuilder(builder: (context, box) {
      final fit = _fit(box.biggest, look.size), k = look.size.width / fit.width;
      Offset px(Offset p) => (p - fit.topLeft) * k;
      final bin = Offset(box.maxWidth / 2, box.maxHeight - 44);
      final view = CustomPaint(
        size: box.biggest,
        painter: _LookPainter(look, fit, live: _line == null ? null : _Stroke(List.of(_line!), _color, _penWidth(fit))),
      );
      if (_mode == _Mode.draw) {
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_finger != null || _busy) return;
            _finger = e.pointer;
            setState(() => _line = [px(e.localPosition)]);
          },
          onPointerMove: (e) {
            if (e.pointer != _finger || _line == null) return;
            final p = px(e.localPosition);
            if ((p - _line!.last).distance > 1.5 * k) setState(() => _line!.add(p));
          },
          onPointerUp: (e) => _lineEnd(e.pointer, fit),
          onPointerCancel: (e) => _lineEnd(e.pointer, fit),
          child: view,
        );
      }
      return Listener(
        onPointerDown: (e) {
          if (_fingers++ == 0) _touch = e.localPosition;
        },
        onPointerUp: (_) => _fingers = math.max(0, _fingers - 1),
        onPointerCancel: (_) => _fingers = math.max(0, _fingers - 1),
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          FocusScope.of(context).unfocus();
          final i = _labelAt(px(d.localPosition), 12 * k);
          if (i >= 0) _write(i);
        },
        onScaleStart: (d) {
          // the finger has moved on a little by now: what it touched first counts, or with two fingers the middle of them
          var i = _labelAt(px(_touch), 24 * k);
          if (i < 0) i = _labelAt(px(d.localFocalPoint), 24 * k);
          if (i < 0) return;
          _held = i;
          _heldAt = look.items[i] as _Label;
          _from = px(d.localFocalPoint);
          _set(look); // one step back = before this move
        },
        onScaleUpdate: (d) {
          final h = _heldAt;
          if (h == null) return;
          final items = [..._look!.items];
          final n = (h.size * d.scale).clamp(look.size.shortestSide * .025, look.size.shortestSide * .6).toDouble();
          items[_held] = h.at(center: h.center + px(d.localFocalPoint) - _from, size: n, angle: h.angle + d.rotation, wide: h.wide * n / h.size);
          setState(() {
            _look = _Look(_look!.image, items);
            _onBin = d.pointerCount == 1 && (d.localFocalPoint - bin).distance < 48;
          });
        },
        onScaleEnd: (_) {
          if (_heldAt == null) return;
          setState(() {
            if (_onBin) _look = _Look(_look!.image, [..._look!.items]..removeAt(_held));
            _heldAt = null;
            _held = -1;
            _onBin = false;
          });
        },
        child: Stack(children: [
          view,
          if (_heldAt != null)
            Positioned(
              left: bin.dx - 28,
              top: bin.dy - 28,
              child: AnimatedScale(
                scale: _onBin ? 1.25 : 1,
                duration: const Duration(milliseconds: 120),
                child: Container(width: 56, height: 56, decoration: BoxDecoration(color: _onBin ? VC.red : Colors.black54, shape: BoxShape.circle), child: const Icon(Icons.delete_outline_rounded, color: Colors.white)),
              ),
            ),
        ]),
        ),
      );
    });
  }

  void _lineEnd(int finger, Rect fit) {
    if (finger != _finger) return;
    _finger = null;
    final l = _line;
    if (l == null) return;
    _line = null;
    _set(_Look(_look!.image, [..._look!.items, _Stroke(List.unmodifiable(l), _color, _penWidth(fit))]));
  }

  Widget _pens() => SizedBox(
        height: 48,
        child: Row(children: [
          const SizedBox(width: 8),
          for (var i = 0; i < 3; i++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _thick = i),
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: _thick == i ? Colors.white24 : null),
                child: Container(width: [6.0, 11.0, 18.0][i], height: [6.0, 11.0, 18.0][i], decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
            ),
          const SizedBox(width: 6),
          Expanded(child: _Dots(color: _color, onPick: (c) => setState(() => _color = c))),
        ]),
      );

  Widget _bottom() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (widget.sticker) const Spacer() else Expanded(
            child: TextField(
              controller: _cap,
              minLines: 1,
              maxLines: 4,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              cursorColor: VC.green,
              decoration: InputDecoration(
                hintText: tx('Add a caption…'),
                hintStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: _bar,
                isDense: true,
                contentPadding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                suffixIcon: widget.allowOnce
                    ? IconButton(
                        tooltip: tr('sendOnce'),
                        onPressed: () {
                          setState(() => _once = !_once);
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.fromLTRB(16, 0, 16, 78), duration: const Duration(seconds: 2), content: Text(_once ? tr('sendOnceSub') : tx('It can be opened any number of times.'))));
                        },
                        icon: Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: _once ? VC.green : null, border: Border.all(color: _once ? VC.green : Colors.white70, width: 1.8)),
                          child: Text('1', style: TextStyle(color: _once ? VC.on : Colors.white, fontSize: 13, height: 1, fontWeight: FontWeight.w800)),
                        ),
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 52,
            height: 52,
            child: FilledButton(
              onPressed: _busy || (_look == null && !_bad) ? null : _send,
              style: FilledButton.styleFrom(padding: EdgeInsets.zero, shape: CircleBorder(), backgroundColor: VC.green, foregroundColor: VC.on, disabledBackgroundColor: VC.green.withAlpha(120)),
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Semantics(label: tx('Send'), child: const Icon(Icons.send_rounded, size: 24)),
            ),
          ),
        ]),
      );

  // ---- crop page ----
  Widget _cropView() => LayoutBuilder(builder: (context, box) {
        final look = _cut!, fit = _fit(box.biggest, look.size, 22), k = look.size.width / fit.width;
        final r = Rect.fromLTRB(fit.left + _frame.left / k, fit.top + _frame.top / k, fit.left + _frame.right / k, fit.top + _frame.bottom / k);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (d) {
            final p = d.localPosition;
            if (!r.inflate(30).contains(p)) return _side = null;
            // near a side: that side; a small frame still leaves its middle free to be moved
            final nx = math.min(30.0, r.width / 3), ny = math.min(30.0, r.height / 3);
            var sx = p.dx < r.left + nx ? -1 : p.dx > r.right - nx ? 1 : 0, sy = p.dy < r.top + ny ? -1 : p.dy > r.bottom - ny ? 1 : 0;
            _side = (sx, sy);
          },
          onPanUpdate: (d) {
            final s = _side;
            if (s != null && !_busy) setState(() => _frame = PhotoEditor.pull(_frame, s, d.delta * k, look.size, ratio: _ratio, min: 60 * k));
          },
          child: CustomPaint(size: box.biggest, painter: _LookPainter(look, fit, frame: r)),
        );
      });

  Widget _shapes() => SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final (name, v) in [(tx('Any shape'), 0.0), ('1:1', 1.0), ('4:5', 4 / 5), ('3:4', 3 / 4), ('9:16', 9 / 16), ('16:9', 16 / 9)])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() {
                  _ratio = v;
                  _frame = PhotoEditor.biggest(_cut!.size, v);
                }),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: _ratio == v ? VC.green : _bar, borderRadius: BorderRadius.circular(18)),
                  child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ]),
      );

  Widget _cropBar() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(children: [
          TextButton(onPressed: _busy ? null : _endCrop, style: TextButton.styleFrom(foregroundColor: Colors.white), child: Text(tx('Cancel'))),
          const Spacer(),
          _tool(Icons.rotate_90_degrees_cw_rounded, tx('Turn'), _busy ? null : () => _change(() => _cut!.turned())),
          _tool(Icons.flip_rounded, tx('Mirror'), _busy ? null : () => _change(() => _cut!.mirrored())),
          const Spacer(),
          FilledButton(onPressed: _busy ? null : _doCrop, style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on), child: Text(tx('Done'))),
        ]),
      );
}

class _LookPainter extends CustomPainter {
  _LookPainter(this.look, this.fit, {this.live, this.frame});
  final _Look look;
  final Rect fit;
  final _Item? live;
  final Rect? frame; // the crop frame, on the screen

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.clipRect(fit);
    c.translate(fit.left, fit.top);
    c.scale(fit.width / look.size.width);
    look.paint(c, live);
    c.restore();
    final r = frame;
    if (r == null) return;
    c.drawPath(Path.combine(PathOperation.difference, Path()..addRect(fit.inflate(1)), Path()..addRect(r)), Paint()..color = const Color(0xA6000000));
    final thin = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      c.drawLine(Offset(r.left + r.width * i / 3, r.top), Offset(r.left + r.width * i / 3, r.bottom), thin);
      c.drawLine(Offset(r.left, r.top + r.height * i / 3), Offset(r.right, r.top + r.height * i / 3), thin);
    }
    c.drawRect(r, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.5);
    final thick = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final n = math.min(22.0, r.shortestSide / 3);
    for (final (p, x, y) in [(r.topLeft, 1, 1), (r.topRight, -1, 1), (r.bottomLeft, 1, -1), (r.bottomRight, -1, -1)]) {
      c.drawLine(p, p + Offset(n * x, 0), thick);
      c.drawLine(p, p + Offset(0, n * y), thick);
    }
  }

  @override
  bool shouldRepaint(_LookPainter o) => o.look != look || o.fit != fit || o.live != live || o.frame != frame;
}

class _Dots extends StatelessWidget {
  const _Dots({required this.color, required this.onPick});
  final Color color;
  final ValueChanged<Color> onPick;
  @override
  Widget build(BuildContext context) => ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 4), children: [
        for (final c in _colors)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onPick(c),
            child: SizedBox(
              width: 36,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: c == color ? 31 : 23,
                  height: c == color ? 31 : 23,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: c == color ? 3 : 1.5)),
                ),
              ),
            ),
          ),
      ]);
}

/// Writes the text that is then laid on the photo.
class _TextPage extends StatefulWidget {
  const _TextPage({required this.text, required this.color});
  final String text;
  final Color color;
  @override
  State<_TextPage> createState() => _TextPageState();
}

class _TextPageState extends State<_TextPage> {
  late final _t = TextEditingController(text: widget.text);
  late Color _c = widget.color;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xCC000000),
        body: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, (_t.text.trim(), _c)),
                  style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on),
                  child: Text(tx('Done')),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: TextField(
                  controller: _t,
                  autofocus: true,
                  maxLines: null,
                  maxLength: 200,
                  textAlign: TextAlign.center,
                  cursorColor: _c,
                  style: TextStyle(color: _c, fontSize: 32, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    counterText: '',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: tx('Write here'),
                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 32, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            SizedBox(height: 52, child: _Dots(color: _c, onPick: (c) => setState(() => _c = c))),
          ]),
        ),
      );
}
