import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/emoji_data.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/stickers.dart';
import '../core/theme.dart';
import 'sticker_sheet.dart';

/// Emoji and stickers under the message box, in the place of the keyboard (like in WhatsApp): the message box does not
/// move when one takes the place of the other.
class PanelControl extends ChangeNotifier {
  PanelControl(this.focus) {
    focus.addListener(_focused);
  }
  final FocusNode focus; // of the message box
  bool open = false;
  bool search = false; // an emoji is searched: the keyboard belongs to the search box
  bool leaving = false; // the keyboard is on its way, the panel goes when it is there
  Timer? _late;

  void toggle() => open ? type() : _show();

  void _show() {
    _late?.cancel();
    open = true;
    leaving = search = false;
    focus.unfocus();
    notifyListeners();
  }

  /// The keyboard for the message box.
  void type() {
    if (focus.hasFocus) SystemChannels.textInput.invokeMethod<void>('TextInput.show').catchError((_) {}); // it was put away with the back button
    focus.requestFocus();
  }

  void _focused() {
    if (!open || !focus.hasFocus || leaving) return;
    leaving = true;
    search = false;
    _late?.cancel();
    _late = Timer(const Duration(milliseconds: 700), close); // no keyboard on the screen (one with a cable, say)
    notifyListeners();
  }

  void find(bool on) {
    search = on;
    notifyListeners();
  }

  void close() {
    _late?.cancel();
    if (!open) return;
    open = leaving = search = false;
    notifyListeners();
  }

  void back() => search ? find(false) : close();

  @override
  void dispose() {
    _late?.cancel();
    focus.removeListener(_focused);
    super.dispose();
  }
}

class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.control, required this.text, required this.onSticker, required this.onMake});
  final PanelControl control;
  final TextEditingController text;
  final void Function(String id) onSticker;
  final Future<void> Function([String? from]) onMake;
  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static double _kb = 0; // how high this phone's keyboard was the last time
  static int _tab = 0;
  late final _tall = AnimationController(vsync: this, duration: const Duration(milliseconds: 200)); // 0 = like the keyboard, 1 = nearly the whole page
  Timer? _settle;
  double _down = 0;

  double _px(double Function(ui.FlutterView v) of) {
    // the app draws itself a little smaller than the phone would: everything here is in the app's own measure
    final v = View.of(context);
    return v.physicalSize.width <= 0 ? 0 : of(v) * MediaQuery.sizeOf(context).width / v.physicalSize.width;
  }

  double get _inset => _px((v) => v.viewInsets.bottom);
  double get _screen => _px((v) => v.physicalSize.height);
  double get _base => (_kb > 0 ? _kb : 300.0).clamp(180.0, math.max(180.0, _screen * .55));
  double get _more => math.max(0, _screen * .74 - _base);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_kb == 0) {
      SharedPreferences.getInstance().then((p) {
        if (_kb == 0) _kb = p.getDouble('kbHeight') ?? 0;
      }).catchError((_) {});
    }
  }

  @override
  void didUpdateWidget(ChatPanel old) {
    super.didUpdateWidget(old);
    if (_tall.value != 0 && (!widget.control.open || widget.control.leaving)) _tall.value = 0;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settle?.cancel();
    _tall.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final i = _inset;
      if (i > 120 && i < _screen * .6 && (i - _kb).abs() > 1) {
        _kb = i;
        SharedPreferences.getInstance().then((p) => p.setDouble('kbHeight', i)).catchError((_) => false);
      }
      if (i > 120 && widget.control.leaving) widget.control.close();
    });
    if (!widget.control.open) return;
    if (widget.control.leaving && _inset >= _base - 1) return widget.control.close();
    setState(() {});
  }

  void _pull(DragUpdateDetails d) {
    if (_more <= 0) return;
    _down = _tall.value == 0 ? _down + d.delta.dy : 0;
    _tall.value -= d.delta.dy / _more;
  }

  void _letGo(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond.dy;
    if (_down > 50 || (_tall.value == 0 && v > 500)) {
      _down = 0;
      return widget.control.close();
    }
    _down = 0;
    v < -400 || (v < 400 && _tall.value > .4) ? _tall.forward() : _tall.reverse();
  }

  // ---- the message ----
  void _put(String e) {
    final t = widget.text.value, s = t.selection;
    final a = s.isValid ? s.start : t.text.length, b = s.isValid ? s.end : t.text.length;
    widget.text.value = TextEditingValue(text: t.text.replaceRange(a, b, e), selection: TextSelection.collapsed(offset: a + e.length));
  }

  Timer? _wiping;
  void _wipe() {
    final t = widget.text.value, s = t.selection;
    if (t.text.isEmpty) return _wiping?.cancel();
    var a = s.isValid ? s.start : t.text.length;
    final b = s.isValid ? s.end : t.text.length;
    if (a == b) {
      if (a == 0) return;
      a = t.text.substring(0, a).characters.skipLast(1).toString().length; // a whole emoji, however many parts it has
    }
    widget.text.value = TextEditingValue(text: t.text.replaceRange(a, b, ''), selection: TextSelection.collapsed(offset: a));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.control;
    if (!c.open) return const SizedBox.shrink();
    final inset = _inset, foot = math.max(0.0, _px((v) => v.viewPadding.bottom) - inset);
    return AnimatedBuilder(
      animation: _tall,
      builder: (_, child) {
        final whole = c.search ? math.max(230.0, _base - inset) : _base + _more * _tall.value;
        return SizedBox(
          height: c.search ? whole : math.max(0, whole - inset),
          child: ClipRect(child: OverflowBox(alignment: Alignment.topCenter, minHeight: whole, maxHeight: whole, child: child)),
        );
      },
      child: Material(
        color: VC.dialog,
        child: Column(children: [
          if (!c.search)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: _pull,
              onVerticalDragEnd: _letGo,
              child: Column(children: [
                Container(width: 34, height: 4, margin: const EdgeInsets.only(top: 7, bottom: 1), decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2))),
                SizedBox(
                  height: 44,
                  child: Row(children: [
                    SizedBox(width: 52, child: _tab == 0 ? IconButton(tooltip: tx('Search emoji'), onPressed: () => c.find(true), icon: Icon(Icons.search_rounded, color: VC.sub)) : null),
                    Expanded(
                      child: Center(
                        child: Container(
                          decoration: BoxDecoration(color: VC.segment, borderRadius: BorderRadius.circular(20)),
                          padding: const EdgeInsets.all(3),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            for (final (i, t) in [(0, tx('Emoji')), (1, tx('Sticker'))])
                              GestureDetector(
                                onTap: () => setState(() => _tab = i),
                                child: Container(
                                  height: 30,
                                  constraints: const BoxConstraints(minWidth: 84),
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: _tab == i ? VC.green : null, borderRadius: BorderRadius.circular(16)),
                                  child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _tab == i ? VC.on : VC.sub)),
                                ),
                              ),
                          ]),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: _tab == 0
                          ? GestureDetector(
                              onLongPressStart: (_) => _wiping = Timer.periodic(const Duration(milliseconds: 70), (_) => _wipe()),
                              onLongPressEnd: (_) => _wiping?.cancel(),
                              onLongPressCancel: () => _wiping?.cancel(),
                              child: IconButton(onPressed: _wipe, icon: Icon(Icons.backspace_outlined, size: 21, color: VC.sub)),
                            )
                          : null,
                    ),
                  ]),
                ),
              ]),
            ),
          Expanded(
            child: c.search || _tab == 0
                ? _EmojiView(search: c.search, onPick: _put, onBack: () => c.find(false))
                : _StickerView(onSticker: (id) {
                    HapticFeedback.selectionClick();
                    Stickers.I.sent(id);
                    widget.onSticker(id);
                  }, onMake: widget.onMake),
          ),
          SizedBox(height: foot),
        ]),
      ),
    );
  }

  @override
  void deactivate() {
    _wiping?.cancel();
    super.deactivate();
  }
}

// ---------- emoji ----------
class _E {
  _E(String line) {
    final p = line.split('|');
    e = p[0];
    words = p.length > 1 ? p[1].split(' ') : const [];
    tones = p.length > 2 ? p[2].split(' ') : const [];
  }
  late final String e;
  late final List<String> words, tones;
}

const _groupNames = ['Smileys & People', 'Animals & Nature', 'Food & Drink', 'Travel & Places', 'Activities', 'Objects', 'Symbols', 'Flags'];
const _groupIcons = [Icons.emoji_emotions_outlined, Icons.pets_rounded, Icons.fastfood_outlined, Icons.directions_car_outlined, Icons.sports_soccer_rounded, Icons.lightbulb_outline_rounded, Icons.emoji_symbols_rounded, Icons.flag_outlined];

class _EmojiView extends StatefulWidget {
  const _EmojiView({required this.search, required this.onPick, required this.onBack});
  final bool search;
  final void Function(String e) onPick;
  final VoidCallback onBack;
  @override
  State<_EmojiView> createState() => _EmojiViewState();
}

class _EmojiViewState extends State<_EmojiView> {
  static List<List<_E>>? _all; // what this phone can draw
  static List<String> _used = [];
  static final Map<String, String> _tone = {}; // the skin tone that was picked for an emoji
  static bool _read = false;
  static const _head = 32.0;

  late List<String> _recent = List.of(_used); // stays as it is while the panel is open
  final _scroll = ScrollController(), _q = TextEditingController(), _qFocus = FocusNode();
  final _at = ValueNotifier(0);
  List<double> _starts = const [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final o = _scroll.offset + 4;
      var i = 0;
      while (i + 1 < _starts.length && _starts[i + 1] <= o) {
        i++;
      }
      _at.value = i;
    });
    _load();
    if (widget.search) _qFocus.requestFocus();
  }

  Future<void> _load() async {
    if (!_read) {
      _read = true;
      try {
        final p = await SharedPreferences.getInstance();
        _used = p.getStringList('emojiUsed') ?? [];
        for (final x in p.getStringList('emojiTone') ?? const <String>[]) {
          final i = x.indexOf('=');
          if (i > 0) _tone[x.substring(0, i)] = x.substring(i + 1);
        }
        if (mounted) setState(() => _recent = List.of(_used));
      } catch (_) {}
    }
    if (_all != null) return;
    var all = [for (final g in emojiGroups) [for (final l in g.trim().split('\n')) _E(l)]];
    final every = [for (final g in all) for (final x in g) x.e];
    try {
      final can = (await Native.glyphs(every)).toSet();
      if (can.length > every.length ~/ 3) all = [for (final g in all) [for (final x in g) if (can.contains(x.e)) x]];
    } catch (_) {} // then all of them
    _all = all;
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(_EmojiView old) {
    super.didUpdateWidget(old);
    if (widget.search == old.search) return;
    if (widget.search) {
      _qFocus.requestFocus();
    } else {
      _q.clear();
      _qFocus.unfocus();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _q.dispose();
    _qFocus.dispose();
    _at.dispose();
    super.dispose();
  }

  void _pick(String e) {
    HapticFeedback.selectionClick();
    widget.onPick(e);
    _used = <String>{e, ..._used}.take(32).toList();
    SharedPreferences.getInstance().then((p) => p.setStringList('emojiUsed', _used)).catchError((_) => false);
  }

  Future<void> _tones(BuildContext cell, _E x) async {
    final box = cell.findRenderObject()! as RenderBox, over = Overlay.of(cell).context.findRenderObject()! as RenderBox;
    final o = box.localToGlobal(Offset.zero, ancestor: over);
    HapticFeedback.selectionClick();
    final t = await showMenu<String>(
      context: cell,
      color: VC.dialog,
      position: RelativeRect.fromLTRB(o.dx, o.dy - 60, over.size.width - o.dx, 0),
      constraints: const BoxConstraints(maxWidth: 300),
      items: [
        PopupMenuItem<String>(
          enabled: false,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Builder(
            builder: (c) => Row(mainAxisSize: MainAxisSize.min, children: [
              for (final t in [x.e, ...x.tones]) InkResponse(onTap: () => Navigator.pop(c, t), child: SizedBox(width: 44, height: 44, child: Center(child: Text(t, style: TextStyle(fontSize: 26, color: VC.text))))),
            ]),
          ),
        ),
      ],
    );
    if (t == null || !mounted) return;
    setState(() => t == x.e ? _tone.remove(x.e) : _tone[x.e] = t);
    SharedPreferences.getInstance().then((p) => p.setStringList('emojiTone', [for (final k in _tone.entries) '${k.key}=${k.value}'])).catchError((_) => false);
    _pick(t);
  }

  Widget _cell(String e, [_E? x]) => Builder(
        builder: (c) => InkResponse(
          onTap: () => _pick(e),
          onLongPress: x == null || x.tones.isEmpty ? null : () => _tones(c, x),
          radius: 24,
          child: Center(child: Text(e, style: TextStyle(fontSize: 26, height: 1.15, color: VC.text))),
        ),
      );
  Widget _own(_E x) => _cell(_tone[x.e] ?? x.e, x);

  List<_E> _found(String q) {
    final w = q.toLowerCase().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return const [];
    final first = <_E>[], rest = <_E>[];
    for (final g in _all ?? const <List<_E>>[]) {
      for (final x in g) {
        if (x.e == q.trim()) return [x];
        if (w.every((k) => x.words.any((t) => t.startsWith(k)))) (w.every(x.words.contains) ? first : rest).add(x);
      }
    }
    return [...first, ...rest];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final cols = math.max(8, box.maxWidth ~/ 46), side = box.maxWidth / cols;
        final grid = SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisExtent: side);
        final all = _all;
        if (widget.search) {
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 12, 4),
              child: Row(children: [
                IconButton(tooltip: MaterialLocalizations.of(context).backButtonTooltip, onPressed: widget.onBack, icon: Icon(Icons.arrow_back_rounded, color: VC.sub)),
                Expanded(
                  child: TextField(
                    controller: _q,
                    focusNode: _qFocus,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: tx('Search emoji'),
                      isDense: true,
                      filled: true,
                      fillColor: VC.soft,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                    ),
                  ),
                ),
              ]),
            ),
            Expanded(child: () {
              final q = _q.text, l = _found(q);
              if (q.trim().isNotEmpty && l.isEmpty) return Center(child: Text(tx('Nothing found'), style: TextStyle(color: VC.sub)));
              final n = q.trim().isEmpty ? _recent.length : l.length;
              return GridView.builder(gridDelegate: grid, padding: EdgeInsets.zero, itemCount: n, itemBuilder: (_, i) => q.trim().isEmpty ? _cell(_recent[i]) : _own(l[i]));
            }()),
          ]);
        }
        if (all == null) return const SizedBox();
        // recent, then the groups; every row has the same height, so the place of a group is known without drawing it
        final starts = <double>[];
        var y = 0.0;
        for (var i = -1; i < all.length; i++) {
          final n = i < 0 ? _recent.length : all[i].length;
          starts.add(y);
          if (n > 0) y += _head + (n / cols).ceil() * side;
        }
        _starts = starts;
        Widget head(String t) => SliverToBoxAdapter(
              child: Container(height: _head, padding: const EdgeInsets.fromLTRB(14, 0, 14, 2), alignment: Alignment.centerLeft, child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: VC.sub))),
            );
        return Column(children: [
          Expanded(
            child: CustomScrollView(controller: _scroll, key: const ValueKey('emoji'), slivers: [
              if (_recent.isNotEmpty) head(tx('Recent')),
              if (_recent.isNotEmpty) SliverGrid.builder(gridDelegate: grid, itemCount: _recent.length, itemBuilder: (_, i) => _cell(_recent[i])),
              for (var g = 0; g < all.length; g++) ...[
                head(tx(_groupNames[g])),
                SliverGrid.builder(gridDelegate: grid, itemCount: all[g].length, itemBuilder: (_, i) => _own(all[g][i])),
              ],
            ]),
          ),
          Container(
            height: 42,
            decoration: BoxDecoration(border: Border(top: BorderSide(color: VC.rowLine))),
            child: ValueListenableBuilder(
              valueListenable: _at,
              builder: (_, at, __) => Row(children: [
                for (final (i, ic) in [Icons.access_time_rounded, ..._groupIcons].indexed)
                  if (i > 0 || _recent.isNotEmpty)
                    Expanded(
                      child: InkResponse(
                        onTap: () {
                          if (_scroll.hasClients) _scroll.jumpTo(math.min(_starts[i], _scroll.position.maxScrollExtent));
                        },
                        radius: 22,
                        child: Center(child: Icon(ic, size: 21, color: (at == 0 && _recent.isEmpty ? 1 : at) == i ? VC.green : VC.sub.withAlpha(150))),
                      ),
                    ),
              ]),
            ),
          ),
        ]);
      });
}

// ---------- stickers ----------
class _StickerView extends StatefulWidget {
  const _StickerView({required this.onSticker, required this.onMake});
  final void Function(String id) onSticker;
  final Future<void> Function([String? from]) onMake;
  @override
  State<_StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends State<_StickerView> {
  static String _at = 'recent'; // recent | fav | the id of a pack
  List<String>? _recent; // stays in its order while the tray is open

  @override
  void initState() {
    super.initState();
    Stickers.I.addListener(_news);
    Stickers.I.load();
  }

  void _news() {
    if (mounted) setState(() => _recent = null);
  }

  @override
  void dispose() {
    Stickers.I.removeListener(_news);
    super.dispose();
  }

  void _menu(String id) => showStickerSheet(context, id, onSend: widget.onSticker, onMake: widget.onMake, sound: 0);

  void _hold(Map? pack, String id) {
    HapticFeedback.selectionClick();
    if (pack == null) return _menu(id);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: VC.dialog,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.emoji_emotions_outlined, color: VC.text), title: Text(tx('Open'), style: TextStyle(color: VC.text)), onTap: () {
            Navigator.pop(c);
            _menu(id);
          }),
          ListTile(leading: Icon(Icons.remove_circle_outline_rounded, color: VC.red), title: Text(tx('Remove from this pack'), style: TextStyle(color: VC.red)), onTap: () {
            Navigator.pop(c);
            takeFromPack(context, pack, id);
          }),
        ]),
      ),
    );
  }

  Widget _foot(String to, Widget w, {VoidCallback? onHold}) => InkWell(
        onTap: () => setState(() => _at = to),
        onLongPress: onHold,
        borderRadius: BorderRadius.circular(10),
        child: Container(width: 44, height: 36, margin: const EdgeInsets.symmetric(horizontal: 2), alignment: Alignment.center, decoration: BoxDecoration(color: _at == to ? VC.soft : null, borderRadius: BorderRadius.circular(10)), child: w),
      );

  @override
  Widget build(BuildContext context) {
    final s = Stickers.I;
    Map? pack;
    for (final p in s.packs) {
      if ('${p['id']}' == _at) pack = p;
    }
    if (pack == null && _at != 'fav') _at = 'recent';
    Widget body;
    if (!s.ready) {
      body = Center(child: s.error.isEmpty ? CircularProgressIndicator(color: VC.green) : Padding(padding: const EdgeInsets.all(24), child: Text(s.error, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))));
    } else {
      final ids = pack != null ? Stickers.of(pack) : _at == 'fav' ? s.favourites : _recent ??= s.recent;
      final make = s.hasPacks ? 1 : 0; // an older bot server cannot make stickers
      body = ids.isEmpty && make == 0
          ? Center(child: Text(tx('Nothing here yet'), style: TextStyle(color: VC.sub)))
          : GridView.builder(
              key: ValueKey(_at),
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: math.max(5, MediaQuery.sizeOf(context).width ~/ 84)),
              itemCount: ids.length + make,
              itemBuilder: (_, i) {
                if (i < make) {
                  return Padding(
                    padding: const EdgeInsets.all(5),
                    child: Material(
                      color: VC.soft,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => widget.onMake(),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.add_rounded, color: VC.green, size: 24),
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: FittedBox(child: Text(tx('Create sticker'), textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: VC.text)))),
                        ]),
                      ),
                    ),
                  );
                }
                final id = ids[i - make];
                return StickerTile(id, key: ValueKey('stk-$id'), onTap: () => widget.onSticker(id), onHold: () => _hold(pack, id));
              },
            );
    }
    Color on(String k) => _at == k ? VC.green : VC.sub;
    return Column(children: [
      Expanded(child: body),
      Container(
        height: 44,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: VC.rowLine))),
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), children: [
          _foot('recent', Icon(Icons.access_time_rounded, size: 22, color: on('recent'))),
          _foot('fav', Icon(_at == 'fav' ? Icons.star_rounded : Icons.star_border_rounded, size: 23, color: on('fav'))),
          for (final p in s.packs)
            Tooltip(
              message: '${p['name']}',
              triggerMode: TooltipTriggerMode.manual,
              child: _foot('${p['id']}', Stickers.of(p).isEmpty ? Icon(Icons.folder_outlined, size: 22, color: on('${p['id']}')) : IgnorePointer(child: StickerTile(Stickers.of(p).first, onTap: () {})), onHold: () => editPack(context, p)),
            ),
          if (s.hasPacks) InkWell(onTap: () => newPack(context), borderRadius: BorderRadius.circular(10), child: SizedBox(width: 44, height: 36, child: Icon(Icons.add_rounded, size: 23, color: VC.sub))),
        ]),
      ),
    ]);
  }
}
