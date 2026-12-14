import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_update.dart';
import '../core/config.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'about_screen.dart';
import 'invite_screen.dart';
import 'language_screen.dart';
import 'support_screen.dart';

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

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Lang.I, Downloads.I, ThemeCtl.I, NotifPref.I]),
        builder: (context, _) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Text(tr('tabSettings'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              SectionLabel(tr('general')),
              _Group(rows: [
                _Row(Icons.translate_rounded, const Color(0xFF0A84FF), tr('language'), '${Lang.labels[Lang.I.code]} · ${tr('appOnly')}',
                    () => _open(context, const LanguageScreen())),
                _Row(Icons.content_paste_search_rounded, const Color(0xFFFF375F), tr('clipAuto'), tr('clipAutoSub'),
                    () => Downloads.I.setClipAuto(!Downloads.I.clipAuto),
                    toggle: Downloads.I.clipAuto),
                _Row(Icons.notifications_rounded, const Color(0xFFFF9500), tr('notifications'), tr('notificationsSub'),
                    () => NotifPref.I.set(!NotifPref.I.value),
                    toggle: NotifPref.I.value),
                _Row(Icons.dark_mode_rounded, const Color(0xFF5E5CE6), tr('darkMode'), tr('darkModeSub'),
                    () => ThemeCtl.I.set(!ThemeCtl.I.dark),
                    toggle: ThemeCtl.I.dark),
                _Row(Icons.card_giftcard_rounded, const Color(0xFF229ED9), tr('invite'), tr('inviteRow'),
                    () => _open(context, const InviteScreen())),
              ]),
              const SizedBox(height: 18),
              SectionLabel(tr('help')),
              _Group(rows: [
                _Row(Icons.support_agent_rounded, VC.green, tr('helpChat'), tr('helpChatSub'), () => _open(context, const HelpChatScreen())),
                _Row(Icons.report_problem_rounded, const Color(0xFFE08A00), tr('report'), tr('reportSub'), () => _open(context, const ReportScreen())),
                _Row(Icons.forum_rounded, const Color(0xFF5E5CE6), tr('myMessages'), '', () => _open(context, const MyMessagesScreen())),
              ]),
              const SizedBox(height: 18),
              SectionLabel(tr('about')),
              _Group(rows: [
                _Row(Icons.system_update_rounded, VC.green, tr('updCheck'), 'v${Config.appVersion}',
                    () => appUpdater.check(context, force: true, tellIfNone: true)),
                _Row(Icons.info_rounded, VC.logo, tr('aboutTitle'), '', () => _open(context, const AboutScreen())),
              ]),
              const SizedBox(height: 24),
              Text(tr('rights'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: VC.sub)),
            ],
          ),
        ),
      );
}

class _Row {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final VoidCallback onTap;
  final bool? toggle; // shows a switch instead of the arrow
  const _Row(this.icon, this.color, this.title, this.value, this.onTap, {this.toggle});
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
