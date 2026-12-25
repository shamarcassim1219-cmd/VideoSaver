part of 'zen_chat.dart';

String zenLink(String id) => '${Config.botServer}/u/$id';

/// Another person's profile: follow, write, and the share button in the corner.
class ZenProfilePage extends StatefulWidget {
  final String user, link; // one of the two
  const ZenProfilePage({super.key, this.user = '', this.link = ''});
  @override
  State<ZenProfilePage> createState() => _ZenProfilePageState();
}

class _ZenProfilePageState extends State<ZenProfilePage> {
  Map<String, dynamic>? _p;
  String? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Zen.get('profile', widget.link.isNotEmpty ? {'link': widget.link} : {'u': widget.user});
      if (mounted) setState(() => _p = d);
    } catch (e) {
      if (mounted) setState(() => _err = _why(e));
    }
  }

  Map<String, dynamic> get _u => (_p!['user'] as Map).cast<String, dynamic>();

  Future<void> _act(String p, Map<String, dynamic> b, [String? said]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Zen.post(p, b);
      await _load();
      if (said != null && mounted) _say(context, said);
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _editName() async {
    final c = TextEditingController(text: (_u['nick'] ?? '').toString());
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: VC.dialog,
        title: Text(tx('Edit name')),
        content: TextField(controller: c, maxLength: 30, autofocus: true, decoration: InputDecoration(hintText: '@${_p!['name']}', helperText: tx('Only you see this name.'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('save'))),
        ],
      ),
    );
    if (v != null && mounted) await _act('nick', {'user': _u['id'], 'name': v});
  }

  void _share() {
    final p = _p!, link = zenLink('${p['link']}'), blocked = p['blocked'] == true, muted = _u['mute'] == true;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VC.dialog,
      showDragHandle: true,
      builder: (s) {
        Widget b(IconData i, String t, Color c, VoidCallback f) => Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  Navigator.pop(s);
                  f();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    CircleAvatar(radius: 26, backgroundColor: c, child: Icon(i, color: Colors.white)),
                    const SizedBox(height: 7),
                    Text(t, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12)),
                  ]),
                ),
              ),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                b(Icons.link_rounded, tx('Copy link'), const Color(0xFF1D9BF0), () {
                  Clipboard.setData(ClipboardData(text: link));
                  _say(context, tr('copied'));
                }),
                b(Icons.share_rounded, tx('Share'), const Color(0xFF25D366), () => const MethodChannel('zane/media').invokeMethod('shareText', {'text': link}).catchError((_) => null)),
                b(Icons.edit_rounded, tx('Edit name'), VC.green, _editName),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                b(muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded, muted ? tx('Unmute') : tx('Mute'), const Color(0xFFE08A00), () async {
                  if (await zenMute(context, '${_u['id']}', muted: muted)) _load();
                }),
                b(Icons.block_rounded, blocked ? tx('Unblock') : tx('Block'), VC.red, () => _act('block', {'user': _u['id'], 'on': !blocked}, blocked ? null : tx('Blocked'))),
                b(Icons.flag_rounded, tx('Report'), const Color(0xFF8A5FB8), () => zenReport(context, '${_u['id']}', name: '${_p!['name']}')),
              ]),
            ]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      appBar: AppBar(
        title: Text(p == null ? '' : '@${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [if (p != null) IconButton(tooltip: tx('Share'), icon: const Icon(Icons.reply_rounded, textDirection: TextDirection.rtl), onPressed: _share)],
      ),
      body: p == null
          ? Center(child: _err == null ? CircularProgressIndicator(color: VC.green) : Padding(padding: const EdgeInsets.all(30), child: Text(_err!, textAlign: TextAlign.center)))
          : ListView(padding: const EdgeInsets.fromLTRB(28, 24, 28, 28), children: [
              Center(
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: ((_u['pv'] as num?) ?? 0) > 0
                      ? () => Navigator.of(context).push(smoothRoute(ZenPhoto(url: Zen.url('photo', {'u': '${_u['id']}', 'v': '${_u['pv']}'}), cacheKey: 'zenface-${_u['id']}-${_u['pv']}', title: '@${p['name']}')))
                      : null,
                  child: ZenFace.of(_u, size: 104),
                ),
              ),
              const SizedBox(height: 12),
              Text(zenName(_u), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              if (_u['nick'] != null) Text('@${p['name']}', textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
              const SizedBox(height: 16),
              _Counts(id: '${_u['id']}', followers: (p['followers'] as num).toInt(), following: (p['following'] as num).toInt()),
              const SizedBox(height: 22),
              if (p['isFollowing'] == true)
                OutlinedButton(onPressed: _busy ? null : () => _act('follow', {'user': _u['id'], 'on': false}), child: Text(tx('Following')))
              else if (p['requested'] == true)
                OutlinedButton(onPressed: _busy ? null : () => _act('follow', {'user': _u['id'], 'on': false}), child: Text(tx('Requested')))
              else if (p['blocked'] != true)
                GreenButton(p['followsMe'] == true ? tx('Follow back') : tx('Follow'), busy: _busy, onPressed: () => _act('follow', {'user': _u['id']})),
              const SizedBox(height: 10),
              if (p['blocked'] != true)
                FilledButton.tonal(
                  style: FilledButton.styleFrom(backgroundColor: VC.greenSoft, foregroundColor: VC.green, minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.of(context).push(smoothRoute(ZenRoom(other: _u))),
                  child: Text(tx('Message')),
                ),
              if (p['priv'] == true && p['isFollowing'] != true)
                Padding(padding: const EdgeInsets.only(top: 26), child: Column(children: [Icon(Icons.lock_rounded, color: VC.sub), const SizedBox(height: 8), Text(tx('This account is private.'), style: TextStyle(color: VC.sub))])),
            ]),
    );
  }
}

class _Counts extends StatelessWidget {
  final String id;
  final int followers, following;
  const _Counts({required this.id, required this.followers, required this.following});
  @override
  Widget build(BuildContext context) {
    Widget c(int n, String t, String kind) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(smoothRoute(_ZenFollows(id: id, kind: kind))),
            child: Column(children: [
              Text('$n', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              Text(t, style: TextStyle(fontSize: 12.5, color: VC.sub)),
            ]),
          ),
        );
    return Row(children: [c(followers, tx('Followers'), 'followers'), c(following, tx('Following'), 'following')]);
  }
}

class _ZenFollows extends StatefulWidget {
  final String id, kind;
  const _ZenFollows({required this.id, required this.kind});
  @override
  State<_ZenFollows> createState() => _ZenFollowsState();
}

class _ZenFollowsState extends State<_ZenFollows> {
  List<Map>? _l;
  String? _err;

  @override
  void initState() {
    super.initState();
    Zen.get('follows', {'u': widget.id, 'kind': widget.kind}).then((d) {
      if (mounted) setState(() => _l = ((d['people'] as List?) ?? const []).cast<Map>());
    }, onError: (Object e) {
      if (mounted) setState(() => _err = _why(e));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.kind == 'followers' ? tx('Followers') : tx('Following'), style: const TextStyle(fontWeight: FontWeight.w700))),
        body: _l == null
            ? Center(child: _err == null ? CircularProgressIndicator(color: VC.green) : Padding(padding: const EdgeInsets.all(30), child: Text(_err!, textAlign: TextAlign.center)))
            : ListView.builder(
                itemCount: _l!.length,
                itemBuilder: (_, i) => ListTile(
                  leading: ZenFace.of(_l![i], size: 42),
                  title: Text(zenName(_l![i]), style: const TextStyle(fontWeight: FontWeight.w600)),
                  onTap: () => zenPerson(context, _l![i].cast<String, dynamic>()),
                ),
              ),
      );
}

/// The "Me" tab.
class ZenMeTab extends StatefulWidget {
  final Map<String, dynamic> d;
  final VoidCallback onChanged;
  const ZenMeTab({super.key, required this.d, required this.onChanged});
  @override
  State<ZenMeTab> createState() => _ZenMeTabState();
}

class _ZenMeTabState extends State<ZenMeTab> {
  Map<String, dynamic>? _p;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Zen.get('settings');
      if (mounted) setState(() => _p = d);
    } catch (_) {}
  }

  void _open(Widget w) => Navigator.of(context).push(smoothRoute(w)).then((_) {
        widget.onChanged();
        _load();
      });

  Future<void> _private(bool v) async {
    try {
      final d = await Zen.post('settings', {'priv': v});
      if (mounted) setState(() => _p = d);
      widget.onChanged();
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = (widget.d['me'] as Map?) ?? const {}, p = _p;
    final requests = (((widget.d['inbox'] as Map?)?['requests']) as num?)?.toInt() ?? 0;
    final blocked = ((widget.d['blocked'] as List?) ?? const []).cast<Map>();
    return ListView(padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 8, 16, 20), children: [
      const Align(alignment: Alignment.centerLeft, child: BackButton()),
      Center(child: InkWell(customBorder: const CircleBorder(), onTap: () => _open(_ZenEdit(me: me)), child: ZenFace.of({...me, 'online': false}, size: 104))),
      const SizedBox(height: 10),
      Text('@${me['name'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
      const SizedBox(height: 14),
      _Counts(id: '${me['id']}', followers: (p?['followers'] as num?)?.toInt() ?? 0, following: (p?['following'] as num?)?.toInt() ?? 0),
      const SizedBox(height: 18),
      VCard(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: [
            ListTile(leading: Icon(Icons.edit_rounded, color: VC.green), title: Text(tx('Edit profile')), trailing: Icon(Icons.chevron_right_rounded, color: VC.chevron), onTap: () => _open(_ZenEdit(me: me))),
            if (requests > 0)
              ListTile(leading: Icon(Icons.person_add_alt_1_rounded, color: VC.green), title: Text(tx('Follow requests')), trailing: Badge(backgroundColor: VC.red, label: Text('$requests')), onTap: () => _open(const ZenNewsPage(box: 'followers'))),
            SwitchListTile(secondary: Icon(Icons.lock_rounded, color: VC.green), title: Text(tx('Private account')), value: (p?['priv'] ?? widget.d['priv']) == true, activeColor: VC.green, onChanged: _private),
            ListTile(
              leading: Icon(Icons.share_rounded, color: VC.green),
              title: Text(tx('Share my profile')),
              onTap: () {
                final id = (p?['link'] ?? widget.d['link'] ?? '').toString();
                if (id.isNotEmpty) const MethodChannel('zane/media').invokeMethod('shareText', {'text': zenLink(id)}).catchError((_) => null);
              },
            ),
          ]),
        ),
      ),
      if (blocked.isNotEmpty) ...[
        const SizedBox(height: 18),
        SectionLabel(tx('Blocked')),
        VCard(
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: Column(children: [
              for (final u in blocked)
                ListTile(
                  leading: ZenFace.of(u, size: 38),
                  title: Text('@${u['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: TextButton(
                    onPressed: () async {
                      try {
                        await Zen.post('block', {'user': u['id'], 'on': false});
                        widget.onChanged();
                      } catch (e) {
                        if (context.mounted) _say(context, _why(e));
                      }
                    },
                    child: Text(tx('Unblock')),
                  ),
                ),
            ]),
          ),
        ),
      ],
    ]);
  }
}

/// Photo and name on one page.
class _ZenEdit extends StatefulWidget {
  final Map me;
  const _ZenEdit({required this.me});
  @override
  State<_ZenEdit> createState() => _ZenEditState();
}

class _ZenEditState extends State<_ZenEdit> {
  late Map _me = widget.me;
  late final _name = TextEditingController(text: (widget.me['name'] ?? '').toString());
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<bool> _run(Map<String, dynamic> Function() body, String p) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var ok = false;
    try {
      final d = await Zen.post(p, body());
      if (mounted && d['me'] is Map) setState(() => _me = d['me'] as Map);
      ok = true;
    } catch (e) {
      if (mounted) _say(context, _why(e));
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _photo() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 85);
      if (x == null || !mounted) return;
      final b = await x.readAsBytes();
      await _run(() => {'image': base64Encode(b)}, 'photo');
    } catch (_) {
      if (mounted) _say(context, tr('retry'));
    }
  }

  Future<void> _save() async {
    final v = _name.text.trim().toLowerCase();
    if (v == _me['name']) return Navigator.of(context).pop();
    if (await _run(() => {'name': v}, 'join') && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Edit profile'), style: const TextStyle(fontWeight: FontWeight.w700))),
        body: ListView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 24), children: [
          Center(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _busy ? null : _photo,
              child: Stack(alignment: Alignment.center, children: [
                ZenFace.of({..._me, 'online': false}, size: 124),
                if (_busy) const CircularProgressIndicator(color: Colors.white),
                Positioned(right: 0, bottom: 0, child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: VC.green, shape: BoxShape.circle), child: const Icon(Icons.edit_rounded, size: 18, color: Colors.white))),
              ]),
            ),
          ),
          if (((_me['pv'] as num?) ?? 0) > 0) Center(child: TextButton(onPressed: _busy ? null : () => _run(() => {'remove': true}, 'photo'), child: Text(tx('Remove the photo'), style: TextStyle(color: VC.red)))),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            maxLength: 20,
            autocorrect: false,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]'))],
            decoration: InputDecoration(prefixText: '@', labelText: tx('Your name'), helperText: tx('The name can be changed once in 7 days.'), helperMaxLines: 2),
          ),
          const SizedBox(height: 20),
          GreenButton(tr('save'), busy: _busy, onPressed: _save),
        ]),
      );
}
