// 每日提醒（P3-14）：今天该复习什么 / 计划还没打卡。
//
// 为什么不做系统通知：系统级通知要引入 `flutter_local_notifications` 与安卓/iOS
// 各自的权限与渠道配置，Web 版还完全不支持——为一条提醒加一整套平台配置不划算。
// 这里做的是**本机提醒**：进首页时按本地数据算一次，今天不想看到可以「今天不再提醒」，
// 只存当天日期，第二天自然恢复。
import 'package:shared_preferences/shared_preferences.dart';

import '../offline/local_plans.dart';
import 'review_service_api.dart';

class DailyReminder {
  /// 「今天不再提醒」只记日期（YYYY-MM-DD），不记布尔——第二天要自动恢复。
  static const String muteKey = 'reminder_muted_day';

  static String _day(DateTime? now) {
    final t = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}';
  }

  static Future<bool> isMutedToday({DateTime? now}) async {
    final sp = await SharedPreferences.getInstance();
    return (sp.getString(muteKey) ?? '') == _day(now);
  }

  static Future<void> muteToday({DateTime? now}) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(muteKey, _day(now));
  }

  /// 今天该提醒什么；`null` = 不用提醒（没有到期复习，也没有待打卡的计划）。
  ///
  /// 一次只说一件事：到期复习优先（那是会遗忘的东西），其次才是「计划没打卡」。
  /// 首页现在只留一条汇总条，需要分开知道「复习多少 / 打卡有没有」——分开取
  /// 由 [checkinPending] 负责，本方法保留原来的「一次只说一件事」口径。
  static Future<Map<String, dynamic>?> today({
    String routeId = 'route_A',
    DateTime? now,
  }) async {
    if (await isMutedToday(now: now)) return null;
    try {
      final items = await ReviewApi().due();
      if (items.isNotEmpty) {
        return {'kind': 'review', 'count': items.length};
      }
    } catch (_) {
      // 复习数据读不到时不要连打卡提醒也一起吞掉
    }
    return checkinPending(routeId: routeId, now: now);
  }

  /// 只看「计划今天还没打卡」（不看复习，不受上面那层优先级影响）。
  ///
  /// `null` = 没有计划 / 计划暂停或结束 / 今天已打卡 / 今天点了「不再提醒」。
  static Future<Map<String, dynamic>?> checkinPending({
    String routeId = 'route_A',
    DateTime? now,
  }) async {
    if (await isMutedToday(now: now)) return null;
    try {
      await LocalPlans.ensure();
      final cur = LocalPlans.current();
      final plan = (cur['plan'] as Map?)?.cast<String, dynamic>();
      if (plan == null) return null;
      final status = '${plan['status']}';
      if (status != 'active') return null;
      final progress = (cur['progress'] as Map?)?.cast<String, dynamic>() ?? const {};
      if (progress['checked_in_today'] == true) return null;
      return {
        'kind': 'checkin',
        'plan_id': '${plan['plan_id']}',
        'title': '${plan['title']}',
        'streak': (progress['streak_days'] as num?)?.toInt() ?? 0,
      };
    } catch (_) {
      return null;
    }
  }
}
