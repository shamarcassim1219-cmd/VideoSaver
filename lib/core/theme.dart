import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'look.dart';

/// The colours of Zanora: white (or black) and one strong colour that comes from the song that plays (see look.dart).
/// "green" is that strong colour; the name is older than the look.
class VC {
  static bool dark = false;
  static Color seed = const Color(0xFF2B62D9);
  static Color bg = const Color(0xFFFFFFFF);
  static Color card = const Color(0xD1FFFFFF);
  /// Dialogs and sheets lie on top of text, so this one is never see-through.
  static Color dialog = const Color(0xFFFFFFFF);
  static Color soft = const Color(0xFFF1F1F5);
  static Color segment = const Color(0xFFE7E7EC);
  static Color line = const Color(0xFFE3E3E8);
  static Color rowLine = const Color(0xFFE8E8EC);
  static Color green = const Color(0xFF2B62D9);
  static Color greenDark = const Color(0xFF1D449C);
  static Color icon = const Color(0xFF2B62D9);
  static Color greenSoft = const Color(0xFFE3EAFA);
  static Color logo = const Color(0xFF111114);
  static Color text = const Color(0xFF111114);
  static Color sub = const Color(0xFF6E6E76);
  static Color chevron = const Color(0xFFB9B9BF);
  static Color toggleOff = const Color(0xFFDCDCE1);
  static Color red = const Color(0xFFD9302C);
  static Color glassBorder = Colors.white;
  static Color glassShine = Colors.white.withAlpha(60);

  static void apply(bool isDark) {
    dark = isDark;
    final a = Look.readable(seed, isDark);
    bg = isDark ? const Color(0xFF0B0B0E) : const Color(0xFFFFFFFF);
    card = isDark ? const Color(0x1FFFFFFF) : const Color(0xD1FFFFFF);
    dialog = isDark ? const Color(0xFF1C1C20) : const Color(0xFFFFFFFF);
    soft = isDark ? const Color(0xFF26262B) : const Color(0xFFF1F1F5);
    segment = isDark ? const Color(0xFF2C2C32) : const Color(0xFFE7E7EC);
    line = isDark ? const Color(0xFF303036) : const Color(0xFFE3E3E8);
    rowLine = isDark ? const Color(0xFF2B2B31) : const Color(0xFFE8E8EC);
    green = a;
    icon = a;
    greenDark = Color.lerp(a, Colors.black, 0.28)!;
    greenSoft = Color.lerp(a, isDark ? const Color(0xFF1C1C20) : Colors.white, isDark ? 0.72 : 0.87)!;
    logo = isDark ? const Color(0xFF2C2C32) : const Color(0xFF111114);
    text = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF111114);
    sub = isDark ? const Color(0xFFA0A0A8) : const Color(0xFF6E6E76);
    chevron = isDark ? const Color(0xFF6C6C74) : const Color(0xFFB9B9BF);
    toggleOff = isDark ? const Color(0xFF3C3C43) : const Color(0xFFDCDCE1);
    red = isDark ? const Color(0xFFFF6B62) : const Color(0xFFD9302C);
    glassBorder = Colors.white.withAlpha(isDark ? 26 : 235);
    glassShine = Colors.white.withAlpha(isDark ? 10 : 60);
  }
}

/// The clock on top and the buttons at the bottom lie on the page itself. Android puts a grey strip under them when it is not
/// told that the page looks after it. [light]: white signs, for dark pages; [under]: the colour of the page at the bottom.
SystemUiOverlayStyle barsFor(bool light, [Color? under]) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: light ? Brightness.light : Brightness.dark,
      statusBarBrightness: light ? Brightness.dark : Brightness.light,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: under ?? VC.bg,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: light ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );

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
          child: FadeTransition(opacity: enter, child: Backdrop(child: child)),
        ),
      ),
    );
  }
}

/// iPhone: every page goes back with a swipe from the left side.
class SwipePageTransitionsBuilder extends PageTransitionsBuilder {
  const SwipePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      const CupertinoPageTransitionsBuilder().buildTransitions(route, context, animation, secondaryAnimation, Backdrop(child: child));
}

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: Colors.transparent, // the page colour and the soft picture lie behind (see Backdrop)
    colorScheme: ColorScheme.fromSeed(
      brightness: VC.dark ? Brightness.dark : Brightness.light,
      seedColor: VC.green,
      primary: VC.green,
      surface: VC.bg,
      onSurface: VC.text,
    ),
  );
  final letters = GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: VC.text, displayColor: VC.text);
  return base.copyWith(
    textTheme: letters,
    appBarTheme: AppBarTheme(
      systemOverlayStyle: barsFor(VC.dark),
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: VC.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: letters.titleLarge!.copyWith(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5, color: VC.text),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: SmoothPageTransitionsBuilder(),
      TargetPlatform.iOS: SwipePageTransitionsBuilder(),
      TargetPlatform.fuchsia: SmoothPageTransitionsBuilder(),
      TargetPlatform.linux: SmoothPageTransitionsBuilder(),
      TargetPlatform.macOS: SmoothPageTransitionsBuilder(),
      TargetPlatform.windows: SmoothPageTransitionsBuilder(),
    }),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: VC.dark ? const Color(0xFF2C2C32) : const Color(0xFF1C1C20),
      contentTextStyle: letters.bodyMedium!.copyWith(color: Colors.white, fontSize: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: DialogThemeData(backgroundColor: VC.dialog, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30))),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: VC.dialog, surfaceTintColor: Colors.transparent, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34)))),
    popupMenuTheme: PopupMenuThemeData(color: VC.dialog, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
    dividerColor: VC.rowLine,
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: Colors.white, shape: const StadiumBorder())),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: VC.text, side: BorderSide(color: VC.line), shape: const StadiumBorder())),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: VC.green)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: VC.green),
    tabBarTheme: TabBarThemeData(indicatorColor: VC.green, labelColor: VC.text, unselectedLabelColor: VC.sub, dividerColor: Colors.transparent, indicatorSize: TabBarIndicatorSize.label, labelStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
    listTileTheme: ListTileThemeData(iconColor: VC.text, textColor: VC.text),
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
        padding: const EdgeInsets.only(left: 6, bottom: 10),
        child: Text(text, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text)),
      );
}

/// A card like glass: see-through white with a light edge. It is not blurred (the picture behind is soft already), so any
/// number of them can be on a page.
class VCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const VCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 26});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: glass(radius),
        child: Material(
          type: MaterialType.transparency,
          child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: Padding(padding: padding, child: child)),
        ),
      );
}

/// The glass of cards, bars and round buttons.
BoxDecoration glass(double radius, {bool solid = false}) => BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: VC.dark
            ? (solid ? const [Color(0xF22C2C33), Color(0xF21F1F24)] : const [Color(0x2EFFFFFF), Color(0x14FFFFFF)])
            : (solid ? const [Color(0xF7FFFFFF), Color(0xF0FBFBFD)] : const [Color(0xD9FFFFFF), Color(0x9EFFFFFF)]),
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: VC.glassBorder, width: .8),
      boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 60 : (solid ? 30 : 16)), blurRadius: solid ? 26 : 20, offset: const Offset(0, 7))],
    );

/// A coloured app icon, like on an iPhone.
class AppIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const AppIcon(this.icon, this.color, {super.key, this.size = 32});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.white, .3)!, color]),
          borderRadius: BorderRadius.circular(size * .28),
          boxShadow: size > 44 ? [BoxShadow(color: Colors.black.withAlpha(24), blurRadius: 10, offset: const Offset(0, 4))] : null,
        ),
        child: Icon(icon, color: Colors.white, size: size * .56),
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
            shape: const StadiumBorder(),
            textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          onPressed: busy ? null : onPressed,
          child: busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)), // long words get smaller, they never break the button
        ),
      );
}

/// Light / dark mode. Zanora starts white; who chooses black keeps it.
class ThemeCtl extends ChangeNotifier {
  ThemeCtl._();
  static final I = ThemeCtl._();
  late SharedPreferences _p;

  bool get dark => VC.dark;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    VC.dark = _p.getBool('zanoraDark') ?? false;
    await Look.I.init();
    VC.apply(VC.dark);
    _bars();
  }

  void _bars() => SystemChrome.setSystemUIOverlayStyle(barsFor(VC.dark));

  Future<void> set(bool v) async {
    if (v == VC.dark) return;
    VC.apply(v);
    _bars();
    await _p.setBool('zanoraDark', v);
    await Look.I.paint();
    _all();
  }

  /// Another song gave other colours.
  void recolour() {
    VC.apply(VC.dark);
    _all();
  }

  void _all() {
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

/// Draws the whole app a bit smaller than the phone's usual size, letters, pictures and spaces alike. The pages get that much more
/// room to lay themselves out in. The size of the letters still follows what the person chose in the phone's settings.
class Smaller extends StatelessWidget {
  final Widget child;
  const Smaller({super.key, required this.child});
  static const k = .9;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context), size = mq.size / k;
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: mq.copyWith(
            size: size,
            devicePixelRatio: mq.devicePixelRatio * k,
            padding: mq.padding / k,
            viewPadding: mq.viewPadding / k,
            viewInsets: mq.viewInsets / k,
            systemGestureInsets: mq.systemGestureInsets / k,
            textScaler: TextScaler.linear((mq.textScaler.scale(10) / 10).clamp(0.8, 1.3) * 0.88),
          ),
          child: child,
        ),
      ),
    );
  }
}
