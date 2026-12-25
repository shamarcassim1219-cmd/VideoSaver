import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

class PillItem {
  final IconData icon;
  final String label;
  final int badge; // -1 = only a dot
  const PillItem(this.icon, this.label, {this.badge = 0});
}

/// The menu at the bottom: a floating pill of glass.
class PillNav extends StatelessWidget {
  final List<PillItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  const PillNav({super.key, required this.items, required this.selected, required this.onSelect});

  /// How much of a page the menu covers: the end of every list stays free for it.
  static double space(BuildContext context) => 96 + MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) => Container(
        height: 66,
        padding: const EdgeInsets.all(4),
        decoration: glass(33, solid: true),
        child: Row(children: [
          for (final (i, x) in items.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelect(i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOut,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: VC.text.withAlpha(i == selected ? (VC.dark ? 26 : 14) : 0), borderRadius: BorderRadius.circular(29)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        Icon(x.icon, size: 25, color: i == selected ? VC.green : VC.text),
                        if (x.badge != 0) Positioned(right: x.badge < 0 ? -3 : -10, top: -4, child: CountDot(x.badge)),
                      ]),
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text(x.label, maxLines: 1, style: TextStyle(fontSize: 13.5, height: 1.1, fontWeight: FontWeight.w600, color: i == selected ? VC.green : VC.text))),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// A number in the app's colour. -1 = a dot without a number.
class CountDot extends StatelessWidget {
  final int n;
  final double size;
  const CountDot(this.n, {super.key, this.size = 18});
  @override
  Widget build(BuildContext context) => n < 0
      ? Container(width: 10, height: 10, decoration: BoxDecoration(color: const Color(0xFFFF3B30), shape: BoxShape.circle, border: Border.all(color: VC.dialog, width: 1.6)))
      : Container(
          constraints: BoxConstraints(minWidth: size),
          height: size,
          padding: EdgeInsets.symmetric(horizontal: size * .28),
          decoration: BoxDecoration(color: VC.green, borderRadius: BorderRadius.circular(size / 2)),
          child: Center(widthFactor: 1, child: Text(n > 99 ? '99+' : '$n', textScaler: TextScaler.noScaling, style: TextStyle(color: Colors.white, fontSize: size * .6, height: 1, fontWeight: FontWeight.w700))),
        );
}

/// A round button of glass (back, search, sound).
class GlassRound extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final bool solid;
  const GlassRound(this.icon, this.label, this.onTap, {super.key, this.size = 46, this.solid = false});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: DecoratedBox(
          decoration: glass(size / 2, solid: solid),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: size, height: size, child: Icon(icon, size: size * .5, color: VC.text))),
          ),
        ),
      );
}

/// A bottom card like on an iPhone: white, very round, a small line on top.
Future<T?> cardSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8 + MediaQuery.viewInsetsOf(c).bottom),
        child: SafeArea(
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 520),
            decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(38)),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Container(width: 38, height: 5, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: VC.text.withAlpha(35), borderRadius: BorderRadius.circular(3)))),
                  builder(c),
                ]),
              ),
            ),
          ),
        ),
      ),
    );

/// The words on top of a bottom card.
class SheetTitle extends StatelessWidget {
  final String text;
  const SheetTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5, color: VC.text));
}

/// The big button of a bottom card.
class BigButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool soft, danger, busy;
  const BigButton(this.text, this.onTap, {super.key, this.soft = false, this.danger = false, this.busy = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SizedBox(
          height: 56,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: danger ? const Color(0xFFE5383B) : soft ? VC.soft : VC.green,
              foregroundColor: soft ? VC.text : Colors.white,
              shape: const StadiumBorder(),
              textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            onPressed: busy ? null : onTap,
            child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1)),
          ),
        ),
      );
}
