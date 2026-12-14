import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'remote.dart';

/// Unity ads through the official Android SDK (UnityAdsBridge.kt). Everything is set in the admin app
/// (Shamar > Control > Unity ads): on/off, Game ID, test mode, banner + interstitial placements, minutes between interstitials.
class Ads extends ChangeNotifier {
  Ads._() {
    _ch.setMethodCallHandler((call) async {
      if (call.method != 'event') return;
      final a = (call.arguments as Map?) ?? {};
      final type = a['type']?.toString();
      switch (type) {
        case 'ready':
          ready = true;
          _loadInter();
          notifyListeners();
        case 'loaded':
          if (a['placement'] == _inter) _interLoaded = true;
        case 'loadFailed':
          if (a['placement'] == _inter) _interLoaded = false;
        case 'started':
          _lastInter = DateTime.now();
        case 'done' || 'showFailed':
          _showing = false;
          _loadInter();
      }
    });
  }
  static final I = Ads._();
  static const _ch = MethodChannel('zane/ads');

  bool _started = false, ready = false, _interLoaded = false, _showing = false;
  String _gameId = '';
  DateTime _lastInter = DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic> get _cfg => Remote.I.ads;
  bool get on => _cfg['enabled'] == true && (_cfg['game_id'] ?? '').toString().trim().isNotEmpty;
  bool get bannerOn => on && ready && _cfg['banner_on'] == true && banner.isNotEmpty;
  String get banner => (_cfg['banner'] ?? '').toString().trim();
  String get _inter => (_cfg['interstitial'] ?? '').toString().trim();

  /// Called when the admin's settings arrive or change.
  Future<void> sync() async {
    if (on) {
      final id = _cfg['game_id'].toString().trim();
      if (!_started || id != _gameId) {
        _started = true;
        _gameId = id;
        try {
          await _ch.invokeMethod('init', {'gameId': id, 'test': _cfg['test'] != false});
        } catch (e) {
          debugPrint('Unity init: $e');
        }
      }
    }
    notifyListeners();
  }

  void _loadInter() {
    if (!ready || _inter.isEmpty) return;
    _ch.invokeMethod('load', {'placement': _inter}).catchError((_) => null);
  }

  /// Full-screen ad (on Download). Shown at most every "inter_every_min" minutes (0 = every time).
  /// Does not wait: the download keeps going behind the ad.
  void showInterstitial() {
    if (!on || !ready || _showing) return;
    final every = ((_cfg['inter_every_min'] as num?) ?? 10).toInt();
    if (DateTime.now().difference(_lastInter).inMinutes < every) return;
    if (!_interLoaded) return _loadInter();
    _showing = true;
    _interLoaded = false;
    _ch.invokeMethod('show', {'placement': _inter}).catchError((_) {
      _showing = false;
      return null;
    });
  }
}

/// Banner at the bottom of the app (above the tabs). Takes no space when ads are off.
class AdBanner extends StatelessWidget {
  const AdBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Ads.I,
        builder: (context, _) => !Ads.I.bannerOn || defaultTargetPlatform != TargetPlatform.android
            ? const SizedBox.shrink()
            : Container(
                color: Colors.white,
                height: 52,
                alignment: Alignment.center,
                child: SizedBox(
                  width: 320,
                  height: 50,
                  child: AndroidView(
                    key: ValueKey(Ads.I.banner),
                    viewType: 'zane/banner',
                    creationParams: {'placement': Ads.I.banner},
                    creationParamsCodec: const StandardMessageCodec(),
                  ),
                ),
              ),
      );
}
