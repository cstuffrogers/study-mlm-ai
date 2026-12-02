// D198：勋章指标是**全库口径**，不分路线。
//
// 后端 `badge_service.collect_metrics()` 扫的是全用户数据（掌握度 / 作答 / 连续
// 天数 / 对话数都跨路线累计）；单机侧原先按 `routeId` 取 `masteryMap` +
// `attemptsForRoute`，于是换一条路线后「掌握 3 / 25」当场归零、同一天在两条路线
// 学也不算连续，已到手的勋章和进度条会自相矛盾。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_badge.dart';
import 'package:marxism_reader/offline/local_db.dart';

Map<String, dynamic> _rec(String nodeId, String level, {double score = 0.9}) =>
    <String, dynamic>{
      'node_id': nodeId,
      'score': score,
      'level': level,
      'basis': const <String, dynamic>{},
      'source_flags': const <String, dynamic>{},
      'review_count': 0,
      'updated_at': '2026-01-01T00:00:00.000Z',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    LocalDb.mastery.clear();
    LocalDb.attempts.clear();
    LocalDb.dialogues.clear();
    LocalDb.badges.clear();
    LocalDb.routeId = 'route_A';
    await LocalDb.ensure();
  });

  tearDown(() {
    LocalDb.mastery.clear();
    LocalDb.attempts.clear();
    LocalDb.dialogues.clear();
    LocalDb.badges.clear();
    LocalDb.routeId = 'route_A';
  });

  group('勋章指标全库口径', () {
    test('换路线后掌握度不归零：两条路线的知识点合并计', () {
      // 路线 A 掌握 20 个节点，路线 B 学 1 个（熟悉）
      for (var i = 0; i < 20; i++) {
        LocalDb.putMastery('route_A', 'kn_a_$i', _rec('kn_a_$i', 'mastered'));
      }
      LocalDb.putMastery('route_B', 'kn_b_0', _rec('kn_b_0', 'familiar'));

      final onA = LocalBadge.collectMetrics();
      expect(onA['mastered_count'], 20.0);
      expect(onA['journey_count'], 21.0);

      // 切到路线 B —— 指标必须一模一样（后端也不分路线）
      LocalDb.routeId = 'route_B';
      final onB = LocalBadge.collectMetrics();
      expect(onB, onA, reason: '切路线后勋章指标不许变');

      // 勋章页的进度条同源：mastery_25 的「掌握」是 20，不是 0
      final mine = LocalBadge.mine();
      final m25 = (mine['badges'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((b) => b['badge_id'] == 'mastery_25');
      expect((m25['progress'] as Map)['current'], 20);
      expect((mine['metrics'] as Map)['mastered_count'], 20);
    });

    test('跨路线作答合并算连续天数（同一天换路线也在同一条连续里）', () {
      final now = DateTime.now().toUtc();
      String iso(DateTime t) => t.toIso8601String();
      LocalDb.attempts.addAll([
        {
          'quiz_id': 'q1',
          'route_id': 'route_A',
          'node_id': 'kn_a_0',
          'is_correct': true,
          'created_at': iso(now),
        },
        {
          'quiz_id': 'q2',
          'route_id': 'route_B',
          'node_id': 'kn_b_0',
          'is_correct': true,
          'created_at': iso(now.subtract(const Duration(days: 1))),
        },
      ]);

      final m = LocalBadge.collectMetrics();
      expect(m['streak_days'], 2.0, reason: '两条路线的作答要在同一条连续里');
      expect(m['quiz_correct_total'], 2.0);
      expect(m['quiz_attempt_total'], 2.0);
    });

    test('完成对话数只算「有提问且有 AI 回复」的会话', () {
      LocalDb.dialogues['empty'] = {
        'id': 'empty',
        'messages': const <Map<String, dynamic>>[],
      };
      LocalDb.dialogues['only_user'] = {
        'id': 'only_user',
        'messages': const [
          {'role': 'user', 'content': '什么是实践？'},
        ],
      };
      LocalDb.dialogues['done'] = {
        'id': 'done',
        'messages': const [
          {'role': 'user', 'content': '什么是实践？'},
          {'role': 'ai', 'content': '实践是感性的、对象性的物质活动。'},
        ],
      };
      LocalDb.dialogues['blocked_reply'] = {
        'id': 'blocked_reply',
        'messages': const [
          {'role': 'user', 'content': '越界提问'},
          {'role': 'blocked', 'content': '该提问触发防偏离规则。'},
        ],
      };

      final m = LocalBadge.collectMetrics();
      expect(m['dialogues_completed'], 2.0,
          reason: '空会话与只有提问的会话不算；blocked 仍是 AI 回复');
    });

    test('代码门禁：指标采集不再按路线过滤', () {
      final src = File('lib/offline/local_badge.dart').readAsStringSync();
      expect(src, contains('static Map<String, double> collectMetrics()'));
      expect(src, isNot(contains('collectMetrics(routeId)')));
      expect(src, isNot(contains('attemptsForRoute(routeId)')),
          reason: '作答流水必须全库；按路线过滤会切断连续天数与累计题量');
      expect(src, isNot(contains('masteryMap(routeId)')),
          reason: '掌握度必须跨路线去重累计');
      // 序列化一份快照，便于人工核对 8 项指标都在
      final keys = LocalBadge.collectMetrics().keys.toList()..sort();
      expect(jsonEncode(keys), contains('mastered_count'));
      expect(keys.length, 8);
    });
    test('代码门禁：导读页「标记本章完成」走离线队列', () {
      final src = File('lib/screens/chapter_guide_screen.dart')
          .readAsStringSync();
      expect(src, contains('context.read<SyncController>().reportProgress('));
      expect(src, isNot(contains('SyncApi().saveProgress(')),
          reason: '直连 SyncApi 会旁路离线队列，网络失败即静默丢进度');
      expect(src, isNot(contains('} catch (_) {}')),
          reason: '写进度不许静默吞错');
    });
  });
}
