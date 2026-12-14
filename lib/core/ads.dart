import 'package:flutter/material.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

import 'remote.dart';

/// Unity ads. Everything is set in the admin app (Shamar > Control > Unity ads):
/// on/off, Game ID, test mode, banner + interstitial placements, minutes between interstitials.
class Ads extends ChangeNotifier {
  Ads._();
  static final I = Ads._();

  bool _started = false, ready = false, _interLoaded = false, _showing = false;
  String _gameId = '';
  DateTime _lastInter = DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic> get _cfg => Remote.I.ads;
  bool get on => _cfg['enabled'] == true && (_cfg['game_id'] ?? '').toString().trim().isNotEmpty;
  bool get bannerOn => on && ready && _cfg['banner_on'] == true && _banner.isNotEmpty;
  String get _banner => (_cfg['banner'] ?? '').toString().trim();
  String get _inter => (_cfg['interstitial'] ?? '').toString().trim();

  /// Called when the admin's settings arrive or change.
  Future<void> sync() async {
    if (!on) {
      notifyListeners();
      return;
    }
    final id = _cfg['game_id'].toString().trim();
    if (_started && id == _gameId) {
      notifyListeners();
      return;
    }
    _started = true;
    _gameId = id;
    await UnityAds.init(
      gameId: id,
      testMode: _cfg['test'] != false,
      onComplete: () {
        ready = true;
        _loadInter();
        notifyListeners();
      },
      onFailed: (error, message) => debugPrint('Unity init failed: $error $message'),
    );
  }

  void _loadInter() {
    if (!ready || _inter.isEmpty) return;
    UnityAds.load(
      placementId: _inter,
      onComplete: (_) => _interLoaded = true,
      onFailed: (_, error, message) => _interLoaded = false,
    );
  }

  /// Full-screen ad (on Download). Shown at most every "inter_every_min" minutes (0 = every time).
  /// Does not wait: the download keeps going behind the ad.
  void showInterstitial() {
    if (!on || !ready || _showing) return;
    final every = ((_cfg['inter_every_min'] as num?) ?? 10).toInt();
    if (DateTime.now().difference(_lastInter).inMinutes < every) return;
    if (!_interLoaded) {
      _loadInter();
      return;
    }
    _showing = true;
    _interLoaded = false;
    void done() {
      _showing = false;
      _loadInter();
    }

    UnityAds.showVideoAd(
      placementId: _inter,
      onStart: (_) => _lastInter = DateTime.now(),
      onComplete: (_) => done(),
      onSkipped: (_) => done(),
      onFailed: (_, error, message) => done(),
    );
  }
}

/// Banner at the bottom of the app (above the tabs). Takes no space when ads are off.
class AdBanner extends StatelessWidget {
  const AdBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Ads.I,
        builder: (context, _) => !Ads.I.bannerOn
            ? const SizedBox.shrink()
            : Container(
                color: Colors.white,
                alignment: Alignment.center,
                child: UnityBannerAd(
                  placementId: Ads.I._banner,
                  onFailed: (placementId, error, message) => debugPrint('Banner failed: $error $message'),
                ),
              ),
      );
}
