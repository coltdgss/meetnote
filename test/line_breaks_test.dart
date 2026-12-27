import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/line_breaks.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/local_speech.dart';

int words(String s) => s.split(' ').length;

class _Conn extends LiveConnection {
  _Conn({this.draft = false});
  final bool draft;
  final _done = Completer<void>();

  @override
  bool get interimIsDraft => draft;
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async => close();
  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

Uint8List _loud() {
  final b = ByteData(3200);
  for (var k = 0; k < 1600; k++) {
    b.setInt16(k * 2, k.isEven ? 8000 : -8000, Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  const vi =
      'bên mình đã làm việc với nhà máy ở bắc ninh từ tháng trước và họ đồng '
      'ý với phương án mới nhưng mà phần chi phí thì vẫn chưa thống nhất được '
      'vì bên kế toán đang chờ báo giá của ba nhà cung cấp khác nhau';

  test('Vietnamese breaks at about 22 to 25 words, before a new thought', () {
    final lines = linesOf(vi, ['vi']);
    expect(lines.join(' '), vi);
    expect(lines, hasLength(greaterThan(1)));
    for (final l in lines) {
      expect(words(l), lessThanOrEqualTo(28));
    }
    expect(lines[1], startsWith('nhưng mà'));
  });

  test('a short sentence stays whole', () {
    const s = 'bên mình sẽ gửi báo giá trước thứ sáu nhé';
    expect(linesOf(s, ['vi']), [s]);
    expect(linesOf('', ['vi']), ['']);
  });

  test('two-syllable words and numbers are never parted', () {
    for (var n = 0; n < 12; n++) {
      final lead = List.filled(n, 'à').join(' ');
      final s =
          '$lead chúng tôi cần giải quyết vấn đề nhân sự hai trăm năm mươi '
                  'người trong hợp đồng công ty khách hàng yêu cầu báo cáo tiến '
                  'độ sản xuất chất lượng kế hoạch đào tạo kỹ sư'
              .trim();
      final text = linesOf(s, ['vi']).join('|');
      for (final w in ['vấn|đề', 'trăm|năm', 'năm|mươi', 'hợp|đồng', 'kỹ|sư']) {
        expect(text, isNot(contains(w)));
      }
    }
  });

  test('Japanese breaks after an ending, never inside a word', () {
    const s =
        '来月からハノイ工科大学で半導体の研修を始める予定なのですが講師の人数がまだ足りていないので'
        '御社からも二名ほど派遣していただけないかと考えております';
    final lines = linesOf(s, ['ja']);
    expect(lines.join(), s);
    expect(lines.first, endsWith('ので'));
  });

  test('Chinese breaks before a word that opens a clause', () {
    const s = '我們下個月要在河內開始半導體的培訓課程目前講師的人數還不夠但是客戶希望可以按照原來的時間表進行';
    final lines = linesOf(s, ['zh']);
    expect(lines.join(), s);
    expect(lines[1], startsWith('但是'));
  });

  test('Korean breaks after an ending', () {
    const s =
        '다음 달부터 하노이 공과대학에서 반도체 교육을 시작할 예정인데 아직 강사가 부족해서 두 명 정도 '
        '더 보내 주실 수 있는지 확인하고 싶습니다';
    final lines = linesOf(s, ['ko']);
    expect(lines.join(' '), s);
    expect(lines.first, anyOf(endsWith('예정인데'), endsWith('부족해서')));
  });

  test('European lines never end on an article or a preposition', () {
    const said = {
      'en':
          'we agreed with the factory in the north that the first delivery '
          'should arrive in march but the price of the new material is still '
          'open because the supplier has not answered our last letter',
      'de':
          'wir haben mit dem werk im norden vereinbart dass die erste '
          'lieferung im märz ankommen soll aber der preis für das neue '
          'material ist noch offen weil der lieferant nicht geantwortet hat',
      'es':
          'acordamos con la fábrica del norte que la primera entrega debe '
          'llegar en marzo pero el precio del nuevo material sigue abierto '
          'porque el proveedor todavía no ha contestado a nuestra última carta',
      'pt':
          'combinamos com a fábrica do norte que a primeira entrega deve '
          'chegar em março mas o preço do novo material continua em aberto '
          'porque o fornecedor ainda não respondeu à nossa última carta',
    };
    for (final MapEntry(key: lang, value: s) in said.entries) {
      final lines = linesOf(s, [lang]);
      expect(lines.join(' '), s);
      expect(lines, hasLength(greaterThan(1)), reason: lang);
      for (final l in lines.take(lines.length - 1)) {
        expect(
          lineRules[lang]!.holds,
          isNot(contains(l.split(' ').last)),
          reason: '$lang: $l',
        );
      }
    }
  });

  test('a sentence that ends is a better place than the usual length', () {
    const s =
        'Chúng ta sẽ gửi hợp đồng cho khách vào sáng thứ hai. Phần còn lại '
        'thì để anh em kỹ thuật xem trước rồi trả lời lại cho bên mình trong '
        'tuần này.';
    expect(linesOf(s, ['vi']).first, endsWith('thứ hai.'));
  });

  test('a real pause decides where words give no hint', () {
    final s = List.generate(40, (i) => 'từ${i}x').join(' ');
    final at = s.indexOf('từ20x');
    final r = breakLines(s, 'vi', pause: (p) => p == at ? .6 : 0);
    expect(r.first.end, at);
  });

  test('every meeting language has a rule', () {
    for (final c in meetingCodes) {
      if (languageOf(c) != null) expect(lineRules.keys, contains(c));
    }
  });

  test('the language of a line in a mixed meeting', () {
    const all = ['vi', 'ja', 'en'];
    expect(lineLanguage(vi, all), 'vi');
    expect(lineLanguage('ありがとうございます', all), 'ja');
    expect(lineLanguage('we have to talk about the price', all), 'en');
    expect(lineLanguage('東京大学', ['vi', 'ja']), 'ja');
    expect(lineLanguage('감사합니다', const []), 'ko');
    expect(lineLanguage('das ist noch nicht fertig weil', ['en', 'de']), 'de');
  });

  test('lines keep every word and get their own times', () {
    final tokens = [for (final w in vi.split(' ')) ' $w'];
    // One word every 0.3 s, and a breath before "và".
    final pauseAt = tokens.indexOf(' và');
    final at = [
      for (var i = 0; i < tokens.length; i++)
        i * .3 + (i >= pauseAt ? 1.0 : 0.0),
    ];
    final end = at.last + .3;
    final lines = brokenLines(0, end, vi, null, ['vi'], WordTimes(tokens, at));
    expect([for (final l in lines) l.$3].join(' '), vi);
    expect(lines.first.$1, 0);
    expect(lines.last.$2, end);
    for (var i = 1; i < lines.length; i++) {
      expect(lines[i].$1, lines[i - 1].$2);
      final first =
          tokens.length - words(lines.skip(i).map((l) => l.$3).join(' '));
      expect(lines[i].$1, closeTo(at[first], .31));
    }
    expect(lines[1].$3, startsWith('và họ'));
  });

  test('without times a line gets its share of the sentence', () {
    final lines = brokenLines(10, 20, vi, .8, ['vi']);
    expect(lines.length, greaterThan(1));
    expect(lines.first.$1, 10);
    expect(lines.last.$2, 20);
    expect(lines.every((l) => l.$1 < l.$2 && l.$4 == .8), isTrue);
  });

  test('looking again never takes more than two fifths of the time', () {
    final p = DraftPace();
    expect(p.due(.7), isFalse);
    expect(p.due(.8), isTrue);
    p.took(.8, 1);
    expect(p.due(2.2), isFalse);
    expect(p.due(2.4), isTrue);
  });

  test('one slow look does not end the drafts for good', () {
    // It did: loading a second model during a sentence turned them off for
    // the rest of the meeting.
    final p = DraftPace();
    p.took(4, 3);
    p.next();
    expect(p.due(4.6), isTrue);
    p.took(4.6, .1);
    expect(p.due(5.1), isTrue);
  });

  test('drafts wait while the work is behind', () {
    final p = DraftPace();
    expect(p.due(3, lag: 2), isFalse);
    expect(p.due(3, lag: .2), isTrue);
  });

  test('a long sentence is not heard from its start again and again', () {
    final heard = <int>[];
    var pieces = 0;
    final d = DraftText((x) {
      heard.add(x.length);
      return 'Nói';
    }, () => pieces++);
    // Speech with a short pause every 3 s.
    final all = Float32List(24 * 16000);
    for (var i = 0; i < all.length; i++) {
      if (i % 48000 < 44000) all[i] = i.isEven ? .3 : -.3;
    }
    var text = '';
    for (var sec = 1; sec <= 24; sec++) {
      text = d.look(Float32List.sublistView(all, 0, sec * 16000));
    }
    expect(heard.every((n) => n <= 9 * 16000), isTrue);
    expect(pieces, greaterThan(2));
    expect(text, startsWith('Nói nói nói'));
    d.next();
    expect(d.look(Float32List(16000)), 'Nói');
  });

  group('live', () {
    Future<(LiveTranscriber, _Conn)> start(bool draft) async {
      final c = _Conn(draft: draft);
      final live = LiveTranscriber(
        'soniox',
        () => c,
        languages: () => const ['vi'],
      );
      for (var i = 0; i < 100; i++) {
        live.add(_loud());
        if (i % 50 == 0) await Future<void>.delayed(Duration.zero);
      }
      return (live, c);
    }

    test('long lines of an online service are broken the same way', () async {
      final (live, c) = await start(false);
      c.onFinal!([Segment(speaker: 'B', text: vi, start: 0, end: 9)]);
      expect(live.lines.length, greaterThan(1));
      expect(live.lines.map((l) => l.text).join(' '), vi);
      expect(live.lines.every((l) => l.speaker == 'B'), isTrue);
      expect(live.lines.last.end, 9);
      await live.finish();
    });

    test('words still being said are shown in the same lines', () async {
      final (live, c) = await start(true);
      c.onInterim!(vi);
      expect(live.interimLines, linesOf(vi, ['vi']));
      c.onInterim!('');
      expect(live.interimLines, isEmpty);
      await live.finish();
    });

    test('a draft is never kept as a line', () async {
      final (live, c) = await start(true);
      c.onInterim!('một câu còn dở');
      await live.finish();
      expect(live.lines, isEmpty);
      final (other, d) = await start(false);
      d.onInterim!('một câu còn dở');
      await other.finish();
      expect(other.lines, hasLength(1));
    });
  });
}
