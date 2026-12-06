// D238：错题重练（同屏「重练这题 / 再练 N 道同类」）。
//
// 盘点时最刺眼的空洞之一：错题本能看答案、能删，但**不能重做**——
// 「这一步没做对，下一步题却做完了」是失效的反馈回路（与 D237 的到期队列同源）。
//
// 这里锁四件事：
//  1. `LocalQuiz.startRetry` 只出指定的题，不重新抽题（否则「重练这题」变成「换一卷」）；
//  2. 重练卷提交后照常写一条作答流水 → 错题本能看到「这次答对了」，掌握度也回升；
//  3. 题号在题库里找不到时抛 409（绝不开空卷）；
//  4. 错题本每行都有「重练这题」按钮，点进去的页面标题是「重练」而不是「测试」。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/services/api_client.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_quiz.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/test_history_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/quiz_service_api.dart';
import 'package:marxism_reader/services/routes_service.dart';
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

  /// 找一章有题库的章节（与 offline_router_test 同法）。
  Future<String> bankSection() async {
    final secs = await RoutesService().sections(route);
    return secs.firstWhere((s) => s.hasBank).id;
  }

  group('重练出题', () {
    setUp(reset);

    test('只出指定的题，不重新抽题', () async {
      final sectionId = await bankSection();
      final all = OfflineContent.quizItems(sectionId);
      expect(all.length, greaterThan(1));
      final pick = '${all.last['id']}';

      final r = await QuizApi().retryStart(sectionId, [pick]);
      expect(r.items.length, 1);
      expect(r.items.first.id, pick);
      expect(r.testId, isNotEmpty);
      // 会话标记为重练，但不影响判分流水
      final session = LocalDb.tests[r.testId] as Map;
      expect(session['retry'], isTrue);
      expect(session['status'], 'open');
    });

    test('同一题号重复传只出一遍；不在本章的题号跳过，全无效才报 409', () async {
      final sectionId = await bankSection();
      final all = OfflineContent.quizItems(sectionId);
      final pick = '${all.first['id']}';
      final r = await QuizApi().retryStart(sectionId, [pick, pick, 'not_a_real_item']);
      expect(r.items.length, 1);

      await expectLater(
        QuizApi().retryStart(sectionId, ['not_a_real_item']),
        // ApiClient 会把 LocalApiException 包成 ApiException（带同一状态码）
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
      );
    });
  });

  group('重练判分', () {
    setUp(reset);

    test('重练答对：写一条新的作答流水，错题本就少一条', () async {
      final sectionId = await bankSection();
      final item = OfflineContent.quizItems(sectionId).first;
      final itemId = '${item['id']}';
      expect('${item['answer'] ?? ''}', isNotEmpty, reason: '客观题才有标准答案');

      // 先错一次
      final first = await QuizApi().start(sectionId);
      final target = first.items.firstWhere((e) => e.id == itemId,
          orElse: () => first.items.first);
      await QuizApi().submit(first.testId, [
        {'item_id': target.id, 'answer': 'Z', 'confidence': 'mid'},
      ]);
      final wrongAfterFirst = LocalQuiz.history(onlyWrong: true)['rows'] as List;
      expect(wrongAfterFirst.any((e) => '${(e as Map)['quiz_id']}' == target.id), isTrue);

      // 再重练同一道并答对
      final retry = await QuizApi().retryStart(sectionId, [target.id]);
      expect(retry.items.single.id, target.id);
      final answer = '${item['answer']}';
      final res = await QuizApi().submit(retry.testId, [
        {'item_id': target.id, 'answer': answer, 'confidence': 'high'},
      ]);
      expect(res['test_id'], retry.testId);

      // 新流水里这道题是对的，且带 quiz_id（错题本据此能「再重练」）
      final rows = LocalQuiz.history()['rows'] as List;
      final mine = rows
          .cast<Map>()
          .where((e) => '${e['quiz_id']}' == target.id)
          .toList();
      expect(mine.length, greaterThanOrEqualTo(2), reason: '错一次 + 重练一次 = 两条流水');
      expect(mine.first['is_correct'], isTrue, reason: '最新一条应为答对');
    });
  });

  group('错题本入口', () {
    late String wrongStem;
    late String wrongItemId;
    // 造错题必须放在 setUp（真实异步区）：testWidgets 体内 await QuizApi 的
    // 落盘 future 不会自己推进，实测直接挂到框架超时（d237 也踩过同一个坑）。
    setUp(() async {
      await reset();
      final sectionId = await bankSection();
      final started = await QuizApi().start(sectionId);
      wrongItemId = started.items.first.id;
      wrongStem = started.items.first.stem;
      await QuizApi().submit(started.testId, [
        {'item_id': wrongItemId, 'answer': 'Z', 'confidence': 'mid'},
      ]);
    });

    testWidgets('每行有「重练这题」，点进去标题是「重练」', (tester) async {
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChatService()),
          ChangeNotifierProvider(create: (_) => SyncController()),
        ],
        child: MaterialApp(
          theme: AppTheme.build(),
          home: const TestHistoryScreen(routeId: route, onlyWrongDefault: true),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      // 折叠状态就有入口（不用先展开）—— 展开区里的文字按钮在长内容下还会落到屏幕外
      expect(find.byTooltip('重练这题'), findsWidgets);
      await tester.tap(find.byTooltip('重练这题').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.textContaining('重练 · '), findsOneWidget);
      // 重练的是同一道题：题面要能在页面上找到（不出新题）
      expect(wrongStem, isNotEmpty);
      expect(find.textContaining(wrongStem), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
