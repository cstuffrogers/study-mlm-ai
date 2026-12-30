// 学习周报（B7）：把最近 7 天的学习活动汇成一页 Markdown，可导出带走。
//
// 为什么需要它：学情页是仪表盘（此刻的状态），计划页是打卡（今天做了没有），
// 而「这周到底学到哪了」既不在任何一个页面，也没法发给别人看。这里只做汇总，
// **不另算一套数字**：每个数都取自各自页面的同一个来源——
//   · 活动天数 / 交卷 / 作答：`LocalDb.tests` + `LocalQuiz.history`
//   · 掌握分布 / 平均保持率 / 待复习：`LocalInsight.overview`
//   · 连续天数：`LocalInsight.motivation`（SC-09，全应用只算这一份）
//   · 未来 7 天负荷：`LocalCalendar`
// 口径不一致的周报比没有周报更糟：用户会拿它跟学情页对不上。
import 'local_calendar.dart';
import 'local_insight.dart';
import 'local_mastery.dart';
import 'local_quiz.dart';
import 'offline_content.dart';

class LocalReport {
  LocalReport._();

  static const int defaultDays = 7;

  static const Map<String, String> levelLabels = {
    'unseen': '未学',
    'beginner': '初学',
    'familiar': '熟悉',
    'proficient': '熟练',
    'mastered': '掌握',
  };

  static const Map<String, String> dimLabels = {
    'materialism': '唯物论',
    'dialectics': '辩证法',
    'epistemology': '认识论',
    'historical_materialism': '历史唯物主义',
    'political_economy': '政治经济学',
  };

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  static bool _within(dynamic raw, DateTime from, DateTime to) {
    if (raw is! String || raw.isEmpty) return false;
    final dt = DateTime.tryParse(raw);
    if (dt == null) return false;
    final t = dt.toLocal();
    return !t.isBefore(from) && !t.isAfter(to);
  }

  /// 汇总最近 [days] 天的数据（默认 7 天，含今天）。
  static Future<Map<String, dynamic>> weekly(
    String routeId, {
    int days = defaultDays,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final today = DateTime(at.year, at.month, at.day);
    final n = days.clamp(1, 31);
    final from = today.subtract(Duration(days: n - 1));
    final to = DateTime(at.year, at.month, at.day, 23, 59, 59);

    final cal = await LocalCalendar.studyCalendar(routeId,
        weeks: (n / 7).ceil().clamp(4, 26), now: at);
    final win = ((cal['days'] as List? ?? const [])
            .whereType<Map>()
            .where((d) {
              final date = '${d['date'] ?? ''}';
              return date.compareTo(_date(from)) >= 0 &&
                  date.compareTo(_date(today)) <= 0;
            })
            .toList())
        .map((d) => d.cast<String, dynamic>())
        .toList();

    var reviewCount = 0;
    var noteCount = 0;
    var checkinCount = 0;
    var activeDays = 0;
    for (final d in win) {
      reviewCount += (d['review'] as int?) ?? 0;
      noteCount += (d['note'] as int?) ?? 0;
      checkinCount += (d['checkin'] as int?) ?? 0;
      if (((d['count'] as int?) ?? 0) > 0) activeDays++;
    }

    final history = LocalQuiz.history(limit: 500);
    final rows = ((history['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .where((r) => _within(r['created_at'], from, to))
            .toList());
    final attempts = rows.length;
    final correct = rows.where((r) => r['is_correct'] == true).length;
    final sectionIds = <String>{};
    for (final r in rows) {
      final sid = '${r['section_id'] ?? ''}';
      if (sid.isNotEmpty) sectionIds.add(sid);
    }

    final ov = LocalInsight.overview(routeId, streakDays: n);
    final dist =
        ((ov['mastery_distribution'] as Map?) ?? const {}).cast<String, dynamic>();
    final due = ((LocalMastery.dueReviews(routeId)).length);
    final load = ((cal['load'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList());
    var loadPeakDay = '';
    var loadPeak = 0;
    for (final l in load) {
      final d = (l['due'] as int?) ?? 0;
      if (d > loadPeak) {
        loadPeak = d;
        loadPeakDay = '${l['label'] ?? ''}';
      }
    }
    final weak = ((ov['weakest_dim'] as Map?) ?? const {}).cast<String, dynamic>();
    final rec = LocalInsight.nextRecommendation(routeId);

    // 只统计**本机收录且有记录**的分解，与学情页的展示顺序一致。
    // D315：等级键必须跟 LocalMastery.kLevels / LocalInsight.overview 的分布键
    // 一致；旧代码写成 introduced，导致初学/熟悉两档在周报里永远显示 0。
    final distText = [
      for (final lv in kLevels) '${levelLabels[lv] ?? lv} ${dist[lv] ?? 0}',
    ].join(' · ');

    return {
      'route_id': routeId,
      'days': n,
      'from': _date(from),
      'to': _date(today),
      'active_days': activeDays,
      'attempts': attempts,
      'correct': correct,
      'accuracy': attempts == 0 ? null : correct / attempts,
      'tests': sectionIds.length,
      'sections': sectionIds.toList()..sort(),
      'review_count': reviewCount,
      'note_count': noteCount,
      'checkin_count': checkinCount,
      'streak_days': (ov['streak_days'] as num?)?.toInt() ?? 0,
      'assessed_nodes': (ov['assessed_nodes'] as num?)?.toInt() ?? 0,
      'total_nodes': (ov['total_nodes'] as num?)?.toInt() ?? 0,
      'mastery_distribution': dist,
      'mastery_text': distText,
      'avg_retention': ov['avg_retention'],
      'due_count': due,
      'weakest_dim': weak,
      'load': load,
      'load_total': (cal['load_total'] as num?)?.toInt() ?? 0,
      'load_peak': loadPeak,
      'load_peak_day': loadPeakDay,
      'recommendation': '${rec['reason'] ?? ''}',
      'generated_at': DateTime.now().toIso8601String(),
    };
  }

  /// 生成周报 Markdown（导出的就是这一份）。
  static Future<String> weeklyMarkdown(String routeId,
      {int days = defaultDays, DateTime? now}) async {
    final r = await weekly(routeId, days: days, now: now);
    final acc = r['accuracy'] as double?;
    final ret = r['avg_retention'];
    final weak = ((r['weakest_dim'] as Map?) ?? const {});
    final b = StringBuffer()
      ..writeln('# 学习周报（${r['from']} ~ ${r['to']}）')
      ..writeln()
      ..writeln('- 学习路线：${routeName(routeId)}')
      ..writeln('- 连续学习：${r['streak_days']} 天')
      ..writeln()
      ..writeln('## 这${r['days']}天做了什么')
      ..writeln()
      ..writeln('- 有学习记录：${r['active_days']} / ${r['days']} 天')
      ..writeln('- 交卷：${r['tests']} 章，作答 ${r['attempts']} 题'
          '${acc == null ? '' : '，正确 ${r['correct']} 题（${(acc * 100).round()}%）'}')
      ..writeln('- 复习过的知识点：${r['review_count']} 个')
      ..writeln('- 新增笔记：${r['note_count']} 条')
      ..writeln('- 计划打卡：${r['checkin_count']} 天')
      ..writeln()
      ..writeln('## 掌握情况')
      ..writeln()
      ..writeln('- 已评估知识点：${r['assessed_nodes']} / ${r['total_nodes']}')
      ..writeln('- 掌握度分布：${r['mastery_text']}')
      ..writeln('- 平均保持率：'
          '${ret is num ? '${(ret.toDouble() * 100).round()}%' : '暂无数据（还没有复习记录）'}')
      ..writeln('- 今天到期复习：${r['due_count']} 个');
    if (weak['dim'] is String && '${weak['dim']}'.isNotEmpty) {
      b.writeln('- 当前短板：${dimLabels['${weak['dim']}'] ?? weak['dim']}'
          '（${(((weak['score'] as num?)?.toDouble() ?? 0) * 100).round()}%）');
    }
    b
      ..writeln()
      ..writeln('## 接下来 7 天的复习负荷')
      ..writeln()
      ..writeln('- 合计 ${r['load_total']} 个到期复习'
          '${r['load_peak'] == 0 ? '' : '，最忙的一天是${r['load_peak_day']}（${r['load_peak']} 个）'}');
    for (final l in (r['load'] as List)) {
      if (l is! Map) continue;
      b.writeln('- ${l['label']}：${l['due']} 个');
    }
    b
      ..writeln()
      ..writeln('## 下一步')
      ..writeln()
      ..writeln('- ${r['recommendation']}');
    if (r['attempts'] == 0 && r['review_count'] == 0 && r['note_count'] == 0) {
      b
        ..writeln()
        ..writeln('> 这一周还没有学习记录。从任意一章的测验开始，下周的周报就会有内容。');
    }
    return b.toString();
  }

  static String fileName([DateTime? now]) {
    final t = now ?? DateTime.now();
    return '学习周报-${t.year}${_two(t.month)}${_two(t.day)}.md';
  }

  /// 周报里出现的路线名（导出时给人看，不写内部 id）。
  static String routeName(String routeId) {
    for (final r in OfflineContent.routes) {
      if ('${r['id'] ?? ''}' == routeId) {
        final name = '${r['name'] ?? ''}'.trim();
        if (name.isNotEmpty) return name;
      }
    }
    return '当前路线';
  }
}
