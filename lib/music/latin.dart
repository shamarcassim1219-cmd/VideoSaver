/// The words of a song in Latin letters, to sing along: Sinhala, Tamil, Hindi, Korean, Japanese (kana) and Russian. Made on the phone.
class Latin {
  Latin._();

  static final _any = RegExp(r'[\u0D80-\u0DFF\u0B80-\u0BFF\u0900-\u097F\uAC00-\uD7A3\u3040-\u30FF\u0400-\u04FF]');
  static bool can(String t) => _any.hasMatch(t);

  static const _siC = {
    'ක': 'k', 'ඛ': 'kh', 'ග': 'g', 'ඝ': 'gh', 'ඞ': 'ng', 'ඟ': 'ng', 'ච': 'ch', 'ඡ': 'chh', 'ජ': 'j', 'ඣ': 'jh', 'ඤ': 'ny', 'ඥ': 'gn', 'ඦ': 'nj', 'ට': 't', 'ඨ': 'th', 'ඩ': 'd', 'ඪ': 'dh', 'ණ': 'n', 'ඬ': 'nd',
    'ත': 'th', 'ථ': 'th', 'ද': 'd', 'ධ': 'dh', 'න': 'n', 'ඳ': 'nd', 'ප': 'p', 'ඵ': 'ph', 'බ': 'b', 'භ': 'bh', 'ම': 'm', 'ඹ': 'mb', 'ය': 'y', 'ර': 'r', 'ල': 'l', 'ව': 'w', 'ශ': 'sh', 'ෂ': 'sh', 'ස': 's', 'හ': 'h', 'ළ': 'l', 'ෆ': 'f',
  };
  static const _siV = {'අ': 'a', 'ආ': 'aa', 'ඇ': 'ae', 'ඈ': 'ae', 'ඉ': 'i', 'ඊ': 'ee', 'උ': 'u', 'ඌ': 'oo', 'ඍ': 'ru', 'එ': 'e', 'ඒ': 'e', 'ඓ': 'ai', 'ඔ': 'o', 'ඕ': 'o', 'ඖ': 'au', 'ං': 'n', 'ඃ': 'h'};
  static const _siM = {'ා': 'aa', 'ැ': 'ae', 'ෑ': 'ae', 'ි': 'i', 'ී': 'ee', 'ු': 'u', 'ූ': 'oo', 'ෘ': 'ru', 'ෙ': 'e', 'ේ': 'e', 'ෛ': 'ai', 'ො': 'o', 'ෝ': 'o', 'ෞ': 'au', '්': ''};

  static const _hiC = {
    'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'ng', 'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'ny', 'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n', 'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
    'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm', 'य': 'y', 'र': 'r', 'ल': 'l', 'व': 'v', 'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h', 'ळ': 'l', 'क़': 'q', 'ख़': 'kh', 'ग़': 'gh', 'ज़': 'z', 'ड़': 'r', 'ढ़': 'rh', 'फ़': 'f',
  };
  static const _hiV = {'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ee', 'उ': 'u', 'ऊ': 'oo', 'ऋ': 'ri', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au', 'ं': 'n', 'ँ': 'n', 'ः': 'h'};
  static const _hiM = {'ा': 'aa', 'ि': 'i', 'ी': 'ee', 'ु': 'u', 'ू': 'oo', 'ृ': 'ri', 'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au', '्': ''};

  static const _taC = {'க': 'k', 'ங': 'ng', 'ச': 's', 'ஞ': 'ny', 'ட': 't', 'ண': 'n', 'த': 'th', 'ந': 'n', 'ப': 'p', 'ம': 'm', 'ய': 'y', 'ர': 'r', 'ல': 'l', 'வ': 'v', 'ழ': 'zh', 'ள': 'l', 'ற': 'r', 'ன': 'n', 'ஜ': 'j', 'ஷ': 'sh', 'ஸ': 's', 'ஹ': 'h'};
  static const _taV = {'அ': 'a', 'ஆ': 'aa', 'இ': 'i', 'ஈ': 'ee', 'உ': 'u', 'ஊ': 'oo', 'எ': 'e', 'ஏ': 'e', 'ஐ': 'ai', 'ஒ': 'o', 'ஓ': 'o', 'ஔ': 'au', 'ஃ': 'h'};
  static const _taM = {'ா': 'aa', 'ி': 'i', 'ீ': 'ee', 'ு': 'u', 'ூ': 'oo', 'ெ': 'e', 'ே': 'e', 'ை': 'ai', 'ொ': 'o', 'ோ': 'o', 'ௌ': 'au', '்': ''};

  static const _ru = {
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo', 'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f',
    'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch', 'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya', 'і': 'i', 'ї': 'yi', 'є': 'ye', 'ґ': 'g',
  };

  static const _ko1 = ['g', 'kk', 'n', 'd', 'tt', 'r', 'm', 'b', 'pp', 's', 'ss', '', 'j', 'jj', 'ch', 'k', 't', 'p', 'h'];
  static const _ko2 = ['a', 'ae', 'ya', 'yae', 'eo', 'e', 'yeo', 'ye', 'o', 'wa', 'wae', 'oe', 'yo', 'u', 'wo', 'we', 'wi', 'yu', 'eu', 'ui', 'i'];
  static const _ko3 = ['', 'k', 'k', 'k', 'n', 'n', 'n', 't', 'l', 'k', 'm', 'l', 'l', 'l', 'p', 'l', 'm', 'p', 'p', 't', 't', 'ng', 't', 't', 'k', 't', 'p', 't'];

  static const _ja = {
    'あ': 'a', 'い': 'i', 'う': 'u', 'え': 'e', 'お': 'o', 'か': 'ka', 'き': 'ki', 'く': 'ku', 'け': 'ke', 'こ': 'ko', 'さ': 'sa', 'し': 'shi', 'す': 'su', 'せ': 'se', 'そ': 'so', 'た': 'ta', 'ち': 'chi', 'つ': 'tsu', 'て': 'te', 'と': 'to',
    'な': 'na', 'に': 'ni', 'ぬ': 'nu', 'ね': 'ne', 'の': 'no', 'は': 'ha', 'ひ': 'hi', 'ふ': 'fu', 'へ': 'he', 'ほ': 'ho', 'ま': 'ma', 'み': 'mi', 'む': 'mu', 'め': 'me', 'も': 'mo', 'や': 'ya', 'ゆ': 'yu', 'よ': 'yo',
    'ら': 'ra', 'り': 'ri', 'る': 'ru', 'れ': 're', 'ろ': 'ro', 'わ': 'wa', 'を': 'o', 'ん': 'n', 'が': 'ga', 'ぎ': 'gi', 'ぐ': 'gu', 'げ': 'ge', 'ご': 'go', 'ざ': 'za', 'じ': 'ji', 'ず': 'zu', 'ぜ': 'ze', 'ぞ': 'zo',
    'だ': 'da', 'ぢ': 'ji', 'づ': 'zu', 'で': 'de', 'ど': 'do', 'ば': 'ba', 'び': 'bi', 'ぶ': 'bu', 'べ': 'be', 'ぼ': 'bo', 'ぱ': 'pa', 'ぴ': 'pi', 'ぷ': 'pu', 'ぺ': 'pe', 'ぽ': 'po', 'ゔ': 'vu',
    'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'u', 'ぇ': 'e', 'ぉ': 'o',
  };
  static const _jaSmall = {'ゃ': 'ya', 'ゅ': 'yu', 'ょ': 'yo'};

  static String of(String text) {
    // letters that are written in two parts are made one first
    final t = text.replaceAllMapped(RegExp(r'([कखगजडढफ])\u093C'), (m) => '${m[1]}\u093C').replaceAll(RegExp('[\u200B-\u200D\uFEFF]'), '');
    final out = StringBuffer(), l = t.split('');
    String at(int i) => i >= 0 && i < l.length ? l[i] : '';
    for (var i = 0; i < l.length; i++) {
      final c = l[i], k = c.codeUnitAt(0);
      if (k >= 0xD80 && k <= 0xDFF) {
        final s = _siC[c];
        if (s == null) {
          out.write(_siV[c] ?? _siM[c] ?? '');
          continue;
        }
        final m = _siM[at(i + 1)];
        out.write(s + (m ?? 'a'));
        if (m != null) i++;
      } else if (k >= 0xB80 && k <= 0xBFF) {
        final s = _taC[c];
        if (s == null) {
          out.write(_taV[c] ?? _taM[c] ?? '');
          continue;
        }
        final m = _taM[at(i + 1)];
        out.write(s + (m ?? 'a'));
        if (m != null) i++;
      } else if (k >= 0x900 && k <= 0x97F) {
        var s = _hiC[c];
        if (s == null) {
          out.write(_hiV[c] ?? _hiM[c] ?? '');
          continue;
        }
        if (at(i + 1) == '\u093C') {
          s = const {'क': 'q', 'ख': 'kh', 'ग': 'gh', 'ज': 'z', 'ड': 'r', 'ढ': 'rh', 'फ': 'f'}[c] ?? s;
          i++;
        }
        final m = _hiM[at(i + 1)];
        if (m != null) i++;
        // at the end of a word the "a" is not said
        final n = at(i + 1), last = n.isEmpty || n.codeUnitAt(0) < 0x900 || n.codeUnitAt(0) > 0x963, first = i == 0 || at(i - 1).codeUnitAt(0) < 0x900 || at(i - 1).codeUnitAt(0) > 0x963;
        out.write(s + (m ?? (last && !first ? '' : 'a')));
      } else if (k >= 0xAC00 && k <= 0xD7A3) {
        final n = k - 0xAC00;
        out.write(_ko1[n ~/ 588] + _ko2[n % 588 ~/ 28] + _ko3[n % 28]);
      } else if (k >= 0x3040 && k <= 0x30FF) {
        String h(String x) => x.isEmpty ? '' : (x.codeUnitAt(0) >= 0x30A1 && x.codeUnitAt(0) <= 0x30F6 ? String.fromCharCode(x.codeUnitAt(0) - 0x60) : x);
        final x = h(c), small = _jaSmall[h(at(i + 1))];
        if (x == 'っ') {
          final n = _ja[h(at(i + 1))];
          if (n != null) out.write(n.startsWith('ch') ? 't' : n[0]);
          continue;
        }
        if (c == 'ー') {
          final s = out.toString();
          if (s.isNotEmpty && 'aiueo'.contains(s[s.length - 1])) out.write(s[s.length - 1]);
          continue;
        }
        final s = _ja[x];
        if (s == null) {
          out.write(_jaSmall[x] ?? '');
        } else if (small != null && s.endsWith('i') && s.length > 1) {
          out.write(s.length == 3 || s == 'ji' ? s.substring(0, s.length - 1) + small.substring(1) : s.substring(0, s.length - 1) + small);
          i++;
        } else {
          out.write(s);
        }
      } else if (k >= 0x400 && k <= 0x4FF) {
        final low = c.toLowerCase(), s = _ru[low] ?? '';
        out.write(low != c && s.isNotEmpty ? s[0].toUpperCase() + s.substring(1) : s);
      } else {
        out.write(c);
      }
    }
    return out.toString();
  }
}
