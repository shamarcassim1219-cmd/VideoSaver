import 'dart:async';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';

import '../core/account_api.dart';
import '../core/app_update.dart';
import '../core/config.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/nav.dart';
import '../core/packages.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import '../core/z_logo.dart';
import '../music/social.dart';
import 'auth_screen.dart';
import 'invite_screen.dart';
import 'shell.dart';
import 'contact_screen.dart';
import 'terms_screen.dart';
import 'buy_screen.dart';
import 'gift_claim.dart';
import 'wallet_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Settings > Notifications (kept on the Android side, so background messages obey it too).
class NotifPref extends ValueNotifier<bool> {
  NotifPref._() : super(true) {
    _ch.invokeMethod<bool>('notifGet').then((v) => value = v ?? true).catchError((_) => true);
  }
  static final I = NotifPref._();
  static const _ch = MethodChannel('zane/media');
  Future<void> set(bool on) async {
    value = on;
    try {
      await _ch.invokeMethod('notifSet', {'on': on});
    } catch (_) {}
  }
}

/// Total unread admin replies across every Help / Report thread — shown as a red badge on the
/// "Help chat" row so a reply is visible from the Settings page itself, not just inside the chat.
class SupportUnread extends ValueNotifier<int> {
  SupportUnread._() : super(0);
  static final I = SupportUnread._();
  /// unread replies in reports (the "My messages" row); [value] is the Help chat's own count
  int reports = 0;
  Future<void> refresh() async {
    try {
      final list = await BotApi.I.threads();
      int n(Map t) => (t['unread'] as num?)?.toInt() ?? 0;
      reports = list.where((t) => t['type'] != 'help').fold<int>(0, (a, t) => a + n(t));
      value = list.where((t) => t['type'] == 'help').fold<int>(0, (a, t) => a + n(t));
      notifyListeners();
    } catch (_) {}
  }
}

/// Shown at the top of Settings while a newer version exists - stays until the app is updated.
class _UpdateBanner extends StatelessWidget {
  final Map<String, dynamic> info;
  const _UpdateBanner({required this.info});
  @override
  Widget build(BuildContext context) {
    final name = (info['name'] ?? '').toString();
    final dl = appUpdater.download.value, state = dl['state'], f = appUpdater.fraction;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: VC.greenSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: VC.green.withAlpha(120)),
      ),
      child: Row(children: [
        Icon(Icons.system_update_rounded, color: VC.green, size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? tx('New version ready') : tx('Zanebot {name} is ready', {'name': '$name'}), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 2),
            Text(
              isIos
                  ? tx('Update now to get the newest features and fixes.')
                  : state == 'ready'
                  ? tx('Downloaded. Tap Install.')
                  : state != 'running'
                      ? tx('Update now to get the newest features and fixes.')
                      : dl['wait'] == 'wifi'
                          ? tx('It will download by itself on Wi-Fi.')
                          : '${tx('Downloading in the background')}${f == null || f < 0.01 ? '…' : ' ${(f * 100).round()}%'}',
              style: TextStyle(color: VC.sub, fontSize: 12.5),
            ),
            if (state == 'running' && dl['wait'] != 'wifi') ...[
              const SizedBox(height: 6),
              ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: f, minHeight: 5, color: VC.green, backgroundColor: VC.line)),
            ],
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: VC.green, padding: const EdgeInsets.symmetric(horizontal: 16)),
          onPressed: () => appUpdater.check(context, force: true, autoStart: state == 'ready' || (state == 'running' && dl['wait'] != 'wifi')),
          child: Text(state == 'ready' ? tx('Install') : tx('Update')),
        ),
      ]),
    );
  }
}

/// "29 days 4 h", "5 h 12 min", "8 min": the two largest parts.
String _timeLeft(Duration d) {
  final days = d.inDays, h = d.inHours % 24, m = d.inMinutes % 60;
  if (days > 0) return tx('{d} days {h} h', {'d': '$days', 'h': '$h'});
  if (h > 0) return tx('{h} h {m} min', {'h': '$h', 'm': '$m'});
  return tx('{m} min', {'m': '${m < 1 ? 1 : m}'});
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static DateTime _asked = DateTime.fromMillisecondsSinceEpoch(0);
  /// build runs often: the server is asked at most every 15 seconds, and never in the middle of a frame.
  static void _refresh() {
    if (DateTime.now().difference(_asked) < const Duration(seconds: 15)) return;
    _asked = DateTime.now();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SupportUnread.I.refresh();
      WalletInfo.I.refresh();
      GiftOffer.I.refresh();
    });
  }

  void _open(BuildContext context, Widget w) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => w)).then((_) => SupportUnread.I.refresh());
  }

  @override
  Widget build(BuildContext context) {
    _refresh();
    return ListenableBuilder(
        listenable: Listenable.merge([Lang.I, ThemeCtl.I, NotifPref.I, SupportUnread.I, WalletInfo.I, GiftOffer.I, appUpdater.available, appUpdater.download]),
        builder: (context, _) => SafeArea(
          bottom: false,
          // not a ListView: that throws away what scrolls out and makes it again (with its requests) on the way up, which stuttered
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 0, 20, PillNav.space(context) + 14),
            child: RepaintBoundary(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 62, child: Align(alignment: Alignment.centerLeft, child: Text(tr('tabSettings'), style: TextStyle(fontSize: 38, fontWeight: FontWeight.w700, letterSpacing: -1, color: VC.text)))),
              const _AccountHeader(),
              if (appUpdater.available.value != null) ...[
                const SizedBox(height: 14),
                _UpdateBanner(info: appUpdater.available.value!),
              ],
              const SizedBox(height: 14),
              _Group(rows: [
                if (GiftOffer.I.value) _Row(Icons.redeem_rounded, const Color(0xFFE5383B), tr('giftTitle'), tx('Free days of Pro'), () => showGiftIfAvailable(context, asked: true)),
                _Row(Icons.translate_rounded, const Color(0xFF1F95E8), tr('language'), Lang.labels[Lang.I.code] ?? '', () => pickLanguage(context)),
                _Row(Icons.notifications_rounded, const Color(0xFFF0504F), tr('notifications'), '', () => NotifPref.I.set(!NotifPref.I.value), toggle: NotifPref.I.value),
                _Row(Icons.dark_mode_rounded, const Color(0xFF3A3A40), tx('Dark'), '', () => ThemeCtl.I.set(!VC.dark), toggle: VC.dark),
                _Row(Icons.card_giftcard_rounded, const Color(0xFFF59B23), tr('invite'), '', () => _open(context, const InviteScreen())),
              ]),
              const SizedBox(height: 14),
              _Group(rows: [
                _Row(Icons.support_agent_rounded, const Color(0xFF22B84A), tr('help'), '', () => _open(context, const ContactScreen()), badge: SupportUnread.I.value + SupportUnread.I.reports),
                if (isIos) _Row(Icons.system_update_rounded, const Color(0xFF5E5CE6), tx('Update'), '', () => _open(context, IphoneUpdatePage(updater: appUpdater))),
                _Row(Icons.description_rounded, const Color(0xFF7C808C), tx('Terms'), '', () => _open(context, const TermsScreen())),
                _Row(Icons.info_rounded, const Color(0xFF4D7FF0), tr('aboutTitle'), '', () => showAbout(context)),
              ]),
              if (AccountApi.I.loggedIn) ...[const SizedBox(height: 14), const _AccountCard()],
              const SizedBox(height: 22),
              Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: VC.sub)),
            ])),
          ),
        ),
      );
  }
}

class _Row {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final VoidCallback onTap;
  final bool danger; // red words, no arrow
  final bool? toggle; // shows a switch instead of the arrow
  final int badge; // >0 shows a small red count circle before the arrow (e.g. unread admin replies)
  const _Row(this.icon, this.color, this.title, this.value, this.onTap, {this.toggle, this.badge = 0, this.danger = false});
}

class _Group extends StatelessWidget {
  final List<_Row> rows;
  const _Group({required this.rows});
  @override
  Widget build(BuildContext context) => VCard(
        padding: EdgeInsets.zero,
        radius: 28,
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: .6, thickness: .6, indent: 62, color: VC.rowLine),
            InkWell(
              onTap: rows[i].onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
                child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 57),
                child: Row(children: [
                  AppIcon(rows[i].icon, rows[i].color, size: 33),
                  const SizedBox(width: 13),
                  Expanded(child: Text(rows[i].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, color: rows[i].danger ? VC.red : VC.text))),
                  if (rows[i].value.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8, right: 4), child: Text(rows[i].value, style: TextStyle(fontSize: 16.5, color: VC.sub))),
                  if (rows[i].badge > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: const BoxDecoration(color: Color(0xFFFF3B30), shape: BoxShape.circle),
                      constraints: const BoxConstraints(minWidth: 20),
                      child: Text('${rows[i].badge}', textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (rows[i].toggle != null)
                    Switch(value: rows[i].toggle!, onChanged: (_) => rows[i].onTap())
                  else if (!rows[i].danger)
                    Icon(Icons.chevron_right_rounded, color: VC.chevron),
                ]),
                ),
              ),
            ),
          ],
        ]),
      );
}

/// The name and the plan, the wallet, and the days of Pro that are left. The email is not shown. The plan is asked from the server every 30 s and each time the
/// app comes back to the front, so Pro time added by the Local Team shows up without logging out.
class _AccountHeader extends StatefulWidget {
  const _AccountHeader();
  @override
  State<_AccountHeader> createState() => _AccountHeaderState();
}

class _AccountHeaderState extends State<_AccountHeader> with WidgetsBindingObserver {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    BotApi.I.refreshDevicePro().then((_) {
      if (mounted) setState(() {});
    });
    _t = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _t?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      await AccountApi.I.refreshMe();
    } catch (_) {}
    await BotApi.I.refreshDevicePro();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: BotApi.I.plan_, builder: (context, _, __) => _card(context));

  Future<void> _go(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    WalletInfo.I.refresh();
    _refresh();
  }

  Widget _card(BuildContext context) {
    final pro = BotApi.I.proCached || AccountApi.I.isPro;
    final parts = [for (final b in packageBots) if (b.$1 != 'wa' && BotApi.I.feats.contains(b.$1)) b.$2].join(' + '); // a package: its bots
    final until = BotApi.I.planUntil, type = BotApi.I.planType;
    final left = until == null || type == 'free' ? null : until.difference(DateTime.now()), over = type == 'expired' || (left?.isNegative ?? false);
    final me = (Social.I.me?['name'] ?? '').toString();
    final name = me.isEmpty ? Config.appName : '@$me';
    return Column(children: [
      VCard(
        radius: 32,
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: AccountApi.I.loggedIn ? () => accountCard(context) : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 68,
                height: 68,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.I.card)),
                child: Text((me.isEmpty ? (AccountApi.I.email.isEmpty ? 'Z' : AccountApi.I.email[0]) : me[0]).toUpperCase(), textScaler: TextScaler.noScaling, style: const TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text)),
                  Text(pro ? '${Config.appName} Pro' : (parts.isNotEmpty ? parts : tr('accFree')), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, color: VC.sub)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: VC.chevron),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 14),
      SizedBox(
        height: 146 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 5,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.I.card), boxShadow: [BoxShadow(color: Colors.black.withAlpha(36), blurRadius: 24, offset: const Offset(0, 10))]),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => _go(const WalletScreen()),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Row(children: [const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 22), const SizedBox(width: 8), Flexible(child: Text(tr('wallet'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)))]),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(WalletInfo.I.value.isEmpty ? '…' : WalletInfo.I.value, style: const TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w700, letterSpacing: -.6))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: VCard(
              radius: 30,
              padding: EdgeInsets.zero,
              child: InkWell(
                onTap: () => _go(const BuyScreen()),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Stack(fit: StackFit.expand, children: [
                        CircularProgressIndicator(value: left == null || over ? (pro && left == null ? 1 : 0) : (left.inHours / (24 * 30)).clamp(0.03, 1.0), strokeWidth: 6, strokeCap: StrokeCap.round, color: VC.green, backgroundColor: VC.text.withAlpha(18)),
                        Icon(Icons.workspace_premium_rounded, size: 22, color: pro ? VC.green : VC.sub),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Pro', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -.4, color: VC.text)),
                      Text(
                        over ? tx('Ended') : left != null ? _timeLeft(left) : pro ? tx('On') : tx('Buy package'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: over ? VC.red : VC.sub),
                      ),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// Account actions (change password, delete account, log out).
class _AccountCard extends StatefulWidget {
  final bool sheet; // the page behind the profile
  const _AccountCard({this.sheet = false});
  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
  bool _busy = false;

  void _toAuth() => navKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => AuthScreen(onDone: () => navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Shell()), (_) => false))),
        (_) => false,
      );

  /// No log out while a bot is linked: it would go on running for an account that nobody is logged in with.
  Future<void> _unlinkFirst({bool delete = false}) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        icon: Icon(Icons.link_off_rounded, color: VC.red, size: 34),
        title: Text(tx('Unlink your bot first'), textAlign: TextAlign.center),
        content: Text(tx(delete ? 'Your bot is still linked to this account. Unlink it on Home first. Then you can delete the account.' : 'Your bot is still linked to this account. For your safety, unlink it on Home first. Then you can log out.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tx('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(tx('Go to Home'))),
        ],
      ),
    );
    if (go != true) return;
    if (mounted && widget.sheet) Navigator.of(context).pop();
    homeOpen.value = 'wa';
    tabRequest.value = 'home';
  }

  Future<void> _logout() async {
    if (_busy) return;
    if (BotApi.I.linked) return _unlinkFirst();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Log out?')),
        content: Text(tx('Do you want to log out? Pro and the wallet stay with {email}. Log in with it again to get them back.', {'email': AccountApi.I.email})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tx('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(tx('Log out'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    // Waiting dialog: nothing leaves the app screens until the server has confirmed the log out.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: VC.dialog,
          content: Row(children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.green)),
            const SizedBox(width: 16),
            Expanded(child: Text(tx('Logging out…'))),
          ]),
        ),
      ),
    );
    try {
      await AccountApi.I.logoutServer(); // server confirms first, then the phone forgets the session
      WalletInfo.I.value = '';
      GiftOffer.I.value = false;
      SettingsScreen._asked = DateTime.fromMillisecondsSinceEpoch(0);
      // also sign out of Google, otherwise "Continue with Google" silently re-uses the same account
      // (Google Play services can hang here: never keep the person waiting for it)
      if (!isIos) try { await GoogleSignIn().signOut().timeout(const Duration(seconds: 4)); } catch (_) {}
      if (mounted) Navigator.of(context, rootNavigator: true).pop(); // close the waiting dialog
      _toAuth();
    } on AccountError catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        if (e.code == 'bot_linked') return unawaited(_unlinkFirst());
        _toast(context, tx("Couldn't log out: {why} You are still logged in.", {'why': e.message}));
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _toast(context, tx("Couldn't log out. You are still logged in. Try again."));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final old = TextEditingController(), nw = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Change password')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: old, obscureText: true, decoration: InputDecoration(labelText: tx('Current password'))),
          const SizedBox(height: 10),
          TextField(controller: nw, obscureText: true, decoration: InputDecoration(labelText: tx('New password'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tx('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tx('Save'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await AccountApi.I.changePassword(old.text, nw.text);
      if (mounted) _toast(context, tx('Password changed.'));
    } on AccountError catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount() async {
    if (BotApi.I.linked) return _unlinkFirst(delete: true);
    final byPassword = AccountApi.I.provider == 'password';
    final ctl = TextEditingController();
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Delete account?')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('This permanently deletes your Zanebot account. Your Pro, wallet and linked number are then gone from this phone. If you want your WhatsApp bot to stop, unlink it first.')),
          const SizedBox(height: 14),
          TextField(
            controller: ctl,
            obscureText: byPassword,
            autofocus: true,
            decoration: InputDecoration(labelText: byPassword ? tx('Enter your password to confirm') : tx('Type DELETE to confirm')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tx('Cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(d, true), child: Text(tx('Delete'))),
        ],
      ),
    );
    final typed = ctl.text;
    ctl.dispose();
    if (sure != true || !mounted) return;
    if (typed.trim().isEmpty) return _toast(context, byPassword ? tx('Enter your password to delete the account.') : tx('Type DELETE to delete the account.'));
    setState(() => _busy = true);
    // waiting dialog: the success message only appears after the SERVER confirmed the deletion
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: VC.dialog,
          content: Row(children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.green)),
            const SizedBox(width: 16),
            Expanded(child: Text(tx('Deleting account…'))),
          ]),
        ),
      ),
    );
    try {
      await AccountApi.I.deleteAccount(password: byPassword ? typed : '', confirm: byPassword ? '' : typed);
      if (!isIos) try { await GoogleSignIn().signOut().timeout(const Duration(seconds: 4)); } catch (_) {}
      if (mounted) Navigator.of(context, rootNavigator: true).pop(); // close the waiting dialog
      _toAuth();
      final ctx = navKey.currentContext;
      if (ctx != null) _toast(ctx, tx('Your account was deleted.'));
    } on AccountError catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _toast(context, e.message);
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _toast(context, tx('Could not delete the account. It was NOT deleted. Try again.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Group(rows: [
        if (widget.sheet) ...[
          if (AccountApi.I.provider == 'password') _Row(Icons.lock_reset_rounded, const Color(0xFF1F95E8), tx('Change password'), '', _busy ? () {} : _changePassword),
          _Row(Icons.delete_forever_rounded, const Color(0xFFE5383B), tx('Delete account'), '', _busy ? () {} : _deleteAccount, danger: true),
        ] else
          _Row(Icons.logout_rounded, const Color(0xFFE5383B), tx('Log out'), '', _busy ? () {} : _logout, danger: true),
      ]);
}

/// Behind the profile: the password, and deleting the account.
void accountCard(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: AppBar(title: Text(tx('Account'))), body: ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 24), children: const [_AccountCard(sheet: true)])),
    ));

/// Language as a card from below.
Future<void> pickLanguage(BuildContext context) => cardSheet<void>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle(tr('language')),
        const SizedBox(height: 14),
        DecoratedBox(
          decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(26)),
          child: Column(children: [
            for (final (i, k) in Lang.codes.indexed) ...[
              if (i > 0) Divider(height: .6, thickness: .6, indent: 20, endIndent: 20, color: VC.line),
              InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: () async {
                  await Lang.I.set(k);
                  if (c.mounted) Navigator.pop(c);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Row(children: [Expanded(child: Text(Lang.labels[k]!, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: VC.text))), if (Lang.I.code == k) Icon(Icons.check_rounded, color: VC.green)]),
                ),
              ),
            ],
          ]),
        ),
      ]),
    );

/// About as a card from below: the sign, the version, who made it.
Future<void> showAbout(BuildContext context) => cardSheet<void>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Center(child: ZTile(size: 104)),
        const SizedBox(height: 16),
        const SheetTitle(Config.appName),
        const SizedBox(height: 2),
        Text('${tr('version')} ${Config.appVersion}', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: VC.sub)),
        const SizedBox(height: 20),
        Text(tr('madeBy', {'team': Config.madeBy}), textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: VC.text)),
        BigButton(tx('OK'), () => Navigator.pop(c), soft: true),
      ]),
    );
