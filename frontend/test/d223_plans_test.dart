// D223：学习计划与打卡（spec 002 US3）
//
// 验状态机与幂等，以及一条容易错的硬约束（SC-09）：**连续天数只有一个来源**——
// 学情页 `LocalInsight.motivation()` 的那个数，计划页不许另算一份。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_insight.dart';
import 'package:marxism_reader/offline/local_plans.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = 'route_A';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineContent.ensureMeta();
    await LocalPlans.ensure();
    await LocalDb.resetAll();
    LocalDb.routeId = route;
  });

  String firstTemplate() => '${OfflineContent.planTemplates.first['id']}';

  test('模板只引用真实存在的章节，周结构非空', () {
    final items = OfflineContent.planTemplates;
    expect(items, isNotEmpty);
    for (final t in items) {
      final weeks = (t['weeks'] as List? ?? const []);
      expect(weeks, isNotEmpty, reason: '${t['id']} 没有周结构');
      for (final wk in weeks) {
        for (final sid in (wk as List)) {
          expect(OfflineContent.sectionMeta('$sid'), isNotNull,
              reason: '${t['id']} 引用了不存在的章节 $sid');
        }
      }
      expect((t['section_count'] as num).toInt(), greaterThan(0));
    }
  });

  test('没有计划时 current() 返回空引导，不编一个假计划', () {
    final cur = LocalPlans.current();
    expect(cur['plan'], isNull);
    expect(cur['progress'], isNull);
    expect(cur['week_sections'], isEmpty);
  });

  test('新建计划 → 成为进行中的计划，进度从 0 开始', () async {
    final res = await LocalPlans.create(firstTemplate(), routeId: route);
    expect(res['error'], isNull);
    final plan = res['plan'] as Map<String, dynamic>;
    expect(plan['status'], 'active');
    expect(plan['start_date'], LocalPlans.today());

    final cur = LocalPlans.current();
    final progress = cur['progress'] as Map<String, dynamic>;
    expect(progress['overall_done'], 0);
    expect((progress['overall_total'] as num).toInt(), greaterThan(0));
    expect((cur['week_sections'] as List), isNotEmpty);
    expect((cur['week'] as num).toInt(), 1);
  });

  test('已有进行中的计划时再建返回 active_exists；替换后旧的转 paused', () async {
    final first = await LocalPlans.create(firstTemplate(), routeId: route);
    final oldId = '${(first['plan'] as Map)['plan_id']}';

    final again = await LocalPlans.create(firstTemplate(), routeId: route);
    expect(again['error'], 'active_exists');
    expect(LocalPlans.planById(oldId)!['status'], 'active');

    final replaced = await LocalPlans.create(
      firstTemplate(),
      replaceActive: true,
      routeId: route,
    );
    expect(replaced['error'], isNull);
    expect(LocalPlans.planById(oldId)!['status'], 'paused');
    expect('${(replaced['plan'] as Map)['plan_id']}', isNot(oldId));
  });

  test('打卡同日幂等：连打两次天数不变', () async {
    final plan = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final id = '${plan['plan_id']}';

    final a = await LocalPlans.checkIn(id);
    expect(a['error'], isNull);
    expect(a['already_checked_in'], isFalse);
    final checks = (LocalPlans.planById(id)!['check_ins'] as List).length;

    final b = await LocalPlans.checkIn(id);
    expect(b['already_checked_in'], isTrue);
    expect((LocalPlans.planById(id)!['check_ins'] as List).length, checks);
  });

  test('打卡日期格式不对时报错，不写脏数据', () async {
    final plan = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final res = await LocalPlans.checkIn('${plan['plan_id']}', day: '2026-13-40');
    expect(res['error'], isNotNull);
  });

  test('章节标记：不在计划里的章节被拒绝，全部完成自动收尾', () async {
    final plan = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final id = '${plan['plan_id']}';

    final bad = await LocalPlans.sectionDone(id, 'sec_not_in_plan');
    expect(bad['error'], isNotNull);

    final all = [
      for (final wk in (plan['weeks'] as List)) ...[for (final s in (wk as List)) '$s'],
    ];
    Map<String, dynamic> last = const {};
    for (final sid in all) {
      last = await LocalPlans.sectionDone(id, sid);
    }
    expect(last['error'], isNull);
    final after = LocalPlans.planById(id)!;
    expect(after['status'], 'completed');
    expect((after['completed_sections'] as List).length, all.length);
    // 收尾后不再是进行中的计划，界面应回到模板页
    expect(LocalPlans.activeId, isNull);
  });

  test('状态机：abandoned 是终态，之后任何改动都被拒', () async {
    final plan = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final id = '${plan['plan_id']}';

    expect((await LocalPlans.setStatus(id, 'paused'))['error'], isNull);
    expect(LocalPlans.planById(id)!['status'], 'paused');
    expect((await LocalPlans.setStatus(id, 'active'))['error'], isNull);
    expect((await LocalPlans.setStatus(id, '不存在的状态'))['error'], isNotNull);
    expect((await LocalPlans.setStatus(id, 'abandoned'))['error'], isNull);
    expect((await LocalPlans.setStatus(id, 'active'))['error'], isNotNull);
  });

  test('恢复被暂停的计划会顶掉另一个进行中的计划', () async {
    final a = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final b = (await LocalPlans.create(
      firstTemplate(),
      replaceActive: true,
      routeId: route,
    ))['plan'] as Map<String, dynamic>;
    // a 已被替换成 paused，恢复它应把 b 让位
    await LocalPlans.setStatus('${a['plan_id']}', 'active');
    expect(LocalPlans.planById('${a['plan_id']}')!['status'], 'active');
    expect(LocalPlans.planById('${b['plan_id']}')!['status'], 'paused');
    expect(LocalPlans.activeId, '${a['plan_id']}');
  });

  test('SC-09：连续天数只取学情页的数，计划这里不重算', () async {
    final plan = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final id = '${plan['plan_id']}';
    await LocalPlans.checkIn(id);

    // 学情侧没有作答记录 → 连续 0 天；计划页不能因为「今天打过卡」就把 1 报上去
    final motivation = LocalInsight.motivation(route);
    final progress = LocalPlans.current()['progress'] as Map<String, dynamic>;
    expect(progress['streak_days'], (motivation['streak_days'] as num).toInt());
    expect(progress['review_due_count'],
        (motivation['due_count'] as num).toInt());
  });

  test('onSectionPassed：没有计划时静默无操作；有计划时自动标记', () async {
    await LocalPlans.onSectionPassed('sec_A_00');

    final plan = (await LocalPlans.create(firstTemplate(), routeId: route))['plan']
        as Map<String, dynamic>;
    final sid = '${((plan['weeks'] as List).first as List).first}';
    await LocalPlans.onSectionPassed(sid);
    final done = LocalPlans.planById('${plan['plan_id']}')!['completed_sections'];
    expect((done as List).map((e) => '$e'), contains(sid));
  });
}
