// 单机版概念图谱（spec 002 US2）
//
// 与 `backend/services/concept_graph_service.py` 同口径：
//   · 图谱 = 概念节点 + **有出处**的边；无出处的边在内容层就被排除了；
//   · 详情里的原文引用必须从真实分片文本里截取（不改写、不补写），
//     截不到就不返回这条出处（宁缺勿造）；
//   · `camp == criticized` 的概念是【批判对象·非借鉴】，界面必须带标记，
//     否则用户会把被批判的立场当成结论学走。
//
// 图谱**不复用** `knowledge.json` 的知识点数据：那是「章节 → 考点」索引，
// 两者粒度与用途不同（research.md D5/D6）。
import 'offline_content.dart';

class LocalConcepts {
  LocalConcepts._();

  static const int maxQuote = 160;

  static Future<void> ensure() => OfflineContent.ensureConceptGraph();

  static bool get available => OfflineContent.conceptGraphAvailable;

  static Map<String, dynamic> stats() => {
    'concepts': OfflineContent.graphConcepts.length,
    'relations': OfflineContent.conceptRelations.length,
    'categories': OfflineContent.conceptCategories.length,
  };

  /// 完整图谱。可按分类 / 立场 / 关键词过滤（过滤只影响节点与端点都在集合内的边）。
  static Map<String, dynamic> graph({
    String category = '',
    String camp = '',
    String q = '',
  }) {
    final term = q.trim().toLowerCase();
    final concepts = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      if (category.isNotEmpty && c['category'] != category) continue;
      if (camp.isNotEmpty && c['camp'] != camp) continue;
      if (term.isNotEmpty) {
        final hay = '${c['name']} ${c['definition']}'.toLowerCase();
        if (!hay.contains(term)) continue;
      }
      concepts.add(Map<String, dynamic>.from(c));
    }
    final ids = {for (final c in concepts) '${c['id']}'};
    final relations = [
      for (final r in OfflineContent.conceptRelations)
        if (ids.contains('${r['from']}') && ids.contains('${r['to']}'))
          Map<String, dynamic>.from(r),
    ];
    return {
      'concepts': concepts,
      'relations': relations,
      'categories': OfflineContent.conceptCategories,
      'relation_types': OfflineContent.conceptRelationTypes,
      'stats': stats(),
    };
  }

  /// 搜索：名称精确 > 前缀 > 包含（名称或定义）。空查询返回空列表。
  static Map<String, dynamic> search(String q) {
    final term = q.trim();
    if (term.isEmpty) return {'items': <dynamic>[], 'total': 0};
    final exact = <Map<String, dynamic>>[];
    final prefix = <Map<String, dynamic>>[];
    final contains = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      final name = '${c['name']}';
      final row = {
        'id': c['id'],
        'name': name,
        'category': c['category'],
        'camp': c['camp'] ?? 'primary',
      };
      if (name == term) {
        exact.add(row);
      } else if (name.startsWith(term)) {
        prefix.add(row);
      } else if (name.contains(term) ||
          '${c['definition'] ?? ''}'.contains(term)) {
        contains.add(row);
      }
    }
    final items = [...exact, ...prefix, ...contains];
    return {'items': items, 'total': items.length};
  }

  static Map<String, dynamic>? byName(String name) {
    final term = name.trim();
    if (term.isEmpty) return null;
    final direct = OfflineContent.concept(term);
    if (direct != null) return direct;
    for (final c in OfflineContent.graphConcepts) {
      if ('${c['name']}' == term) return c;
    }
    return null;
  }

  static List<Map<String, dynamic>> neighbors(String conceptId) {
    final out = <Map<String, dynamic>>[];
    for (final r in OfflineContent.conceptRelations) {
      final from = '${r['from']}';
      final to = '${r['to']}';
      if (from != conceptId && to != conceptId) continue;
      final otherId = from == conceptId ? to : from;
      final other = OfflineContent.concept(otherId);
      if (other == null) continue;
      out.add({
        'id': other['id'],
        'name': other['name'],
        'category': other['category'],
        'camp': other['camp'] ?? 'primary',
        'type': r['type'],
        'label': r['label'],
        'note': r['note'] ?? '',
        'direction': from == conceptId ? 'out' : 'in',
        'source': r['source'],
      });
    }
    return out;
  }

  /// 原文用词别名：概念名与原著表述不一致时（如教材说「能动的反映论」、原文写
  /// 「能动的革命的反映论」），引用按别名去同一段里找那句话，不编造、不改写。
  static List<String> aliasesOf(String name) {
    final raw = OfflineContent.conceptGraph['aliases'];
    if (raw is Map) {
      final v = raw[name];
      if (v is List) return v.map((e) => '$e').toList();
    }
    return const [];
  }

  static String _termIn(String text, String name, List<String> aliases) {
    if (name.isEmpty) return '';
    if (text.contains(name)) return name;
    for (final a in aliases) {
      if (a.isNotEmpty && text.contains(a)) return a;
    }
    return '';
  }

  /// 从真实分片里截取包含概念名的句子（不改写）。截不到返回空串。
  static String _quote(Map<String, dynamic> chunk, String name,
      [List<String> aliases = const []]) {
    final raw = '${chunk['text'] ?? ''}'
        .replaceAll('\r', '')
        .replaceAll('\n', '');
    final text = raw.trim();
    if (text.isEmpty) return '';
    final term = _termIn(text, name, aliases);
    if (term.isEmpty) return '';
    final sentences = text.split(RegExp('(?<=[。！？；!?;])'));
    for (final s0 in sentences) {
      final s = s0.trim();
      if (s.isEmpty || !s.contains(term)) continue;
      if (s.length <= maxQuote) return s;
      final i = s.indexOf(term);
      final start = i - maxQuote ~/ 2 < 0 ? 0 : i - maxQuote ~/ 2;
      return '${start > 0 ? '……' : ''}'
          '${s.substring(start, (start + maxQuote).clamp(0, s.length))}……';
    }
    final i = text.indexOf(term);
    if (i < 0) return '';
    final start = i - 40 < 0 ? 0 : i - 40;
    final end = (start + maxQuote).clamp(0, text.length);
    return '${start > 0 ? '……' : ''}${text.substring(start, end)}';
  }

  static Map<String, dynamic> _locator(Map<String, dynamic> chunk) => {
    'work': chunk['source'] ?? '',
    'section': chunk['source_location'] ?? '',
    'para': chunk['paragraph_id'] ?? '',
  };

  /// 概念详情：定义 + 双向邻居 + 真实出处。
  /// `sources` 最多 5 条（概念自身出处优先，再补关系的出处），去重。
  static Future<Map<String, dynamic>?> detail(String nameOrId) async {
    final concept = byName(nameOrId) ?? OfflineContent.concept(nameOrId.trim());
    if (concept == null) return null;
    final name = '${concept['name']}';
    final sources = <Map<String, dynamic>>[];
    final seen = <String>{};

    final ownId = '${concept['source_chunk_id'] ?? ''}';
    if (ownId.isNotEmpty) {
      await OfflineContent.ensureChunkForId(ownId);
      final chunk = OfflineContent.chunk(ownId);
      if (chunk != null) {
        final quote = _quote(chunk, name, aliasesOf(name));
        if (quote.isNotEmpty) {
          seen.add(ownId);
          sources.add({
            'chunk_id': ownId,
            'quote': quote,
            'locator': _locator(chunk),
          });
        }
      }
    }
    for (final nb in neighbors('${concept['id']}')) {
      if (sources.length >= 5) break;
      final cid = '${nb['source'] ?? ''}';
      if (cid.isEmpty || seen.contains(cid)) continue;
      await OfflineContent.ensureChunkForId(cid);
      final chunk = OfflineContent.chunk(cid);
      if (chunk == null) continue;
      final quote = _quote(chunk, '${nb['name']}', aliasesOf('${nb['name']}'));
      if (quote.isEmpty) continue;
      seen.add(cid);
      sources.add({
        'chunk_id': cid,
        'quote': quote,
        'locator': _locator(chunk),
      });
    }
    return {
      'concept': Map<String, dynamic>.from(concept),
      'neighbors': neighbors('${concept['id']}'),
      'sources': sources,
    };
  }
}
