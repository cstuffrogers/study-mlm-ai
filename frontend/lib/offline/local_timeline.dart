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

  /// 一部著作关联的历史事件（带年份），阅读器「关于这本书」用。
  static List<Map<String, dynamic>> eventRowsOfWork(String work) {
    final w = work.trim();
    final out = <Map<String, dynamic>>[];
    for (final e in OfflineContent.timelineEvents) {
      final rel = e['related_works'];
      if (rel is List && rel.any((x) => '$x' == w)) {
        out.add({
          'year': (e['year'] as num?)?.toInt(),
          'title': '${e['title'] ?? ''}',
        });
      }
    }
    out.sort((a, b) {
      final ya = (a['year'] as num?)?.toInt() ?? 0;
      final yb = (b['year'] as num?)?.toInt() ?? 0;
      if (ya != yb) return ya.compareTo(yb);
      return '${a['title']}'.compareTo('${b['title']}');
    });
    return out;
  }

  /// 著作所在年代带；年代待考（`precision == unknown`）或未登记的著作返回 null。
  static Map<String, dynamic>? eraOfWork(String work) {
    final row = OfflineContent.timelineWork(work.trim());
    if (row == null) return null;
    if ('${row['precision'] ?? 'unknown'}' == 'unknown') return null;
    final eraId = '${row['era_id'] ?? ''}';
    if (eraId.isEmpty) return null;
    for (final e in OfflineContent.timelineEras) {
      if ('${e['id']}' == eraId) return e;
    }
    return null;
  }

  /// 「同期在写什么」（D262）：同一**年代带**里、除自己以外的其他著作。
  ///
  /// 为什么按年代带而不是按 ±N 年：语料里的年代本身是分档记载的
  /// （`exact/approx/decade/unknown`），跨档凑「前后五年」等于替用户推定年份，
  /// 那是 D8 明令不许的。年代带是内容层已有的分档，边界就是档的边界，
  /// 界面把年代带标签一起显示出来，用户看到的就是「1840s 里还有这些」。
  ///
  /// 只从**已登记年代**的著作里挑（`precision == unknown` 的排除），
  /// 保证界面上每个书名都带得出年份；自己年代待考时返回空（没有同期可说）。
  /// 排序：与该著作年代距离近的在前，同距离按年份、再按书名，保证每次一致。
  static List<Map<String, dynamic>> contemporariesOfWork(
    String work, {
    int limit = 3,
  }) {
    final row = OfflineContent.timelineWork(work.trim());
    if (row == null || limit <= 0) return const [];
    if ('${row['precision'] ?? 'unknown'}' == 'unknown') return const [];
    final self = '${row['work'] ?? ''}';
    final eraId = '${row['era_id'] ?? ''}';
    if (eraId.isEmpty) return const [];
    final year = (row['year_start'] as num?)?.toInt() ?? 0;
    final others = <Map<String, dynamic>>[];
    for (final w in OfflineContent.worksInEra(eraId)) {
      final name = '${w['work'] ?? ''}';
      if (name.isEmpty || name == self) continue;
      if ('${w['precision'] ?? 'unknown'}' == 'unknown') continue;
      others.add(w);
    }
    others.sort((a, b) {
      final da = ((a['year_start'] as num?)?.toInt() ?? 0) - year;
      final db = ((b['year_start'] as num?)?.toInt() ?? 0) - year;
      if (da.abs() != db.abs()) return da.abs().compareTo(db.abs());
      if (da != db) return da.compareTo(db);
      return '${a['work']}'.compareTo('${b['work']}');
    });
    // 与 `year` 的距离近的在前，同距离按年份、再按书名，保证每次一致。
    return others.length <= limit ? others : others.sublist(0, limit);
  }
}
