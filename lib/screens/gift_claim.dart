import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';

/// Free gift for THIS PHONE (never the SIM): shows a Claim card when the phone has not claimed yet.
/// Nothing is given before the person taps Claim; then a small celebration plays.
Future<void> showGiftIfAvailable(BuildContext context) async {
  Map<String, dynamic> s;
  try {
    s = await BotApi.I.giftStatus();
  } catch (_) {
    return;
  }
  if (s['available'] != true || !context.mounted) return;
  final days = (s['days'] is num) ? (s['days'] as num).toInt() : 30;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'gift',
    barrierColor: const Color.fromRGBO(0, 0, 0, 0.62),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (c, a, b) => _GiftDialog(days: days),
    transitionBuilder: (c, a, b, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
    ),
  );
}

class _GiftDialog extends StatefulWidget {
  final int days;
  const _GiftDialog({required this.days});
  @override
  State<_GiftDialog> createState() => _GiftDialogState();
}

class _GiftDialogState extends State<_GiftDialog> with TickerProviderStateMixin {
  static const _green = Color(0xFF2FB67E);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));
  late final List<_Piece> _pieces = _makePieces();
  int _phase = 0; // 0 offer, 1 busy, 2 done
  String _err = '';

  static List<_Piece> _makePieces() {
    final r = math.Random(7);
    const colors = [Color(0xFF2FB67E), Color(0xFFFFC857), Color(0xFFFF6B6B), Color(0xFF5AA9FF), Color(0xFFB57BFF), Color(0xFFFFFFFF)];
    return List.generate(90, (i) {
      final a = -math.pi / 2 + (r.nextDouble() - 0.5) * math.pi * 1.5;
      return _Piece(
        angle: a,
        speed: 260 + r.nextDouble() * 520,
        size: 5 + r.nextDouble() * 7,
        color: colors[r.nextInt(colors.length)],
        spin: (r.nextDouble() - 0.5) * 14,
        round: r.nextBool(),
      );
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    _burst.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    setState(() {
      _phase = 1;
      _err = '';
    });
    try {
      final r = await BotApi.I.giftClaim();
      if (r['ok'] != true) throw BotError('failed', 'Something went wrong. Try again.');
      BotApi.I.refreshDevicePro();
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      _pulse.stop();
      setState(() => _phase = 2);
      _burst.forward(from: 0);
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code == 'already_claimed') {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _phase = 0;
        _err = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = 0;
        _err = 'Something went wrong. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = dark ? const Color(0xFF1B2420) : Colors.white;
    final text = dark ? Colors.white : const Color(0xFF14201B);
    final sub = dark ? const Color(0xFFB4C2BB) : const Color(0xFF55645D);
    final done = _phase == 2;
    return PopScope(
      canPop: false,
      child: Stack(
        children: [
          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ConfettiPainter(_burst, _pieces)))),
          Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                constraints: const BoxConstraints(maxWidth: 380),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: const [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.35), blurRadius: 40, offset: Offset(0, 16))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 112,
                      child: AnimatedBuilder(
                        animation: _pulse,
                        builder: (c, _) => Transform.scale(
                          scale: done ? 1 : 1 + 0.07 * Curves.easeInOut.transform(_pulse.value),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 104,
                                height: 104,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(colors: [Color(0xFF45D69C), _green], begin: Alignment.topLeft, end: Alignment.bottomRight),
                                  boxShadow: [BoxShadow(color: _green.withOpacity(0.45), blurRadius: 26, spreadRadius: 1)],
                                ),
                              ),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 420),
                                switchInCurve: Curves.elasticOut,
                                transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                                child: _phase == 1
                                    ? const SizedBox(key: ValueKey('busy'), width: 38, height: 38, child: CircularProgressIndicator(strokeWidth: 3.4, color: Colors.white))
                                    : Icon(done ? Icons.check_rounded : Icons.card_giftcard_rounded, key: ValueKey(done), size: 56, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Text(
                        done ? tr('giftDoneTitle') : tr('giftTitle'),
                        key: ValueKey(done),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: text),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      done ? tr('giftDoneSub', {'n': '${widget.days}'}) : tr('giftDays', {'n': '${widget.days}'}),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _green),
                    ),
                    if (!done) ...[
                      const SizedBox(height: 8),
                      Text(tr('giftSub'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: sub)),
                    ],
                    if (_err.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(_err, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Color(0xFFE5484D))),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _phase == 1 ? null : (done ? () => Navigator.of(context).pop() : _claim),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _green,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: _green.withOpacity(0.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          elevation: 0,
                        ),
                        child: Text(done ? tr('giftGo') : tr('giftClaim'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    if (_phase == 0)
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(tr('giftLater'), style: TextStyle(color: sub)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Piece {
  final double angle, speed, size, spin;
  final Color color;
  final bool round;
  const _Piece({required this.angle, required this.speed, required this.size, required this.color, required this.spin, required this.round});
}

/// Confetti that bursts from the middle of the screen and falls.
class _ConfettiPainter extends CustomPainter {
  final Animation<double> t;
  final List<_Piece> pieces;
  _ConfettiPainter(this.t, this.pieces) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    if (v <= 0 || v >= 1) return;
    final secs = v * 2.8;
    final origin = Offset(size.width / 2, size.height * 0.42);
    final paint = Paint();
    for (final p in pieces) {
      final x = origin.dx + math.cos(p.angle) * p.speed * secs * 0.62;
      final y = origin.dy + math.sin(p.angle) * p.speed * secs * 0.62 + 420 * secs * secs;
      final fade = v < 0.7 ? 1.0 : (1 - v) / 0.3;
      paint.color = p.color.withOpacity(fade.clamp(0.0, 1.0));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin * secs);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size / 2, paint);
      } else {
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.55), paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => false;
}
