import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'buy_screen.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Add a Telegram bot (Pro+ add-on of an already-linked WhatsApp bot): paste the BotFather
/// token, the server starts the bot, then the user taps the claim link once in Telegram.
/// [embedded]=true returns just the card (used inside the Add-bot tab picker before WhatsApp
/// is linked); [embedded]=false wraps it in its own Scaffold (pushed from the Bots dashboard).
class TelegramAddCard extends StatefulWidget {
  final bool embedded;
  final VoidCallback? onAdded; // the bot was started: the page around this card goes on
  const TelegramAddCard({super.key, this.embedded = false, this.onAdded});
  @override
  State<TelegramAddCard> createState() => _TelegramAddCardState();
}

class _TelegramAddCardState extends State<TelegramAddCard> {
  final _token = TextEditingController();
  bool _busy = false;
  String? _err;
  bool _needPro = false;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    final t = _token.text.trim();
    if (t.isEmpty) return _toast(context, tr('tgNeedToken'));
    setState(() { _busy = true; _err = null; _needPro = false; });
    try {
      final r = await BotApi.I.tgLink(t);
      await BotApi.I.saveTg((r['id'] ?? '').toString(), (r['token'] ?? '').toString());
      if (mounted) setState(() => _result = r);
      // Open Telegram straight away so the user doesn't have to copy/paste the claim link themselves;
      // the copy button below stays as a fallback for when Telegram isn't installed or the auto-open fails.
      final link = (r['claimLink'] ?? '').toString();
      if (link.isNotEmpty) {
        try {
          await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
        } catch (_) {}
      }
      if (mounted) widget.onAdded?.call();
    } on BotError catch (e) {
      if (mounted) setState(() { _err = e.message; _needPro = e.code == 'need_pro'; });
    } catch (_) {
      if (mounted) setState(() => _err = tr('dlFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _body(BuildContext context) {
    // a phone with a Telegram package needs no WhatsApp bot
    if (!BotApi.I.linked && !BotApi.I.canUse('tg') && !AccountApi.I.isPro) {
      return VCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBubble(Icons.send_rounded, bg: const Color(0xFFD6EAF8), fg: const Color(0xFF229ED9)),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('tgLinkWaFirst'), style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        ]),
      );
    }
    if (_result != null) {
      final link = (_result!['claimLink'] ?? '').toString();
      return VCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconBubble(Icons.check_circle_rounded, bg: VC.greenSoft, fg: VC.green),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('tgStarted', {'name': (_result!['name'] ?? '').toString()}), style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
          if (link.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(tr('tgClaimHint'), style: TextStyle(color: VC.sub, fontSize: 13)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(child: Text(link, style: const TextStyle(fontSize: 13))),
                IconButton(
                  icon: Icon(Icons.copy_rounded, color: VC.green, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: link));
                    _toast(context, tr('copied'));
                  },
                ),
              ]),
            ),
            const SizedBox(height: 10),
            GreenButton(
              tr('tgOpenBtn'),
              onPressed: () async {
                try {
                  await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
                } catch (_) {
                  if (mounted) _toast(context, tr('dlFailed'));
                }
              },
            ),
          ],
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF229ED9), Color(0xFF1B7FAE)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.send_rounded, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('tgAddTitle'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(tr('tgAddSub'), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: const Color(0xFFE0B84B), borderRadius: BorderRadius.circular(20)),
                child: const Text('PRO+', style: TextStyle(color: Color(0xFF203429), fontSize: 11.5, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('tgHowTo'), style: TextStyle(fontSize: 12.5, color: VC.sub, height: 1.4)),
              const SizedBox(height: 14),
              TextField(
                controller: _token,
                decoration: InputDecoration(
                  labelText: tr('tgTokenLabel'),
                  hintText: '123456789:AA...',
                  prefixIcon: const Icon(Icons.send_rounded, color: Color(0xFF229ED9)),
                  filled: true,
                  fillColor: VC.soft,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              if (_err != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: VC.red.withAlpha(28), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.error_outline_rounded, color: VC.red, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_err!, style: TextStyle(color: VC.red, fontSize: 13.5))),
                    ]),
                    if (_needPro) ...[
                      const SizedBox(height: 10),
                      GreenButton(tx('Buy package'),
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen(feature: 'tg')))),
                    ],
                  ]),
                ),
              ],
              const SizedBox(height: 14),
              GreenButton(tr('tgLinkBtn'), busy: _busy, onPressed: _link),
            ]),
          ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final body = _body(context);
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text(tr('tgAddTitle'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
        FlowHero.of(const Color(0xFF229ED9), icon: Icons.send_rounded, title: tr('tgAddTitle')),
        const SizedBox(height: 14),
        body,
      ]),
    );
  }
}
