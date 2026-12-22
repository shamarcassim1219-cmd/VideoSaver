import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native.dart';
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
          _loadRewarded();
          notifyListeners();
        case 'loaded':
          if (a['placement'] == _inter) _interLoaded = true;
          if (a['placement'] == _rewarded) {
            _rewardLoaded = true;
            _rewardReady?.complete(true);
            _rewardReady = null;
          }
        case 'loadFailed':
          if (a['placement'] == _inter) _interLoaded = false;
          if (a['placement'] == _rewarded) {
            _rewardLoaded = false;
            _rewardReady?.complete(false);
            _rewardReady = null;
          }
        case 'started':
          _lastInter = DateTime.now();
        case 'done' || 'showFailed':
          if (a['placement'] == _rewarded) {
            final c = _rewardWait;
            _rewardWait = null;
            c?.complete(type == 'done');
            _rewardLoaded = false;
            _loadRewarded();
          } else {
            _showing = false;
            _loadInter();
          }
      }
    });
  }
  static final I = Ads._();
  static const _ch = MethodChannel('zane/ads');

  bool _started = false, ready = false, _interLoaded = false, _showing = false, _test = true;
  String _gameId = '';
  DateTime _lastInter = DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic> get _cfg => Remote.I.ads;
  // the ads run through the Android SDK, the iPhone app has none
  bool get on => !isIos && _cfg['enabled'] == true && (_cfg['game_id'] ?? '').toString().trim().isNotEmpty;
  bool get bannerOn => on && ready && _cfg['banner_on'] == true && banner.isNotEmpty;
  String get banner => (_cfg['banner'] ?? '').toString().trim();
  String get _inter => (_cfg['interstitial'] ?? '').toString().trim();
  String get _rewarded => (_cfg['rewarded'] ?? '').toString().trim();

  // ---- rewarded ad (daily reward) ----
  bool _rewardLoaded = false;
  Completer<bool>? _rewardReady, _rewardWait;
  bool get canReward => on && ready && _rewarded.isNotEmpty;

  void _loadRewarded() {
    if (!ready || _rewarded.isEmpty) return;
    _ch.invokeMethod('load', {'placement': _rewarded}).catchError((_) => null);
  }

  /// Shows one rewarded ad. true = watched to the end.
  Future<bool> showRewarded() async {
    if (!canReward) return false;
    if (!_rewardLoaded) {
      _rewardReady = Completer<bool>();
      _loadRewarded();
      final ok = await _rewardReady!.future.timeout(const Duration(seconds: 20), onTimeout: () => false);
      if (!ok) return false;
    }
    final w = Completer<bool>();
    _rewardWait = w;
    try {
      await _ch.invokeMethod('show', {'placement': _rewarded});
    } catch (_) {
      _rewardWait = null;
      return false;
    }
    return w.future.timeout(const Duration(minutes: 3), onTimeout: () => false);
  }

  /// Called when the admin's settings arrive or change.
  Future<void> sync() async {
    if (on) {
      final id = _cfg['game_id'].toString().trim();
      final test = _cfg['test'] != false;
      // Re-init on a Game ID change AND on a test-mode flip: Unity Ads' SDK is only told the
      // test flag once (at init), so switching admin's "test mode" off (real ads) without also
      // changing the Game ID used to silently keep serving test ads until the app was reinstalled.
      if (!_started || id != _gameId || test != _test) {
        _started = true;
        _gameId = id;
        _test = test;
        ready = false;
        _interLoaded = false;
        try {
          await _ch.invokeMethod('init', {'gameId': id, 'test': test});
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
