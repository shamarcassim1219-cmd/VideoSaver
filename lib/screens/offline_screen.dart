import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/lang.dart';
import '../core/theme.dart';

class OfflineScreen extends StatelessWidget {
  final VoidCallback onRetry;
  const OfflineScreen({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const IconBubble(Icons.wifi_off_rounded, size: 84),
                  const SizedBox(height: 20),
                  Text(tr('noInternet'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(tr('noInternetSub', {'app': Config.appName}),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: VC.sub)),
                  const SizedBox(height: 28),
                  GreenButton(tr('tryAgain'), onPressed: onRetry),
                ],
              ),
            ),
          ),
        ),
      );
}
