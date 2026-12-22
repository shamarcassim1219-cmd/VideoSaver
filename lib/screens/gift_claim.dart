import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/christmas.dart';
import '../core/lang.dart';

/// December Season Offer. The server decides the season (Sri Lanka time) and whether this phone already
/// claimed it; the phone's own date is only a second guard, so nothing shows after December either way.
/// Nothing is given before the person taps "Claim offer".
/// It opens by itself one time on a phone; after that only from its row in Settings ([asked] = the row was tapped).
Future<void> showGiftIfAvailable(BuildContext context, {bool asked = false}) async {
  if (!isChristmasTime) return;
  final s = await GiftOffer.I.refresh();
  if (s == null || !GiftOffer.I.value || !context.mounted) return;
  if (!asked && BotApi.I.giftAsked) return;
  await BotApi.I.setGiftAsked();
  if (!context.mounted) return;
  final days = (s['days'] is num) ? (s['days'] as num).toInt() : 30;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'offer',
    barrierColor: const Color.fromRGBO(10, 16, 13, 0.66),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (c, a, b) => _OfferCard(days: days),
    transitionBuilder: (c, a, b, child) {
      final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved), child: child),
      );
    },
  );
}

/// true while this phone can still claim the offer. The server knows: once per account, phone and number.
class GiftOffer extends ValueNotifier<bool> {
  GiftOffer._() : super(false);
  static final I = GiftOffer._();
  Future<Map<String, dynamic>?> refresh() async {
    try {
      final s = await BotApi.I.giftStatus();
      value = isChristmasTime && s['available'] == true;
      return s;
    } catch (_) {
      return null;
    }
  }
}

class _OfferCard extends StatefulWidget {
  final int days;
  const _OfferCard({required this.days});
  @override
  State<_OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends State<_OfferCard> with SingleTickerProviderStateMixin {
  // A small, fixed palette: pine (the Zanebot green), paper, and one muted red for the stamp.
  static const _pine = Color(0xFF203429);
  static const _pineSoft = Color(0xFF2E4A3B);
  static const _cream = Color(0xFFEDE4CF);
  static const _stampRed = Color(0xFFB0413E);

  late final AnimationController _stamp = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  int _phase = 0; // 0 offer, 1 busy, 2 claimed
  String _err = '';

  @override
  void dispose() {
    _stamp.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    setState(() {
      _phase = 1;
      _err = '';
    });
    try {
      final r = await BotApi.I.giftClaim();
      if (r['ok'] != true) throw BotError('failed', tx('Something went wrong. Try again.'));
      GiftOffer.I.value = false;
      BotApi.I.refreshDevicePro();
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      setState(() => _phase = 2);
      _stamp.forward(from: 0);
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code == 'already_claimed' || e.code == 'season_over') {
        GiftOffer.I.value = false;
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
        _err = tx('Something went wrong. Try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark ? const Color(0xFF1C2420) : const Color(0xFFFBF8F1);
    final edge = dark ? const Color(0xFF2F3B34) : const Color(0xFFE4DBC8);
    final ink = dark ? const Color(0xFFF2EEE4) : _pine;
    final sub = dark ? const Color(0xFFAAB6AF) : const Color(0xFF5E6A63);
    final done = _phase == 2;
    final year = DateTime.now().year;

    return PopScope(
      canPop: false,
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 26),
            constraints: const BoxConstraints(maxWidth: 360),
            decoration: BoxDecoration(
              color: paper,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: edge),
              boxShadow: const [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.28), blurRadius: 28, offset: Offset(0, 12))],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // header band
                Container(
                  color: _pine,
                  padding: const EdgeInsets.fromLTRB(20, 13, 20, 12),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        tr('giftTitle').toUpperCase(),
                        style: const TextStyle(color: _cream, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.6),
                      ),
                    ),
                    Text('$year', style: TextStyle(color: _cream.withOpacity(0.6), fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: 1.2)),
                  ]),
                ),
                // the number
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 6),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${widget.days}',
                            style: TextStyle(color: ink, fontSize: 76, height: 0.9, fontWeight: FontWeight.w800, letterSpacing: -3),
                          ),
                          const SizedBox(width: 10),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(tr('giftDays'), style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w700, height: 1.1)),
                          ),
                        ],
                      ),
                      if (done)
                        Positioned(
                          right: 0,
                          top: 4,
                          child: AnimatedBuilder(
                            animation: _stamp,
                            builder: (c, child) {
                              final v = Curves.easeOutBack.transform(_stamp.value);
                              return Opacity(
                                opacity: _stamp.value.clamp(0.0, 1.0),
                                child: Transform.rotate(angle: -10 * math.pi / 180, child: Transform.scale(scale: 1.5 - 0.5 * v, child: child)),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                border: Border.all(color: _stampRed, width: 2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text('CLAIMED', style: TextStyle(color: _stampRed, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 2)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
                  child: Text(
                    done ? tr('giftDoneSub', {'n': '${widget.days}'}) : tr('giftSub'),
                    style: TextStyle(color: sub, fontSize: 14, height: 1.4),
                  ),
                ),
                // tear line
                SizedBox(height: 1, child: CustomPaint(painter: _DashPainter(edge))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_err.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(_err, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Color(0xFFD14B47))),
                        ),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _phase == 1 ? null : (done ? () => Navigator.of(context).pop() : _claim),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: dark ? _pineSoft : _pine,
                            foregroundColor: _cream,
                            disabledBackgroundColor: (dark ? _pineSoft : _pine).withOpacity(0.55),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            elevation: 0,
                          ),
                          child: _phase == 1
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: _cream))
                              : Text(done ? tr('giftGo') : tr('giftClaim'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.2)),
                        ),
                      ),
                      if (_phase == 0)
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(tr('giftLater'), style: TextStyle(color: sub, fontSize: 14)),
                        )
                      else
                        const SizedBox(height: 8),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The dashed "tear here" line between the offer and its button.
class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    const dash = 6.0, gap = 5.0;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      canvas.drawLine(Offset(x, 0.5), Offset(math.min(x + dash, size.width), 0.5), p);
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => old.color != color;
}
