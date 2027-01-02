import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/account_api.dart';
import '../core/accounts.dart';
import '../core/bot_api.dart';
import '../core/chat_keep.dart';
import '../core/config.dart';
import '../core/icon_grid.dart';
import '../core/game_mode.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/nav.dart';
import '../core/nav_hide.dart';
import '../core/packages.dart';
import '../core/pill_nav.dart';
import '../core/remote.dart';
import '../core/smooth_route.dart';
import '../core/native.dart';
import '../core/steady.dart';
import '../core/theme.dart';
import '../core/wa_push.dart';
import '../music/music.dart';
import '../music/music_page.dart';
import '../music/social.dart';
import 'buy_screen.dart';
import 'cmd_page.dart';
import 'downloads_page.dart';
import 'game_page.dart';
import 'steady_page.dart';
import '../core/v2ray_state.dart';
import 'v2ray_page.dart';
import 'support_screen.dart';
import 'telegram_manage.dart';
import 'terms_screen.dart';
import 'tg_account.dart';
import 'tg_tools.dart';
import 'tools_pages.dart';
import 'pro_page.dart';
import 'welcome_page.dart';
import 'whatsapp_manage.dart';

/// The admin switched this app off.
void _notAvailable(BuildContext c, String name) => showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(name),
        content: Text(tr('notAvailableNow')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('done')))],
      ),
    );

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Home: the new messages, the three apps, the song that plays and the newest chats. A tap on an app brings its tools up from below; the same tap again takes
/// them away, a tap on another one changes them.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  // 0 = everything big, 1 = the song and the apps are small and make room
  late final _fold = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  // the white panel with the tools: 0 = below the screen, 1 = up
  late final _rise = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), reverseDuration: const Duration(milliseconds: 260));
  // pulled up by a finger: 0 = under the apps, 1 = two thirds of the page
  late final _tall = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  double _room = 1; // how far it can be pulled, in points
  static const _ease = Cubic(.3, 1, .25, 1);
  String? _up; // the app that is open: 'wa', 'tg', 'dl'
  String _shown = 'wa'; // whose tools are on the panel (they stay there while it goes down)
  int _turn = 0;

  Future<void> _tap(String k) async {
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    const NavBack().dispatch(context); // reading in a tool sends the menu away; Home itself is too short to bring it back
    final turn = ++_turn, was = _up;
    setState(() => _up = was == k ? null : k);
    if (_up == null) {
      _tall.reverse();
      _rise.animateBack(0, duration: const Duration(milliseconds: 420), curve: Curves.easeInCubic);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (mounted && turn == _turn) _fold.reverse();
      return;
    }
    _fold.forward();
    _tall.reverse(); // each tool starts at its own height, with every tile in reach
    if (was != null) {
      await _rise.animateBack(0, duration: const Duration(milliseconds: 240), curve: Curves.easeIn);
      if (!mounted || turn != _turn) return;
    }
    setState(() => _shown = k);
    _rise.forward();
  }

  void _asked() {
    final k = homeOpen.value;
    if (k == null) return;
    homeOpen.value = null;
    if (_up != k) _tap(k);
  }

  Map<String, dynamic>? _st;
  String? _code;
  String? _err;
  bool _busy = false, _agree = false;
  String? _errCode;
  Map<String, dynamic> _errData = const {};
  bool _resetting = false;
  DateTime? _codeEnds; // the pairing code stops working then (3 minutes after it was made)
  Map<String, dynamic>? _check;
  Timer? _checkT;
  final _num = TextEditingController(text: BotApi.I.pendingNumber);
  Timer? _poll;
  Timer? _accT;
  Timer? _liveT; // the numbers on the tiles

  Future<void> _loadPlatforms() async {
    if (Music.here) Social.I.look();
    final acc = AccountApi.I.email;
    if (BotApi.platformCache.isEmpty) {
      PageKeep.get('boxes').then((m) {
        if (!mounted || m == null || BotApi.platformCache.isNotEmpty) return;
        setState(() => BotApi.platformCache = m);
      });
    }
    try {
      final had = jsonEncode(BotApi.platformCache), now = await BotApi.I.platforms();
      if (jsonEncode(now) != had) PageKeep.put('boxes', now, acc: acc);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// Is this box in the phone's package (Pro has all of them)?
  bool _mine(String k) => _pro || AccountApi.I.isPro || BotApi.I.feats.contains(k);

  /// Open for this person: switched on in the admin app and, for somebody without a bot of his own, not full.
  bool _on(String k) {
    if (Remote.I.isOff('bots')) return false;
    final b = BotApi.platformCache[k] as Map?;
    return b?['on'] != false && (b?['full'] != true || (k == 'tg' ? BotApi.I.tgLinked || BotApi.I.tguToken.isNotEmpty : BotApi.I.linked));
  }
  String? _logo(String k) {
    final v = ((BotApi.platformCache[k] as Map?)?['logo'] as num?) ?? 0;
    return v > 0 ? BotApi.I.platformLogoUrl(k, v) : null;
  }

  void _v2ray() { if (mounted) setState(() {}); }

  @override
  void initState() {
    super.initState();
    homeOpen.addListener(_asked);
    V2RayState.on.addListener(_v2ray);
    V2RayState.refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _asked();
      // a code that still waits: straight to it
      if (_up == null && BotApi.I.pendingNumber.isNotEmpty && BotApi.I.linked && _code != null) _tap('wa');
    });
    ChatsPage.count();
    _tgCount();
    chatsNow.addListener(_tgCount);
    Accounts.switched.addListener(_otherAccount);
    _loadPlatforms();
    // the cached account tier can be stale (e.g. the Local Team just changed it from the admin panel)
    AccountApi.I.refreshMe().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
    if (BotApi.I.linked) {
      _refresh();
    } else {
      // no number linked: the phone's own plan still decides the PRO badges
      BotApi.I.refreshDevicePro().then((_) {
        if (mounted) setState(() {});
      });
      if (_num.text.isNotEmpty) _numChanged(_num.text);
    }
    // Pro can be given from the admin app at any moment: look again now and then so the PRO badges react
    _accT = Timer.periodic(const Duration(seconds: 15), (_) {
      if (activeTab.value != 'home') return;
      _loadPlatforms();
      ChatsPage.count();
      _tgCount();
      if (!BotApi.I.linked) {
        BotApi.I.refreshDevicePro().then((_) {
          if (mounted) setState(() {});
        });
      }
      AccountApi.I.refreshMe().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    });
    HomeLive.look();
    _liveT = Timer.periodic(const Duration(seconds: 4), (_) {
      // only while somebody looks at it: not behind a page, not with the app away
      if (activeTab.value != 'home' || !mounted || ModalRoute.of(context)?.isCurrent == false) return;
      if (WidgetsBinding.instance.lifecycleState case AppLifecycleState l when l != AppLifecycleState.resumed) return;
      HomeLive.look();
    });
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (activeTab.value != 'home') return; // hidden tab: no network, no rebuild
      if (BotApi.I.linked && (_code != null || _st == null || _st!['status'] != 'connected')) _refresh();
    });
  }

  /// Another account was put on the screen: nothing of the old one stays here.
  void _otherAccount() {
    if (!mounted) return;
    setState(() {
      _st = null;
      _code = null;
      _codeEnds = null;
      _err = null;
      _errCode = null;
      _check = null;
      _num.text = BotApi.I.linked ? BotApi.I.number : BotApi.I.pendingNumber;
    });
    if (BotApi.I.linked) _refresh();
  }

  /// Telegram's chats are only asked for while Telegram is the chosen app.
  void _tgCount() {
    if (chatsNow.value == 'tg') TgAccountPage.count();
  }

  void _numChanged(String v) {
    _checkT?.cancel();
    _checkT = Timer(const Duration(milliseconds: 600), () async {
      final n = v.replaceAll(RegExp(r'[^0-9]'), '');
      if (n.length < 9) {
        if (mounted) setState(() => _check = null);
        return;
      }
      try {
        final c = await BotApi.I.linkCheck(n);
        if (mounted && _num.text == v) setState(() => _check = c);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    homeOpen.removeListener(_asked);
    V2RayState.on.removeListener(_v2ray);
    chatsNow.removeListener(_tgCount);
    Accounts.switched.removeListener(_otherAccount);
    _fold.dispose();
    _rise.dispose();
    _tall.dispose();
    _checkT?.cancel();
    _poll?.cancel();
    _accT?.cancel();
    _liveT?.cancel();
    _num.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    _loadPlatforms();
    if (!BotApi.I.linked) return;
    try {
      final asked = BotApi.I.token;
      final s = await BotApi.I.status();
      if (BotApi.I.token != asked) return; // cancelled, or another number, while the answer was on its way
      if (s['newToken'] != null) await BotApi.I.saveLogin(BotApi.I.number, s['newToken'].toString());
      if (!mounted) return;
      final st = s['status']?.toString() ?? '';
      // The pairing window (3 min) ended, or the server never kept the half-made link: nothing is linked, so go
      // back to the "add your number" form (number kept) instead of showing "Connecting" for ever.
      if (st == 'expired' || st == 'not_linked') {
        await BotApi.I.clearLogin();
        if (!mounted) return;
        setState(() {
          _st = null;
          _code = null;
          _err = st == 'expired' ? tr('pairExpired') : null;
        });
        return;
      }
      if (s['pro'] is bool) await BotApi.I.setProCached(s['pro'] as bool);
      if (!mounted) return;
      final justLinked = st == 'connected' && _code != null;
      setState(() {
        _st = s;
        _err = null;
        if (st == 'connected') {
          _code = null;
        } else if (st == 'pairing' && s['code'] != null) {
          _code = s['code'].toString(); // app was closed after asking for the code: show it again
          if (_up == null) scheduleMicrotask(() => mounted && _up == null ? _tap('wa') : null);
          _setCodeEnds(s);
        }
      });
      // a number that was linked just now gets its notifications at once, not only when the app is opened the next time
      if (st == 'connected') unawaited(WaPush.I.sync());
      // straight from the code to the bot: a short welcome, then its page
      if (justLinked && !_planEnded && ModalRoute.of(context)?.isCurrent != false) _openPage(const WelcomePage()).then((_) async {
        if (!mounted) return;
        if (_up != 'wa') _tap('wa');
        await showProOnce(context);
        if (mounted) _refresh();
      });
    } on BotError catch (e) {
      if (e.code == 'bad_token') {
        await BotApi.I.clearLogin();
        final rest = BotApi.I.waList;
        if (rest.isNotEmpty) await BotApi.I.switchWa(rest.first.id);
        if (mounted) setState(() => _st = null);
      } else if (mounted) {
        setState(() => _err = e.message);
      }
    }
  }

  bool _editing = false;
  /// A typing mistake in the number: the code stops working and the form is back, with the number in it.
  Future<void> _editNumber() async {
    if (_editing) return;
    setState(() => _editing = true);
    final asked = BotApi.I.token, was = BotApi.I.number;
    try {
      await BotApi.I.cancelPair();
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code != 'bad_token') {
        // linked in the meantime, or no connection: nothing is thrown away
        setState(() => _editing = false);
        _toast(context, e.code == 'linked' ? tx('This number is linked already.') : e.message);
        return _refresh();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _editing = false);
        _toast(context, tr('retry'));
      }
      return;
    }
    if (BotApi.I.token == asked) await BotApi.I.clearLogin();
    if (!mounted) return;
    setState(() {
      _editing = false;
      _st = null;
      _code = null;
      _codeEnds = null;
      _err = null;
      _errCode = null;
      if (was.isNotEmpty) _num.text = was;
    });
    _numChanged(_num.text);
  }

  void _setCodeEnds(Map<String, dynamic> r) {
    final ms = (r['pairLeft'] as num?)?.toInt() ?? (r['expiresIn'] is num ? (r['expiresIn'] as num).toInt() * 1000 : null);
    if (ms == null) return;
    final end = DateTime.now().add(Duration(milliseconds: ms));
    // every answer is a little late: move the clock only when it is really off, so the seconds do not jump
    if (_codeEnds == null || (end.difference(_codeEnds!).inMilliseconds).abs() > 2500) _codeEnds = end;
  }

  Future<void> _link() async {
    final n = BotApi.fixNumber(_num.text);
    if (n.length < 9) return _toast(context, tr('phoneNumber'));
    if (!_agree) return _toast(context, tr('agreeFirst'));
    setState(() {
      _busy = true;
      _err = null;
      _errCode = null;
      _errData = const {};
    });
    await BotApi.I.setPendingNumber(n);
    try {
      final r = await BotApi.I.pair(n);
      if (r['token'] != null) await BotApi.I.saveLogin(n, r['token'].toString());
      if (!mounted) return;
      setState(() {
        _code = r['code']?.toString();
        _codeEnds = null;
        _setCodeEnds(r);
      });
      _refresh();
    } on BotError catch (e) {
      if (!mounted) return;
      if (e.code == 'need_key') {
        _openBuy();
      } else if (e.code == 'need_premium') {
        setState(() => _err = e.message);
        await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuyScreen(premium: true)));
      } else {
        setState(() {
          _err = e.message;
          _errCode = e.code;
          _errData = e.data;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The 3 self-service resets are used up: send the Local Team a ready-made request (phone, old number, wanted number)
  /// and open that chat. The admin resets the limit from the Help chat and a message comes back by itself.
  Future<void> _requestReset() async {
    setState(() => _resetting = true);
    try {
      final p = await SharedPreferences.getInstance();
      final last = p.getInt('resetReqAt') ?? 0;
      String? id;
      // asked a moment ago already: just go back to that chat, do not send it twice
      if (DateTime.now().millisecondsSinceEpoch - last > 10 * 60 * 1000) {
        final old = (_errData['number'] ?? '').toString();
        final want = BotApi.fixNumber(_num.text);
        final text = 'Number change limit reached - please reset it.\n'
            'Phone ID: ${BotApi.I.device}\n'
            '${old.isNotEmpty ? 'Tied to: +$old\n' : ''}'
            '${want.isNotEmpty ? 'Wants to link: +$want\n' : ''}'
            '${AccountApi.I.email.isNotEmpty ? 'Account: ${AccountApi.I.email}\n' : ''}'
            'App v${Config.appVersion}';
        final th = await BotApi.I.newThread('help', 'Help', text, info: 'RESET REQUEST · v${Config.appVersion}', number: old);
        id = th['id'] as String?;
        await p.setInt('resetReqAt', DateTime.now().millisecondsSinceEpoch);
        if (mounted) _toast(context, tx('Request sent to the Local Team.'));
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => id == null ? const HelpChatScreen() : ThreadScreen(threadId: id, helpMode: true)));
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message);
    } catch (_) {
      if (mounted) _toast(context, tr('retry'));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  /// Frees this phone from the old number stuck in [device_used] so a different one can be linked.
  /// Capped on the server (3 uses per day); once that runs out, try tomorrow or ask Help Chat.
  Future<void> _resetDevice() async {
    final left = ((_errData['resetsLeft'] as num?) ?? 0).toInt();
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tr('deviceResetQ')),
        content: Text(tr('deviceResetBody', {'n': '$left'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), style: TextButton.styleFrom(foregroundColor: VC.red), child: Text(tr('unlink'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _resetting = true);
    try {
      await BotApi.I.deviceReset();
      if (!mounted) return;
      setState(() {
        _err = tr('deviceResetDone');
        _errCode = null;
        _errData = const {};
      });
    } on BotError catch (e) {
      if (mounted) {
        setState(() {
          _err = e.code == 'limit' ? tr('deviceResetLimit') : e.message;
          // keep _errCode as 'device_used' with resetsLeft at 0, so the UI switches
          // straight to the Help Center button instead of just losing the error state.
          if (e.code == 'limit') _errData = {..._errData, 'resetsLeft': 0};
        });
      }
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  Future<void> _openBuy() async {
    final on = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuyScreen()));
    if (on == true) await BotApi.I.refreshDevicePro(); // Pro was turned on again: the badges and the bot follow
    if (BotApi.I.linked) _refresh();
    if (mounted) setState(() {});
  }

  /// The plan of the linked number has ended (or the server says a key / plan is needed).
  bool get _planEnded {
    final s = _st;
    if (s == null || !BotApi.I.linked) return false;
    final plan = (s['plan'] as Map?) ?? {};
    // locked = the free trial is over and no plan: the bot stays connected, but WhatsApp needs Pro now
    return !(plan['active'] == true && plan['locked'] != true && s['status'] != 'need_key');
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => ValueListenableBuilder<String>(
          valueListenable: activeTab,
          builder: (_, tab, child) => PopScope(
            // the phone's back button takes the tools away first
            canPop: _up == null || tab != 'home',
            onPopInvokedWithResult: (done, _) {
              if (!done && _up != null && activeTab.value == 'home') _tap(_up!);
            },
            child: child!,
          ),
          child: SafeArea(
            bottom: false,
            child: LayoutBuilder(builder: (context, b) {
              final clock = MediaQuery.viewPaddingOf(Scaffold.maybeOf(context)?.context ?? context).top;
              final h = b.maxHeight, w = b.maxWidth, bottom = PillNav.space(context), keys = MediaQuery.viewInsetsOf(context).bottom > 0;
              final music = Music.here && !Remote.I.isOff('music') && !Social.I.closed.value;
              const head = 66.0, gap = 13.0, tg = 10.0;
              final short = h < 660, apps = _apps();
              // the apps as a field of tiles: three in a row, and a last row that fills the width
              final across = apps.length == 4 ? 2 : math.min(3, apps.length), lines = (apps.length / across).ceil();
              final tile = short ? 74.0 : 86.0, grid = lines * tile + (lines - 1) * tg;
              final hero = short ? 116.0 : 138.0;
              // the song goes up behind the clock; without music the messages stand there
              final least = music ? (h * .405).clamp(short ? 196.0 : 250.0, 336.0) : head + hero;
              final chats = chatsNow.value == 'tg' ? BotApi.I.tguToken.isNotEmpty : BotApi.I.linked;
              final free = h - bottom - least - gap - grid - gap, rows = chats ? ((free - 38) / 68).floor().clamp(0, 5) : 0;
              // what is left over makes the picture of the song bigger
              final big = music ? least + (free - (rows > 0 ? 38 + rows * 68 : 0)).clamp(0.0, h * .13) : least;
              // built once, not for every step of the movement
              final headRow = _head(false), headOver = _head(true), panel = RepaintBoundary(child: _panel(keys ? 16 : bottom)), recent = rows > 0 ? _Recent(rows) : null;
              final top3 = music ? RepaintBoundary(child: SongStage(over: clock)) : _Hero(onLink: () => _tap('wa'));
              return ListenableBuilder(
                listenable: Listenable.merge([_fold, _rise, _tall]),
                builder: (context, _) {
                  final f = _ease.transform(_fold.value), r = _ease.transform(_rise.value);
                  double mix(double a, double z) => a + (z - a) * f;
                  // tools are open: the song goes up and away, the apps stand in one row on top and a small bar with the song is under them
                  final tileH = mix(tile, 78), tilesTop = mix(big + gap, head);
                  // linking needs the whole page (the keyboard comes up)
                  final whole = _shown == 'wa' && !(BotApi.I.linked && _code == null);
                  const high = head + 78 + gap;
                  final low = high + (music && !short ? 70 + gap : 0);
                  _room = math.max(1, low - high);
                  final top = whole ? head : low - _room * _tall.value;
                  final away = (1 - f * 1.8).clamp(0.0, 1.0), one = (w - 40 - tg * (apps.length - 1)) / apps.length;
                  // where a tile is: in the field, in the row, or on its way
                  Rect at(int i) {
                    final line = i ~/ across, n = math.min(across, apps.length - line * across), wide = (w - 40 - tg * (n - 1)) / n;
                    return Rect.fromLTWH(mix(20 + (i % across) * (wide + tg), 20 + i * (one + tg)), tilesTop + mix(line * (tile + tg), 0), mix(wide, one), tileH);
                  }

                  // every part has a name (key): a part goes away when the keyboard comes up, and without names the panel was then
                  // built again from nothing: the box for the number lost the keyboard at once
                  return Stack(clipBehavior: Clip.none, children: [
                    if (away > 0) Positioned(key: const ValueKey('hero'), left: music ? 0 : 20, right: music ? 0 : 20, top: (music ? -clock : head) - 50 * f, height: music ? big + clock : hero, child: Opacity(opacity: away, child: top3)),
                    Positioned(key: const ValueKey('head'), left: 20, right: 20, top: 0, height: head, child: IgnorePointer(child: music ? Stack(fit: StackFit.expand, children: [Opacity(opacity: 1 - away, child: headRow), if (away > 0) Opacity(opacity: away, child: headOver)]) : headRow)),
                    if (music && !short && f > .3) Positioned(key: const ValueKey('song'), left: 20, right: 20, top: high + 40 * (1 - f), height: 70, child: Opacity(opacity: ((f - .3) / .7).clamp(0.0, 1.0), child: const NowCard(fold: 1))),
                    if (recent != null && away > 0) Positioned(key: const ValueKey('recent'), left: 20, right: 20, top: big + gap + grid + gap + 30 * f, height: 38.0 + rows * 68, child: Opacity(opacity: away, child: recent)),
                    for (final (i, x) in apps.indexed)
                      Positioned.fromRect(
                        key: ValueKey(x.key),
                        rect: at(i),
                        child: _AppTile(x, on: _up == x.key, dim: _up != null && _up != x.key, small: f > .5, onTap: () => _tapApp(x)),
                      ),
                    if (r > 0.001)
                      Positioned(
                        key: const ValueKey('panel'),
                        left: 8,
                        right: 8,
                        top: top,
                        bottom: keys ? 8 : 8 + MediaQuery.viewPaddingOf(context).bottom * .4,
                        child: Transform.translate(offset: Offset(0, (1 - r) * (h - top + 60)), child: panel),
                      ),
                  ]);
                },
              );
            }),
          ),
        ),
      );

  /// [over]: it stands on the cover of the song.
  Widget _head(bool over) => Align(alignment: Alignment.centerLeft, child: Text(Config.appName, style: TextStyle(fontSize: over ? 33 : 36, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -1.2, color: over ? Colors.white : VC.text, shadows: over ? const [Shadow(color: Color(0x66000000), blurRadius: 14)] : null)));

  List<_App> _apps() => [
        _App('wa', 'WhatsApp', Icons.chat_rounded, logo: _logo('wa'), off: !_on('wa'), count: ChatsPage.unread),
        _App('tg', 'Telegram', Icons.send_rounded, logo: _logo('tg'), off: !_on('tg'), count: TgAccountPage.unread),
        _App('dl', tx('Downloads'), Icons.download_rounded),
        if (Steady.here) _App('net', 'SteadyNet', Icons.network_check_rounded, live: HomeLive.ping),
        if (GameMode.here) _App('game', tx('Game'), Icons.sports_esports_rounded, live: HomeLive.heat),
        if (!isIos && V2RayState.on.value) const _App('v2ray', 'V2Ray', Icons.vpn_lock_rounded),
      ];

  void _tapApp(_App x) {
    if (x.off) {
      _notAvailable(context, x.name);
    } else if (x.key == 'net') {
      Navigator.of(context).push(smoothRoute(const SteadyPage()));
    } else if (x.key == 'game') {
      Navigator.of(context).push(smoothRoute(const GamePage()));
    } else if (x.key == 'v2ray') {
      Navigator.of(context).push(smoothRoute(const V2RayPage()));
    } else {
      _tap(x.key);
    }
  }

  // ---- the panel ----
  Widget _panel(double bottom) {
    final linked = BotApi.I.linked && _code == null, st = (_st?['status'] ?? '').toString();
    final (String title, bool? on) = switch (_shown) {
      'wa' => (linked ? 'WhatsApp' : tr('linkTitle'), linked && _st != null ? st == 'connected' : null),
      'tg' => ('Telegram', BotApi.I.tgLinked ? true : null),
      'dl' => (tx('Downloads'), null),
      _ => ('', null),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(42), boxShadow: [BoxShadow(color: Colors.black.withAlpha(VC.dark ? 90 : 36), blurRadius: 40, offset: const Offset(0, -6))]),
      child: Material(
        type: MaterialType.transparency,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(42),
          child: Column(children: [
            // the line on top: pull it up for more room; a tap or a pull down closes it
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _up == null ? null : _tap(_up!),
              onVerticalDragUpdate: (d) => _tall.value -= d.delta.dy / _room,
              onVerticalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v > 150 && _tall.value < .25 && _up != null) {
                  _tap(_up!);
                } else {
                  v < -150 || (v <= 150 && _tall.value > .5) ? _tall.forward() : _tall.reverse();
                }
              },
              child: Column(children: [
                Container(width: 40, height: 5, margin: const EdgeInsets.only(top: 10, bottom: 12), decoration: BoxDecoration(color: VC.text.withAlpha(34), borderRadius: BorderRadius.circular(3))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                  child: Row(children: [
                    Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text))),
                    if (on != null) ...[
                      Container(width: 9, height: 9, decoration: BoxDecoration(color: on ? const Color(0xFF25C04F) : VC.chevron, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text(on ? tx('Online') : tx('Offline'), style: TextStyle(fontSize: 16, color: VC.sub)),
                    ],
                  ]),
                ),
              ]),
            ),
            Expanded(
              // reading further down makes room by itself; pulling at the top gives it back
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.axis != Axis.vertical) return false;
                  if (n is ScrollUpdateNotification && n.dragDetails != null && (n.scrollDelta ?? 0) > 0 && _tall.value == 0) _tall.forward();
                  if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0 && _tall.value == 1) _tall.reverse();
                  return false;
                },
              child: SingleChildScrollView(
                key: ValueKey(_shown),
                padding: EdgeInsets.fromLTRB(12, 6, 12, bottom + 6),
                child: switch (_shown) { 'wa' => _wa(), 'tg' => _tg(), _ => const DownloadsPanel() },
              ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pad(List<Widget> l) => Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: l));

  Widget _wa() {
    if (!BotApi.I.linked) return _pad(_linkView());
    if (_code != null && _st?['status'] != 'connected') return _pad(_codeView());
    if (_planEnded) {
      return _pad([
        const SizedBox(height: 10),
        Text(tr('planEnded'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(tr('planEndedSub'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 16)),
        BigButton(tr('reactivatePro'), _openBuy),
        TextButton(onPressed: _linkCard, child: Text('+${BotApi.I.number}')),
      ]);
    }
    return ToolsGrid(lead: [
      ToolIcon(tx('Link'), Icons.phonelink_rounded, const Color(0xFF22B84A), _linkCard),
      ToolIcon(tx('Automatic'), Icons.tune_rounded, const Color(0xFF7C808C), () => _openPage(const WhatsAppManagePage())),
      ToolIcon('.Cmd', Icons.terminal_rounded, const Color(0xFF111114), () => _openPage(const CmdPage())),
      // what Pro adds is told to free accounts only
      if (!_pro && !hasPro) ToolIcon('Pro', Icons.workspace_premium_rounded, const Color(0xFFE08A00), () => openPro(context).then((ok) => ok && mounted ? _refresh() : null)),
    ]);
  }

  /// Link, when a number is linked: which one, and how to take it off.
  void _linkCard() => cardSheet<void>(context, (c) {
        final up = (_st?['uptime'] ?? '').toString(), on = _st?['status'] == 'connected';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: AppIcon(Icons.chat_rounded, const Color(0xFF22B84A), size: 76)),
          const SizedBox(height: 14),
          SheetTitle('+${BotApi.I.number}'),
          const SizedBox(height: 4),
          Text(on ? '${tx('Online')}${up.isEmpty ? '' : ' · $up'}' : tx('Offline'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: VC.sub)),
          const SizedBox(height: 10),
          BigButton(tr('unlink'), () async {
            Navigator.of(c).pop();
            if (await unlinkWhatsApp(context) && mounted) {
              ChatsPage.unread.value = 0;
              setState(() => _st = null);
            }
          }, soft: true),
        ]);
      });

  Widget _tg() {
    void go(Widget w) => openIfAllowed(context, 'tg', () => _openPage(w));
    final locked = !_mine('tg');
    return IconGrid([
      ToolIcon(tx('Chats'), Icons.chat_bubble_rounded, const Color(0xFF1F95E8), () => chatsApp.value = 'tg'),
      if (!BotApi.I.tgLinked)
        ToolIcon(tx('Bot'), Icons.smart_toy_rounded, const Color(0xFF22B84A), () => go(const TelegramManagePage()), locked: locked)
      else ...[
        ToolIcon(tx('Automatic'), Icons.tune_rounded, const Color(0xFF7C808C), () => go(const TelegramManagePage())),
        ToolIcon('/Cmd', Icons.terminal_rounded, const Color(0xFF111114), () => go(const TelegramManagePage(commands: true))),
      ],
      // the tools of the own account: a package first, then the login (it is on the Chats page)
      ...tgToolIcons((w) => openIfAllowed(context, 'tg', () => BotApi.I.tguToken.isEmpty ? chatsApp.value = 'tg' : _openPage(w)), locked: !_mine('tg')),
    ]);
  }

  /// Pro belongs to the account: it stays on when a number is unlinked.
  /// While the first answer is loading, the last known answer is used so the badges do not flash.
  bool get _pro => (BotApi.I.linked && _st?['pro'] is bool) ? _st!['pro'] as bool : BotApi.I.proCached;

  List<Widget> _linkView() {
    final trial = _check?['trial'] == true;
    final blocked = _errCode == 'disabled' || _errCode == 'banned' || _check?['banned'] == true || _check?['disabled'] == true;
    final deviceUsed = _errCode == 'device_used';
    final resetsLeft = ((_errData['resetsLeft'] as num?) ?? 0).toInt();
    return [
      if (trial)
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(20)),
            child: Text(tr('freeBadge', {'d': '${((_check?['trialHours'] as num?) ?? 48) ~/ 24}'}), style: TextStyle(color: VC.green, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ),
              TextField(
                controller: _num,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: VC.text),
                keyboardType: TextInputType.phone,
                onChanged: _numChanged,
                decoration: InputDecoration(
                  hintText: '94771234567',
                  hintStyle: TextStyle(color: VC.chevron),
                  filled: true,
                  fillColor: VC.soft,
                  contentPadding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () => setState(() => _agree = !_agree),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Checkbox(value: _agree, activeColor: VC.green, onChanged: (v) => setState(() => _agree = v ?? false)),
                    Expanded(child: Text(tr('agreeTerms'), style: const TextStyle(fontSize: 14))),
                  ]),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TermsScreen())),
                  icon: const Icon(Icons.description_outlined, size: 16),
                  label: Text(termsLinkText(), style: const TextStyle(fontSize: 12.5, decoration: TextDecoration.underline)),
                ),
              ),
              if (_err != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.error_outline_rounded, color: VC.red, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5))),
                    ]),
                    if (blocked) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpChatScreen())),
                          icon: const Icon(Icons.support_agent_rounded, size: 18),
                          label: Text(tr('getSupport')),
                        ),
                      ),
                    ],
                    if (deviceUsed) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: resetsLeft > 0
                            ? OutlinedButton.icon(
                                onPressed: _resetting ? null : _resetDevice,
                                icon: _resetting
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.restart_alt_rounded, size: 18),
                                label: Text(tr('deviceResetBtn', {'n': '$resetsLeft'})),
                              )
                            : FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: VC.green),
                                onPressed: _resetting ? null : _requestReset,
                                icon: _resetting
                                    ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: VC.on))
                                    : const Icon(Icons.send_rounded, size: 18),
                                label: Text(tx('Request a reset from the Local Team')),
                              ),
                      ),
                    ],
                  ]),
                ),
              GreenButton(trial ? '🎁 ${tr('startTrial', {'d': '${((_check?['trialHours'] as num?) ?? 48) ~/ 24}'})}' : tr('linkBtn'),
                  busy: _busy, onPressed: _link),
    ];
  }

  /// The code as big letters. A tap copies it and opens WhatsApp.
  List<Widget> _codeView() => [
        const SizedBox(height: 8),
        Text(tr('codeSteps'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.35, color: VC.sub)),
        const SizedBox(height: 20),
        Semantics(
          label: _code,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: _copyCode,
            child: FittedBox(
              child: Row(children: [
                for (final (i, c) in _code!.split('').indexed)
                  c == '-'
                      ? const SizedBox(width: 14)
                      : TweenAnimationBuilder<double>(
                          key: ValueKey('$_code$i'),
                          tween: Tween(begin: 0, end: 1),
                          duration: Duration(milliseconds: 350 + i * 60),
                          curve: Curves.easeOutBack,
                          builder: (_, v, w) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: w)),
                          child: Container(width: 40, height: 58, margin: const EdgeInsets.symmetric(horizontal: 3), alignment: Alignment.center, decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(14)), child: Text(c, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 29, fontWeight: FontWeight.w700, color: VC.text))),
                        ),
              ]),
            ),
          ),
        ),
        if (_codeEnds != null) ...[const SizedBox(height: 22), PairCountdown(ends: _codeEnds!, onEnd: _refresh)],
        const SizedBox(height: 8),
        BigButton(tx('Copy the code'), _copyCode),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('+${BotApi.I.number}', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: VC.text)),
          TextButton(
            onPressed: _editing ? null : _editNumber,
            child: _editing ? SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: VC.green)) : Text(tx('Edit')),
          ),
        ]),
      ];

  void _copyCode() {
    Clipboard.setData(ClipboardData(text: _code!.replaceAll('-', '')));
    HapticFeedback.selectionClick();
    _toast(context, tr('copied'));
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.of(context).push(smoothRoute(page));
    // the bot may have been unlinked inside the page
    if (mounted) _refresh();
  }
}

class _App {
  final String key, name;
  final IconData icon;
  final String? logo; // the admin's own picture instead of the icon
  final bool off;
  final ValueNotifier<int>? count;
  final ValueNotifier<String>? live; // a small line under the name that changes by itself
  const _App(this.key, this.name, this.icon, {this.logo, this.off = false, this.count, this.live});
}

/// What changes by itself on the tiles while Home is on the screen: the ping of the line, and the heat of the phone.
class HomeLive {
  HomeLive._();
  static final ping = ValueNotifier<String>(''), heat = ValueNotifier<String>('');
  static int _n = 0;
  static bool _busy = false;

  static Future<void> look() async {
    if (_busy) return;
    _busy = true;
    try {
      if (Steady.here) {
        final v = await Steady.view();
        var ms = v['on'] == true ? (v['ping'] as num?)?.toInt() ?? -1 : -1;
        if (ms < 0 && !isIos) ms = await GameMode.ping(); // SteadyNet is off: measured once here
        ping.value = ms >= 0 ? '$ms ms' : isIos && v['on'] != true ? '' : '- ms';
      }
      if (GameMode.here && _n++ % 5 == 0) {
        final t = ((await GameMode.view())['temp'] as num?)?.round() ?? 0;
        heat.value = t > 0 ? '$t°' : '';
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }
}

/// One app on Home: the icon above the name. The open one is pearl.
class _AppTile extends StatefulWidget {
  final _App x;
  final bool on, dim, small; // small: all in one row
  final VoidCallback onTap;
  const _AppTile(this.x, {required this.on, required this.dim, this.small = false, required this.onTap});
  @override
  State<_AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<_AppTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final x = widget.x, on = widget.on, ink = on ? VC.on : VC.text;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? .95 : 1,
          duration: const Duration(milliseconds: 180),
          child: AnimatedOpacity(
            opacity: x.off ? .5 : widget.dim ? .72 : 1,
            duration: const Duration(milliseconds: 400),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: on ? VC.fill : VC.dark ? const [Color(0xFF272728), Color(0xFF232324)] : const [Colors.white, Colors.white]),
                boxShadow: VC.dark ? null : const [BoxShadow(color: Color(0x12594629), blurRadius: 16, offset: Offset(0, 6))],
              ),
              child: Stack(fit: StackFit.expand, children: [
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  x.logo == null
                      ? Icon(x.icon, size: 28, color: on ? VC.on : VC.icon)
                      : ClipOval(child: LogoPic(x.logo!, size: 30, icon: Icon(x.icon, size: 28, color: on ? VC.on : VC.icon))),
                  const SizedBox(height: 7),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: widget.small ? 5 : 8),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(x.name, maxLines: 1, style: TextStyle(fontSize: widget.small ? 11.5 : 15, height: 1.2, fontWeight: FontWeight.w600, color: ink))),
                  ),
                  if (x.live != null && !widget.small)
                    ValueListenableBuilder<String>(
                      valueListenable: x.live!,
                      builder: (_, t, __) => t.isEmpty
                          ? const SizedBox()
                          : Row(mainAxisSize: MainAxisSize.min, children: [
                              if (x.key == 'net') Padding(padding: const EdgeInsets.only(right: 5), child: _Blink(good: (int.tryParse(t.split(' ').first) ?? 999) < 150)),
                              Text(t, maxLines: 1, style: TextStyle(fontSize: 12.5, height: 1.25, fontFeatures: const [FontFeature.tabularFigures()], color: VC.sub)),
                            ]),
                    ),
                ]),
                if (x.off)
                  Positioned(right: 12, top: 11, child: Icon(Icons.lock_rounded, size: 17, color: VC.sub))
                else if (x.count != null && !on)
                  Positioned(right: 11, top: 10, child: ValueListenableBuilder<int>(valueListenable: x.count!, builder: (_, n, __) => n == 0 ? const SizedBox() : CountDot(n, size: 21))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small light that breathes beside a number that is measured now.
class _Blink extends StatefulWidget {
  final bool good;
  const _Blink({required this.good});
  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _c.value = 1 : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: Tween(begin: .35, end: 1.0).animate(_c), child: Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.good ? const Color(0xFF63C77F) : const Color(0xFFE0A15F))));
}

/// The pearl card on top: how many new messages there are and from whom.
class _Hero extends StatelessWidget {
  final VoidCallback onLink;
  const _Hero({required this.onLink});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([ChatsPage.fresh, ChatsPage.unread, TgAccountPage.list, chatsNow]),
        builder: (context, _) {
          final tg = chatsNow.value == 'tg'; // the app that is chosen on Chats
          final linked = tg ? BotApi.I.tguToken.isNotEmpty : BotApi.I.linked, n = !linked ? 0 : tg ? TgAccountPage.unread.value : ChatsPage.unread.value;
          final from = [for (final m in tg ? TgAccountPage.list.value : ChatsPage.lastList ?? const <Map>[]) if (((m['unread'] as num?) ?? 0) > 0) m].take(3).toList();
          return MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1,
            child: GestureDetector(
              onTap: () => tg ? chatsApp.value = 'tg' : linked ? chatsApp.value = 'wa' : onLink(),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(34),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card),
                  boxShadow: [BoxShadow(color: Look.card.last.withAlpha(VC.dark ? 26 : 70), blurRadius: 24, offset: const Offset(0, 10))],
                ),
                child: Stack(children: [
                  Positioned(right: -70, top: -110, child: Container(width: 250, height: 250, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x47FFFFFF)))),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 14, 18, 16),
                      child: Row(children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              if (n > 0) ...[
                                Text(n > 999 ? '999+' : '$n', style: const TextStyle(fontSize: 58, height: 1.05, letterSpacing: -2.5, fontWeight: FontWeight.w700, color: VC.onCard)),
                                Text(tx(n == 1 ? 'new message' : 'new messages'), style: const TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600, color: VC.onCard)),
                              ] else ...[
                                Text(linked ? tx('All read') : tg ? 'Telegram' : 'WhatsApp', style: const TextStyle(fontSize: 28, height: 1.2, letterSpacing: -.8, fontWeight: FontWeight.w700, color: VC.onCard)),
                                Text(linked ? tx('No new messages') : tr('linkTitle'), style: const TextStyle(fontSize: 15.5, height: 1.3, fontWeight: FontWeight.w500, color: VC.onCardSub)),
                              ],
                            ]),
                          ),
                        ),
                        const SizedBox(width: 12),
                        LayoutBuilder(builder: (context, b) => Column(mainAxisAlignment: from.isEmpty || b.maxHeight < 92 ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          if (from.isNotEmpty && b.maxHeight >= 92) // a small phone has no room for the faces
                            SizedBox(
                              width: 44.0 + (from.length - 1) * 30,
                              height: 44,
                              child: Stack(children: [
                                for (final (i, m) in from.indexed) Positioned(left: i * 30.0, child: Container(padding: const EdgeInsets.all(2.5), decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE6D6BA)), child: tg ? TgAccountPage.face(m, 39) : ChatsPage.face(m, 39))),
                              ]),
                            ),
                          Container(
                            height: 42,
                            padding: const EdgeInsets.only(left: 18, right: 11),
                            decoration: BoxDecoration(color: VC.onCard, borderRadius: BorderRadius.circular(21)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(linked ? tx('Open') : tx('Link'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFFF5EADA))),
                              const SizedBox(width: 3),
                              const Icon(Icons.chevron_right_rounded, size: 21, color: Color(0xFFF5EADA)),
                            ]),
                          ),
                        ])),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      );
}

/// The newest chats, as many as there is room for.
class _Recent extends StatelessWidget {
  final int rows;
  const _Recent(this.rows);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([ChatsPage.fresh, TgAccountPage.list, chatsNow]),
        builder: (context, _) {
          final tg = chatsNow.value == 'tg';
          final l = tg ? TgAccountPage.list.value.take(rows).toList() : BotApi.I.linked ? (ChatsPage.lastList ?? const <Map>[]).take(rows).toList() : const <Map>[];
          if (l.isEmpty) return const SizedBox.shrink();
          return MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 38, child: Align(alignment: Alignment.centerLeft, child: Text(tx('Recent'), style: TextStyle(fontSize: 18.5, height: 1.2, fontWeight: FontWeight.w600, letterSpacing: -.3, color: VC.text)))),
              for (final m in l)
                SizedBox(
                  height: 68,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => tg ? TgAccountPage.chat(m) : ChatPage(jid: m['jid'].toString(), name: m['name'].toString()))).then((_) => tg ? TgAccountPage.count() : ChatsPage.count()),
                    child: Row(children: [
                      tg ? TgAccountPage.face(m, 50) : ChatsPage.face(m, 50),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text((tg ? m['title'] : m['name']).toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, height: 1.25, fontWeight: FontWeight.w600, color: VC.text)),
                          Text((m['last'] ?? '').toString().replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.35, color: VC.sub)),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(ChatsPage.ago(context, m), style: TextStyle(fontSize: 12.5, color: VC.sub)),
                        if (((m['unread'] as num?) ?? 0) > 0) Padding(padding: const EdgeInsets.only(top: 5), child: CountDot(((m['unread'] as num?) ?? 0).toInt(), size: 21)),
                      ]),
                    ]),
                  ),
                ),
            ]),
          );
        },
      );
}

/// How long the pairing code still works: "Code expires in 2:41" and a bar that gets shorter. [onEnd] runs once at 0:00.
class PairCountdown extends StatefulWidget {
  final DateTime ends;
  final VoidCallback onEnd;
  const PairCountdown({super.key, required this.ends, required this.onEnd});
  @override
  State<PairCountdown> createState() => _PairCountdownState();
}

class _PairCountdownState extends State<PairCountdown> {
  Timer? _t;
  bool _told = false;

  int get _left => widget.ends.difference(DateTime.now()).inMilliseconds.clamp(0, 180000);

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_left > 0) {
        _told = false;
      } else if (!_told) {
        _told = true;
        widget.onEnd();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ms = _left, s = (ms / 1000).ceil();
    final color = s <= 30 ? VC.red : VC.green;
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.timer_outlined, size: 18, color: color),
        const SizedBox(width: 6),
        Text(s == 0 ? tx('The code has expired') : tx('Code expires in {t}', {'t': '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'}),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: ms / 180000, minHeight: 6, color: color, backgroundColor: VC.soft),
      ),
    ]);
  }
}
