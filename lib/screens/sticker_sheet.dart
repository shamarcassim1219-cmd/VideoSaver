import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../core/bot_api.dart';
import '../core/lang.dart';
import '../core/stickers.dart';
import '../core/theme.dart';
import 'chat_cards.dart';
import 'photo_editor.dart';

void _say(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));
String _why(Object e) => e is BotError ? e.message : tx('Something went wrong. Try again.');

/// One sticker in a grid. A speaker stands on one with a sound.
class StickerTile extends StatelessWidget {
  const StickerTile(this.id, {super.key, required this.onTap, this.onHold});
  final String id;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  @override
  Widget build(BuildContext context) {
    final pic = StickerBubble.same[id] ?? id;
    return InkWell(
      onTap: onTap,
      onLongPress: onHold,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Stack(fit: StackFit.expand, children: [
          CachedNetworkImage(
            imageUrl: BotApi.I.mediaUrl(pic),
            cacheKey: 'stk-${BotApi.I.number}-$pic',
            httpHeaders: BotApi.I.headers,
            memCacheWidth: 200,
            fit: BoxFit.contain,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            placeholder: (_, __) => DecoratedBox(decoration: BoxDecoration(color: VC.soft, borderRadius: BorderRadius.circular(12))),
            errorWidget: (_, __, ___) => Icon(Icons.broken_image_rounded, color: VC.sub),
          ),
          if (BotApi.I.stickerSounds.contains(id))
            Align(
              alignment: Alignment.bottomLeft,
              child: Container(padding: const EdgeInsets.all(3), decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(Icons.volume_up_rounded, size: 12, color: Colors.white)),
            ),
        ]),
      ),
    );
  }
}

/// A picture from the gallery, or the sticker [from], becomes a new sticker. -> its id, or null when it was left.
Future<String?> makeSticker(BuildContext context, {String? from}) async {
  try {
    final Uint8List bytes;
    if (from != null) {
      final r = await _busy(context, http.get(Uri.parse(BotApi.I.mediaUrl(from)), headers: BotApi.I.headers).timeout(const Duration(seconds: 40)));
      if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('${r.statusCode}');
      bytes = r.bodyBytes;
    } else {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
      if (x == null) return null;
      bytes = await x.readAsBytes();
    }
    if (!context.mounted) return null;
    final e = await PhotoEditor.open(context, bytes, allowOnce: false, sticker: true);
    if (e == null || !context.mounted) return null;
    final id = await _busy(context, BotApi.I.newSticker(e.bytes));
    unawaited(Stickers.I.load());
    return id;
  } catch (e) {
    if (context.mounted) _say(context, _why(e));
    return null;
  }
}

/// A turning circle over the page until [f] is there.
Future<T> _busy<T>(BuildContext context, Future<T> f) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final r = DialogRoute<void>(context: context, barrierDismissible: false, builder: (_) => PopScope(canPop: false, child: Center(child: CircularProgressIndicator(color: VC.green))));
  unawaited(nav.push(r));
  try {
    return await f;
  } finally {
    if (r.isActive) nav.removeRoute(r);
  }
}

/// The sheet of one sticker, like in WhatsApp: the sticker big, its pack, and everything that can be done with it.
/// [send] puts "Send" in it, for a sticker that was opened from its pack.
Future<void> showStickerSheet(BuildContext context, String id, {int sound = 0, bool keep = true, VoidCallback? onReply, required void Function(String id) onSend, required Future<void> Function([String? from]) onMake, bool send = false}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.dialog,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _StickerSheet(id: id, sound: sound, keep: keep, onReply: onReply, onSend: onSend, onMake: onMake, send: send, page: context),
    );

class _StickerSheet extends StatefulWidget {
  const _StickerSheet({required this.id, required this.sound, required this.keep, required this.onReply, required this.onSend, required this.onMake, required this.send, required this.page});
  final String id;
  final int sound;
  final bool keep, send;
  final VoidCallback? onReply;
  final void Function(String id) onSend;
  final Future<void> Function([String? from]) onMake;
  final BuildContext page; // the chat under the sheet: it stays when the sheet has closed
  @override
  State<_StickerSheet> createState() => _StickerSheetState();
}

class _StickerSheetState extends State<_StickerSheet> {
  Map? _info;
  bool _old = false; // the bot server cannot say anything about it

  @override
  void initState() {
    super.initState();
    BotApi.I.stickerInfo(widget.id).then((r) {
      if (mounted) setState(() => _info = r);
    }).catchError((Object _) {
      if (mounted) setState(() => _old = true);
    });
  }

  Future<void> _fav(bool on) async {
    Navigator.pop(context);
    try {
      on ? await BotApi.I.saveSticker(widget.id) : await BotApi.I.unsaveSticker(_info!['id'].toString());
      await Stickers.I.load();
      if (widget.page.mounted) _say(widget.page, tx(on ? 'Added to Favourites' : 'Removed from Favourites'));
    } catch (e) {
      if (widget.page.mounted) _say(widget.page, _why(e));
    }
  }

  Widget _row(IconData i, String t, VoidCallback? f) => ListTile(
        dense: true,
        enabled: f != null,
        leading: Icon(i, size: 23, color: f == null ? VC.sub.withAlpha(110) : VC.text),
        title: Text(t, style: TextStyle(fontSize: 15.5, color: f == null ? VC.sub.withAlpha(110) : VC.text)),
        onTap: f,
      );

  @override
  Widget build(BuildContext context) {
    final i = _info, fav = i?['fav'] == true, name = (i?['name'] ?? '').toString(), same = [for (final x in (i?['same'] as List?) ?? const []) '$x'];
    VoidCallback? then(void Function() f) => i == null
        ? null
        : () {
            Navigator.pop(context);
            f();
          };
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.fromLTRB(6, 6, 0, 0), child: IconButton(tooltip: tx('Close'), onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded, color: VC.text)))),
          SizedBox(width: 168, height: 168, child: FittedBox(child: StickerBubble(id: widget.id, sound: widget.sound, keep: widget.keep))),
          const SizedBox(height: 12),
          SizedBox(
            height: 24,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: VC.text))),
          ),
          const SizedBox(height: 6),
          if (widget.send) _row(Icons.send_rounded, tx('Send'), () {
            Navigator.pop(context);
            widget.onSend(widget.id);
          }),
          if (_old)
            _row(Icons.star_border_rounded, tx('Add to Favourites'), () => _fav(true))
          else ...[
            _row(fav ? Icons.star_rounded : Icons.star_border_rounded, tx(fav ? 'Remove from Favourites' : 'Add to Favourites'), i == null ? null : () => _fav(!fav)),
            _row(Icons.library_add_outlined, tx('Add to sticker pack'), then(() => addToPack(widget.page, widget.id))),
            if (i?['moving'] != true) _row(Icons.edit_outlined, tx('Edit'), then(() => widget.onMake(widget.id))),
            _row(Icons.add_circle_outline_rounded, tx('Create your own'), then(() => widget.onMake())),
            if (same.length > 1) _row(Icons.grid_view_rounded, tx('View sticker pack'), then(() => _viewPack(widget.page, name, same, widget.onSend, widget.onMake))),
          ],
          if (widget.onReply != null)
            _row(Icons.reply_rounded, tx('Reply'), () {
              Navigator.pop(context);
              widget.onReply!();
            }),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}

/// The stickers of the same pack that have come to the chats of this number.
void _viewPack(BuildContext page, String name, List<String> ids, void Function(String id) onSend, Future<void> Function([String? from]) onMake) => showModalBottomSheet<void>(
      context: page,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: VC.dialog,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * .55,
          child: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10), child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: VC.text))),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 4, crossAxisSpacing: 4),
                itemCount: ids.length,
                itemBuilder: (_, i) => StickerTile(ids[i], onTap: () {
                  Navigator.pop(c);
                  showStickerSheet(page, ids[i], onSend: onSend, onMake: onMake, send: true);
                }),
              ),
            ),
          ]),
        ),
      ),
    );

/// Which of the own packs the sticker goes in, or a new one.
Future<void> addToPack(BuildContext page, String id) async {
  final to = await showModalBottomSheet<String>(
    context: page,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: VC.dialog,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .6),
        child: ListView(shrinkWrap: true, children: [
          ListTile(leading: Icon(Icons.add_rounded, color: VC.green), title: Text(tx('New pack'), style: TextStyle(color: VC.text, fontWeight: FontWeight.w600)), onTap: () => Navigator.pop(c, '')),
          for (final p in Stickers.I.packs)
            ListTile(
              leading: SizedBox(width: 36, height: 36, child: Stickers.of(p).isEmpty ? Icon(Icons.folder_outlined, color: VC.sub) : IgnorePointer(child: StickerTile(Stickers.of(p).first, onTap: () {}))),
              title: Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.text)),
              onTap: () => Navigator.pop(c, '${p['id']}'),
            ),
        ]),
      ),
    ),
  );
  if (to == null || !page.mounted) return;
  if (to.isEmpty) {
    await newPack(page, id: id);
    return;
  }
  await _packDo(page, () => BotApi.I.stickerPack('add', pack: to, id: id), tx('Added'));
}

Future<void> newPack(BuildContext page, {String? id}) async {
  final name = await _askName(page, tx('New pack'), '');
  if (name == null || !page.mounted) return;
  await _packDo(page, () => BotApi.I.stickerPack('new', name: name, id: id), id == null ? '' : tx('Added'));
}

/// An own pack was held: another name, or away with it.
Future<void> editPack(BuildContext page, Map p) async {
  final what = await showModalBottomSheet<String>(
    context: page,
    showDragHandle: true,
    backgroundColor: VC.dialog,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: Icon(Icons.edit_outlined, color: VC.text), title: Text(tx('Rename'), style: TextStyle(color: VC.text)), onTap: () => Navigator.pop(c, 'name')),
        ListTile(leading: Icon(Icons.delete_outline_rounded, color: VC.red), title: Text(tx('Delete'), style: TextStyle(color: VC.red)), onTap: () => Navigator.pop(c, 'drop')),
      ]),
    ),
  );
  if (what == null || !page.mounted) return;
  if (what == 'name') {
    final name = await _askName(page, tx('Rename'), '${p['name']}');
    if (name != null && page.mounted) await _packDo(page, () => BotApi.I.stickerPack('name', pack: '${p['id']}', name: name), '');
    return;
  }
  final ok = await showDialog<bool>(
    context: page,
    builder: (d) => AlertDialog(
      title: Text(tx('Delete this pack?')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel'))),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.red), onPressed: () => Navigator.pop(d, true), child: Text(tx('Delete'))),
      ],
    ),
  );
  if (ok == true && page.mounted) await _packDo(page, () => BotApi.I.stickerPack('drop', pack: '${p['id']}'), '');
}

Future<void> takeFromPack(BuildContext page, Map p, String id) => _packDo(page, () => BotApi.I.stickerPack('take', pack: '${p['id']}', id: id), '');

Future<void> _packDo(BuildContext page, Future<void> Function() f, String said) async {
  try {
    await f();
    await Stickers.I.load();
    if (said.isNotEmpty && page.mounted) _say(page, said);
  } catch (e) {
    if (page.mounted) _say(page, _why(e));
  }
}

Future<String?> _askName(BuildContext context, String title, String now) => showDialog<String>(context: context, builder: (_) => _NameDialog(title: title, now: now));

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.now});
  final String title, now;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.now);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final t = _c.text.trim();
    if (t.isNotEmpty) Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(controller: _c, autofocus: true, inputFormatters: [LengthLimitingTextInputFormatter(40)], decoration: InputDecoration(hintText: tx('Pack name')), onSubmitted: (_) => _ok()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
          ValueListenableBuilder(valueListenable: _c, builder: (_, v, __) => FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on), onPressed: v.text.trim().isEmpty ? null : _ok, child: Text(tx('Save')))),
        ],
      );
}
