// 学习年报（A4 / D259）—— 把这一年的学习摊成几页能看的数字。
//
// 为什么做这个：日常页面全是「今天该做什么」，没有一个地方回答
// 「我这几个月到底学了什么」。年报只做一件事：把已经存在的记录原样数一遍。
//
// 口径（每个数字都必须与它原来那一页同源）：
//   · 学习天数 / 最长连续：直接取 `LocalCalendar.studyCalendar(weeks: 53)` 的日格，
//     不另算一套「活跃」定义；
//   · 当前连击：`LocalCalendar` 本来就转取 `LocalInsight.motivation()`（SC-09）；
//   · 正确率：本次窗口内的 `LocalDb.attemptsForRoute()` 记录，与学情页同一批数据；
//   · 笔记：`LocalNotes.allNotes()`（含标注），与笔记页同一口径；
//   · 掌握：`LocalInsight.overview()` 的分布，与学情页同源。
//
// 红线：**不足 7 天不硬凑**——窗口内活跃天数不足 7 天时不生成「年报」，
// 由界面显示「再学几天再来」，不用一个漂亮的空报表骗人。
import 'local_calendar.dart';
import 'local_db.dart';
import 'local_insight.dart';
import 'local_notes.dart';

class LocalYearReview {
  LocalYearReview._();

  /// 窗口：53 周 ≈ 一年（`studyCalendar` 的上限）。
  static const int weeks = 53;

  /// 少于这么多活跃天数就当年报没意义。
  static const int minDays = 7;

  static DateTime? _time(dynamic v) => LocalCalendar.timestampOf(v);

  static Future<Map<String, dynamic>> build(
    String routeId, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final cal = await LocalCalendar.studyCalendar(routeId, weeks: weeks, now: at);
    final days = ((cal['days'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final startDate = '${cal['start_date'] ?? ''}';
    final endDate = '${cal['end_date'] ?? ''}';
    final startAt = DateTime.tryParse(startDate) ??
        DateTime(at.year - 1, at.month, at.day);

    var longest = 0;
    var run = 0;
    for (final d in days) {
      final n = (d['count'] as num?)?.toInt() ?? 0;
      if (n > 0) {
        run += 1;
        if (run > longest) longest = run;
      } else {
        run = 0;
      }
    }

    // 作答记录只数窗口内的：窗口外的老记录不属于这一年。
    final attempts = <Map<String, dynamic>>[];
    for (final a in LocalDb.attemptsForRoute(routeId)) {
      final t = _time(a['created_at']);
      if (t == null || t.isBefore(startAt)) continue;
      attempts.add(a);
    }
    final correct = attempts.where((a) => a['is_correct'] == true).length;
    final rate = attempts.isEmpty ? null : correct / attempts.length;

    var notes = 0;
    var noteWorks = <String>{};
    final byWork = <String, int>{};
    try {
      for (final n in await LocalNotes.allNotes()) {
        final t = _time(n['created_at']);
        if (t == null || t.isBefore(startAt)) continue;
        notes += 1;
        final work = '${n['work'] ?? ''}'.trim();
        if (work.isEmpty) continue;
        noteWorks.add(work);
        byWork[work] = (byWork[work] ?? 0) + 1;
      }
    } catch (_) {
      // 笔记读不到不影响其余数字，界面据此不显示笔记卡。
    }
    final topWorks = byWork.entries.toList()
      ..sort((a, b) {
        final c = b.value.compareTo(a.value);
        return c != 0 ? c : a.key.compareTo(b.key);
      });

    Map<String, dynamic> overview = const {};
    try {
      overview = LocalInsight.overview(routeId);
    } catch (_) {
      overview = const {};
    }

    final active = (cal['active_days'] as num?)?.toInt() ?? 0;
    return {
      'route_id': routeId,
      'start_date': startDate,
      'end_date': endDate,
      'weeks': (cal['weeks'] as num?)?.toInt() ?? weeks,
      'active_days': active,
      'longest_streak': longest,
      'streak_days': (cal['streak_days'] as num?)?.toInt() ?? 0,
      'attempts': attempts.length,
      'correct': correct,
      'accuracy': rate,
      'notes': notes,
      'note_works': noteWorks.length,
      'top_works': [
        for (final e in topWorks.take(3)) {'work': e.key, 'count': e.value},
      ],
      'mastered': (overview['mastered'] as num?)?.toInt() ?? 0,
      'assessed_nodes': (overview['assessed_nodes'] as num?)?.toInt() ?? 0,
      'total_nodes': (overview['total_nodes'] as num?)?.toInt() ?? 0,
      // 不足 7 天：界面显示「再学几天」，不生成漂亮空报表。
      'available': active >= minDays,
    };
  }
}
