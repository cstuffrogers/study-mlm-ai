// D226：写作训练（spec 002 US6）
//
// 三条要点：
//   · 题目自带的必讲要点（`required_moves` / 立场红线）必须原样呈现给用户，
//     否则「论证训练」就退化成随便写点感想；
//   · 断网时走本机引擎，结果里必须写 `engine='local'`（界面据此显示
//     「本机引擎批改」），不许假装是后端批的（SC-16）；
//   · 评分只编排、不另立一套（SC-14）：概念维度用 `terms_for ∪ key_terms`
//     计算，总分是三维加权。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_writing.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalWriting.ensure();
    await OfflineContent.ensureMeta();
    await LocalDb.resetAll();
  });

  String firstPrompt() => '${OfflineContent.writingPrompts.first['id']}';

  test('题目结构完整：必讲要点、字数门槛、关键术语都在', () {
    final items = OfflineContent.writingPrompts;
    expect(items.length, greaterThanOrEqualTo(5));
    for (final p in items) {
      expect('${p['title']}'.isNotEmpty, isTrue);
      expect('${p['claim']}'.isNotEmpty, isTrue);
      expect('${p['requirement']}'.isNotEmpty, isTrue);
      expect((p['min_chars'] as num).toInt(),
          greaterThanOrEqualTo(LocalWriting.minCharsHard));
      final moves = (p['required_moves'] as List?) ?? const [];
      expect(moves, isNotEmpty, reason: '${p['id']} 没有必讲要点');
      final terms = (p['key_terms'] as List?) ?? const [];
      expect(terms, isNotEmpty, reason: '${p['id']} 没有关键术语');
      // 现有知识点目录只覆盖《关于费尔巴哈的提纲》，其余题目允许不挂节点，
      // 但挂了的必须真实存在（否则评分卡会去查一个不存在的节点）。
      final nodes = (p['node_ids'] as List?) ?? const [];
      for (final nid in nodes) {
        expect(OfflineContent.allNodes.any((n) => n['id'] == nid), isTrue,
            reason: '${p['id']} 关联了不存在的节点 $nid');
      }
    }
  });

  test('概念维度只数术语命中，上限 3 个就满分', () {
    final p = OfflineContent.writingPrompts.first;
    final terms = LocalWriting.conceptTerms(p);
    expect(terms, isNotEmpty);
    final text = terms.take(3).join('；');
    final g = LocalWriting.grade(p, text);
    final scores = g['scores'] as Map<String, dynamic>;
    expect((scores['concept_use']['score'] as double), 1.0);
  });

  test('三个维度的权重和为 1，总分就是加权和', () {
    final sum = LocalWriting.dimensionWeights.values
        .fold<double>(0, (a, b) => a + b);
    expect(sum, closeTo(1.0, 1e-9));

    final p = OfflineContent.writingPrompts.first;
    final g = LocalWriting.grade(p, '实践是检验真理的唯一标准，这是马克思主义认识论的基本结论。');
    final scores = g['scores'] as Map<String, dynamic>;
    var expectTotal = 0.0;
    for (final e in LocalWriting.dimensionWeights.entries) {
      expectTotal += (scores[e.key]['score'] as double) * e.value;
    }
    expect((g['total'] as double), closeTo(expectTotal, 1e-9));
    expect((g['total'] as double), lessThanOrEqualTo(1.0));
  });

  test('断网批改标 engine=local（SC-16）', () {
    final p = OfflineContent.writingPrompts.first;
    final g = LocalWriting.grade(p, '我们要在实践中检验认识是否合乎客观实际。');
    expect(g['engine'], 'local');
    expect(g['stance'], isA<Map>());
    expect((g['stance'] as Map)['guidance'], isA<String>());
    expect(g['reference_match'], isA<List>());
  });

  test('字数不足直接拒，不产出 0 分垃圾记录', () async {
    final pid = firstPrompt();
    final res = await LocalWriting.submit(pid, '短');
    expect(res['error'], 'too_short');
    expect(LocalWriting.submissionsOf(pid), isEmpty);
  });

  test('提交成功：版本号递增、历史按时间升序、统计口径对得上', () async {
    final pid = firstPrompt();
    final text = '实践标准之所以不是纯理论问题，是因为理论本身无法自证；'
        '一种认识是不是真理，只能在改造世界的活动中、在对象性活动里接受检验，'
        '离开实践去争论真理性，就退回到经院哲学。';

    final first = await LocalWriting.submit(pid, text);
    expect(first['error'], isNull);
    expect('${(first['submission'] as Map)['version']}', '1');

    final second = await LocalWriting.submit(pid, '$text 再看一遍。');
    expect('${(second['submission'] as Map)['version']}', '2');

    final hist = LocalWriting.history(pid);
    final items = (hist['items'] as List).cast<Map<String, dynamic>>();
    expect(items.length, 2);
    expect((hist['total'] as num).toInt(), 2);
    final ts = items.map((e) => (e['created_at'] as num).toInt()).toList();
    expect(ts, [...ts]..sort());

    final stats = LocalWriting.stats();
    expect((stats['submissions'] as num).toInt(), 2);
    expect((stats['by_prompt'] as Map)[pid], 2);
    expect((stats['avg_total'] as double), greaterThanOrEqualTo(0));
  });

  test('草稿保存与读取；未知题目被拒', () async {
    final pid = firstPrompt();
    final empty = LocalWriting.draft(pid);
    expect('${empty['text']}', '');

    final ok = await LocalWriting.saveDraft(pid, '先写一半');
    expect(ok['ok'], isTrue);
    final back = LocalWriting.draft(pid);
    expect('${back['text']}', '先写一半');
    expect((back['updated_at'] as num).toInt(), greaterThan(0));

    final bad = await LocalWriting.saveDraft('no_such_prompt', 'x');
    expect(bad['error'], 'prompt_not_found');
    expect(await LocalWriting.submit('no_such_prompt', 'x' * 100),
        containsPair('error', 'prompt_not_found'));
  });

  test('评分卡：术语与常见误用取自离线知识资产，且与题目节点对得上', () {
    final pid = firstPrompt();
    final rubric = LocalWriting.rubricFor(pid);
    expect(rubric['error'], isNull);
    expect((rubric['terms'] as List), isNotEmpty);
    expect((rubric['misconceptions'] as List), isNotEmpty);
    expect((rubric['key_terms'] as List), isNotEmpty);
    final byNode = (rubric['terms_by_node'] as Map).cast<String, dynamic>();
    expect(byNode, isNotEmpty);
    expect(byNode.keys.toSet().length, byNode.length);
    expect(LocalWriting.rubricFor('nope')['error'], 'prompt_not_found');
  });

  test('参考要点只做提示，不参与分数', () {
    final p = OfflineContent.writingPrompts.first;
    final bare = LocalWriting.grade(p, '随便写两句不涉及要点的内容。');
    final withAll = LocalWriting.grade(
      p,
      '实践标准；检验认识；改造世界；理论无法自证。',
    );
    // reference_match 变了，但总分只由三维决定（这里只断言结构，不锁具体分值）
    expect(bare['reference_match'], isA<List>());
    expect(withAll['reference_match'], isA<List>());
    expect((withAll['reference_match'] as List).length,
        greaterThanOrEqualTo((bare['reference_match'] as List).length));
  });
}
