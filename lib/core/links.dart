import 'package:url_launcher/url_launcher.dart';

import 'config.dart';

/// Opens a WhatsApp chat with support, with [text] already typed.
Future<void> openWhatsApp(String text) async {
  final uri = Uri.parse('https://wa.me/${Config.supportWhatsApp}?text=${Uri.encodeComponent(text)}');
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
