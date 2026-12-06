// D236：概念图谱「原文出处」必须真的对得上（D236 深度审计的回归门禁）
//
// 审计发现：53 个概念里 16 个、64 条关系里 50 条的出处根本不含该概念名，
// 详情页于是引用了一段与概念无关的话。修复后这里钉住三条：
//   · 每个概念详情的第一条出处必须就是它自己的出处分片；
//   · 引用文本必须真的出现在该分片正文里（去换行后逐字比对，不改写不补写）；
//   · 原著用词与教学口径不一致时靠 `aliases` 认同一段原文，而不是改概念名。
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

  test('别名表已随资产导出（用于承认原文同义表述）', () {
    expect(LocalConcepts.aliasesOf('能动的反映论'), isNotEmpty);
    expect(LocalConcepts.aliasesOf('打碎旧国家机器'), isNotEmpty);
    expect(LocalConcepts.aliasesOf('物质'), isEmpty);
    final all = LocalConcepts.aliasesOf('矛盾的普遍性与特殊性');
    expect(all, contains('矛盾的普遍性'));
  });

  test('每个概念详情的第一条出处都是它自己的分片', () async {
    final concepts = OfflineContent.graphConcepts;
    expect(concepts.length, greaterThanOrEqualTo(55));
    final bad = <String>[];
    for (final c in concepts) {
      final name = '${c['name']}';
      final d = await LocalConcepts.detail(name);
      final sources = (d?['sources'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      if (sources.isEmpty) {
        bad.add('$name：没有任何原文出处');
        continue;
      }
      if ('${sources.first['chunk_id']}' != '${c['source_chunk_id']}') {
        bad.add('$name：首条出处是 ${sources.first['chunk_id']}，应为 ${c['source_chunk_id']}');
      }
    }
    expect(bad, isEmpty);
  });

  test('引用文本逐字来自真实分片（不改写、不补写）', () async {
    final concepts = OfflineContent.graphConcepts;
    final missing = <String>[];
    for (final c in concepts) {
      final name = '${c['name']}';
      final d = await LocalConcepts.detail(name);
      final sources = (d?['sources'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      for (final s in sources) {
        final cid = '${s['chunk_id']}';
        await OfflineContent.ensureChunkForId(cid);
        final chunk = OfflineContent.chunk(cid);
        final text = '${chunk?['text'] ?? ''}'
            .replaceAll('\r', '')
            .replaceAll('\n', '')
            .trim();
        var quote = '${s['quote']}'.trim();
        if (quote.startsWith('……')) quote = quote.substring(2);
        if (quote.endsWith('……')) quote = quote.substring(0, quote.length - 2);
        if (!text.contains(quote)) missing.add('$name @ $cid');
      }
    }
    expect(missing, isEmpty);
  });

  test('原著用词不同的概念也能引到真实原句', () async {
    final aliased = <String, String>{
      '能动的反映论': '反映论',
      '打碎旧国家机器': '国家机器',
      '灌输论': '灌输',
      '矛盾的普遍性与特殊性': '矛盾',
    };
    for (final entry in aliased.entries) {
      final d = await LocalConcepts.detail(entry.key);
      final sources = (d?['sources'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      expect(sources, isNotEmpty, reason: '${entry.key} 没有出处');
      expect('${sources.first['quote']}', contains(entry.value),
          reason: '${entry.key} 的首条引用不含预期原文用词');
    }
  });
}
