// D252：「明天再考我」队列（A4）+ 错题转笔记。
//
// 钉住的口径：
//  1. 同一道题重复「明天再考我」只更新到期日，不叠两条；
//  2. `due()` 只看 `due_date <= 今天`，逾期的要算逾期天数，别的路线的题不混进来；
//  3. 队列上限 200 条，最老的先掉；
//  4. 错题转笔记必须落在**真实分片**上；没有出处就明确拒绝，不造锚点；
//  5. 笔记写完汇总索引一起更新（不然写了在列表里看不到）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_retry_queue.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/test_history_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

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
  });

  group('队列', () {
    test('同一题重复添加只更新到期日', () async {
      final at = DateTime(2026, 5, 20, 9);
      await LocalRetryQueue.add('q1',
          sectionId: 's1', routeId: route, deferDays: 1, now: at);
      var rows = LocalRetryQueue.rows();
      expect(rows.length, 1);
      expect(rows.first['due_date'], '2026-05-21');

      await LocalRetryQueue.add('q1',
          sectionId: 's1', routeId: route, deferDays: 3, now: at);
      rows = LocalRetryQueue.rows();
      expect(rows.length, 1);
      expect(rows.first['due_date'], '2026-05-23');
    });

    test('空 id 不入队', () async {
      final r = await LocalRetryQueue.add('  ', sectionId: 's1');
      expect(r['error'], 'empty_item');
      expect(LocalRetryQueue.rows(), isEmpty);
    });

    test('due 只取到期与逾期的，并算逾期天数', () async {
      final at = DateTime(2026, 5, 20, 9);
      await LocalRetryQueue.add('yesterday',
          sectionId: 's1', routeId: route, deferDays: 0, now: at.subtract(const Duration(days: 4)));
      await LocalRetryQueue.add('tomorrow',
          sectionId: 's1', routeId: route, deferDays: 2, now: at);

      final d = LocalRetryQueue.due(routeId: route, now: at);
      expect(d['count'], 1);
      final items = (d['items'] as List).cast<Map>();
      expect(items.first['item_id'], 'yesterday');
      expect(items.first['overdue_days'], 4);
    });

    test('别的路线的题不混进本路线队列', () async {
      final at = DateTime(2026, 5, 20, 9);
      await LocalRetryQueue.add('b1',
          sectionId: 's1', routeId: 'route_B', deferDays: 0, now: at);
      expect(LocalRetryQueue.due(routeId: route, now: at)['count'], 0);
      expect(LocalRetryQueue.due(routeId: 'route_B', now: at)['count'], 1);
    });

    test('上限 200 条，最老的先掉', () async {
      final at = DateTime(2026, 5, 20, 9);
      for (var i = 0; i < 205; i++) {
        await LocalRetryQueue.add('q$i', sectionId: 's1', now: at);
      }
      final rows = LocalRetryQueue.rows();
      expect(rows.length, LocalRetryQueue.maxItems);
      expect(rows.last['item_id'], 'q204');
    });

    test('remove / removeAll / clear', () async {
      await LocalRetryQueue.add('a', sectionId: 's1');
      await LocalRetryQueue.add('b', sectionId: 's1');
      await LocalRetryQueue.remove('a');
      expect(LocalRetryQueue.rows().map((r) => r['item_id']).toList(), ['b']);
      await LocalRetryQueue.removeAll(['b']);
      expect(LocalRetryQueue.rows(), isEmpty);

      await LocalRetryQueue.add('c', sectionId: 's1');
      await LocalRetryQueue.clear();
      expect(LocalRetryQueue.rows(), isEmpty);
    });
  });

  group('错题转笔记', () {
    test('空笔记与空锚点一律拒绝', () async {
      final r1 = await LocalNotes.addNote(chunkId: 'x', note: '   ');
      expect(r1['error'], 'empty_note');
      final r2 = await LocalNotes.addNote(chunkId: '  ', note: '有内容');
      expect(r2['error'], 'no_chunk');
    });

    test('写进真实分片，汇总索引跟着更新', () async {
      await OfflineContent.ensureChunksForWork('大众哲学');
      final chunks = OfflineContent.chunksOfWork('大众哲学');
      expect(chunks, isNotEmpty);
      final cid = '${chunks.first['id']}';

      final r = await LocalNotes.addNote(
        chunkId: cid,
        note: '错题：世界是什么？\n正解：物质',
        tag: '错题',
      );
      expect(r['saved'], true);
      expect(r['work'], isNotEmpty);
      expect(r['chunk_id'], cid);

      final notes = await LocalNotes.allNotes();
      final hit = notes.firstWhere((n) => '${n['chunk_id']}' == cid);
      expect('${hit['note']}', contains('错题'));
      expect('${hit['tag']}', '错题');
      expect('${hit['work']}', '${r['work']}');
      final works = (LocalDb.notesIndex['works'] as Map?) ?? const {};
      expect((works['${r['work']}'] as num?)?.toInt(), greaterThan(0));
    });

    test('paraIndexFor 定位到讲这个词的那段（找不到退 0）', () async {
      await OfflineContent.ensureChunksForWork('大众哲学');
      // 标题独立成片后单段片占多数，取第一个正文至少两段的片。
      final chunk = OfflineContent.chunksOfWork('大众哲学').firstWhere((c) =>
          '${c['text']}'
              .split(RegExp(r'\n+'))
              .where((s) => s.trim().isNotEmpty)
              .length >=
          2);
      final cid = '${chunk['id']}';
      final paras = '${chunk['text']}'
          .replaceAll('\r', '')
          .split(RegExp(r'\n+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final term = paras.last.substring(0, 4);
      expect(await LocalNotes.paraIndexFor(cid, term), paras.length - 1);
      expect(await LocalNotes.paraIndexFor(cid, '这个词一定不在原文里zzz'), 0);
    });
  });

  group('错题本页', () {
    testWidgets('队列里有到期的题 → 顶部出现提醒条与「开始」', (tester) async {
      tester.view.physicalSize = const Size(390, 900) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await LocalRetryQueue.add('q1',
          sectionId: 's1', routeId: route, deferDays: 0);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const TestHistoryScreen(routeId: route),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('明天再考我'), findsWidgets);
      expect(find.text('开始'), findsOneWidget);
    });

    testWidgets('队列为空时不显示提醒条', (tester) async {
      tester.view.physicalSize = const Size(390, 900) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const TestHistoryScreen(routeId: route),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('明天再考我'), findsNothing);
    });
  });
}
