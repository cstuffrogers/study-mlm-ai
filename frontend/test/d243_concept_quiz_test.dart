// P1-7：概念 → 知识点 → 「考这个概念」。
//
// 只认同名与原文别名，不做同现匹配（否则「实践」会把「直观」算成自己的考点）。
// 没有对应考点的概念直说没有，不拿相邻概念的题凑数。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    await LocalConcepts.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
  });

  test('同名知识点才对得上，顺带提及的不算', () {
    final names = LocalConcepts.nodesFor('实践').map((n) => '${n['name']}').toList();
    expect(names, contains('实践'));
    expect(names, isNot(contains('直观')));
  });

  test('别名知识点也算（人的本质 = 社会关系的总和）', () {
    final names = LocalConcepts.nodesFor('人的本质').map((n) => '${n['name']}').toList();
    expect(names, contains('人的本质'));
    expect(names, contains('社会关系的总和'));
  });

  test('没有对应考点的概念如实返回没有', () async {
    expect(LocalConcepts.nodesFor('商品'), isEmpty);
    final plan = await LocalConcepts.quizPlan('商品');
    expect(plan['found'], isFalse);
    expect(plan['reason'], 'no_node');
    final unknown = await LocalConcepts.quizPlan('根本不存在的概念');
    expect(unknown['found'], isFalse);
    expect(unknown['reason'], 'unknown_concept');
  });

  test('有考点的概念给出一小卷同章题，题都属于该概念的知识点', () async {
    final plan = await LocalConcepts.quizPlan('实践');
    expect(plan['found'], isTrue);
    final section = '${plan['section_id']}';
    final ids = (plan['item_ids'] as List).map((e) => '$e').toList();
    expect(ids, isNotEmpty);
    expect(ids.length, lessThanOrEqualTo(3));
    final nodeIds = (plan['node_ids'] as List).map((e) => '$e').toSet();
    final bank = OfflineContent.quizItems(section);
    for (final id in ids) {
      final item = bank.firstWhere((it) => '${it['id']}' == id);
      expect(nodeIds.contains('${item['node_id']}'), isTrue,
          reason: '卷子里的题必须属于该概念对应的知识点');
      expect('${item['source_chunk_id']}'.isNotEmpty, isTrue, reason: '无溯源题不该进卷子');
    }
  });
}
