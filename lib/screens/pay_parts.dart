import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/lang.dart';
import '../core/look.dart';
import '../core/theme.dart';

/// The parts that the Buy page and the top-up page share.

IconData payIcon(String kind) => switch (kind) {
      'bank' => Icons.account_balance_rounded,
      'cash' => Icons.payments_rounded,
      'crypto' => Icons.currency_bitcoin_rounded,
      'wallet' => Icons.account_balance_wallet_rounded,
      _ => Icons.credit_card_rounded,
    };

InputDecoration payField(String hint, IconData icon) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: VC.card,
      prefixIcon: Icon(icon),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: VC.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: VC.line)),
    );

Future<Uint8List?> pickSlip() async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 2400, imageQuality: 75);
  return x?.readAsBytes();
}

/// Package - Pay - Done, on top of the page.
class PaySteps extends StatelessWidget {
  final int at; // 0, 1, 2
  const PaySteps(this.at, {super.key});
  @override
  Widget build(BuildContext context) {
    final names = [tx('Package'), tx('Pay'), tr('done')];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 14),
      child: Row(children: [
        for (var i = 0; i < 3; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
              child: Column(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  height: 5,
                  decoration: BoxDecoration(color: i <= at ? VC.green : VC.line, borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(height: 6),
                Text(names[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: i == at ? FontWeight.w800 : FontWeight.w500, color: i <= at ? VC.text : VC.sub)),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// One way to pay. The chosen one opens and shows [child].
class PayWay extends StatelessWidget {
  final IconData icon;
  final String name, sub;
  final bool on;
  final VoidCallback onTap;
  final Widget? child;
  const PayWay({super.key, required this.icon, required this.name, this.sub = '', required this.on, required this.onTap, this.child});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: VC.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: on ? VC.green : VC.line, width: on ? 2 : 1)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(color: on ? VC.green : VC.greenSoft, borderRadius: BorderRadius.circular(15)),
                    child: Icon(icon, color: on ? VC.on : VC.green),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                      if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 13, color: VC.sub)),
                    ]),
                  ),
                  Icon(on ? Icons.check_circle_rounded : Icons.circle_outlined, color: on ? VC.green : VC.chevron, size: 26),
                ]),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: on && child != null ? Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: child) : const SizedBox(width: double.infinity),
            ),
          ]),
        ),
      );
}

/// Where the money goes: every line can be copied.
class PayDetails extends StatelessWidget {
  final Map<String, dynamic> method;
  const PayDetails(this.method, {super.key});
  @override
  Widget build(BuildContext context) {
    final note = (method['note'] ?? '').toString();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(color: VC.greenSoft.withAlpha(VC.dark ? 90 : 130), borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final f in ((method['fields'] as List?) ?? []).whereType<Map>())
          if ('${f['value'] ?? ''}'.isNotEmpty) _row(context, '${f['label'] ?? ''}', '${f['value']}'),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(0, 6, 10, 8), child: Text(note, style: TextStyle(fontSize: 13, color: VC.sub))),
      ]),
    );
  }

  Widget _row(BuildContext context, String label, String value) => Row(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (label.isNotEmpty) Text(label, style: TextStyle(fontSize: 12, color: VC.sub)),
              Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        IconButton(
          tooltip: tx('Copy'),
          icon: Icon(Icons.copy_rounded, size: 19, color: VC.green),
          onPressed: () {
            HapticFeedback.selectionClick();
            Clipboard.setData(ClipboardData(text: value));
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(tr('copied'))));
          },
        ),
      ]);
}

class RefField extends StatelessWidget {
  final TextEditingController c;
  const RefField(this.c, {super.key});
  @override
  Widget build(BuildContext context) => TextField(
        controller: c,
        textCapitalization: TextCapitalization.characters,
        keyboardType: TextInputType.visiblePassword, // plain English keyboard (no Sinhala / Tamil letters)
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9 \-_./]'))],
        decoration: payField(tr('refNo'), Icons.tag_rounded),
      );
}

class SlipBox extends StatelessWidget {
  final Uint8List? slip;
  final VoidCallback onTap;
  const SlipBox({super.key, required this.slip, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: VC.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: slip == null ? VC.line : VC.green)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: slip == null
              ? SizedBox(
                  height: 58,
                  child: Row(children: [
                    const SizedBox(width: 14),
                    Icon(Icons.add_photo_alternate_rounded, color: VC.green),
                    const SizedBox(width: 12),
                    Expanded(child: Text(tr('addSlip'), style: const TextStyle(fontWeight: FontWeight.w600))),
                  ]),
                )
              : Stack(children: [
                  Image.memory(slip!, fit: BoxFit.cover, height: 220, width: double.infinity),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                      child: Text(tr('changeSlip'), style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
        ),
      );
}

/// An offer the admin made for everybody: a ticket with Claim. Claimed, it shows the code and a switch.
class PromoTicket extends StatelessWidget {
  final String title, code;
  final int percent;
  final bool claimed, busy, on;
  final VoidCallback? onClaim;
  final ValueChanged<bool>? onSwitch;
  const PromoTicket({super.key, required this.percent, this.title = '', this.code = '', this.claimed = false, this.busy = false, this.on = true, this.onClaim, this.onSwitch});
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: _Ticket(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: claimed && !on ? [VC.chevron, VC.chevron] : Look.card),
          ),
          child: Row(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('$percent%', style: const TextStyle(color: VC.onCard, fontSize: 34, height: 1, letterSpacing: -1.2, fontWeight: FontWeight.w900)),
              const Text('OFF', style: TextStyle(color: VC.onCard, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 2)),
            ]),
            const SizedBox(width: 24),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title.isNotEmpty ? title : tx('Promo code'), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VC.onCard, fontSize: 16, fontWeight: FontWeight.w800)),
                if (claimed) Text(code, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: VC.onCardSub, fontSize: 13, fontWeight: FontWeight.w700)),
              ]),
            ),
            const SizedBox(width: 8),
            claimed
                ? Switch(value: on, thumbColor: const WidgetStatePropertyAll(Color(0xFFF5EADA)), trackColor: WidgetStatePropertyAll(VC.onCard.withAlpha(on ? 255 : 90)), onChanged: onSwitch)
                : FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: VC.onCard, disabledBackgroundColor: VC.onCardSub, foregroundColor: const Color(0xFFF5EADA), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 20)),
                    onPressed: busy ? null : onClaim,
                    child: Text(tx('Claim'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
          ]),
        ),
      );
}

class _Ticket extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    const cut = 104.0, r = 9.0;
    final box = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(24)));
    final holes = Path()
      ..addOval(Rect.fromCircle(center: const Offset(cut, 0), radius: r))
      ..addOval(Rect.fromCircle(center: Offset(cut, s.height), radius: r));
    return Path.combine(PathOperation.difference, box, holes);
  }

  @override
  bool shouldReclip(_) => false;
}
