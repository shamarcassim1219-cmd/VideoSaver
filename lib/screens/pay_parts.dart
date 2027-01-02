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

/// The strong button in the colour of the plan: gold for Premium, platinum for Pro.
class PlanButton extends StatelessWidget {
  final String label;
  final bool gold, busy;
  final VoidCallback? onPressed;
  const PlanButton(this.label, {super.key, required this.gold, this.busy = false, this.onPressed});
  @override
  Widget build(BuildContext context) {
    final ink = gold ? const Color(0xFF3A2605) : const Color(0xFF17283B);
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          height: 56,
          width: double.infinity,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), gradient: LinearGradient(colors: gold ? const [Color(0xFFFFE3A3), Color(0xFFE0A93A)] : VC.dark ? const [Color(0xFFF4F9FF), Color(0xFFA9C8EA)] : const [Color(0xFFD5E6F9), Color(0xFF9CC0E8)])),
          child: InkWell(
            onTap: busy ? null : onPressed,
            child: Center(
              child: busy
                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: ink))
                  : Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: ink)))),
            ),
          ),
        ),
      ),
    );
  }
}

/// The ways to pay side by side; (number, icon, name).
class PayTiles extends StatelessWidget {
  final List<(int, IconData, String)> ways;
  final int at;
  final ValueChanged<int> onTap;
  const PayTiles({super.key, required this.ways, required this.at, required this.onTap});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final cols = ways.length == 1 ? 1 : ways.length == 2 || ways.length == 4 || b.maxWidth < 300 ? 2 : 3;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (i, icon, name) in ways)
            SizedBox(
              width: (b.maxWidth - 10 * (cols - 1)) / cols,
              child: Semantics(
                button: true,
                selected: i == at,
                child: Material(
                  color: i == at ? VC.greenSoft : VC.card,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: i == at ? VC.green : VC.line, width: i == at ? 2 : 1)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onTap(i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 15, 8, 13),
                      child: Column(children: [
                        Icon(icon, size: 27, color: i == at ? VC.green : VC.sub),
                        const SizedBox(height: 8),
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: VC.text)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]);
      });
}

/// Paying by hand, one step under the other: send the money, write its number, add the slip.
class PayForm extends StatelessWidget {
  final Map<String, dynamic> method;
  final TextEditingController ref;
  final Uint8List? slip;
  final VoidCallback onSlip;
  const PayForm({super.key, required this.method, required this.ref, required this.slip, required this.onSlip});
  @override
  Widget build(BuildContext context) {
    final steps = [
      (tx('Send the money here'), PayDetails(method) as Widget),
      (tx('Write the reference number'), RefField(ref)),
      if (method['needSlip'] != false) (tx('Slip photo'), SlipBox(slip: slip, onTap: onSlip)),
    ];
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, (title, body)) in steps.indexed) ...[
          if (i > 0) const SizedBox(height: 18),
          Row(children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle),
              child: Text('${i + 1}', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: VC.on)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: VC.text))),
          ]),
          const SizedBox(height: 10),
          body,
        ],
      ]),
    );
  }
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
