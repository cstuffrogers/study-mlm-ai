// D222：概念图谱（spec 002 US2）
//
// 内容口径的几条硬要求，全部在这里钉住：
//   · 边必须有真实出处（`source` 指向存在的分片），凭空连的边不许入库；
//   · 被批判的立场必须带 `camp=criticized`，界面才能标【批判对象·非借鉴】；
//   · 详情的「原文出处」是从真实分片**截取**的原句（含概念名），
//     截不到就没有出处 —— 宁缺勿造；
//   · 过滤后的子图不保留「一端被滤掉」的边。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await LocalConcepts.ensure();
  });

  test('图谱规模与统计口径一致', () {
    final g = LocalConcepts.graph();
    final concepts = (g['concepts'] as List).cast<Map<String, dynamic>>();
    final relations = (g['relations'] as List).cast<Map<String, dynamic>>();
    expect(concepts, isNotEmpty);
    expect(relations, isNotEmpty);
    final stats = LocalConcepts.stats();
    expect(stats['concepts'], concepts.length);
    expect(stats['relations'], relations.length);
  });

  test('每条关系都有真实出处分片', () async {
    for (final r in OfflineContent.conceptRelations) {
      final src = '${r['source'] ?? ''}';
      expect(src, isNotEmpty, reason: '关系 ${r['from']}→${r['to']} 没有出处');
      await OfflineContent.ensureChunkForId(src);
      expect(OfflineContent.chunk(src), isNotNull,
          reason: '关系出处 $src 不在分片清单里');
    }
  });

  test('关系两端都是已登记的概念', () {
    for (final r in OfflineContent.conceptRelations) {
      expect(OfflineContent.concept('${r['from']}'), isNotNull,
          reason: '未知起点 ${r['from']}');
      expect(OfflineContent.concept('${r['to']}'), isNotNull,
          reason: '未知终点 ${r['to']}');
    }
  });

  test('camp 只有 primary / criticized 两种，批判对象必须能被筛出来', () {
    for (final c in OfflineContent.graphConcepts) {
      expect({'primary', 'criticized'}.contains('${c['camp']}'), isTrue,
          reason: '${c['name']} 的 camp=${c['camp']}');
    }
    final criticized = LocalConcepts.graph(camp: 'criticized');
    final rows = (criticized['concepts'] as List).cast<Map<String, dynamic>>();
    expect(rows.every((c) => c['camp'] == 'criticized'), isTrue);
    for (final r in (criticized['relations'] as List)) {
      final ids = {for (final c in rows) '${c['id']}'};
      expect(ids.contains('${(r as Map)['from']}'), isTrue);
      expect(ids.contains('${r['to']}'), isTrue);
    }
  });

  test('按分类过滤：只剩该分类的节点和两端都在的边', () {
    final cats = OfflineContent.conceptCategories;
    expect(cats, isNotEmpty);
    final cat = cats.first;
    final g = LocalConcepts.graph(category: cat);
    final rows = (g['concepts'] as List).cast<Map<String, dynamic>>();
    expect(rows, isNotEmpty);
    expect(rows.every((c) => c['category'] == cat), isTrue);
    final ids = {for (final c in rows) '${c['id']}'};
    for (final r in (g['relations'] as List)) {
      expect(ids.contains('${(r as Map)['from']}'), isTrue);
      expect(ids.contains('${r['to']}'), isTrue);
    }
  });

  test('搜索：精确命中排在包含命中之前，空查询返回空', () {
    final name = '${OfflineContent.graphConcepts.first['name']}';
    final hit = LocalConcepts.search(name);
    final first = (hit['items'] as List).first as Map;
    expect('${first['name']}', name);
    expect(LocalConcepts.search('   ')['total'], 0);
    expect(LocalConcepts.byName(name), isNotNull);
    expect(LocalConcepts.byName('不存在的概念'), isNull);
  });

  test('邻居是双向的：A→B 的关系在 B 的邻居里标 in', () {
    final r = OfflineContent.conceptRelations.first;
    final out = LocalConcepts.neighbors('${r['from']}');
    expect(out.any((n) => '${n['id']}' == '${r['to']}' && n['direction'] == 'out'),
        isTrue);
    final inbound = LocalConcepts.neighbors('${r['to']}');
    expect(
        inbound.any(
            (n) => '${n['id']}' == '${r['from']}' && n['direction'] == 'in'),
        isTrue);
  });

  test('详情：出处必须是真实分片里含概念名的原句', () async {
    final c = OfflineContent.graphConcepts.firstWhere(
      (x) => '${x['source_chunk_id'] ?? ''}'.isNotEmpty,
    );
    final d = await LocalConcepts.detail('${c['name']}');
    expect(d, isNotNull);
    final sources = (d!['sources'] as List).cast<Map<String, dynamic>>();
    expect(sources, isNotEmpty, reason: '${c['name']} 应有出处');
    expect(sources.length, lessThanOrEqualTo(5));
    for (final s in sources) {
      final quote = '${s['quote']}';
      expect(quote.contains('${c['name']}'), isTrue,
          reason: '引文不含概念名：$quote');
      final chunk = OfflineContent.chunk('${s['chunk_id']}');
      expect(chunk, isNotNull);
      final raw = '${chunk!['text']}'.replaceAll('\n', '').replaceAll('\r', '');
      final bare = quote.replaceAll('……', '');
      expect(raw.contains(bare), isTrue, reason: '引文不是原句：$quote');
      expect(quote.length, lessThanOrEqualTo(LocalConcepts.maxQuote + 8));
    }
  });

  test('详情：未知概念返回 null（不造一个空壳）', () async {
    expect(await LocalConcepts.detail('不存在的概念'), isNull);
  });
}
