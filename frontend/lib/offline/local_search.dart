// 单机版全文检索（spec 002 US5）
//
// 与 `backend/services/search_service.py` 是**同一套算法**（逐行对齐，D-搜索口径）：
// 语料是导出时拼好的整块正文（`assets/offline/search_corpus.txt`，分片之间用
// U+0001 分隔），定位表 `search_index.json` 第 i 行对应第 i 段。检索时在
// 每段正文上做子串查找，不做分词、不建倒排。
//
// 为什么不做倒排：全库正文 5.76 MB，2-gram 倒排压完 17.6 MB、1-gram 8.1 MB
// 且 267 万条目常驻内存，都比「扫一遍」更贵；直线扫描还是短语精确匹配，
// 不会因为词表缺词而漏检（详见 research.md D10/D11）。
//
// 匹配规则（与后端一致，改动必须两边一起改）：
//   1. 查询去首尾空白、内部连续空白折叠为一个空格，长度 > 50 截断，大小写折叠；
//   2. 空查询 → total=0、items=[]（不报错）；
//   3. 以「分片」为单位聚合命中，score = 该片命中次数，按 score 降序，
//      同分保持库内顺序；
//   4. 片段 = 命中位置前后各 30 字，越界补「……」，hit_spans 是相对片段的
//      [起, 止) 偏移。
import 'offline_content.dart';

class LocalSearch {
  LocalSearch._();

  static const int maxQuery = 50;
  static const int maxLimit = 200;
  static const int defaultLimit = 50;
  static const int context = 30;

  static List<String>? _segments;
  static List<String>? _hay;
  static List<List>? _rows;
  static List<String> _works = const [];
  static String _scope = 'all_text';

  static Future<void> ensure() async {
    if (_segments != null) return;
    await OfflineContent.ensureSearchIndex();
    final corpus = OfflineContent.searchCorpus;
    // 分隔符是 U+0001，正文里不会出现，split 不会把一段拆成两段。
    _segments = corpus.isEmpty
        ? const []
        : corpus.split(String.fromCharCode(1));
    _rows = OfflineContent.searchChunkRows;
    _works = OfflineContent.searchWorks;
    final scope = '${OfflineContent.searchIndex['scope'] ?? 'all_text'}';
    _scope = scope.isEmpty ? 'all_text' : scope;
    _hay = [for (final s in _segments!) s.toLowerCase()];
  }

  /// 与后端 `normalize()` 等价。
  static String normalize(String q) {
    var term = q.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (term.length > maxQuery) term = term.substring(0, maxQuery);
    return term.toLowerCase();
  }

  static bool get available => (OfflineContent.searchCorpus).isNotEmpty;

  static int get indexedChunks => _rows?.length ?? 0;

  static String get scope => _scope;

  static Map<String, dynamic> get status => {
    'ready': available,
    'mode': 'blob',
    'indexed_chunks': indexedChunks,
    'scope': _scope,
    'build_version': '',
  };

  static int _count(String hay, String needle) {
    if (needle.isEmpty) return 0;
    var n = 0;
    var i = hay.indexOf(needle);
    while (i != -1) {
      n++;
      i = hay.indexOf(needle, i + needle.length);
    }
    return n;
  }

  static String _workName(List row) {
    final idx = (row[0] as num?)?.toInt() ?? -1;
    return idx >= 0 && idx < _works.length ? _works[idx] : '';
  }

  static List<dynamic> _snippet(String text, int pos, int qlen) {
    final start = pos - context < 0 ? 0 : pos - context;
    final end = pos + qlen + context > text.length
        ? text.length
        : pos + qlen + context;
    final head = start > 0 ? '……' : '';
    final tail = end < text.length ? '……' : '';
    final body = text.substring(start, end).replaceAll('\n', ' ');
    final hitFrom = head.length + (pos - start);
    return [
      head + body + tail,
      [
        [hitFrom, hitFrom + qlen],
      ],
    ];
  }

  /// 检索。`work` 为空表示不按著作过滤；`limit` 上限 200。
  static Map<String, dynamic> search(
    String q, {
    String work = '',
    int limit = defaultLimit,
    int offset = 0,
  }) {
    final term = normalize(q);
    if (term.isEmpty) {
      return {'query': '', 'total': 0, 'scope': _scope, 'items': <dynamic>[]};
    }
    final segs = _segments ?? const <String>[];
    final rows = _rows ?? const <List>[];
    final lim = limit.clamp(1, maxLimit);
    final off = offset < 0 ? 0 : offset;
    final matched = <Map<String, dynamic>>[];
    for (var i = 0; i < segs.length && i < rows.length; i++) {
      final row = rows[i];
      if (work.isNotEmpty && work != _workName(row)) continue;
      final hay = _hay?[i] ?? segs[i].toLowerCase();
      final hits = _count(hay, term);
      if (hits == 0) continue;
      final pos = hay.indexOf(term);
      final snip = _snippet(segs[i], pos, term.length);
      matched.add({
        'chunk_id': '${row[2]}',
        'work': _workName(row),
        'section': '${row[1]}',
        'para': '',
        'snippet': snip[0],
        'hit_spans': snip[1],
        'score': hits.toDouble(),
        '_order': i,
      });
    }
    // Dart 的 List.sort 不稳定，显式带上 _order 保序（与后端 stable sort 同结果）。
    matched.sort((a, b) {
      final c = (b['score'] as double).compareTo(a['score'] as double);
      return c != 0 ? c : (a['_order'] as int).compareTo(b['_order'] as int);
    });
    final total = matched.length;
    final slice = matched.skip(off).take(lim).map((e) {
      final m = Map<String, dynamic>.from(e)..remove('_order');
      return m;
    }).toList();
    return {'query': term, 'total': total, 'scope': _scope, 'items': slice};
  }

  /// `paragraph_id` 只能从原文分片里拿（语料里不含它），因此命中页的
  /// 定位信息在**渲染前**补一次：只加载命中页涉及的那几部著作，不是全库。
  static Future<List<Map<String, dynamic>>> withParagraphs(
    List<Map<String, dynamic>> items,
  ) async {
    final works = {for (final it in items) '${it['work']}'.trim()}
      ..removeWhere((w) => w.isEmpty);
    await Future.wait([
      for (final w in works) OfflineContent.ensureChunksForWork(w),
    ]);
    return [
      for (final it in items)
        {
          ...it,
          'para':
              '${OfflineContent.chunk('${it['chunk_id']}')?['paragraph_id'] ?? ''}',
        },
    ];
  }
}
