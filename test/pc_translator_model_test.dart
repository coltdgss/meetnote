import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/keep_meaning.dart';
import 'package:meetnote/services/pc_translator.dart';
import 'package:meetnote/services/term_pairs.dart';

/// Runs the real model. HYMT_MODEL is the model file, LLAMA_SERVER the
/// server shipped with the app. The Windows workflow sets both.
void main() {
  final model = Platform.environment['HYMT_MODEL'];
  final server = Platform.environment['LLAMA_SERVER'];

  /// One meeting: each line is translated with the lines before it.
  const said = [
    ('vi', 'Hôm nay mình bàn về lịch phái cử kỹ sư sang Nhật nhé.'),
    ('ja', 'はい、よろしくお願いします。まず人数を確認させてください。'),
    ('vi', 'Bên em dự kiến mười hai kỹ sư cầu nối, bắt đầu từ tháng 4.'),
    ('ja', '4月は少し厳しいですね。5月の連休明けにできませんか。'),
    ('vi', 'Được ạ, nhưng visa thì phải nộp hồ sơ trước cuối tháng 2.'),
    ('ja', 'それは私から人事に伝えておきます。'),
    ('vi', 'Chi phí mỗi người khoảng 2,5 triệu yên, chưa gồm thuế.'),
    ('ja', '見積書は今週中にいただけますか。'),
    ('vi', 'Dạ em gửi chị trong chiều nay luôn.'),
    ('ja', '助かります。あと、前回の不具合の件はどうなりましたか。'),
    ('vi', 'Cái đó bên em sửa xong rồi, đang chờ bên mình kiểm tra lại.'),
    ('ja', '了解です。では検収は来週の水曜日にしましょう。'),
    ('vi', 'Nếu trễ hơn thì có bị phạt hợp đồng không ạ?'),
    ('ja', 'いえ、そこまでは考えていません。ただ、早めに連絡してほしいです。'),
    ('vi', 'Vâng, em hiểu rồi. Vậy chốt như thế nhé.'),
  ];
  const pairs = [
    TermPair(words: {'vi': 'kỹ sư cầu nối', 'ja': 'ブリッジSE'}),
    TermPair(words: {'vi': 'nghiệm thu', 'ja': '検収'}),
  ];

  test(
    'the shipped server translates a meeting with the real model',
    () async {
      final engine = PcTranslator(
        server: server,
        model: () async => File(model!),
      );
      addTearDown(engine.close);
      expect(engine.available, isTrue);
      expect(await engine.models(), containsAll(['vi', 'ja', 'th']));
      final clock = Stopwatch()..start();
      await engine.prepare();
      final report = StringBuffer(
        'ready in ${clock.elapsedMilliseconds} ms, '
        '${Platform.numberOfProcessors} processors\n',
      );
      for (final context in [true, false]) {
        report.writeln('--- ${context ? 'with' : 'without'} the lines before');
        for (final (i, (from, text)) in said.indexed) {
          final to = from == 'vi' ? 'ja' : 'vi';
          clock.reset();
          final r = await translateKeeping(
            engine,
            text,
            from,
            to,
            terms: pairs,
            before: [
              if (context)
                for (final (_, t) in said.sublist(i < 3 ? 0 : i - 3, i)) t,
            ],
          );
          report.writeln(
            '${clock.elapsedMilliseconds} ms${r.doubt ? ' ?' : ''}\n'
            '  $text\n  ${r.text}',
          );
          expect(r.text, isNotEmpty, reason: text);
          if (i == 2) expect(r.text, contains('ブリッジSE'));
          if (i == 11) expect(r.text.toLowerCase(), contains('nghiệm thu'));
        }
      }
      // Read by a person: a model is not judged by a test.
      // ignore: avoid_print
      print(report);
    },
    skip: model == null || server == null ? 'needs the real model' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
