import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'look.dart';
import 'theme.dart';

class PillItem {
  final IconData icon;
  final IconData? off; // the same without a fill, while another one is chosen
  final String label;
  final int badge; // -1 = only a dot
  const PillItem(this.icon, this.label, {this.badge = 0, this.off});
}

/// The menu at the bottom: a floating pill. [bare]: only the icons, as wide as it needs to be.
class PillNav extends StatelessWidget {
  final List<PillItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool bare;
  const PillNav({super.key, required this.items, required this.selected, required this.onSelect, this.bare = false});

  /// How much of a page the menu covers: the end of every list stays free for it.
  static double space(BuildContext context) => 98 + MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final row = Row(mainAxisSize: bare ? MainAxisSize.min : MainAxisSize.max, children: [
      for (final (i, x) in items.indexed)
        if (bare) SizedBox(width: 72, child: _one(context, i, x)) else Expanded(child: _one(context, i, x)),
    ]);
    return Container(height: 68, padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: VC.dark ? const Color(0xFF29292A) : const Color(0xFF2B241B), borderRadius: BorderRadius.circular(34), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 120 : 60), blurRadius: 28, offset: const Offset(0, 10))]), child: row);
  }

  // the pill is dark in both modes: the same colours on it
  Widget _one(BuildContext context, int i, PillItem x) {
    final here = i == selected, ink = here ? Look.ink : const Color(0xFFD5D0C8);
    final sign = Stack(clipBehavior: Clip.none, children: [
      Icon(here ? x.icon : x.off ?? x.icon, size: bare ? 26 : 23, color: ink),
      if (x.badge != 0 && !(here && bare)) Positioned(right: x.badge < 0 ? -3 : -11, top: -5, child: CountDot(x.badge, pearl: true)),
    ]);
    final box = Semantics(
      button: true,
      selected: here,
      label: bare ? x.label : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelect(i);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(27),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: here ? const [Color(0xFFFBF4E8), Color(0xFFD9C6A7)] : const [Color(0x00FBF4E8), Color(0x00D9C6A7)]),
          ),
          child: bare
              ? sign
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  sign,
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(x.label, maxLines: 1, style: TextStyle(fontSize: 12, height: 1.15, fontWeight: FontWeight.w600, color: ink))),
                  ),
                ]),
        ),
      ),
    );
    return bare ? Tooltip(message: x.label, child: box) : box;
  }
}

/// A number in the app's colour. -1 = a dot without a number.
class CountDot extends StatelessWidget {
  final int n;
  final double size;
  final bool pearl; // on something dark in both modes
  const CountDot(this.n, {super.key, this.size = 19, this.pearl = false});
  @override
  Widget build(BuildContext context) {
    final c = pearl ? Look.pearl : VC.green;
    return n < 0
        ? Container(width: 11, height: 11, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: pearl ? const Color(0xFF29292A) : VC.dialog, width: 1.6)))
        : Container(
            constraints: BoxConstraints(minWidth: size),
            height: size,
            padding: EdgeInsets.symmetric(horizontal: size * .28),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(size / 2)),
            child: Center(widthFactor: 1, child: Text(n > 99 ? '99+' : '$n', textScaler: TextScaler.noScaling, style: TextStyle(color: pearl ? Look.ink : VC.on, fontSize: size * .6, height: 1.05, fontWeight: FontWeight.w700))),
          );
  }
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
          decoration: solid ? glass(size / 2, solid: true) : BoxDecoration(color: VC.soft, shape: BoxShape.circle),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: size, height: size, child: Icon(icon, size: size * .5, color: VC.icon))),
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
          child: soft || danger
              ? FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: danger ? const Color(0xFFD13B34) : VC.soft,
                    foregroundColor: danger ? Colors.white : VC.text,
                    shape: const StadiumBorder(),
                    textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  onPressed: busy ? null : onTap,
                  child: _in(danger ? Colors.white : VC.text),
                )
              : FillButton(onPressed: busy ? null : onTap, child: _in(VC.on)),
        ),
      );

  Widget _in(Color c) => busy ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: c)) : FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
}
