import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Zanebot colours (cream + green, same as the current app).
class VC {
  static const bg = Color(0xFFF4F1EA);
  static const card = Color(0xFFFFFFFF);
  static const soft = Color(0xFFF4F1EA);
  static const segment = Color(0xFFE9E5DC);
  static const line = Color(0xFFE4E0D6);
  static const rowLine = Color(0xFFEFEBE3);
  static const green = Color(0xFF1B7F5A);
  static const greenDark = Color(0xFF145F43);
  static const icon = Color(0xFF21946B);
  static const greenSoft = Color(0xFFE3F1E9);
  static const logo = Color(0xFF203429);
  static const text = Color(0xFF18231F);
  static const sub = Color(0xFF6D736F);
  static const chevron = Color(0xFFA3AEA5);
  static const toggleOff = Color(0xFFD6D1C6);
  static const red = Color(0xFFC9362B);
}

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: VC.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: VC.green,
      primary: VC.green,
      surface: VC.bg,
      onSurface: VC.text,
    ),
  );
  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: VC.text, displayColor: VC.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: VC.bg,
      foregroundColor: VC.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? VC.green : VC.toggleOff),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}

/// Small uppercase label above a group of rows.
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VC.sub, letterSpacing: 0.6)),
      );
}

/// White rounded card.
class VCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const VCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 18});
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(radius)),
        child: child,
      );
}

/// Round soft icon bubble, like the tool icons in the current app.
class IconBubble extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color bg;
  final Color fg;
  const IconBubble(this.icon, {super.key, this.size = 40, this.bg = VC.soft, this.fg = VC.icon});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, color: fg, size: size * 0.5),
      );
}

/// Full-width green button.
class GreenButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  const GreenButton(this.label, {super.key, this.onPressed, this.busy = false});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 54,
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: VC.green,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          onPressed: busy ? null : onPressed,
          child: busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : Text(label),
        ),
      );
}
