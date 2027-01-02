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
import 'pro_page.dart';
import '../core/pill_nav.dart';
import '../core/plan_badge.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import '../core/wa_push.dart';
import '../core/z_logo.dart';
import '../music/social.dart';
import 'auth_screen.dart';
import 'howto_page.dart';
import 'invite_screen.dart';
import 'shell.dart';
import 'contact_screen.dart';
import 'notify_page.dart';
import 'profile_page.dart';
import 'terms_screen.dart';
import 'buy_screen.dart';
import 'drop_gift.dart';
import 'gift_claim.dart';
import 'wallet_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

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
    final small = info['small'] == true, bytes = (info['bytes'] as num?) ?? 0;
    return GestureDetector(
      onTap: () => appUpdater.start(context), // the whole box, not only the button
      child: Container(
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
          // a small update says only how big it is
          child: small
              ? Text(bytes > 0 ? '${(bytes / 1048576).toStringAsFixed(1)} MB' : '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))
              : Text(name.isEmpty ? tx('New version ready') : tx('Zanebot {name} is ready', {'name': '$name'}), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: VC.green, padding: const EdgeInsets.symmetric(horizontal: 16)),
          onPressed: () => appUpdater.start(context),
          child: Text(tx('Update')),
        ),
      ]),
      ),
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
        listenable: Listenable.merge([Lang.I, ThemeCtl.I, WaPush.I, SupportUnread.I, WalletInfo.I, GiftOffer.I, DropGift.I.now, appUpdater.available]),
        builder: (context, _) => SafeArea(
          bottom: false,
          // not a ListView: that throws away what scrolls out and makes it again (with its requests) on the way up, which stuttered
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 0, 20, PillNav.space(context) + 14),
            child: RepaintBoundary(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 62, child: Align(alignment: Alignment.centerLeft, child: Text(tr('tabSettings'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -.8, color: VC.text)))),
              const _AccountHeader(),
              if (appUpdater.available.value != null) ...[
                const SizedBox(height: 14),
                _UpdateBanner(info: appUpdater.available.value!),
              ],
              const SizedBox(height: 14),
              _Group(rows: [
                if (DropGift.I.now.value != null) _Row(Icons.card_giftcard_rounded, '${DropGift.I.now.value!['title']}', tx('Claim now'), () => DropGift.I.show(context, DropGift.I.now.value!)),
                if (GiftOffer.I.value) _Row(Icons.redeem_rounded, tr('giftTitle'), tx('Free days of Pro'), () => showGiftIfAvailable(context, asked: true)),
                _Row(Icons.translate_rounded, tr('language'), Lang.labels[Lang.I.code] ?? '', () => pickLanguage(context)),
                _Row(Icons.notifications_rounded, tr('notifications'), WaPush.I.on ? '' : tx('Off'), () => _open(context, const NotifyPage())),
                _Row(Icons.dark_mode_rounded, tx('Dark'), '', () => ThemeCtl.I.set(!VC.dark), toggle: VC.dark),
                _Row(Icons.card_giftcard_rounded, tr('invite'), '', () => _open(context, const InviteScreen())),
              ]),
              const SizedBox(height: 14),
              _Group(rows: [
                _Row(Icons.smart_display_rounded, tx('How to use'), '', () => _open(context, const HowToPage())),
                _Row(Icons.support_agent_rounded, tr('help'), '', () => _open(context, const ContactScreen()), badge: SupportUnread.I.value + SupportUnread.I.reports),
                if (isIos) _Row(Icons.system_update_rounded, tx('Update'), '', () => _open(context, IphoneUpdatePage(updater: appUpdater))),
                _Row(Icons.description_rounded, tx('Terms'), '', () => _open(context, const TermsScreen())),
                _Row(Icons.info_rounded, tr('aboutTitle'), '', () => showAbout(context)),
              ]),
              if (AccountApi.I.loggedIn) ...[const SizedBox(height: 14), const _AccountCard()],
            ])),
          ),
        ),
      );
  }
}

class _Row {
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;
  final bool danger; // red words, no arrow
  final bool? toggle; // shows a switch instead of the arrow
  final int badge; // >0 shows a small red count circle before the arrow (e.g. unread admin replies)
  const _Row(this.icon, this.title, this.value, this.onTap, {this.toggle, this.badge = 0, this.danger = false});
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
            if (i > 0) Divider(height: .6, thickness: .6, indent: 67, color: VC.rowLine),
            InkWell(
              onTap: rows[i].onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
                child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Row(children: [
                  AppIcon(rows[i].icon, VC.icon, size: 38),
                  const SizedBox(width: 13),
                  Expanded(child: Text(rows[i].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: rows[i].danger ? VC.red : VC.text))),
                  if (rows[i].value.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8, right: 4), child: Text(rows[i].value, style: TextStyle(fontSize: 15, color: VC.sub))),
                  if (rows[i].badge > 0) ...[
                    CountDot(rows[i].badge, size: 21),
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

/// The name and the plan, the wallet, and the days of Pro that are left, with the email of the account. The plan is asked from the server every 30 s and each time the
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
    if (Social.I.me == null) {
      try {
        await Social.I.who(); // the name and the photo
      } catch (_) {}
    }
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
      InkWell(
        key: const ValueKey('pf-edit'),
        borderRadius: BorderRadius.circular(24),
        onTap: AccountApi.I.loggedIn
            ? () async {
                await accountCard(context);
                if (mounted) setState(() {}); // a new photo or name
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            MyFace(size: 62),
            const SizedBox(width: 15),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -.3, color: VC.text))),
                  if (planKind.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 9), child: PlanBadge(premium: planKind == 'premium', size: 23)),
                ]),
                Text(AccountApi.I.email.isNotEmpty ? AccountApi.I.email : pro ? '${Config.appName} Premium' : (parts.isNotEmpty ? parts : tr('accFree')), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, color: VC.sub)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: VC.chevron),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      // one card: the days that are left on one side, the wallet on the other. Blue with Pro, gold with Premium, pearl without a plan
      DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: switch (over ? '' : planKind) { 'pro' => const [Color(0xFFF1F7FF), Color(0xFFA9C7E9)], 'premium' => const [Color(0xFFFFEFC7), Color(0xFFE0AC45)], _ => Look.card })),
        child: Material(
          type: MaterialType.transparency,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _half(
                planKind == 'pro' ? 'Pro' : planKind == 'premium' || over ? 'Premium' : tx('Plan'),
                over ? tx('Ended') : left != null ? _timeLeft(left) : pro ? tx('On') : tx('Buy package'),
                () => _go(const BuyScreen()),
                const BorderRadius.horizontal(left: Radius.circular(28)),
                bar: left == null || over ? (pro && left == null ? 1 : 0) : (left.inHours / (24 * 30)).clamp(0.03, 1.0),
              ),
              const VerticalDivider(width: 1, thickness: 1, indent: 18, endIndent: 18, color: VC.onCardLine),
              _half(tr('wallet'), WalletInfo.I.value.isEmpty ? '…' : WalletInfo.I.value, () => _go(const WalletScreen()), const BorderRadius.horizontal(right: Radius.circular(28))),
            ]),
          ),
        ),
      ),
      // who has Pro can go up to Premium
      if (planKind == 'pro' && !over)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Material(
            color: VC.card,
            borderRadius: BorderRadius.circular(24),
            child: InkWell(
              key: const ValueKey('go-premium'),
              borderRadius: BorderRadius.circular(24),
              onTap: () => _go(const BuyScreen()),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(children: [
                  const PlanBadge(premium: true, size: 24),
                  const SizedBox(width: 12),
                  Expanded(child: Text(tx('WhatsApp and Telegram'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: VC.text))),
                  Icon(Icons.chevron_right_rounded, color: VC.chevron),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _half(String title, String value, VoidCallback onTap, BorderRadius shape, {double? bar}) => Expanded(
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VC.onCardSub, fontSize: 14, fontWeight: FontWeight.w500))),
                const Icon(Icons.chevron_right_rounded, size: 20, color: VC.onCardSub),
              ]),
              const SizedBox(height: 4),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, maxLines: 1, style: const TextStyle(color: VC.onCard, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.4))),
              if (bar != null) ...[
                const SizedBox(height: 10),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: bar, minHeight: 5, color: VC.onCard, backgroundColor: VC.onCardLine)),
              ],
            ]),
          ),
        ),
      );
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
        content: Text(tx('Do you want to log out of this account?')),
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
      AccountApi.quietLogin = true;
      if (!isIos) try { await GoogleSignIn.instance.signOut().timeout(const Duration(seconds: 4)); } catch (_) {}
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
      AccountApi.quietLogin = true;
      if (!isIos) try { await GoogleSignIn.instance.signOut().timeout(const Duration(seconds: 4)); } catch (_) {}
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
          if (AccountApi.I.provider == 'password') _Row(Icons.lock_reset_rounded, tx('Change password'), '', _busy ? () {} : _changePassword),
          _Row(Icons.delete_forever_rounded, tx('Delete account'), '', _busy ? () {} : _deleteAccount, danger: true),
        ] else
          _Row(Icons.logout_rounded, tx('Log out'), '', _busy ? () {} : _logout, danger: true),
      ]);
}

/// The profile: the photo, the username, the password, and deleting the account.
Future<void> accountCard(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: AppBar(title: Text(tx('Profile'))), body: ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 24), children: const [ProfileHead(), _AccountCard(sheet: true)])),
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
