import 'package:flutter/material.dart';

import 'lang.dart';
import 'theme.dart';

/// A question with two big buttons side by side: Cancel and [yes]. true = [yes] was tapped; Cancel, the back button and a
/// tap outside are all "no".
Future<bool> confirmBox(BuildContext context, {required IconData icon, required String title, required String text, required String yes, Color? color}) async {
  final c = color ?? VC.red;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return await showDialog<bool>(
        context: context,
        builder: (d) => Dialog(
          backgroundColor: VC.solid,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: IconBubble(icon, size: 60, bg: c.withAlpha(32), fg: c)),
                const SizedBox(height: 16),
                Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(text, textAlign: TextAlign.center, style: TextStyle(color: VC.sub, height: 1.4)),
                const SizedBox(height: 22),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: shape, foregroundColor: VC.text, side: BorderSide(color: VC.line)),
                      onPressed: () => Navigator.pop(d, false),
                      child: Text(tx('Cancel'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 50), shape: shape, backgroundColor: c, foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(d, true),
                      child: Text(yes, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ) ??
      false;
}
