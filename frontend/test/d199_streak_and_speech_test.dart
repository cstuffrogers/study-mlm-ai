// D199 门禁：连续学习天数按「学习日」分桶 + 朗读不许静默截断。
//
// 回归点（都是真实发生过的）：
// 1) `LocalInsight.streakOf()` 以前拿 **UTC 日历日** 分桶。东八区用户在本地
//    00:00–08:00 的学习活动，UTC 日期还是前一天，于是「昨晚 22 点学 + 今早 7 点学」
//    这两个本地日被并成同一个 UTC 日 —— 连续天数从 2 变 1，里程碑「连续 3/7 天」
//    与对应徽章也跟着晚一天解锁。用户能自己一天一天数出来。
// 2) `tts_web.dart::_neuralUrl()` 以前把超过 1800 字的文本 **静默截断**：
//    截掉的部分永远不会被念出来，界面上也没有任何提示。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_insight.dart';

/// 构造「某个本地时刻」的作答流水（`created_at` 与真实写入同格式：UTC ISO）。
Map<String, dynamic> _attemptAt(DateTime localTime) => {
      'created_at': localTime.toUtc().toIso8601String(),
      'is_correct': true,
    };

/// 先剥行注释再比对：D194 —— 注释里提到旧写法不算违规。
String _codeOnly(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) {
      final i = l.indexOf('//');
      return i >= 0 ? l.substring(0, i) : l;
    })
    .join('\n');

void main() {
  final now = DateTime.now();
  final todayMorning = DateTime(now.year, now.month, now.day, 7);
  final lastNight = DateTime(now.year, now.month, now.day - 1, 22);
  final yesterdayMorning = DateTime(now.year, now.month, now.day - 1, 7);

  test('昨晚 22 点 + 今早 7 点学习 = 连续 2 天（不是 1 天）', () {
    // 先证明这两条流水的 **UTC 日期相同**：按 UTC 日分桶时必然合并成一天，
    // 这正是修复前少算一天的原因。若这条断言失败，说明本用例已失去意义。
    expect(todayMorning.toUtc().year * 10000 +
            todayMorning.toUtc().month * 100 +
            todayMorning.toUtc().day,
        lastNight.toUtc().year * 10000 +
            lastNight.toUtc().month * 100 +
            lastNight.toUtc().day);

    final streak =
        LocalInsight.streakOf([_attemptAt(lastNight), _attemptAt(todayMorning)]);
    expect(streak, 2);
  });

  test('昨天早上 + 今天早上学习 = 连续 2 天', () {
    final streak = LocalInsight.streakOf(
        [_attemptAt(yesterdayMorning), _attemptAt(todayMorning)]);
    expect(streak, 2);
  });

  test('今天没学、昨天与前天学过 = 连续 0 天（口径：含今天起算）', () {
    // 这条锁住现有语义：今天还没学习时连续天数归零，不是「延续到昨天」。
    // 若将来要改成 Duolingo 那种「今天没学也算在续」的口径，必须同时改
    // 后端 `_estimate_streak()` 与里程碑/徽章阈值，不许只改一边。
    final streak = LocalInsight.streakOf([
      _attemptAt(DateTime(now.year, now.month, now.day - 1, 20)),
      _attemptAt(DateTime(now.year, now.month, now.day - 2, 20)),
    ]);
    expect(streak, 0);
  });

  test('流水中同一本地日多条只算一天', () {
    final streak = LocalInsight.streakOf([
      _attemptAt(todayMorning),
      _attemptAt(DateTime(now.year, now.month, now.day, 9)),
      _attemptAt(DateTime(now.year, now.month, now.day, 21)),
    ]);
    expect(streak, 1);
  });

  test('源码门禁：streak 分桶必须走本地日期，不许回到 DateTime.utc(y,m,d)', () {
    final src = _codeOnly('lib/offline/local_insight.dart');
    expect(src, contains('.toLocal()'));
    expect(src, isNot(contains('DateTime.utc(t.year')));
    expect(src, isNot(contains('cur = cur.subtract(const Duration(days: 1))')));
  });

  test('源码门禁：朗读不许静默截断文本（旧版 1800 字上限）', () {
    final src = _codeOnly('lib/services/tts_web.dart');
    expect(src, isNot(contains('substring(0, 1800)')));
    expect(src, isNot(contains('t.substring(')));
    // 调用方必须分段：`_neuralUrl` 只接受单段（<= _segMaxLen）。
    expect(src, contains('assert(text.length <= _segMaxLen'));
  });
}
