// D261：章节导读「本章知识点」每行右侧的「图谱」按钮。
//
// 用户实报：读到某章的知识点时想看看这个概念在图谱里长什么样，得自己退回功能
// 中心 → 概念词典 → 图谱，再在 59 个节点里找一遍。
//
// 难点在映射：图谱是 59 个核心概念，章节知识点是 112 条教学点，标题多是
// 「哲学唯物主义三项特征」这种概括语，两边不是一一对应。所以只按**字面**从硬
// 到软对（同名 > 原文别名 > 名字里含唯一概念名），命中多个就返回多个交给用户
// 自己选，一条都对不上就干脆不给按钮 —— 不给「点了去全图」的假入口，也不按
// 同现匹配硬凑（P1-7）：实测「社会关系总和」与「直观」共用同一段原文，按
// source_chunk_id 猜会跳到错的概念。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/chapter_guide_screen.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await LocalConcepts.ensure();
  });

  group('知识点 → 概念：只按字面对', () {
    test('同名最硬：实践 → 实践', () {
      final hits = LocalConcepts.nodeConcepts('实践');
      expect(hits, hasLength(1));
      expect(hits.first['name'], '实践');
      expect(hits.first['how'], 'name');
    });

    test('原文别名也算：社会关系的总和 → 人的本质', () {
      final hits = LocalConcepts.nodeConcepts('社会关系的总和');
      expect(hits.map((h) => h['name']).toList(), ['人的本质']);
      expect(hits.first['how'], 'alias');
    });

    test('名字里含唯一概念名：实践观点 → 实践', () {
      final hits = LocalConcepts.nodeConcepts('实践观点');
      expect(hits.map((h) => h['name']).toList(), ['实践']);
      expect(hits.first['how'], 'contains');
    });

    test('取最长标记：「主要矛盾与矛盾的主要方面」不退回「矛盾」', () {
      final hits = LocalConcepts.nodeConcepts('主要矛盾与矛盾的主要方面');
      expect(hits.map((h) => h['name']).toList(), ['矛盾的主要方面']);
    });

    test('并列多个概念时全都返回，交给用户选', () {
      final hits = LocalConcepts.nodeConcepts('物质与意识');
      expect(hits.map((h) => h['name']).toSet(), {'物质', '意识'});
    });

    // D269 起《提纲》6 个真范畴都进了图谱，「世俗基础」能对上了；
    // 换一条仍然对不上的命题式考点（这是设计：口号式考点不做成词条）。
    test('一条都对不上就返回空（革命不是请客吃饭）', () {
      expect(LocalConcepts.nodeConcepts('革命不是请客吃饭'), isEmpty);
    });

    test('返回的每个概念都真的在图谱里（不造概念）', () {
      for (final name in ['实践', '人的本质', '实践观点', '主要矛盾与矛盾的主要方面']) {
        final hits = LocalConcepts.nodeConcepts(name);
        expect(hits, isNotEmpty, reason: '$name 应当能对上概念');
        for (final h in hits) {
          final real = LocalConcepts.byName('${h['name']}');
          expect(real, isNotNull, reason: '${h['name']} 必须真实存在于图谱');
          expect('${h['id']}', '${real!['id']}');
        }
      }
    });

    test('概览：112 条知识点里能对上概念的占多数，且对不上的不留空概念', () {
      var mapped = 0;
      for (final n in OfflineContent.allNodes) {
        final hits = LocalConcepts.nodeConcepts('${n['name'] ?? ''}');
        if (hits.isNotEmpty) mapped++;
      }
      // 实测 87 / 112（D269 补了《提纲》6 个真范畴与 6 组别名）；写死下界防回退（别名表被删/contains 逻辑被改成同现匹配
      // 都会让这个数字掉下来）。
      expect(mapped, greaterThanOrEqualTo(84));
      expect(mapped, lessThanOrEqualTo(OfflineContent.allNodes.length));
    });
  });

  group('章节导读里的「图谱」按钮', () {
    testWidgets('点知识点右侧的图谱按钮，跳到概念图谱并定位到那个概念', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      LocalDb.resetAll();
      LocalDb.routeId = 'route_A';

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(),
            home: const ChapterGuideScreen(
              routeId: 'route_A',
              sectionId: 'sec_A_02',
              sectionTitle: '马克思本人登场：实践与新唯物主义',
            ),
          ),
        ),
      );
      // 导读要读离线资产（真实 IO），不能 pumpAndSettle（页内有常驻动效）。
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 400));
      }

      // 滚到「本章知识点」——ListView 懒构建，不滚下去这些行还没建出来。
      await tester.scrollUntilVisible(
        find.text('本章知识点（掌握度判定依据）'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 300));

      final btn = find.byTooltip('在概念图谱里定位「实践」');
      // 「实践」和「革命的实践」两个知识点都对到同一个概念，按钮自然不止一个。
      expect(btn, findsWidgets, reason: '「实践」是知识点，也是图谱概念，必须有按钮');

      await tester.ensureVisible(btn.first);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(btn.first);
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 400));
      }

      expect(find.byType(ConceptGraphScreen), findsOneWidget);
      // 不是「打开全图」：定位条会写明落在哪个概念上（图上的字是画上去的，
      // 不是 Text 控件，所以只能断言定位条）。
      expect(find.text('已定位到「实践」'), findsOneWidget);
    });

    testWidgets('一个知识点对上多个概念时，先让用户选再跳', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      LocalDb.resetAll();
      LocalDb.routeId = 'route_A';

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(),
            home: const ChapterGuideScreen(
              routeId: 'route_A',
              sectionId: 'sec_A_00',
              sectionTitle: '建坐标系：什么是哲学',
            ),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.scrollUntilVisible(
        find.text('本章知识点（掌握度判定依据）'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 300));

      // sec_A_00 里能对上多个概念的知识点不止一个（「唯物论与唯心论两大阵营」也是
      // 两个概念），所以按行定位：只取「物质与意识」这一行尾的图谱按钮。
      final row = find
          .ancestor(of: find.text('物质与意识'), matching: find.byType(Row))
          .first;
      final btn = find.descendant(
        of: row,
        matching: find.byTooltip('在概念图谱里定位（图谱里有 2 个相关概念，可自选）'),
      );
      expect(btn, findsOneWidget, reason: '「物质与意识」两个概念都是图谱节点');
      await tester.ensureVisible(btn);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(btn);
      // 弹层入场动画要两帧才走起来（第一帧只是插入路由）。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // 不替用户猜：弹一张小表让他选
      expect(find.text('「物质与意识」在图谱里对应多个概念，选一个看'), findsOneWidget);
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      final pick = find.descendant(of: sheet, matching: find.text('意识'));
      expect(pick, findsOneWidget);

      await tester.tap(pick);
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.byType(ConceptGraphScreen), findsOneWidget);
      expect(find.text('已定位到「意识」'), findsOneWidget);
    });
  });
}
