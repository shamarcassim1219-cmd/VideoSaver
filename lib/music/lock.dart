import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Private messages are locked on the phone of the one who writes and opened only on the phone of the one who reads.
/// The server hands them on and cannot open them. Every phone makes its own key; the secret half never leaves it, so a new
/// phone cannot open the messages of the old one.
///
/// A locked message: 1.<sender's open key>.<reader's open key>.<salt>.<nonce>.<locked words>
class Lock {
  Lock._();
  static final Lock I = Lock._();
  static final _x = X25519(), _aes = AesGcm.with256bits(), _kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  SimpleKeyPair? _pair;
  String pub = '';
  SharedPreferences? _p;
  Map<String, List<String>> _known = {}; // person -> every open key seen of him, the newest last

  Future<void> start() async {
    if (_pair != null) return;
    final p = _p = await SharedPreferences.getInstance();
    try {
      _known = (jsonDecode(p.getString('musicPeers') ?? '{}') as Map).map((k, v) => MapEntry('$k', (v as List).cast<String>().toList()));
    } catch (_) {}
    final old = p.getString('musicKey');
    if (old != null) {
      try {
        final pair = await _x.newKeyPairFromSeed(base64Decode(old));
        _pair = pair;
        pub = base64Encode((await pair.extractPublicKey()).bytes);
        return;
      } catch (_) {}
    }
    final pair = await _x.newKeyPair();
    await p.setString('musicKey', base64Encode(await pair.extractPrivateKeyBytes()));
    _pair = pair;
    pub = base64Encode((await pair.extractPublicKey()).bytes);
  }

  /// Remembers the open key of a person. True = he had another one before (a new phone, or somebody in between).
  bool meet(String id, String key) {
    if (key.isEmpty) return false;
    final l = _known.putIfAbsent(id, () => []);
    if (l.isNotEmpty && l.last == key) return false;
    final other = l.isNotEmpty;
    l
      ..remove(key)
      ..add(key);
    if (l.length > 8) l.removeAt(0);
    _p?.setString('musicPeers', jsonEncode(_known));
    return other;
  }

  /// The same 30 numbers on both phones when nobody is in between.
  String code(String key) {
    final two = [pub, key]..sort();
    final h = hash.sha256.convert(utf8.encode('zane-code|${two.join('|')}')).bytes;
    final out = StringBuffer();
    for (var i = 0; i < 6; i++) {
      var n = 0;
      for (var k = 0; k < 5; k++) {
        n = (n * 256 + h[i * 5 + k]) % 100000;
      }
      out.write('${i > 0 ? ' ' : ''}${'$n'.padLeft(5, '0')}');
    }
    return out.toString();
  }

  final _both = <String, SecretKey>{}; // the slow part of the lock, once for each person
  Future<SecretKey> _key(String other, List<int> salt, String what) async {
    final s = _both['$pub|$other'] ??= await _x.sharedSecretKey(keyPair: _pair!, remotePublicKey: SimplePublicKey(base64Decode(other), type: KeyPairType.x25519));
    return _kdf.deriveKey(secretKey: s, nonce: salt, info: utf8.encode('zane-music-$what'));
  }

  Future<String> close(Map<String, Object?> words, String other) async {
    await start();
    final salt = SecretKeyData.random(length: 16).bytes, nonce = _aes.newNonce();
    final b = await _aes.encrypt(utf8.encode(jsonEncode(words)), secretKey: await _key(other, salt, 'text'), nonce: nonce, aad: utf8.encode('$pub|$other'));
    return '1.$pub.$other.${base64Encode(salt)}.${base64Encode(nonce)}.${base64Encode([...b.cipherText, ...b.mac.bytes])}';
  }

  /// Null = this phone cannot open it (it was for another phone, or it was changed on the way).
  Future<Map<String, dynamic>?> open(String box, {required bool mine, required String person}) async {
    try {
      await start();
      final x = box.split('.');
      if (x.length != 6 || x[0] != '1' || x[mine ? 1 : 2] != pub) return null;
      final other = x[mine ? 2 : 1], raw = base64Decode(x[5]);
      final w = await _aes.decrypt(SecretBox(raw.sublist(0, raw.length - 16), nonce: base64Decode(x[4]), mac: Mac(raw.sublist(raw.length - 16))),
          secretKey: await _key(other, base64Decode(x[3]), 'text'), aad: utf8.encode('${x[1]}|${x[2]}'));
      final m = jsonDecode(utf8.decode(w)) as Map<String, dynamic>;
      if (!mine && !(_known[person]?.contains(other) ?? false)) m['newKey'] = meet(person, other);
      return m;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> closeFile(Uint8List data, String other) async {
    await start();
    final salt = SecretKeyData.random(length: 16).bytes, nonce = _aes.newNonce();
    final b = await _aes.encrypt(data, secretKey: await _key(other, salt, 'file'), nonce: nonce);
    return Uint8List.fromList([...salt, ...nonce, ...b.cipherText, ...b.mac.bytes]);
  }

  Future<Uint8List?> openFile(Uint8List d, String box, {required bool mine}) async {
    try {
      final other = box.split('.')[mine ? 2 : 1];
      final w = await _aes.decrypt(SecretBox(d.sublist(28, d.length - 16), nonce: d.sublist(16, 28), mac: Mac(d.sublist(d.length - 16))), secretKey: await _key(other, d.sublist(0, 16), 'file'));
      return Uint8List.fromList(w);
    } catch (_) {
      return null;
    }
  }
}
