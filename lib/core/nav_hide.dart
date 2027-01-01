import 'package:flutter/material.dart';

/// Sent up from a page that changed by itself (a tool closed): the menu has to be there again.
class NavBack extends Notification {
  const NavBack();
}

/// Tells [low] when the menu under a page should go away: down the page = away, up again = back.
/// Sideways lists and short pages change nothing.
class NavWatch extends StatefulWidget {
  final ValueNotifier<bool> low;
  final Widget child;
  const NavWatch({super.key, required this.low, required this.child});
  @override
  State<NavWatch> createState() => _NavWatchState();
}

class _NavWatchState extends State<NavWatch> {
  double _way = 0; // how far the finger went one way
  bool _front = true, _want = false;

  /// Back from another page: the menu is there, whatever was scrolled before.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final front = ModalRoute.isCurrentOf(context) ?? true;
    if (front && !_front) _show();
    _front = front;
  }

  void _show() {
    _way = 0;
    _set(false);
  }

  bool _on(ScrollUpdateNotification n) {
    final m = n.metrics, d = n.scrollDelta ?? 0;
    if (m.axis != Axis.vertical || d == 0) return false;
    if (m.pixels < 40 || m.maxScrollExtent < 160) {
      _way = 0;
      _set(false);
      return false;
    }
    if (m.pixels > m.maxScrollExtent) return false; // springing at the end
    if (d.sign != _way.sign) _way = 0;
    _way += d;
    if (_way > 30) _set(true);
    if (_way < -14) _set(false);
    return false;
  }

  void _set(bool v) {
    _want = v;
    if (widget.low.value == v) return;
    // a list can also move while the page is being laid out
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.low.value = _want; // the last wish counts
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<NavBack>(
        onNotification: (_) {
          _show();
          return true;
        },
        // a page that became short cannot be scrolled, so nothing else would bring the menu back
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            if (n.depth == 0 && widget.low.value && n.metrics.axis == Axis.vertical && n.metrics.maxScrollExtent < 1) _show();
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(onNotification: _on, child: widget.child),
        ),
      );
}

/// The menu itself: it sinks out of the page, and what stands on top of it (the little player) comes down with it.
class NavSink extends StatelessWidget {
  final ValueNotifier<bool> low;
  final Widget child;
  const NavSink({super.key, required this.low, required this.child});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: low,
        child: child,
        builder: (_, away, c) => TweenAnimationBuilder<double>(
          tween: Tween(end: away ? 0 : 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          child: c,
          builder: (_, v, c) => Align(
            alignment: Alignment.topCenter,
            heightFactor: v.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 70 * (1 - v)),
              child: Opacity(opacity: v.clamp(0.0, 1.0), child: IgnorePointer(ignoring: away, child: c)),
            ),
          ),
        ),
      );
}
