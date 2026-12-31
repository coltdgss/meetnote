import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/record_setup.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the choices before recording can be changed in Settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('setup');
    addTearDown(() => dir.deleteSync(recursive: true));
    LocalPacks.rootDir = () async => dir;
    for (final (channel, answer) in [
      ('plugins.it_nomads.com/flutter_secure_storage', null),
      ('plugins.flutter.io/path_provider', dir.path),
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (_) async => answer,
      );
    }
    final s = Settings.instance;
    await s.load();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> choose(String row, String value) async {
      await tap(find.text(t(row)));
      await tap(find.text(value).last);
    }

    /// Ticks (or unticks) [codes] on the language board.
    Future<void> tick(List<String> codes) async {
      await tap(find.text(t('meeting_lang')));
      for (final c in [...codes, 'done']) {
        await tap(find.byKey(ValueKey('board-$c')));
      }
    }

    /// What a recording started now is filled in with.
    RecordSetup next() {
      final setup = suggestFor(const []).toSetup(source: 'both')
        ..meetingLang = s.quickLang;
      applyLastPreset(setup, quickLang: s.quickLang);
      return setup;
    }

    await tap(find.byKey(const ValueKey('page_recording')));
    await tap(find.byKey(const ValueKey('meeting_setup')));

    // Without a set, the rows are the usual settings.
    await choose('meeting_type', t('type_sales'));
    await tick(['ja', 'vi']);
    expect([s.meetingType, s.meetingLang, s.quickLang], ['sales', 'ja', 'ja']);
    expect([next().meetingType, next().meetingLang], ['sales', 'ja']);

    // A new set starts as what is shown; changing it leaves the settings.
    await tap(find.text(t('preset_new')));
    await tester.enterText(find.byType(TextField), 'Khách Nhật');
    await tap(find.text(t('save')));
    await choose('meeting_type', t('type_negotiation'));
    await choose('mic_mode', t('mic_near'));
    await tick(['vi', 'ja']);
    final p = s.presets.single;
    expect(s.lastPreset, p.id);
    expect(
      [p.meetingType, p.meetingLang, p.micMode],
      ['negotiation', 'vi', 'near'],
    );
    expect([s.meetingType, s.meetingLang], ['sales', 'ja']);
    expect(
      [next().meetingType, next().meetingLang, next().micMode],
      ['negotiation', 'vi', 'near'],
    );

    // Back to no set, and to the set again.
    await tap(find.text(t('meeting_setup_default')));
    expect(s.lastPreset, '');
    expect([next().meetingType, next().meetingLang], ['sales', 'ja']);
    await tap(find.text('Khách Nhật'));
    expect([next().meetingType, next().meetingLang], ['negotiation', 'vi']);
    expect(tester.takeException(), isNull);

    // Deleting the set in use goes back to the usual settings.
    await tap(find.byType(PopupMenuButton<String>));
    await tap(find.text(t('delete')));
    await tap(find.text(t('delete')).last);
    expect(s.presets, isEmpty);
    expect(find.text(t('meeting_setup_default')), findsNWidgets(2));
    expect(ProjectStore.instance.current, isNull);
  });
}
