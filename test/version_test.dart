import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/update_check.dart';
import 'package:meetnote/version.dart';

void main() {
  test('the app version matches pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':').last.trim().split('+').first, appVersion);
  });

  test('a build made by hand shows only the version', () {
    expect(appBuild, 0);
    expect(versionLabel(), appVersion);
  });

  test('the build number is read from the release notes', () {
    expect(releaseBuild('Bản build tự động.\nBuild: 57\nCommit: abc'), 57);
    expect(releaseBuild('no number'), isNull);
  });

  group('update check', () {
    late List<Uri> asked;
    void serve(int status, String body) {
      asked = [];
      httpClient = MockClient((req) async {
        asked.add(req.url);
        return http.Response(
          jsonEncode({'body': body}),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
    }

    test('finds a newer build', () async {
      serve(200, 'Build: 60');
      final u = await UpdateCheck.instance.check(build: 57);
      expect(u?.build, 60);
      expect(u?.url, contains('/releases/tag/'));
      expect(
        asked.single.path,
        startsWith('/repos/coltdgss/meetnote/releases'),
      );
    });

    test('says nothing for the same build or on failure', () async {
      serve(200, 'Build: 57');
      expect(await UpdateCheck.instance.check(build: 57), isNull);
      serve(404, '');
      expect(await UpdateCheck.instance.check(build: 57), isNull);
    });

    test('a build made by hand never asks', () async {
      serve(200, 'Build: 60');
      expect(await UpdateCheck.instance.check(build: 0), isNull);
      expect(asked, isEmpty);
    });
  });
}
