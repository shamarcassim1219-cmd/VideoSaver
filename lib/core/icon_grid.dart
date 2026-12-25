import 'package:flutter/material.dart';

import 'theme.dart';

/// One tool: a coloured app icon with its name under it.
class ToolIcon {
  final IconData icon;
  final Color color;
  final String name;
  final VoidCallback onTap;
  final bool locked, off, isNew;
  const ToolIcon(this.name, this.icon, this.color, this.onTap, {this.locked = false, this.off = false, this.isNew = false});
}

/// The tools of an app, four in a row like on an iPhone. They come in one after the other.
class IconGrid extends StatelessWidget {
  final List<ToolIcon> items;
  const IconGrid(this.items, {super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, b) {
        final w = (b.maxWidth / 4).floorToDouble();
        return SizedBox(
          width: b.maxWidth,
          child: Wrap(runSpacing: 16, children: [
          for (final (i, x) in items.indexed)
            TweenAnimationBuilder<double>(
              key: ValueKey(x.name),
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 420 + (i > 15 ? 15 : i) * 35),
              curve: Interval((i > 15 ? 15 : i) * 35 / (420 + (i > 15 ? 15 : i) * 35), 1, curve: Curves.easeOutCubic),
              builder: (_, v, c) => v >= 1 ? c! : Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: c)),
              child: SizedBox(width: w, child: _One(x)),
            ),
        ]),
        );
      });
}

class _One extends StatefulWidget {
  final ToolIcon x;
  const _One(this.x);
  @override
  State<_One> createState() => _OneState();
}

class _OneState extends State<_One> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final x = widget.x;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: x.onTap,
        child: AnimatedScale(
          scale: _down ? .9 : 1,
          duration: const Duration(milliseconds: 160),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Opacity(opacity: x.off ? .4 : 1, child: AppIcon(x.icon, x.color, size: 60)),
              if (x.locked)
                Positioned(
                  right: -5,
                  top: -5,
                  child: Container(width: 22, height: 22, decoration: BoxDecoration(color: VC.dialog, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 5)]), child: Icon(Icons.lock_rounded, size: 13, color: VC.text)),
                )
              else if (x.isNew)
                Positioned(right: -2, top: -2, child: Container(width: 13, height: 13, decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle, border: Border.all(color: VC.dialog, width: 2)))),
            ]),
            const SizedBox(height: 7),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              // one word is never cut in two: it gets a little smaller
              child: !x.name.contains(' ') ? FittedBox(fit: BoxFit.scaleDown, child: Text(x.name, maxLines: 1, style: TextStyle(fontSize: 13.5, height: 1.18, color: VC.text))) : Text(x.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.18, color: VC.text)),
            ),
          ]),
        ),
      ),
    );
  }
}
