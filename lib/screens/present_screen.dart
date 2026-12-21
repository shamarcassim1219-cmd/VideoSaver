import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import 'buy_screen.dart';

/// A phone that is new gets one present: it falls from the top, a tap opens it, and a random promo code comes out.
/// The server decides who is new, makes the code and holds the discount; the app only shows it.
Future<void> showPresentIfAvailable(BuildContext context) async {
  Map<String, dynamic> s;
  try {
    s = await BotApi.I.promoStatus();
  } catch (_) {
    return;
  }
  if (s['present'] != true || !context.mounted) return;
  if (ModalRoute.of(context)?.isCurrent != true) return; // another page or sheet is open: not on top of it
  // closed without opening: it comes again tomorrow, not every time the app opens
  final p = await SharedPreferences.getInstance();
  if (DateTime.now().millisecondsSinceEpoch - (p.getInt('presentAt') ?? 0) < const Duration(hours: 20).inMilliseconds) return;
  await p.setInt('presentAt', DateTime.now().millisecondsSinceEpoch);
  if (!context.mounted) return;
  final use = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'present',
    barrierColor: const Color.fromRGBO(8, 14, 11, 0.72),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, __, ___) => const _Present(),
    transitionBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  );
  if (use == true && context.mounted) {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuyScreen()));
    if (ok == true) await BotApi.I.refreshDevicePro();
  }
}

class _Present extends StatefulWidget {
  const _Present();
  @override
  State<_Present> createState() => _PresentState();
}

class _PresentState extends State<_Present> with TickerProviderStateMixin {
  late final AnimationController _fall = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..forward();
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
  Map<String, dynamic>? _promo;
  bool _busy = false, _copied = false;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _fall.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        HapticFeedback.lightImpact();
        _shake.repeat();
      }
    });
  }

  @override
  void dispose() {
    _fall.dispose();
    _shake.dispose();
    _open.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (_busy || _promo != null || !_fall.isCompleted) return;
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final r = await BotApi.I.promoClaim();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _shake.stop();
      setState(() => _promo = (r['promo'] as Map).cast<String, dynamic>());
      _open.forward();
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _left() {
    final d = DateTime.fromMillisecondsSinceEpoch(((_promo!['until'] as num?) ?? 0).toInt()).difference(DateTime.now());
    return d.inHours >= 24 ? tr('nDays', {'n': '${(d.inHours / 24).ceil()}'}) : '${math.max(1, d.inHours)}h';
  }

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Stack(children: [
            Center(
              child: AnimatedBuilder(
                animation: Listenable.merge([_fall, _shake, _open]),
                builder: (context, _) {
                  final h = MediaQuery.of(context).size.height;
                  final y = -(h * 0.75) * (1 - Curves.bounceOut.transform(_fall.value));
                  // a short wiggle, then a rest
                  final w = _shake.value < 0.45 ? math.sin(_shake.value / 0.45 * math.pi * 5) * (1 - _shake.value / 0.45) * 0.09 : 0.0;
                  final o = _open.value;
                  final card = Curves.easeOutBack.transform(((o - 0.35) / 0.65).clamp(0.0, 1.0));
                  // a low or narrow screen shows all of it, only smaller
                  return FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: math.min(360, MediaQuery.of(context).size.width - 24), child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                    if (_promo != null) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _BurstPainter(o)))),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      if (_promo != null)
                        Align(
                          heightFactor: Curves.easeOut.transform((o / 0.5).clamp(0.0, 1.0)), // the box glides down to make room
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: Opacity(opacity: card.clamp(0.0, 1.0).toDouble(), child: Transform.scale(scale: 0.7 + 0.3 * card, child: _card())),
                          ),
                        ),
                      Transform.translate(
                        offset: Offset(0, y),
                        child: Transform.rotate(
                          angle: w,
                          alignment: Alignment.bottomCenter,
                          child: GestureDetector(
                            onTap: _tap,
                            child: SizedBox(
                              width: 190 - 70 * o,
                              height: 190 - 70 * o,
                              child: CustomPaint(painter: _GiftPainter(o)),
                            ),
                          ),
                        ),
                      ),
                      if (_promo == null) ...[
                        const SizedBox(height: 22),
                        AnimatedOpacity(
                          opacity: _fall.isCompleted ? 1 : 0,
                          duration: const Duration(milliseconds: 300),
                          child: Column(children: [
                            Text(tx('A present for you!'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 6),
                            Text(_err.isNotEmpty ? _err : tx('Tap the box to open it'),
                                textAlign: TextAlign.center, style: TextStyle(color: _err.isNotEmpty ? const Color(0xFFFFB4AB) : Colors.white70, fontSize: 15)),
                            const SizedBox(height: 12),
                            if (_busy) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                          ]),
                        ),
                      ],
                    ]),
                  ])));
                },
              ),
            ),
            Positioned(
              right: 8,
              top: 4,
              child: IconButton(onPressed: () => Navigator.of(context).pop(false), icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 28)),
            ),
          ]),
        ),
      );

  Widget _card() {
    final code = _promo!['code'].toString();
    return Container(
      width: 310,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
      decoration: BoxDecoration(color: const Color(0xFFFFFBF2), borderRadius: BorderRadius.circular(22)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tx('Your discount'), style: const TextStyle(color: Color(0xFF6D736F), fontWeight: FontWeight.w600)),
        Text('${_promo!['percent']}%', style: const TextStyle(color: Color(0xFFC62828), fontSize: 58, height: 1.05, fontWeight: FontWeight.w900, letterSpacing: -2)),
        Text(tx('off your first package'), style: const TextStyle(color: Color(0xFF18231F), fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            Clipboard.setData(ClipboardData(text: code));
            setState(() => _copied = true);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: const Color(0xFFF4EAD2), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD9B65C), width: 1.4)),
            child: Row(children: [
              Expanded(child: Text(code, style: const TextStyle(color: Color(0xFF18231F), fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
              Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 20, color: const Color(0xFF1B7F5A)),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Text(_copied ? tx('Copied') : '${tx('Works once, for')} ${_left()}', style: const TextStyle(color: Color(0xFF6D736F), fontSize: 12.5)),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1B7F5A), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tx('Use it now'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('updLater'), style: const TextStyle(color: Color(0xFF6D736F)))),
      ]),
    );
  }
}

/// A red gift box with a gold ribbon. [open] 0..1 throws the lid off.
class _GiftPainter extends CustomPainter {
  final double open;
  _GiftPainter(this.open);
  static const _red = Color(0xFFD62F2F), _dark = Color(0xFFA81F1F), _gold = Color(0xFFF2C14E), _goldDark = Color(0xFFD39A1E);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    Paint fill(Color c) => Paint()
      ..color = c
      ..isAntiAlias = true;
    canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.5, h * 0.97), width: w * 0.78, height: h * 0.07), fill(Colors.black.withAlpha(70)));
    // box
    canvas.drawRRect(RRect.fromLTRBAndCorners(w * 0.14, h * 0.42, w * 0.86, h * 0.96, bottomLeft: Radius.circular(w * 0.05), bottomRight: Radius.circular(w * 0.05)), fill(_red));
    canvas.drawRect(Rect.fromLTRB(w * 0.14, h * 0.42, w * 0.86, h * 0.49), fill(_dark));
    canvas.drawRect(Rect.fromLTRB(w * 0.43, h * 0.42, w * 0.57, h * 0.96), fill(_gold));
    canvas.drawRect(Rect.fromLTRB(w * 0.54, h * 0.42, w * 0.57, h * 0.96), fill(_goldDark));
    // lid with the bow
    final t = Curves.easeOut.transform(open.clamp(0.0, 1.0));
    if (t >= 1) return;
    canvas.save();
    canvas.translate(w * (0.5 + 0.5 * t), h * (0.42 - 0.75 * t + 0.5 * t * t));
    canvas.rotate(t * 1.3);
    canvas.translate(-w * 0.5, -h * 0.42);
    Paint fade(Color c) => fill(c.withAlpha((255 * (1 - t)).round()));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.08, h * 0.30, w * 0.92, h * 0.44), Radius.circular(w * 0.03)), fade(const Color(0xFFE64545)));
    canvas.drawRect(Rect.fromLTRB(w * 0.42, h * 0.30, w * 0.58, h * 0.44), fade(_gold));
    for (final d in const [-1.0, 1.0]) {
      final loop = Path()
        ..moveTo(w * 0.5, h * 0.29)
        ..cubicTo(w * (0.5 + d * 0.10), h * 0.02, w * (0.5 + d * 0.40), h * 0.04, w * (0.5 + d * 0.31), h * 0.20)
        ..cubicTo(w * (0.5 + d * 0.27), h * 0.28, w * (0.5 + d * 0.12), h * 0.30, w * 0.5, h * 0.29)
        ..close();
      canvas.drawPath(loop, fade(_gold));
      final hole = Path()
        ..moveTo(w * (0.5 + d * 0.06), h * 0.26)
        ..cubicTo(w * (0.5 + d * 0.13), h * 0.11, w * (0.5 + d * 0.29), h * 0.10, w * (0.5 + d * 0.25), h * 0.19)
        ..cubicTo(w * (0.5 + d * 0.22), h * 0.24, w * (0.5 + d * 0.13), h * 0.26, w * (0.5 + d * 0.06), h * 0.26)
        ..close();
      canvas.drawPath(hole, fade(_goldDark));
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.5, h * 0.265), width: w * 0.12, height: h * 0.10), Radius.circular(w * 0.03)), fade(const Color(0xFFFFD773)));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GiftPainter old) => old.open != open;
}

/// Confetti that flies out of the box once.
class _BurstPainter extends CustomPainter {
  final double t;
  _BurstPainter(this.t);
  static final _bits = List.generate(46, (i) {
    final r = math.Random(i * 7 + 3);
    return (r.nextDouble() * 2 * math.pi, 0.35 + r.nextDouble() * 0.65, r.nextDouble() * 6, i % 5);
  });
  static const _colors = [Color(0xFFF2C14E), Color(0xFFE64545), Color(0xFF2FB07C), Color(0xFF37B3EB), Color(0xFFFFFFFF)];

  @override
  void paint(Canvas canvas, Size s) {
    if (t <= 0 || t >= 1) return;
    final e = Curves.easeOut.transform(t), reach = 260.0;
    for (final b in _bits) {
      final x = s.width / 2 + math.cos(b.$1) * reach * b.$2 * e;
      final y = s.height * 0.7 + math.sin(b.$1) * reach * b.$2 * e - 150 * e + 240 * t * t;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(b.$3 + t * 7);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 9, height: 5), Paint()..color = _colors[b.$4].withAlpha((255 * (1 - t)).round()));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}
