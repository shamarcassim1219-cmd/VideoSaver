import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Placeholder for a tab that is built in a later phase.
class ComingSoon extends StatelessWidget {
  final String title;
  final IconData icon;
  final String text;
  const ComingSoon({super.key, required this.title, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text(title, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            const SizedBox(height: 80),
            Center(child: IconBubble(icon, size: 84, bg: VC.card)),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: VC.sub)),
          ],
        ),
      );
}
