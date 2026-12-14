import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../widgets/coming_soon.dart';

class BotsScreen extends StatelessWidget {
  const BotsScreen({super.key});
  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => ComingSoon(title: tr('tabBots'), icon: Icons.smart_toy_rounded, text: tr('botsSoon')),
      );
}
