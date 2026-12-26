import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/pdf_export.dart';

void main() {
  test('a report becomes a PDF', () async {
    const md =
        '# Weekly sync\n\n2026-12-09 10:00 · 30:00\n\n## Summary\nWe agreed.\n\n'
        '## Key points\n- **Budget** is fixed\n- Ship on Friday\n\n---\n_MeetNote_\n';
    final bytes = await markdownToPdf(
      md,
      fonts: PdfFonts.builtIn(),
      title: 'Weekly sync',
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(800));
  });

  test('fonts are picked for the scripts in the text', () {
    expect(fontsFor('Họp giao ban'), ['NotoSans-Regular', 'NotoSans-Bold']);
    expect(fontsFor('会議のまとめ'), contains('NotoSansJP-Regular'));
    expect(fontsFor('会議のまとめ'), isNot(contains('NotoSansTC-Regular')));
    // A bilingual Japanese and Chinese report needs both.
    expect(
      fontsFor('会議のまとめ / 這次會議'),
      containsAll(['NotoSansJP-Regular', 'NotoSansTC-Regular']),
    );
    expect(fontsFor('회의 요약'), contains('NotoSansKR-Regular'));
    expect(fontsFor('會議摘要'), contains('NotoSansTC-Regular'));
    expect(
      fontsFor('會議摘要', preferJapanese: true),
      contains('NotoSansJP-Regular'),
    );
  });
}
