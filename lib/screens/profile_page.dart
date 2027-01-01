import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import '../music/music_page.dart' show Face;
import '../music/social.dart';

/// The photo of my profile, or the first letter on the pearl tile.
class MyFace extends StatelessWidget {
  final double size;
  const MyFace({super.key, this.size = 62});
  @override
  Widget build(BuildContext context) {
    final me = Social.I.me, name = '${me?['name'] ?? ''}', mail = AccountApi.I.email;
    if (me != null && ((me['pv'] as num?) ?? 0) > 0) return Face(me, size: size, dot: false);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card)),
      child: Text((name.isNotEmpty ? name[0] : mail.isNotEmpty ? mail[0] : 'Z').toUpperCase(), textScaler: TextScaler.noScaling, style: TextStyle(color: VC.onCard, fontSize: size * .42, fontWeight: FontWeight.w600)),
    );
  }
}

void _mine(Map<String, dynamic> d) => Social.I.me = {...?Social.I.me, ...?(d['me'] as Map?)?.cast<String, dynamic>()};

/// Picks a photo, puts it into the circle and sends it. False = nothing changed. Throws when the server does not take it.
Future<bool> changeMyPhoto(BuildContext context, {ImageSource from = ImageSource.gallery, void Function(bool)? busy}) async {
  final nav = Navigator.of(context);
  final x = await ImagePicker().pickImage(source: from, maxWidth: 1600, maxHeight: 1600, imageQuality: 90);
  if (x == null) return false;
  final raw = await x.readAsBytes();
  final cut = await nav.push<Uint8List>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => RoundCrop(raw)));
  if (cut == null) return false;
  busy?.call(true);
  try {
    _mine(await Social.post('photo', {'image': base64Encode(cut)}));
  } finally {
    busy?.call(false);
  }
  return true;
}

/// The top of the Profile page: the photo with its edit button, the username, the email.
class ProfileHead extends StatefulWidget {
  const ProfileHead({super.key});
  @override
  State<ProfileHead> createState() => _ProfileHeadState();
}

class _ProfileHeadState extends State<ProfileHead> {
  bool _busy = false, _ready = false;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Social.I.who();
      _err = '';
      _ready = true;
    } catch (e) {
      _err = Social.why(e);
    }
    if (mounted) setState(() {});
  }

  int get _next => (Social.I.me?['nameNext'] as num?)?.toInt() ?? 0;
  bool get _locked => _next > DateTime.now().millisecondsSinceEpoch;

  Future<void> _name() async {
    if (_busy) return;
    if (!_ready) return _load();
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (_) => _NameCard(next: _locked ? _next : 0));
    if (ok == true) await _load();
  }

  Future<void> _photo() async {
    if (_busy) return;
    if (!_ready) return _load();
    if (Social.I.me == null) {
      await _name(); // the photo belongs to the name
      if (Social.I.me == null || !mounted) return;
    }
    final has = ((Social.I.me?['pv'] as num?) ?? 0) > 0;
    final v = await cardSheet<int>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle(tx('Profile photo')),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _way(c, 1, Icons.photo_library_rounded, tr('attachGallery')),
          _way(c, 2, Icons.photo_camera_rounded, tr('attachCamera')),
          if (has) _way(c, 3, Icons.delete_rounded, tx('Remove')),
        ]),
        const SizedBox(height: 8),
      ]),
    );
    if (v == null || !mounted) return;
    void busy(bool b) {
      if (mounted) setState(() => _busy = b);
    }

    try {
      if (v == 3) {
        busy(true);
        _mine(await Social.post('photo', {'remove': true}));
      } else {
        await changeMyPhoto(context, from: v == 2 ? ImageSource.camera : ImageSource.gallery, busy: busy);
      }
      _err = '';
    } on PlatformException {
      _err = tx('Could not open this photo.');
    } catch (e) {
      _err = Social.why(e);
    }
    busy(false);
  }

  Widget _way(BuildContext c, int v, IconData i, String t) => InkWell(
        key: ValueKey('pf-way-$v'),
        borderRadius: BorderRadius.circular(24),
        onTap: () => Navigator.pop(c, v),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(children: [
            Container(width: 64, height: 64, decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle), child: Icon(i, size: 28, color: v == 3 ? VC.red : VC.text)),
            const SizedBox(height: 8),
            Text(t, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: VC.text)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final name = '${Social.I.me?['name'] ?? ''}';
    return Column(children: [
      const SizedBox(height: 10),
      Semantics(
        button: true,
        label: tx('Profile photo'),
        child: GestureDetector(
          key: const ValueKey('pf-photo'),
          onTap: _photo,
          child: SizedBox(
            width: 148,
            height: 148,
            child: Stack(children: [
              // a thin ring around the photo; it turns while the photo is on its way
              Positioned.fill(child: _busy ? CircularProgressIndicator(strokeWidth: 3, color: VC.green) : DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.line, width: 2)))),
              const Center(child: MyFace(size: 130)),
              Positioned(
                right: 2,
                bottom: 4,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.bg, width: 4), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card)),
                  child: const Icon(Icons.edit_rounded, size: 19, color: Look.ink),
                ),
              ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(name.isEmpty ? tx('No username yet') : '@$name', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700, letterSpacing: -.5, color: VC.text)),
      const SizedBox(height: 2),
      Text(AccountApi.I.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: VC.sub)),
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: VC.red))),
      const SizedBox(height: 22),
      VCard(
        padding: EdgeInsets.zero,
        radius: 28,
        child: InkWell(
          key: const ValueKey('pf-name'),
          onTap: _name,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
            child: Row(children: [
              AppIcon(Icons.alternate_email_rounded, VC.icon, size: 38),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name.isEmpty ? tx('Choose a username') : tx('Change username'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: VC.text)),
                  if (_locked) Text(againText(_next), style: TextStyle(fontSize: 13.5, color: VC.sub)),
                ]),
              ),
              Icon(_locked ? Icons.lock_clock_rounded : Icons.chevron_right_rounded, color: VC.chevron),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 14),
    ]);
  }
}

/// When the name can be changed again.
String againText(int at) {
  final left = Duration(milliseconds: at - DateTime.now().millisecondsSinceEpoch);
  final d = (left.inMinutes / 1440).ceil();
  return d <= 1 ? tx('You can change it again tomorrow') : tx('You can change it again in {n} days', {'n': '$d'});
}

/// The new username as a card from below. It is looked up while it is typed.
class _NameCard extends StatefulWidget {
  final int next; // >0 = not before this time
  const _NameCard({required this.next});
  @override
  State<_NameCard> createState() => _NameCardState();
}

class _NameCardState extends State<_NameCard> {
  final bool _new = Social.I.me == null;
  late final _c = TextEditingController(text: '${Social.I.me?['name'] ?? ''}');
  Timer? _t;
  String _bad = '';
  bool _free = false, _busy = false, _adult = false;
  List<String> _others = const [];

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _typed(String v) {
    setState(() {
      _free = false;
      _bad = '';
      _others = const [];
    });
    _t?.cancel();
    if (v.length < 4 || v == '${Social.I.me?['name']}') return;
    _t = Timer(const Duration(milliseconds: 450), () async {
      try {
        await Social.post('join', {'name': v, 'check': true, 'adult': true});
        if (mounted && _c.text == v) setState(() => _free = true);
      } on BotError catch (e) {
        if (mounted && _c.text == v) {
          setState(() {
            _bad = Social.why(e);
            _others = ((e.data['names'] as List?) ?? const []).map((x) => '$x').toList();
          });
        }
      } catch (_) {}
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _mine(await Social.post('join', {'name': _c.text, if (_new) 'adult': _adult}));
      if (_new) unawaited(Social.I.sendKey());
      if (mounted) Navigator.pop(context, true);
      return;
    } catch (e) {
      if (mounted) setState(() => _bad = Social.why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.next > 0;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: VC.dialog,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(34)),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SheetTitle(_new ? tx('Choose a username') : tx('Change username')),
              const SizedBox(height: 18),
              if (locked) ...[
                Icon(Icons.lock_clock_rounded, size: 54, color: VC.sub),
                const SizedBox(height: 12),
                Text(againText(widget.next), textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: VC.text)),
                const SizedBox(height: 18),
                BigButton(tx('OK'), () => Navigator.pop(context), soft: true),
              ] else ...[
                TextField(
                  key: const ValueKey('pf-field'),
                  controller: _c,
                  autofocus: true,
                  onChanged: _typed,
                  maxLength: 20,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]'))],
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: VC.text),
                  decoration: InputDecoration(
                    prefixText: '@ ',
                    counterText: '',
                    filled: true,
                    fillColor: VC.soft,
                    suffixIcon: _free ? Icon(Icons.check_circle_rounded, color: VC.green) : null,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 9),
                Text(_bad.isNotEmpty ? _bad : tx('You can change it once in 7 days.'), style: TextStyle(fontSize: 14, color: _bad.isNotEmpty ? VC.red : VC.sub)),
                if (_others.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 8, children: [
                      for (final n in _others)
                        ActionChip(
                          label: Text('@$n'),
                          onPressed: () {
                            _c.text = n;
                            _typed(n);
                          },
                        ),
                    ]),
                  ),
                if (_new)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _adult,
                    activeColor: VC.green,
                    title: Text(tx('I am 18 or older'), style: TextStyle(fontSize: 15, color: VC.text)),
                    onChanged: (v) => setState(() => _adult = v == true),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('pf-save'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), shape: const StadiumBorder()),
                  onPressed: _free && !_busy && (!_new || _adult) ? _save : null,
                  child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(tx('Save'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Move and zoom a photo under a circle, turn it, then get the square around the circle back.
class RoundCrop extends StatefulWidget {
  final Uint8List bytes;
  const RoundCrop(this.bytes, {super.key});
  @override
  State<RoundCrop> createState() => _RoundCropState();
}

class _RoundCropState extends State<RoundCrop> {
  final _key = GlobalKey();
  final _c = TransformationController();
  ui.Image? _img;
  int _turn = 0;
  bool _place = true, _busy = false, _bad = false;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final f = await (await ui.instantiateImageCodec(widget.bytes)).getNextFrame();
        if (mounted) {
          setState(() => _img = f.image);
        } else {
          f.image.dispose();
        }
      } catch (_) {
        if (mounted) setState(() => _bad = true);
      }
    }();
  }

  @override
  void dispose() {
    _c.dispose();
    _img?.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final im = await b.toImage(pixelRatio: 720 / b.size.width);
      final d = await im.toByteData(format: ui.ImageByteFormat.png);
      im.dispose();
      if (mounted) Navigator.pop(context, d!.buffer.asUint8List());
    } catch (_) {
      if (mounted) setState(() => (_busy = false, _bad = true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = _img;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0C),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              GlassRound(Icons.close_rounded, tx('Close'), () => Navigator.pop(context), size: 44),
              Expanded(child: Text(tx('Move and zoom'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600))),
              GlassRound(Icons.rotate_right_rounded, tx('Turn'), () {
                setState(() {
                  _turn = (_turn + 1) % 4;
                  _place = true;
                });
              }, size: 44),
            ]),
          ),
          Expanded(
            child: Center(
              child: _bad
                  ? Text(tx('Could not open this photo.'), style: const TextStyle(color: Colors.white, fontSize: 16))
                  : i == null
                      ? const CircularProgressIndicator(color: Colors.white)
                      : AspectRatio(
                          aspectRatio: 1,
                          child: Stack(fit: StackFit.expand, children: [
                            RepaintBoundary(
                              key: _key,
                              child: ClipRect(
                                child: LayoutBuilder(builder: (context, b) {
                                  final own = _turn.isOdd ? i.height / i.width : i.width / i.height, s = b.maxWidth;
                                  final w = own > 1 ? s * own : s, h = own > 1 ? s : s / own;
                                  if (_place) {
                                    _place = false;
                                    final m = Matrix4.translationValues((s - w) / 2, (s - h) / 2, 0);
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (mounted) _c.value = m;
                                    });
                                  }
                                  return InteractiveViewer(
                                    transformationController: _c,
                                    constrained: false,
                                    minScale: 1,
                                    maxScale: 6,
                                    child: SizedBox(width: w, height: h, child: RotatedBox(quarterTurns: _turn, child: RawImage(image: i, fit: BoxFit.fill, filterQuality: FilterQuality.medium))),
                                  );
                                }),
                              ),
                            ),
                            const IgnorePointer(child: CustomPaint(painter: _Hole())),
                          ]),
                        ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 18),
            child: FilledButton(
              key: const ValueKey('pf-use'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58), shape: const StadiumBorder(), backgroundColor: Look.card.first, foregroundColor: Look.ink),
              onPressed: i == null || _busy || _bad ? null : _done,
              child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Look.ink)) : Text(tx('Use this photo'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Dark outside the circle, with a thin line around it.
class _Hole extends CustomPainter {
  const _Hole();
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s, o = r.deflate(10);
    c.drawPath(Path.combine(PathOperation.difference, Path()..addRect(r), Path()..addOval(o)), Paint()..color = const Color(0xB30B0B0C));
    c.drawOval(o, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Hole old) => false;
}
