// D263 / B1：学情看板「分类掌握」——6 个概念分类 × 已掌握 / 在学 / 未动。
//
// 为什么以知识点为单位：掌握度记在知识点上，59 个概念里只有 20 个有同名
// 知识点（按概念算会有 39 个格子永远「未动」）。112 条知识点里 75 条能字面
// 对上概念，摊到 6 个分类上才看得出哪一块偏弱。对不上概念的 37 条不计入，
// 卡片底部如实报数 —— 不许拿它们凑满 112。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/analytics_dashboard.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

Map<String, dynamic> _rec(String nodeId, String level, double score,
        {int reviews = 0}) =>
    {
      'node_id': nodeId,
      'score': score,
      'level': level,
      'basis': <String, dynamic>{},
      'source_flags': <String, dynamic>{},
      'review_count': reviews,
      'last_reviewed_at': null,
      'next_review_at': null,
      'updated_at': '2026-12-06T00:00:00Z',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await LocalConcepts.ensure();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  group('分类掌握口径', () {
    test('六个分类都在，顺序与概念图谱一致', () {
      final m = LocalConcepts.categoryMastery('route_A');
      final cats = (m['categories'] as List).cast<Map<String, dynamic>>();
      expect([for (final c in cats) '${c['category']}'],
          OfflineContent.conceptCategories);
      expect(cats.length, 6);
      for (final c in cats) {
        for (final k in ['mastered', 'learning', 'untouched', 'nodes']) {
          expect(c[k], isA<int>(), reason: '${c['category']} 缺 $k');
        }
      }
    });

    test('计数守恒：分类条数之和 == 计入数，计入 + 未对上 == 知识点总数', () {
      final m = LocalConcepts.categoryMastery('route_A');
      final cats = (m['categories'] as List).cast<Map<String, dynamic>>();
      final sum = cats.fold<int>(
          0,
          (a, c) =>
              a +
              (c['mastered'] as int) +
              (c['learning'] as int) +
              (c['untouched'] as int));
      final classified = (m['classified'] as num).toInt();
      final unmapped = (m['unmapped'] as num).toInt();
      final total = (m['nodes_total'] as num).toInt();
      expect(sum, classified, reason: '对上多个概念的知识点只算一次');
      expect(classified + unmapped, total);
      expect(total, OfflineContent.allNodes.length);
      expect(classified, greaterThan(50), reason: '可归类的知识点应占多数');
      expect(unmapped, greaterThan(0), reason: '确有对不上概念的知识点，要如实报数');
    });

    test('一条记录都没有时全部算未动', () {
      final m = LocalConcepts.categoryMastery('route_A');
      for (final c in (m['categories'] as List).cast<Map<String, dynamic>>()) {
        expect(c['mastered'], 0);
        expect(c['learning'], 0);
        expect(c['untouched'], c['nodes']);
      }
    });

    test('记一条精通：对应分类的已掌握 +1，别的分类不动', () {
      final category = '${LocalConcepts.nodeConcepts('实践').first['category']}';
      final before = LocalConcepts.categoryMastery('route_A');
      LocalDb.putMastery('route_A', 'kn_practice',
          _rec('kn_practice', 'proficient', 0.82, reviews: 3));
      final after = LocalConcepts.categoryMastery('route_A');
      Map<String, dynamic> pick(Map<String, dynamic> m) =>
          (m['categories'] as List)
              .cast<Map<String, dynamic>>()
              .firstWhere((c) => '${c['category']}' == category);

      expect(pick(after)['mastered'], (pick(before)['mastered'] as int) + 1);
      expect(pick(after)['untouched'], (pick(before)['untouched'] as int) - 1);
      expect(pick(after)['nodes'], pick(before)['nodes']);
      for (final c in (after['categories'] as List).cast<Map<String, dynamic>>()) {
        if ('${c['category']}' == category) continue;
        expect(c['mastered'], 0);
      }
    });

    test('入门级记录算在学，不算已掌握', () {
      LocalDb.putMastery(
          'route_A', 'kn_practice', _rec('kn_practice', 'beginner', 0.3));
      final m = LocalConcepts.categoryMastery('route_A');
      final cats = (m['categories'] as List).cast<Map<String, dynamic>>();
      expect(cats.fold<int>(0, (a, c) => a + (c['mastered'] as int)), 0);
      expect(cats.fold<int>(0, (a, c) => a + (c['learning'] as int)), 1);
    });

    test('空壳记录（unseen / 0 分 / 没复习）仍算未动', () {
      LocalDb.putMastery(
          'route_A', 'kn_practice', _rec('kn_practice', 'unseen', 0.0));
      final m = LocalConcepts.categoryMastery('route_A');
      final cats = (m['categories'] as List).cast<Map<String, dynamic>>();
      expect(cats.fold<int>(0, (a, c) => a + (c['learning'] as int)), 0);
      expect(cats.fold<int>(0, (a, c) => a + (c['untouched'] as int)),
          (m['classified'] as num).toInt());
    });
  });

  group('学情看板上的分类掌握', () {
    Future<void> pumpDashboard(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 900) * 3;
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
            home: const AnalyticsDashboardScreen(routeId: 'route_A'),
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

    testWidgets('看板上给出三段条形、图例与「未计入」说明', (tester) async {
      await pumpDashboard(tester);
      // 卡片在长列表里，先滚到位置再断言
      await tester.scrollUntilVisible(find.text('分类掌握'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('分类掌握'), findsOneWidget);
      expect(find.text('已掌握'), findsWidgets);
      expect(find.text('在学'), findsWidgets);
      expect(find.text('未动'), findsWidgets);
      for (final c in OfflineContent.conceptCategories) {
        expect(find.text(c), findsWidgets, reason: '缺分类 $c');
      }
      final m = LocalConcepts.categoryMastery('route_A');
      expect(
        find.textContaining('其中 ${m['classified']} 条能对上概念并计入'),
        findsOneWidget,
      );
      expect(find.textContaining('暂无对应概念'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
