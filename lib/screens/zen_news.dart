part of 'zen_chat.dart';

/// "New followers" and "Activity".
class ZenNewsPage extends StatefulWidget {
  final String box;
  const ZenNewsPage({super.key, required this.box});
  @override
  State<ZenNewsPage> createState() => _ZenNewsPageState();
}

class _ZenNewsPageState extends State<ZenNewsPage> {
  List<Map>? _items;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Zen.post('news', {'box': widget.box});
      if (mounted) setState(() => _items = ((d['items'] as List?) ?? const []).cast<Map>());
    } catch (e) {
      if (mounted) setState(() => _err = _why(e));
    }
  }

  Future<void> _act(String p, Map<String, dynamic> b) async {
    try {
      await Zen.post(p, b);
      await _load();
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
  }

  String _what(Map x) => switch (x['k']) {
        'follow' => tx('followed you'),
        'request' => tx('wants to follow you'),
        'accept' => tx('accepted your request'),
        'reply' => tx('replied to you'),
        'smention' => tx('mentioned you in a status'),
        _ => tx('mentioned you'),
      };

  Widget? _buttons(Map x) {
    final u = x['user'] as Map;
    if (x['k'] == 'request') {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        _SmallButton(tx('Accept'), onTap: () => _act('answer', {'user': u['id'], 'ok': true})),
        IconButton(tooltip: tx('Delete'), icon: Icon(Icons.close_rounded, color: VC.sub), onPressed: () => _act('answer', {'user': u['id'], 'ok': false})),
      ]);
    }
    if (widget.box != 'followers') return null;
    if (x['isFollowing'] == true) return _SmallButton(tx('Following'), quiet: true, onTap: () => Navigator.of(context).push(smoothRoute(ZenProfilePage(user: '${u['id']}'))));
    if (x['requested'] == true) return _SmallButton(tx('Requested'), quiet: true, onTap: () => _act('follow', {'user': u['id'], 'on': false}));
    return _SmallButton(tx('Follow back'), onTap: () => _act('follow', {'user': u['id']}));
  }

  Future<void> _tap(Map x) async {
    final u = x['user'] as Map;
    if (x['where'] == 'room') {
      Navigator.of(context).push(smoothRoute(const ZenRoom()));
    } else if (x['k'] == 'smention') {
      try {
        final d = await Zen.get('status');
        final g = ((d['people'] as List?) ?? const []).cast<Map>().where((g) => g['id'] == u['id']).toList();
        if (!mounted) return;
        if (g.isEmpty) return _say(context, tx('This status is not here any more.'));
        Navigator.of(context).push(smoothRoute(ZenStatusViewer(groups: g, start: 0)));
      } catch (e) {
        if (mounted) _say(context, _why(e));
      }
    } else {
      Navigator.of(context).push(smoothRoute(ZenProfilePage(user: '${u['id']}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _items;
    return Scaffold(
      appBar: AppBar(title: Text(widget.box == 'followers' ? tx('New followers') : tx('Activity'), style: const TextStyle(fontWeight: FontWeight.w700))),
      body: l == null
          ? Center(child: _err == null ? CircularProgressIndicator(color: VC.green) : Text(_err!))
          : l.isEmpty
              ? Center(child: Text(tx('Nothing here yet'), style: TextStyle(color: VC.sub)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    itemCount: l.length,
                    itemBuilder: (_, i) {
                      final x = l[i], u = x['user'] as Map;
                      return ListTile(
                        tileColor: x['new'] == true ? VC.red.withAlpha(22) : null,
                        leading: InkWell(customBorder: const CircleBorder(), onTap: () => Navigator.of(context).push(smoothRoute(ZenProfilePage(user: '${u['id']}'))), child: ZenFace.of(u, size: 46)),
                        title: Text(zenName(u), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${_what(x)}${x['text'] != null ? ': ${x['text']}' : ''} · ${_when(x['at'] as num)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
                        trailing: _buttons(x),
                        onTap: () => _tap(x),
                      );
                    },
                  ),
                ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool quiet;
  const _SmallButton(this.label, {required this.onTap, this.quiet = false});
  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(backgroundColor: quiet ? VC.greenSoft : VC.green, foregroundColor: quiet ? VC.green : Colors.white, padding: const EdgeInsets.symmetric(horizontal: 13), minimumSize: const Size(0, 34), textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        onPressed: onTap,
        child: Text(label),
      );
}

class _BotFace extends StatelessWidget {
  final double size;
  const _BotFace(this.size);
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Color(0xFF1B7F5A), shape: BoxShape.circle),
        child: Text('Z', textScaler: TextScaler.noScaling, style: TextStyle(color: Colors.white, fontSize: size * 0.46, fontWeight: FontWeight.w800)),
      );
}

/// The blue tick of the official account.
class ZenTick extends StatelessWidget {
  final double size;
  const ZenTick({super.key, this.size = 18});
  @override
  Widget build(BuildContext context) => Semantics(label: tx('Official account'), child: CustomPaint(size: Size.square(size), painter: const _TickPainter()));
}

class _TickPainter extends CustomPainter {
  const _TickPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.scale(k, k);
    final wave = Path();
    for (var i = 0; i <= 180; i++) {
      final t = i * math.pi / 90, r = 10.4 + 1.6 * math.cos(8 * t), x = 12 + r * math.cos(t), y = 12 + r * math.sin(t);
      i == 0 ? wave.moveTo(x, y) : wave.lineTo(x, y);
    }
    canvas.drawPath(wave..close(), Paint()..color = const Color(0xFF20D5EC));
    canvas.drawPath(
      Path()
        ..moveTo(7, 12.4)
        ..lineTo(10.4, 15.8)
        ..lineTo(17, 8.6),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => false;
}

/// What Zanebot told this person about the account. Nobody writes here.
class ZenBotPage extends StatefulWidget {
  const ZenBotPage({super.key});
  @override
  State<ZenBotPage> createState() => _ZenBotPageState();
}

class _ZenBotPageState extends State<ZenBotPage> {
  List<Map>? _items;
  String? _err;

  @override
  void initState() {
    super.initState();
    Zen.post('news', {'box': 'zanebot'}).then((d) {
      if (mounted) setState(() => _items = ((d['items'] as List?) ?? const []).cast<Map>());
    }, onError: (Object e) {
      if (mounted) setState(() => _err = _why(e));
    });
  }

  (String, String, Color) _card(Map x) => switch (x['k']) {
        'hidden' => ('⚠ ${tx('Warning')}', tx('Your message was reported and hidden.'), const Color(0xFFF2B01E)),
        'warn' => ('⚠ ${tx('Warning')}', tx('Follow the rules, or your account will be closed.'), const Color(0xFFF2B01E)),
        'quiet' => (tx('Quiet for 24 hours'), x['until'] != null ? tx('You can write again on {t}.', {'t': '${_dayName(x['until'] as num)} ${_time(x['until'] as num)}'}) : '', const Color(0xFFF0701E)),
        'wait' => (tx('Waiting for review'), tx('Our team will check your account.'), VC.red),
        'out' => (tx('Your account was closed'), tx('Write to the Local Team if this is a mistake.'), VC.red),
        _ => (tx('Your account is free again'), tx('Be kind to everybody'), VC.green),
      };

  @override
  Widget build(BuildContext context) {
    final l = _items;
    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: const Row(children: [_BotFace(36), SizedBox(width: 10), Text('Zanebot', style: TextStyle(fontWeight: FontWeight.w700)), SizedBox(width: 5), ZenTick()])),
      body: Column(children: [
        Expanded(
          child: l == null
              ? Center(child: _err == null ? CircularProgressIndicator(color: VC.green) : Text(_err!))
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: l.length,
                  itemBuilder: (_, i) {
                    final x = l[l.length - 1 - i];
                    final (title, text, color) = _card(x);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(16)),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                        decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 5))),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                          if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.35))),
                          Align(alignment: Alignment.centerRight, child: Text('${_dayName(x['at'] as num)} ${_time(x['at'] as num)}', style: TextStyle(fontSize: 10.5, color: VC.sub))),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(14), child: Text(tx('You cannot reply'), style: TextStyle(color: VC.sub, fontSize: 13)))),
      ]),
    );
  }
}
