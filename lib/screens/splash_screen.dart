import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../core/z_logo.dart';

/// The opening page: soft colours turn behind a tile of glass with the Z, then the name comes in letter by letter.
/// It only paints; Gate decides when to leave it (see main.dart).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..forward();
  late final _turn = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();

  @override
  void dispose() {
    _in.dispose();
    _turn.dispose();
    super.dispose();
  }

  Animation<double> _part(double a, double b, Curve c) => CurvedAnimation(parent: _in, curve: Interval(a, b, curve: c));

  @override
  Widget build(BuildContext context) {
    const name = Config.appName;
    return Scaffold(
      backgroundColor: VC.bg,
      body: Stack(children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 330,
              height: 300,
              child: Stack(alignment: Alignment.center, children: [
                Positioned.fill(child: FadeTransition(opacity: _part(0, .35, Curves.easeOut), child: RepaintBoundary(child: CustomPaint(painter: Blobs(_turn))))),
                FadeTransition(
                  opacity: _part(0, .2, Curves.easeOut),
                  child: ScaleTransition(
                    scale: Tween(begin: .4, end: 1.0).animate(_part(0, .5, Curves.easeOutBack)),
                    child: Container(
                      width: 132,
                      height: 132,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xCCFFFFFF), Color(0x73FFFFFF)]),
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(color: Colors.white.withAlpha(230)),
                        boxShadow: [BoxShadow(color: Colors.black.withAlpha(26), blurRadius: 30, offset: const Offset(0, 10))],
                      ),
                      child: const ZLetter(78),
                    ),
                  ),
                ),
              ]),
            ),
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < name.length; i++)
                Builder(builder: (_) {
                  final p = _part(.4 + i * .06, .7 + i * .06, Curves.easeOutBack);
                  return FadeTransition(
                    opacity: _part(.4 + i * .06, .6 + i * .06, Curves.easeOut),
                    child: SlideTransition(position: Tween(begin: const Offset(0, .5), end: Offset.zero).animate(p), child: Text(name[i], style: TextStyle(fontSize: 44, fontWeight: FontWeight.w700, letterSpacing: -1.4, color: VC.text))),
                  );
                }),
            ]),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 40,
          child: FadeTransition(opacity: _part(.75, 1, Curves.easeOut), child: Text('Developed by ${Config.madeBy}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 15))),
        ),
      ]),
    );
  }
}
