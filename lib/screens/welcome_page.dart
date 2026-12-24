import 'dart:async';

import 'package:flutter/material.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/smooth_route.dart';
import '../core/theme.dart';
import 'whatsapp_manage.dart';

/// Shown once, right after a number was linked: a short welcome, then the bot's own page takes its place.
/// WhatsApp is still loading the chats in these seconds.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});
  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..forward();
  Timer? _go;

  @override
  void initState() {
    super.initState();
    _go = Timer(const Duration(milliseconds: 2800), _next);
  }

  void _next() {
    _go?.cancel();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pushReplacement(smoothRoute(const WhatsAppManagePage()));
  }

  @override
  void dispose() {
    _go?.cancel();
    _a.dispose();
    super.dispose();
  }

  Animation<double> _part(double from, double to, [Curve c = Curves.easeOut]) => CurvedAnimation(parent: _a, curve: Interval(from, to, curve: c));

  Widget _up(double from, double to, Widget child) {
    final p = _part(from, to);
    return FadeTransition(
      opacity: p,
      child: SlideTransition(position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(p), child: child),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _next,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 170,
                    height: 170,
                    child: Stack(alignment: Alignment.center, children: [
                      // a ring that opens around the tick
                      AnimatedBuilder(
                        animation: _a,
                        builder: (_, __) {
                          final v = const Interval(0.15, 0.85, curve: Curves.easeOut).transform(_a.value);
                          return Container(
                            width: 100 + 70 * v,
                            height: 100 + 70 * v,
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VC.green.withAlpha((150 * (1 - v)).round()), width: 5)),
                          );
                        },
                      ),
                      ScaleTransition(
                        scale: _part(0, 0.5, Curves.elasticOut),
                        child: Container(
                          width: 104,
                          height: 104,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [Color(0xFF1FA67A), Color(0xFF0E6B52)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                          ),
                          child: const Icon(Icons.check_rounded, color: Colors.white, size: 62),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  _up(0.3, 0.65, Text(tx('Welcome!'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
                  const SizedBox(height: 8),
                  _up(0.4, 0.75, Text(tx('Your WhatsApp bot is connected'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                  const SizedBox(height: 4),
                  if (BotApi.I.number.isNotEmpty) _up(0.45, 0.8, Text('+${BotApi.I.number}', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VC.sub))),
                  const SizedBox(height: 26),
                  _up(0.6, 1, Text(tx('Opening your bot…'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: VC.sub))),
                ]),
              ),
            ),
          ),
        ),
      );
}
