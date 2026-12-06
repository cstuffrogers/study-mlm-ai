// D254：学习周报（B7）+ 自定义计划（B8）。
//
// 周报钉两件事：
//  1. 每个数与各自页面同源（活动/交卷/复习/笔记/打卡/连续天数），不另算一套；
//  2. 导出的文案里不出现内部 id（`route_A`）与开发术语，路线写中文名。
//
// 自定义计划钉 D245 的三条硬口径 + 本轮定的取舍：
//  顺序不动 / 不排空周 / 不重复章节 / 不认识的章节忽略 / 空选拒绝 /
//  考试日期非法拒绝 / 每周章节数夹到 1–14 / plan id 带 custom 前缀。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_calendar.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_plans.dart';
import 'package:marxism_reader/offline/local_report.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/plan_custom_screen.dart';
import 'package:marxism_reader/screens/study_calendar_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = 'route_A';

  List<String> sectionsOf(int n) => [
        for (final s in OfflineContent.allSections
            .where((s) => '${s['route_id']}' == route)
            .take(n))
          '${s['id']}'
      ];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await OfflineContent.ensureMeta();
    LocalDb.routeId = route;
  });

  group('学习周报 · 数字口径', () {
    test('窗口是最近 7 天（含今天）', () async {
      final r = await LocalReport.weekly(route, now: DateTime(2026, 5, 20, 10));
      expect(r['days'], 7);
      expect(r['from'], '2026-05-14');
      expect(r['to'], '2026-05-20');
    });

    test('连续天数与学情页同源，活动天数与日历同源', () async {
      final at = DateTime(2026, 5, 20, 10);
      final cal = await LocalCalendar.studyCalendar(route, weeks: 4, now: at);
      final rep = await LocalReport.weekly(route, now: at);
      expect(rep['streak_days'], cal['streak_days']);
      // 窗口内的活动天数：从日历里按同一段窗口重算，必须逐格对上
      var active = 0;
      for (final d in (cal['days'] as List).cast<Map>()) {
        final date = '${d['date']}';
        if (date.compareTo('2026-05-14') >= 0 &&
            date.compareTo('2026-05-20') <= 0 &&
            ((d['count'] as num?)?.toInt() ?? 0) > 0) {
          active++;
        }
      }
      expect(rep['active_days'], active);
    });

    test('没有记录时如实写 0，不编造', () async {
      final r = await LocalReport.weekly(route, now: DateTime(2026, 5, 20));
      expect(r['attempts'], 0);
      expect(r['review_count'], 0);
      expect(r['note_count'], 0);
      expect(r['checkin_count'], 0);
      expect(r['accuracy'], isNull);
      expect(r['mastery_text'], contains('未学'));
    });
  });

  group('学习周报 · 导出文案', () {
    test('Markdown 不暴露内部 id 与开发术语', () async {
      await OfflineContent.ensureChunksForWork('大众哲学');
      final cid = '${OfflineContent.chunksOfWork('大众哲学').first['id']}';
      await LocalNotes.addNote(chunkId: cid, note: '周报测试笔记', tag: '测试');

      final md = await LocalReport.weeklyMarkdown(route, now: DateTime(2026, 5, 20));
      expect(md, contains('# 学习周报'));
      expect(md, contains('学习路线：${LocalReport.routeName(route)}'));
      expect(md, isNot(contains('route_A')));
      expect(md, isNot(contains('route_B')));
      expect(md, isNot(contains('chunk_id')));
      expect(md, isNot(contains('null')));
      expect(md, contains('## 掌握情况'));
      expect(md, contains('## 接下来 7 天的复习负荷'));
      expect(md, contains('## 下一步'));
    });

    test('这周没记录时给一句起步建议（不空着）', () async {
      final md = await LocalReport.weeklyMarkdown(route, now: DateTime(2026, 5, 20));
      expect(md, contains('这一周还没有学习记录'));
    });

    test('文件名带日期且是 .md', () {
      final n = LocalReport.fileName(DateTime(2026, 5, 20));
      expect(n, '学习周报-20260520.md');
    });

    test('路线名取中文标题，不回落成 id', () {
      expect(LocalReport.routeName(route), isNot(route));
      expect(LocalReport.routeName('nope'), '当前路线');
    });
  });

  group('学习周报 · 页面入口', () {
    testWidgets('学习日历页有「导出周报」按钮', (tester) async {
      tester.view.physicalSize = const Size(390, 1700) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const StudyCalendarScreen(routeId: route),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.text('学习周报'), findsOneWidget);
      expect(find.text('导出周报'), findsOneWidget);
    });
  });

  group('自定义计划', () {
    test('按传入顺序排周，不重排不洗牌', () async {
      final ids = sectionsOf(7).reversed.toList();
      final r = await LocalPlans.createCustom(
        sectionIds: ids,
        routeId: route,
        startDate: '2026-05-20',
        perWeek: 3,
      );
      final plan = (r['plan'] as Map).cast<String, dynamic>();
      final weeks = (plan['weeks'] as List).cast<List>();
      expect(weeks.length, 3);
      expect(weeks[0], ids.sublist(0, 3));
      expect(weeks[1], ids.sublist(3, 6));
      expect(weeks[2], ids.sublist(6));
      expect('${plan['title']}', '自定义计划');
      expect('${plan['template_id']}', '');
      expect('${plan['plan_id']}', contains('custom'));
    });

    test('重复章节只留一次（去重保序）', () async {
      final ids = sectionsOf(3);
      final r = await LocalPlans.createCustom(
        sectionIds: [ids[0], ids[1], ids[0], ids[2]],
        routeId: route,
        perWeek: 14,
      );
      final plan = (r['plan'] as Map).cast<String, dynamic>();
      final flat = [for (final w in (plan['weeks'] as List)) ...(w as List)];
      expect(flat, ids);
    });

    test('不认识的章节忽略；全都不认识 → empty_sections', () async {
      final ids = sectionsOf(2);
      final r = await LocalPlans.createCustom(
        sectionIds: [...ids, 'NOT-A-SECTION'],
        routeId: route,
        perWeek: 14,
      );
      final flat = [
        for (final w in ((r['plan'] as Map)['weeks'] as List)) ...(w as List)
      ];
      expect(flat, ids);

      final bad = await LocalPlans.createCustom(
          sectionIds: ['NOT-A-SECTION'], routeId: route);
      expect(bad['error'], 'empty_sections');
    });

    test('别的路线的章节不会被塞进来', () async {
      final a = sectionsOf(2);
      final other = OfflineContent.allSections
          .firstWhere((s) => '${s['route_id']}' != route);
      final r = await LocalPlans.createCustom(
        sectionIds: [...a, '${other['id']}'],
        routeId: route,
        perWeek: 14,
      );
      final flat = [
        for (final w in ((r['plan'] as Map)['weeks'] as List)) ...(w as List)
      ];
      expect(flat, a);
    });

    test('每周章节数夹到 [1, 14]', () async {
      final ids = sectionsOf(3);
      final loose = await LocalPlans.createCustom(
        sectionIds: ids,
        routeId: route,
        perWeek: 99,
        replaceActive: true,
      );
      expect(((loose['plan'] as Map)['weeks'] as List).length, 1);
      final tight = await LocalPlans.createCustom(
        sectionIds: ids,
        routeId: route,
        perWeek: 0,
        replaceActive: true,
      );
      expect(((tight['plan'] as Map)['weeks'] as List).length, 3);
    });

    test('日期非法拒绝；考试早于开始也拒绝', () async {
      final ids = sectionsOf(2);
      final d = await LocalPlans.createCustom(
          sectionIds: ids, routeId: route, startDate: '2026-13-40');
      expect(d['error'], 'bad_date');
      final e = await LocalPlans.createCustom(
        sectionIds: ids,
        routeId: route,
        startDate: '2026-05-20',
        examDate: '2026-05-01',
      );
      expect(e['error'], 'bad_exam_date');
    });

    test('已有进行中的计划 → 先报 active_exists，可替换', () async {
      final ids = sectionsOf(2);
      final first = await LocalPlans.createCustom(
          sectionIds: ids, routeId: route, perWeek: 14);
      expect(first['plan'], isNotNull);
      final second = await LocalPlans.createCustom(
          sectionIds: ids, routeId: route, perWeek: 14);
      expect(second['error'], 'active_exists');
      final third = await LocalPlans.createCustom(
          sectionIds: ids, routeId: route, perWeek: 14, replaceActive: true);
      expect(third['plan'], isNotNull);
      expect('${(third['plan'] as Map)['status']}', 'active');
      expect(LocalPlans.activeId, (third['plan'] as Map)['plan_id']);
    });

    testWidgets('页面：没勾章节时按钮是禁用的', (tester) async {
      tester.view.physicalSize = const Size(390, 2200) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const PlanCustomScreen(routeId: route),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.text('自定义计划'), findsOneWidget);
      expect(find.text('已选 0 章'), findsOneWidget);
      expect(find.text('先勾几章'), findsOneWidget);
      final btn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '开始这个计划'));
      expect(btn.onPressed, isNull);
      expect(LocalPlans.activeId, isNull);
    });

    test('传了考试日期就压周（仍是同样的章节、顺序不动）', () async {
      final ids = sectionsOf(10);
      final r = await LocalPlans.createCustom(
        sectionIds: ids,
        routeId: route,
        startDate: '2026-05-20',
        examDate: '2026-06-10',
        perWeek: 1,
      );
      final plan = (r['plan'] as Map).cast<String, dynamic>();
      final weeks = (plan['weeks'] as List).cast<List>();
      final flat = [for (final w in weeks) ...w];
      expect(flat, ids);
      expect(weeks.length, lessThanOrEqualTo(ids.length));
      expect('${plan['exam_date']}', '2026-06-10');
      for (final w in weeks) {
        expect(w, isNotEmpty); // 不排空周
      }
    });
  });
}
