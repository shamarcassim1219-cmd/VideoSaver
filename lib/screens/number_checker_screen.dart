import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/risk.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

/// Number checker: type a number, get privacy-safe facts about it — country, likely carrier, line type,
/// its WhatsApp business profile (never a personal name/photo), and how many users reported it as a scam.
class NumberCheckerScreen extends StatefulWidget {
  const NumberCheckerScreen({super.key});
  @override
  State<NumberCheckerScreen> createState() => _NumberCheckerScreenState();
}

class _NumberCheckerScreenState extends State<NumberCheckerScreen> {
  final _c = TextEditingController();
  bool _busy = false;
  String _err = '';
  Map<String, dynamic>? _info;

  @override
  void initState() {
    super.initState();
    riskFirst(this, 'numcheck');
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final num = _c.text.trim();
    if (num.replaceAll(RegExp(r'[^0-9]'), '').length < 8) {
      setState(() => _err = tr('ncInvalid'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _err = '';
      _info = null;
    });
    try {
      final r = await BotApi.I.numInfo(num);
      if (!mounted) return;
      if (r['valid'] != true) {
        setState(() => _err = tr('ncInvalid'));
        return;
      }
      setState(() => _info = r);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message.isEmpty ? tr('ncErr') : e.message);
    } catch (_) {
      if (mounted) setState(() => _err = tr('ncErr'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _report() async {
    final info = _info;
    if (info == null) return;
    final reasonC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: VC.dialog,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(tr('ncReportTitle'), style: TextStyle(color: VC.text, fontWeight: FontWeight.w800, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('ncReportBody'), style: TextStyle(color: VC.sub, fontSize: 14, height: 1.4)),
            const SizedBox(height: 14),
            TextField(
              controller: reasonC,
              maxLength: 120,
              style: TextStyle(color: VC.text),
              decoration: InputDecoration(
                hintText: tr('ncReportReason'),
                counterText: '',
                filled: true,
                fillColor: VC.soft,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dctx, false), child: Text(tr('cancel'), style: TextStyle(color: VC.sub))),
          ElevatedButton(
            onPressed: () => Navigator.pop(dctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: VC.red, foregroundColor: Colors.white, elevation: 0),
            child: Text(tr('ncReport')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await BotApi.I.reportScamNumber(info['e164']?.toString() ?? _c.text.trim(), reasonC.text.trim());
      if (!mounted) return;
      _toast(context, tr('ncReportDone'));
      // reflect the new count in the open result
      final scam = Map<String, dynamic>.from((info['scam'] as Map?) ?? {});
      scam['reports'] = r['reports'] ?? ((scam['reports'] ?? 0) as num).toInt() + 1;
      setState(() => _info = {...info, 'scam': scam});
    } on BotError catch (e) {
      if (mounted) _toast(context, e.message.isEmpty ? tr('ncErr') : e.message);
    } catch (_) {
      if (mounted) _toast(context, tr('ncErr'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LangBuilder(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(tr('ncTitle'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            Text(tr('ncSub'), style: TextStyle(color: VC.sub, fontSize: 14.5, height: 1.4)),
            const SizedBox(height: 16),
            TextField(
              controller: _c,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
              style: TextStyle(color: VC.text, fontSize: 16),
              onSubmitted: (_) => _check(),
              decoration: InputDecoration(
                labelText: tr('ncHint'),
                hintText: tr('ncExample'),
                prefixIcon: Icon(Icons.phone_rounded, color: VC.sub),
                filled: true,
                fillColor: VC.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VC.line)),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _busy ? null : _check,
                icon: _busy
                    ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: VC.on))
                    : const Icon(Icons.travel_explore_rounded),
                label: Text(tr('ncCheck'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: VC.green,
                  foregroundColor: VC.on,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            if (_err.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: VC.red.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Icon(Icons.error_outline_rounded, color: VC.red, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_err, style: TextStyle(color: VC.red, fontSize: 14))),
                ]),
              ),
            ],
            if (_info != null) ...[
              const SizedBox(height: 18),
              _result(_info!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _result(Map<String, dynamic> r) {
    final risk = (r['risk'] as Map?) ?? {};
    final level = (risk['level'] ?? 'low').toString();
    final reasons = ((risk['reasons'] as List?) ?? []).map((e) => e.toString()).toList();
    final country = (r['country'] as Map?);
    final wa = (r['whatsapp'] as Map?);
    final scam = (r['scam'] as Map?) ?? {};
    final reports = ((scam['reports'] ?? 0) as num).toInt();
    final line = r['line']?.toString() ?? 'unknown';
    final carrier = r['carrier']?.toString();

    final riskColor = level == 'high' ? VC.red : level == 'medium' ? const Color(0xFFE08A00) : VC.green;
    final riskLabel = level == 'high' ? tr('ncRiskHigh') : level == 'medium' ? tr('ncRiskMedium') : tr('ncRiskLow');

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // risk banner
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: riskColor.withOpacity(0.12), borderRadius: BorderRadius.circular(16), border: Border.all(color: riskColor.withOpacity(0.35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(level == 'low' ? Icons.verified_user_rounded : Icons.warning_amber_rounded, color: riskColor, size: 22),
            const SizedBox(width: 8),
            Text('${tr('ncRisk')}: $riskLabel', style: TextStyle(color: riskColor, fontSize: 16, fontWeight: FontWeight.w800)),
          ]),
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...reasons.map((x) => Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• $x', style: TextStyle(color: VC.text, fontSize: 13.5, height: 1.3)),
                )),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      // facts card
      Container(
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: VC.line)),
        child: Column(children: [
          _row(Icons.tag_rounded, r['e164']?.toString() ?? '', bold: true),
          if (country != null) _row(Icons.public_rounded, '${tr('ncCountry')}: ${country['name']}${r['foreign'] == true ? ' · ${tr('ncForeign')}' : ''}'),
          _row(Icons.sim_card_rounded, '${tr('ncLine')}: ${line == 'mobile' ? tr('ncMobile') : line == 'fixed' ? tr('ncFixed') : tr('ncUnknown')}'),
          if (carrier != null && carrier.isNotEmpty) _row(Icons.cell_tower_rounded, '${tr('ncCarrier')}: $carrier'),
        ]),
      ),
      const SizedBox(height: 14),
      // WhatsApp card
      _waCard(wa),
      const SizedBox(height: 14),
      // scam reports
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: VC.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.report_gmailerrorred_rounded, color: reports > 0 ? VC.red : VC.sub, size: 20),
            const SizedBox(width: 8),
            Text(tr('ncScam'), style: TextStyle(color: VC.text, fontWeight: FontWeight.w700, fontSize: 15)),
          ]),
          const SizedBox(height: 6),
          Text(
            reports == 0 ? tr('ncScamNone') : reports == 1 ? tr('ncScamOne') : tr('ncScamN', {'n': '$reports'}),
            style: TextStyle(color: reports > 0 ? VC.red : VC.sub, fontSize: 14, fontWeight: reports > 0 ? FontWeight.w600 : FontWeight.w400),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _report,
            icon: const Icon(Icons.flag_rounded, size: 18),
            label: Text(tr('ncReport')),
            style: OutlinedButton.styleFrom(foregroundColor: VC.red, side: BorderSide(color: VC.red.withOpacity(0.5))),
          ),
        ]),
      ),
    ]);
  }

  Widget _waCard(Map? wa) {
    final onWa = wa != null && wa['onWa'] == true;
    final business = wa != null && wa['business'] == true;
    final notConnected = wa != null && wa['error'] == 'not_connected';
    final lookupFailed = wa == null || wa['error'] == 'lookup_failed';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: VC.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.chat_rounded, color: Color(0xFF25D366), size: 20),
          const SizedBox(width: 8),
          Text(tr('ncWhatsapp'), style: TextStyle(color: VC.text, fontWeight: FontWeight.w700, fontSize: 15)),
        ]),
        const SizedBox(height: 8),
        if (notConnected || lookupFailed)
          Text(tr('ncBotOff'), style: TextStyle(color: VC.sub, fontSize: 13.5))
        else ...[
          Row(children: [
            Icon(onWa ? Icons.check_circle_rounded : Icons.cancel_rounded, color: onWa ? const Color(0xFF25D366) : VC.sub, size: 18),
            const SizedBox(width: 6),
            Text(onWa ? tr('ncOnWa') : tr('ncNotWa'), style: TextStyle(color: VC.text, fontSize: 14)),
          ]),
          if (business) ...[
            const SizedBox(height: 10),
            Row(children: [
              Icon(Icons.storefront_rounded, color: VC.green, size: 18),
              const SizedBox(width: 6),
              Text(wa!['verified'] == true ? tr('ncVerified') : tr('ncBusiness'),
                  style: TextStyle(color: VC.green, fontSize: 14, fontWeight: FontWeight.w600)),
            ]),
            if ((wa['category']?.toString() ?? '').isNotEmpty) _kv(tr('ncCategory'), wa['category'].toString()),
            if ((wa['address']?.toString() ?? '').isNotEmpty) _kv(tr('ncAddress'), wa['address'].toString()),
            if ((wa['website'] as List?)?.isNotEmpty ?? false) _link(tr('ncWebsite'), (wa['website'] as List).first.toString()),
          ],
        ],
      ]),
    );
  }

  Widget _row(IconData ic, String text, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Icon(ic, color: VC.sub, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: VC.text, fontSize: 14.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
        ]),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 80, child: Text(k, style: TextStyle(color: VC.sub, fontSize: 13))),
          Expanded(child: Text(v, style: TextStyle(color: VC.text, fontSize: 13.5))),
        ]),
      );

  Widget _link(String k, String url) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 80, child: Text(k, style: TextStyle(color: VC.sub, fontSize: 13))),
          Expanded(
            child: InkWell(
              onTap: () async {
                final u = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
                if (u != null) await launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
              },
              child: Text(url, style: const TextStyle(color: Color(0xFF007AFF), fontSize: 13.5, decoration: TextDecoration.underline)),
            ),
          ),
        ]),
      );
}
