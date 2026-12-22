import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/lang_guard.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/stt.dart';

void main() {
  const viJa = ['vi', 'ja'];

  test('wrong guesses in a Vietnamese-Japanese meeting are left out', () {
    // Written by the on-device models for unclear Vietnamese or Japanese.
    for (final t in [
      '家 cũng上海海鲜',
      '锻炼',
      '嗯反正。',
      '得你上系咪得翻你佢该个人得低落中讲声。',
      '佢攞出。',
      '国该嘅 angry。',
      '내 돈 맛 안 그 뭐.',
      'สวัสดีครับ',
      'привет всем',
    ]) {
      expect(keepSpoken(t, viJa), '', reason: t);
    }
  });

  test('what people say in the chosen languages stays as it is', () {
    for (final t in [
      'và cũng hỗ trợ cho lâu lâu',
      'うちの中学は弁当制で持っていけない場合は、50円のパンを買う。',
      '了解。',
      '会議終了',
      '髙橋様、﨑山様、佐々木様',
      '頰を剝がす',
      'Anh Tanaka nói 納期 là 12月',
      'OK, deadline KPI 50%',
      'データ',
      '123',
    ]) {
      expect(keepSpoken(t, viJa), t, reason: t);
    }
  });

  test('a stray foreign word is removed from a good sentence', () {
    expect(
      keepSpoken('Rồi cũng hỗ trợ cho lâu lâu 海鲜 cũng cho gạo', viJa),
      'Rồi cũng hỗ trợ cho lâu lâu cũng cho gạo',
    );
  });

  test('no punctuation is left where words were removed', () {
    expect(
      keepSpoken('賛成です。ai cũng thích sản phẩm này nhé cả nhà', const ['vi']),
      'ai cũng thích sản phẩm này nhé cả nhà',
    );
  });

  test('only languages that were not chosen count as foreign', () {
    expect(keepSpoken('佢攞出。', const []), '佢攞出。');
    expect(keepSpoken('佢攞出。', const ['vi', 'zh']), '佢攞出。');
    expect(keepSpoken('안녕하세요', const ['vi', 'ko']), '안녕하세요');
    expect(keepSpoken('会議終了', const ['vi']), '');
    expect(keepSpoken('สวัสดี', const ['th', 'en']), 'สวัสดี');
  });

  test('every meeting language keeps its own writing', () {
    const said = {
      'vi': 'Chúng tôi sẽ gửi báo giá vào thứ sáu',
      'ja': '来週の金曜日に見積書を送ります',
      'en': 'We will send the quote on Friday',
      'ko': '금요일에 견적서를 보내겠습니다',
      'zh': '我們星期五會寄報價單',
      'de': 'Wir schicken das Angebot für Müller später möglichst früh',
      'es': 'Mañana enviaré la cotización según el año pasado',
      'pt': 'Amanhã não haverá reunião, só cotação e preços já são',
      'fr': 'Nous préférons être prêts à célébrer ça bientôt',
      'it': 'Perché la qualità è più importante, così sarà',
      'ru': 'Мы отправим предложение в пятницу',
      'nl': 'Wij sturen de offerte vrijdag, één coördinator, geïnteresseerd',
      'pl': 'Wyślemy ofertę w piątek, proszę potwierdzić też ilość',
      'tr': 'Teklifi cuma günü göndereceğiz, lütfen değişiklikleri söyleyin',
      'uk': 'Ми надішлемо пропозицію у п’ятницю, її ціна',
      'sv': 'Vi skickar offerten på fredag, är det rätt för er också',
      'th': 'เราจะส่งใบเสนอราคาวันศุกร์',
      'id': 'Kami akan mengirim penawaran hari Jumat',
      'ms': 'Kami akan menghantar sebut harga pada hari Jumaat',
      'tl': 'Ipapadala namin ang presyo sa Biyernes',
      'hi': 'हम शुक्रवार को कोटेशन भेजेंगे',
      'bn': 'আমরা শুক্রবার দর পাঠাব',
      'ar': 'سنرسل عرض السعر يوم الجمعة',
      'fa': 'پیشنهاد قیمت را جمعه می‌فرستیم',
      'he': 'נשלח את הצעת המחיר ביום שישי',
    };
    expect(said.keys.toSet(), meetingCodes.toSet());
    for (final e in said.entries) {
      expect(keepSpoken(e.value, [e.key]), e.value, reason: e.key);
      expect(keepSpoken(e.value, [e.key, 'en']), e.value, reason: e.key);
    }
    // Written in another script than the meeting's: left out.
    for (final l in ['ja', 'ko', 'zh', 'ru', 'th', 'hi', 'bn', 'ar', 'he']) {
      expect(keepSpoken(said[l]!, const ['de', 'en']), '', reason: l);
    }
    // Another language in Latin letters, told by its spelling.
    expect(keepSpoken(said['vi']!, const ['ja', 'en']), '');
    expect(keepSpoken(said['tr']!, const ['ko']), '');
    expect(keepSpoken('Müllerさんとカフェ', const ['ja']), 'Müllerさんとカフェ');
    expect(keepSpoken('Müller', const ['en']), 'Müller');
  });

  test('a language the model says it heard, but nobody chose, is left out', () {
    expect(keepSpoken('Selamat pagi', const ['ko'], heardAs: 'id'), '');
    expect(
      keepSpoken('Kick off meeting', const ['ko'], heardAs: 'en'),
      'Kick off meeting',
    );
  });

  test('a finished transcript is cleaned, unless the choice was wrong', () {
    Segment line(String t) =>
        Segment(speaker: 'B', text: t, start: 1, end: 2, confidence: .4);
    final kept = keepSpokenLines([
      line('Chúng tôi sẽ gửi báo giá vào thứ sáu'),
      line('锻炼'),
    ], 'vi+ja');
    expect(kept.map((s) => s.text), ['Chúng tôi sẽ gửi báo giá vào thứ sáu']);
    expect(kept.single.confidence, .4);
    final other = [line('금요일에 보내겠습니다'), line('OK')];
    expect(keepSpokenLines(other, 'vi'), other);
    expect(keepSpokenLines([line('锻炼')], 'auto'), hasLength(1));
  });

  test('the language the model reports settles kanji-only text', () {
    expect(keepSpoken('大丈夫', const ['ja'], heardAs: '<|yue|>'), '');
    expect(keepSpoken('了解', const ['ja'], heardAs: '<|ja|>'), '了解');
    // Kana is Japanese whatever the model says.
    expect(keepSpoken('はい', const ['ja'], heardAs: '<|yue|>'), 'はい');
  });

  test('AssemblyAI live is told the chosen languages', () {
    String? codes(String lang) => AssemblyAiLive(
      'k',
      language: lang,
    ).url.queryParameters['language_codes'];
    expect(jsonDecode(codes('vi+ja')!), ['vi', 'ja']);
    expect(jsonDecode(codes('ja')!), ['ja']);
    expect(codes('auto'), isNull);
    // Thai is not one the live model takes.
    expect(codes('vi+th'), isNull);
  });

  test('Soniox live is held to the chosen languages', () {
    addTearDown(() => SonioxLive.strictRefused = false);
    final mix = SonioxLive('k', language: 'vi+ja').config;
    expect(mix['language_hints'], ['vi', 'ja']);
    expect(mix['language_hints_strict'], true);
    final auto = SonioxLive('k').config;
    expect(auto.containsKey('language_hints_strict'), isFalse);
    // A model that cannot do it is asked again with hints only.
    // Nobody waits for this connection to open, so its failure is caught.
    runZonedGuarded(() {
      SonioxLive('k', language: 'ko').handle({
        'error_code': 400,
        'error_message': 'Model does not support language_hints_strict.',
      });
    }, (_, _) {});
    final again = SonioxLive('k', language: 'ko').config;
    expect(again['language_hints'], ['ko']);
    expect(again.containsKey('language_hints_strict'), isFalse);
  });

  test('AssemblyAI asks its newest model alone before opening up', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/a.m4a')..writeAsBytesSync([1]);
    final asked = <Map<String, dynamic>>[];
    httpClient = MockClient((req) async {
      if (req.url.path == '/v2/upload') {
        return http.Response('{"upload_url":"https://cdn/x"}', 200);
      }
      if (req.method == 'POST') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        asked.add(body);
        final models = body['speech_models'] as List;
        if (models.contains('universal-2')) {
          return http.Response('{"error":"language_codes"}', 400);
        }
        return http.Response('{"id":"t1"}', 200);
      }
      return http.Response('{"status":"completed","utterances":[]}', 200);
    });
    await AssemblyAiStt('k').transcribe(f, language: 'vi+ja');
    expect(asked, hasLength(2));
    expect(asked.last['language_codes'], ['vi', 'ja']);
    expect(asked.last.containsKey('language_detection'), isFalse);
  });

  test('Gemini is told that no other language is spoken in a mix', () {
    expect(
      geminiSttPrompt('vi+ja', const []),
      contains('No other language is spoken'),
    );
    expect(
      geminiSttPrompt('auto', const []),
      isNot(contains('No other language is spoken')),
    );
  });
}
