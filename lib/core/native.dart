import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// The iPhone app is built from the same code: only what the two systems do differently asks this.
final bool isIos = Platform.isIOS;

/// Calls into the phone's own side (MainActivity.kt on Android, ZaneNative.swift on iPhone). Device id, signature check and the
/// ECDSA verify run there with the same code as the old Kotlin app, so old keys keep working.
class Native {
  static const _ch = MethodChannel('vidro/native');
  static const _run = MethodChannel('zane/running');

  static Future<String> deviceId() async => (await _ch.invokeMethod<String>('deviceId')) ?? '';
  static Future<String> deviceName() async => (await _ch.invokeMethod<String>('deviceName')) ?? (isIos ? 'iPhone' : 'Android device');
  /// "15 (API 35)"; on an iPhone the system says it itself.
  static Future<String> osVersion() async => isIos ? Platform.operatingSystemVersion : (await _ch.invokeMethod<String>('osVersion')) ?? '';
  /// The SIM card's carrier name, best effort (empty on iPhone or no SIM).
  static Future<String> sim() async { try { return isIos ? '' : (await _ch.invokeMethod<String>('sim')) ?? ''; } catch (_) { return ''; } }
  /// The emoji of [all] that this phone can draw (Android; an iPhone draws them all).
  static Future<List<String>> glyphs(List<String> all) async => isIos ? all : (await _ch.invokeListMethod<String>('glyphs', {'all': all})) ?? all;
  static Future<int> versionCode() async => (await _ch.invokeMethod<int>('versionCode')) ?? 0;
  static Future<String> sigHash() async => (await _ch.invokeMethod<String>('sigHash')) ?? '';

  /// Comma-separated tamper signals seen on this phone right now ('root', 'frida', 'debugger'), or '' when
  /// none were seen. Best-effort only - never treat an empty result as proof the phone is clean.
  static Future<String> integrityFlags() async => (await _ch.invokeMethod<String>('integrityFlags')) ?? '';

  static Future<bool> verify(String payload, String sig, String publicKey) async =>
      (await _ch.invokeMethod<bool>('verify', {'payload': payload, 'sig': sig, 'key': publicKey})) ?? false;

  /// iPhone: signs [text] with the phone's own key. {pub, sig}, both base64.
  static Future<Map<String, String>> iosSign(String text) async =>
      await _ch.invokeMapMethod<String, String>('sign', {'text': text}) ?? const {};

  /// iPhone: opens [url] in the system login window, returns the zanebot:// address it ends on ('' = closed).
  static Future<String> iosLogin(String url) async => (await _ch.invokeMethod<String>('login', {'url': url})) ?? '';

  /// iPhone: the real place of a saved download (the app's folder moves with every update).
  static Future<String> iosFile(String uri) async => (await _ch.invokeMethod<String>('file', {'uri': uri})) ?? '';

  /// iPhone: before something is played. After a voice recording the sound came out of the small ear piece, and with the
  /// silent switch on it was not heard at all; from here on it uses the loudspeaker.
  static Future<void> speaker() async {
    if (!isIos) return;
    try {
      await _ch.invokeMethod('speaker');
    } catch (_) {}
  }

  /// Cuts [startMs]..[endMs] out of a video and makes it small on the phone, so that only this part is sent, and fast.
  /// Null = it could not be done (send the video itself). A new one stops the one before it.
  static Future<String?> clipVideo(String path, {required int startMs, required int endMs, int side = 640, int bitrate = 650000}) async {
    try {
      return await _ch
          .invokeMethod<String>('clipVideo', {'path': path, 'start': startMs, 'end': endMs, 'side': side, 'bitrate': bitrate})
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      unawaited(clipCancel());
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Packs plain RGBA pixels as a JPEG (Flutter itself can only write PNG, which is several times bigger for a photo).
  static Future<Uint8List?> jpeg(Uint8List rgba, int width, int height, {int quality = 88}) async {
    try {
      final b = await _ch.invokeMethod<Uint8List>('jpeg', {'rgba': rgba, 'w': width, 'h': height, 'q': quality});
      return b == null || b.isEmpty ? null : b;
    } catch (_) {
      return null;
    }
  }

  /// How far the running cut is, 0..100.
  static Future<int> clipProgress() async {
    try {
      return (await _ch.invokeMethod<int>('clipProgress')) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> clipCancel() async {
    try {
      await _ch.invokeMethod('clipCancel');
    } catch (_) {}
  }

  /// [count] small pictures from all along a video (empty when the phone cannot read it).
  static Future<List<Uint8List>> videoFrames(String path, int count) async {
    try {
      final l = await _ch.invokeListMethod<Uint8List>('videoFrames', {'path': path, 'count': count}).timeout(const Duration(seconds: 20));
      return l ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> isOnline() async => (await _ch.invokeMethod<bool>('isOnline')) ?? true;

  /// The key the old Kotlin app saved (same package, so it is still on the phone after the update), or ''.
  static Future<String> oldKey() async => (await _ch.invokeMethod<String>('oldKey')) ?? '';

  /// WhatsApp bot login the old app saved: {'number': ..., 'token': ...} (empty strings when none).
  static Future<Map<String, String>> oldBot() async {
    final m = await _ch.invokeMapMethod<String, String>('oldBot');
    return m ?? const {};
  }

  /// Shows / hides the "Zanebot is running" notification (it counts the running time by itself).
  /// No longer used: the app keeps nothing running in the background (the bot and downloads run on the VPS).
  static Future<void> startRunning(String title, String text) async {}

  static Future<void> stopRunning() async {
    try { await _run.invokeMethod('stop'); } catch (_) {}
  }
}
