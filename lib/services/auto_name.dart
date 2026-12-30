/// Names a meeting on the device, without AI: the kind of meeting when the
/// words make it clear, then what was talked about most ("Phỏng vấn: đối
/// ngoại, đơn hàng"), or the time of day while there is no transcript.
///
/// Names made here keep the '#' in front, like every title the app made up,
/// so the calendar, the AI report and the user can still replace them, and
/// [Meeting.autoTitle] remembers the last one so a new transcript can too.
library;

import 'dart:math' as math;

import '../l10n.dart';
import '../models.dart';
import '../settings.dart';
import 'vietnamese.dart';

/// Vietnamese syllables that carry no topic: a phrase holding one is part of
/// a sentence, not the name of something.
final _viFunction =
    ('ai anh ba bao biết bà bác bạn bảo bảy bị bốn bởi cho chín chú '
            'chút chưa chắc chẳng chỉ chị chứ con các cái còn có cô cùng cũng '
            'cả cần của cứ do dưới dạ dụ em giống giờ gì ha hai hay hoặc hơn '
            'hả hết họ hỏi hở khi không kia kiểu loại luôn là làm lên lúc lại '
            'lấy lắm muốn mà mày mình mươi mười mọi mỗi một mới ngay nghìn '
            'nghĩ ngoài người nha nhiêu nhiều nhá nhé như nhưng nhất nhỉ những '
            'nào này nên nó nói năm nếu nữa ok phải qua quá ra rất rằng rồi '
            'sao sau sáu sẽ ta tao theo thêm thì thôi thấy thật thằng thế '
            'trong trên trăm trước tám tí tôi tại tới tức từ tự việc và vào '
            'vâng vì ví vấn vẫn vậy về với vừa xem xong xuống à ít ông đang đi '
            'đâu đây đã đó đúng đưa được đấy đến đều để đừng ơ ạ ấy ờ ở ừ ừm')
        .split(' ')
        .toSet();

/// Vietnamese phrases said in every kind of meeting.
final _viGeneral =
    ('bình thường|bản thân|bắt buộc|bắt đầu|chia sẻ|chuẩn bị|chất lượng|'
            'chủ yếu|câu chuyện|câu hỏi|công ty|cơ bản|cơ hội|cảm giác|cảm ơn|'
            'cụ thể|dĩ nhiên|dễ dàng|gia đình|giai đoạn|giới thiệu|hiểu rõ|'
            'hiện nay|hoàn toàn|hy vọng|hình thức|hôm nay|hỗ trợ|khu vực|'
            'khả năng|kinh nghiệm|kết quả|kết thúc|liên quan|lý do|mặc dù|'
            'mục tiêu|mục đích|ngày mai|ngày xưa|nhu cầu|nhật bản|nội dung|'
            'phát triển|phù hợp|phương pháp|phương án|quan trọng|quá trình|'
            'rõ ràng|số lượng|sử dụng|tham gia|thông tin|thường xuyên|thậm chí|'
            'thỉnh thoảng|thời gian|thứ ba|thứ hai|thứ nhất|thực hiện|thực tế|'
            'tiêu chí|tiếng anh|tiếng nhật|tiếng việt|tiếp tục|toàn bộ|'
            'trao đổi|trường hợp|trở thành|trực tiếp|tuy nhiên|tình hình|'
            'tương đối|tập trung|việt nam|vị trí|xin chào|xin lỗi|yêu cầu|'
            'ý kiến|điều kiện|đơn giản|đương nhiên|đại khái|đầu tiên|đầy đủ|'
            'đặc biệt')
        .split('|')
        .toSet();

/// Japanese words said in every kind of meeting.
final _jaGeneral =
    ('今日 質問 仕事 時間 御社 弊社 皆様 日本 日本語 今回 場合 以上 自分 本当 確認 説明 必要 一番 最初 最後 問題 '
            '内容 部分 方向 大丈夫 先生 相談 社長 課題 非常 可能 状況 情報 関係 本日 次回 予定 感じ 意味 理解 支払')
        .split(' ')
        .toSet();

final _enGeneral =
    ('about above after again also always another anything around because '
            'been before being between both could different does doing done '
            'down each even every everyone everything from getting going good '
            'great have having hello here into just know like little look '
            'make many maybe mean meeting might more most much need never '
            'next okay only other people point please probably question '
            'really right said same should some someone something still sure '
            'take talk thank thanks that their them then there these they '
            'thing things think this those time today tomorrow very want '
            'week well were what when where which while will with work would '
            'yeah year yesterday your yours actually basically')
        .split(' ')
        .toSet();

/// Kinds of meeting that their own words give away, with the string that
/// names them. The meeting type of the settings is no help here: it is
/// mostly just the default.
final _kinds = {
  'auto_interview': RegExp(
    r'phỏng vấn|ứng viên|tuyển dụng|面接|候補者|採用|\binterview|\bcandidate',
  ),
  'auto_price': RegExp(
    r'báo giá|hợp đồng|chiết khấu|見積|契約|\bquotation|\bcontract|\bdiscount',
  ),
  'auto_progress': RegExp(r'tiến độ|bàn giao|進捗|納期|\bdeadline|\bmilestone'),
};

final _letters = RegExp(r"[\p{L}\p{M}]+", unicode: true);
final _breaks = RegExp(r"[^\p{L}\p{M}\s]+", unicode: true);
final _eastern = RegExp(r'[぀-ヿ㐀-鿿]');
final _hangul = RegExp(r'[가-힯]');
final _jaWord = RegExp(r'[㐀-鿿]{2,}|[゠-ヿ]{3,}');

/// Longest name made here, in characters.
const autoNameLength = 60;

class _Count {
  int n = 0;

  /// Tenths of the meeting it was said in.
  final parts = <int>{};
}

/// What a meeting was about, most important first, in one language.
class MeetingTopics {
  const MeetingTopics(this.topics, this.kind);
  final List<String> topics;

  /// Key of the string for the kind of meeting, or null when not clear.
  final String? kind;
}

/// Finds what was talked about most in [m]: words and phrases that keep
/// coming back, in at least two parts of the meeting. [lang] is the language
/// of the name; topics in another language are used when it has too few.
/// [known] are names and terms the user taught the app.
MeetingTopics meetingTopics(
  Meeting m,
  String lang, {
  Iterable<String> known = const [],
}) {
  final counts = {
    for (final l in ['vi', 'ja', 'en']) l: <String, _Count>{},
  };
  final single = <String, int>{};
  final segs = m.segments;
  var size = 0.0;
  void add(String l, String w, int part) {
    (counts[l]![w] ??= _Count())
      ..n += 1
      ..parts.add(part);
  }

  final terms = {
    for (final k in known)
      if (k.trim().length >= 2) k.trim().toLowerCase(): k.trim(),
  };
  final end = segs.isEmpty ? 0.0 : segs.last.end;
  final all = StringBuffer();
  for (final s in segs) {
    final part = end <= 0 ? 0 : math.min(9, s.start * 10 ~/ end);
    final low = s.text.toLowerCase();
    all.writeln(low);
    final solid = low.replaceAll(RegExp(r'\s'), '').length;
    if (solid == 0 || _hangul.hasMatch(low)) continue;
    final east = _eastern.allMatches(low).length;
    if (east > solid * .4) {
      size += east / 2;
      for (final w in _jaWord.allMatches(s.text)) {
        if (!_jaGeneral.contains(w[0])) add('ja', w[0]!, part);
      }
      continue;
    }
    final check = vietnameseCheck(low);
    size += check.words;
    if (check.words == 0) continue;
    final vi = check.odd <= check.words * .2;
    for (final run in low.split(_breaks)) {
      final w = [for (final x in _letters.allMatches(run)) x[0]!];
      for (final x in w) {
        single[x] = (single[x] ?? 0) + 1;
        if (!vi && x.length >= 5 && !_enGeneral.contains(x)) add('en', x, part);
      }
      if (vi) {
        for (var n = 2; n <= 4; n++) {
          for (var i = 0; i + n <= w.length; i++) {
            final p = w.sublist(i, i + n);
            if (p[0] == p[1] ||
                p.any((x) => x.length < 2 || _viFunction.contains(x)) ||
                !p.every(isVietnameseSyllable)) {
              continue;
            }
            final phrase = p.join(' ');
            if (!_viGeneral.contains(phrase)) add('vi', phrase, part);
          }
        }
      } else {
        for (var i = 0; i + 2 <= w.length; i++) {
          final p = w.sublist(i, i + 2);
          if (p[0] == p[1] ||
              p.any((x) => x.length < 4 || _enGeneral.contains(x))) {
            continue;
          }
          add('en', p.join(' '), part);
        }
      }
    }
  }

  // The kind, when its words are said often for the length of the meeting.
  final text = all.toString();
  String? kind;
  var most = 0;
  for (final e in _kinds.entries) {
    final n = e.value.allMatches(text).length;
    if (n > most) {
      most = n;
      kind = e.key;
    }
  }
  if (most < 8 || most < size * .002) kind = null;

  final names = {
    for (final n in [
      ...m.speakerNames.values,
      for (final a in m.attendees) a.name,
      ...?m.prep?.people.map((p) => p.name),
    ])
      for (final x in _letters.allMatches(n.toLowerCase())) x[0]!,
  };

  List<String> best(String l) {
    final c = counts[l]!;
    // How firmly the words of a phrase go together.
    double firm(List<String> p) =>
        c[p.join(' ')]!.n /
        math.sqrt((single[p.first] ?? 1) * (single[p.last] ?? 1));
    final score = <String, double>{};
    for (final MapEntry(key: w, value: x) in c.entries) {
      if (x.n < 3 || x.parts.length < 2) continue;
      final p = w.split(' ');
      if (l == 'vi' && firm(p) < .25) continue;
      if (l == 'en' && p.length == 1 && x.n < 4) continue;
      if (l == 'en' && p.length == 2 && firm(p) < .3) continue;
      if (p.any(names.contains) || names.contains(w.toLowerCase())) continue;
      if (kind != null && _kinds[kind]!.hasMatch(w)) continue;
      final longer = l == 'ja' ? 1.0 : 1 + .35 * (p.length - 2);
      score[w] = x.n * longer * (1 + x.parts.length / 10);
    }
    for (final MapEntry(key: k, value: shown) in terms.entries) {
      if (names.contains(k) || (kind != null && _kinds[kind]!.hasMatch(k))) {
        continue;
      }
      final isJa = _eastern.hasMatch(k);
      if (isJa != (l == 'ja')) continue;
      final n =
          (isJa
                  ? RegExp(RegExp.escape(k))
                  : RegExp(
                      '(?<![\\p{L}\\p{M}])${RegExp.escape(k)}(?![\\p{L}\\p{M}])',
                      unicode: true,
                    ))
              .allMatches(text)
              .length;
      if (n < 3) continue;
      score.remove(k);
      score[shown] = n * 1.8;
    }
    final order = score.keys.toList()
      ..sort((a, b) {
        final d = score[b]!.compareTo(score[a]!);
        return d != 0 ? d : a.compareTo(b);
      });
    final out = <String>[];
    for (final w in order) {
      final lw = w.toLowerCase();
      final overlaps = out.any((o) {
        final lo = o.toLowerCase();
        if (lo.contains(lw) || lw.contains(lo)) return true;
        return lw
            .split(' ')
            .toSet()
            .intersection(lo.split(' ').toSet())
            .isNotEmpty;
      });
      if (overlaps) continue;
      out.add(w);
      if (out.length == 6) break;
    }
    return out;
  }

  final found = {for (final l in counts.keys) l: best(l)};
  // The language of the name first, else the one with most topics said.
  final own = found[lang] ?? const <String>[];
  if (own.length >= 2) return MeetingTopics(own, kind);
  var other = own;
  var weight = 0;
  for (final e in found.entries) {
    if (e.value.length < 2) continue;
    final w = e.value.fold(0, (a, x) => a + (counts[e.key]![x]?.n ?? 3));
    if (w > weight) {
      weight = w;
      other = e.value;
    }
  }
  return MeetingTopics(other, kind);
}

/// Language names are made in: the app's, Vietnamese when it shows two.
String autoNameLang() {
  final ui = Settings.instance.effectiveUiLang;
  return ui == 'both' ? 'vi' : ui;
}

String _joined(List<String> topics, String? kind, String lang) {
  final ja = topics.isNotEmpty && _eastern.hasMatch(topics.first);
  final head = kind == null
      ? ''
      : '${inDocLang(lang, () => t(kind))}${lang == 'ja' ? '：' : ': '}';
  var out = '';
  for (final w in topics.take(3)) {
    final next = out.isEmpty ? w : '$out${ja ? '・' : ', '}$w';
    if (out.isNotEmpty && head.length + next.length > autoNameLength) break;
    out = next;
  }
  final name = '$head$out';
  return name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);
}

/// Name from what was said in [m], or null when too little was.
String? topicName(Meeting m, {Iterable<String> known = const []}) {
  final lang = autoNameLang();
  final found = meetingTopics(m, lang, known: known);
  if (found.topics.length < 2) return null;
  return _joined(found.topics, found.kind, lang);
}

/// Name for a recording nothing is known about yet: "Ghi âm sáng thứ Bảy".
String timeName(DateTime at) {
  final l = at.toLocal();
  final part = l.hour < 4 || l.hour >= 18
      ? 3
      : l.hour < 11
      ? 0
      : l.hour < 13
      ? 1
      : 2;
  return inDocLang(
    autoNameLang(),
    () =>
        t('auto_time')
            .replaceAll('{part}', t('auto_parts').split('|')[part])
            .replaceAll('{day}', t('auto_days').split('|')[l.weekday - 1]),
  );
}

/// Whether [m] still has the name this file gave it.
bool hasAutoName(Meeting m) =>
    m.autoTitle != null && m.title == '# ${m.autoTitle}';

/// The name to tell the user [m] by, empty while it is only a placeholder.
String shownTitle(Meeting m) => hasAutoName(m)
    ? m.autoTitle!
    : m.title.startsWith('#')
    ? ''
    : m.title;

/// Gives [m] a name of its own making, marked as one.
void setAutoName(Meeting m, String name) {
  m.autoTitle = name;
  m.title = '# $name';
}

/// Terms the user taught the app or prepared for [m].
List<String> autoNameTerms(Meeting m) => [
  ...Settings.instance.hearingText.split(RegExp(r'[,;\n、]')),
  ...?m.prep?.terms,
];

/// Names [m] after its transcript when it has no better name. Titles from
/// the user, the calendar, the AI and imported files stay.
void nameFromTranscript(Meeting m) {
  if (!hasAutoName(m)) return;
  setAutoName(
    m,
    topicName(m, known: autoNameTerms(m)) ?? timeName(m.createdAt),
  );
}

/// Names to tap in the rename dialog, without the one [m] has.
List<String> nameSuggestions(Meeting m) {
  final lang = autoNameLang();
  final found = meetingTopics(m, lang, known: autoNameTerms(m));
  final topics = found.topics;
  final now = m.title.startsWith('#') ? m.title.substring(1).trim() : m.title;
  return {
    if ((m.calendarEvent ?? '').trim().isNotEmpty) m.calendarEvent!.trim(),
    if (m.analysis?['title'] case final String x when x.trim().isNotEmpty)
      x.trim(),
    if (topics.length >= 2) _joined(topics, found.kind, lang),
    if (topics.length >= 2) _joined(topics.take(2).toList(), null, lang),
    if (topics.length >= 5) _joined(topics.skip(3).toList(), found.kind, lang),
    timeName(m.createdAt),
  }.where((x) => x != now).take(6).toList();
}
