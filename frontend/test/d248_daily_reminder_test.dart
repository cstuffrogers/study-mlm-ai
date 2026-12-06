// P3-14：每日提醒（本机口径）。
//
// 不做系统通知：那要引入通知插件 + 安卓/iOS 权限与渠道 + Web 不支持，为一条提醒
// 加一整套平台配置不划算。这里做的是进首页时按本地数据算一次的**本机提醒**，
// 且一次只说一件事：到期复习优先，其次才是「计划还没打卡」。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_plans.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/services/daily_reminder.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineContent.ensureMeta();
    await LocalPlans.ensure();
    await LocalDb.resetAll();
  });

  Future<String> startPlan() async {
    final id = '${OfflineContent.planTemplates.first['id']}';
    final res = await LocalPlans.create(id, startDate: LocalPlans.today());
    return '${(res['plan'] as Map)['plan_id']}';
  }

  test('没有计划、没有到期复习时不提醒', () async {
    expect(await DailyReminder.today(), isNull);
  });

  test('有计划且今天没打卡时提醒打卡', () async {
    await startPlan();
    final r = await DailyReminder.today();
    expect(r, isNotNull);
    expect(r!['kind'], 'checkin');
    expect('${r['title']}', isNotEmpty);
  });

  test('今天已经打过卡就不再提醒', () async {
    final pid = await startPlan();
    await LocalPlans.checkIn(pid);
    expect(await DailyReminder.today(), isNull);
  });

  test('「今天不再提醒」只锁当天，第二天自动恢复', () async {
    await startPlan();
    final day1 = DateTime(2026, 3, 7, 9);
    final day2 = DateTime(2026, 3, 8, 9);
    await DailyReminder.muteToday(now: day1);
    expect(await DailyReminder.isMutedToday(now: day1), isTrue);
    expect(await DailyReminder.today(now: day1), isNull);
    expect(await DailyReminder.isMutedToday(now: day2), isFalse);
    expect(await DailyReminder.today(now: day2), isNotNull);
  });

  test('计划暂停后不再提醒打卡', () async {
    final pid = await startPlan();
    await LocalPlans.setStatus(pid, 'paused');
    expect(await DailyReminder.today(), isNull);
  });
}
