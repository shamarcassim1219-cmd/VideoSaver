import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// Pull a message to the right to answer it: the message follows the finger, the arrow grows behind it, turns green with a
/// small buzz when it is far enough, and the message springs back when it is let go.
class SwipeReply extends StatefulWidget {
  final Widget child;
  final VoidCallback? onReply;
  const SwipeReply({super.key, required this.child, this.onReply});
  @override
  State<SwipeReply> createState() => _SwipeReplyState();
}

class _SwipeReplyState extends State<SwipeReply> with SingleTickerProviderStateMixin {
  static const _at = 62.0, _max = 84.0;
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
    ..addListener(() => setState(() => _x = _from * (1 - Curves.easeOutBack.transform(_back.value))));
  double _x = 0, _from = 0;
  bool _armed = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _move(DragUpdateDetails d) {
    _back.stop();
    setState(() => _x = (_x + d.delta.dx * (_x > _at ? 0.35 : 1)).clamp(0.0, _max));
    final armed = _x >= _at;
    if (armed && !_armed) HapticFeedback.lightImpact();
    _armed = armed;
  }

  void _end([DragEndDetails? d]) {
    if (_armed) widget.onReply?.call();
    _armed = false;
    _from = _x;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    final t = (_x / _at).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _move,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
        if (_x > 1)
          Positioned(
            left: _x * 0.55 - 30,
            child: Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.4 + 0.6 * t + (_armed ? 0.14 : 0),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: _armed ? VC.green : VC.dialog, shape: BoxShape.circle),
                  child: Icon(Icons.reply_rounded, size: 20, color: _armed ? Colors.white : VC.sub),
                ),
              ),
            ),
          ),
        Transform.translate(offset: Offset(_x, 0), child: widget.child),
      ]),
    );
  }
}
