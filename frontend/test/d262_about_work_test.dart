// D262 / B2：阅读器「关于这本书」——写作年代 + 同期在写什么 + 同期发生了什么。
//
// 口径红线（research.md D8）：年代一律如实，不推定、不四舍五入。
// 「同期」只能落在**内容层已有的年代带**里，不许自己凑「前后五年」——
// 那等于替用户推定年份。年代待考的著作没有同期可说，界面如实说没有。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_timeline.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUpAll(() async {
    await LocalTimeline.ensure();
    await OfflineContent.ensureMeta();
  });

  group('同期在写什么', () {
    test('同期著作都在同一段年代带里，且不含自己、不含年代待考的', () {
      var checked = 0;
      for (final w in OfflineContent.timelineWorks) {
        final name = '${w['work'] ?? ''}';
        if (name.isEmpty) continue;
        final peers = LocalTimeline.contemporariesOfWork(name, limit: 5);
        if (peers.isEmpty) continue;
        checked++;
        for (final p in peers) {
          expect('${p['era_id']}', '${w['era_id']}',
              reason: '$name 的同期著作跑出了年代带');
          expect('${p['work']}', isNot(name), reason: '自己不能算自己的同期');
          expect('${p['precision']}', isNot('unknown'),
              reason: '年代待考的著作排不出同期，不许当同期刊出');
        }
      }
      expect(checked, greaterThan(50), reason: '多数著作应该有同期');
    });

    test('按年代距离由近到远取前 3 部', () {
      final peers = LocalTimeline.contemporariesOfWork('大众哲学');
      expect(peers.length, 3);
      expect('${peers.first['work']}', '论反对日本帝国主义的策略',
          reason: '同为 1935 年的最近');
      final self = OfflineContent.timelineWork('大众哲学')!;
      final base = (self['year_start'] as num).toInt();
      var last = -1;
      for (final p in peers) {
        final d = (((p['year_start'] as num).toInt()) - base).abs();
        expect(d, greaterThanOrEqualTo(last), reason: '距离必须单调不减');
        last = d;
      }
    });

    test('年代待考的著作没有同期、也没有年代带', () {
      final unknown = OfflineContent.timelineWorks.firstWhere(
        (w) => '${w['precision']}' == 'unknown',
      );
      final name = '${unknown['work']}';
      expect(LocalTimeline.yearLabelOf(name), '年代待考');
      expect(LocalTimeline.eraOfWork(name), isNull);
      expect(LocalTimeline.contemporariesOfWork(name), isEmpty);
    });

    test('未登记的著作不猜年代，也不编同期', () {
      expect(LocalTimeline.yearLabelOf('没有这本书'), '');
      expect(LocalTimeline.eraOfWork('没有这本书'), isNull);
      expect(LocalTimeline.contemporariesOfWork('没有这本书'), isEmpty);
      expect(LocalTimeline.contemporariesOfWork(''), isEmpty);
    });

    test('年代带能对上，标签非空', () {
      final era = LocalTimeline.eraOfWork('关于费尔巴哈的提纲')!;
      expect('${era['id']}', 'era_1840s');
      expect('${era['label']}', contains('1840'));
    });

    test('每次调用顺序一致（确定性）', () {
      final a = LocalTimeline.contemporariesOfWork('资本论（第一卷节选）');
      final b = LocalTimeline.contemporariesOfWork('资本论（第一卷节选）');
      expect([for (final x in a) '${x['work']}'], [for (final x in b) '${x['work']}']);
    });

    test('关联历史事件带年份且按年份升序', () {
      final rows = LocalTimeline.eventRowsOfWork('法兰西内战');
      expect(rows, isNotEmpty);
      var last = -1;
      for (final r in rows) {
        final y = (r['year'] as num?)?.toInt() ?? 0;
        expect(y, greaterThanOrEqualTo(last));
        last = y;
      }
    });
  });

  group('阅读器「关于这本书」', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await LocalDb.ensure();
      await OfflineContent.ensureChunksForWork('大众哲学');
    });

    Future<void> pumpReader(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 800) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(),
            home: const WorkReaderScreen(work: '大众哲学', title: '大众哲学'),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
      }
      await tester.pump();
    }

    String pageLabel(WidgetTester tester) {
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((s) => RegExp(r'^\d+/\d+$').hasMatch(s));
      return texts.isEmpty ? '' : texts.first;
    }

    testWidgets('点标题打开「关于这本书」：年代 + 同期 + 不改变分页', (tester) async {
      await pumpReader(tester);
      final before = pageLabel(tester);
      expect(before, isNotEmpty, reason: '底栏页码应在');

      expect(find.byIcon(Icons.info_outline), findsWidgets);
      await tester.tap(
        find.descendant(of: find.byType(AppBar), matching: find.text('大众哲学')),
      );
      // showModalBottomSheet 第一帧只把路由插进来，弹层本体还没上屏。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('写作年代：约 1935 年'), findsOneWidget);
      expect(find.textContaining('同期在写什么'), findsOneWidget);
      expect(find.textContaining('1927–1944'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('《论反对日本帝国主义的策略》'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('不做推定'), findsOneWidget);

      // 关掉弹层，阅读器自身的分页不能被这段信息改动过。
      Navigator.of(tester.element(find.text('写作年代：约 1935 年'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(pageLabel(tester), before, reason: '看一次年代不该触发重新分页');
    });

    testWidgets('年代待考的著作如实说没有同期', (tester) async {
      tester.view.physicalSize = const Size(390, 800) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(),
            home: const WorkReaderScreen(work: '思想起源论', title: '思想起源论'),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
      }
      await tester.tap(
        find.descendant(of: find.byType(AppBar), matching: find.text('思想起源论')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('年代待考'), findsWidgets);
      expect(find.textContaining('同期在写什么'), findsNothing,
          reason: '没有年代带就不该给出「同期」这块');
    });
  });
}
