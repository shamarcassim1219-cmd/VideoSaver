import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/look.dart';
import '../core/theme.dart';

/// The ring round a status: one piece for each status, green for new ones, grey once looked at.
class StatusRing extends StatelessWidget {
  final Widget child;
  final List<bool> seen;
  final double size;
  final Color fresh, old;
  const StatusRing({super.key, required this.child, required this.seen, this.size = 62, this.fresh = const Color(0xFFEADCC6), this.old = const Color(0xFFB9C0BC)});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _Ring(seen, fresh, old, size > 40 ? 2.6 : 1.8), child: Center(child: child)),
      );
}

class _Ring extends CustomPainter {
  final List<bool> seen;
  final Color fresh, old;
  final double width;
  const _Ring(this.seen, this.fresh, this.old, this.width);
  @override
  void paint(Canvas canvas, Size size) {
    if (seen.isEmpty) return;
    final r = (Offset.zero & size).deflate(width / 2);
    final n = math.min(seen.length, 30), gap = n == 1 ? 0.0 : math.min(0.22, math.pi / n);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < n; i++) {
      p.color = seen[seen.length - n + i] ? old : fresh;
      canvas.drawArc(r, -math.pi / 2 + i * 2 * math.pi / n + gap / 2, 2 * math.pi / n - gap, false, p);
    }
  }

  @override
  bool shouldRepaint(_Ring o) => o.seen.join() != seen.join() || o.fresh != fresh || o.old != old;
}

/// One circle of the strip.
class StripItem {
  final String name;
  final Widget Function(double size) face;
  final List<bool> seen;
  final VoidCallback onTap;
  final bool add; // the small "+" of "My status"
  final VoidCallback? onAdd; // what the "+" itself does, when it is not the same as the circle
  const StripItem({required this.name, required this.face, required this.seen, required this.onTap, this.add = false, this.onAdd});
}

/// The status circles on top of a chat list: big when the list is at its top, and small ones next to the title once the
/// list is scrolled (like WhatsApp). A sliver: it goes first in a CustomScrollView.
class StatusHeader extends SliverPersistentHeaderDelegate {
  final Widget title;
  final List<Widget> actions;
  final List<StripItem> items;
  final Gradient? gradient;
  final Color color, text, ringOld;
  final double top; // the status bar
  final bool big; // the Chats tab: a big title
  final bool back; // a back arrow when there is somewhere to go back to (not inside a tab)
  const StatusHeader({required this.title, required this.items, this.actions = const [], this.gradient, required this.color, required this.text, required this.ringOld, this.top = 0, this.back = true, this.big = false});

  double get _bar => big ? 64 : 56;
  static const _strip = 102.0;
  @override
  double get minExtent => top + _bar;
  @override
  double get maxExtent => top + _bar + (items.isEmpty ? 0 : _strip);

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final range = maxExtent - minExtent, t = range <= 0 ? 0.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    final small = items.where((x) => !x.add && x.seen.isNotEmpty).take(3).toList();
    // the same soft picture as behind the page, so the bar cannot be seen as a box
    return ClipRect(
      child: Stack(fit: StackFit.expand, children: [
      ColoredBox(color: color),
      if (gradient == null) Positioned(left: 0, right: 0, top: 0, height: MediaQuery.sizeOf(context).height, child: DecoratedBox(decoration: pageBack())),
      Container(
      decoration: BoxDecoration(gradient: gradient),
      padding: EdgeInsets.only(top: top),
      child: ClipRect(
        child: Stack(children: [
          if (t < 1)
            Positioned(
              left: 0,
              right: 0,
              top: _bar - shrinkOffset * 0.6,
              height: _strip,
              child: Opacity(
                opacity: (1 - t * 1.6).clamp(0.0, 1.0),
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final x = items[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: t > 0.5 ? null : x.onTap,
                      child: SizedBox(
                        width: 74,
                        child: Column(children: [
                          const SizedBox(height: 4),
                          Stack(clipBehavior: Clip.none, children: [
                            x.seen.isEmpty ? SizedBox(width: 62, height: 62, child: Center(child: x.face(52))) : StatusRing(seen: x.seen, fresh: VC.green, old: ringOld, child: x.face(52)),
                            if (x.add)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: GestureDetector(
                                  onTap: x.onAdd ?? x.onTap,
                                  child: CircleAvatar(radius: 11, backgroundColor: VC.bg, child: CircleAvatar(radius: 9.5, backgroundColor: VC.green, child: Icon(Icons.add_rounded, size: 15, color: VC.on))),
                                ),
                              ),
                          ]),
                          const SizedBox(height: 4),
                          Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 12.5, color: text)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _bar,
            child: Row(children: [
              if (back && Navigator.of(context).canPop()) BackButton(color: text) else const SizedBox(width: 20),
              // title and small circles share what the buttons leave: the buttons are at the very edge
              Expanded(
                child: Row(children: [
              Flexible(child: DefaultTextStyle.merge(style: TextStyle(fontSize: big ? 34 : 21, fontWeight: FontWeight.w700, letterSpacing: big ? -.9 : -.3, color: text), maxLines: 1, overflow: TextOverflow.ellipsis, child: title)),
              const SizedBox(width: 10),
              if (small.isNotEmpty && t > 0.6)
                Opacity(
                  opacity: ((t - 0.6) / 0.4).clamp(0.0, 1.0),
                  child: GestureDetector(
                    onTap: small.first.onTap,
                    child: SizedBox(
                      width: 30.0 + (small.length - 1) * 18,
                      height: 30,
                      child: Stack(children: [
                        for (var i = small.length - 1; i >= 0; i--)
                          Positioned(left: i * 18.0, child: StatusRing(size: 30, seen: small[i].seen, fresh: VC.green, old: ringOld, child: small[i].face(24))),
                      ]),
                    ),
                  ),
                ),
                ]),
              ),
              ...actions,
              const SizedBox(width: 4),
            ]),
          ),
        ]),
      ),
      ),
      ]),
    );
  }

  @override
  bool shouldRebuild(StatusHeader old) => true;
}
