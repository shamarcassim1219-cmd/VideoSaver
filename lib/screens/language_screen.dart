import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/theme.dart';

/// Settings > Language. One choice for both the app and the WhatsApp bot.
class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});
  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  String? _saving;

  Future<void> _pick(String code) async {
    if (_saving != null || code == Lang.I.code) return;
    setState(() => _saving = code);
    final botOk = await Lang.I.set(code);
    if (!mounted) return;
    setState(() => _saving = null);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(botOk ? 'botLangDone' : 'botLangFail'))));
  }

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(tr('language'), style: const TextStyle(fontWeight: FontWeight.w700))),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 14),
                child: Text(tr('languageSub'), style: const TextStyle(fontSize: 14, color: VC.sub)),
              ),
              VCard(
                padding: EdgeInsets.zero,
                radius: 16,
                child: Column(children: [
                  for (var i = 0; i < Lang.codes.length; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: 16, color: VC.rowLine),
                    _option(Lang.codes[i]),
                  ],
                ]),
              ),
            ],
          ),
        ),
      );

  Widget _option(String code) {
    final selected = Lang.I.code == code;
    return InkWell(
      onTap: () => _pick(code),
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 60,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Lang.labels[code]!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                Text(Lang.hints[code]!, style: const TextStyle(fontSize: 12, color: VC.sub)),
              ]),
            ),
            if (_saving == code)
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: VC.green))
            else if (selected)
              const Icon(Icons.check_circle_rounded, color: VC.green),
          ]),
        ),
      ),
    );
  }
}
