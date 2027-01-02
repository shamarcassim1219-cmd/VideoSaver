import 'dart:async';
import '../core/steady.dart';
import '../core/wake.dart';
import '../core/christmas.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';

import 'share_image_sheet.dart';

import '../core/ads.dart';
import '../core/app_update.dart';
import '../core/game_mode.dart';
import '../core/lang.dart';
import '../music/music.dart';
import '../music/music_page.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/note_ask.dart';
import '../core/nav.dart';
import '../core/nav_hide.dart';
import '../core/pill_nav.dart';
import '../core/remote.dart';
import '../core/wa_push.dart';
import '../music/social.dart';
import 'blocked_screen.dart';
import 'drop_gift.dart';
import 'poll_sheet.dart';
import 'gift_claim.dart';
import 'login_ask.dart';
import 'notify_page.dart';
import 'present_screen.dart';
import 'promo_code_screen.dart';
import 'chats_tab.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'game_page.dart';
import 'pro_page.dart';
import 'steady_page.dart';
import '../core/v2ray_state.dart';
import 'v2ray_page.dart';
import 'support_screen.dart';
import 'tg_account.dart';
import 'tools_pages.dart';
import 'wallet_screen.dart';
import 'whats_new.dart';

/// The app: Home, Chats, Settings. Music is a place of its own: the menu goes away and comes back with the way back. Follows the admin's switches (app stop, ban, parts turned off) while open.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _tab = 0;
  // tabs are built the first time they are opened (not all four at start-up), then kept alive
  final Set<int> _visited = {0};

  // smooth tab change: the new tab fades in and slides a little from the side it is on (see build)
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);
  int _dir = 1;

  void _go(int i) {
    _low.value = false;
    final changed = i != _tab;
    if (changed) _dir = i > _tab ? 1 : -1;
    setState(() {
      _tab = i;
      _visited.add(i);
    });
    activeTab.value = _tabKey();
    if (changed) _anim.forward(from: 0);
    if (changed && i == 0) _offer();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Remote.I.addListener(_onRemote);
    tabRequest.addListener(_onTab);
    chatsApp.addListener(_onChats);
    SharedPreferences.getInstance().then((p) => chatsNow.value = p.getString('chatsApp') ?? 'wa');
    musicAsk.addListener(_music);
    Remote.I.startPolling();
    activeTab.value = _tabKey();
    Ads.I.sync();
    WaPush.I.sync();
    Steady.tellPro();
    Steady.listen();
    V2RayState.refresh();
    BotApi.I.plan_.addListener(Steady.tellPro);
    // A new version is asked about on the home page (_offer), at most every 30 minutes. A forced (admin "must update now") block still
    // shows on its own in Gate/_onRemote via BlockedScreen, regardless of this.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      LoginAsks.I.start(Navigator.of(context));
      appUpdater.probe(force: true);
      // used before this start = the app was updated, not newly installed (_joinInvite sets it on the first start)
      final updated = (await SharedPreferences.getInstance()).getBool('inviteChecked') ?? false;
      if (mounted) await askPromoCodeIfNew(context); // a new account: "do you have a promo code?", once
      await _handleRoute();
      await _handleShare();
      _joinInvite();
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) PollAsk.later = await showWhatsNew(context, updated: updated) || !updated;
      if (mounted) await NoteAsk.check(() => context, () => mounted, fresh: !updated); // a message from Shamar
      // December Season Offer card (December only, nothing is given before the tap)
      await Future.delayed(const Duration(milliseconds: 1200));
      if (mounted) await showGiftIfAvailable(context);
      if (mounted) await DropGift.I.check(() => context, () => mounted); // free days on a special day
      if (mounted) await showPresentIfAvailable(context); // a new phone's promo code
      if (mounted) await askAwake(context);
      if (mounted) await PollAsk.check(() => context, () => mounted); // what should come next?
      PollAsk.later = false;
      _offers = true;
      _offer();
    });
    // a slow net, or a message of the start that went wrong, never holds the update back
    Future.delayed(const Duration(seconds: 15), () {
      if (!mounted || _offers) return;
      _offers = true;
      _offer();
    });
    _offerT = Timer.periodic(const Duration(minutes: 1), (_) {
      _offer();
      if (_offers && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) DropGift.I.again(() => context, () => mounted);
    });
  }

  Timer? _offerT;
  bool _offers = false; // not before the messages of a start are over

  /// A new version: asked on the home page only, again 30 minutes after "Later".
  void _offer({Duration every = const Duration(minutes: 3)}) {
    if (!mounted || !_offers || _tab != 0 || appBlocked || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    appUpdater.probe(every: every).then((_) {
      if (mounted && _tab == 0) appUpdater.offer(context);
    });
  }

  /// A notification tap tells us where to go (see PushService.kt / DownloadNotifier.kt): the extra "route"
  /// is read once here, on a fresh start and again every time the app comes back to the front.
  Future<void> _handleRoute() async {
    String? r;
    try {
      r = await const MethodChannel('ms/update').invokeMethod<String>('pendingRoute');
    } catch (_) {}
    if (r == null || r.isEmpty || !mounted) return;
    if (r == 'update') {
      appUpdater.check(context, force: true);
      return;
    }
    // back to the main screen first, so the target is what the person sees
    Navigator.of(context).popUntil((x) => x.isFirst);
    if (r == 'zen' || r.startsWith('zen:')) {
      // messages and people are in Zane Music now
      if (Music.here && !Remote.I.isOff('music')) {
        if (r.startsWith('zen:u:')) {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => PersonLink(r!.substring(6))));
        } else {
          _music(tab: 3, open: r.startsWith('zen:chat:') ? r.substring(4) : '');
        }
      }
    } else if (r == 'chats' || r.startsWith('wa:chat:')) {
      if (!BotApi.I.linked && BotApi.I.waList.isEmpty) return;
      chatsApp.value = 'wa';
      tabRequest.value = 'chats';
      if (r.length > 8) {
        // "number|chat": a notification of another account brings that one to the screen
        var jid = r.substring(8);
        final cut = jid.indexOf('|');
        if (cut >= 0) {
          await BotApi.I.switchWa(jid.substring(0, cut));
          jid = jid.substring(cut + 1);
          if (!mounted) return;
        }
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatPage(jid: jid, name: ChatsPage.nameOf(jid))));
      }
    } else if (r == 'note') {
      NoteAsk.check(() => context, () => mounted, tapped: true).ignore();
    } else if (r == 'tg') {
      chatsApp.value = 'tg';
    } else if (r == 'steady') {
      if (Steady.here) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SteadyPage()));
    } else if (r == 'pro') {
      openPro(context);
    } else if (r == 'game' || r == 'game:access') {
      if (GameMode.here) Navigator.of(context).push(MaterialPageRoute(builder: (_) => GamePage(access: r == 'game:access')));
    } else if (r == 'v2ray') {
      if (!isIos && V2RayState.on.value) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const V2RayPage()));
    } else if (r == 'music') {
      if (Music.here && !Remote.I.isOff('music')) _music();
    } else if (r == 'support') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpChatScreen()));
    } else if (r == 'wallet') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WalletScreen()));
    } else if (const ['home', 'downloads', 'bots', 'settings'].contains(r)) {
      if (r == 'downloads') homeOpen.value = 'dl';
      tabRequest.value = r == 'settings' ? r : 'home';
    }
  }

  /// A link or photo shared to Zanebot from another app (Android share sheet).
  Future<void> _handleShare() async {
    Map<String, String>? sh;
    try {
      sh = await const MethodChannel('ms/update').invokeMapMethod<String, String>('pendingShare');
    } catch (_) {}
    if (sh == null || !mounted) return;
    final kind = sh['kind'] ?? '', value = sh['value'] ?? '';
    Navigator.of(context).popUntil((x) => x.isFirst);
    if (kind == 'image') {
      await showShareImageSheet(context, value);
    }
  }

  /// First start: opened from a friend's invite link? (the link page copies ZANEBOT-INVITE:<code>)
  Future<void> _joinInvite() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('inviteChecked') ?? false) return;
    await Future.delayed(const Duration(milliseconds: 500));
    var code = '';
    try {
      final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      code = RegExp(r'ZANEBOT-INVITE:([A-Z0-9]{6})').firstMatch(t)?.group(1) ?? '';
      if (code.isNotEmpty) await Clipboard.setData(const ClipboardData(text: ''));
    } catch (_) {}
    try {
      await BotApi.I.inviteJoin(code);
      await p.setBool('inviteChecked', true);
    } catch (_) {}
  }

  static const _keys = ['home', 'chats', 'settings'];

  /// Which tab is showing.
  String _tabKey() => _keys[_tab];

  void _onTab() {
    final want = tabRequest.value;
    if (want == null) return;
    tabRequest.value = null;
    final i = _keys.indexOf(want == 'bots' ? 'home' : want);
    if (i >= 0 && mounted) _go(i);
  }

  void _onChats() {
    if (chatsApp.value != null && mounted) _go(1);
  }

  bool _away = false; // Music is open: the menu is down
  final _low = ValueNotifier(false); // down a page: the menu is away until the finger goes up

  Future<void> _music({int tab = 0, String open = ''}) async {
    if (_away) return;
    setState(() => _away = true);
    await Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 520),
      reverseTransitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, __, ___) => Backdrop(child: MusicPageHome(tab: tab, open: open)),
      transitionsBuilder: (_, a, __, c) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: c),
    ));
    if (mounted) setState(() => _away = false);
  }

  /// The admin changed something: obey at once.
  Future<void> _onRemote() async {
    final r = Remote.I;
    if (r.banned) return blockApp(BlockKind.banned);
    if (r.stop) return appBlocked ? null : blockApp(BlockKind.stopped, message: r.stopMsg);
    if (r.minVersion > 0 && await Native.versionCode() < r.minVersion) return blockApp(BlockKind.update);
    Ads.I.sync();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Wake.now();
      V2RayState.refresh();
      Remote.I.refresh();
      Remote.I.startPolling();
      LoginAsks.I.start(Navigator.of(context));
      // back in the app: a version that came out meanwhile is asked about now
      _offers && _tab == 0 ? _offer(every: const Duration(seconds: 30)) : appUpdater.probe(every: const Duration(seconds: 30)).ignore();
      WaPush.I.sync();
      _handleRoute().then((_) => _handleShare()).then((_) => mounted ? NoteAsk.check(() => context, () => mounted) : null).then((_) => mounted ? DropGift.I.check(() => context, () => mounted) : null).then((_) => mounted ? PollAsk.check(() => context, () => mounted) : null);
    } else if (s == AppLifecycleState.paused) {
      LoginAsks.I.stop();
      Remote.I.stopPolling();
    }
  }

  @override
  void dispose() {
    _offerT?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    Remote.I.removeListener(_onRemote);
    BotApi.I.plan_.removeListener(Steady.tellPro);
    tabRequest.removeListener(_onTab);
    chatsApp.removeListener(_onChats);
    musicAsk.removeListener(_music);
    LoginAsks.I.stop();
    Remote.I.stopPolling();
    _anim.dispose();
    _low.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LangBuilder(builder: (context) {
        if (!snowFewer.value) WidgetsBinding.instance.addPostFrameCallback((_) => snowFewer.value = true); // quiet pages: a few flakes are enough
        const pages = [HomeScreen(), ChatsTab(), SettingsScreen()];
        final keys = MediaQuery.viewInsetsOf(context).bottom > 0; // the keyboard is up: the menu would lie on the text
        return PopScope(
          canPop: _tab == 0,
          onPopInvokedWithResult: (done, _) {
            if (!done && _tab != 0) _go(0);
          },
          child: Backdrop(
            child: Scaffold(
              body: Stack(children: [
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _anim,
                    child: NavWatch(low: _low, child: IndexedStack(index: _tab, sizing: StackFit.expand, children: [
                      for (var n = 0; n < pages.length; n++) _visited.contains(n) || n == _tab ? TickerMode(enabled: n == _tab, child: RepaintBoundary(child: pages[n])) : const SizedBox.shrink(),
                    ])),
                    builder: (context, child) {
                      final t = Curves.easeOutCubic.transform(_anim.value);
                      if (t >= 1) return child!; // finished: no extra layers at all
                      return Opacity(
                        opacity: t,
                        child: Transform.translate(offset: Offset(_dir * 28.0 * (1 - t), 0), child: child),
                      );
                    },
                  ),
                ),
                if (!keys)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedSlide(
                      offset: Offset(0, _away ? 1.2 : 0),
                      duration: const Duration(milliseconds: 460),
                      curve: const Cubic(.3, 1, .25, 1),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const AdBanner(),
                        NavSink(low: _low, child: Padding(
                          padding: EdgeInsets.fromLTRB(20, 6, 20, 14 + MediaQuery.viewPaddingOf(context).bottom),
                          child: ListenableBuilder(
                            listenable: Listenable.merge([appUpdater.available, ChatsPage.unread, TgAccountPage.unread, chatsNow, Social.I.closed]),
                            builder: (_, __) {
                              // Music only where it is: not on the iPhone, not when it is switched off
                              final music = Music.here && !Remote.I.isOff('music') && !Social.I.closed.value;
                              final items = [
                                PillItem(Icons.home_rounded, tr('tabBots'), off: Icons.home_outlined),
                                PillItem(Icons.chat_bubble_rounded, tr('tChats'), off: Icons.chat_bubble_outline_rounded, badge: chatsNow.value == 'tg' ? TgAccountPage.unread.value : ChatsPage.unread.value),
                                if (music) PillItem(Icons.music_note_rounded, tx('Music')),
                                PillItem(Icons.settings_rounded, tr('tabSettings'), off: Icons.settings_outlined, badge: appUpdater.available.value == null ? 0 : -1),
                              ];
                              return Center(
                                heightFactor: 1,
                                child: PillNav(
                                bare: true,
                                items: items,
                                selected: _tab == 2 ? items.length - 1 : _tab,
                                onSelect: (i) => i < 2 ? _go(i) : i == items.length - 1 ? _go(2) : _music(),
                                ),
                              );
                            },
                          ),
                        )),
                        ValueListenableBuilder<bool>(valueListenable: _low, builder: (_, l, __) => SizedBox(height: l ? MediaQuery.viewPaddingOf(context).bottom : 0)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        );
      });
}
