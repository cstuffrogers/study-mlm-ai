// D237：今日复习页（把已经算好的到期队列做成功能入口）。
//
// 钉住四件事：
//  1. 空态：没有掌握记录 → 队列空 → 页面写「今天没有到期的复习」（不是「你还没学」）；
//  2. 页面顺序**等于** `LocalMastery.dueReviews()` 的顺序（不许在 UI 层二次排序，
//     否则与「学习分析」里的风险排序会不一致）；
//  3. 装修正「记得」按钮走的同一条链路真的生效：`review_count` +1、`next_review_at` 后移、
//     队列里少一条；
//  4. 功能中心有「今日复习」入口（页面不是藏在代码里没人能进）。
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
      expect(find.text('刷新队列'), findsWidgets);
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

    testWidgets('首页有到期复习时显示「去复习」入口条', (tester) async {
      await seedStale('kn_practice', score: 0.5);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(theme: AppTheme.build(), home: const HomeScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('到期复习'), findsOneWidget);
      expect(find.text('去复习'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('功能中心有「今日复习」入口', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ToolsScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('今日复习'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
