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
    final aliases = LocalConcepts.aliasesOf(term0);
    final terms = [term0, ...aliases];
    await OfflineContent.ensureChunks();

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
      picked.add({'work': e.key, 'count': e.value.length, 'chunks': chunks});
    }
    // 展示顺序按著作名，便于同一个人顺着读（热度只用来**选**哪几部）。
    picked.sort((a, b) => '${a['work']}'.compareTo('${b['work']}'));

    return {
      'name': term0,
      'aliases': aliases,
      'found': picked.isNotEmpty,
      'scanned': scanned,
      'works': picked,
      'total': total,
    };
  }
}
