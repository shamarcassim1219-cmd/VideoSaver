import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lang.dart';

/// Tools that can get a WhatsApp number banned: said once for each tool, before it is used. "Cancel" leaves the page.
/// Call it from initState.
void riskFirst(State page, String tool, [String text = 'WhatsApp can ban your number for using this. You use this at your own risk.']) {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final p = await SharedPreferences.getInstance(), key = '${tool}Risk';
    if (p.getBool(key) == true || !page.mounted) return;
    final yes = await showDialog<bool>(
        context: page.context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
              icon: const Icon(Icons.warning_amber_rounded, size: 40, color: Color(0xFFF2B84B)),
              content: Text(tx(text), textAlign: TextAlign.center),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))),
                TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('I understand'))),
              ],
            ));
    if (yes == true) {
      await p.setBool(key, true);
    } else if (page.mounted) {
      Navigator.of(page.context).maybePop();
    }
  });
}
