import 'package:flutter/material.dart';

import 'lang.dart';
import 'theme.dart';

/// The pieces every tool page is built from, so WhatsApp, Telegram, Discord and Freefire look and work the same way:
/// a coloured header, the steps of the job, and cards that open when they are tapped.

/// The coloured card at the top of a page.
class FlowHero extends StatelessWidget {
  final IconData icon;
  final List<Color> colors;
  final String title, sub;
  final Widget? trailing;
  final Widget? child;
  const FlowHero({super.key, required this.icon, required this.colors, required this.title, this.sub = '', this.trailing, this.child});

  /// The same card from one colour. It is made a little darker, so the white text can always be read.
  FlowHero.of(Color color, {super.key, required this.icon, required this.title, this.sub = '', this.trailing, this.child})
      : colors = [Color.lerp(color, const Color(0xFF101714), 0.2)!, Color.lerp(color, const Color(0xFF101714), 0.55)!];

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: c)),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [BoxShadow(color: colors.last.withAlpha(60), blurRadius: 16, offset: const Offset(0, 7))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: Colors.white.withAlpha(45), borderRadius: BorderRadius.circular(15)),
                child: Icon(icon, color: Colors.white, size: 25),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                  if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.3))),
                ]),
              ),
              if (trailing != null) trailing!,
            ]),
            if (child != null) ...[const SizedBox(height: 14), child!],
          ]),
        ),
      );
}

/// "3 minutes" / "1 minute"
String howLong(int n, String unit) => n == 1 ? tx('1 $unit') : tx('{n} ${unit}s', {'n': '$n'});

/// White pill for a hero ("Online").
class FlowPill extends StatelessWidget {
  final String text;
  final bool on;
  const FlowPill(this.text, {super.key, this.on = true});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: on ? const Color(0xFF14704F) : const Color(0xFFC9362B))),
      );
}

/// 1 - 2 - 3: done steps are ticked, the current one is filled. [at] counts from 0; at == labels.length means all done.
class FlowSteps extends StatelessWidget {
  final List<String> labels;
  final int at;
  final Color? color;
  const FlowSteps(this.labels, this.at, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? VC.green;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Column(children: [
            Row(children: [
              Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : i <= at ? c : VC.line)),
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i <= at ? c : VC.segment, shape: BoxShape.circle),
                child: i < at
                    ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                    : Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: i == at ? Colors.white : VC.sub)),
              ),
              Expanded(child: Container(height: 3, color: i == labels.length - 1 ? Colors.transparent : i < at ? c : VC.line)),
            ]),
            const SizedBox(height: 5),
            Text(labels[i],
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, height: 1.2, fontWeight: i == at ? FontWeight.w800 : FontWeight.w500, color: i == at ? VC.text : VC.sub)),
          ]),
        ),
    ]);
  }
}

/// A card with an icon and a title that opens when it is tapped, so a long page starts short.
class FlowSection extends StatefulWidget {
  final IconData icon;
  final Color color;
  final String title, sub;
  final bool open;
  final Widget child;
  const FlowSection({super.key, required this.icon, required this.color, required this.title, this.sub = '', this.open = false, required this.child});
  @override
  State<FlowSection> createState() => _FlowSectionState();
}

class _FlowSectionState extends State<FlowSection> with AutomaticKeepAliveClientMixin {
  late bool _open = widget.open;

  // an open card stays open when it is scrolled out of the screen
  @override
  bool get wantKeepAlive => _open;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: VC.card,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: () {
                setState(() => _open = !_open);
                updateKeepAlive();
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: widget.color.withAlpha(VC.dark ? 60 : 32), borderRadius: BorderRadius.circular(13)),
                    child: Icon(widget.icon, color: widget.color, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                      if (widget.sub.isNotEmpty) Text(widget.sub, style: TextStyle(fontSize: 12.5, color: VC.sub)),
                    ]),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: Icon(Icons.keyboard_arrow_down_rounded, color: VC.chevron),
                  ),
                ]),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _open
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Divider(height: 1, color: VC.line), widget.child])
                  : const SizedBox(width: double.infinity),
            ),
          ]),
        ),
      );
  }
}

/// The small red "New" label.
class NewLabel extends StatelessWidget {
  const NewLabel({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: const Color(0xFFD63A3F), borderRadius: BorderRadius.circular(7)),
        child: Text(tx('New'), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
      );
}

/// "3 of 8 on"
String onOf(int on, int all) => tx('{n} of {t} on', {'n': '$on', 't': '$all'});

/// Boxes in rows of 3, or 4 and more when the screen is wide, each [height] high.
SliverGridDelegate boxGrid(BuildContext context, double height, {double gap = 10}) =>
    SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: (MediaQuery.sizeOf(context).width ~/ 130).clamp(3, 5), mainAxisExtent: height, mainAxisSpacing: gap, crossAxisSpacing: gap);
