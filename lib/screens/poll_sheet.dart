import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/account_api.dart';
import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/look.dart';
import '../core/theme.dart';

/// "What should come next?": a question Shamar asks everybody. It comes up by itself once, and once more three days later when it was
/// closed without a vote. How many voted for what is seen in Shamar only.
class PollAsk {
  PollAsk._();
  static bool _busy = false;
  static bool later = false; // something else came up at this start: next time

  static Future<void> check(BuildContext Function() ctx, bool Function() alive) async {
    if (_busy || later || !AccountApi.I.loggedIn) return;
    _busy = true;
    try {
      final d = ((await BotApi.I.poll())['poll'] as Map?)?.cast<String, dynamic>();
      if (d == null || (d['options'] as List?)?.isNotEmpty != true) return;
      final p = await SharedPreferences.getInstance(), key = 'poll_${d['id']}', was = (p.getString(key) ?? '0 0').split(' ');
      final n = int.tryParse(was.first) ?? 0, at = int.tryParse(was.last) ?? 0, now = DateTime.now().millisecondsSinceEpoch;
      if (n >= 2 || n == 1 && now - at < 3 * 86400000) return;
      if (!alive()) return;
      final c = ctx();
      if (!c.mounted || !(ModalRoute.of(c)?.isCurrent ?? true)) return; // something else is open
      await p.setString(key, '${n + 1} $now');
      if (!c.mounted) return;
      await showModalBottomSheet<void>(
        context: c,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => PollSheet(d),
      );
    } catch (_) {
      // no net, or a server that has no polls yet
    } finally {
      _busy = false;
    }
  }
}

class PollSheet extends StatefulWidget {
  final Map<String, dynamic> d;
  const PollSheet(this.d, {super.key});
  @override
  State<PollSheet> createState() => _PollSheetState();
}

class _PollSheetState extends State<PollSheet> {
  final _text = TextEditingController();
  String _k = '', _err = '';
  bool _busy = false, _done = false;

  static const _icons = {
    'vpn': Icons.vpn_lock_rounded,
    'theme': Icons.palette_rounded,
    'chat': Icons.forum_rounded,
    'music': Icons.music_note_rounded,
    'game': Icons.sports_esports_rounded,
    'photo': Icons.photo_camera_rounded,
    'fast': Icons.bolt_rounded,
  };

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _vote() async {
    if (_busy || _k.isEmpty) return;
    if (_k == 'other' && _text.text.trim().isEmpty) return setState(() => _err = tx('Write your idea'));
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      await BotApi.I.pollVote('${widget.d['id']}', _k, _k == 'other' ? _text.text.trim() : '');
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _done = true);
    } on BotError catch (e) {
      if (mounted) setState(() => _err = tx(e.message));
    } catch (_) {
      if (mounted) setState(() => _err = tx('Something went wrong. Try again.'));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _option(String k, IconData icon, String text, [String sub = '']) {
    final on = _k == k;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? VC.greenSoft : VC.soft.withAlpha(VC.dark ? 120 : 255),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: on ? VC.icon : Colors.transparent, width: 1.6)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _busy
                ? null
                : () => setState(() {
                      _k = k;
                      _err = '';
                    }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              child: Row(children: [
                IconBubble(icon, size: 40),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: VC.text)),
                    if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 13, color: VC.sub)),
                  ]),
                ),
                const SizedBox(width: 8),
                Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 25, color: on ? VC.icon : VC.chevron),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ask() {
    final options = ((widget.d['options'] as List?) ?? const []).cast<Map>();
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (options.any((o) => o['icon'] == 'vpn') && MediaQuery.viewInsetsOf(context).bottom == 0) const Padding(padding: EdgeInsets.only(bottom: 16), child: _VpnPicture()),
      Row(children: [
        const SizedBox(width: 4),
        Expanded(child: Text(tx('${widget.d['q']}'), style: TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w700, color: VC.text))),
        const SizedBox(width: 8),
        Material(
          color: VC.soft,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: IconButton(tooltip: tx('Close'), onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.close_rounded, size: 21, color: VC.text)),
        ),
      ]),
      const SizedBox(height: 14),
      for (final o in options) _option('${o['k']}', _icons[o['icon']] ?? Icons.auto_awesome_rounded, tx('${o['text']}'), '${o['sub'] ?? ''}'.isEmpty ? '' : tx('${o['sub']}')),
      if (widget.d['other'] == true) _option('other', Icons.edit_rounded, tx('Something else')),
      if (_k == 'other')
        Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: TextField(
            controller: _text,
            autofocus: true,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _err.isEmpty ? null : setState(() => _err = ''),
            style: TextStyle(fontSize: 16, color: VC.text),
            decoration: InputDecoration(
              hintText: tx('Write your idea'),
              hintStyle: TextStyle(color: VC.sub),
              counterText: '',
              filled: true,
              fillColor: VC.soft.withAlpha(VC.dark ? 120 : 255),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
            ),
          ),
        ),
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(6, 2, 6, 6), child: Text(_err, textAlign: TextAlign.center, style: TextStyle(color: VC.red, fontSize: 14))),
      const SizedBox(height: 5),
      GreenButton(tx('Vote'), busy: _busy, onPressed: _k.isEmpty ? null : _vote),
    ]);
  }

  Widget _thanks() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 14),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1 : .4, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              width: 104,
              height: 104,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: Look.card)),
              child: const Icon(Icons.favorite_rounded, size: 50, color: Look.ink),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(tx('Thank you'), textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: VC.text)),
        const SizedBox(height: 3),
        Text(tx('Your vote is in'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VC.sub)),
        const SizedBox(height: 22),
        GreenButton(tx('Done'), onPressed: () => Navigator.of(context).pop()),
      ]);

  @override
  Widget build(BuildContext context) => LangBuilder(
        builder: (context) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: Center(
            heightFactor: 1,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              margin: EdgeInsets.fromLTRB(10, 10, 10, 10 + MediaQuery.viewPaddingOf(context).bottom),
              decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(34)),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _done ? _thanks() : _ask()),
              ),
            ),
          ),
        ),
      );
}

/// A phone and the world, with small lights on their way between them.
class _VpnPicture extends StatefulWidget {
  const _VpnPicture();
  @override
  State<_VpnPicture> createState() => _VpnPictureState();
}

class _VpnPictureState extends State<_VpnPicture> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _t.stop() : _t.repeat();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Widget _end(IconData i) => Container(width: 56, height: 56, decoration: const BoxDecoration(shape: BoxShape.circle, color: Look.ink), child: Icon(i, size: 27, color: Look.pearl));

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: Container(
            height: 138,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const RadialGradient(center: Alignment(.6, -.7), radius: 2.1, colors: [Color(0xFFFBF4E8), Color(0xFFD9C6A7), Color(0xFF8A7350)]),
            ),
            child: CustomPaint(
              painter: _Ways(_t),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(34, 34, 34, 0),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [_end(Icons.smartphone_rounded), _end(Icons.public_rounded)]),
              ),
            ),
          ),
        ),
      );
}

class _Ways extends CustomPainter {
  final Animation<double> t;
  _Ways(this.t) : super(repaint: t);
  @override
  void paint(Canvas canvas, Size s) {
    final y = s.height / 2 + 17, a = Offset(62, y), b = Offset(s.width - 62, y);
    final line = Paint()..color = Look.ink.withAlpha(70)..style = PaintingStyle.stroke..strokeWidth = 1.6;
    final dot = Paint()..color = Look.ink;
    for (var i = 0; i < 3; i++) {
      final up = [118.0, 62.0, 0.0][i], m = Offset(s.width / 2, y - up);
      canvas.drawPath(Path()..moveTo(a.dx, a.dy)..quadraticBezierTo(m.dx, m.dy, b.dx, b.dy), line);
      final f = (t.value + i * .37 + .3) % 1, g = 1 - f;
      canvas.drawCircle(a * (g * g) + m * (2 * f * g) + b * (f * f), 3 + 2 * math.sin(f * math.pi), dot);
    }
  }

  @override
  bool shouldRepaint(_Ways old) => false;
}
