// 单机版思想史时间线（spec 002 US4）
//
// 内容是**如实年代**：年份只来自 `works_timeline.WORKS` 里人工核对过的登记，
// 未登记的著作 `precision == unknown`，界面显示「年代待考」，绝不为了排整齐
// 去猜一个年份（research.md D8）。因此这里只做读取与分组，不做任何推断。
import 'offline_content.dart';

class LocalTimeline {
  LocalTimeline._();

  /// 精度标签：界面必须按精度说话，`exact` 才写确切年份。
  static const Map<String, String> precisionLabels = {
    'exact': '确年',
    'approx': '约',
    'decade': '年代',
    'unknown': '年代待考',
  };

  static Future<void> ensure() => OfflineContent.ensureWorksTimeline();

  static bool get available => OfflineContent.worksTimelineAvailable;

  static Map<String, dynamic> stats() {
    final works = OfflineContent.timelineWorks;
    return {
      'works_total': works.length,
      'works_dated': works.where((w) => w['precision'] != 'unknown').length,
      'works_unknown': works.where((w) => w['precision'] == 'unknown').length,
      'eras': OfflineContent.timelineEras.length,
      'events': OfflineContent.timelineEvents.length,
    };
  }

  static Map<String, dynamic> worksPayload() => {
    'eras': OfflineContent.timelineEras,
    'works': OfflineContent.timelineWorks,
    'events': OfflineContent.timelineEvents,
    'unknown_era_count': OfflineContent.timelineUnknownCount,
  };

  static Map<String, dynamic> eventsPayload() => {
    'events': OfflineContent.timelineEvents,
  };

  /// 一部著作的年代说法（如「1848 年」「约 1848 年」「1840 年代」「年代待考」）。
  /// 传入任意著作文本，未登记返回空串（调用方就不显示年代行）。
  static String yearLabelOf(String work) {
    final row = OfflineContent.timelineWork(work.trim());
    if (row == null) return '';
    return yearLabel(row);
  }

  static String yearLabel(Map<String, dynamic> row) {
    final precision = '${row['precision'] ?? 'unknown'}';
    final from = (row['year_start'] as num?)?.toInt();
    final to = (row['year_end'] as num?)?.toInt();
    if (precision == 'unknown' || from == null) {
      return precisionLabels['unknown']!;
    }
    if (precision == 'decade') {
      return '${(from ~/ 10) * 10} 年代';
    }
    if (to != null && to != from) {
      return precision == 'approx' ? '约 $from–$to 年' : '$from–$to 年';
    }
    return precision == 'approx' ? '约 $from 年' : '$from 年';
  }

  /// 某年代带里的事件（按年份升序；无年份的事件排在最后）。
  static List<Map<String, dynamic>> eventsInEra(Map<String, dynamic> era) {
    final from = (era['year_from'] as num?)?.toInt() ?? 0;
    final to = (era['year_to'] as num?)?.toInt() ?? 0;
    final out = [
      for (final e in OfflineContent.timelineEvents)
        if (((e['year'] as num?)?.toInt() ?? 0) >= from &&
            ((e['year'] as num?)?.toInt() ?? 0) <= to)
          e,
    ];
    out.sort(
      (a, b) => ((a['year'] as num?)?.toInt() ?? 0).compareTo(
        (b['year'] as num?)?.toInt() ?? 0,
      ),
    );
    return out;
  }

  /// 一部著作关联的历史事件标题（时间线页在著作卡上标注「同期的历史事件」）。
  static List<String> eventsOfWork(String work) {
    final out = <String>[];
    for (final e in OfflineContent.timelineEvents) {
      final rel = e['related_works'];
      if (rel is List && rel.any((w) => '$w' == work)) {
        out.add('${e['title'] ?? ''}');
      }
    }
    return out;
  }
}
