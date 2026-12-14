import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/license.dart';
import '../core/links.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import 'language_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: VC.card,
        title: Text(tr('logoutQ')),
        content: Text(tr('logoutBody')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: VC.red),
            child: Text(tr('logout')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final ok = await License.I.logout();
    if (ok) {
      lockApp();
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('appError'))));
    }
  }

  void _about(BuildContext context) => showAboutDialog(
        context: context,
        applicationName: Config.appName,
        applicationVersion: 'v${Config.appVersion}',
        applicationIcon: const AppLogo(size: 48),
        children: [Text('${tr('aboutText')}\n\n${tr('madeBy', {'team': Config.madeBy})}.')],
      );

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Text(tr('tabSettings'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              _KeyCard(onRenew: () => openWhatsApp('Hi, I want to renew my ${Config.appName} key: ${License.I.savedKey}')),
              const SizedBox(height: 18),
              SectionLabel(tr('general')),
              _Group(rows: [
                _Row(Icons.translate_rounded, const Color(0xFF0A84FF), tr('language'),
                    '${Lang.labels[Lang.I.code]} · ${tr('appAndBot')}',
                    () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LanguageScreen()))),
              ]),
              const SizedBox(height: 18),
              SectionLabel(tr('help')),
              _Group(rows: [
                _Row(Icons.chat_rounded, const Color(0xFF25D366), tr('support'), 'WhatsApp',
                    () => openWhatsApp('Hi, I need help with ${Config.appName}.')),
                _Row(Icons.report_problem_rounded, const Color(0xFFE08A00), tr('report'), '',
                    () => openWhatsApp('${Config.appName} problem (v${Config.appVersion}): ')),
                _Row(Icons.info_rounded, const Color(0xFF5E5CE6), tr('about'), Config.madeBy, () => _about(context)),
              ]),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: TextButton(
                  onPressed: () => _logout(context),
                  style: TextButton.styleFrom(
                    backgroundColor: VC.card,
                    foregroundColor: VC.red,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  child: Text(tr('logout')),
                ),
              ),
              const SizedBox(height: 16),
              Text('${Config.appName} v${Config.appVersion} · ${tr('madeBy', {'team': Config.madeBy})}',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: VC.sub)),
            ],
          ),
        ),
      );
}

class _KeyCard extends StatelessWidget {
  final VoidCallback onRenew;
  const _KeyCard({required this.onRenew});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: License.I.tick,
        builder: (context, _, __) {
          final lic = License.I;
          final date = lic.expiryDateText;
          final left = date.isEmpty ? lic.timeLeftText : '${tr('left', {'time': lic.timeLeftText})} · $date';
          return VCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              const IconBubble(Icons.key_rounded, size: 44, bg: VC.greenSoft, fg: VC.green),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(lic.maskedKey, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
                  const SizedBox(height: 2),
                  Text(left, style: const TextStyle(fontSize: 13, color: VC.green)),
                ]),
              ),
              TextButton(
                onPressed: onRenew,
                style: TextButton.styleFrom(
                  backgroundColor: VC.soft,
                  foregroundColor: VC.green,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                ),
                child: Text(tr('renew'), style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
          );
        },
      );
}

class _Row {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final VoidCallback onTap;
  const _Row(this.icon, this.color, this.title, this.value, this.onTap);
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
            if (i > 0) const Divider(height: 1, indent: 56, color: VC.rowLine),
            InkWell(
              onTap: rows[i].onTap,
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 52,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: rows[i].color, borderRadius: BorderRadius.circular(8)),
                      child: Icon(rows[i].icon, size: 17, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(rows[i].title, style: const TextStyle(fontSize: 15))),
                    if (rows[i].value.isNotEmpty)
                      Flexible(
                        child: Text(rows[i].value,
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: VC.sub)),
                      ),
                    const Icon(Icons.chevron_right_rounded, color: VC.chevron),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      );
}
