// D260：学着怎么说（A3）+ 学习年报（A4）。
//
// 钉住的口径：
//  1. 仿写例句必须来自真实分片，带 `chunk_id` / 著作 / 段落，点得回原文；
//  2. 骨架判定按**顺序**匹配（「不是」在前、「而是」在后），顺序颠倒不算过；
//  3. 反馈只说三项（够不够长 / 句式用没用上 / 说没说到概念），不给总分；
//  4. 提交落 `LocalDb.writingSubmissions` 并带 `kind:'imitate'`，不新开存储键；
//  5. 年报学习天数与 `LocalCalendar.studyCalendar` 同一批日格（同源，不另算一套）；
//  6. 活跃不足 7 天时 `available=false`，界面不许硬凑报表。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_calendar.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_imitation.dart';
import 'package:marxism_reader/offline/local_year_review.dart';
import 'package:marxism_reader/offline/offline_content.dart';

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
    await LocalImitation.ensure();
  });

  group('学着怎么说', () {
    test('例句都带真实出处', () async {
      await OfflineContent.ensureChunks();
      final patterns = LocalImitation.patterns;
      expect(patterns.length, greaterThan(0));
      for (final p in patterns) {
        final chunkId = '${p['chunk_id'] ?? ''}';
        final example = '${p['example'] ?? ''}';
        expect(chunkId, isNotEmpty, reason: '${p['id']} 缺 chunk_id');
        expect(example.length, greaterThanOrEqualTo(12));
        expect('${p['work'] ?? ''}', isNotEmpty);
        expect('${p['section'] ?? ''}', isNotEmpty);
        // 单标记句式（如 pat_so 只要求「因此」）也允许，但至少要有一个标记。
        expect((p['skeleton'] as List), isNotEmpty);
        // 例句必须真能在分片里找到，不许自己写一句当范文。
        final chunk = OfflineContent.chunk(chunkId);
        expect(chunk, isNotNull, reason: '${p['id']} 的 chunk 不存在');
        expect('${chunk!['text']}'.contains(example), isTrue,
            reason: '${p['id']} 的例句不在分片原文里');
      }
    });

    test('骨架按顺序匹配，顺序反了不算过', () {
      final pat = LocalImitation.patterns.firstWhere(
        (p) => '${p['id']}' == 'pat_not_but',
      );
      expect(LocalImitation.skeletonHit(pat, '这不是天意，而是人的选择。'), isTrue);
      expect(LocalImitation.skeletonHit(pat, '这而是天意，不是人的选择。'), isFalse);
    });

    test('三项反馈齐全且不合成总分', () {
      final pat = LocalImitation.patterns.firstWhere(
        (p) => '${p['id']}' == 'pat_not_but',
      );
      final short = LocalImitation.grade(pat, '不是天意，而是人。');
      expect((short['checks'] as List).length, 3);
      expect(short.containsKey('score'), isFalse);
      expect(short['aligned'], isFalse);

      final long = LocalImitation.grade(
        pat,
        '这不是天上掉下来的运气，而是矛盾积累到一定程度之后必然发生的转折，'
        '所以不能把结果当成偶然。',
      );
      expect(long['chars'] as int, greaterThanOrEqualTo(LocalImitation.minChars));
      expect(long['skeleton_hit'], isTrue);
      expect((long['checks'] as List).first['ok'], isTrue);
    });

    test('提交落 writingSubmissions 且带 kind=imitate', () async {
      final pat = LocalImitation.patterns.firstWhere(
        (p) => '${p['id']}' == 'pat_not_but',
      );
      final r = await LocalImitation.submit(
        '${pat['id']}',
        '这不是天上掉下来的运气好，而是矛盾一步一步积累到一定程度之后的必然结果，'
        '谁也绕不开它。',
      );
      expect(r['error'], isNull);
      final rows = LocalDb.writingSubmissions;
      expect(rows.length, 1);
      expect((rows.first as Map)['kind'], 'imitate');
      expect((rows.first as Map)['pattern_id'], 'pat_not_but');
      expect(LocalImitation.history('pat_not_but').length, 1);
      expect(LocalImitation.stats()['submissions'], 1);
    });

    test('太短不提交', () async {
      final r = await LocalImitation.submit('pat_not_but', '不是');
      expect(r['error'], 'too_short');
      expect(LocalDb.writingSubmissions, isEmpty);
    });
  });

  group('学习年报', () {
    void seedDay(String id, DateTime day) {
      LocalDb.tests[id] = {
        'id': id,
        'route_id': route,
        'section_id': 'sec_1',
        'created_at': day.toIso8601String(),
        'score': 0.8,
      };
    }

    test('学习天数与日历同源', () async {
      final now = DateTime(2026, 5, 20, 10);
      for (var i = 0; i < 9; i++) {
        seedDay('t$i', now.subtract(Duration(days: i)));
      }
      final cal = await LocalCalendar.studyCalendar(route, weeks: 12, now: now);
      final report = await LocalYearReview.build(route, now: now);
      expect(report['active_days'], cal['active_days']);
      expect(report['available'], isTrue);
      expect(report['longest_streak'], 9);
    });

    test('不足 7 天不出年报', () async {
      final now = DateTime(2026, 5, 20, 10);
      seedDay('a', now);
      seedDay('b', now.subtract(const Duration(days: 3)));
      final report = await LocalYearReview.build(route, now: now);
      expect(report['active_days'], 2);
      expect(report['available'], isFalse);
    });

    test('年报窗口是 53 周', () async {
      final now = DateTime(2026, 5, 20, 10);
      final report = await LocalYearReview.build(route, now: now);
      expect(report['weeks'], 53);
      expect(report['end_date'], '2026-05-20');
    });
  });
}
