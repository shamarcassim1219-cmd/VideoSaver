import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/license.dart';
import '../core/theme.dart';

/// Live "Key expires in" card: days / hours / min / sec, updated every second.
class KeyCountdown extends StatelessWidget {
  const KeyCountdown({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: License.I.tick,
        builder: (context, _, __) {
          final lic = License.I;
          if (lic.lifetime) {
            return VCard(
              child: Row(children: [
                const IconBubble(Icons.all_inclusive_rounded, size: 40, bg: VC.greenSoft, fg: VC.green),
                const SizedBox(width: 12),
                Text(tr('lifetimeKey'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ]),
            );
          }
          final s = lic.timeLeft.inSeconds;
          String two(int n) => n.toString().padLeft(2, '0');
          final parts = [
            (two(s ~/ 86400), tr('days')),
            (two(s % 86400 ~/ 3600), tr('hours')),
            (two(s % 3600 ~/ 60), tr('min')),
            (two(s % 60), tr('sec')),
          ];
          final used = lic.usedFraction;
          return VCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: Text(tr('keyExpiresIn').toUpperCase(),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VC.sub, letterSpacing: 0.6)),
                ),
                Text(tr('ends', {'date': lic.expiryDateText}), style: const TextStyle(fontSize: 12, color: VC.sub)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                for (var i = 0; i < parts.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12)),
                      child: Column(children: [
                        Text(parts[i].$1,
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                        Text(parts[i].$2, style: const TextStyle(fontSize: 11, color: VC.sub)),
                      ]),
                    ),
                  ),
                ],
              ]),
              if (used > 0) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                      value: 1 - used, minHeight: 6, backgroundColor: VC.soft, color: VC.green),
                ),
              ],
            ]),
          );
        },
      );
}
