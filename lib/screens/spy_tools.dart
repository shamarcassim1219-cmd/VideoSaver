import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/bot_api.dart';
import '../core/downloads.dart';
import '../core/flow.dart';
import '../core/lang.dart';
import '../core/passwords.dart';
import '../core/theme.dart';

const _spyA = Color(0xFF3B4A6B), _spyB = Color(0xFF1D2740);
const _boomA = Color(0xFFE5484D), _boomB = Color(0xFF9B1C31);
const _keyA = Color(0xFF2D7DD2), _keyB = Color(0xFF174A86);
const _bulkA = Color(0xFF5B7FE8), _bulkB = Color(0xFF2B3F8F);

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));

String _err(Object e) => e is BotError
    ? (e.code == 'tool_off'
        ? tr('toolOffAdmin')
        : e.code == 'need_pro'
            ? tr('needProTool')
            : tx(e.message))
    : tx('Something went wrong. Try again.');

void _copy(BuildContext c, String t) {
  Clipboard.setData(ClipboardData(text: t));
  _toast(c, tx('Copied'));
}

void _share(String t) => const MethodChannel('zane/media').invokeMethod('shareText', {'text': t});

/// The frame of every tool here: title, coloured header, steps, content.
class _ToolFrame extends StatelessWidget {
  final String title;
  final Widget hero;
  final List<Widget> children;
  const _ToolFrame({required this.title, required this.hero, required this.children});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [hero, const SizedBox(height: 18), ...children],
        ),
      );
}

InputDecoration _box(String label, {String? hint, Widget? suffix}) => InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: VC.card,
      suffixIcon: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    );

/// A password box with an eye button.
class _PassField extends StatefulWidget {
  final TextEditingController c;
  final String label;
  final VoidCallback? onChanged;
  const _PassField(this.c, this.label, {this.onChanged});
  @override
  State<_PassField> createState() => _PassFieldState();
}

class _PassFieldState extends State<_PassField> {
  bool _hide = true;
  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.c,
        obscureText: _hide,
        enableSuggestions: false,
        autocorrect: false,
        onChanged: (_) => widget.onChanged?.call(),
        decoration: _box(widget.label,
            suffix: IconButton(
              tooltip: tx('Show or hide'),
              icon: Icon(_hide ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: VC.sub),
              onPressed: () => setState(() => _hide = !_hide),
            )),
      );
}

/// Two choices at the top of a page (make / read).
Widget _two(String a, String b, bool second, ValueChanged<bool> on) => SegmentedButton<bool>(
      segments: [ButtonSegment(value: false, label: Text(a)), ButtonSegment(value: true, label: Text(b))],
      selected: {second},
      showSelectedIcon: false,
      onSelectionChanged: (s) => on(s.first),
    );

/// A finished text with Copy and Share.
class _TextResult extends StatelessWidget {
  final String label, text;
  const _TextResult(this.label, this.text);
  @override
  Widget build(BuildContext context) => VCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(child: SelectableText(text, style: const TextStyle(fontSize: 15, height: 1.35))),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => _copy(context, text), icon: const Icon(Icons.copy_rounded, size: 18), label: Text(tx('Copy')))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(onPressed: () => _share(text), icon: const Icon(Icons.share_rounded, size: 18), label: Text(tx('Share')))),
          ]),
        ]),
      );
}

// ---------- choosing a chat ----------
/// A person or group picked from the chats of the bot. [tool] = the route that lists them.
Future<Map?> _pickChat(BuildContext context, String tool) => showModalBottomSheet<Map>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VC.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ChatPicker(tool: tool),
    );

class _ChatPicker extends StatefulWidget {
  final String tool;
  const _ChatPicker({required this.tool});
  @override
  State<_ChatPicker> createState() => _ChatPickerState();
}

class _ChatPickerState extends State<_ChatPicker> {
  List<Map>? _all;
  String? _error;
  String _q = '';

  @override
  void initState() {
    super.initState();
    BotApi.I.api(widget.tool).then((r) {
      if (mounted) setState(() => _all = ((r['people'] as List?) ?? []).cast<Map>());
    }).catchError((Object e) {
      if (mounted) setState(() => _error = _err(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = (_all ?? []).where((m) => m['name'].toString().toLowerCase().contains(_q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(onChanged: (v) => setState(() => _q = v.trim().toLowerCase()), decoration: _box(tx('Search'), suffix: Icon(Icons.search_rounded, color: VC.sub))),
          ),
          Expanded(
            child: _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub))))
                : _all == null
                    ? Center(child: CircularProgressIndicator(color: VC.green))
                    : list.isEmpty
                        ? Center(child: Text(tr('noItems'), style: TextStyle(color: VC.sub)))
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) => ListTile(
                              leading: IconBubble(list[i]['jid'].toString().endsWith('@g.us') ? Icons.groups_rounded : Icons.person_rounded),
                              title: Text(list[i]['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                              onTap: () => Navigator.pop(context, list[i]),
                            ),
                          ),
          ),
        ]),
      ),
    );
  }
}

/// "Who gets it" row.
Widget _chatRow(Map? chat, VoidCallback onTap) => Material(
      color: VC.card,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: IconBubble(chat == null ? Icons.person_add_alt_rounded : Icons.person_rounded, bg: VC.greenSoft, fg: VC.green),
        title: Text(chat == null ? tx('Choose a chat') : chat['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: Icon(Icons.chevron_right_rounded, color: VC.chevron),
        onTap: onTap,
      ),
    );

// ======================= Secret message =======================
class SecretPage extends StatefulWidget {
  const SecretPage({super.key});
  @override
  State<SecretPage> createState() => _SecretPageState();
}

class _SecretPageState extends State<SecretPage> {
  final _text = TextEditingController(), _pass = TextEditingController();
  bool _read = false, _busy = false;
  String _out = '';

  @override
  void dispose() {
    _text.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_text.text.trim().isEmpty) return _toast(context, _read ? tx('Paste the secret text first.') : tx('Write a message first.'));
    if (_pass.text.length < 4) return _toast(context, tx('The password needs 4 letters or more.'));
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final r = await BotApi.I.api(_read ? '/api/spy/unlock' : '/api/spy/lock', body: {'text': _text.text, 'password': _pass.text});
      if (mounted) setState(() => _out = r['text'].toString());
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _changed() => setState(() => _out = '');

  @override
  Widget build(BuildContext context) => _ToolFrame(
        title: tx('Secret message'),
        hero: FlowHero(icon: Icons.enhanced_encryption_rounded, colors: const [_spyA, _spyB], title: tx('Secret message'), sub: tx('Only someone with the password can read it.')),
        children: [
          _two(tx('Make'), tx('Read'), _read, (v) => setState(() {
                _read = v;
                _out = '';
                _text.clear();
              })),
          const SizedBox(height: 18),
          FlowSteps([_read ? tx('Secret text') : tx('Message'), tx('Password'), tx('Result')], _out.isNotEmpty ? 3 : _text.text.trim().isEmpty ? 0 : _pass.text.length < 4 ? 1 : 2),
          const SizedBox(height: 18),
          TextField(
            controller: _text,
            minLines: 3,
            maxLines: 7,
            maxLength: _read ? null : 4000,
            onChanged: (_) => _changed(),
            decoration: _box(_read ? tx('Paste the secret text') : tx('Your message')),
          ),
          const SizedBox(height: 10),
          _PassField(_pass, tx('Password'), onChanged: _changed),
          const SizedBox(height: 6),
          Text(tx('Tell the password another way, not in the same chat. Your message and the password are not saved anywhere.'), style: TextStyle(color: VC.sub, fontSize: 12.5)),
          const SizedBox(height: 14),
          GreenButton(_read ? tx('Read the message') : tx('Make the secret text'), busy: _busy, onPressed: _go),
          if (_out.isNotEmpty) ...[const SizedBox(height: 16), _TextResult(_read ? tx('The message') : tx('Secret text'), _out)],
        ],
      );
}

// ======================= Hidden message in a photo =======================
class StegoPage extends StatefulWidget {
  const StegoPage({super.key});
  @override
  State<StegoPage> createState() => _StegoPageState();
}

class _StegoPageState extends State<StegoPage> {
  final _text = TextEditingController(), _pass = TextEditingController();
  bool _read = false, _busy = false, _needPass = false;
  Uint8List? _photo, _made;
  String _out = '';

  @override
  void dispose() {
    _text.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      Uint8List? b;
      if (_read) {
        // the untouched file is needed, so the file picker and not the photo picker
        final group = XTypeGroup(label: tx('Photo'), mimeTypes: <String>['image/png'], uniformTypeIdentifiers: <String>['public.png']);
        b = await (await openFile(acceptedTypeGroups: <XTypeGroup>[group]))?.readAsBytes();
      } else {
        b = await (await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 92))?.readAsBytes();
      }
      if (b == null || !mounted) return;
      if (b.length > 6000000) return _toast(context, tr('mediaTooBig'));
      setState(() {
        _photo = b;
        _made = null;
        _out = '';
        _needPass = false;
      });
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  Future<void> _go() async {
    if (_photo == null) return _toast(context, tx('Choose a photo first.'));
    if (!_read && _text.text.trim().isEmpty) return _toast(context, tx('Write a message first.'));
    if (!_read && _pass.text.isNotEmpty && _pass.text.length < 4) return _toast(context, tx('The password needs 4 letters or more.'));
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final r = await BotApi.I.api(_read ? '/api/stego/read' : '/api/stego/hide',
          body: {'photo': base64Encode(_photo!), 'password': _pass.text, if (!_read) 'text': _text.text.trim()});
      if (!mounted) return;
      setState(() {
        if (!_read) {
          _made = base64Decode(r['photo'].toString());
        } else if (r['locked'] == true) {
          _needPass = true;
        } else {
          _out = r['text'].toString();
        }
      });
      if (_read && r['locked'] == true) _toast(context, tx('This photo has a password. Type it and try again.'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send() async {
    final to = await _pickChat(context, '/api/stego/send');
    if (to == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await BotApi.I.api('/api/stego/send', body: {'jid': to['jid'], 'photo': base64Encode(_made!)});
      if (mounted) _toast(context, tx('Sent to {name}', {'name': '${to['name']}'}));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    try {
      final name = 'Zonara-${DateTime.now().millisecondsSinceEpoch ~/ 1000}.png';
      final f = File('${await Downloads.getTempDir()}/$name');
      await f.writeAsBytes(_made!);
      await const MethodChannel('zane/media').invokeMethod<String>('save', {'path': f.path, 'name': name, 'mime': 'image/png'});
      if (mounted) _toast(context, tr('saved'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _made != null || _out.isNotEmpty;
    return _ToolFrame(
      title: tx('Hidden message in photo'),
      hero: FlowHero(icon: Icons.image_search_rounded, colors: const [_spyA, _spyB], title: tx('Hidden message in photo'), sub: tx('It looks like a normal photo. The message is inside it.')),
      children: [
        _two(tx('Hide'), tx('Read'), _read, (v) => setState(() {
              _read = v;
              _photo = _made = null;
              _out = '';
              _needPass = false;
            })),
        const SizedBox(height: 18),
        FlowSteps([tx('Photo'), _read ? tx('Read') : tx('Message'), tx('Result')], done ? 3 : _photo == null ? 0 : (_read || _text.text.trim().isNotEmpty) ? 2 : 1),
        const SizedBox(height: 18),
        Material(
          color: VC.card,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _busy ? null : _pick,
            child: SizedBox(
              height: 190,
              child: _photo == null
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.add_photo_alternate_rounded, size: 44, color: VC.green),
                      const SizedBox(height: 8),
                      Text(_read ? tx('Choose the photo file (PNG)') : tx('Choose a photo'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ])
                  : Image.memory(_made ?? _photo!, fit: BoxFit.contain, gaplessPlayback: true),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (!_read) ...[
          TextField(controller: _text, minLines: 2, maxLines: 5, maxLength: 2000, onChanged: (_) => setState(() => _made = null), decoration: _box(tx('Message to hide'))),
          const SizedBox(height: 6),
        ],
        if (!_read || _needPass) _PassField(_pass, _read ? tx('Password') : tx('Password (you can leave it empty)'), onChanged: () => setState(() => _made = null)),
        const SizedBox(height: 14),
        if (_made == null) GreenButton(_read ? tx('Read the message') : tx('Hide the message'), busy: _busy, onPressed: _go),
        if (_made != null) ...[
          GreenButton(tx('Send in WhatsApp'), busy: _busy, onPressed: _send),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _save, icon: const Icon(Icons.download_rounded, size: 18), label: Text(tx('Save to the phone'))),
        ],
        if (_out.isNotEmpty) ...[const SizedBox(height: 16), _TextResult(tx('The message'), _out)],
        const SizedBox(height: 12),
        Text(tx('Always send this photo as a document (file). When it is sent as a normal photo, WhatsApp makes it smaller and the message is lost.'), style: TextStyle(color: VC.sub, fontSize: 12.5)),
      ],
    );
  }
}

// ======================= Self-destruct message =======================
class BoomPage extends StatefulWidget {
  const BoomPage({super.key});
  @override
  State<BoomPage> createState() => _BoomPageState();
}

class _BoomPageState extends State<BoomPage> {
  final _text = TextEditingController();
  Map? _to;
  int _secs = 30;
  bool _busy = false;
  DateTime? _until;
  int _total = 1;
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    _text.dispose();
    super.dispose();
  }

  static String _label(int s) => s < 60
      ? tx('{n} seconds', {'n': '$s'})
      : s < 3600
          ? tx('{n} minutes', {'n': '${s ~/ 60}'})
          : tx('{n} hours', {'n': '${s ~/ 3600}'});

  Future<void> _go() async {
    if (_to == null) return _toast(context, tx('Choose a chat.'));
    if (_text.text.trim().isEmpty) return _toast(context, tx('Write a message first.'));
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await BotApi.I.api('/api/boom', body: {'jid': _to!['jid'], 'text': _text.text.trim(), 'secs': _secs});
      if (!mounted) return;
      _text.clear();
      setState(() {
        _total = _secs;
        _until = DateTime.now().add(Duration(seconds: _secs));
      });
      _t?.cancel();
      _t = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted) return;
        setState(() {});
        if (_until!.isBefore(DateTime.now())) _t?.cancel();
      });
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final left = _until == null ? 0 : _until!.difference(DateTime.now()).inSeconds + 1;
    return _ToolFrame(
      title: tx('Self-destruct message'),
      hero: FlowHero(icon: Icons.timer_rounded, colors: const [_boomA, _boomB], title: tx('Self-destruct message'), sub: tx('The bot deletes it for everyone when the time is over.')),
      children: [
        FlowSteps([tx('Chat'), tx('Message'), tx('Time'), tx('Send')], _to == null ? 0 : _text.text.trim().isEmpty ? 1 : 3, color: _boomA),
        const SizedBox(height: 18),
        _chatRow(_to, () async {
          final c = await _pickChat(context, '/api/boom');
          if (c != null && mounted) setState(() => _to = c);
        }),
        const SizedBox(height: 12),
        TextField(controller: _text, minLines: 2, maxLines: 6, maxLength: 3500, onChanged: (_) => setState(() {}), decoration: _box(tx('Your message'))),
        const SizedBox(height: 4),
        Text(tx('Delete after'), style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final s in const [10, 30, 60, 300, 3600, 86400])
            ChoiceChip(label: Text(_label(s)), selected: _secs == s, showCheckmark: false, onSelected: (_) => setState(() => _secs = s)),
        ]),
        const SizedBox(height: 14),
        GreenButton(tx('Send'), busy: _busy, onPressed: _go),
        if (_until != null) ...[
          const SizedBox(height: 16),
          VCard(
            child: Row(children: [
              SizedBox(
                width: 46,
                height: 46,
                child: CircularProgressIndicator(value: left > 0 ? (left / _total).clamp(0.0, 1.0) : 0, strokeWidth: 5, color: _boomA, backgroundColor: VC.line),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(left > 0 ? tx('Sent. It will be deleted in {t}.', {'t': _label(left)}) : tx('The time is over. The bot is deleting it for everyone.'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Text(tx('Someone can still read it, take a screenshot or copy it before it is deleted.'), style: TextStyle(color: VC.sub, fontSize: 12.5)),
      ],
    );
  }
}

// ======================= Hacker prank =======================
class PrankPage extends StatefulWidget {
  const PrankPage({super.key});
  @override
  State<PrankPage> createState() => _PrankPageState();
}

class _PrankPageState extends State<PrankPage> {
  static const _lines = ['💻 Hacking your phone...', '📡 Connecting... 12%', '🔓 Opening files... 47%', '📂 Copying photos... 83%', '⚠️ Almost done... 99%', '😂 Just kidding! Nothing was hacked.\nThis was a prank with Zanebot.'];
  Map? _to;
  bool _busy = false;
  int _i = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (mounted) setState(() => _i = (_i + 1) % _lines.length);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _go() async {
    if (_to == null) return _toast(context, tx('Choose a chat.'));
    setState(() => _busy = true);
    try {
      await BotApi.I.api('/api/prank', body: {'jid': _to!['jid']});
      if (mounted) _toast(context, tx('Started. Look at the chat in WhatsApp.'));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _ToolFrame(
        title: tx('Hacker prank'),
        hero: FlowHero(icon: Icons.terminal_rounded, colors: const [Color(0xFF2F9E5B), Color(0xFF123524)], title: tx('Hacker prank'), sub: tx('Only a joke. Nothing on the other phone is touched.')),
        children: [
          FlowSteps([tx('Chat'), tx('Start')], _to == null ? 0 : 1),
          const SizedBox(height: 18),
          _chatRow(_to, () async {
            final c = await _pickChat(context, '/api/prank');
            if (c != null && mounted) setState(() => _to = c);
          }),
          const SizedBox(height: 14),
          Text(tx('What they see'), style: TextStyle(color: VC.sub, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Container(
            height: 96,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: const Color(0xFF0D1712), borderRadius: BorderRadius.circular(16)),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Align(
                key: ValueKey(_i),
                alignment: Alignment.centerLeft,
                child: Text(_lines[_i], style: const TextStyle(color: Color(0xFF6CF0A5), fontSize: 15.5, height: 1.35, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          GreenButton(tx('Start the prank'), busy: _busy, onPressed: _go),
          const SizedBox(height: 12),
          Text(tx('The last line always says it was a joke. Do not do this to someone who gets scared easily.'), style: TextStyle(color: VC.sub, fontSize: 12.5)),
        ],
      );
}

// ======================= Password toolkit =======================
class PasswordPage extends StatefulWidget {
  const PasswordPage({super.key});
  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  final _pass = TextEditingController();
  int _len = 16;
  bool _upper = true, _digits = true, _signs = true, _busy = false;
  late String _made = makePassword(_len);
  int? _leaks; // null = not checked

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  void _make() => setState(() => _made = makePassword(_len, upper: _upper, digits: _digits, signs: _signs));

  Future<void> _check() async {
    if (_pass.text.isEmpty) return _toast(context, tx('Type a password first.'));
    FocusScope.of(context).unfocus();
    final asked = _pass.text;
    setState(() => _busy = true);
    try {
      final n = await leakCount(asked);
      if (mounted && _pass.text == asked) setState(() => _leaks = n);
    } catch (_) {
      if (mounted) _toast(context, tx('The leak list could not be reached. Try again.'));
    }
    if (mounted) setState(() => _busy = false);
  }

  static String _time(double s) {
    String n(double v) => v < 10 ? v.toStringAsFixed(0) : v.round().toString();
    if (s < 1) return tx('less than a second');
    if (s < 60) return tx('{n} seconds', {'n': n(s)});
    if (s < 3600) return tx('{n} minutes', {'n': n(s / 60)});
    if (s < 86400) return tx('{n} hours', {'n': n(s / 3600)});
    if (s < 31557600) return tx('{n} days', {'n': n(s / 86400)});
    if (s < 31557600e6) return tx('{n} years', {'n': n(s / 31557600)});
    return tx('more than a million years');
  }

  @override
  Widget build(BuildContext context) {
    final p = _pass.text;
    final leaked = (_leaks ?? 0) > 0;
    final secs = leaked ? 0.0 : crackSeconds(p);
    final level = p.isEmpty ? 0 : secs < 86400 ? 1 : secs < 31557600 * 100 ? 2 : 3;
    final color = level <= 1 ? VC.red : level == 2 ? const Color(0xFFB87400) : VC.green;
    return _ToolFrame(
      title: tx('Password toolkit'),
      hero: FlowHero(icon: Icons.key_rounded, colors: const [_keyA, _keyB], title: tx('Password toolkit'), sub: tx('Your password stays on this phone. For the leak check only 5 letters of its fingerprint are sent.')),
      children: [
        SectionLabel(tx('Check a password')),
        _PassField(_pass, tx('Password'), onChanged: () => setState(() => _leaks = null)),
        if (p.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(children: [
            for (var i = 1; i <= 3; i++)
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 6,
                  margin: EdgeInsets.only(right: i < 3 ? 6 : 0),
                  decoration: BoxDecoration(color: i <= level ? color : VC.line, borderRadius: BorderRadius.circular(4)),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Text('${tx('Time to crack')}: ${_time(secs)}', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 16)),
          Text(tx('This is an estimate.'), style: TextStyle(color: VC.sub, fontSize: 12)),
        ],
        if (_leaks != null) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(leaked ? Icons.gpp_bad_rounded : Icons.verified_user_rounded, color: leaked ? VC.red : VC.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(leaked ? tx('Found {n} times in leaked lists. Stop using it.', {'n': '$_leaks'}) : tx('Not found in the known leaked lists.'),
                  style: TextStyle(fontWeight: FontWeight.w700, color: leaked ? VC.red : VC.green)),
            ),
          ]),
        ],
        const SizedBox(height: 14),
        GreenButton(tx('Check for leaks'), busy: _busy, onPressed: _check),
        const SizedBox(height: 24),
        SectionLabel(tx('Make a strong password')),
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SelectableText(_made, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
            const SizedBox(height: 10),
            Row(children: [
              Text('$_len', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Expanded(
                child: Slider(
                  value: _len.toDouble(),
                  min: 8,
                  max: 32,
                  divisions: 24,
                  activeColor: VC.green,
                  onChanged: (v) {
                    _len = v.round();
                    _make();
                  },
                ),
              ),
            ]),
            Wrap(spacing: 8, children: [
              FilterChip(label: const Text('ABC'), selected: _upper, onSelected: (v) { _upper = v; _make(); }),
              FilterChip(label: const Text('123'), selected: _digits, onSelected: (v) { _digits = v; _make(); }),
              FilterChip(label: const Text('!@#'), selected: _signs, onSelected: (v) { _signs = v; _make(); }),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _make, icon: const Icon(Icons.refresh_rounded, size: 18), label: Text(tx('Another one')))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton.icon(onPressed: () => _copy(context, _made), icon: const Icon(Icons.copy_rounded, size: 18), label: Text(tx('Copy')))),
            ]),
          ]),
        ),
      ],
    );
  }
}

// ======================= Bulk message =======================
class BulkPage extends StatefulWidget {
  const BulkPage({super.key});
  @override
  State<BulkPage> createState() => _BulkPageState();
}

class _BulkPageState extends State<BulkPage> {
  final _text = TextEditingController();
  List<Map>? _people;
  final Set<String> _sel = {};
  String? _error;
  String _q = '';
  int _limit = 50, _left = 0;
  int _step = 0; // 0 people, 1 message, 2 check
  bool _agree = false, _starting = false;
  Map? _job;
  Timer? _t;

  bool get _running => _job != null && const ['wait', 'run'].contains(_job!['state']);
  int get _max => _limit < _left ? _limit : _left;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _warn());
  }

  /// The risk, said once before the tool is used: "Cancel" leaves the page.
  Future<void> _warn() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('bulkRisk') == true || !mounted) return;
    final yes = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
              icon: const Icon(Icons.warning_amber_rounded, size: 40, color: Color(0xFFF2B84B)),
              content: Text(tx('WhatsApp can ban your number for bulk messages. You use this at your own risk.'), textAlign: TextAlign.center),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Cancel'))),
                TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('I understand'))),
              ],
            ));
    if (yes == true) {
      await p.setBool('bulkRisk', true);
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _set(Map r) {
    _limit = ((r['limit'] as num?) ?? 50).toInt();
    _left = ((r['left'] as num?) ?? 0).toInt();
    _job = r['job'] is Map ? r['job'] as Map : null;
    if (_running) {
      _t ??= Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    } else {
      _t?.cancel();
      _t = null;
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await BotApi.I.api('/api/bulk');
      if (!mounted) return;
      setState(() {
        _people = ((r['people'] as List?) ?? []).cast<Map>();
        _set(r);
        if (!_running) _job = null; // an old run is not shown again
      });
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Future<void> _poll() async {
    try {
      final r = await BotApi.I.api('/api/bulk', body: {'state': true});
      if (mounted) setState(() => _set(r));
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_starting) return;
    // 5 seconds with a Cancel button. Nothing has been asked from the server yet, so Cancel always works.
    final go = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => const _Countdown());
    if (go != true || !mounted) return;
    setState(() => _starting = true);
    try {
      final r = await BotApi.I.api('/api/bulk', body: {'jids': _sel.toList(), 'text': _text.text.trim()});
      if (mounted) setState(() => _set(r));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _stop() async {
    try {
      final r = await BotApi.I.api('/api/bulk', body: {'cancel': true});
      if (mounted) setState(() => _set(r));
    } catch (e) {
      if (mounted) _toast(context, _err(e));
    }
  }

  void _toggle(String j) {
    if (!_sel.contains(j) && _sel.length >= _max) return _toast(context, tx('You can choose {n} people now.', {'n': '$_max'}));
    setState(() => _sel.contains(j) ? _sel.remove(j) : _sel.add(j));
  }

  Widget _warning() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFFFF1D6), borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFF8A5B00)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(tx('WhatsApp can ban your number for sending the same message to many people. The typing sign and the waiting time do not protect you from that. You use this at your own risk.'),
                style: const TextStyle(color: Color(0xFF5C4400), fontSize: 13.5, height: 1.35, fontWeight: FontWeight.w600)),
          ),
        ]),
      );

  List<Widget> _peopleStep() {
    final list = (_people ?? []).where((m) => m['name'].toString().toLowerCase().contains(_q)).toList();
    return [
      TextField(onChanged: (v) => setState(() => _q = v.trim().toLowerCase()), decoration: _box(tx('Search'), suffix: Icon(Icons.search_rounded, color: VC.sub))),
      const SizedBox(height: 8),
      Text(tx('Only people who have written to you are here. {n} at a time, {l} left today.', {'n': '$_limit', 'l': '$_left'}), style: TextStyle(color: VC.sub, fontSize: 12.5)),
      const SizedBox(height: 10),
      GreenButton('${tx('Next')}  (${_sel.length})', onPressed: _sel.isEmpty ? null : () => setState(() => _step = 1)),
      const SizedBox(height: 10),
      if (list.isEmpty)
        Padding(padding: const EdgeInsets.all(30), child: Text(tr('noItems'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)))
      else
        Material(
          color: VC.card,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final m in list.take(200))
              CheckboxListTile(
                dense: true,
                value: _sel.contains(m['jid']),
                activeColor: VC.green,
                title: Text(m['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                onChanged: (_) => _toggle(m['jid'].toString()),
              ),
          ]),
        ),
    ];
  }

  List<Widget> _messageStep() => [
        TextField(controller: _text, minLines: 4, maxLines: 9, maxLength: 2000, onChanged: (_) => setState(() {}), decoration: _box(tx('Your message'))),
        const SizedBox(height: 10),
        GreenButton(tx('Next'), onPressed: _text.text.trim().isEmpty ? null : () => setState(() => _step = 2)),
        TextButton(onPressed: () => setState(() => _step = 0), child: Text(tx('Back'))),
      ];

  List<Widget> _checkStep() {
    final typing = (1000 + _text.text.trim().length * 40).clamp(1000, 6000);
    final mins = (_sel.length * (typing + 8000) / 60000).ceil();
    return [
      VCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('{n} people, about {m} minutes', {'n': '${_sel.length}', 'm': '$mins'}), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 6),
          Text(_text.text.trim(), maxLines: 6, overflow: TextOverflow.ellipsis, style: TextStyle(color: VC.sub)),
        ]),
      ),
      const SizedBox(height: 12),
      _warning(),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _agree,
        activeColor: VC.green,
        title: Text(tx('I understand. If my number is banned, it is my own responsibility.'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        onChanged: (v) => setState(() => _agree = v ?? false),
      ),
      const SizedBox(height: 8),
      GreenButton(tx('Send to all'), busy: _starting, onPressed: _agree ? _start : null),
      TextButton(onPressed: () => setState(() => _step = 1), child: Text(tx('Back'))),
    ];
  }

  List<Widget> _runView() {
    final j = _job!;
    final total = ((j['total'] as num?) ?? 1).toInt(), sent = ((j['sent'] as num?) ?? 0).toInt(), failed = ((j['failed'] as num?) ?? 0).toInt();
    final st = j['state'].toString();
    return [
      VCard(
        child: Column(children: [
          const SizedBox(height: 6),
          SizedBox(
            width: 110,
            height: 110,
            child: Stack(fit: StackFit.expand, children: [
              CircularProgressIndicator(value: total == 0 ? 0 : (sent + failed) / total, strokeWidth: 8, color: VC.green, backgroundColor: VC.line),
              Center(child: Text('$sent/$total', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
            ]),
          ),
          const SizedBox(height: 16),
          Text(
              switch (st) {
                'done' => tx('All done'),
                'cancelled' => tx('You stopped it'),
                'stopped' => tx('Stopped: the bot is offline, WhatsApp refused, or the tool was turned off.'),
                _ => (j['now'] ?? '').toString().isEmpty ? tx('Starting…') : tx('Typing to {name}…', {'name': '${j['now']}'}),
              },
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          if (failed > 0) Text(tx('{n} failed', {'n': '$failed'}), style: TextStyle(color: VC.red)),
          const SizedBox(height: 14),
          if (_running)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: VC.red, minimumSize: const Size(0, 50)),
                onPressed: _stop,
                icon: const Icon(Icons.stop_rounded),
                label: Text(tx('Stop')),
              ),
            )
          else
            GreenButton(tx('Done'), onPressed: () => setState(() {
                  _job = null;
                  _sel.clear();
                  _text.clear();
                  _agree = false;
                  _step = 0;
                })),
        ]),
      ),
      if (_running) ...[
        const SizedBox(height: 10),
        Text(tx('It goes on when you leave this page.'), textAlign: TextAlign.center, style: TextStyle(color: VC.sub, fontSize: 12.5)),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => _ToolFrame(
        title: tx('Bulk message'),
        hero: FlowHero(icon: Icons.campaign_rounded, colors: const [_bulkA, _bulkB], title: tx('Bulk message'), sub: tx('One message to many of your chats, sent one by one.')),
        children: [
          FlowSteps([tx('People'), tx('Message'), tx('Check'), tx('Send')], _job != null ? (_running ? 3 : 4) : _step),
          const SizedBox(height: 18),
          if (_error != null) ...[
            Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
            const SizedBox(height: 10),
            Center(child: OutlinedButton(onPressed: _load, child: Text(tr('retry')))),
          ] else if (_people == null)
            Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: VC.green)))
          else if (_job != null)
            ..._runView()
          else if (_step == 0)
            ..._peopleStep()
          else if (_step == 1)
            ..._messageStep()
          else
            ..._checkStep(),
        ],
      );
}

/// 5, 4, 3, 2, 1. Closes with true at zero, false when Cancel is tapped.
class _Countdown extends StatefulWidget {
  const _Countdown();
  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 5));
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _close(true);
    });
    _c.forward();
  }

  void _close(bool v) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(v);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _close(false); // the back button cancels too
        },
        child: AlertDialog(
          backgroundColor: VC.bg,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 8),
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) => SizedBox(
                width: 112,
                height: 112,
                child: Stack(fit: StackFit.expand, children: [
                  CircularProgressIndicator(value: 1 - _c.value, strokeWidth: 8, color: VC.red, backgroundColor: VC.line),
                  Center(child: Text('${(5 - _c.value * 5).ceil().clamp(1, 5)}', style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800))),
                ]),
              ),
            ),
            const SizedBox(height: 18),
            Text(tx('Your number can be banned for this. You are responsible.'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: VC.red, minimumSize: const Size(0, 52)),
                onPressed: () => _close(false),
                child: Text(tx('Cancel'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      );
}
