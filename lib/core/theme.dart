import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'look.dart';

/// The colours of Zonara: pearl on a warm black, or a deep bronze on cream.
/// "green" is the strong colour (text, icons and filled buttons); the name is older than the look.
class VC {
  static bool dark = false;
  static Color bg = const Color(0xFF111112);
  static Color card = const Color(0xFF232325);
  /// Dialogs and sheets lie on top of text, so this one is never see-through.
  static Color dialog = const Color(0xFF252528);
  static Color soft = const Color(0xFF313134);
  /// The messages of a chat: ours and theirs. Clearly apart from the page and from each other.
  static Color mine = const Color(0xFF5E4E34);
  static Color theirs = const Color(0xFF2D2D31);
  static Color segment = const Color(0xFF313134);
  static Color line = const Color(0xFF434347);
  static Color rowLine = const Color(0xFF353538);
  static Color green = Look.pearl;
  /// Words and icons that lie on [green].
  static Color on = Look.ink;
  /// Words and icons on the big pearl cards: dark in both modes.
  static const Color onCard = Look.ink;
  static const Color onCardSub = Color(0xB3221C14);
  static const Color onCardLine = Color(0x40221C14);
  static Color greenDark = const Color(0xFFCDB994);
  static Color icon = Look.pearl;
  static Color greenSoft = const Color(0xFF35322C);
  static Color logo = Look.pearl;
  static Color text = const Color(0xFFFFFDF9);
  static Color sub = const Color(0xFFC6C2BA);
  static Color chevron = const Color(0xFFA19D96);
  static Color toggleOff = const Color(0xFF4A4948);
  static Color red = const Color(0xFFFF8A80);
  static Color glassBorder = Colors.white;

  /// The filled buttons: a little lighter on one side.
  static List<Color> get fill => dark ? const [Color(0xFFFBF4E8), Color(0xFFD9C6A7)] : const [Color(0xFF7D6747), Color(0xFF594629)];
  static LinearGradient get fillG => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: fill);

  static void apply(bool isDark) {
    dark = isDark;
    Color c(int d, int l) => Color(isDark ? d : l);
    bg = c(0xFF111112, 0xFFF8F4ED);
    card = c(0xFF232325, 0xFFFFFFFF);
    dialog = c(0xFF252528, 0xFFFFFDFA);
    soft = c(0xFF313134, 0xFFEFE6D7);
    mine = c(0xFF5E4E34, 0xFFEBD5AE);
    theirs = c(0xFF2D2D31, 0xFFFFFFFF);
    segment = c(0xFF313134, 0xFFE8DDCB);
    line = c(0xFF434347, 0xFFDACFBC);
    rowLine = c(0xFF353538, 0xFFE8DFD0);
    green = c(0xFFEADCC6, 0xFF6B5638);
    on = c(0xFF221C14, 0xFFFFFFFF);
    icon = green;
    greenDark = c(0xFFCDB994, 0xFF4D3D26);
    greenSoft = c(0xFF35322C, 0xFFF1E7D6);
    logo = green;
    text = c(0xFFFFFDF9, 0xFF1A150F);
    sub = c(0xFFC6C2BA, 0xFF574E42);
    chevron = c(0xFFA19D96, 0xFF877B6B);
    toggleOff = c(0xFF4A4948, 0xFFCFC6B8);
    red = c(0xFFFF8A80, 0xFFBE2B25);
    glassBorder = isDark ? Colors.white.withAlpha(13) : const Color(0x14594629);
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
      onPrimary: VC.on,
      surface: VC.bg,
      onSurface: VC.text,
    ),
  );
  final letters = base.textTheme.apply(fontFamily: 'Poppins', bodyColor: VC.text, displayColor: VC.text);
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
      backgroundColor: VC.dark ? const Color(0xFF333234) : const Color(0xFF2B241B),
      contentTextStyle: letters.bodyMedium!.copyWith(color: Colors.white, fontSize: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: DialogThemeData(backgroundColor: VC.dialog, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30))),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: VC.dialog, surfaceTintColor: Colors.transparent, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34)))),
    popupMenuTheme: PopupMenuThemeData(color: VC.dialog, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
    dividerColor: VC.rowLine,
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on, shape: const StadiumBorder())),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: VC.text, side: BorderSide(color: VC.line), shape: const StadiumBorder())),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: VC.green)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: VC.green),
    tabBarTheme: TabBarThemeData(indicatorColor: VC.green, labelColor: VC.text, unselectedLabelColor: VC.sub, dividerColor: Colors.transparent, indicatorSize: TabBarIndicatorSize.label, labelStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
    listTileTheme: ListTileThemeData(iconColor: VC.text, textColor: VC.text),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? VC.on : Colors.white),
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
            ? const [Color(0xFF262628), Color(0xFF212123)]
            : const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: VC.glassBorder, width: .8),
      boxShadow: solid ? [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 90 : 34), blurRadius: 26, offset: const Offset(0, 9))] : VC.dark ? null : const [BoxShadow(color: Color(0x0F594629), blurRadius: 18, offset: Offset(0, 6))],
    );

/// The icon of a tool or a row: the app's one colour on a quiet circle. [color] is only used for the places that must stand out.
class AppIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final bool fill; // on the strong colour (it is on, or it is the main thing of a page)
  const AppIcon(this.icon, this.color, {super.key, this.size = 32, this.fill = false});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: fill ? null : VC.soft, gradient: fill ? VC.fillG : null),
        child: Icon(icon, color: fill ? VC.on : VC.icon, size: size * (size > 50 ? .44 : .54)),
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

/// The strong button of a page.
class FillButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final double height;
  final EdgeInsetsGeometry padding;
  const FillButton({super.key, required this.child, this.onPressed, this.height = 56, this.padding = const EdgeInsets.symmetric(horizontal: 22)});
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onPressed == null ? .55 : 1,
        child: DecoratedBox(
          decoration: ShapeDecoration(shape: const StadiumBorder(), gradient: VC.fillG),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              foregroundColor: VC.on,
              disabledForegroundColor: VC.on,
              shadowColor: Colors.transparent,
              shape: const StadiumBorder(),
              padding: padding,
              minimumSize: Size(64, height),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            onPressed: onPressed,
            child: child,
          ),
        ),
      );
}

/// The same over the full width, with words.
class GreenButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  const GreenButton(this.label, {super.key, this.onPressed, this.busy = false});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 56,
        width: double.infinity,
        child: FillButton(
          onPressed: busy ? null : onPressed,
          child: busy
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: VC.on))
              : FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)), // long words get smaller, they never break the button
        ),
      );
}

/// Light / dark mode. Zonara starts white; who chooses black keeps it.
class ThemeCtl extends ChangeNotifier {
  ThemeCtl._();
  static final I = ThemeCtl._();
  late SharedPreferences _p;

  bool get dark => VC.dark;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    VC.dark = _p.getBool('zanoraDark') ?? true;
    await Look.init();
    VC.apply(VC.dark);
    _bars();
  }

  void _bars() => SystemChrome.setSystemUIOverlayStyle(barsFor(VC.dark));

  Future<void> set(bool v) async {
    if (v == VC.dark) return;
    VC.apply(v);
    _bars();
    await _p.setBool('zanoraDark', v);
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
