// D250：学习日历 / 热力图（A1）。
//
// 这一页回答两个问题：**最近在不在学**（热力图）、**接下来几天紧不紧**（负荷条）。
// 钉住的口径：
//  1. 窗口固定 12 周 × 7 天、按本地日切天（同一份数据每次算出的色阶相同）；
//  2. 四类活动都进同一格：交卷、复习、写笔记、计划打卡；
//  3. 未来 7 天只数**有明确下次复习时间**的知识点 —— 没有的宁可不画；
//  4. 连续天数只取学情页那一个数（SC-09），不在日历里另算一套。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_calendar.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_insight.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/study_calendar_screen.dart';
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

  String iso(DateTime t) => t.toUtc().toIso8601String();

  group('窗口与色阶', () {
    test('12 周 × 7 天，首尾日期对得上今天', () async {
      final now = DateTime(2026, 5, 20, 9, 30);
      final r = await LocalCalendar.studyCalendar(route, now: now);
      expect(r['weeks'], 12);
      expect((r['days'] as List).length, 84);
      expect(r['today'], '2026-05-20');
      expect(r['end_date'], '2026-05-20');
      expect(r['start_date'], '2026-02-26');
      final days = (r['days'] as List).cast<Map>();
      expect(days.first['date'], '2026-02-26');
      expect(days.last['date'], '2026-05-20');
      expect(days.last['level'], 0); // 今天没活动
    });

    test('周数越界被夹到 [4, 53]（上限抬到一年，供学习年报用）', () async {
      final now = DateTime(2026, 5, 20);
      expect((await LocalCalendar.studyCalendar(route, weeks: 1, now: now))['weeks'], 4);
      expect((await LocalCalendar.studyCalendar(route, weeks: 99, now: now))['weeks'], 53);
    });

    test('同一份数据两次算出的色阶完全一致（确定性）', () async {
      final now = DateTime(2026, 5, 20);
      final a = await LocalCalendar.studyCalendar(route, now: now);
      final b = await LocalCalendar.studyCalendar(route, now: now);
      final la = (a['days'] as List).map((e) => (e as Map)['level']).toList();
      final lb = (b['days'] as List).map((e) => (e as Map)['level']).toList();
      expect(la, lb);
    });
  });

  group('四类活动进同一格', () {
    test('交卷 / 复习 / 笔记 / 打卡各算一次，色阶最高 4 档', () async {
      final now = DateTime(2026, 5, 20, 10);
      LocalDb.tests = {
        't1': {'route_id': route, 'created_at': iso(now)},
        't2': {'route_id': route, 'created_at': iso(now)},
      };
      final rec = await LocalMastery.upsert(
          route, 'node_x', {'accuracy': 0.8, 'stability': 0.5}, 'quiz');
      LocalDb.putMastery(route, 'node_x', {...rec, 'last_reviewed_at': iso(now)});
      await OfflineContent.ensureChunksForWork('大众哲学');
      final chunks = OfflineContent.chunksOfWork('大众哲学');
      expect(chunks, isNotEmpty);
      await LocalNotes.addNote(
        work: '大众哲学',
        chunkId: '${chunks.first['id'] ?? ''}',
        note: '测试笔记',
        tag: '测试',
      );
      LocalDb.plans = {
        'active_id': 'p1',
        'items': {
          'p1': {
            'id': 'p1',
            'status': 'active',
            'check_ins': [
              {'date': '2026-05-20', 'ts': 1}
            ],
          }
        },
      };

      final r = await LocalCalendar.studyCalendar(route, now: now);
      final today = ((r['days'] as List).cast<Map>()).last;
      expect(today['quiz'], 2);
      expect(today['review'], 1);
      expect(today['checkin'], 1);
      // 笔记那条依赖 chunk id；有离线数据时一定能写成
      expect(today['count'], greaterThanOrEqualTo(4));
      expect(today['level'], 4);
      expect(r['max_count'], greaterThanOrEqualTo(4));
      expect(r['active_days'], 1);
    });

    test('别的路线的交卷不计入本路线日历', () async {
      final now = DateTime(2026, 5, 20, 10);
      LocalDb.tests = {
        't1': {'route_id': 'route_B', 'created_at': iso(now)},
      };
      final r = await LocalCalendar.studyCalendar(route, now: now);
      expect(r['total_count'], 0);
      expect(r['active_days'], 0);
    });

    test('窗口外的旧记录不画', () async {
      final now = DateTime(2026, 5, 20, 10);
      LocalDb.tests = {
        'old': {'route_id': route, 'created_at': iso(now.subtract(const Duration(days: 200)))},
      };
      final r = await LocalCalendar.studyCalendar(route, now: now);
      expect(r['total_count'], 0);
    });
  });

  group('负荷预测', () {
    test('未来 7 天：只数有下次复习时间的知识点', () async {
      final now = DateTime(2026, 5, 20, 10);
      for (final id in ['n1', 'n2']) {
        final rec = await LocalMastery.upsert(
            route, id, {'accuracy': 0.9, 'stability': 1.0}, 'quiz');
        LocalDb.putMastery(route, id, {
          ...rec,
          'score': 0.8,
          'next_review_at': iso(now.add(const Duration(days: 2))),
        });
      }
      // 没有 next_review_at 的知识点不该被算进去
      final bare = await LocalMastery.upsert(
          route, 'n3', {'accuracy': 0.7, 'stability': 0.4}, 'quiz');
      LocalDb.putMastery(route, 'n3', {...bare, 'next_review_at': ''});

      final r = await LocalCalendar.studyCalendar(route, now: now);
      final load = (r['load'] as List).cast<Map>();
      expect(load.length, 7);
      expect(load.first['label'], '今天');
      expect(load[1]['label'], '明天');
      expect(load[2]['due'], 2);
      expect(r['load_total'], 2);
      expect(r['load_peak'], 2);
    });

    test('没有任何掌握记录时负荷全 0（不编造）', () async {
      final r = await LocalCalendar.studyCalendar(route, now: DateTime(2026, 5, 20));
      expect(r['load_total'], 0);
      expect(r['load_peak'], 0);
    });
  });

  group('连续天数只认学情页那一个数', () {
    test('与 LocalInsight.motivation 一致', () async {
      final r = await LocalCalendar.studyCalendar(route);
      final m = LocalInsight.motivation(route);
      expect(r['streak_days'], (m['streak_days'] as num?)?.toInt() ?? 0);
    });
  });

  group('页面', () {
    Future<void> pump(WidgetTester tester, {Size size = const Size(390, 1700)}) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const StudyCalendarScreen(routeId: route),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('渲染三块卡片且不抛异常', (tester) async {
      await pump(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('学习日历'), findsOneWidget);
      expect(find.text('连续学习'), findsOneWidget);
      expect(find.text('今天到期'), findsOneWidget);
      expect(find.text('接下来 7 天'), findsOneWidget);
      expect(find.textContaining('学习周报'), findsWidgets);
    });

    testWidgets('窄屏 320 宽不溢出（d219 口径）', (tester) async {
      await pump(tester, size: const Size(320, 720));
      expect(tester.takeException(), isNull);
    });
  });
}
