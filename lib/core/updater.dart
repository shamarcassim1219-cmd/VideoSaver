import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';
import 'ios_gate.dart';
import 'lang.dart';
import 'native.dart';
import 'nav.dart';
import 'theme.dart';

/// In-app updates (same file in Zanebot and ZEN Admin).
/// Asks the license Worker for the newest release and lets Android's own DownloadManager get the APK
/// (UpdateDownloader.kt): it goes on while the app is closed. Found by itself = Wi-Fi only, "Update now" = also mobile
/// data. The APK is checked to be signed with this app's own key, then installed over this app.
class Updater {
  final String worker; // license Worker address
  final String app; // "msbot" or "msadmin"
  final String appName;
  final String Function(String key, String fallback, [Map<String, String> args]) text;

  Updater({required this.worker, required this.app, required this.appName, required this.text});

  static const _ch = MethodChannel('ms/update');
  DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);
  bool _showing = false;

  /// The newest release's info while it is newer than the installed app, otherwise null.
  /// The app shows a dot / banner from this until the person has updated (even after tapping "Later").
  final ValueNotifier<Map<String, dynamic>?> available = ValueNotifier(null);
  DateTime _lastProbe = DateTime.fromMillisecondsSinceEpoch(0);

  /// The background download: {state: none|running|ready|failed, got, total, wait, path, code}. Settings shows it.
  final ValueNotifier<Map<String, dynamic>> download = ValueNotifier(const {'state': 'none'});
  Timer? _watch;

  /// 0..1 while downloading, null when the size is not known yet.
  double? get fraction {
    final got = (download.value['got'] as num?) ?? 0;
    var total = (download.value['total'] as num?) ?? 0;
    if (total <= 0) total = (available.value?['size'] as num?) ?? 0;
    return total > 0 ? (got / total).clamp(0.0, 1.0).toDouble() : null;
  }

  Future<Map<String, dynamic>> readDownload() async {
    try {
      download.value = await _ch.invokeMapMethod<String, dynamic>('dlStatus') ?? const {'state': 'none'};
    } catch (_) {
      download.value = const {'state': 'none'};
    }
    return download.value;
  }

  /// Follows the download while the app is open (stops by itself).
  void _follow() {
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 1), (t) async {
      if ((await readDownload())['state'] != 'running') t.cancel();
    });
  }

  /// The file comes from Cloudflare's data centre nearest to the phone (zanebot.online/get), and only with the part for this
  /// phone's processor: about 13 MB, not 68. GitHub and the Worker's address stay as the second and third way (all phones, 22 MB).
  static String _abi = '';
  static Future<Map<String, dynamic>> _straight(Map<String, dynamic> j) async {
    final code = (j['code'] as num?)?.toInt() ?? 0, name = (j['name'] ?? '').toString();
    if (code <= 0 || !RegExp(r'^[\d.]+$').hasMatch(name)) return j;
    try {
      if (_abi.isEmpty) _abi = await _ch.invokeMethod<String>('abi') ?? '-';
    } catch (_) {
      _abi = '-';
    }
    final part = _abi == 'arm64-v8a' ? '-arm64' : _abi == 'armeabi-v7a' ? '-arm32' : '';
    return {
      ...j,
      'url': 'https://zanebot.online/get/Zanebot-$name-$code$part.apk',
      // the second way has only this phone's part too, so a broken download never turns into the big file
      'url2': 'https://github.com/shamarcassim1219-cmd/VideoSaver/releases/download/msbot-v$name-$code/Zanebot-$name${part.isEmpty ? '.apk' : '$part.pkg'}',
      'url3': j['url'],
      if (part.isNotEmpty) 'size': 0, // the server's size is the one of the file for all phones
    };
  }

  /// Hands the APK to Android's DownloadManager. false = this phone cannot (the sheet then downloads it itself).
  Future<bool> startBackground(Map<String, dynamic> info, {required bool metered}) async {
    try {
      final ok = await _ch.invokeMethod<bool>('dlStart', {
            'url': info['url'].toString(),
            'url2': (info['url2'] ?? '').toString(),
            'code': (info['code'] as num).toInt(),
            'name': (info['name'] ?? '').toString(),
            'metered': metered,
          }) ??
          false;
      if (ok && (await readDownload())['state'] == 'running') _follow();
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearDownload() async {
    _watch?.cancel();
    try {
      await _ch.invokeMethod('dlClear');
    } catch (_) {}
    await readDownload();
  }

  final Map<int, int> _bytes = {};

  /// A small update: the version stays the same, only a part changed. It waits in Settings with its size.
  Future<bool> _small(Map<String, dynamic> j, int mine) async {
    if (j['force'] == true || ((j['min'] as num?)?.toInt() ?? 0) > mine) return false;
    try {
      return await _ch.invokeMethod<String>('versionName') == (j['name'] ?? '').toString();
    } catch (_) {
      return false;
    }
  }

  /// What will really come down: the file with only the changes, or this phone's whole file when there is none.
  Future<int> _size(Map<String, dynamic> j) async {
    final code = (j['code'] as num).toInt();
    final known = _bytes[code];
    if (known != null) return known;
    var urls = <String>[];
    try {
      urls.add(await _ch.invokeMethod<String>('smallUrl', {'code': code, 'name': (j['name'] ?? '').toString()}) ?? '');
    } catch (_) {}
    urls = [...urls, (j['url2'] ?? '').toString()];
    for (final u in urls) {
      if (!u.startsWith('https://')) continue;
      try {
        final r = await http.head(Uri.parse(u)).timeout(const Duration(seconds: 12));
        final n = int.tryParse(r.headers['content-length'] ?? '') ?? 0;
        if (r.statusCode == 200 && n > 0) return _bytes[code] = n;
      } catch (_) {}
    }
    return 0;
  }

  /// Everything that follows from the server's answer: the banner, and (for a new version) the quiet download on Wi-Fi.
  /// True when it is a small update.
  Future<bool> _found(Map<String, dynamic> j, bool newer, int mine) async {
    if (!newer) {
      available.value = null;
      return false;
    }
    if (await _small(j, mine)) {
      // said at once; its size comes a moment later
      if (available.value?['code'] != j['code']) available.value = {...j, 'small': true, 'bytes': _bytes[(j['code'] as num).toInt()] ?? 0};
      _size(j).then((n) {
        if (available.value?['code'] == j['code']) available.value = {...j, 'small': true, 'bytes': n};
      }).ignore();
      return true;
    }
    available.value = j;
    await startBackground(j, metered: false);
    return false;
  }

  /// Tests: as if the last look was long ago.
  @visibleForTesting
  void forgetLook() => _lastProbe = DateTime.fromMillisecondsSinceEpoch(0);

  /// Quiet look for a new version (no sheet): feeds [available]. At most every [every] unless [force].
  Future<void> probe({bool force = false, Duration every = const Duration(minutes: 3)}) async {
    if (isIos) {
      final j = await _iphone();
      if (j != null) available.value = j['newer'] == true ? j : null;
      return;
    }
    if (!force && DateTime.now().difference(_lastProbe) < every) return;
    _lastProbe = DateTime.now();
    try {
      await _ch.invokeMethod('dlSchedule', {'api': '$worker/api/app-update?app=$app'});
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('$worker/api/app-update?app=$app')).timeout(const Duration(seconds: 15));
      final j = await _straight(jsonDecode(r.body) as Map<String, dynamic>);
      final code = (j['code'] as num?)?.toInt() ?? 0;
      final mine = await _ch.invokeMethod<int>('versionCode') ?? 0;
      await _found(j, code > mine && (j['url'] ?? '').toString().startsWith('https://'), mine);
    } catch (_) {
      _lastProbe = DateTime.fromMillisecondsSinceEpoch(0); // no net: the next look asks again
    }
  }

  /// iPhone: {newer, code, name, url} of the newest .ipa, null when the server cannot be asked.
  Future<Map<String, dynamic>?> _iphone() async {
    var l = (await IosGate.config())?['latest'];
    l ??= await _github();
    if (l is! Map) return null;
    final code = (l['build'] as num?)?.toInt() ?? 0, url = (l['url'] ?? '').toString();
    if (!url.startsWith('https://github.com/')) return null;
    return {'newer': code > await Native.versionCode(), 'code': code, 'name': (l['name'] ?? '').toString(), 'url': url};
  }

  /// The same answer straight from the place the files are kept, for when our server does not say it.
  static Future<Map<String, dynamic>?> _github() async {
    try {
      final r = await http.get(Uri.parse('https://api.github.com/repos/shamarcassim1219-cmd/zanbotipa/releases/latest'), headers: const {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 12));
      final tag = ((jsonDecode(r.body) as Map)['tag_name'] ?? '').toString();
      final m = RegExp(r'^ios-v([\d.]+)-(\d+)$').firstMatch(tag);
      if (m == null) return null;
      return {'name': m[1], 'build': int.parse(m[2]!), 'url': 'https://github.com/shamarcassim1219-cmd/zanbotipa/releases/download/$tag/Zanebot.ipa'};
    } catch (_) {
      return null;
    }
  }

  /// "Later" on a non-forced update hides it for this long so it stops popping up on every tap / resume.
  static const _snooze = Duration(hours: 6);

  Future<void> _remember(int code) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('upd_skip_code', code);
    await p.setInt('upd_skip_at', DateTime.now().millisecondsSinceEpoch);
  }

  Future<bool> _snoozed(int code) async {
    final p = await SharedPreferences.getInstance();
    if (p.getInt('upd_skip_code') != code) return false;
    final at = p.getInt('upd_skip_at') ?? 0;
    return DateTime.now().millisecondsSinceEpoch - at < _snooze.inMilliseconds;
  }

  /// "Update" was tapped: the download starts at once, with what is known already. When it is here, Android's "Install" comes by itself.
  Future<void> start(BuildContext context) async {
    final j = available.value;
    if (isIos || j == null || !(j['url'] ?? '').toString().startsWith('https://')) return check(context, force: true, tellIfNone: true);
    if (_showing) return;
    _showing = true;
    try {
      await _sheet(context, j, j['force'] == true);
    } finally {
      _showing = false;
    }
  }

  static const _again = Duration(minutes: 30);

  /// On the home page, for every update, small ones too: "Update" or "Later" and nothing else. After "Later" it is asked again in 30 minutes.
  Future<void> offer(BuildContext context) async {
    final j = available.value;
    if (_showing || j == null) return;
    final p = await SharedPreferences.getInstance(), now = DateTime.now().millisecondsSinceEpoch;
    final since = now - (p.getInt('upd_later_at') ?? 0), code = (j['code'] as num?)?.toInt() ?? 0;
    // "Later" was said to that version only: a newer one is asked about at once
    if (p.getInt('upd_later_code') == code && since >= 0 && since < _again.inMilliseconds) return;
    if (_showing || !context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _showing = true;
    bool? yes;
    try {
      yes = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => PopScope(canPop: false, child: UpdateAsk('${j['name'] ?? ''}')));
    } finally {
      _showing = false;
    }
    // also after "Update": an installation that was closed is not asked for again at once
    await p.setInt('upd_later_code', code);
    await p.setInt('upd_later_at', DateTime.now().millisecondsSinceEpoch);
    if (yes == true && context.mounted) await start(context);
  }

  Future<void> _sheet(BuildContext context, Map<String, dynamic> j, bool forced) => showModalBottomSheet<void>(
        context: context,
        // never dismiss by tapping outside: that was closing it by accident and it kept coming back
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        builder: (_) => _UpdateSheet(updater: this, info: j, forced: forced),
      );

  /// Checks (at most every 30 minutes unless [force]) and shows the update sheet when a newer version exists.
  /// [forceSheet] makes the sheet non-skippable (used by the "Update needed" block screen).
  Future<void> check(BuildContext context, {bool force = false, bool forceSheet = false, bool tellIfNone = false}) async {
    if (isIos) {
      if (_showing) return;
      final j = await _iphone();
      available.value = j?['newer'] == true ? j : (j == null ? available.value : null);
      if (!context.mounted) return;
      if (j == null || j['newer'] != true) {
        if (forceSheet || j == null) {
          await launchUrl(Uri.parse(Config.iosReleases), mode: LaunchMode.externalApplication);
        } else if (tellIfNone) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text('updNone', 'You have the newest version.'))));
        }
        return;
      }
      _showing = true;
      await showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _IphoneSheet(updater: this, info: j));
      _showing = false;
      return;
    }
    if (_showing) return;
    if (!force && !forceSheet && DateTime.now().difference(_lastCheck) < const Duration(minutes: 30)) return;
    _lastCheck = DateTime.now();
    try {
      final r = await http.get(Uri.parse('$worker/api/app-update?app=$app')).timeout(const Duration(seconds: 15));
      final j = await _straight(jsonDecode(r.body) as Map<String, dynamic>);
      final code = (j['code'] as num?)?.toInt() ?? 0;
      final mine = await _ch.invokeMethod<int>('versionCode') ?? 0;
      final small = await _found(j, code > mine && (j['url'] ?? '').toString().startsWith('https://'), mine);
      // a small update never jumps up by itself
      if (small && !force && !forceSheet) return;
      if (code <= mine) {
        if (tellIfNone && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text('updNone', 'You have the newest version.'))));
        }
        return;
      }
      // the download link must be https, or we do not touch it
      final url = (j['url'] ?? '').toString();
      if (!url.startsWith('https://')) {
        if (tellIfNone && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text('updFailed', 'Update failed. Try again later.'))));
        }
        return;
      }
      final forced = forceSheet || j['force'] == true || ((j['min'] as num?)?.toInt() ?? 0) > mine;
      // a user who tapped "Later" is not nagged again until the snooze runs out (unless it is forced)
      if (!forced && !force && !forceSheet && await _snoozed(code)) return;
      if (!context.mounted) return;
      _showing = true;
      await _sheet(context, j, forced);
    } catch (_) {
      // offline or server problem: try again next time. Somebody who asked for it is told.
      if (tellIfNone && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text('updFailed', 'Download failed. Check the internet and try again.'))));
    } finally {
      _showing = false;
    }
  }
}

/// "Update" or "Later".
class UpdateAsk extends StatelessWidget {
  final String name;
  const UpdateAsk(this.name, {super.key});
  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: VC.dialog,
        insetPadding: const EdgeInsets.symmetric(horizontal: 34),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: AppLogo(size: 76)),
              const SizedBox(height: 18),
              Text(tx('New update'), textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -.4, color: VC.text)),
              if (name.isNotEmpty) Text('Zonara $name', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VC.sub)),
              const SizedBox(height: 22),
              Row(children: [
                Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.soft, foregroundColor: VC.text, minimumSize: const Size.fromHeight(52)), onPressed: () => Navigator.pop(context, false), child: Text(tr('updLater')))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: VC.green, foregroundColor: VC.on, minimumSize: const Size.fromHeight(52)), onPressed: () => Navigator.pop(context, true), child: Text(tx('Update')))),
              ]),
            ]),
          ),
        ),
      );
}

/// iPhone, Settings > Check for updates: says whether this is the newest version, and at the bottom which one is the newest.
class IphoneUpdatePage extends StatefulWidget {
  final Updater updater;
  const IphoneUpdatePage({super.key, required this.updater});
  @override
  State<IphoneUpdatePage> createState() => _IphoneUpdatePageState();
}

class _IphoneUpdatePageState extends State<IphoneUpdatePage> {
  Map<String, dynamic>? _info;
  int _mine = 0;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      _mine = await Native.versionCode();
    } catch (_) {}
    _info = await widget.updater._iphone();
    widget.updater.available.value = _info?['newer'] == true ? _info : null;
    if (mounted) setState(() => _busy = false);
  }

  Widget _line(String a, String b) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(children: [
          Expanded(child: Text(a, style: TextStyle(color: VC.sub, fontSize: 15))),
          Text(b, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final i = _info, newer = i?['newer'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Check for updates'), style: const TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 32), children: [
        const Center(child: AppLogo(size: 84)),
        const SizedBox(height: 18),
        if (_busy)
          Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5, color: VC.green)))
        else
          Text(i == null ? tx('Could not check right now. Try again.') : tx(newer ? 'A new version is ready' : 'You have the newest version'),
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        const SizedBox(height: 20),
        if (newer) ...[_IphoneInstall(info: i!), const SizedBox(height: 16)],
        if (!_busy && i == null) ...[
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VC.green, minimumSize: const Size.fromHeight(50)),
            onPressed: _load,
            child: Text(tr('retry')),
          ),
          const SizedBox(height: 16),
        ],
        VCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Column(children: [
            _line(tx('Your version'), '${Config.appVersion}${_mine > 0 ? ' ($_mine)' : ''}'),
            Divider(height: 1, color: VC.rowLine),
            _line(tx('Latest version'), i == null ? '-' : '${i['name']} (${i['code']})'),
          ]),
        ),
      ]),
    );
  }
}

/// iPhone: Apple lets only the App Store install an app by itself, so the new file goes to the tool that installed this one.
class _IphoneSheet extends StatelessWidget {
  final Updater updater;
  final Map<String, dynamic> info;
  const _IphoneSheet({required this.updater, required this.info});
  @override
  Widget build(BuildContext context) {
    final t = updater.text, name = '${info['name']} (${info['code']})';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Icon(Icons.system_update_rounded, color: VC.green, size: 44),
          const SizedBox(height: 12),
          Text(t('updTitle', 'Update available'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(t('updNew', '${updater.appName} $name is ready', {'app': updater.appName, 'v': name}), textAlign: TextAlign.center, style: TextStyle(color: VC.sub)),
          const SizedBox(height: 12),
          _IphoneInstall(info: info),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('updLater', 'Later'))),
        ]),
      ),
    );
  }
}

/// The buttons that install the new .ipa (the update sheet and the update page).
class _IphoneInstall extends StatefulWidget {
  final Map<String, dynamic> info;
  const _IphoneInstall({required this.info});
  @override
  State<_IphoneInstall> createState() => _IphoneInstallState();
}

class _IphoneInstallState extends State<_IphoneInstall> {
  final List<(String, String)> _tools = []; // name, address that opens the tool with the new file

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    final url = Uri.encodeQueryComponent(widget.info['url'].toString());
    for (final (name, scheme) in const [('SideStore', 'sidestore'), ('AltStore', 'altstore')]) {
      try {
        if (await canLaunchUrl(Uri.parse('$scheme://'))) _tools.add((name, '$scheme://install?url=$url'));
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  void _go(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  Widget _main(String label, String url) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: () => _go(url),
            style: FilledButton.styleFrom(backgroundColor: VC.green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
            _tools.isEmpty
                ? tx('Download the new file and install it over this app, with the same tool and the same Apple ID as before. Do not delete the app: your login stays.')
                : tx('Tap the button: the new version is installed over this one and your login stays.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: VC.sub, height: 1.45)),
        const SizedBox(height: 6),
        for (final (tool, url) in _tools) _main(tx('Update with {tool}', {'tool': tool}), url),
        if (_tools.isEmpty) _main(tx('Download the new version'), widget.info['url'].toString()),
        if (_tools.isNotEmpty) TextButton(onPressed: () => _go(widget.info['url'].toString()), child: Text(tx('Download the new version'))),
        TextButton(onPressed: () => _go(Config.iosReleases), child: Text(tx('How to install it'))),
      ]);
}

class _UpdateSheet extends StatefulWidget {
  final Updater updater;
  final Map<String, dynamic> info;
  final bool forced;
  const _UpdateSheet({required this.updater, required this.info, required this.forced});
  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  double? _progress = 0; // null = not downloading
  String? _msg;
  String? _apk;

  @override
  void initState() {
    super.initState();
    // "Update" was tapped already: the download starts (or the one that is going is shown) without a second tap
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  @override
  void dispose() {
    // the page under it can go away with this sheet (log out, the app opened again): "Update" must work the next time all the same
    u._showing = false;
    super.dispose();
  }

  int get _code => (widget.info['code'] as num?)?.toInt() ?? 0;

  Updater get u => widget.updater;
  String t(String k, String f, [Map<String, String> a = const {}]) => u.text(k, f, a);
  bool get _working => _progress != null; // downloading / verifying / installing
  bool _bg = false; // Android is downloading: the sheet may be closed, the download goes on
  String _wait = '', _mb = '';

  /// Through Android's DownloadManager. Returns the APK's path, '' = closed meanwhile, null = download it here instead.
  Future<String?> _background() async {
    var restarts = 0, still = 0;

    num last = -1;
    // starting a running download again would throw away what it has got so far
    final now = await u.readDownload();
    final going = now['state'] == 'running' && now['wait'] != 'wifi' && (now['code'] as num?)?.toInt() == _code;
    if (!going && !await u.startBackground(widget.info, metered: true)) return null;
    if (mounted) setState(() => _bg = true);
    while (mounted) {
      final d = await u.readDownload();
      if (!mounted) break;
      if (d['state'] == 'ready') {
        setState(() => _bg = false);
        return (d['path'] ?? '').toString();
      }
      if ((d['state'] == 'failed' || d['wait'] == 'wifi') && restarts++ < 2) {
        if (!await u.startBackground(widget.info, metered: true)) return null;
      } else if (d['state'] == 'none') {
        if (mounted) setState(() { // cancelled in the notification bar
          _bg = false;
          _progress = null;
        });
        return '';
      } else if (d['state'] != 'running') {
        break; // failed again
      }
      final got = (d['got'] as num?) ?? 0;
      still = got == last && d['join'] != true ? still + 1 : 0;
      last = got;
      // some phones never let the DownloadManager begin: get it inside the app instead
      // (or it keeps "waiting for the internet" although there is one): nothing came for 10 seconds
      if (still >= 11 && (got <= 0 || d['wait'] == 'net')) break;
      setState(() {
        _progress = (u.fraction ?? 0).clamp(0.0, 0.99).toDouble();
        _wait = (d['wait'] ?? '').toString();
        final all = (d['total'] as num?) ?? 0;
        _mb = all > 0 ? '${(all / 1048576).toStringAsFixed(1)} MB' : '';
      });
      await Future.delayed(const Duration(milliseconds: 900));
    }
    if (!mounted) return ''; // closed: the download goes on and a notification comes when it is done
    setState(() => _bg = false);
    await u.clearDownload();
    return null;
  }

  Future<void> _go() async {
    const ch = MethodChannel('ms/update');
    if (_apk == null) {
      setState(() {
        _progress = 0;
        _msg = null;
      });
      final bg = await _background();
      if (!mounted || bg == '') return;
      _apk = bg;
    }
    if (_apk == null) {
      try {
        final url = widget.info['url'].toString();
        if (!url.startsWith('https://')) throw Exception('bad url');
        final dir = await ch.invokeMethod<String>('cacheDir') ?? '';
        final file = File('$dir/update-${widget.info['code']}.apk');
        // A dropped connection is common on mobile data: it goes on where it stopped. Three tries at each address.
        final urls = [url, for (final k in const ['url2', 'url3']) if ((widget.info[k] ?? '').toString().startsWith('https://')) widget.info[k].toString()];
        if (await file.exists()) await file.delete();
        Object? lastError;
        var ok = false;
        for (var attempt = 0; attempt < urls.length * 3 && !ok && mounted; attempt++) {
          if (attempt > 0) await Future.delayed(const Duration(seconds: 2));
          // another address can be another file: what came from the one before cannot be continued
          if (attempt > 0 && attempt % 3 == 0 && await file.exists()) await file.delete();
          final size = attempt < 3 ? (widget.info['size'] as num?)?.toInt() ?? 0 : 0;
          final client = http.Client();
          IOSink? sink;
          try {
            var got = await file.exists() ? await file.length() : 0;
            final req = http.Request('GET', Uri.parse(urls[attempt ~/ 3]));
            if (got > 0) req.headers['Range'] = 'bytes=$got-';
            final res = await client.send(req).timeout(const Duration(seconds: 30));
            if (res.statusCode != 200 && res.statusCode != 206) throw Exception('HTTP ${res.statusCode}');
            if (res.statusCode == 200) got = 0; // this server cannot go on in the middle
            final total = size > 0 ? size : got + (res.contentLength ?? 0);
            sink = file.openWrite(mode: got > 0 ? FileMode.append : FileMode.write);
            await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
              sink.add(chunk);
              got += chunk.length;
              if (total > 0 && mounted) setState(() => _progress = (got / total).clamp(0.0, 0.99).toDouble());
            }
            await sink.close();
            sink = null;
            // a dropped connection can end the stream early without an error
            if (total > 0 && got < total) throw Exception('incomplete download ($got/$total)');
            if (total > 0 && got > total) {
              await file.delete();
              throw Exception('wrong size');
            }
            if (await file.length() < 1024 * 100) throw Exception('file too small');
            ok = true;
          } catch (e) {
            lastError = e;
            try {
              await sink?.close();
            } catch (_) {}
          } finally {
            client.close();
          }
        }
        if (!ok) throw lastError ?? Exception('download failed');
        _apk = file.path;
      } catch (_) {
        if (mounted) {
          setState(() {
            _progress = null;
            _msg = t('updFailed', 'Download failed. Check the internet and try again.');
          });
        }
        return;
      }
    }
    // security: only install an APK signed with this app's own key (blocks a tampered download link)
    try {
      if (mounted) setState(() => _progress = 1);
      final okSig = await ch.invokeMethod<bool>('verifyApk', {'path': _apk}) ?? false;
      if (!okSig) {
        _apk = null; // throw the bad file away, download a fresh one next time
        await u.clearDownload();
        if (mounted) {
          setState(() {
            _progress = null;
            _msg = t('updBadSig', 'This update could not be verified. Get it only from inside the app.');
          });
        }
        return;
      }
    } catch (_) {
      // old build without verifyApk: fall through to the normal installer, which also checks the signature
    }
    if (await ch.invokeMethod<bool>('canInstall') != true) {
      await ch.invokeMethod('openInstallSettings');
      if (mounted) {
        setState(() {
          _progress = null;
          _msg = t('updAllow', 'Allow installs from ${u.appName}, then tap Update now again.');
        });
      }
      // keep checking for 2 minutes: as soon as the user allows it, the install opens by itself
      for (var i = 0; i < 120 && mounted; i++) {
        await Future.delayed(const Duration(seconds: 1));
        if (await ch.invokeMethod<bool>('canInstall') == true) break;
      }
      if (!mounted || await ch.invokeMethod<bool>('canInstall') != true) return;
    }
    try {
      if (mounted) setState(() => _progress = 1);
      // Android 12 and newer: it installs by itself and the app closes. What the phone does not allow goes the usual way.
      var self = false;
      try {
        self = await ch.invokeMethod<bool>('installSelf', {'path': _apk, 'code': _code}) ?? false;
      } catch (_) {} // an older build
      if (self) {
        for (var i = 0; i < 90 && mounted; i++) {
          await Future.delayed(const Duration(milliseconds: 700));
          if (await ch.invokeMethod<String>('installState') != 'run') break;
        }
        if (!mounted) return;
      }
      // download is done and verified -> go straight to the installer, no extra tap needed
      await ch.invokeMethod('install', {'path': _apk});
      // the installer is open; if it was closed without installing, "Install now" opens it again (no new download)
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) {
        setState(() {
          _progress = null;
          _msg = null;
        });
      }
    } catch (e) {
      _apk = null; // download again next time
      await u.clearDownload();
      if (mounted) {
        setState(() {
          _progress = null;
          _msg = t('updFailed', 'Download failed. Check the internet and try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // follows the app's light / dark colours
    final dark = Theme.of(context).brightness == Brightness.dark;
    final green = dark ? const Color(0xFFEADCC6) : const Color(0xFF6B5638);
    final sub = dark ? const Color(0xFFABA8A2) : const Color(0xFF6E6559);
    final track = dark ? const Color(0xFF373738) : const Color(0xFFE2D9CA);
    final red = dark ? const Color(0xFFFF6B5E) : const Color(0xFFC9362B);
    // back button: blocked while installing or forced; otherwise it closes (and remembers the snooze)
    final canClose = !widget.forced && (!_working || _bg);
    return PopScope(
      canPop: canClose,
      onPopInvoked: (didPop) {
        if (didPop) u._remember(_code);
      },
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 16, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 40,
              child: Row(children: [
                Expanded(child: Text('${u.appName} ${widget.info['name'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                if (canClose)
                  IconButton(
                      onPressed: () {
                        u._remember(_code);
                        Navigator.pop(context);
                      },
                      icon: Icon(Icons.close_rounded, color: sub)),
              ]),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _progress != null
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: _progress == 0 ? null : _progress, minHeight: 8, color: green, backgroundColor: track),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _progress! >= 1 ? t('updInstalling', 'Installing…') : '${(_progress! * 100).round()}%${_mb.isEmpty ? '' : '  ·  $_mb'}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: sub),
                      ),
                      if (_progress! >= 1) Text(tx('Zonara closes for a moment'), textAlign: TextAlign.center, style: TextStyle(color: sub, fontSize: 13)),
                      if (_bg && _wait.isNotEmpty)
                        Text(t('updWait', 'Waiting for the internet…'), textAlign: TextAlign.center, style: TextStyle(color: red, fontSize: 13)),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_msg != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_msg!, textAlign: TextAlign.center, style: TextStyle(color: red))),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _go,
                          style: FilledButton.styleFrom(backgroundColor: green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                          child: Text(_apk != null ? t('updInstall', 'Install') : t('updNow', 'Update'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
