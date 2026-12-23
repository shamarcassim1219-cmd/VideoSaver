import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The bar under a picked video: small pictures of it from start to end, and a frame whose two ends are pulled to keep only
/// a part. The middle of the frame moves the whole part. All times are in seconds.
class TrimBar extends StatefulWidget {
  const TrimBar({
    super.key,
    required this.length,
    required this.start,
    required this.end,
    required this.onChanged,
    required this.onDone,
    this.position,
    this.frames = const [],
    this.max = double.infinity,
    this.min = 1,
    this.enabled = true,
  });
  final double length, start, end, max, min;
  final double? position; // where the video plays now
  final List<Uint8List> frames;
  final bool enabled;

  /// [moved] is the time to show in the video: the end that is being pulled.
  final void Function(double start, double end, double moved) onChanged;
  final VoidCallback onDone;

  static String mmss(double s) {
    final t = s.floor();
    return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
  }

  /// The two ends after one was pulled to [to]: they stay [min]..[max] apart and inside the video.
  static (double, double) pull({required bool left, required double to, required double start, required double end, required double length, double min = 1, double max = double.infinity}) {
    final least = min < length ? min : length;
    var a = start, b = end;
    if (left) {
      a = to.clamp(0.0, length - least).toDouble();
      if (b < a + least) b = a + least;
      if (b - a > max) b = a + max;
    } else {
      b = to.clamp(least, length).toDouble();
      if (a > b - least) a = b - least;
      if (b - a > max) a = b - max;
    }
    return (a, b);
  }

  @override
  State<TrimBar> createState() => _TrimBarState();
}

enum _Grab { left, right, middle }

class _TrimBarState extends State<TrimBar> {
  static const _h = 58.0, _grip = 18.0;
  _Grab? _grab;
  double _off = 0; // finger to the grabbed end, so that nothing jumps at the first touch

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth, inner = w - 2 * _grip, len = widget.length > 0 ? widget.length : 1.0;
        double x(double s) => (s / len).clamp(0.0, 1.0) * inner; // left edge of a time, inside the grips
        final l = x(widget.start), r = x(widget.end);

        void down(double dx) {
          if (!widget.enabled) return;
          final a = l + _grip / 2, b = r + _grip * 1.5; // the middle of the two grips
          final toA = (dx - a).abs(), toB = (dx - b).abs();
          final inside = dx > a + 26 && dx < b - 26;
          // the whole part is moved by its middle, but only when there is room to move
          if (inside && widget.end - widget.start < len - .05) {
            _grab = _Grab.middle;
          } else {
            _grab = toA <= toB ? _Grab.left : _Grab.right;
          }
          _off = dx - (_grab == _Grab.right ? r : l);
        }

        void move(double dx) {
          final g = _grab;
          if (g == null) return;
          final to = (dx - _off) / inner * len;
          if (g == _Grab.middle) {
            final n = widget.end - widget.start, a = to.clamp(0.0, len - n).toDouble();
            widget.onChanged(a, a + n, a);
          } else {
            final (a, b) = TrimBar.pull(left: g == _Grab.left, to: to, start: widget.start, end: widget.end, length: len, min: widget.min, max: widget.max);
            widget.onChanged(a, b, g == _Grab.left ? a : b);
          }
        }

        void up() {
          if (_grab == null) return;
          setState(() => _grab = null);
          widget.onDone();
        }

        final p = widget.position;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragDown: (d) => down(d.localPosition.dx),
          onHorizontalDragStart: (d) => setState(() => _off = d.localPosition.dx - (_grab == _Grab.right ? r : l)),
          onHorizontalDragUpdate: (d) => move(d.localPosition.dx),
          onHorizontalDragEnd: (_) => up(),
          onHorizontalDragCancel: () => _grab = null,
          child: SizedBox(
            height: _h,
            width: w,
            child: Stack(children: [
              Positioned(
                left: _grip,
                right: _grip,
                top: 4,
                bottom: 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: widget.frames.isEmpty
                      ? const ColoredBox(color: Color(0xFF33403A), child: Center(child: Icon(Icons.movie_rounded, color: Colors.white24)))
                      : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (final f in widget.frames) Expanded(child: Image.memory(f, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF33403A)))),
                        ]),
                ),
              ),
              // what is left out is dark
              Positioned(left: _grip, width: l, top: 4, bottom: 4, child: const ColoredBox(color: Color(0xB8000000))),
              Positioned(left: _grip + r, right: _grip, top: 4, bottom: 4, child: const ColoredBox(color: Color(0xB8000000))),
              Positioned(
                left: l,
                width: r - l + 2 * _grip,
                top: 0,
                bottom: 0,
                child: Row(children: [
                  _end(true),
                  Expanded(child: Column(children: [Container(height: 4, color: VC.green), const Spacer(), Container(height: 4, color: VC.green)])),
                  _end(false),
                ]),
              ),
              if (p != null && p >= widget.start && p <= widget.end && _grab == null)
                Positioned(left: _grip + x(p) - 1.5, width: 3, top: 2, bottom: 2, child: const DecoratedBox(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.all(Radius.circular(2))))),
            ]),
          ),
        );
      });

  Widget _end(bool left) => Container(
        width: _grip,
        height: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: VC.green,
          borderRadius: BorderRadius.horizontal(left: Radius.circular(left ? 10 : 0), right: Radius.circular(left ? 0 : 10)),
        ),
        child: Container(width: 3, height: 20, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2))),
      );
}
