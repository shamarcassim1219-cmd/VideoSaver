import 'dart:async';

import 'package:flutter/material.dart';

import 'look.dart';
import 'native.dart';

/// A page route that fades in, glides up a little and grows from 96% to 100%: smooth, not jumpy.
/// On the iPhone the usual page of the phone, which goes back with a swipe from the left side.
Route<T> smoothRoute<T>(Widget page) => isIos ? MaterialPageRoute<T>(builder: (_) => page) : PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, __, ___) => Backdrop(child: page),
      transitionsBuilder: (_, anim, sec, child) {
        final curve = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(curve),
            child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(curve), child: child),
          ),
        );
      },
    );

/// "Running for 0h 14m 39s" that keeps counting every second. [uptime] is the server text (like 1d 2h 3m 4s)
/// read at [at]; the time since then is added on the phone.
class LiveUptime extends StatefulWidget {
  final String uptime;
  final DateTime at;
  final TextStyle? style;
  const LiveUptime({super.key, required this.uptime, required this.at, this.style});
  @override
  State<LiveUptime> createState() => _LiveUptimeState();
}

class _LiveUptimeState extends State<LiveUptime> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  int _base() {
    var s = 0;
    for (final m in RegExp(r'(\d+)\s*([dhms])').allMatches(widget.uptime)) {
      final n = int.parse(m.group(1)!);
      s += switch (m.group(2)) { 'd' => n * 86400, 'h' => n * 3600, 'm' => n * 60, _ => n };
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    var s = _base() + DateTime.now().difference(widget.at).inSeconds;
    if (s < 0) s = 0;
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    return Text('Running for ${d > 0 ? '${d}d ' : ''}${h}h ${m}m ${sec}s', style: widget.style);
  }
}
