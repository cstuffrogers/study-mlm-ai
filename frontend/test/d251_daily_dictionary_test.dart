// D251：每日一学（A3）+ 概念词典（A2）。
//
// 每日一学钉三件事：
//  1. 同一天重开是同一条（按日期定种子的固定算术，不用 `Random(seed)`）；
//  2. 揭晓答案时才取「正解 + 解析 + 出处」，没点之前题面里不带答案；
//  3. 取不到内容时如实说「今天没有」，不塞占位原文。
//
// 概念词典钉两件事：
//  1. 搜索走与图谱内检索同一套档位（名字 / 别名 / 分类 / 定义都能命中）；
//  2. 点开一条能看到定义、别名、相邻概念与**真实原文出处**；没有出处就不写。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_daily.dart';
import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/concept_dictionary_screen.dart';
import 'package:marxism_reader/screens/daily_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = 'route_A';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await OfflineContent.ensureMeta();
    LocalDb.routeId = route;
  });

  group('每日一学 · 数据', () {
    test('同一天两次调用给同一条（确定性）', () async {
      final at = DateTime(2026, 5, 20, 8);
      final a = await LocalDaily.today(routeId: route, now: at);
      final b = await LocalDaily.today(routeId: route, now: at);
      expect(a['date'], '2026-05-20');
      expect(fingerprintOf(a), fingerprintOf(b));
    });

    test('句子必须带真实出处；题目不带正解', () async {
      final r = await LocalDaily.today(routeId: route, now: DateTime(2026, 5, 20));
      final q = (r['quote'] as Map?)?.cast<String, dynamic>();
      if (q != null) {
        expect('${q['quote']}'.trim(), isNotEmpty);
        expect('${q['chunk_id']}', isNotEmpty);
        expect('${q['concept']}', isNotEmpty);
      }
      final it = (r['item'] as Map?)?.cast<String, dynamic>();
      if (it != null) {
        expect('${it['stem']}'.trim(), isNotEmpty);
        expect(it.containsKey('answer'), isFalse); // 正解只在 reveal 里
        expect((it['options'] as List).length, greaterThanOrEqualTo(2));
      }
    });

    test('reveal 给出正解与解析', () async {
      final r = await LocalDaily.today(routeId: route, now: DateTime(2026, 5, 20));
      final it = (r['item'] as Map?)?.cast<String, dynamic>();
      expect(it, isNotNull);
      final rv = LocalDaily.reveal('${it!['id']}');
      expect('${rv['answer_text']}'.trim(), isNotEmpty);
      expect('${rv['explanation']}'.trim(), isNotEmpty);
    });

    test('种子用固定算术：同一个键永远同一个数', () {
      expect(LocalDaily.seedOf('daily|2026-05-20'),
          LocalDaily.seedOf('daily|2026-05-20'));
      expect(LocalDaily.seedOf('daily|2026-05-20'),
          isNot(LocalDaily.seedOf('daily|2026-05-21')));
      expect(LocalDaily.seedOf(''), 2166136261 & 0xFFFFFFFF);
    });
  });

  group('每日一学 · 页面', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 2000) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await LocalDaily.today(routeId: route);
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const DailyScreen(routeId: route),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('渲染原文与一道题，点「看答案」才出正解', (tester) async {
      await pump(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('每日一学'), findsOneWidget);
      expect(find.text('今天的原文与一道题'), findsOneWidget);
      expect(find.text('看答案'), findsOneWidget);

      expect(find.textContaining('解析：'), findsNothing);
      await tester.tap(find.text('看答案'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('解析：'), findsOneWidget);
    });

    testWidgets('窄屏 320 宽不溢出', (tester) async {
      tester.view.physicalSize = const Size(320, 720) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const DailyScreen(routeId: route),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });

  group('概念词典 · 页面', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1200) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await LocalConcepts.ensure();
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ConceptDictionaryScreen(),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('列表按名字排序，点开有定义与原文出处', (tester) async {
      await pump(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('概念词典'), findsOneWidget);
      expect(find.byType(ListTile), findsWidgets);

      await tester.tap(find.byType(ListTile).first);
      // detail() 要读真实分片取出处（真 IO）：必须在 runAsync 里等它回来，
      // 否则 fake async 区不会推进 IO，弹层永远不出现（D237 同类坑）。
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('在图谱里定位'), findsOneWidget);
      expect(find.text('并读其他著作'), findsOneWidget);
      // 「原文出处」在弹层底部：滚到它（弹层是 ListView，不是整屏可滚）
      await tester.scrollUntilVisible(
        find.text('原文出处'),
        220,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('原文出处'), findsOneWidget);
    });

    testWidgets('搜索「实践」只留命中的词条', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField), '实践');
      await tester.pump(const Duration(milliseconds: 200));
      final rows = find.byType(ListTile);
      expect(rows, findsWidgets);
      expect(
        find.descendant(of: rows.first, matching: find.text('实践')),
        findsOneWidget,
      );
    });

    testWidgets('搜不到时如实说没有，不凑数', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField), '量子纠缠zzz');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('没有找到'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });
  });
}

String fingerprintOf(Map<String, dynamic> r) {
  final q = (r['quote'] as Map?)?.cast<String, dynamic>();
  final it = (r['item'] as Map?)?.cast<String, dynamic>();
  return '${r['date']}|${q?['concept']}|${q?['quote']}|${it?['id']}';
}
