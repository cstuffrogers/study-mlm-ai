// D239：薄弱点专练（学习分析页「练一组薄弱点」）。
//
// 盘点时的第二个空洞：分析页把短板算得很清楚（能力雷达 + 最弱维度 + 阻塞章节），
// 但**没有一个「去练」的落点** —— 用户看完只知道「我辩证法弱」，仍要自己找章节。
//
// 这里锁四件事：
//  1. 专练卷只出**薄弱知识点**对应的题（拿 `weak_points` 的 node_id 对上题库 node_id）；
//  2. 出的题全在**同一章**（章节级开卷接口决定），且不超过 3 题；
//  3. 选章规则：能练的薄弱题最多的那一章（并列取最薄弱的一章）；
//  4. 没有可练的题时返回 null（界面提示，绝不开空卷）；同一状态两次调用结果一致。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_insight.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/local_quiz.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/analytics_dashboard.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = 'route_A';

  Future<void> reset() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
    LocalDb.routeId = route;
  }

  group('专练出题', () {
    setUp(reset);

    test('只出薄弱知识点的题，全在同一章，最多 3 题', () async {
      final plan = await LocalQuiz.weakPracticePlan(route);
      expect(plan, isNotNull, reason: '全新状态所有知识点都算未掌握，一定有可练的');
      final p = plan!;
      expect(p.itemIds, isNotEmpty);
      expect(p.itemIds.length, lessThanOrEqualTo(3));
      expect(p.nodeNames.length, p.itemIds.length);
      expect(p.sectionTitle, isNotEmpty);

      final weakNodes = LocalInsight.profile(route)['weak_points'] as List;
      final weakNodeIds = weakNodes.map((e) => '${(e as Map)['node_id']}').toSet();
      final sectionItems = OfflineContent.quizItems(p.sectionId);
      for (final id in p.itemIds) {
        final it = sectionItems.firstWhere((e) => '${e['id']}' == id);
        expect(weakNodeIds.contains('${it['node_id']}'), isTrue,
            reason: '专练只能出薄弱知识点的题（$id 的 node 不在 weak_points 里）');
      }
    });

    test('选章规则：能练的薄弱题最多的那一章', () async {
      final plan = await LocalQuiz.weakPracticePlan(route);
      expect(plan, isNotNull);
      // 与实现同口径：只扫前 30 个薄弱点（全站未学时薄弱点会有上百个）
      final weak = (LocalInsight.profile(route)['weak_points'] as List)
          .take(30)
          .map((e) => e as Map)
          .toList();
      final counts = <String, int>{};
      for (final w in weak) {
        final sec = '${w['section_id'] ?? ''}';
        final node = '${w['node_id'] ?? ''}';
        if (sec.isEmpty || node.isEmpty) continue;
        if (!OfflineContent.quizItems(sec).any((it) => '${it['node_id']}' == node)) {
          continue;
        }
        counts[sec] = (counts[sec] ?? 0) + 1;
      }
      final best = counts.values.fold<int>(0, (a, b) => a > b ? a : b);
      expect(counts[plan!.sectionId], best);
    });

    test('同一状态两次调用结果一致（布局/挑题不随机）', () async {
      final a = await LocalQuiz.weakPracticePlan(route);
      final b = await LocalQuiz.weakPracticePlan(route);
      expect(a!.sectionId, b!.sectionId);
      expect(a.itemIds, b.itemIds);
    });

    test('没有薄弱点时返回 null，不硬凑', () async {
      // 把所有知识点都标成已掌握：`weak_points` 会空
      for (final n in OfflineContent.allNodes) {
        await LocalMastery.upsert(route, '${n['id']}', {
          'accuracy': 1.0,
          'difficulty_fit': 1.0,
          'stability': 1.0,
          'dialogue': 1.0,
          'feynman': 1.0,
        }, 'quiz');
      }
      expect((LocalInsight.profile(route)['weak_points'] as List), isEmpty);
      expect(await LocalQuiz.weakPracticePlan(route), isNull);
    });
  });

  group('入口', () {
    setUp(reset);

    testWidgets('学习分析页「能力短板」区块有专练按钮', (tester) async {
      tester.view.physicalSize = const Size(430, 2600) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChatService()),
          ChangeNotifierProvider(create: (_) => SyncController()),
        ],
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const AnalyticsDashboardScreen(routeId: route),
        ),
      ));
      // 勋章/动机类动画常驻，pumpAndSettle 会挂住：只推进定长时间
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.text('练一组薄弱点'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
