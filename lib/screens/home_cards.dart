import 'dart:async';

import 'package:flutter/material.dart';

import '../core/ads.dart';
import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'player_screen.dart';
import 'tools_pages.dart';

String _h(num h) => h >= 24 && h % 24 == 0 ? (h == 24 ? tr('oneDay') : '${h ~/ 24}d') : '${h}h';

/// Header: greeting by time of day + light / dark switch.
class HomeHeader extends StatefulWidget {
  const HomeHeader({super.key});
  @override
  State<HomeHeader> createState() => _HomeHeaderState();
}

class _HomeHeaderState extends State<HomeHeader> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    final g = greetingKey();
    return Row(children: [
      Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: VC.logo, shape: BoxShape.circle),
        child: Text('Z', style: TextStyle(color: VC.dark ? VC.bg : Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(width: 11),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tr(g)} ${greetingEmoji[g]}', style: TextStyle(fontSize: 12.5, color: VC.sub)),
          const Text('Zanebot', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
        ]),
      ),
      const ThemeModeToggle(),
    ]);
  }
}

// ======================= Daily reward =======================
class RewardCard extends StatefulWidget {
  const RewardCard({super.key});
  @override
  State<RewardCard> createState() => _RewardCardState();
}

class _RewardCardState extends State<RewardCard> with WidgetsBindingObserver {
  Map<String, dynamic>? _s;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final s = await BotApi.I.rewardStatus();
      if (mounted) setState(() => _s = s);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null || s['enabled'] != true) return const SizedBox.shrink();
    final hours = ((s['hours'] as List?) ?? []).map((e) => (e as num)).toList();
    final streak = ((s['streak'] as num?) ?? 0).toInt();
    final claimed = s['claimedToday'] == true;
    final next = (s['next'] as num?)?.toInt();
    final todayIdx = claimed ? streak - 1 : (next ?? 0);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: GestureDetector(
        onTap: () async {
          await RewardSheet.show(context, s);
          _load();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(colors: [Color(0xFF1B7F5A), Color(0xFF145F43)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Column(children: [
            Row(children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(12)),
                child: const Text('🎁', style: TextStyle(fontSize: 19)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('dailyReward'), style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                  Text(
                    claimed ? tr('rewardBack') : tr('rewardDay', {'d': '${todayIdx + 1}', 's': '$streak'}),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: claimed ? Colors.white24 : Colors.white, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  claimed ? '✓' : '${tr('claim')} +${_h(hours.length > todayIdx && todayIdx >= 0 ? hours[todayIdx] : 0)}',
                  style: TextStyle(color: claimed ? Colors.white : const Color(0xFF1B7F5A), fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                Expanded(child: _dayBox(i, hours.length > i ? hours[i] : 0, streak, claimed, todayIdx)),
              ],
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _dayBox(int i, num h, int streak, bool claimed, int todayIdx) {
    final done = i < streak;
    final today = i == todayIdx && !claimed;
    final last = i == 6;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: today ? Colors.white : (last ? const Color(0xFFE0B84B) : (done ? Colors.white.withAlpha(56) : Colors.black.withAlpha(36))),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(children: [
        Text(done ? '✓' : _h(h),
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: today ? const Color(0xFF1B7F5A) : (last ? const Color(0xFF203429) : Colors.white))),
        Text('D${i + 1}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: today ? const Color(0xFF1B7F5A) : (last ? const Color(0xFF203429) : Colors.white))),
      ]),
    );
  }
}

/// Claim sheet: watch the ads (if the admin asks for any), then the hours are added to the bot.
class RewardSheet extends StatefulWidget {
  final Map<String, dynamic> s;
  const RewardSheet({super.key, required this.s});

  static Future<void> show(BuildContext context, Map<String, dynamic> s) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: VC.bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => RewardSheet(s: s),
      );

  @override
  State<RewardSheet> createState() => _RewardSheetState();
}

class _RewardSheetState extends State<RewardSheet> {
  late Map<String, dynamic> _s = widget.s;
  bool _busy = false;
  int _watched = 0;
  num? _added;
  String? _err;

  Future<void> _claim() async {
    if (!BotApi.I.linked) {
      setState(() => _err = tr('rewardNeedBot'));
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final need = ((_s['ads'] as num?) ?? 0).toInt();
    // watch the ads; when ads are off in the app there is nothing to watch
    while (_watched < need && Ads.I.canReward) {
      final ok = await Ads.I.showRewarded();
      if (!ok) {
        if (mounted) {
          setState(() {
            _busy = false;
            _err = tr('rewardAdFail');
          });
        }
        return;
      }
      if (mounted) setState(() => _watched++);
    }
    try {
      final r = await BotApi.I.rewardClaim(Ads.I.canReward ? _watched : need);
      if (mounted) {
        setState(() {
          _s = r;
          _added = r['added'] as num?;
        });
      }
    } on BotError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (_) {
      // A bad connection, a timeout or a malformed reply after watching the ad(s) used to
      // crash the app straight to the home screen instead of just showing an error here.
      if (mounted) setState(() => _err = tr('rewardAdFail'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final hours = ((_s['hours'] as List?) ?? []).map((e) => (e as num)).toList();
    final streak = ((_s['streak'] as num?) ?? 0).toInt();
    final claimed = _s['claimedToday'] == true;
    final todayIdx = claimed ? streak - 1 : ((_s['next'] as num?)?.toInt() ?? 0);
    final need = ((_s['ads'] as num?) ?? 0).toInt();
    final h = hours.length > todayIdx && todayIdx >= 0 ? hours[todayIdx] : 0;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, decoration: BoxDecoration(color: VC.line, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          Container(
            width: 88,
            height: 88,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [Color(0xFFFFE9A8), Color(0xFFE0B84B)]),
            ),
            child: const Text('🎁', style: TextStyle(fontSize: 44)),
          ),
          const SizedBox(height: 14),
          Text(
            _added != null ? tr('rewardAdded', {'h': _h(_added!)}) : (claimed ? tr('rewardBack') : tr('rewardToday', {'h': _h(h)})),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            _added != null ? tr('rewardAddedSub') : (need > 0 && !claimed ? tr('rewardWatch', {'n': '$need'}) : tr('rewardSub')),
            textAlign: TextAlign.center,
            style: TextStyle(color: VC.sub),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: VC.card, borderRadius: BorderRadius.circular(16)),
            child: Column(children: [
              Row(children: [
                Text('🔥 ${tr('streakDays', {'n': '$streak'})}', style: TextStyle(fontSize: 12.5, color: VC.sub, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(tr('max7'), style: TextStyle(fontSize: 12, color: VC.sub)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                for (var i = 0; i < 7; i++) ...[
                  if (i > 0) const SizedBox(width: 5),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: i < streak ? VC.greenSoft : (i == 6 ? const Color(0xFFFFF3D1) : VC.soft),
                        borderRadius: BorderRadius.circular(9),
                        border: i == todayIdx && !claimed ? Border.all(color: VC.green, width: 1.5) : null,
                      ),
                      child: Column(children: [
                        Text(i < streak ? '✓' : _h(hours.length > i ? hours[i] : 0),
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: i < streak ? VC.green : (i == 6 ? const Color(0xFF9A6700) : VC.sub))),
                        Text('D${i + 1}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: i < streak ? VC.green : VC.sub)),
                      ]),
                    ),
                  ),
                ],
              ]),
            ]),
          ),
          const SizedBox(height: 10),
          Text(tr('rewardRule'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: VC.sub)),
          if (_err != null) ...[
            const SizedBox(height: 10),
            Text(_err!, textAlign: TextAlign.center, style: TextStyle(color: VC.red)),
          ],
          const SizedBox(height: 16),
          if (claimed || _added != null)
            GreenButton(tr('done'), onPressed: () => Navigator.pop(context))
          else
            GreenButton(
              need > 0 && Ads.I.canReward ? '▶ ${tr('rewardWatchBtn', {'a': '$_watched', 'n': '$need'})}' : tr('claim'),
              busy: _busy,
              onPressed: _claim,
            ),
        ]),
      ),
    );
  }
}

// ======================= Deleted messages today =======================
class DeletedCard extends StatefulWidget {
  const DeletedCard({super.key});
  @override
  State<DeletedCard> createState() => _DeletedCardState();
}

class _DeletedCardState extends State<DeletedCard> {
  List<Map>? _today;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!BotApi.I.linked) return;
    try {
      final r = await BotApi.I.api('/api/deleted');
      final start = DateTime.now();
      final from = DateTime(start.year, start.month, start.day).millisecondsSinceEpoch;
      final list = ((r['deleted'] as List?) ?? []).cast<Map>().where((m) => ((m['at'] as num?) ?? 0) >= from).toList();
      if (mounted) setState(() => _today = list);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l = _today;
    if (l == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: VC.card,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DeletedPage()));
            _load();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFFFF375F), borderRadius: BorderRadius.circular(11)),
                  child: const Icon(Icons.delete_sweep_rounded, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('tDeleted'), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                    Text(tr('caughtToday', {'n': '${l.length}'}), style: TextStyle(fontSize: 12, color: VC.sub)),
                  ]),
                ),
                Text('${tr('seeAll')} ›', style: TextStyle(color: VC.green, fontWeight: FontWeight.w700, fontSize: 13)),
              ]),
              for (final m in l.take(2)) ...[
                Divider(height: 18, color: VC.rowLine),
                Row(children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: VC.green,
                    child: Text((m['name'] ?? '?').toString().characters.first.toUpperCase(),
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m['name'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text(
                        (m['text'] ?? '').toString().isNotEmpty ? m['text'].toString() : tr('k_${m['kind'] ?? 'text'}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: VC.sub),
                      ),
                    ]),
                  ),
                  Text(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(((m['at'] as num?) ?? 0).toInt())).format(context),
                      style: TextStyle(fontSize: 11, color: VC.sub)),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

// ======================= Recent downloads =======================
class RecentDownloads extends StatelessWidget {
  final VoidCallback onSeeAll;
  const RecentDownloads({super.key, required this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final items = Downloads.I.items.take(3).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    const grads = [
      [Color(0xFF5E5CE6), Color(0xFF203429)],
      [Color(0xFFFF9500), Color(0xFFC9362B)],
      [Color(0xFF30B0C7), Color(0xFF1B7F5A)],
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: SectionLabel(tr('recentDl'))),
          GestureDetector(
            onTap: onSeeAll,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 4),
              child: Text('${tr('seeAll')} ›', style: TextStyle(color: VC.green, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ),
          ),
        ]),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: i >= items.length
                  ? const SizedBox()
                  : GestureDetector(
                      onTap: () => openDownload(context, items[i]),
                      child: AspectRatio(
                        aspectRatio: 3 / 4,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Stack(fit: StackFit.expand, children: [
                            // the real cover picture when we have one; the gradient is only a fallback / loading state
                            if (items[i].thumb.isNotEmpty)
                              Image.network(items[i].thumb, fit: BoxFit.cover, headers: items[i].thumbHeaders, errorBuilder: (_, __, ___) {
                                return Container(decoration: BoxDecoration(gradient: LinearGradient(colors: grads[i], begin: Alignment.topLeft, end: Alignment.bottomRight)));
                              })
                            else
                              Container(decoration: BoxDecoration(gradient: LinearGradient(colors: grads[i], begin: Alignment.topLeft, end: Alignment.bottomRight))),
                            // readability gradient so the title stays legible over any picture
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.transparent, Color(0x9A000000)],
                                  stops: [0.4, 1],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Icon(
                                    items[i].mime.startsWith('image/')
                                        ? Icons.image_rounded
                                        : (items[i].mime.startsWith('audio/') ? Icons.music_note_rounded : Icons.play_circle_fill_rounded),
                                    color: Colors.white,
                                    size: 26),
                                const Spacer(),
                                Text(items[i].title,
                                    maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
            ),
          ],
        ]),
      ]),
    );
  }
}
