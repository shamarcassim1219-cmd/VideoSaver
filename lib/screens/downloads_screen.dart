import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../widgets/coming_soon.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});
  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => ComingSoon(title: tr('tabDownloads'), icon: Icons.download_rounded, text: tr('downloadsSoon')),
      );
}
