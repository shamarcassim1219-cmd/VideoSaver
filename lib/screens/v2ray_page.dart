import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/native.dart';
import '../core/theme.dart';
import 'buy_screen.dart';

/// V2Ray: the VPN that runs on Shamar's own VPS. The user picks a package, the app makes a config, and they connect by copying it
/// into NetMod (the app's own tunnel comes later). Hidden until the "v2ray" remote flag and Shamar's admin switch are both on.
class V2RayPage extends StatefulWidget {
  const V2RayPage({super.key});
  @override
  State<V2RayPage> createState() => _V2RayPageState();
}

class _V2RayPageState extends State<V2RayPage> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _loading = true, _busy = false;
  String _pkg = 'normal', _sim = 'other';
  final _name = TextEditingController();

  static const _packages = [
    ('normal', 'Normal', Icons.signal_cellular_alt_rounded),
    ('zoom', 'Zoom', Icons.videocam_rounded),
    ('youtube', 'YouTube', Icons.smart_display_rounded),
    ('whatsapp', 'WhatsApp', Icons.chat_rounded),
    ('facebook', 'Facebook', Icons.groups_rounded),
    ('games', 'Games', Icons.sports_esports_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _load();
    _findSim();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _findSim() async {
    final s = (await Native.sim()).toLowerCase();
    final sim = s.contains('dialog')
        ? 'dialog'
        : s.contains('mobitel') || s.contains('slt')
            ? 'mobitel'
            : s.contains('hutch')
                ? 'hutch'
                : s.contains('airtel')
                    ? 'airtel'
                    : 'other';
    if (mounted) setState(() => _sim = sim);
  }

  Future<void> _load() async {
    try {
      final r = await BotApi.I.v2ray();
      if (!mounted) return;
      setState(() {
        _d = r;
        _error = null;
        final p = '${r['package'] ?? ''}';
        if (p.isNotEmpty) _pkg = p;
        if (_name.text.isEmpty && '${r['name'] ?? ''}'.isNotEmpty) _name.text = '${r['name']}';
      });
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _make() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await BotApi.I.v2rayMake(_pkg, _sim, _name.text.trim());
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _d = r);
    } catch (e) {
      if (mounted) _toast(_err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _copy() {
    final c = '${_d?['config'] ?? ''}';
    if (c.isEmpty) return;
    Clipboard.setData(ClipboardData(text: c));
    HapticFeedback.selectionClick();
    _toast(tx('Copied. Paste it in NetMod.'));
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  String _err(Object e) => e is BotError ? tx(e.message) : tx('Something went wrong. Please try again.');

  static String _gb(num b) {
    final g = b / (1024 * 1024 * 1024);
    if (g >= 10) return '${g.round()}';
    if (g >= 1) return g.toStringAsFixed(1);
    return '${(b / (1024 * 1024)).round()} MB';
  }

  int _daysLeft(num endsAt, num now) => (((endsAt - now) / 86400000).ceil()).clamp(0, 9999);

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Scaffold(
          backgroundColor: VC.bg,
          appBar: AppBar(title: const Text('V2Ray', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 40), children: _body()),
                ),
        ),
      );

  List<Widget> _body() {
    final d = _d;
    if (d == null) return [_card(child: Text(_error ?? tx('Something went wrong. Please try again.'), style: TextStyle(color: VC.sub)))];
    if (d['on'] != true) return [_notReady()];
    final config = '${d['config'] ?? ''}';
    if (config.isNotEmpty && d['off'] != true) return _connected(d, config);
    if (d['off'] == true) return _usedUp(d);
    return _pick(d);
  }

  // ---------- the service is not switched on yet ----------
  Widget _notReady() => _card(
        child: Column(children: [
          const _Bubble(Icons.vpn_lock_rounded, big: true),
          const SizedBox(height: 14),
          Text(tx('Coming soon'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: VC.text)),
          const SizedBox(height: 4),
          Text(tx('Your own fast VPN. Almost ready.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: VC.sub)),
        ]),
      );

  // ---------- pick a package and make a config ----------
  List<Widget> _pick(Map<String, dynamic> d) => [
        _card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.only(left: 4, bottom: 13), child: Text(tx('Your package'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: VC.text))),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 9,
              crossAxisSpacing: 9,
              childAspectRatio: 1.05,
              children: [for (final p in _packages) _pkgTile(p.$1, tx(p.$2), p.$3)],
            ),
            const SizedBox(height: 13),
            TextField(
              controller: _name,
              maxLength: 40,
              style: TextStyle(color: VC.text),
              decoration: InputDecoration(
                hintText: tx('Your name'),
                hintStyle: TextStyle(color: VC.sub),
                counterText: '',
                filled: true,
                fillColor: VC.bg,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            _bigButton(tx('Start'), _make),
          ]),
        ),
        _limitRow(d),
        _proRow(d),
      ];

  Widget _pkgTile(String k, String name, IconData icon) {
    final on = _pkg == k;
    return Material(
      color: on ? null : VC.soft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy ? null : () => setState(() => _pkg = k),
        child: Ink(
          decoration: on ? const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFBF4E8), Color(0xFFD9C6A7)])) : null,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 26, color: on ? Look.ink : VC.icon),
            const SizedBox(height: 8),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Look.ink : VC.text)),
          ]),
        ),
      ),
    );
  }

  // ---------- connected: the config to copy, and the usage ----------
  List<Widget> _connected(Map<String, dynamic> d, String config) {
    final proto = '${d['protocol'] ?? 'vless'}'.toUpperCase();
    return [
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('${d['name'] ?? 'Zonara'}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: VC.text))),
            Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4), decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(99)), child: Text(proto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VC.icon))),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: VC.bg, borderRadius: BorderRadius.circular(16)),
            child: SelectableText(config, maxLines: 3, style: TextStyle(fontSize: 13, height: 1.5, color: VC.icon)),
          ),
          const SizedBox(height: 12),
          _bigButton(tx('Copy for NetMod'), _copy),
        ]),
      ),
      _usageCard(d),
      _card(
        pad: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: [
          _row(Icons.change_circle_rounded, tx('Change package'), onTap: () => setState(() => _d = {..._d!, 'config': null, 'off': false})),
          _line(),
          _row(Icons.autorenew_rounded, tx('New config'), sub: tx('The old one stops'), onTap: _make),
        ]),
      ),
    ];
  }

  // ---------- free used up ----------
  List<Widget> _usedUp(Map<String, dynamic> d) {
    final data = d['offWhy'] == 'data';
    return [
      _card(
        child: Column(children: [
          const _Bubble(Icons.lock_rounded, big: true),
          const SizedBox(height: 14),
          Text(data ? tx('Data is used up') : tx('Time is over'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: VC.text)),
          const SizedBox(height: 4),
          Text(tx('Get Pro for more, or wait for next month.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: VC.sub)),
        ]),
      ),
      _usageCard(d),
      _proRow(d, big: true),
    ];
  }

  // ---------- small pieces ----------
  Widget _usageCard(Map<String, dynamic> d) {
    final used = (d['usedBytes'] as num?) ?? 0, cap = (d['cap'] as num?) ?? 1, now = (d['now'] as num?) ?? 0, endsAt = (d['endsAt'] as num?) ?? 0;
    final f = (used / cap).clamp(0.0, 1.0), left = _daysLeft(endsAt, now);
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(_gb(used), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: VC.text)),
          Padding(padding: const EdgeInsets.only(left: 6, bottom: 3), child: Text(tx('of') + ' ${_gb(cap)} GB', style: TextStyle(fontSize: 13, color: VC.sub))),
          const Spacer(),
          Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4), decoration: BoxDecoration(color: VC.greenSoft, borderRadius: BorderRadius.circular(99)), child: Text('$left ${left == 1 ? tx('day left') : tx('days left')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VC.icon))),
        ]),
        const SizedBox(height: 11),
        ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: f, minHeight: 10, backgroundColor: VC.soft, valueColor: AlwaysStoppedAnimation(VC.icon))),
      ]),
    );
  }

  Widget _limitRow(Map<String, dynamic> d) {
    final free = (d['free'] as Map?) ?? const {};
    return _card(
      child: Row(children: [
        Expanded(child: Text('${free['gb'] ?? 20} GB, ${free['days'] ?? 14} ${tx('days')}', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: VC.text))),
        Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4), decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(99)), child: Text(tx('Free'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VC.sub))),
      ]),
    );
  }

  Widget _proRow(Map<String, dynamic> d, {bool big = false}) {
    if (d['pro'] == true) return const SizedBox.shrink();
    final pro = (d['proPlan'] as Map?) ?? const {};
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Premium', style: TextStyle(fontSize: big ? 19 : 15.5, fontWeight: FontWeight.w700, color: VC.text))),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFDF95), Color(0xFFE0A02B)]), borderRadius: BorderRadius.circular(99)), child: const Text('PREMIUM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF33240A), letterSpacing: .5))),
        ]),
        if (big) ...[
          const SizedBox(height: 12),
          Text('${pro['gb'] ?? 100} GB ${tx('every month')}', style: TextStyle(fontSize: 14.5, color: VC.text)),
          const SizedBox(height: 14),
          _bigButton(tx('Get Premium'), () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BuyScreen()))),
        ] else
          Padding(padding: const EdgeInsets.only(top: 2), child: Text('${pro['gb'] ?? 100} GB ${tx('every month')}', style: TextStyle(fontSize: 13, color: VC.sub))),
      ]),
    );
  }

  Widget _card({required Widget child, EdgeInsets pad = const EdgeInsets.all(16)}) => Container(
        margin: const EdgeInsets.only(bottom: 13),
        padding: pad,
        decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white.withAlpha(VC.dark ? 13 : 0))),
        child: child,
      );

  Widget _row(IconData icon, String title, {String sub = '', VoidCallback? onTap}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            _Bubble(icon),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: VC.text)),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: VC.sub)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: VC.chevron),
          ]),
        ),
      );

  Widget _line() => Divider(height: 1, color: VC.rowLine);

  Widget _bigButton(String label, VoidCallback onTap) => SizedBox(
        height: 52,
        child: FilledButton(
          onPressed: _busy ? null : onTap,
          style: FilledButton.styleFrom(backgroundColor: VC.icon, foregroundColor: Look.ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99))),
          child: _busy ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Look.ink)) : Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      );
}

class _Bubble extends StatelessWidget {
  final IconData icon;
  final bool big;
  const _Bubble(this.icon, {this.big = false});
  @override
  Widget build(BuildContext context) => Container(
        width: big ? 74 : 38,
        height: big ? 74 : 38,
        decoration: BoxDecoration(color: VC.soft, shape: BoxShape.circle),
        child: Icon(icon, size: big ? 36 : 19, color: VC.icon),
      );
}
