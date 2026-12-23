import 'dart:async';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import 'refund_screen.dart';

import '../core/account_api.dart';
import '../core/app_update.dart';
import '../core/config.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/native.dart';
import '../core/nav.dart';
import '../core/packages.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import 'about_screen.dart';
import 'auth_screen.dart';
import 'invite_screen.dart';
import 'language_screen.dart';
import 'shell.dart';
import 'support_screen.dart';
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
        listenable: Listenable.merge([Lang.I, Downloads.I, NotifPref.I, SupportUnread.I, WalletInfo.I, GiftOffer.I, appUpdater.available, appUpdater.download]),
        builder: (context, _) => SafeArea(
          // not a ListView: that throws away what scrolls out and makes it again (with its requests) on the way up, which stuttered
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: RepaintBoundary(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('tabSettings'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              const _AccountHeader(),
              const SizedBox(height: 4),
              if (appUpdater.available.value != null) ...[
                const SizedBox(height: 8),
                _UpdateBanner(info: appUpdater.available.value!),
              ],
              if (GiftOffer.I.value) ...[
                const SizedBox(height: 8),
                _Group(rows: [
                  _Row(Icons.redeem_rounded, const Color(0xFFB0413E), tr('giftTitle'), tx('30 days of Pro'), () => showGiftIfAvailable(context, asked: true)),
                ]),
              ],
              SectionLabel(tr('wallet')),
              _Group(rows: [
                _Row(Icons.account_balance_wallet_rounded, VC.green, tr('wallet'),
                    WalletInfo.I.value.isEmpty ? tr('walletSub') : '${tr('walletBalance')}: ${WalletInfo.I.value}',
                    () => _open(context, const WalletScreen())),
                _Row(Icons.workspace_premium_rounded, const Color(0xFFE08A00), tx('Buy package'), tx('WhatsApp, Telegram and tools'),
                    () => _open(context, const BuyScreen())),
              ]),
              const SizedBox(height: 18),
              SectionLabel(tr('general')),
              _Group(rows: [
                _Row(Icons.translate_rounded, const Color(0xFF0A84FF), tr('language'), Lang.labels[Lang.I.code] ?? '',
                    () => _open(context, const LanguageScreen())),
                _Row(Icons.notifications_rounded, const Color(0xFFFF9500), tr('notifications'), tr('notificationsSub'),
                    () => NotifPref.I.set(!NotifPref.I.value),
                    toggle: NotifPref.I.value),
                _Row(Icons.card_giftcard_rounded, const Color(0xFF229ED9), tr('invite'), '',
                    () => _open(context, const InviteScreen())),
              ]),
              const SizedBox(height: 18),
              SectionLabel(tr('help')),
              _Group(rows: [
                _Row(Icons.support_agent_rounded, VC.green, tr('helpChat'), tr('helpChatSub'), () => _open(context, const HelpChatScreen()), badge: SupportUnread.I.value),
                _Row(Icons.report_problem_rounded, const Color(0xFFE08A00), tr('report'), tr('reportSub'), () => _open(context, const ReportScreen())),
                _Row(Icons.forum_rounded, const Color(0xFF5E5CE6), tr('myMessages'), '', () => _open(context, const MyMessagesScreen()), badge: SupportUnread.I.reports),
              ]),
              const SizedBox(height: 18),
              SectionLabel(tr('about')),
              _Group(rows: [
                if (isIos)
                  _Row(Icons.system_update_rounded, VC.green, tx('Check for updates'), '', () => _open(context, IphoneUpdatePage(updater: appUpdater))),
                _Row(Icons.policy_rounded, const Color(0xFFE5484D), tr('refundPolicy'), '', () => _open(context, const RefundScreen())),
                _Row(Icons.info_rounded, VC.logo, tr('aboutTitle'), '', () => _open(context, const AboutScreen())),
              ]),
              // Account (change password / delete account / log out) sits at the very bottom now,
              // past everything else — the normal place these least-used, most-destructive actions go.
              if (AccountApi.I.loggedIn) ...[
                const SizedBox(height: 18),
                SectionLabel(tx('Account')),
                const _AccountCard(),
              ],
              const SizedBox(height: 24),
              Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: VC.sub)),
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
  final bool? toggle; // shows a switch instead of the arrow
  final int badge; // >0 shows a small red count circle before the arrow (e.g. unread admin replies)
  const _Row(this.icon, this.color, this.title, this.value, this.onTap, {this.toggle, this.badge = 0});
}

class _Group extends StatelessWidget {
  final List<_Row> rows;
  const _Group({required this.rows});
  @override
  Widget build(BuildContext context) => VCard(
        padding: EdgeInsets.zero,
        radius: 16,
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 56, color: VC.rowLine),
            InkWell(
              onTap: rows[i].onTap,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: rows[i].color, borderRadius: BorderRadius.circular(8)),
                    child: Icon(rows[i].icon, size: 17, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rows[i].title, style: const TextStyle(fontSize: 15)),
                      if (rows[i].value.isNotEmpty)
                        Text(rows[i].value, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
                    ]),
                  ),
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
                  else
                    Icon(Icons.chevron_right_rounded, color: VC.chevron),
                ]),
              ),
            ),
          ],
        ]),
      );
}

/// Email + plan badge, shown at the very top of Settings. The plan is asked from the server every 30 s and each time the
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

  /// What is left of the account's plan: "29 days 4 h remaining".
  Widget? _left() {
    final until = BotApi.I.planUntil, type = BotApi.I.planType;
    if (until == null || type == 'free') return null;
    final d = until.difference(DateTime.now());
    final over = d.isNegative || type == 'expired';
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(children: [
        Icon(over ? Icons.timer_off_outlined : Icons.schedule_rounded, size: 14, color: over ? const Color(0xFFE5484D) : VC.sub),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            over ? tx('Your plan has ended') : tx(type == 'trial' ? 'Free trial: {t} remaining' : '{t} remaining', {'t': _timeLeft(d)}),
            style: TextStyle(color: over ? const Color(0xFFE5484D) : VC.sub, fontSize: 12.5),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: BotApi.I.plan_, builder: (context, _, __) => _card(context));

  Widget _card(BuildContext context) {
    final left = _left();
    final pro = BotApi.I.proCached || AccountApi.I.isPro;
    final parts = [for (final b in packageBots) if (BotApi.I.feats.contains(b.$1)) b.$2].join(' + '); // a package: its bots
    return VCard(
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: VC.greenSoft, shape: BoxShape.circle),
          child: Text(AccountApi.I.email.isEmpty ? '?' : AccountApi.I.email[0].toUpperCase(),
              style: TextStyle(color: VC.green, fontSize: 20, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_AccountCardState._maskEmail(AccountApi.I.email), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 3),
            Text(pro ? tr('accPro') : (parts.isNotEmpty ? parts : tr('accFree')),
                style: TextStyle(color: pro || parts.isNotEmpty ? VC.green : VC.sub, fontSize: 12.5, fontWeight: FontWeight.w700)),
            if (left != null) left,
          ]),
        ),
      ]),
    );
  }
}

/// Account actions (change password, delete account, log out).
class _AccountCard extends StatefulWidget {
  const _AccountCard();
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
        content: Text(tx(delete ? 'Your bot is still linked to this account. Unlink it in the Bots tab first. Then you can delete the account.' : 'Your bot is still linked to this account. For your safety, unlink it in the Bots tab first. Then you can log out.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tx('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(tx('Go to Bots'))),
        ],
      ),
    );
    if (go == true) tabRequest.value = 'bots';
  }

  Future<void> _logout() async {
    if (_busy) return;
    if (BotApi.I.linked) return _unlinkFirst();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Log out?')),
        content: Text(tx('Do you want to log out? Pro and the wallet stay with {email}. To log in again you confirm it with a link in your email.', {'email': AccountApi.I.email})),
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

  /// "shamarcassim1219@gmail.com" -> "sha••••••@gmail.com": only the start of the name is shown.
  static String _maskEmail(String e) {
    final at = e.indexOf('@');
    if (at <= 0) return e;
    final name = e.substring(0, at);
    final keep = name.length <= 3 ? 1 : 3;
    return '${name.substring(0, keep)}${'•' * (name.length - keep).clamp(3, 8)}${e.substring(at)}';
  }

  Widget _action(IconData icon, Color color, String title, VoidCallback onTap, {bool danger = false}) => InkWell(
        onTap: _busy ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: color.withAlpha(36), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: danger ? VC.red : null))),
            Icon(Icons.chevron_right_rounded, color: VC.chevron),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (AccountApi.I.provider == 'password') _action(Icons.lock_reset_rounded, const Color(0xFF0A84FF), tx('Change password'), _changePassword),
        _action(Icons.delete_forever_rounded, VC.red, tx('Delete account'), _deleteAccount, danger: true),
        // last on purpose: the order picked earlier (Change password, Delete account, then Log out)
        _action(Icons.logout_rounded, const Color(0xFFFF9500), tx('Log out'), _logout),
      ]),
    );
  }
}
