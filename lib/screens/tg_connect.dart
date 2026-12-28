import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/lang.dart';
import '../core/pill_nav.dart';
import '../core/theme.dart';

/// Flag, name, dial code. Sri Lanka and the places where most people from there live come first.
const tgCountries = <(String, String, String)>[
  ('🇱🇰', 'Sri Lanka', '94'), ('🇦🇪', 'UAE', '971'), ('🇸🇦', 'Saudi Arabia', '966'), ('🇶🇦', 'Qatar', '974'), ('🇰🇼', 'Kuwait', '965'), ('🇴🇲', 'Oman', '968'), ('🇧🇭', 'Bahrain', '973'),
  ('🇮🇳', 'India', '91'), ('🇲🇻', 'Maldives', '960'), ('🇰🇷', 'South Korea', '82'), ('🇯🇵', 'Japan', '81'), ('🇲🇾', 'Malaysia', '60'), ('🇸🇬', 'Singapore', '65'), ('🇦🇺', 'Australia', '61'),
  ('🇳🇿', 'New Zealand', '64'), ('🇬🇧', 'United Kingdom', '44'), ('🇺🇸', 'USA / Canada', '1'), ('🇮🇹', 'Italy', '39'), ('🇫🇷', 'France', '33'), ('🇩🇪', 'Germany', '49'), ('🇨🇭', 'Switzerland', '41'),
  ('🇳🇴', 'Norway', '47'), ('🇸🇪', 'Sweden', '46'), ('🇨🇾', 'Cyprus', '357'), ('🇷🇴', 'Romania', '40'), ('🇵🇱', 'Poland', '48'), ('🇷🇺', 'Russia', '7'), ('🇹🇷', 'Turkey', '90'), ('🇮🇱', 'Israel', '972'),
  ('🇱🇧', 'Lebanon', '961'), ('🇯🇴', 'Jordan', '962'), ('🇵🇰', 'Pakistan', '92'), ('🇧🇩', 'Bangladesh', '880'), ('🇳🇵', 'Nepal', '977'), ('🇹🇭', 'Thailand', '66'), ('🇻🇳', 'Vietnam', '84'),
  ('🇮🇩', 'Indonesia', '62'), ('🇵🇭', 'Philippines', '63'), ('🇨🇳', 'China', '86'), ('🇭🇰', 'Hong Kong', '852'), ('🇿🇦', 'South Africa', '27'), ('🇳🇬', 'Nigeria', '234'), ('🇰🇪', 'Kenya', '254'),
];

/// The full number from the chosen country and what was typed: "077 123 4567", "771234567" and "+94771234567" are the same.
String tgNumber(String dial, String typed) {
  final t = typed.trim(), d = t.replaceAll(RegExp(r'\D'), '');
  if (t.startsWith('+')) return d;
  if (d.startsWith('00')) return d.substring(2);
  final rest = d.replaceFirst(RegExp(r'^0+'), '');
  return rest.startsWith(dial) && rest.length > dial.length + 7 ? rest : '$dial$rest';
}

/// Connecting the own Telegram account: number, code, and the 2-step password when there is one.
class TgConnect extends StatefulWidget {
  final String step, err; // phone, code, password
  final bool busy;
  final Future<void> Function(String step, String value) onNext;
  final VoidCallback onRestart;
  const TgConnect({super.key, required this.step, required this.err, required this.busy, required this.onNext, required this.onRestart});
  @override
  State<TgConnect> createState() => _TgConnectState();
}

class _TgConnectState extends State<TgConnect> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  final _phone = TextEditingController(), _code = TextEditingController(), _pw = TextEditingController();
  var _land = tgCountries.first;
  bool _mine = false, _hide = true;
  String _sent = ''; // the number the code went to
  int _wait = 0;
  Timer? _t;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _a.value = 0 : _a.repeat();
  }

  @override
  void didUpdateWidget(TgConnect old) {
    super.didUpdateWidget(old);
    if (old.step != widget.step && widget.step == 'code') _count();
    // a wrong code goes away by itself, so the new one can be typed at once
    if (widget.err.isNotEmpty && old.busy && !widget.busy) _code.clear();
  }

  @override
  void dispose() {
    _t?.cancel();
    _a.dispose();
    _phone.dispose();
    _code.dispose();
    _pw.dispose();
    super.dispose();
  }

  void _count() {
    _t?.cancel();
    _wait = 60;
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || --_wait <= 0) t.cancel();
      if (mounted) setState(() {});
    });
  }

  bool get _numberOk {
    final n = tgNumber(_land.$3, _phone.text);
    return n.length >= 9 && n.length <= 15;
  }

  void _typedNumber(String v) {
    // a pasted number with its country: the flag follows
    if (v.trim().startsWith('+')) {
      final d = v.replaceAll(RegExp(r'\D'), '');
      final l = [for (final c in tgCountries) if (d.startsWith(c.$3)) c]..sort((a, b) => b.$3.length - a.$3.length);
      if (l.isNotEmpty && d.length >= 10) {
        _land = l.first;
        _phone.text = d.substring(l.first.$3.length);
        _phone.selection = TextSelection.collapsed(offset: _phone.text.length);
      }
    }
    setState(() {});
  }

  Future<void> _sendNumber() async {
    if (!_numberOk || !_mine || widget.busy) return;
    _sent = tgNumber(_land.$3, _phone.text);
    _code.clear();
    await widget.onNext('phone', _sent);
  }

  Future<void> _again() async {
    if (_wait > 0 || widget.busy || _sent.isEmpty) return;
    _code.clear();
    _count();
    await widget.onNext('phone', _sent);
  }

  void _typedCode(String v) {
    setState(() {});
    if (v.length == 5 && !widget.busy) widget.onNext('code', v);
  }

  Future<void> _pickLand() async {
    final find = TextEditingController();
    final c = await showModalBottomSheet<(String, String, String)>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final q = find.text.trim().toLowerCase().replaceAll('+', '');
        final l = [for (final x in tgCountries) if (q.isEmpty || x.$2.toLowerCase().contains(q) || x.$3.startsWith(q)) x];
        return SizedBox(
          height: MediaQuery.sizeOf(c).height * .75,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: find,
                onChanged: (_) => set(() {}),
                decoration: InputDecoration(hintText: tx('Search'), filled: true, fillColor: VC.soft, isDense: true, prefixIcon: const Icon(Icons.search_rounded), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
              ),
            ),
            Expanded(
              child: ListView(children: [
                for (final x in l)
                  ListTile(
                    leading: Text(x.$1, style: const TextStyle(fontSize: 26)),
                    title: Text(x.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                    trailing: Text('+${x.$3}', style: TextStyle(color: VC.sub, fontWeight: FontWeight.w600)),
                    onTap: () => Navigator.pop(c, x),
                  ),
                // a country that is not in the list works too
                if (l.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tx('Write your number with + and the country code.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub))),
              ]),
            ),
          ]),
        );
      }),
    );
    if (c != null && mounted) setState(() => _land = c);
  }

  // ---------------- looks ----------------
  Widget _logo() => SizedBox(
        height: 172,
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) {
            final up = math.sin(_a.value * 2 * math.pi);
            return Stack(alignment: Alignment.center, children: [
              for (var i = 0; i < 3; i++)
                Builder(builder: (_) {
                  final p = (_a.value + i / 3) % 1;
                  return Opacity(
                    opacity: (1 - p) * .5,
                    child: Container(width: 92 + 80 * p, height: 92 + 80 * p, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF2AABEE), width: 1.6))),
                  );
                }),
              Transform.translate(
                offset: Offset(0, 4 * up),
                child: Container(
                  width: 92,
                  height: 92,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF37BBFE), Color(0xFF1E96D6)]),
                    boxShadow: [BoxShadow(color: Color(0x552AABEE), blurRadius: 26, offset: Offset(0, 10))],
                  ),
                  child: Transform.rotate(angle: -.42 + .05 * up, child: const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.send_rounded, color: Colors.white, size: 44))),
                ),
              ),
            ]);
          },
        ),
      );

  /// Which of the steps it is.
  Widget _dots() {
    final at = widget.step == 'phone' ? 0 : widget.step == 'code' ? 1 : 2;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (var i = 0; i < (at == 2 ? 3 : 2); i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: i == at ? 26 : 8,
          height: 8,
          decoration: BoxDecoration(color: i <= at ? VC.green : VC.line, borderRadius: BorderRadius.circular(4)),
        ),
    ]);
  }

  BoxDecoration _field(bool on) => BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(20), border: Border.all(color: on ? VC.green : Colors.transparent, width: 1.6));

  Widget _number() => Column(key: const ValueKey('s-phone'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 62,
          decoration: _field(_phone.text.isNotEmpty),
          child: Row(children: [
            InkWell(
              key: const ValueKey('land'),
              borderRadius: BorderRadius.circular(20),
              onTap: widget.busy ? null : _pickLand,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                child: Row(children: [Text(_land.$1, style: const TextStyle(fontSize: 21)), const SizedBox(width: 6), Text('+${_land.$3}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)), Icon(Icons.expand_more_rounded, size: 19, color: VC.sub)]),
              ),
            ),
            Container(width: 1, height: 28, color: VC.line),
            Expanded(
              child: TextField(
                key: const ValueKey('phone'),
                controller: _phone,
                enabled: !widget.busy,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumberNational],
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d+ ()-]')), LengthLimitingTextInputFormatter(22)],
                onChanged: _typedNumber,
                onSubmitted: (_) => _sendNumber(),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: .6),
                decoration: InputDecoration(hintText: '77 123 4567', hintStyle: TextStyle(color: VC.chevron, fontWeight: FontWeight.w500), filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, disabledBorder: InputBorder.none, contentPadding: const EdgeInsets.symmetric(horizontal: 14)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        InkWell(
          key: const ValueKey('mine'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => _mine = !_mine),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 26,
                height: 26,
                decoration: BoxDecoration(shape: BoxShape.circle, color: _mine ? VC.green : null, border: Border.all(color: _mine ? VC.green : VC.chevron, width: 1.6)),
                child: _mine ? Icon(Icons.check_rounded, size: 17, color: VC.on) : null,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(tx('This is my own account. The server keeps its login key, encrypted.'), style: TextStyle(fontSize: 13.5, height: 1.35, color: VC.sub))),
            ]),
          ),
        ),
        _error(),
        const SizedBox(height: 14),
        GreenButton(tx('Continue'), busy: widget.busy, onPressed: _numberOk && _mine ? _sendNumber : null),
      ]);

  Widget _boxes() => Column(key: const ValueKey('s-code'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 66,
          child: Stack(children: [
            IgnorePointer(
              child: Row(children: [
                for (var i = 0; i < 5; i++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: EdgeInsets.only(right: i == 4 ? 0 : 9),
                      height: 66,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: VC.soft,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: widget.err.isNotEmpty && _code.text.isEmpty ? VC.red : i <= _code.text.length ? VC.green : Colors.transparent, width: 1.6),
                      ),
                      child: Text(i < _code.text.length ? _code.text[i] : '', style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
                    ),
                  ),
              ]),
            ),
            // the real field lies over the boxes: typing, pasting and the keyboard's own code all work
            Positioned.fill(
              child: Opacity(
                opacity: 0,
                child: TextField(
                  key: const ValueKey('code'),
                  controller: _code,
                  autofocus: true,
                  readOnly: widget.busy,
                  showCursor: false,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                  onChanged: _typedCode,
                  expands: true,
                  maxLines: null,
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ),
            ),
          ]),
        ),
        _error(),
        const SizedBox(height: 18),
        if (widget.busy)
          SizedBox(height: 48, child: Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: VC.green))))
        else
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(onPressed: widget.onRestart, child: Text(tx('Change number'))),
            const SizedBox(width: 6),
            TextButton(onPressed: _wait > 0 ? null : _again, child: Text(_wait > 0 ? tx('Send again in {n}', {'n': '$_wait'}) : tx('Send again'))),
          ]),
      ]);

  Widget _password() => Column(key: const ValueKey('s-password'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 62,
          decoration: _field(true),
          alignment: Alignment.center,
          child: TextField(
            key: const ValueKey('password'),
            controller: _pw,
            autofocus: true,
            enabled: !widget.busy,
            obscureText: _hide,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            onChanged: (_) => setState(() {}),
            onSubmitted: (v) => v.isEmpty ? null : widget.onNext('password', v),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              hintText: tx('Telegram password'),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              contentPadding: const EdgeInsets.fromLTRB(18, 18, 8, 14),
              suffixIcon: IconButton(onPressed: () => setState(() => _hide = !_hide), icon: Icon(_hide ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: VC.sub)),
            ),
          ),
        ),
        _error(),
        const SizedBox(height: 18),
        GreenButton(tx('Continue'), busy: widget.busy, onPressed: _pw.text.isEmpty ? null : () => widget.onNext('password', _pw.text)),
        const SizedBox(height: 6),
        TextButton(onPressed: widget.busy ? null : widget.onRestart, child: Text(tx('Start again'))),
      ]);

  Widget _error() => AnimatedSize(
        duration: const Duration(milliseconds: 180),
        child: widget.err.isEmpty ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 12), child: Text(widget.err, textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontWeight: FontWeight.w600))),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.step, small = MediaQuery.viewInsetsOf(context).bottom > 0; // the keyboard is open: the picture makes room
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(22, 4, 22, PillNav.space(context) + 14),
      children: [
        AnimatedSize(duration: const Duration(milliseconds: 220), child: small ? const SizedBox(height: 8, width: double.infinity) : _logo()),
        Text(s == 'phone' ? tx('Connect Telegram') : s == 'code' ? tx('Enter the code') : tx('Your password'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.4)),
        const SizedBox(height: 6),
        Text(
          s == 'phone' ? tx('All your chats, with more tools') : s == 'code' ? tx('It is in your Telegram app') : tx('The 2-step password of Telegram'),
          textAlign: TextAlign.center,
          style: TextStyle(color: VC.sub, fontSize: 15),
        ),
        const SizedBox(height: 16),
        _dots(),
        const SizedBox(height: 22),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(.08, 0), end: Offset.zero).animate(a), child: c)),
          layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [if (now != null) now]),
          child: s == 'phone' ? _number() : s == 'code' ? _boxes() : _password(),
        ),
      ],
    );
  }
}
