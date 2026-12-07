// D268：四对基本范畴进图谱与词典 —— 单机资产侧的验收。
//
// 钉五件事（对应后端 test_d268_concept_pairs.py）：
//  1. 现象与本质 / 形式与内容 / 必然与偶然 / 可能性与现实性 都在概念资产里，
//     分类是「辩证法」，有定义，不是批判对象；
//  2. 每对至少有两条关系（图上点得开，不像孤点）；
//  3. 第五章的知识点名能字面对上概念 —— 导读页的「图谱」按钮就靠这一条；
//  4. 详情页首条出处就是概念自己的分片，引得出真话（不改写、不编造）；
//  5. 别名要覆盖原著用词（原著写「本质和现象」「形式和内容」，顺序跟我们反过来），
//     并且**搜索范围按别名命得中** —— 词典/图谱内检索、同主题并读都算；
//  6. 冷启动也算数：「工具 → 同主题并读」是最短进入路径，此时概念图谱还没加载，
//     别名表是空的 —— 并读必须自己去 ensure，否则「必然与偶然」一条都搜不到。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_theme.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const pairs = ['现象与本质', '形式与内容', '必然与偶然', '可能性与现实性'];

  setUpAll(() async {
    await OfflineContent.ensureMeta();
    await LocalConcepts.ensure();
  });

  test('四对范畴都在图谱里，属辩证法、有定义、非批判对象', () {
    for (final name in pairs) {
      final c = LocalConcepts.byName(name);
      expect(c, isNotNull, reason: '图谱里没有「$name」');
      expect('${c!['category']}', '辩证法');
      expect('${c['camp'] ?? 'primary'}', 'primary');
      expect('${c['definition'] ?? ''}'.trim(), isNotEmpty);
      expect('${c['source_chunk_id'] ?? ''}', isNotEmpty);
    }
  });

  test('每对范畴至少两条关系', () {
    for (final name in pairs) {
      final c = LocalConcepts.byName(name)!;
      final nb = LocalConcepts.neighbors('${c['id']}');
      expect(nb.length, greaterThanOrEqualTo(2), reason: '「$name」只有 ${nb.length} 条关系');
    }
  });

  test('第五章四个知识点能字面对上概念（「图谱」按钮的触发条件）', () {
    final nodes = OfflineContent.allNodes
        .where((n) => '${n['section_id']}' == 'sec_A_10')
        .toList();
    expect(nodes.length, 4);
    for (final n in nodes) {
      final hits = LocalConcepts.nodeConcepts('${n['name']}');
      expect(hits, isNotEmpty, reason: '「${n['name']}」对不上任何概念');
    }
  });

  test('详情页首条出处是概念自己的分片，且引得出真话', () async {
    for (final name in pairs) {
      final c = LocalConcepts.byName(name)!;
      final d = await LocalConcepts.detail(name);
      final sources =
          (d?['sources'] as List? ?? const []).cast<Map<String, dynamic>>();
      expect(sources, isNotEmpty, reason: '「$name」没有原文出处');
      expect('${sources.first['chunk_id']}', '${c['source_chunk_id']}');
      expect('${sources.first['quote'] ?? ''}'.trim(), isNotEmpty);
    }
  });

  test('别名覆盖原著用词', () {
    expect(LocalConcepts.aliasesOf('现象与本质'), contains('本质和现象'));
    expect(LocalConcepts.aliasesOf('形式与内容'), contains('形式和内容'));
    expect(LocalConcepts.aliasesOf('必然与偶然'), contains('偶然性'));
    expect(LocalConcepts.aliasesOf('可能性与现实性'), contains('现实性'));
  });

  test('按别名搜得到（词典 / 图谱内检索的范围）', () {
    for (final q in ['现象和本质', '本质和现象', '形式和内容', '必然性', '现实性']) {
      final items = (LocalConcepts.search(q)['items'] as List? ?? const [])
          .map((e) => '${(e as Map)['name']}')
          .toList();
      expect(items, isNotEmpty, reason: '搜「$q」没有结果');
    }
    final dialectics = (LocalConcepts.search('辩证法')['items'] as List? ?? const [])
        .map((e) => '${(e as Map)['name']}')
        .toList();
    for (final name in pairs) {
      expect(dialectics, contains(name), reason: '按分类搜应含「$name」');
    }
  });

  test('同主题并读的搜索范围里也找得到段落', () async {
    for (final name in pairs) {
      final d = await LocalTheme.paragraphs(name);
      expect(d['found'], isTrue, reason: '「$name」在并读里找不到段落');
      expect((d['works'] as List? ?? const []).length, greaterThanOrEqualTo(2),
          reason: '「$name」并读只命中 ${(d['works'] as List? ?? const []).length} 部著作');
    }
  });

  test('冷启动（图谱未加载）直接进并读，别名照样有效', () async {
    // 模拟「工具 → 同主题并读」：先把懒加载的概念图谱/别名清空。
    OfflineContent.resetGrowthCacheForTests();
    expect(OfflineContent.conceptGraphAvailable, isFalse,
        reason: '前置条件：图谱应为未加载状态');
    expect(LocalConcepts.aliasesOf('必然与偶然'), isEmpty,
        reason: '前置条件：未加载时别名本来就该是空的');

    final d = await LocalTheme.paragraphs('必然与偶然');
    expect(d['found'], isTrue,
        reason: '冷启动直接进并读，「必然与偶然」搜不到（别名表没加载）');
    expect((d['aliases'] as List? ?? const []).length, greaterThanOrEqualTo(3),
        reason: '并读自己没 ensure 图谱，别名仍是 ${d['aliases']}');
    expect((d['works'] as List? ?? const []).length, greaterThanOrEqualTo(2),
        reason: '冷启动下只命中 ${(d['works'] as List? ?? const []).length} 部著作');
  });
}
