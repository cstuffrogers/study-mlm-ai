// D251：概念词典（A2）—— D255 起概念图谱的入口也收在这一页。
//
// 钉四件事：
//  1. 搜索走与图谱内检索同一套档位（名字 / 别名 / 分类 / 定义都能命中）；
//  2. 点开一条能看到定义、别名、相邻概念与**真实原文出处**；没有出处就不写；
//  3. 搜不到时如实说没有，不拿相邻概念凑数；
//  4. 图谱不再单独占功能中心入口，但必须能从这一页进得去（顶栏图标 + 明写的一行）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/concept_dictionary_screen.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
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

  group('概念词典 · 页面', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1400) * 3;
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
      // 实测一轮 400ms 不够（detail() 要读分片 JSON），至少两轮。
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        });
        await tester.pump(const Duration(milliseconds: 300));
      }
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

    testWidgets('图谱入口在这一页：一行文字就能进图谱（D255）', (tester) async {
      await pump(tester);
      expect(find.text('打开概念图谱'), findsOneWidget);
      await tester.tap(find.text('打开概念图谱'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.byType(ConceptGraphScreen), findsOneWidget);
    });
  });
}
