// UI screenshot harness, not part of CI. Needs Roboto + Noto Sans JP TTFs in /tmp/fonts.
// Run: flutter test tool/screenshots/shots_test.dart --update-goldens (PNGs land in tool/screenshots/shots/).
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/brand.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/home_screen.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/services/verify.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const fontDir = '/tmp/fonts';
final docs = Directory('/tmp/shots_docs');

Future<void> loadFonts() async {
  Future<ByteData> f(String p) async =>
      ByteData.sublistView(await File(p).readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final w in ['400', '500', '700']) {
    roboto.addFont(f('$fontDir/Roboto-$w.ttf'));
  }
  await roboto.load();
  final def = FontLoader('FlutterTest');
  for (final w in ['400', '500', '700']) {
    def.addFont(f('$fontDir/Roboto-$w.ttf'));
  }
  await def.load();
  final jp = FontLoader('NotoSansJP');
  for (final w in ['400', '500', '700']) {
    jp.addFont(f('$fontDir/JP-$w.ttf'));
  }
  await jp.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      f('/tmp/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'),
    );
  await icons.load();
}

ThemeData theme() {
  final b = Brand.theme(Brightness.light);
  const fb = ['NotoSansJP'];
  final ts = b.appBarTheme.titleTextStyle;
  return b.copyWith(
    appBarTheme: b.appBarTheme.copyWith(
      titleTextStyle: ts?.copyWith(fontFamily: 'Roboto', fontFamilyFallback: fb),
    ),
    textTheme: b.textTheme.apply(fontFamilyFallback: fb),
    primaryTextTheme: b.primaryTextTheme.apply(fontFamilyFallback: fb),
  );
}

Widget app(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: const Locale('vi'),
  supportedLocales: const [Locale('vi'), Locale('ja'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  theme: theme(),
  home: home,
);

List<Segment> segs() {
  final lines = [
    ('A', 'Chào mọi người, hôm nay mình chốt kế hoạch ra mắt app MeetNote ở Nhật.'),
    ('B', 'はい、よろしくお願いします。まず予算から確認しましょう。'),
    ('A', 'Ngân sách marketing quý một là 1.200 triệu đồng, tăng 15% so với quý trước.'),
    ('C', 'Em đề xuất chạy thử với 50 khách hàng ở Osaka trước khi mở rộng.'),
    ('B', 'Osakaでのテストは賛成です。ただ、サポート体制が心配です。'),
    ('A', 'Vậy mình thống nhất: thử nghiệm ở Osaka từ ngày 10 tháng 1.'),
    ('C', 'Lan sẽ gửi báo giá cho đối tác trước ngày 20 nhé.'),
    ('B', '来週までにサポート担当を二人決めます。'),
    ('A', 'Doanh thu chắc chắn sẽ gấp đôi vì ai cũng cần ghi chép cuộc họp.'),
    ('C', 'Em nghĩ cần số liệu khảo sát trước khi khẳng định như vậy.'),
  ];
  return [
    for (var i = 0; i < lines.length; i++)
      Segment(
        speaker: lines[i].$1,
        text: lines[i].$2,
        start: i * 37.0,
        end: i * 37.0 + 30,
        confidence: i == 8 ? 0.55 : 0.93,
      ),
  ];
}

Map<String, dynamic> analysis() => {
  'title': 'Kế hoạch ra mắt MeetNote tại Nhật',
  'summary':
      'Nhóm thống nhất chạy thử MeetNote với 50 khách hàng ở Osaka từ ngày 10/1, '
      'ngân sách marketing quý một 1.200 triệu đồng (tăng 15%). Còn lo ngại về '
      'đội hỗ trợ; dự kiến lãi 300 triệu.',
  'key_points': [
    {
      'text': 'Ngân sách marketing quý một 1.200 triệu đồng, tăng 15%',
      'seg': 3,
      'quote': '1.200 triệu đồng, tăng 15%',
    },
    {
      'text': 'Chạy thử với 50 khách hàng ở Osaka trước khi mở rộng',
      'seg': 4,
      'quote': 'chạy thử với 50 khách hàng ở Osaka',
    },
    {
      'text': 'Bên Nhật lo ngại về đội hỗ trợ khách hàng',
      'seg': 5,
      'quote': 'サポート体制が心配です',
    },
    {
      'text': 'Tỷ lệ giữ chân người dùng đạt 80%',
      'seg': 9,
      'quote': 'tỷ lệ giữ chân 80%',
    },
  ],
  'decisions': [
    {
      'text': 'Thử nghiệm ở Osaka từ ngày 10 tháng 1',
      'seg': 6,
      'quote': 'thử nghiệm ở Osaka từ ngày 10 tháng 1',
    },
  ],
  'action_items': [
    {
      'task': 'Gửi báo giá cho đối tác',
      'owner': 'Lan',
      'due': 'trước ngày 20',
      'seg': 7,
      'quote': 'Lan sẽ gửi báo giá cho đối tác',
    },
    {
      'task': 'Chọn 2 người phụ trách hỗ trợ',
      'owner': 'Tanaka',
      'due': 'tuần sau',
      'seg': 8,
      'quote': 'サポート担当を二人決めます',
    },
  ],
  'logic': {
    'score': 7,
    'overall':
        'Lập luận nhìn chung rõ ràng, quyết định có cơ sở. Điểm yếu là khẳng định doanh thu gấp đôi không có số liệu.',
    'arguments': [
      {
        'seg': 4,
        'speaker': 'C',
        'claim': 'Nên chạy thử ở Osaka trước khi mở rộng',
        'quote': 'chạy thử với 50 khách hàng ở Osaka',
        'evidence': 'Giảm rủi ro, cỡ mẫu nhỏ dễ theo dõi',
        'verdict': 'strong',
        'comment': 'Có phạm vi và mốc thời gian cụ thể.',
      },
      {
        'seg': 9,
        'speaker': 'A',
        'claim': 'Doanh thu chắc chắn sẽ gấp đôi',
        'quote': 'Doanh thu chắc chắn sẽ gấp đôi',
        'evidence': 'Không có',
        'verdict': 'unsupported',
        'comment': 'Chưa có khảo sát thị trường; C đã phản biện ở dòng sau.',
      },
    ],
    'contradictions': [],
    'fallacies': [
      {
        'seg': 9,
        'speaker': 'A',
        'type': 'Khái quát hoá vội vàng',
        'quote': 'ai cũng cần ghi chép cuộc họp',
        'explanation': 'Suy từ nhu cầu chung ra doanh thu mà không có dữ liệu.',
      },
    ],
    'gaps': ['Chưa rõ chi phí đội hỗ trợ tiếng Nhật'],
    'open_questions': ['Tiêu chí nào để quyết định mở rộng sau Osaka?'],
  },
  'recommendations': ['Làm khảo sát 100 người dùng trước buổi họp sau'],
  'timeline': [
    {'start_seg': 1, 'end_seg': 3, 'topic': 'Mở đầu & ngân sách', 'summary': 'Xác nhận ngân sách quý một.'},
    {'start_seg': 4, 'end_seg': 6, 'topic': 'Thử nghiệm ở Osaka', 'summary': 'Đề xuất và chốt thử nghiệm 50 khách hàng.'},
    {'start_seg': 7, 'end_seg': 8, 'topic': 'Phân công', 'summary': 'Báo giá và đội hỗ trợ.'},
    {'start_seg': 9, 'end_seg': 10, 'topic': 'Dự báo doanh thu', 'summary': 'Tranh luận về khả năng tăng gấp đôi.'},
  ],
};

Future<void> seed() async {
  if (docs.existsSync()) docs.deleteSync(recursive: true);
  docs.createSync(recursive: true);
  final s = segs();
  final now = DateTime(2026, 12, 6, 10, 30);
  final main = Meeting(
    id: 'm1',
    title: 'Kế hoạch ra mắt MeetNote tại Nhật',
    createdAt: now,
    audioFile: 'audio.m4a',
    durationSec: 2712,
    status: MeetingStatus.done,
    segments: s,
    speakerNames: {'A': 'Anh Minh', 'B': 'Tanaka', 'C': 'Lan'},
    analysis: verifyAnalysis(analysis(), s),
    sttProvider: 'gemini',
    llmProvider: 'gemini',
    analysisMode: 'deep',
  );
  final others = [
    Meeting(
      id: 'm2',
      title: '週次定例 – Tiến độ dự án Osaka',
      createdAt: now.subtract(const Duration(days: 1, hours: 3)),
      audioFile: 'audio.m4a',
      durationSec: 1834,
      status: MeetingStatus.done,
      segments: s.take(3).toList(),
      analysis: {'title': 'x', 'summary': 'Tiến độ đúng kế hoạch.'},
    ),
    Meeting(
      id: 'm3',
      title: 'Phỏng vấn ứng viên kỹ sư Flutter',
      createdAt: now.subtract(const Duration(days: 2, hours: 5)),
      audioFile: 'audio.m4a',
      durationSec: 2410,
      status: MeetingStatus.recorded,
    ),
    Meeting(
      id: 'm4',
      title: 'Họp với đối tác Kyoto về báo giá',
      createdAt: now.subtract(const Duration(days: 4)),
      audioFile: 'audio.m4a',
      durationSec: 3925,
      status: MeetingStatus.done,
      segments: s.take(2).toList(),
      analysis: {'title': 'x', 'summary': 'Thống nhất giá.'},
    ),
    Meeting(
      id: 'm5',
      title: 'Brainstorm tính năng mới',
      createdAt: now.subtract(const Duration(days: 6)),
      audioFile: 'audio.m4a',
      durationSec: 1290,
      status: MeetingStatus.done,
      segments: s.take(2).toList(),
      analysis: {'title': 'x', 'summary': 'Nhiều ý tưởng.'},
    ),
  ];
  for (final m in [main, ...others]) {
    await MeetingStore.instance.save(m);
  }
  final ps = ProjectStore.instance;
  ps.dirOverride = docs;
  await ps.load(force: true);
  final jp = await ps.create('Thị trường Nhật');
  final launch = await ps.create('Ra mắt MeetNote', parentId: jp!.id);
  final osaka = await ps.create('Thử nghiệm Osaka', parentId: launch!.id);
  await ps.create('Đối tác Kyoto', parentId: jp.id);
  final hr = await ps.create('Tuyển dụng');
  await ps.create('Nội bộ');
  await ps.assign(['m1'], launch.id);
  await ps.assign(['m2'], osaka!.id);
  await ps.assign(['m3'], hr!.id);
}

void mockChannels({bool keys = false}) {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => docs.path,
  );
  m.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async {
      if (call.method == 'read') {
        final k = (call.arguments as Map)['key'] as String;
        if (k == 'key_gemini') return 'AIzaSy-demo';
        return keys ? 'demo-key' : null;
      }
      if (call.method == 'readAll') return <String, String>{};
      return call.method.startsWith('is') ? true : null;
    },
  );
  m.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => <String, dynamic>{},
  );
  for (final ch in const [
    'flutter_foreground_task/methods',
    'dev.fluttercommunity.plus/connectivity',
  ]) {
    m.setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
  }
}

Future<void> setup(WidgetTester tester, Map<String, Object> prefs,
    {bool keys = false}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  SharedPreferences.setMockInitialValues({
    'uiLang': 'vi',
    'meetingLang': 'auto',
    'outputLang': 'vi',
    ...prefs,
  });
  mockChannels(keys: keys);
  tester.view.physicalSize = const Size(1236, 2673);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    await loadFonts();
    await Settings.instance.load();
    await Usage.instance.load();
    await seed();
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> shot(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('shots/$name.png'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home + drawer', (tester) async {
    await setup(tester, {'plan': 'free'});
    await tester.pumpWidget(app(const HomeScreen()));
    await settle(tester);
    await shot('01-man-hinh-chinh');
    await tester.tap(find.byIcon(Icons.menu).first);
    await settle(tester);
    await shot('02-menu-du-an');
  });

  testWidgets('meeting tabs', (tester) async {
    await setup(tester, {'plan': 'free'});
    await tester.pumpWidget(app(const MeetingScreen(meetingId: 'm1')));
    await settle(tester);
    await shot('03-bao-cao-tom-tat');
    final tabs = find.byType(Tab);
    for (var i = 1; i < 4; i++) {
      await tester.tap(tabs.at(i));
      await settle(tester);
      await shot('0${3 + i}-bao-cao-tab$i');
    }
  });

  for (final plan in ['free', 'paid']) {
    testWidgets('settings $plan', (tester) async {
      await setup(tester, {
        'plan': plan,
        'monthlyBudget': 10.0,
        'dailyMeetings': 5,
      }, keys: plan == 'paid');
      await tester.runAsync(() async {
        final u = Usage.instance;
        if (plan == 'paid') {
          await u.record('assemblyai', audioSec: 5400);
          await u.record('claude', model: 'claude-sonnet-5-5', inTok: 180000, outTok: 12000);
        } else {
          for (var i = 0; i < 7; i++) {
            await u.record('gemini', model: 'gemini-3.8-flash', inTok: 30000, outTok: 3000);
          }
        }
      });
      await tester.pumpWidget(app(const SettingsScreen()));
      await settle(tester);
      await shot('settings-$plan-1');
      final list = find.byType(Scrollable).first;
      for (var page = 2; page <= 4; page++) {
        await tester.drag(list, const Offset(0, -700));
        await settle(tester);
        await shot('settings-$plan-$page');
      }
    });
  }
}
