// 学习日历（A1）：把「哪天做过什么」摊在一张热力图上，并预看接下来 7 天的复习负荷。
//
// 为什么需要它：学情页给的是「现在什么状态」（掌握分布、保持率、错因），
// 却说不清「我到底坚持了几天、最近是不是断了」。连续天数只有一个数字，
// 断一天就归零，看不出节奏；复习到期数只有「今天几个」，看不出哪天会堆起来。
//
// 数据全部来自本机已有记录，不新建任何「打卡」概念：
//   · 测验：`LocalDb.tests` 的 `created_at`（一次交卷算一次活动）
//   · 复习：掌握记录里每个知识点的 `last_reviewed_at`
//   · 笔记：笔记/标色的 `created_at`（含跨著作的全部标注）
//   · 打卡：`LocalDb.plans` 里各计划的 `check_ins[].date`
//
// 口径：**学习日按设备本地日**算，与 `LocalInsight.streakOf` 一致（D199）。
// 打卡日期是东八区的 `YYYY-MM-DD` 字符串（与后端 plan 同口径），直接当本地日键用。
import 'local_db.dart';
import 'local_insight.dart';
import 'local_mastery.dart';
import 'local_notes.dart';

class LocalCalendar {
  LocalCalendar._();

  /// 热力图的色阶数（0 = 没活动，1..4 = 逐渐加深）。
  static const int levelMax = 4;

  /// 默认看 12 周（约三个月）：再长一屏放不下，也没人靠这个看半年前。
  static const int defaultWeeks = 12;

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// 本地日键 `YYYY-MM-DD`（与 `LocalPlans.today()` 的字符串形状一致）。
  static String dayKey(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  /// 记录时间戳的公共解析（年报复用，别在两处各写一套 `tryParse`）。
  static DateTime? timestampOf(dynamic v) => _parseTime(v);

  static DateTime? _parseTime(dynamic v) {
    if (v is String && v.isNotEmpty) {
      final dt = DateTime.tryParse(v);
      if (dt == null) return null;
      return dt.toLocal();
    }
    if (v is num) {
      final ms = v.toInt();
      if (ms <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return null;
  }

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// 学习日历 + 未来 7 天复习负荷。
  ///
  /// 返回（全部 snake_case，与联网版同形）：
  /// ```
  /// {
  ///   route_id, weeks, start_date, end_date, today,
  ///   days: [{date, count, level, quiz, review, note, checkin}],
  ///   max_count, active_days, total_count, streak_days,
  ///   load: [{date, due, label}],       // 未来 7 天（含今天）
  ///   load_total, load_peak,
  /// }
  /// ```
  static Future<Map<String, dynamic>> studyCalendar(
    String routeId, {
    int weeks = defaultWeeks,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    // 上限 53 周：学习年报（A4）要用一年窗口；热力图自身仍默认 12 周。
    final wk = weeks.clamp(4, 53);
    final today = _dayOf(at);
    final start = today.subtract(Duration(days: wk * 7 - 1));

    // date -> 分类计数（只保留窗口内的）
    final cells = <String, Map<String, int>>{};
    for (var i = 0; i < wk * 7; i++) {
      cells[dayKey(start.add(Duration(days: i)))] = {
        'quiz': 0,
        'review': 0,
        'note': 0,
        'checkin': 0,
      };
    }
    void bump(String key, String kind) {
      final c = cells[key];
      if (c == null) return; // 窗口外的旧记录不画
      c[kind] = (c[kind] ?? 0) + 1;
    }

    // ① 测验：一次交卷算一次活动
    for (final e in LocalDb.tests.entries) {
      final t = e.value;
      if (t is! Map) continue;
      if ('${t['route_id'] ?? routeId}' != routeId) continue;
      final dt = _parseTime(t['created_at']);
      if (dt == null) continue;
      bump(dayKey(dt), 'quiz');
    }

    // ② 复习：每个知识点最近一次复习算这天复习过一次
    for (final e in LocalDb.masteryFor(routeId).entries) {
      final rec = e.value;
      if (rec is! Map) continue;
      final dt = _parseTime(rec['last_reviewed_at']);
      if (dt == null) continue;
      bump(dayKey(dt), 'review');
    }

    // ③ 笔记（跨著作，不按路线筛：写下的是同一双手）
    try {
      final notes = await LocalNotes.allNotes();
      for (final n in notes) {
        final dt = _parseTime(n['created_at']);
        if (dt == null) continue;
        bump(dayKey(dt), 'note');
      }
    } catch (_) {
      // 笔记读不到不影响日历其余部分
    }

    // ④ 计划打卡
    final items = LocalDb.plans['items'];
    if (items is Map) {
      for (final p in items.values) {
        if (p is! Map) continue;
        for (final c in (p['check_ins'] as List? ?? const [])) {
          if (c is! Map) continue;
          final d = '${c['date'] ?? ''}';
          if (d.length >= 10) bump(d.substring(0, 10), 'checkin');
        }
      }
    }

    final days = <Map<String, dynamic>>[];
    var maxCount = 0;
    var activeDays = 0;
    var total = 0;
    for (var i = 0; i < wk * 7; i++) {
      final date = dayKey(start.add(Duration(days: i)));
      final c = cells[date]!;
      final count = c.values.fold<int>(0, (a, b) => a + b);
      if (count > 0) activeDays++;
      total += count;
      if (count > maxCount) maxCount = count;
      days.add({
        'date': date,
        'count': count,
        'quiz': c['quiz'],
        'review': c['review'],
        'note': c['note'],
        'checkin': c['checkin'],
      });
    }
    // 色阶在拿到 maxCount 之后再定：同一份数据每次算出同一档（确定性）。
    for (final d in days) {
      final n = (d['count'] as int?) ?? 0;
      // 最少 1 档、最多 levelMax 档：以 maxCount 为顶档，中间线性分摊。
      // 旧写法用 `~/ maxCount` 会让顶档永远差一档（maxCount>1 时到不了第 4 档）。
      d['level'] = n <= 0
          ? 0
          : (maxCount <= 1
                  ? 1
                  : 1 + ((n - 1) * (levelMax - 1)) ~/ (maxCount - 1))
              .clamp(1, levelMax);
    }

    return {
      'route_id': routeId,
      'weeks': wk,
      'start_date': dayKey(start),
      'end_date': dayKey(today),
      'today': dayKey(today),
      'days': days,
      'max_count': maxCount,
      'active_days': activeDays,
      'total_count': total,
      'streak_days': _streak(routeId),
      'load': _load(routeId, today),
      'load_total': _loadTotal(routeId, today),
      'load_peak': _loadPeak(routeId, today),
    };
  }

  /// 连续天数只认学情页那一个数（SC-09），不在这里另算一套。
  static int _streak(String routeId) {
    try {
      final m = LocalInsight.motivation(routeId);
      return (m['streak_days'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// 未来 7 天（含今天）的复习负荷预测。
  ///
  /// 只数**有明确 `next_review_at` 的知识点**：没有下次复习时间的（刚学、还没
  /// 安排）无法预测，宁可不画，也不拿「平均每天几个」凑数。
  static List<Map<String, dynamic>> _load(String routeId, DateTime today) {
    final buckets = <String, int>{};
    for (var i = 0; i < 7; i++) {
      buckets[dayKey(today.add(Duration(days: i)))] = 0;
    }
    try {
      final status = LocalMastery.reviewStatus(routeId);
      for (final it in (status['items'] as List? ?? const [])) {
        if (it is! Map) continue;
        final dt = _parseTime(it['next_review_at']);
        if (dt == null) continue;
        final key = dayKey(dt);
        if (!buckets.containsKey(key)) continue;
        buckets[key] = buckets[key]! + 1;
      }
    } catch (_) {
      // 掌握数据读不到：负荷一律 0，日历照旧能看
    }
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < 7; i++) {
      final d = today.add(Duration(days: i));
      final key = dayKey(d);
      out.add({
        'date': key,
        'due': buckets[key] ?? 0,
        'label': i == 0
            ? '今天'
            : i == 1
                ? '明天'
                : '${d.month}/${d.day}',
      });
    }
    return out;
  }

  static int _loadTotal(String routeId, DateTime today) =>
      _load(routeId, today).fold<int>(0, (a, e) => a + ((e['due'] as int?) ?? 0));

  static int _loadPeak(String routeId, DateTime today) {
    var peak = 0;
    for (final e in _load(routeId, today)) {
      final n = (e['due'] as int?) ?? 0;
      if (n > peak) peak = n;
    }
    return peak;
  }
}
