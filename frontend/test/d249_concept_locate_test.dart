// D249：概念图谱的搜索按钮改成「在图里找概念」并定位到那个知识点。
//
// 以前这里的放大镜跳的是「全文搜索」页——在图谱里点搜索的人想知道「这个概念
// 在图上的哪」，跳到另一个页面再搜一遍等于没解决问题。现在：图内检索面板 →
// 选中一条 → 图自动放大并把这个点挪到视野中央、外面加一圈定位标记，
// 顶部还有一条「已定位到「X」」可以取消。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await LocalConcepts.ensure();
  });

  Future<void> pumpGraph(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 820) * 3;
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
          home: const ConceptGraphScreen(),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    }
    await tester.pump();
  }

  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.byTooltip('在图里找概念'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('图内检索：输入概念名能列出结果，点了就定位并提示', (tester) async {
    await pumpGraph(tester);
    await openSearch(tester);
    expect(find.text('在图里找概念'), findsOneWidget);
    expect(find.textContaining('会直接放大到它在图上的位置'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '矛盾');
    await tester.pump(const Duration(milliseconds: 300));

    // 名字里带「矛盾」的概念要出现在结果里（输入框里的文字不算）
    final tile = find.descendant(
      of: find.byType(ListTile),
      matching: find.text('矛盾'),
    );
    expect(tile, findsOneWidget);

    await tester.tap(tile);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // 顶部提示 + 已经放大到 160%（定位会顺手放大，不然一堆点里看不出是哪)
    expect(find.textContaining('已定位到「'), findsOneWidget);
    expect(find.text('160%'), findsOneWidget);

    // 取消定位后提示消失
    await tester.tap(find.byTooltip('取消定位'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('已定位到「'), findsNothing);
  });

  testWidgets('搜不到就明说，不拿别的概念凑数', (tester) async {
    await pumpGraph(tester);
    await openSearch(tester);
    await tester.enterText(find.byType(TextField), '量子力学');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('没有这一项'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('按原著用词也能找到：别名命中照样定位', (tester) async {
    await pumpGraph(tester);
    await openSearch(tester);
    // 「社会关系的总和」是「人的本质」的原文别名
    await tester.enterText(find.byType(TextField), '社会关系的总和');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(of: find.byType(ListTile), matching: find.text('人的本质')),
      findsOneWidget,
    );
    expect(find.textContaining('原文用词'), findsOneWidget);
  });

  testWidgets('搜索按钮不再跳到全文搜索页', (tester) async {
    await pumpGraph(tester);
    expect(find.byTooltip('查概念'), findsNothing);
    await openSearch(tester);
    // 面板就在图谱页上，页头标题还在（没有整页跳走）
    expect(find.text('概念图谱'), findsOneWidget);
    expect(find.text('在图里找概念'), findsOneWidget);
  });
}
