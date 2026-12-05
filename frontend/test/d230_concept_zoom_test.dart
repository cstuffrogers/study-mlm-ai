// D230：概念图谱能放大看（用户实报：知识点叠在一起，标签糊成一片）。
//
// 做法：整张画布交给 InteractiveViewer（双指缩放 + 平移），右下角另给
// 放大 / 缩小 / 适应屏幕三个按钮；标签改为「按重要度依次放，放不下的
// 这一档先不画」——节点照旧全画，点节点仍可看详情。
//
// 这里验页面的可视口径：按钮在、点了缩放确实变化、能一键回到适应屏幕，
// 以及图仍然渲染得出来（无异常）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    await LocalConcepts.ensure();
  });

  Future<void> pumpGraph(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 780) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.build(), home: const ConceptGraphScreen()),
    );
    // 不能用 pumpAndSettle：页面里常有常驻动画
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('图谱可缩放：放大后出现百分比，适应屏幕后回到原样', (tester) async {
    await pumpGraph(tester);

    // 画布交给 InteractiveViewer，才谈得上双指放大
    expect(find.byType(InteractiveViewer), findsOneWidget);
    // 一开始就是适应屏幕：不显示百分比
    expect(find.textContaining('%'), findsNothing);

    await tester.tap(find.byTooltip('放大'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('130%'), findsOneWidget);

    await tester.tap(find.byTooltip('放大'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('169%'), findsOneWidget);

    // 缩小回不去时至少不报错，且回到 100% 以下也有百分比可读
    await tester.tap(find.byTooltip('缩小'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('130%'), findsOneWidget);

    await tester.tap(find.byTooltip('适应屏幕'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('放大到上限就不再继续涨（不失控）', (tester) async {
    await pumpGraph(tester);
    for (var i = 0; i < 8; i++) {
      await tester.tap(find.byTooltip('放大'));
      await tester.pump(const Duration(milliseconds: 120));
    }
    // maxScale = 3.0
    expect(find.text('300%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('换筛选等于换了一张图，缩放自动复位', (tester) async {
    await pumpGraph(tester);
    await tester.tap(find.byTooltip('放大'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('130%'), findsOneWidget);

    // 切到某个类别：旧图的缩放/位移没有意义，应回到适应屏幕
    await tester.tap(find.text('唯物论'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
