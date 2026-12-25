/// Tells Vietnamese from text that only looks like it.
///
/// The Vietnamese speech pack writes every sound it hears as Vietnamese, so
/// a stretch of Japanese or English comes out as "malas ta sis nê tô". A
/// Vietnamese syllable can only be built in a limited number of ways, and
/// such text mostly breaks them.
library;

import '../models.dart';
import '../languages.dart';

final _rimes = {
  ...'a ac ach ai am an ang anh ao ap at au ay ăc ăm ăn ăng ăp ăt '
          'âc âm ân âng âp ât âu ây e ec em en eng eo ep et ê êch êm ên ênh '
          'êp êt êu i ia ich iêc iêm iên iêng iêp iêt iêu im in inh ip it iu '
          'o oa oac oach oai oam oan oang oanh oao oat oay oăc oăm oăn oăng '
          'oăt oc oe oen oeo oet oi om on ong ooc oong op ot ô ôc ôi ôm ôn '
          'ông ôp ôt ơ ơi ơm ơn ơp ơt u ua uan uân uâng uât uây uc uê uêch '
          'uênh ui um un ung uôc uôi uôm uôn uông uôt uơ up ut uy uya uych '
          'uyên uyêt uynh uyt uyu ư ưa ưc ưi ưng ươc ươi ươm ươn ương ươp '
          'ươt ươu ưt ưu y yêm yên yêng yêt yêu'
      .split(' '),
};

final _syllable = RegExp(
  '^(ngh|ng|nh|gh|gi|kh|ph|th|tr|ch|qu|[bcdđghklmnprstvx])?(.*)\$',
);

const _toned = {
  'a': 'àáảãạ', 'ă': 'ằắẳẵặ', 'â': 'ầấẩẫậ', 'e': 'èéẻẽẹ', 'ê': 'ềếểễệ', //
  'i': 'ìíỉĩị', 'o': 'òóỏõọ', 'ô': 'ồốổỗộ', 'ơ': 'ờớởỡợ', 'u': 'ùúủũụ', //
  'ư': 'ừứửữự', 'y': 'ỳýỷỹỵ',
};

final _bare = {
  for (final e in _toned.entries)
    for (final c in e.value.split('')) c: e.key,
};

/// Whether [word] can be a Vietnamese syllable, by its spelling.
bool isVietnameseSyllable(String word) {
  final bare = word.toLowerCase().split('').map((c) => _bare[c] ?? c).join();
  final m = _syllable.firstMatch(bare)!;
  final rime = m[2]!;
  // "gì", "gìn", "giếng": the i belongs to both halves.
  if (m[1] == 'gi' && const {'', 'n', 'êng', 'êt', 'êc'}.contains(rime)) {
    return true;
  }
  return _rimes.contains(rime);
}

final _word = RegExp(r'\p{L}+', unicode: true);
final _eastern = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);

/// Words of [text], and how many of them are no Vietnamese syllable.
({int words, int odd}) vietnameseCheck(String text) {
  var words = 0, odd = 0;
  for (final m in _word.allMatches(text)) {
    if (_eastern.hasMatch(m[0]!)) continue;
    words++;
    if (!isVietnameseSyllable(m[0]!)) odd++;
  }
  return (words: words, odd: odd);
}

/// Whether what the Vietnamese pack wrote for [seconds] of speech is
/// Vietnamese: enough words for the time, few of them impossible. The pack
/// finds few words in another language. Set on a real 42-minute meeting in
/// Vietnamese, Japanese and English (24/12/2026).
bool soundsVietnamese(String text, double seconds) {
  if (seconds <= 0) return false;
  final c = vietnameseCheck(text);
  if (c.words == 0) return false;
  return c.words / seconds * (1 - 4 * c.odd / c.words) >= 1.25;
}

/// Seconds of a meeting looked at together by [otherSpeech].
const _window = 120;

/// Share of impossible words from which a window was not Vietnamese. In
/// four real meetings (24/12/2026) windows in Vietnamese, English terms
/// included, stayed at 5% or less, and those in Japanese or English were
/// mostly above 15%.
const _oddShare = .1;

/// Start (seconds) of each two-minute window of [m] whose transcript reads
/// as another language put into Vietnamese words. Empty when that cannot
/// be told (Vietnamese was not chosen, or another language with the same
/// letters was) or when it is only one window, which may be a chance.
List<int> otherSpeech(Meeting m, String defaultLang) {
  final langs = spokenParts(m.wholeLang ?? defaultLang);
  const otherLetters = {'ja', 'ko', 'zh', 'th', 'hi', 'bn', 'ar', 'fa'};
  if (!langs.contains('vi') ||
      langs.any((l) => l != 'vi' && !otherLetters.contains(l))) {
    return const [];
  }
  final windows = <int, (int, int)>{};
  for (final s in m.segments) {
    final c = vietnameseCheck(s.text);
    final k = s.start ~/ _window;
    final (words, odd) = windows[k] ?? (0, 0);
    windows[k] = (words + c.words, odd + c.odd);
  }
  final found = [
    for (final e in windows.entries)
      if (e.value.$1 >= 10 && e.value.$2 >= e.value.$1 * _oddShare)
        e.key * _window,
  ]..sort();
  return found.length < 2 ? const [] : found;
}

const _units = {
  'không': 0, 'một': 1, 'mốt': 1, 'hai': 2, 'ba': 3, 'bốn': 4, 'tư': 4, //
  'năm': 5, 'lăm': 5, 'nhăm': 5, 'sáu': 6, 'bảy': 7, 'bẩy': 7, 'tám': 8,
  'chín': 9,
};

/// Numbers of two digits or more said in words in Vietnamese [text], as
/// the speech packs write them: "hai mươi lăm" is 25, "một trăm" is 100,
/// "ba mươi chín nghìn" is 39000 (and 39).
Set<String> vietnameseNumbers(String text) {
  final out = <String>{};
  final words = [
    for (final m in _word.allMatches(text.toLowerCase())) m[0]!,
  ];
  var i = 0;
  while (i < words.length) {
    final (value, next) = _below1000(words, i);
    if (value == null) {
      i++;
      continue;
    }
    out.add('$value');
    var end = next;
    var total = 0, part = value;
    // Groups: "hai nghìn không trăm hai mươi sáu".
    while (end < words.length) {
      final scale = switch (words[end]) {
        'nghìn' || 'ngàn' => 1000,
        'triệu' => 1000000,
        'tỷ' || 'tỉ' => 1000000000,
        _ => 0,
      };
      if (scale == 0) break;
      total += part * scale;
      out.add('$total');
      final (more, after) = _below1000(words, end + 1);
      end++;
      part = 0;
      if (end < words.length && words[end] == 'rưỡi') {
        total += scale ~/ 2;
        end++;
        break;
      }
      if (more == null) break;
      part = more;
      end = after;
    }
    if (total > 0) out.add('${total + part}');
    i = end;
  }
  return {
    for (final n in out)
      if (n.length > 1) n,
  };
}

/// The number below 1000 said from word [i] on, and the word after it.
(int?, int) _below1000(List<String> w, int i) {
  String at(int k) => k < w.length ? w[k] : '';
  int? unit(int k) => _units[at(k)];
  var k = i, total = 0;
  var any = false;
  if (unit(k) case final h? when at(k + 1) == 'trăm') {
    total = h * 100;
    k += 2;
    any = true;
    if (at(k) == 'linh' || at(k) == 'lẻ') {
      final u = unit(k + 1);
      return u == null ? (total, k) : (total + u, k + 2);
    }
    if (at(k) == 'rưỡi') return (total + 50, k + 1);
  }
  if (at(k) == 'mười') {
    final u = unit(k + 1);
    return u == null || u == 0 ? (total + 10, k + 1) : (total + 10 + u, k + 2);
  }
  if (unit(k) case final d? when d > 1) {
    if (at(k + 1) == 'mươi' || at(k + 1) == 'mười') {
      final u = unit(k + 2);
      return u == null || u == 0
          ? (total + d * 10, k + 2)
          : (total + d * 10 + u, k + 3);
    }
    // "hai lăm", "ba mốt": the tens left out in quick speech.
    if (const {'lăm', 'nhăm', 'mốt', 'tư'}.contains(at(k + 1))) {
      return (total + d * 10 + unit(k + 1)!, k + 2);
    }
  }
  if (any) return (total, k);
  final u = unit(k);
  return u == null ? (null, i) : (u, k + 1);
}
