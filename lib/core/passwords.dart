import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Password Toolkit. The password itself never leaves the phone: the leak check sends only the first 5 letters of its
/// SHA-1 fingerprint (Have I Been Pwned "range" service) and compares the rest here.

const _lower = 'abcdefghijkmnopqrstuvwxyz', _upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ', _digits = '23456789', _signs = '!@#%&*+-=?';

String makePassword(int length, {bool upper = true, bool digits = true, bool signs = true}) {
  final r = Random.secure();
  final sets = [_lower, if (upper) _upper, if (digits) _digits, if (signs) _signs];
  final all = sets.join();
  final out = [for (final s in sets) s[r.nextInt(s.length)]];
  while (out.length < length) {
    out.add(all[r.nextInt(all.length)]);
  }
  out.shuffle(r);
  return out.join();
}

/// How often this password is in known leaks (0 = not found). Throws when the service cannot be reached.
Future<int> leakCount(String password) async {
  final h = sha1.convert(utf8.encode(password)).toString().toUpperCase();
  final r = await http.get(Uri.parse('https://api.pwnedpasswords.com/range/${h.substring(0, 5)}'), headers: {'Add-Padding': 'true'}).timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  for (final l in const LineSplitter().convert(r.body)) {
    final p = l.trim().split(':');
    if (p.length == 2 && p[0] == h.substring(5)) return int.tryParse(p[1]) ?? 0;
  }
  return 0;
}

const _common = [
  'password', 'iloveyou', 'welcome', 'princess', 'sunshine', 'football', 'srilanka', 'colombo', 'whatsapp', 'facebook', 'zanebot', 'computer',
  'qwerty', 'dragon', 'monkey', 'cricket', 'master', 'letmein', 'secret', 'admin', 'login', 'hello', 'kandy', 'lanka', 'love', 'pass', 'test',
];

/// About how many bits of guessing this password needs. Words, years, runs (abc, 123) and repeats count for little.
double passwordBits(String p) {
  var t = p;
  var bits = 0.0;
  for (final w in _common) {
    final m = RegExp(w.split('').map((c) => switch (c) { 'a' => '[a4@]', 'e' => '[e3]', 'i' => '[i1!]', 'o' => '[o0]', 's' => r'[s5$]', _ => c }).join(), caseSensitive: false);
    if (m.hasMatch(t)) {
      bits += 9;
      t = t.replaceAll(m, '\u0000');
    }
  }
  final year = RegExp(r'(19|20)\d\d');
  if (year.hasMatch(t)) {
    bits += 7;
    t = t.replaceAll(year, '\u0000');
  }
  var pool = 0;
  if (RegExp('[a-z]').hasMatch(t)) pool += 26;
  if (RegExp('[A-Z]').hasMatch(t)) pool += 26;
  if (RegExp(r'\d').hasMatch(t)) pool += 10;
  if (RegExp('[^A-Za-z0-9\u0000]').hasMatch(t)) pool += 32;
  final per = pool == 0 ? 0.0 : log(pool) / ln2;
  final c = t.codeUnits;
  for (var i = 0; i < c.length; i++) {
    if (c[i] == 0) continue;
    final d = i > 0 ? (c[i] - c[i - 1]).abs() : 99;
    bits += d <= 1 ? 1 : per;
  }
  return bits;
}

/// Seconds to guess it, at ten billion tries a second (a stolen, badly protected password list).
double crackSeconds(String p) => pow(2, min(passwordBits(p) - 1, 200)).toDouble() / 1e10;
