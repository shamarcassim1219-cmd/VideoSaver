import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/config.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/remote.dart';
import '../core/theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    final m = RegExp(r'https?://\S+').firstMatch(t);
    setState(() => _link.text = m?.group(0) ?? t);
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _get() async {
    if (Downloads.I.busy) return;
    if (_link.text.trim().isEmpty) await _paste();
    final url = RegExp(r'https?://\S+').firstMatch(_link.text.trim())?.group(0) ?? '';
    if (url.isEmpty) return _toast(tr('pasteHint'));
    if (Downloads.siteOf(url).isEmpty) return _toast(tr('dlBadLink'));
    FocusScope.of(context).unfocus();
    try {
      final item = await Downloads.I.get(url);
      if (!mounted) return;
      _link.clear();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(tr('dlDone')),
          action: SnackBarAction(label: tr('dlOpen'), onPressed: () => Downloads.I.open(item)),
        ));
    } on DownloadError catch (e) {
      if (mounted) _toast(e.message.isEmpty || e.message == '…' ? tr('dlFailed') : e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([Lang.I, Remote.I, Downloads.I]),
      builder: (context, _) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Row(children: [
              const AppLogo(size: 52),
              const SizedBox(width: 12),
              const Expanded(child: Text(Config.appName, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 22),
            if (Remote.I.isOff('downloader'))
              VCard(
                child: Row(children: [
                  const IconBubble(Icons.pause_circle_outline_rounded, size: 40),
                  const SizedBox(width: 12),
                  Expanded(child: Text(tr('toolOff'), style: const TextStyle(fontSize: 14, color: VC.sub))),
                ]),
              )
            else ...[
            SectionLabel(tr('pasteLink')),
            Container(
              height: 56,
              padding: const EdgeInsets.only(left: 14, right: 8),
              decoration: BoxDecoration(
                  color: VC.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: VC.line)),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _link,
                    keyboardType: TextInputType.url,
                    onSubmitted: (_) => _get(),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: tr('linkHint'),
                      hintStyle: const TextStyle(color: VC.chevron),
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: Downloads.I.busy ? null : _get,
                  style: FilledButton.styleFrom(
                    backgroundColor: VC.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(tr('get'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            const Wrap(spacing: 8, children: [_Chip('TikTok'), _Chip('Instagram'), _Chip('Facebook')]),
            if (Downloads.I.busy) ...[
              const SizedBox(height: 16),
              VCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    Downloads.I.progress == null
                        ? tr('dlChecking')
                        : tr('dlSaving', {'p': '${((Downloads.I.progress ?? 0) * 100).clamp(0, 100).round()}'}),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: Downloads.I.progress,
                      minHeight: 8,
                      color: VC.green,
                      backgroundColor: VC.soft,
                    ),
                  ),
                ]),
              ),
            ],
            ],
          ],
        ),
      ));
}

class _Chip extends StatelessWidget {
  final String text;
  const _Chip(this.text);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(fontSize: 13)),
      );
}
