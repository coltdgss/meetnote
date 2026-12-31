import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/record_setup.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/record_presets.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _deal = RecordPreset(
  id: '1',
  name: 'Khách Nhật',
  meetingType: 'negotiation',
  meetingLang: 'ja',
  outputLang: 'vi',
  micMode: 'near',
  projectId: 'p1',
);

RecordSetup _setup() => RecordSetup(
  meetingType: 'general',
  meetingLang: 'vi',
  outputLang: 'en',
  source: 'mic',
  projectId: 'old',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final packs = Directory.systemTemp.createTempSync('packs');
    addTearDown(() => packs.deleteSync(recursive: true));
    LocalPacks.rootDir = () async => packs;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    final s = Settings.instance;
    s.quickLang = 'vi';
    await s.load();
  });

  test('the former room mode becomes the one meeting-room mode', () async {
    final old = {..._deal.toJson(), 'mic': 'room'};
    SharedPreferences.setMockInitialValues({
      'micMode': 'room',
      'presets': jsonEncode([old]),
    });
    final s = Settings.instance;
    await s.load();
    expect(s.micMode, 'far');
    expect(s.presets.single.micMode, 'far');
    expect(micModes, isNot(contains('room')));
  });

  test('a set brings back every choice', () {
    final s = _setup();
    _deal.applyTo(s, projects: {'p1'});
    expect(
      [s.meetingType, s.meetingLang, s.outputLang, s.micMode],
      ['negotiation', 'ja', 'vi', 'near'],
    );
    expect(s.projectId, 'p1');
    // The sound source is not part of a set.
    expect(s.source, 'mic');
    bool same() => _deal.matches(s, micMode: s.micMode!, projects: {'p1'});
    expect(same(), isTrue);
    s.outputLang = 'ja';
    expect(same(), isFalse);
  });

  test('a deleted project is left out', () {
    final s = _setup();
    _deal.applyTo(s, projects: {});
    expect(s.projectId, 'old');
    expect(_deal.matches(s, micMode: 'near', projects: {}), isTrue);
  });

  test('sets survive a restart; the home button keeps its say', () async {
    final s = Settings.instance;
    await s.savePreset(_deal);
    await s.set('lastPreset', '1');
    s
      ..presets = []
      ..lastPreset = '';
    await s.load();
    expect(s.presets.single.toJson(), _deal.toJson());
    final setup = _setup();
    expect(applyLastPreset(setup, quickLang: 'vi')?.id, '1');
    expect(setup.meetingLang, 'vi');
    expect(setup.meetingType, 'negotiation');
  });

  testWidgets('save under a name, then one tap brings it all back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final s = Settings.instance;
    RecordSetup? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<RecordSetup>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RecordSetupSheet(
                    meetings: const [],
                    systemOk: true,
                    startLang: s.quickLang,
                    findEvent: () async => null,
                  ),
                );
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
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

    await tap(find.text('go'));
    expect(find.text(t('meeting_type')), findsNothing);
    await tap(find.text(t('preset_new')));
    await choose('meeting_type', t('type_negotiation'));
    await choose('sound_source', t('source_mic'));
    await choose('mic_mode', t('mic_near'));
    await tap(find.text(t('preset_save')));
    await tester.enterText(find.byType(TextField).last, 'Khách Nhật');
    await tap(find.text(t('save')));
    // Closed again, with the new card there.
    expect(find.text(t('meeting_type')), findsNothing);
    expect(find.text('Khách Nhật'), findsOneWidget);
    await tap(find.text(t('record_setup_start')));
    expect(result!.source, 'mic');
    expect(s.lastPreset, s.presets.single.id);

    await s.savePreset(
      const RecordPreset(
        id: '2',
        name: 'Họp đội',
        meetingType: 'standup',
        meetingLang: 'ja',
        outputLang: 'ja',
        micMode: 'auto',
      ),
    );
    // The set used last is filled in; another is one tap away.
    await tap(find.text('go'));
    await tap(find.text('Họp đội'));
    await tap(find.text(t('record_setup_start')));
    expect(
      [
        result!.meetingType,
        result!.meetingLang,
        result!.outputLang,
        result!.micMode,
      ],
      ['standup', 'ja', 'ja', 'auto'],
    );
    // One source was for that recording only: back to both, also with a set.
    expect(result!.source, 'both');
    expect(s.quickLang, 'ja');

    // A set in a third language takes the home button along; changing the
    // button afterwards wins over the set.
    await s.savePreset(
      RecordPreset.fromJson({...s.presets.first.toJson(), 'lang': 'ko'}),
    );
    await tap(find.text('go'));
    await tap(find.text('Khách Nhật'));
    await tap(find.text(t('record_setup_start')));
    expect(result!.meetingLang, 'ko');
    expect(s.quickLang, 'ko');
    await s.set('quickLang', 'vi');
    await tap(find.text('go'));
    await tap(find.text(t('record_setup_start')));
    expect(result!.meetingLang, 'vi');
    expect(result!.source, 'both');

    // Changing a choice offers to update the set.
    await tap(find.text('go'));
    await tap(find.text('Họp đội'));
    await tap(find.text(t('record_setup_start')));
    await tap(find.text('go'));
    await tap(find.text(t('preset_advanced')));
    final update = t('preset_update').replaceAll('{x}', 'Họp đội');
    expect(find.text(update), findsNothing);
    // The sound source is no part of the set.
    await choose('sound_source', t('source_mic'));
    expect(find.text(update), findsNothing);
    await choose('mic_mode', t('mic_near'));
    await tap(find.text(update));
    expect(s.presets.last.micMode, 'near');
    expect(s.presets, hasLength(2));

    // A name in use is refused; deleting asks first.
    await tap(find.byType(PopupMenuButton<String>).last);
    await tap(find.text(t('preset_rename')));
    await tester.enterText(find.byType(TextField).last, 'khách nhật');
    await tap(find.text(t('save')));
    expect(find.text(t('preset_exists')), findsOneWidget);
    await tap(find.text(t('cancel')));
    await tap(find.byType(PopupMenuButton<String>).last);
    await tap(find.text(t('delete')));
    await tap(find.text(t('delete')).last);
    expect(s.presets.single.name, 'Khách Nhật');
  });
}
