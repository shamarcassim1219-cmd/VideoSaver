import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import 'chat_cards.dart';
import 'tools_pages.dart';

/// Links, phone numbers and group invites inside messages: everything opens here, not in the other WhatsApp.

final RegExp linkRe = RegExp(r'(https?://[^\s]+|www\.[^\s]+|(?:chat\.whatsapp\.com|wa\.me)/[^\s]+)', caseSensitive: false);

/// A link as found in a message, without the punctuation that follows it ("see https://x.com/a.").
String cleanLink(String raw) => raw.replaceAll(RegExp(r'[)\]>.,;!?]+$'), '');

String firstLink(String t) {
  final m = linkRe.firstMatch(t);
  return m == null ? '' : cleanLink(m.group(0)!);
}

/// +94 77 123 4567, 077 123 4567, 0771234567, 94771234567
final RegExp phoneRe = RegExp(r'(?<![\w/.:+=-])(?:\+\d(?:[ ()-]{0,2}\d){7,13}|0\d{2}[ -]?\d{3}[ -]?\d{4}|94[ -]?\d{2}[ -]?\d{3}[ -]?\d{4})(?![\w]|[.-]\d)');

/// The number with its country, digits only. '' = it cannot be told from here.
String phoneDigits(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), ''), own = BotApi.I.number.replaceAll(RegExp(r'\D'), '');
  if (raw.trim().startsWith('+')) return d.length > 7 && d.length < 16 ? d : '';
  if (d.startsWith('00')) return d.length > 9 && d.length < 18 ? d.substring(2) : '';
  if (d.length == 10 && d.startsWith('0')) return own.isEmpty || own.startsWith('94') ? '94${d.substring(1)}' : '';
  return d.length > 10 && d.length < 16 ? d : '';
}

/// The code of a group invite link, or ''.
String inviteOf(String url) => RegExp(r'chat\.whatsapp\.com/(?:invite/)?([A-Za-z0-9_-]{10,40})', caseSensitive: false).firstMatch(url)?[1] ?? '';

/// The number and the words of a "write to me" link (wa.me/…), or null.
(String, String)? writeTo(String url) {
  final u = Uri.tryParse(url.contains('://') ? url : 'https://$url');
  if (u == null) return null;
  final h = u.host.toLowerCase();
  String q(String k) {
    try {
      return u.queryParameters[k] ?? '';
    } catch (_) {
      return ''; // a broken % in it
    }
  }

  final n = h == 'wa.me' && u.pathSegments.isNotEmpty
      ? u.pathSegments.first
      : (h == 'api.whatsapp.com' || h == 'web.whatsapp.com') && u.path.startsWith('/send')
          ? q('phone')
          : '';
  final d = n.replaceAll(RegExp(r'[\s+()-]'), '');
  return RegExp(r'^\d{8,15}$').hasMatch(d) ? (d, q('text')) : null;
}

/// A tap on a link of WhatsApp itself. True = it was one, and it opened here.
bool openHere(BuildContext c, String url) {
  final code = inviteOf(url), to = writeTo(url);
  if (code.isNotEmpty) {
    showGroupInvite(c, 'https://chat.whatsapp.com/$code');
  } else if (to != null) {
    openChatWith(c, to.$1, draft: to.$2);
  } else {
    return false;
  }
  return true;
}

void openChatWith(BuildContext c, String digits, {String name = '', String draft = ''}) {
  final jid = '$digits@s.whatsapp.net', known = ChatsPage.nameOf(jid);
  Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => ChatPage(jid: jid, name: name.isNotEmpty ? name : known.isEmpty || known == jid ? '+$digits' : known, draft: draft)));
}

/// Plain words of a message in which the numbers can be tapped.
List<InlineSpan> phoneSpans(String t, Color color, void Function(String raw) onTap, List<TapGestureRecognizer> keep) {
  final out = <InlineSpan>[];
  var i = 0;
  for (final m in phoneRe.allMatches(t)) {
    if (m.start > i) out.add(TextSpan(text: t.substring(i, m.start)));
    final raw = m[0]!, r = TapGestureRecognizer()..onTap = () => onTap(raw);
    keep.add(r);
    out.add(TextSpan(text: raw, recognizer: r, style: TextStyle(color: color, decoration: TextDecoration.underline)));
    i = m.end;
  }
  if (i < t.length) out.add(TextSpan(text: t.substring(i)));
  return out;
}

void _say(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _why(Object e) => e is BotError ? (e.code == 'not_running' ? tr('botNotRunning') : e.code == 'need_pro' ? tr('needProTool') : tx(e.message)) : tr('dlFailed');

const _round = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)));

// ---------- a phone number ----------

/// Message, call, save, copy.
Future<void> showNumberMenu(BuildContext c, String raw, {String name = ''}) => showModalBottomSheet<void>(
      context: c,
      backgroundColor: VC.bg,
      isScrollControlled: true,
      shape: _round,
      builder: (_) => _NumberSheet(raw: raw.trim(), name: name, page: c),
    );

class _NumberSheet extends StatefulWidget {
  final String raw, name;
  final BuildContext page;
  const _NumberSheet({required this.raw, required this.name, required this.page});
  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}

class _NumberSheetState extends State<_NumberSheet> {
  late String _d = phoneDigits(widget.raw);
  bool? _on; // on WhatsApp? null = not known

  @override
  void initState() {
    super.initState();
    BotApi.I.numInfo(_d.isEmpty ? widget.raw : _d).then((r) {
      if (!mounted) return;
      final w = r['whatsapp'];
      setState(() {
        if (_d.isEmpty && r['valid'] == true) _d = '${r['e164']}'.replaceAll(RegExp(r'\D'), '');
        if (w is Map && w['onWa'] is bool) _on = w['onWa'] as bool;
      });
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page, jid = '$_d@s.whatsapp.net', known = _d.isEmpty ? '' : ChatsPage.nameOf(jid);
    final saved = known.isNotEmpty && !known.startsWith('+') && known != jid;
    final name = saved ? known : widget.name, shown = _d.isEmpty ? widget.raw : '+$_d';
    Widget act(IconData i, String t, VoidCallback? f) => Expanded(
          child: Opacity(
            opacity: f == null ? .4 : 1,
            child: Material(
              color: VC.card,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: f,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(i, color: VC.green, size: 25),
                    const SizedBox(height: 7),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: VC.text))),
                  ]),
                ),
              ),
            ),
          ),
        );
    void go(void Function() f) {
      Navigator.pop(context);
      if (page.mounted) f();
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (name.isNotEmpty) Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: VC.text)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(shown, style: TextStyle(fontSize: name.isEmpty ? 25 : 16, fontWeight: name.isEmpty ? FontWeight.w700 : FontWeight.w500, color: name.isEmpty ? VC.text : VC.sub))),
          SizedBox(height: 28, child: _on == null ? null : Center(child: Text(tx(_on! ? 'On WhatsApp' : 'Not on WhatsApp'), style: TextStyle(fontSize: 13.5, color: _on! ? VC.green : VC.sub)))),
          const SizedBox(height: 10),
          Row(children: [
            act(Icons.chat_bubble_rounded, tx('Message'), _d.isEmpty || _on == false ? null : () => go(() => openChatWith(page, _d, name: name))),
            const SizedBox(width: 9),
            act(Icons.call_rounded, tx('Call'), () => go(() => launchUrl(Uri(scheme: 'tel', path: shown.replaceAll(RegExp(r'[^\d+]'), '')), mode: LaunchMode.externalApplication).then((_) {}, onError: (_) {
                  if (page.mounted) _say(page, tx('Could not open this link.'));
                }))),
            const SizedBox(width: 9),
            act(saved ? Icons.edit_rounded : Icons.person_add_alt_1_rounded, tx(saved ? 'Edit' : 'Save'), _d.isEmpty ? null : () => go(() => saveContactSheet(page, jid, saved ? name : name.isEmpty ? '' : '~$name', saved: saved))),
            const SizedBox(width: 9),
            act(Icons.copy_rounded, tx('Copy'), () => go(() {
                  Clipboard.setData(ClipboardData(text: shown));
                  _say(page, tx('Copied'));
                })),
          ]),
        ]),
      ),
    );
  }
}

// ---------- a group invite ----------

Future<void> showGroupInvite(BuildContext c, String link) => showModalBottomSheet<void>(context: c, backgroundColor: VC.bg, isScrollControlled: true, shape: _round, builder: (_) => _GroupSheet(link: link, page: c));

class _GroupSheet extends StatefulWidget {
  final String link;
  final BuildContext page;
  const _GroupSheet({required this.link, required this.page});
  @override
  State<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends State<_GroupSheet> {
  Map<String, dynamic>? _g;
  Uint8List? _pic;
  String? _bad;
  bool _busy = false, _wait = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _bad = null);
    try {
      final g = await BotApi.I.invite(widget.link);
      if (!mounted) return;
      setState(() {
        _g = g;
        final p = '${g['pic'] ?? ''}';
        if (p.isNotEmpty) _pic = base64Decode(p);
      });
    } catch (e) {
      if (mounted) setState(() => _bad = _why(e));
    }
  }

  void _open(String jid, String name) {
    final page = widget.page;
    Navigator.pop(context);
    if (page.mounted) Navigator.of(page).push(MaterialPageRoute<void>(builder: (_) => ChatPage(jid: jid, name: name)));
  }

  Future<void> _join() async {
    final g = _g!, had = '${g['jid'] ?? ''}', name = '${g['name']}';
    if (had.isNotEmpty) return _open(had, name);
    setState(() {
      _busy = true;
      _bad = null;
    });
    try {
      final r = await BotApi.I.invite(widget.link, join: true);
      if (!mounted) return;
      if ('${r['jid'] ?? ''}'.isNotEmpty) return _open('${r['jid']}', '${r['name'] ?? name}');
      setState(() {
        _busy = false;
        _wait = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _bad = _why(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _g, about = '${g?['about'] ?? ''}', size = ((g?['size'] as num?) ?? 0).toInt();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 96,
            height: 96,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(shape: BoxShape.circle, color: VC.card),
            child: _pic != null ? Image.memory(_pic!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.groups_rounded, size: 46, color: VC.sub)) : Icon(Icons.groups_rounded, size: 46, color: VC.sub),
          ),
          const SizedBox(height: 14),
          if (g == null && _bad == null)
            Padding(padding: const EdgeInsets.symmetric(vertical: 22), child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6, color: VC.green)))
          else if (g != null) ...[
            Text('${g['name']}', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: VC.text)),
            if (size > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tx('{n} members', {'n': '$size'}), style: TextStyle(fontSize: 14.5, color: VC.sub))),
            if (about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(about, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.35, color: VC.text))),
          ],
          if (_bad != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_bad!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: g == null ? VC.sub : VC.red))),
          if (_wait) Padding(padding: const EdgeInsets.only(top: 14), child: Text(tx('Asked to join. An admin has to say yes.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: VC.green))),
          const SizedBox(height: 20),
          if (g != null && !_wait)
            SizedBox(width: double.infinity, child: GreenButton(tx('${g['jid'] ?? ''}'.isNotEmpty ? 'Open' : g['ask'] == true ? 'Ask to join' : 'Join'), busy: _busy, onPressed: _join))
          else if (g == null && _bad != null)
            SizedBox(width: double.infinity, child: GreenButton(tx('Try again'), onPressed: _load))
          else if (_wait)
            SizedBox(width: double.infinity, child: GreenButton(tx('Close'), onPressed: () => Navigator.pop(context))),
        ]),
      ),
    );
  }
}

// ---------- the card of a link ----------

String _site(String url) {
  final h = Uri.tryParse(url.contains('://') ? url : 'https://$url')?.host ?? '';
  return h.startsWith('www.') ? h.substring(4) : h;
}

/// The picture, the title and where it goes, over the words of the message.
class LinkCard extends StatelessWidget {
  final Map m;
  final String link;
  final double width;
  final Color ink, sub;
  final VoidCallback onTap;
  const LinkCard({super.key, required this.m, required this.link, required this.width, required this.ink, required this.sub, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final lp = m['lp'] is Map ? m['lp'] as Map : const {}, group = inviteOf(link).isNotEmpty, p = ((lp['p'] as num?) ?? 0).toInt();
    final title = '${lp['t'] ?? ''}'.isNotEmpty ? '${lp['t']}' : group ? tx('WhatsApp group') : '', about = '${lp['d'] ?? ''}';
    final big = p == 2 && !group;
    Widget pic(double w, double h) => Image.network('${thumbUrl(m['id'])}&p=$p', headers: BotApi.I.headers, width: w, height: h, fit: BoxFit.cover, cacheWidth: (w * 2).round(), gaplessPlayback: true, errorBuilder: (_, __, ___) => SizedBox(width: w, height: h, child: Icon(group ? Icons.groups_rounded : Icons.link_rounded, color: sub)));
    return Container(
      width: width,
      margin: const EdgeInsets.only(bottom: 7),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: VC.dark ? const Color(0x38000000) : const Color(0x12000000), borderRadius: BorderRadius.circular(15)),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (big) pic(width, width / 1.78),
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
              child: Row(children: [
                if (!big && (p > 0 || group)) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(group ? 26 : 11), child: p > 0 ? pic(52, 52) : Container(width: 52, height: 52, color: sub.withAlpha(50), child: Icon(Icons.groups_rounded, color: sub))),
                  const SizedBox(width: 11),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w700, color: ink)),
                    if (about.isNotEmpty && !group) Text(about, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.3, color: sub)),
                    const SizedBox(height: 2),
                    Text(group ? tx('Group invite') : _site(link), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: sub)),
                  ]),
                ),
              ]),
            ),
            if (group)
              Container(
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border(top: BorderSide(color: sub.withAlpha(50)))),
                child: Text(tx('View group'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: VC.green)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Over the box while a link is being written: how it will look. The cross sends it without.
class LinkDraft extends StatefulWidget {
  final TextEditingController text;
  final ValueNotifier<String> off; // the link whose card was taken away
  const LinkDraft({super.key, required this.text, required this.off});
  @override
  State<LinkDraft> createState() => _LinkDraftState();
}

class _LinkDraftState extends State<LinkDraft> {
  Timer? _t;
  String _link = '';
  Map<String, dynamic>? _card;
  Uint8List? _pic;

  @override
  void initState() {
    super.initState();
    widget.text.addListener(_typed);
    _typed();
  }

  @override
  void dispose() {
    _t?.cancel();
    widget.text.removeListener(_typed);
    super.dispose();
  }

  void _typed() {
    final l = firstLink(widget.text.text);
    if (l == _link) return;
    _t?.cancel();
    _link = l;
    if (l.isEmpty) widget.off.value = '';
    if (_card != null && mounted) setState(() => _card = _pic = null);
    if (l.length < 8 || !l.contains('.')) return;
    _t = Timer(const Duration(milliseconds: 600), () async {
      try {
        final r = await BotApi.I.linkCard(l);
        if (!mounted || _link != l || '${r['t'] ?? ''}'.isEmpty) return;
        final p = '${r['pic'] ?? ''}';
        setState(() {
          _pic = p.isEmpty ? null : base64Decode(p);
          _card = r;
        });
      } catch (_) {} // no card, the message goes as it is
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _card;
    if (c == null || widget.off.value == _link) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: VC.dialog, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        if (_pic != null) Image.memory(_pic!, width: 68, height: 68, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 8)),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${c['t']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: VC.text)),
              Text(_site(_link), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VC.sub)),
            ]),
          ),
        ),
        IconButton(tooltip: tx('Close'), icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => setState(() => widget.off.value = _link)),
      ]),
    );
  }
}
