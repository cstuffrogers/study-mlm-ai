// D269：《关于费尔巴哈的提纲》6 个真范畴进图谱 —— 单机资产侧的验收。
//
// 背景（报告第十一节）：112 条知识点里 37 条连不上任何概念，其中唯一
// 「该补而没补」的就是《提纲》这 6 条。另外 6 组别名是「教学口径 → 原著用词」
// 的桥，登记上就把原本对不上的知识点接上了。
//
// 钉四件事（对应后端 test_d269_tigang_concepts.py）：
//  1. 6 个概念真的在离线资产里，各有定义与出处；
//  2. 每条知识点都能字面对上自己的概念（导读页的「图谱」按钮就靠这条）；
//  3. 每对都有边（图上点得开，不是孤点）；
//  4. 知识点覆盖数不再回退（112 条里 ≥84 条能对上概念）。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const tigang = {
    '对象性活动': 'CH-MLTH-001',
    '世俗基础': 'CH-MLTH-004',
    '市民社会': 'CH-MLTH-009',
    '人类社会': 'CH-MLTH-009',
    '立脚点': 'CH-MLTH-009',
    '改变世界': 'CH-MLTH-010',
  };

  setUpAll(() async {
    await OfflineContent.ensureMeta();
    await LocalConcepts.ensure();
  });

  test('《提纲》6 个概念都在图谱里，有定义、有出处', () {
    for (final e in tigang.entries) {
      final c = LocalConcepts.byName(e.key);
      expect(c, isNotNull, reason: '图谱里没有「${e.key}」');
      expect('${c!['definition'] ?? ''}'.trim(), isNotEmpty,
          reason: '「${e.key}」没有定义');
      expect('${c['source_chunk_id']}', e.value,
          reason: '「${e.key}」的出处应是提纲原文那一分片');
    }
  });

  test('每个《提纲》概念都至少连着一条边（不是孤点）', () {
    for (final name in tigang.keys) {
      final id = '${LocalConcepts.byName(name)!['id']}';
      final n = LocalConcepts.neighbors(id);
      expect(n, isNotEmpty, reason: '「$name」在图上没有邻居');
    }
  });

  test('《提纲》知识点能字面对上概念（导读「图谱」按钮会出现）', () {
    for (final name in tigang.keys) {
      final hits = LocalConcepts.nodeConcepts(name);
      expect(hits.map((h) => h['name']).toList(), contains(name),
          reason: '知识点「$name」没对上概念');
    }
  });

  test('6 组桥接别名把原来对不上的知识点接上了', () {
    const cases = {
      '社会关系总和': '人的本质',
      '资本主义积累': '资本积累',
      '按劳与按需分配': '按劳分配',
      '交往形式': '生产关系',
      '政权问题': '国家',
      '中国革命两步走': '新民主主义',
    };
    for (final e in cases.entries) {
      final hits = LocalConcepts.nodeConcepts(e.key);
      expect(hits.map((h) => h['name']).toList(), contains(e.value),
          reason: '「${e.key}」应落到「${e.value}」');
    }
  });

  test('知识点覆盖不回退：112 条里能对上概念的 ≥84 条', () {
    var mapped = 0;
    for (final n in OfflineContent.allNodes) {
      if (LocalConcepts.nodeConcepts('${n['name'] ?? ''}').isNotEmpty) mapped++;
    }
    expect(mapped, greaterThanOrEqualTo(84));
    expect(mapped, lessThanOrEqualTo(OfflineContent.allNodes.length));
  });
}
