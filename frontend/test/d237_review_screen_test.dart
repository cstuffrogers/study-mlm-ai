// D237 建页，D255 收敛：「今日」= 今天该做的三件事放一页。
//
// 为什么收敛（用户实报「今日复习 / 每日一学 / 抗遗忘 功能重复」）：
// 同一份到期队列以前在五个地方各显一遍，其中首页条与路线图复习卡跟本页语义
// 完全一样、只是样式不同；再加上「每日一学」这类同样按「今天」起的入口，看着
// 就像三个功能。现在：队列的渲染只剩这一页（直接嵌 `ReviewCard`），首页与路线图
// 只留一行汇总；「每日一学」「记忆抽认卡」下线；「概念图谱」并入概念词典。
//
// 本文件钉住：
//  1. 空态：没有掌握记录 → 队列空 → 写「今天没有到期的复习」（不是「你还没学」）；
//  2. 页面顺序**等于** `LocalMastery.dueReviews()` 的顺序（UI 层不许二次排序）；
//  3. 一页看全三件事：SRS 到期 / 错题重练（题目级）/ 计划待打卡 —— 但三者不混池；
//  4. 装修正「记得」走的同一条链路真的生效（`review_count` +1、下次复习后移）；
//  5. 入口收敛：功能中心有「今日」、首页只有**一条**汇总、没有旧的四字入口。
//
// 两条实测踩到的坑，写在这里免得下次重踩：
//  · 资源加载与播种必须在 `setUp`（真实异步区）里做。测试体跑在 fake async 区，
//    直接 await `rootBundle` 的 IO future 不会自己推进，实测挂到 10 分钟超时。
//  · 「点按钮」不要在 widget 测试里跨用例做写入：`LocalDb.flushKey` 是真实异步落盘，
//    上一个用例残留的 flush 会在下一个用例 resetAll 之后重新落盘旧内存，
//    把新播种的数据覆盖掉（表现：第二个用例里队列是空的）。
//    所以**写回逻辑用普通 `test()` 验**，widget 测试只做「渲染 + 顺序 + 入口」。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/local_plans.dart';
import 'package:marxism_reader/offline/local_retry_queue.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/home_screen.dart';
import 'package:marxism_reader/screens/review_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/screens/tools_screen.dart';
import 'package:marxism_reader/services/review_service_api.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = 'route_A';

  Future<void> ensureMeta() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await OfflineContent.ensureMeta();
    LocalDb.routeId = route;
  }

  /// 播种「很久以前复习过」的记录：`last_reviewed_at` 推远 60 天 → 必然到期。
  Future<void> seedStale(String nodeId, {double score = 0.6}) async {
    final rec = await LocalMastery.upsert(
        route, nodeId, {'accuracy': 0.9, 'stability': 0.2}, 'quiz');
    LocalDb.putMastery(route, nodeId, {
      ...rec,
      'score': score,
      'last_reviewed_at': DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 60))
          .toIso8601String(),
      'next_review_at': DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 30))
          .toIso8601String(),
    });
  }

  Future<void> pumpReview(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const ReviewScreen(routeId: route),
    ));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('空态', () {
    setUp(ensureMeta);

    testWidgets('无掌握记录：文案是「今天没有到期的复习」', (tester) async {
      expect(LocalMastery.dueReviews(route), isEmpty);
      await pumpReview(tester);

      expect(find.text('今天没有到期的复习'), findsWidgets);
      expect(find.textContaining('待复习'), findsNothing);
      expect(find.text('今天没有非做不可的事'), findsOneWidget);
      expect(find.text('刷新队列'), findsWidgets);
      expect(find.byTooltip('刷新队列'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('队列顺序', () {
    late List<String> expected;
    setUp(() async {
      await ensureMeta();
      final nodes =
          OfflineContent.allNodes.take(4).map((n) => '${n['id']}').toList();
      for (final id in nodes) {
        await seedStale(id, score: 0.5);
      }
      expected =
          LocalMastery.dueReviews(route).map((e) => '${e['name']}').toList();
    });

    testWidgets('页面纵向顺序必须等于 dueReviews() 的顺序', (tester) async {
      // ListView 只构建可见项：默认 800x600 会漏掉靠后的卡片，先把画布拉高。
      tester.view.physicalSize = const Size(420, 1800) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      expect(expected.length, 4);

      await pumpReview(tester);
      expect(find.textContaining('待复习 4 个知识点'), findsOneWidget);

      double? lastY;
      for (final name in expected) {
        final f = find.text(name);
        expect(f, findsOneWidget, reason: '队列里的「$name」应当出现在页面上');
        final y = tester.getTopLeft(f).dy;
        if (lastY != null) {
          expect(y, greaterThan(lastY), reason: '顺序必须与 dueReviews() 一致');
        }
        lastY = y;
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('三件事同一页，但各说各的（D255）', (tester) async {
      tester.view.physicalSize = const Size(420, 1800) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      // 错题队列挂一道到期的题（题目级，不进 SRS 队列）
      await LocalRetryQueue.add('q_1', sectionId: 'sec_A_01', deferDays: 0);
      // 计划：还没打卡 → 「计划待打卡」
      await LocalPlans.ensure();
      final made = await LocalPlans.createCustom(
        sectionIds: OfflineContent.allSections
            .take(5)
            .map((s) => '${s['id']}')
            .toList(),
        title: '每周五章',
        routeId: route,
      );
      expect(made['error'], isNull);

      await pumpReview(tester);
      expect(find.textContaining('待复习 4 个知识点'), findsOneWidget);
      expect(find.text('错题重练 1 道'), findsOneWidget);
      expect(find.textContaining('计划待打卡'), findsWidgets);
      expect(find.text('去错题本重练'), findsOneWidget);
      expect(find.text('去打卡'), findsOneWidget);
      // 错题不进 SRS 队列：到期条目仍是 4
      expect(LocalMastery.dueReviews(route).length, 4);
      expect(tester.takeException(), isNull);
    });
  });

  group('复习回写（同按钮走的链路）', () {
    const nodeId = 'kn_practice';

    test('点「记得」→ review_count +1、下次复习时间后移、队列少一条', () async {
      await ensureMeta();
      await seedStale(nodeId, score: 0.5);
      final before = LocalMastery.record(route, nodeId);
      final beforeCount = (before['review_count'] as num).toInt();
      final beforeNext = '${before['next_review_at'] ?? ''}';
      expect(LocalMastery.dueReviews(route).length, 1);

      // 页面点「记得」发的就是这一条（correct_ratio = 1.0）
      final r = await ReviewApi().submit(nodeId: nodeId, correctRatio: 1.0);
      expect(r['applied'], isTrue);
      expect(r['review_count_delta'], 1);

      final after = LocalMastery.record(route, nodeId);
      expect((after['review_count'] as num).toInt(), beforeCount + 1);
      final afterNext = '${after['next_review_at'] ?? ''}';
      expect(afterNext, isNotEmpty);
      expect(DateTime.parse(afterNext).isAfter(DateTime.parse(beforeNext)), isTrue,
          reason: '「记得」必须把下次复习时间往后推');
      expect(LocalMastery.dueReviews(route), isEmpty);
    });

    test('点「想不起来」→ 也记账，但稳定度不会像「记得」那样涨', () async {
      await ensureMeta();
      await seedStale(nodeId, score: 0.5);
      final beforeCount =
          (LocalMastery.record(route, nodeId)['review_count'] as num).toInt();

      final r = await ReviewApi().submit(nodeId: nodeId, correctRatio: 0.2);
      expect(r['applied'], isTrue);
      final after = LocalMastery.record(route, nodeId);
      expect((after['review_count'] as num).toInt(), beforeCount + 1);
      expect((after['score'] as num).toDouble(), greaterThan(0),
          reason: '复习不能把掌握度清零');
      // 忘记 = 稳定性下降：不该比「记得」的 0.35 还高
      final basis = (after['basis'] as Map).cast<String, dynamic>();
      expect((basis['stability'] as num).toDouble(), lessThan(0.35));
    });

    test('没有掌握记录的知识点不凭空建档（回写返回 applied=false）', () async {
      await ensureMeta();
      final r = await ReviewApi().submit(nodeId: nodeId, correctRatio: 1.0);
      expect(r['applied'], isFalse);
      expect('${r['reason'] ?? ''}', isNotEmpty);
      expect(LocalMastery.record(route, nodeId)['review_count'], 0);
    });
  });

  group('入口', () {
    setUp(ensureMeta);

    Future<void> pumpHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1600) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(theme: AppTheme.build(), home: const HomeScreen()),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('首页只有一条汇总，不再各开一个门（D255）', (tester) async {
      await seedStale('kn_practice', score: 0.5);
      await pumpHome(tester);

      expect(find.textContaining('今日 ·'), findsOneWidget);
      expect(find.text('去看看'), findsOneWidget);
      // 老的「去复习 / 去打卡 / 每日一学」三条各开一个门已经收掉
      expect(find.text('去复习'), findsNothing);
      expect(find.text('去打卡'), findsNothing);
      expect(find.text('每日一学'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有待办时今日条仍在，如实写「今天没有待办」', (tester) async {
      // D257：以前只有有到期项才冒出这一条，新用户和当天做完的人都找不到今日页。
      // 现在常驻，没有待办就如实写一句。
      await pumpHome(tester);
      expect(find.text('今日 · 今天没有待办'), findsOneWidget);
      expect(find.text('去看看'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('功能中心：有「今日」，没有每日一学 / 记忆抽认卡 / 概念图谱',
        (tester) async {
      // 功能中心条目变多后 ListView 只构建视口内条目 → 视口要够高。
      tester.view.physicalSize = const Size(400, 2600) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ToolsScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('今日'), findsOneWidget);
      expect(find.text('每日一学'), findsNothing);
      expect(find.text('记忆抽认卡'), findsNothing);
      expect(find.text('概念图谱'), findsNothing);
      // 图谱并入词典：词条描述里写明还能看图里的关系
      expect(find.text('概念词典'), findsOneWidget);
      expect(find.textContaining('也能看图里的关系'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
