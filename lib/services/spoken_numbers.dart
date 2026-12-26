import 'vietnamese.dart';

/// Numbers written as words, as many speech engines write them
/// ("one thousand and twenty", "một nghìn không trăm hai mươi", "二千"),
/// as plain digits. English, Vietnamese, Japanese and Chinese.
///
/// A decimal comes without its separator ("four point five" is "45"), the
/// same form verify.dart compares.
Set<String> spokenNumbers(String text) => {
  ..._wordNumbers(text.toLowerCase()),
  ..._kanjiNumbers(text),
  // Quick speech too: "hai lăm", "một triệu rưỡi".
  ...vietnameseNumbers(text),
};

const _small = {
  // English
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, //
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11,
  'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15,
  'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60,
  'seventy': 70, 'eighty': 80, 'ninety': 90,
  'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6,
  'seventh': 7, 'eighth': 8, 'ninth': 9, 'tenth': 10, 'eleventh': 11,
  'twelfth': 12, 'thirteenth': 13, 'fourteenth': 14, 'fifteenth': 15,
  'sixteenth': 16, 'seventeenth': 17, 'eighteenth': 18, 'nineteenth': 19,
  'twentieth': 20, 'thirtieth': 30,
  // Vietnamese
  'không': 0, 'một': 1, 'mốt': 1, 'hai': 2, 'ba': 3, 'bốn': 4, 'tư': 4,
  'năm': 5, 'lăm': 5, 'sáu': 6, 'bảy': 7, 'bẩy': 7, 'tám': 8, 'chín': 9,
  'mười': 10,
};
const _hundred = {'hundred', 'trăm'};
const _scales = {
  'thousand': 1000, 'nghìn': 1000, 'ngàn': 1000, //
  'million': 1000000, 'triệu': 1000000,
  'billion': 1000000000, 'tỷ': 1000000000, 'tỉ': 1000000000,
};
const _joins = {'and', 'linh', 'lẻ'};
const _points = {'point', 'phẩy'};

Set<String> _wordNumbers(String text) {
  final out = <String>{};
  var total = 0; // finished groups: the "76000" of 76,500
  var group = 0; // the group being read, below its scale word
  var hasGroup = false;
  var scale = 0; // the last scale word of this number
  String? whole; // digits before "point", then the decimals after it
  int? before; // the number just before, for years ("twenty twenty-seven")

  void end({bool keep = false}) {
    if (hasGroup || total > 0) {
      final n = total + group;
      out.add('$n');
      final b = before;
      if (b != null && b >= 10 && b < 100 && n >= 10 && n < 100) {
        out.add('$b$n');
      }
      before = keep ? n : null;
    } else if (!keep) {
      before = null;
    }
    total = group = scale = 0;
    hasGroup = false;
  }

  for (final m in RegExp(
    r'[\p{L}\p{M}]+|[^\s\p{L}\p{M}-]',
    unicode: true,
  ).allMatches(text)) {
    final w = m[0]!;
    final v = _small[w];
    if (whole != null) {
      if (v != null && v < 10) {
        whole = '$whole$v';
        continue;
      }
      out.add(whole);
      whole = null;
    }
    if (v != null) {
      final rest = group % 100;
      final fits = rest == 0 || (rest >= 10 && rest % 10 == 0 && v < 10);
      if (hasGroup && !fits) end(keep: true);
      group += v;
      hasGroup = true;
    } else if (w == 'mươi' && hasGroup) {
      group += group % 10 * 9;
    } else if (_hundred.contains(w)) {
      if (group >= 100) {
        // "one hundred and two hundred": two numbers.
        final next = group % 100;
        group -= next;
        end();
        group = next;
      }
      group = (hasGroup || group > 0 ? group : 1) * 100;
      hasGroup = true;
    } else if (_scales[w] case final s?) {
      final n = hasGroup ? group : 1;
      if (scale > 0 && s >= scale) {
        group = 0;
        hasGroup = false;
        end();
      }
      total += n * s;
      scale = s;
      group = 0;
      hasGroup = false;
    } else if (_points.contains(w) && (hasGroup || total > 0)) {
      whole = '${total + group}';
      end();
    } else if (!_joins.contains(w)) {
      end();
    }
  }
  if (whole != null) out.add(whole);
  end();
  return out;
}

const _kanjiDigits = {
  '〇': 0, '零': 0, '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, //
  '六': 6, '七': 7, '八': 8, '九': 9, '両': 2, '兩': 2, '两': 2,
};
const _kanjiUnits = {'十': 10, '百': 100, '千': 1000};
const _kanjiScales = {
  '万': 10000, '萬': 10000, '億': 100000000, '亿': 100000000, //
};

Set<String> _kanjiNumbers(String text) => {
  for (final m in RegExp(
    '[〇零一二三四五六七八九両兩两十百千万萬億亿]+(?:[・点點][〇零一二三四五六七八九]+)?',
  ).allMatches(text))
    _kanji(m[0]!),
};

String _kanji(String s) {
  final parts = s.split(RegExp('[・点點]'));
  String digits(String x) =>
      x.split('').map((c) => '${_kanjiDigits[c] ?? ''}').join();
  final decimals = parts.length > 1 ? digits(parts[1]) : '';
  final chars = parts.first.split('');
  // Digit by digit: 二〇二七.
  if (chars.every(_kanjiDigits.containsKey)) {
    return '${digits(parts.first)}$decimals';
  }
  var total = 0, group = 0;
  int? digit;
  for (final c in chars) {
    if (_kanjiDigits[c] case final d?) {
      digit = d;
    } else if (_kanjiUnits[c] case final u?) {
      group += (digit ?? 1) * u;
      digit = null;
    } else {
      final n = group + (digit ?? 0);
      total += (n == 0 ? 1 : n) * _kanjiScales[c]!;
      group = 0;
      digit = null;
    }
  }
  return '${total + group + (digit ?? 0)}$decimals';
}
