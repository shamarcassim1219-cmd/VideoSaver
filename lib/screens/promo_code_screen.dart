import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';

/// Right after a new account was made: a promo code can be typed, or skipped. Asked once.
/// The server decides who is new, which codes are real and what they give.
Future<void> askPromoCodeIfNew(BuildContext context) async {
  try {
    final s = await BotApi.I.promoStatus();
    if (s['ask'] != true || !context.mounted) return;
  } catch (_) {
    return;
  }
  await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const PromoCodeScreen()));
}

class PromoCodeScreen extends StatefulWidget {
  const PromoCodeScreen({super.key});
  @override
  State<PromoCodeScreen> createState() => _PromoCodeScreenState();
}

class _PromoCodeScreenState extends State<PromoCodeScreen> {
  final _text = TextEditingController();
  bool _busy = false;
  String _err = '';
  Map<String, dynamic>? _done;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    final code = _text.text.trim();
    if (_busy) return;
    if (code.isEmpty) return setState(() => _err = tx('Type your promo code.'));
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final r = await BotApi.I.promoCode(code);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _done = r);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = tx(e.message));
    } catch (_) {
      if (mounted) setState(() => _err = tx('Something went wrong. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _skip() {
    if (_busy) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        // every way out without a code counts as Skip: it is not asked again
        onPopInvokedWithResult: (did, _) {
          if (did && _done == null) BotApi.I.promoSkip().ignore();
        },
        child: LangBuilder(
          builder: (context) => Scaffold(
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: _done == null ? _ask() : _ok()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _ask() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: IconBubble(Icons.local_offer_rounded, size: 84, fg: VC.green)),
        const SizedBox(height: 20),
        Text(tx('Do you have a promo code?'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 23, height: 1.25, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(tx('Type it here if somebody gave you one. If not, just skip.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.4, color: VC.sub)),
        const SizedBox(height: 24),
        TextField(
          controller: _text,
          enabled: !_busy,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 24,
          textInputAction: TextInputAction.done,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: 1.5),
          onChanged: (_) {
            if (_err.isNotEmpty) setState(() => _err = '');
          },
          onSubmitted: (_) => _use(),
          decoration: InputDecoration(
            hintText: tx('Promo code'),
            hintStyle: TextStyle(color: VC.sub, fontWeight: FontWeight.w500, letterSpacing: 0),
            counterText: '',
            filled: true,
            fillColor: VC.card,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: VC.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _err.isEmpty ? VC.line : VC.red)),
          ),
        ),
        if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontWeight: FontWeight.w600))),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _use,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(tx('Use the code')),
        ),
        const SizedBox(height: 6),
        TextButton(onPressed: _busy ? null : _skip, style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)), child: Text(tx('Skip'), style: TextStyle(color: VC.sub, fontWeight: FontWeight.w700))),
      ]);

  Widget _ok() {
    final p = ((_done!['percent'] as num?) ?? 0).toInt();
    final until = ((_done!['until'] as num?) ?? 0).toInt();
    final days = until > 0 ? (DateTime.fromMillisecondsSinceEpoch(until).difference(DateTime.now()).inMinutes / 1440).ceil() : 0;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: IconBubble(Icons.check_rounded, size: 84, fg: VC.green)),
      const SizedBox(height: 20),
      Text(tx('Your code was added'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 23, height: 1.25, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text('${_done!['code'] ?? ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, letterSpacing: 1.5, fontWeight: FontWeight.w800, color: VC.green)),
      if (p > 0) ...[
        const SizedBox(height: 12),
        Text(tx('{p}% off your first package. Use it within {n} days on the Buy package page.', {'p': '$p', 'n': '$days'}), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.4, color: VC.sub)),
      ],
      const SizedBox(height: 26),
      FilledButton(onPressed: () => Navigator.of(context).pop(), style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), child: Text(tx('Continue'))),
    ]);
  }
}
