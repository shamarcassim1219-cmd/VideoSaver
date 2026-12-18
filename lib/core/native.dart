import 'package:flutter/services.dart';

/// Calls into the Android side (MainActivity.kt). Device id, signature check and the
/// ECDSA verify run there with the same code as the old Kotlin app, so old keys keep working.
class Native {
  static const _ch = MethodChannel('vidro/native');
  static const _run = MethodChannel('zane/running');

  static Future<String> deviceId() async => (await _ch.invokeMethod<String>('deviceId')) ?? '';
  static Future<String> deviceName() async => (await _ch.invokeMethod<String>('deviceName')) ?? 'Android device';
  static Future<int> versionCode() async => (await _ch.invokeMethod<int>('versionCode')) ?? 0;
  static Future<String> sigHash() async => (await _ch.invokeMethod<String>('sigHash')) ?? '';

  /// Comma-separated tamper signals seen on this phone right now ('root', 'frida', 'debugger'), or '' when
  /// none were seen. Best-effort only - never treat an empty result as proof the phone is clean.
  static Future<String> integrityFlags() async => (await _ch.invokeMethod<String>('integrityFlags')) ?? '';

  static Future<bool> verify(String payload, String sig, String publicKey) async =>
      (await _ch.invokeMethod<bool>('verify', {'payload': payload, 'sig': sig, 'key': publicKey})) ?? false;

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
