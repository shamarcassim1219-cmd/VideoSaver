import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';

import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/nav.dart';
import '../core/remote.dart';
import '../core/theme.dart';
import 'download_sheet.dart';
import 'home_cards.dart';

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
    if (_link.text.trim().isEmpty) await _paste();
    final url = RegExp(r'https?://\S+').firstMatch(_link.text.trim())?.group(0) ?? '';
    if (url.isEmpty) return _toast(tr('pasteHint'));
    if (Downloads.siteOf(url).isEmpty) return _toast(tr('dlBadLink'));
    FocusScope.of(context).unfocus();
    await DownloadSheet.show(context, url);
    if (mounted) _link.clear();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([Lang.I, Remote.I, Downloads.I]),
      builder: (context, _) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            const HomeHeader(),
            const SizedBox(height: 20),
            if (Remote.I.isOff('downloader'))
              VCard(
                child: Row(children: [
                  const IconBubble(Icons.pause_circle_outline_rounded, size: 40),
                  const SizedBox(width: 12),
                  Expanded(child: Text(tr('toolOff'), style: TextStyle(fontSize: 14, color: VC.sub))),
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
                      hintStyle: TextStyle(color: VC.chevron),
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: _get,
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
            ],
            if (BotApi.I.linked) const _ChatAccessRequests(),
            const RewardCard(),
            if (BotApi.I.linked && !Remote.I.isOff('bots')) const DeletedCard(),
            if (!Remote.I.isOff('downloader')) RecentDownloads(onSeeAll: () => tabRequest.value = 'downloads'),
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


class _ChatAccessRequests extends StatefulWidget {
  const _ChatAccessRequests();
  @override
  State<_ChatAccessRequests> createState() => _ChatAccessRequestsState();
}

class _ChatAccessRequestsState extends State<_ChatAccessRequests> {
  bool _granted = false;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final d = await BotApi.I.chatAccessConsent();
      if (mounted) setState(() => _granted = (d['consent'] as Map?)?['granted'] == true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Card(child: ListTile(
    leading: Icon(_granted ? Icons.verified_user_outlined : Icons.lock_outline),
    title: Text(_granted ? 'Admin chat access is enabled' : 'Admin chat access is disabled'),
    subtitle: Text(_granted ? 'ZEN TEAM can view chats and send replies from your connected bot. Manage permission in Settings > Privacy & Access.' : 'Admin chat access is not currently enabled.'),
    trailing: const Icon(Icons.info_outline_rounded),
  ));
}
