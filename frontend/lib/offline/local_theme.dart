// 同一主题的多著作段落（B6）
//
// 用户想知道的常常是「同一个概念，别人是怎么讲的」——教材里一句定义，
// 原著里可能写了三页。这一屏把**真实段落**按著作并排列出来，只做并读。
//
// 口径红线：
//   · **不许叫「对照译本 / 对照原文」**：没有做逐句对齐，写成「对照」是夸大。
//     这里的说法是「同一主题在不同著作里的段落」，各段各自独立；
//   · 只列真出现过概念名或原文别名的分片，命中不到就整块不显示（不拿相邻概念凑）；
//   · 每部著作最多取两条（`maxPerWork`），总条数有上限（`maxTotal`），
//     否则「实践」这种词能扫出上百段，页面变成一锅粥。
import 'local_concepts.dart';
import 'local_timeline.dart';
import 'offline_content.dart';

class LocalTheme {
  LocalTheme._();

  static const int maxLen = 180;

  /// 每部著作最多几条（同一本书里挑太多就没得比了）。
  static const int maxPerWork = 2;

  /// 全部著作加起来最多几条。
  static const int maxTotal = 12;

  /// 参与并读的著作上限。
  static const int maxWorks = 8;

  static String _flat(String s) =>
      s.replaceAll('\r', '').replaceAll('\n', '').trim();

  /// 段落里包含 [term] 的第一句（截不到返回空串）。
  static String sentenceWith(String text, String term) {
    if (term.isEmpty) return '';
    final flat = _flat(text);
    if (flat.isEmpty) return '';
    for (final raw in flat.split(RegExp(r'(?<=[。！？；])'))) {
      final s = raw.trim();
      if (s.isEmpty || !s.contains(term)) continue;
      if (s.length <= maxLen) return s;
      final i = s.indexOf(term);
      final start = (i - maxLen ~/ 2).clamp(0, s.length);
      final end = (start + maxLen).clamp(0, s.length);
      return '${start > 0 ? '……' : ''}${s.substring(start, end)}……';
    }
    return '';
  }

  /// 同一主题在不同著作里的段落。
  ///
  /// 返回：
  /// ```
  /// {
  ///   name, aliases, found, scanned,
  ///   works: [{work, count, chunks: [{chunk_id, quote, term, locator:{...}}]}],
  ///   total,
  /// }
  /// ```
  /// `found=false` 时 `works` 为空 —— 界面明说「没有找到其他著作里的段落」。
  static Future<Map<String, dynamic>> paragraphs(
    String name, {
    int maxPer = maxPerWork,
    int maxAll = maxTotal,
  }) async {
    final term0 = name.trim();
    if (term0.isEmpty) {
      return {
        'name': '',
        'aliases': const [],
        'found': false,
        'scanned': 0,
        'works': const [],
        'total': 0,
      };
    }
    // 别名表住在概念图谱里（concepts.json），是懒加载的。这里必须自己 ensure：
    // 「工具 → 同主题并读」是最短的一条进入路径，冷启动直接进来时图谱还没加载，
    // 别名会是空的 —— 结果「必然与偶然」一条都搜不到、另外三对也只剩 1 部著作。
    await LocalConcepts.ensure();
    final aliases = LocalConcepts.aliasesOf(term0);
    await OfflineContent.ensureChunks();

    var terms = [term0, ...aliases];
    final first = _collect(terms, maxPer: maxPer);
    var byWork = first.$1;
    final scanned = first.$2;
    var split = const <String>[];
    if (byWork.isEmpty) {
      // 知识点的标题常是「A与B」这种组合写法，而原文从来不这样连写 ——
      // 整词零命中时拆开各搜一遍，把两路结果并起来；界面会如实说明用了哪几个词。
      final pieces = splitPhrase(term0);
      if (pieces.isNotEmpty) {
        final merged = <String, List<Map<String, dynamic>>>{};
        for (final p in pieces) {
          final one = _collect([p, ...LocalConcepts.aliasesOf(p)], maxPer: maxPer);
          for (final e in one.$1.entries) {
            final bucket = merged.putIfAbsent(e.key, () => []);
            for (final chunk in e.value) {
              if (bucket.length >= maxPer) break;
              if (bucket.any((x) => x['chunk_id'] == chunk['chunk_id'])) {
                continue;
              }
              bucket.add(chunk);
            }
          }
        }
        if (merged.isNotEmpty) {
          byWork = merged;
          split = pieces;
          terms = pieces;
        }
      }
    }

    final works = byWork.entries.toList()
      ..sort((a, b) {
        final c = b.value.length.compareTo(a.value.length);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    final picked = <Map<String, dynamic>>[];
    var total = 0;
    for (final e in works) {
      if (picked.length >= maxWorks || total >= maxAll) break;
      final chunks = <Map<String, dynamic>>[];
      for (final c in e.value) {
        if (total >= maxAll) break;
        chunks.add(c);
        total++;
      }
      if (chunks.isEmpty) continue;
      picked.add({
        'work': e.key,
        'count': e.value.length,
        'chunks': chunks,
        ..._dated(e.key),
      });
    }
    // 展示顺序按著作名，便于同一个人顺着读（热度只用来**选**哪几部）。
    picked.sort((a, b) => '${a['work']}'.compareTo('${b['work']}'));

    return {
      'name': term0,
      'aliases': aliases,
      'found': picked.isNotEmpty,
      'scanned': scanned,
      // 只有整词零命中、靠拆词才找到时才有这几项 —— 界面据此如实说明
      // 「原文没有把整句写出来，下面是按这几个词分别找的」。
      'terms': terms,
      'split': split,
      'works': picked,
      'total': total,
    };
  }

  /// 把「A与B」「A·B」「A、B」「A＝B」这类组合式词条拆成片段（去重、去掉太短的和原词本身）。
  ///
  /// 分隔符里**故意不含「及」**：「普及」的第二个字就是「及」，拿它当分隔符会把
  /// 「普及与提高」拆成「普」「提高」，反而丢掉一半。
  static List<String> splitPhrase(String s) {
    final out = <String>[];
    for (final raw in s.split(RegExp(r'[与·、，,／/＝=]'))) {
      final p = raw.trim();
      if (p.length < 2 || p == s || out.contains(p)) continue;
      out.add(p);
    }
    return out;
  }

  /// 按给定的词表扫一遍全库，返回（按著作分桶的命中，扫过的分片数）。
  static (Map<String, List<Map<String, dynamic>>>, int) _collect(
    List<String> terms, {
    required int maxPer,
  }) {
    final byWork = <String, List<Map<String, dynamic>>>{};
    var scanned = 0;
    for (final c in OfflineContent.allChunksView) {
      scanned++;
      final text = _flat('${c['text'] ?? ''}');
      if (text.isEmpty) continue;
      final term = terms.firstWhere(
        (t) => t.isNotEmpty && text.contains(t),
        orElse: () => '',
      );
      if (term.isEmpty) continue;
      final work = '${c['source'] ?? ''}'.trim();
      if (work.isEmpty) continue;
      final bucket = byWork[work] ??= <Map<String, dynamic>>[];
      if (bucket.length >= maxPer) continue; // 这部书已经够了
      final quote = sentenceWith(text, term);
      if (quote.isEmpty) continue;
      bucket.add({
        'chunk_id': c['id'] ?? '',
        'quote': quote,
        'term': term,
        'locator': {
          'work': work,
          'section': c['source_location'] ?? '',
          'para': c['paragraph_id'] ?? '',
        },
      });
    }
    return (byWork, scanned);
  }

  // ------------------------------------------------------------ 按年代看（A1）
  //
  // 同一份并读结果，换成时间轴排：「阶级」这个词 1844 年怎么说、1872 年怎么说、
  // 1972 年又怎么说。年代不猜：`works_timeline` 里 precision=unknown 的著作
  // 一律进「年代待考」，不硬塞一个年份（D8 红线）。

  /// 一部著作的年代信息（未登记时 year=null、label 空）。
  static Map<String, dynamic> _dated(String work) {
    final row = OfflineContent.timelineWork(work.trim());
    final year = (row?['year_start'] as num?)?.toInt();
    final label = LocalTimeline.yearLabelOf(work);
    return {
      'year': year,
      'year_label': label,
      'precision': row == null ? 'unknown' : '${row['precision'] ?? 'unknown'}',
    };
  }

  /// 把 [paragraphs] 的结果按年代重排：`eras` 从早到晚，`undated` 收年代待考的。
  ///
  /// 每部著作仍最多两条（沿用 `maxPerWork`），全部合计仍受 `maxTotal` 约束 ——
  /// 这一屏看的是「同一个词在不同年代的样子」，不是检索结果列表。
  static Map<String, dynamic> byEra(Map<String, dynamic> data) {
    final works = ((data['works'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final buckets = <int, List<Map<String, dynamic>>>{};
    final undated = <Map<String, dynamic>>[];
    var total = 0;
    for (final w in works) {
      final chunks = (w['chunks'] as List?) ?? const [];
      final year = (w['year'] as num?)?.toInt();
      if (year == null) {
        undated.add(w);
        total += chunks.length;
        continue;
      }
      final left = maxTotal - total;
      if (left <= 0) break;
      final keep = chunks.take(left).toList();
      if (keep.isEmpty) continue;
      total += keep.length;
      final entry = <String, dynamic>{...w, 'chunks': keep};
      (buckets[(year ~/ 10) * 10] ??= <Map<String, dynamic>>[]).add(entry);
    }
    final decades = buckets.keys.toList()..sort();
    final eras = <Map<String, dynamic>>[
      for (final d in decades)
        {
          'decade': d,
          'label': '$d 年代',
          'works': buckets[d]!,
        },
    ];
    return {
      'name': data['name'] ?? '',
      'aliases': data['aliases'] ?? const [],
      'found': eras.isNotEmpty || undated.isNotEmpty,
      'works': works,
      'eras': eras,
      'undated': undated,
      'total': total,
    };
  }
}
