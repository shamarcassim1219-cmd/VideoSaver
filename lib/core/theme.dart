import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Zanebot colours (cream + green). Dark mode swaps them at runtime (Settings > Dark mode).
class VC {
  static bool dark = false;
  static Color bg = const Color(0xFFF4F1EA);
  static Color card = const Color(0xFFFFFFFF);
  /// Like [card], but nothing shows through it: for dialogs and sheets, which lie on top of other things.
  static Color solid = const Color(0xFFFFFFFF);
  static Color soft = const Color(0xFFF4F1EA);
  static Color segment = const Color(0xFFE9E5DC);
  static Color line = const Color(0xFFE4E0D6);
  static Color rowLine = const Color(0xFFEFEBE3);
  static Color green = const Color(0xFF1B7F5A);
  static Color greenDark = const Color(0xFF145F43);
  static Color icon = const Color(0xFF21946B);
  static Color greenSoft = const Color(0xFFE3F1E9);
  static Color logo = const Color(0xFF203429);
  static Color text = const Color(0xFF18231F);
  static Color sub = const Color(0xFF6D736F);
  static Color chevron = const Color(0xFFA3AEA5);
  static Color toggleOff = const Color(0xFFD6D1C6);
  static Color red = const Color(0xFFC9362B);
  // Glass-UI extras: same hues as above, just the alpha/border/shine a frosted panel needs.
  static Color glassBorder = Colors.white.withAlpha(90);
  static Color glassShine = Colors.white.withAlpha(40);

  /// Colours of the phone's own status bar and bottom bar. The bottom one has the page's colour; without
  /// "contrastEnforced: false" newer Android puts a grey veil on it.
  static SystemUiOverlayStyle get bars => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: bg,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      );

  static void apply(bool isDark) {
    dark = isDark;
    bg = isDark ? const Color(0xFF0F1512) : const Color(0xFFF4F1EA);
    solid = isDark ? const Color(0xFF1A231E) : const Color(0xFFFFFFFF);
    // Same hues as before — just translucent now, so every card/surface reads as frosted glass.
    card = (isDark ? const Color(0xFF1A231E) : const Color(0xFFFFFFFF)).withAlpha(isDark ? 158 : 173);
    soft = (isDark ? const Color(0xFF222D27) : const Color(0xFFF4F1EA)).withAlpha(isDark ? 158 : 173);
    segment = isDark ? const Color(0xFF26322B) : const Color(0xFFE9E5DC);
    line = isDark ? const Color(0xFF2A3630) : const Color(0xFFE4E0D6);
    rowLine = isDark ? const Color(0xFF26302B) : const Color(0xFFEFEBE3);
    green = isDark ? const Color(0xFF2FB07C) : const Color(0xFF1B7F5A);
    greenDark = isDark ? const Color(0xFF239467) : const Color(0xFF145F43);
    icon = isDark ? const Color(0xFF3CC48A) : const Color(0xFF21946B);
    greenSoft = isDark ? const Color(0xFF1E3A2F) : const Color(0xFFE3F1E9);
    logo = isDark ? const Color(0xFF2FB07C) : const Color(0xFF203429);
    text = isDark ? const Color(0xFFE8EFEA) : const Color(0xFF18231F);
    sub = isDark ? const Color(0xFF93A099) : const Color(0xFF6D736F);
    chevron = isDark ? const Color(0xFF6F7C75) : const Color(0xFFA3AEA5);
    toggleOff = isDark ? const Color(0xFF3A4740) : const Color(0xFFD6D1C6);
    red = isDark ? const Color(0xFFFF6B5E) : const Color(0xFFC9362B);
    glassBorder = Colors.white.withAlpha(isDark ? 26 : 90);
    glassShine = Colors.white.withAlpha(isDark ? 14 : 40);
  }
}

/// Smooth page-to-page transition for every route: the new page fades in while sliding in a little from
/// the right, and the page underneath eases away slightly (fade + parallax). Used by appTheme() for all
/// platforms, so every Navigator.push(MaterialPageRoute(...)) in the app gets it.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final enter = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    final leave = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return SlideTransition(
      // the page that is being covered moves a little to the left
      position: Tween<Offset>(begin: Offset.zero, end: const Offset(-0.08, 0)).animate(leave),
      child: FadeTransition(
        opacity: Tween<double>(begin: 1, end: 0.85).animate(leave),
        child: SlideTransition(
          // the new page comes in from the right
          position: Tween<Offset>(begin: const Offset(0.10, 0), end: Offset.zero).animate(enter),
          child: FadeTransition(opacity: enter, child: child),
        ),
      ),
    );
  }
}

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: VC.bg,
    colorScheme: ColorScheme.fromSeed(
      brightness: VC.dark ? Brightness.dark : Brightness.light,
      seedColor: VC.green,
      primary: VC.green,
      surface: VC.bg,
      onSurface: VC.text,
    ),
  );
  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: VC.text, displayColor: VC.text),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: VC.bars,
      backgroundColor: VC.bg,
      foregroundColor: VC.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: SmoothPageTransitionsBuilder(),
      TargetPlatform.iOS: SmoothPageTransitionsBuilder(),
      TargetPlatform.fuchsia: SmoothPageTransitionsBuilder(),
      TargetPlatform.linux: SmoothPageTransitionsBuilder(),
      TargetPlatform.macOS: SmoothPageTransitionsBuilder(),
      TargetPlatform.windows: SmoothPageTransitionsBuilder(),
    }),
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
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VC.sub, letterSpacing: 0.6)),
      );
}

/// Frosted-glass rounded card: same colours as before, just translucent + blurred + a thin
/// highlight border, so every surface in the app reads as glass instead of a flat panel.
class VCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const VCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 18});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
                Color.alphaBlend(VC.glassShine, VC.card),
                VC.card,
              ]),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: VC.glassBorder, width: 1),
              boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 60 : 14), blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: child,
          ),
        ),
      );
}

/// Round soft icon bubble, like the tool icons in the current app.
class IconBubble extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color? bg;
  final Color? fg;
  const IconBubble(this.icon, {super.key, this.size = 40, this.bg, this.fg});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg ?? VC.soft, shape: BoxShape.circle),
        child: Icon(icon, color: fg ?? VC.icon, size: size * 0.5),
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

/// Light / dark mode (Settings). Light is the default.
class ThemeCtl extends ChangeNotifier {
  ThemeCtl._();
  static final I = ThemeCtl._();
  late SharedPreferences _p;

  bool get dark => VC.dark;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    VC.apply(_p.getBool('darkMode') ?? false);
    _bars();
  }

  void _bars() => SystemChrome.setSystemUIOverlayStyle(VC.bars);

  Future<void> set(bool v) async {
    if (v == VC.dark) return;
    VC.apply(v);
    _bars();
    await _p.setBool('darkMode', v);
    notifyListeners();
    // colours are read while building: rebuild every widget on screen (keeps the open pages)
    void all(Element e) {
      e.markNeedsBuild();
      e.visitChildren(all);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(all);
  }
}


/// Compact light/dark mode control used on the three main tabs.
class ThemeModeToggle extends StatelessWidget {
  const ThemeModeToggle({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ThemeCtl.I,
        builder: (context, _) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: VC.card,
            border: Border.all(color: VC.line),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _ThemeModeOption(dark: false, emoji: '☀️'),
            _ThemeModeOption(dark: true, emoji: '🌙'),
          ]),
        ),
      );
}

class _ThemeModeOption extends StatelessWidget {
  final bool dark;
  final String emoji;
  const _ThemeModeOption({required this.dark, required this.emoji});

  @override
  Widget build(BuildContext context) {
    final selected = ThemeCtl.I.dark == dark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => ThemeCtl.I.set(dark),
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? VC.greenSoft : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Opacity(opacity: selected ? 1 : 0.45, child: Text(emoji, style: const TextStyle(fontSize: 15))),
      ),
    );
  }
}

/// "Good morning" etc. by the phone's time.
String greetingKey([DateTime? t]) {
  final h = (t ?? DateTime.now()).hour;
  if (h >= 5 && h < 12) return 'gMorning';
  if (h >= 12 && h < 17) return 'gAfternoon';
  if (h >= 17 && h < 21) return 'gEvening';
  return 'gNight';
}

const greetingEmoji = {'gMorning': '☀️', 'gAfternoon': '🌤️', 'gEvening': '🌆', 'gNight': '🌙'};
