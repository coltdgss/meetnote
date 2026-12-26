import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/app_log.dart';
import 'package:meetnote/services/fetch_file.dart';

const _signed =
    'ClientException: Connection closed while receiving data, uri=https://'
    'release-assets.githubusercontent.com/a/b?sp=r&sig=gb01CS%2B&jwt='
    'eyJ0eXAiOiJKV1Qi.eyJpc3MiOiJnaXRo.xU_wYP9Otr6';

void main() {
  test('raw messages never reach the sentence', () {
    for (final raw in [
      _signed,
      'PlatformException(decode, java.lang.IllegalStateException, null, null)',
      'Claude (HTTP 400): bad request',
      "FileSystemException: writeFrom failed, path = 'x' "
          '(OS Error: No space left on device, errno = 28)',
      'Bad state: something',
      'download_interrupted: $_signed',
      'Google Drive (HTTP 403): {"error": {}}',
    ]) {
      final said = friendlyError(raw);
      expect(said, isNot(contains('Exception')), reason: raw);
      expect(said, isNot(contains('http')), reason: raw);
      expect(said, isNot(contains('\n')), reason: raw);
      expect(said, isNot(contains('HTTP')), reason: raw);
      expect(said, isNotEmpty);
    }
  });

  test('each error gets the sentence that fits it', () {
    expect(errorKind(_signed), 'network');
    expect(friendlyError(_signed), isNot(contains(t('err_rec_kept'))));
    expect(errorKind('PlatformException(decode, x, null, null)'), 'audio');
    expect(errorKind('(OS Error: No space left on device)'), 'storage');
    // A pack is no meeting, and its server knows no API key.
    expect(errorKind('download_interrupted: cut off at 5 of 9'), 'download');
    expect(errorKind('download_refused: HTTP 403'), 'download_server');
    expect(errorKind('Google Drive (HTTP 403): x'), 'signin');
    expect(
      errorKind('Google Drive (HTTP 403): storageQuotaExceeded'),
      'drive_full',
    );
    expect(
      errorKind('Claude (HTTP 400): Your credit balance is too low'),
      'quota',
    );
    expect(friendlyError('Exception: interrupted'), t('interrupted'));
  });

  test('links and tokens are cut out of details and the log', () {
    final s = redactSecrets(_signed);
    expect(s, contains('release-assets.githubusercontent.com/a/b?***'));
    expect(s, isNot(contains('sig=')));
    expect(redactSecrets('jwt eyJ0eXAiOiJKV1Qi.eyJpc3Mi.xU'), 'jwt eyJ***');
  });

  testWidgets('details are one tap away and clean', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ErrorNote(_signed))),
    );
    expect(find.text(t('err_network')), findsOneWidget);
    expect(find.textContaining('ClientException'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('error_details')));
    await tester.pumpAndSettle();
    expect(find.textContaining('ClientException'), findsOneWidget);
    expect(find.textContaining('sig='), findsNothing);
  });

  group('fetchFile', () {
    late Directory dir;
    late HttpServer server;
    final data = List.generate(200000, (i) => i * 7 % 251);
    late List<String?> ranges;
    late Future<void> Function(HttpRequest, int) serve;

    setUp(() async {
      // Widget tests answer every request with HTTP 400.
      HttpOverrides.global = null;
      dir = await Directory.systemTemp.createTemp('fetch');
      ranges = [];
      fetchWaits = List.filled(3, const Duration(milliseconds: 10));
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((r) async {
        final range = r.headers.value('range');
        ranges.add(range);
        await serve(r, int.parse(range?.split(RegExp('[=-]'))[1] ?? '0'));
      });
    });
    tearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });

    /// Sends [from] to [to] and then cuts the connection when short.
    Future<void> send(HttpRequest r, int from, int to) async {
      final s = await r.response.detachSocket(writeHeaders: false);
      s.write(
        from > 0
            ? 'HTTP/1.1 206 Partial Content\r\n'
                  'content-range: bytes $from-${data.length - 1}/${data.length}\r\n'
            : 'HTTP/1.1 200 OK\r\n',
      );
      s.write('content-length: ${data.length - from}\r\n\r\n');
      s.add(data.sublist(from, to));
      await s.flush();
      await s.close();
    }

    String url() => 'http://127.0.0.1:${server.port}/pack';

    test('continues by itself where the connection dropped', () async {
      serve = (r, from) => send(r, from, (from + 80000).clamp(0, data.length));
      final out = File('${dir.path}/pack');
      final lost = <bool>[];
      await fetchFile(url(), out, data.length, waiting: lost.add);
      expect(await out.readAsBytes(), data);
      expect(ranges.first, isNull);
      expect(ranges.length, greaterThan(1));
      expect(ranges.skip(1), everyElement(isNotNull));
      expect(lost, contains(true));
      expect(lost.last, isFalse);
      expect(await File('${out.path}.part').exists(), isFalse);
    });

    test('keeps what arrived for the next call when it gives up', () async {
      var down = false;
      serve = (r, from) async {
        if (down) {
          r.response.statusCode = 503;
          await r.response.close();
          return;
        }
        down = true;
        await send(r, from, 80000);
      };
      final out = File('${dir.path}/pack');
      await expectLater(
        fetchFile(url(), out, data.length),
        throwsA(isA<DownloadException>()),
      );
      expect(await File('${out.path}.part').length(), greaterThan(0));
      serve = (r, from) => send(r, from, data.length);
      ranges.clear();
      await fetchFile(url(), out, data.length);
      expect(ranges.single, isNotNull);
      expect(await out.readAsBytes(), data);
    });

    test('a missing file is not asked for again', () async {
      serve = (r, _) async {
        r.response.statusCode = 404;
        await r.response.close();
      };
      await expectLater(
        fetchFile(url(), File('${dir.path}/pack'), data.length),
        throwsA(predicate((e) => '$e'.startsWith(downloadRefused))),
      );
      expect(ranges, hasLength(1));
    });

    test('a cancel stops it and leaves nothing behind', () async {
      var cancelled = false;
      serve = (r, from) async {
        await send(r, from, 80000);
        cancelled = true;
      };
      final out = File('${dir.path}/pack');
      await expectLater(
        fetchFile(url(), out, data.length, cancelled: () => cancelled),
        throwsA(anything),
      );
      expect(await dir.list().isEmpty, isTrue);
    });
  });
}
