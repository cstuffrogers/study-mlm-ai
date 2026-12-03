// D213：模板题不得优先出（单机版口径，对应 backend/tests/test_d213_quiz_quality.py）。
//
// 体检发现（.local/audit_d205_report.md 13.4）：题库里还有 69 道生成式模板题，题干固定为
// 「关于「X」，下列说法正确的是？」，四个选项是别的知识点的真实定义。它不该被删 ——
// 知识点没有手写题时还要靠它兜底；但 `selectItems` 组内只按「没做过 → 客观题优先」排序，
// 于是同一知识点既有手写题又有模板题时，重考会把模板题轮回来，用户连着两次做同一章就会
// 撞见同一种句式（D169 / D176 两次实报的同一个根）。
//
// 这里锁两件事：
//   1. `LocalQuiz.isFormulaItem` 能认全模板句式（含带「（社会主义建设视角）」前缀的两条）；
//   2. 组内「手写题优先」排在「最近做过」之前 —— 宁可重做手写题，不拿模板题换花样；
//   3. 出厂资产 `assets/offline/quiz.json` 里没有「只剩模板客观题」的知识点。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_quiz.dart';

Map<String, dynamic> _item(
  String id, {
  required String node,
  required String stem,
  String kind = 'objective',
  String answer = 'A',
}) {
  return {
    'id': id,
    'section_id': 'sec_X',
    'node_id': node,
    'type': kind == 'apply' ? 'application' : 'concept_discrimination',
    'stem': stem,
    'options': ['a', 'b', 'c', 'd'],
    'answer': kind == 'objective' ? answer : '',
    'explanation': '',
    'difficulty': 0.5,
    'source_chunk_id': 'CH-1',
    'authority_status': 'reviewed',
    'exempt_marked': false,
    'trial_only': false,
    'subjective': kind != 'objective',
  };
}

const _template = '关于「测试知识点」，下列说法正确的是？';

void main() {
  group('模板题识别', () {
    test('固定句式（含带前缀的那两条）认得出', () {
      expect(LocalQuiz.isFormulaItem(_item('q1', node: 'kn_t', stem: _template)), isTrue);
      expect(
        LocalQuiz.isFormulaItem(_item('q2',
            node: 'kn_t', stem: '（社会主义建设视角）$_template')),
        isTrue,
      );
    });

    test('手写题、只更换问法的手写题干都不算模板题', () {
      expect(
        LocalQuiz.isFormulaItem(_item('q3', node: 'kn_t', stem: '关于两类社会矛盾，下列说法正确的是？')),
        isFalse,
      );
      expect(
        LocalQuiz.isFormulaItem(_item('q4', node: 'kn_t', stem: '这个规律为什么会失效？')),
        isFalse,
      );
    });
  });

  group('选题顺序（一个知识点只出一道）', () {
    test('手写题刚做过，也不能换成模板题', () {
      final items = [
        _item('q_kn_t_easy', node: 'kn_t', stem: _template),
        _item('q_kn_t_core', node: 'kn_t', stem: '这个规律在什么条件下失效？'),
      ];
      final chosen = LocalQuiz.selectItems(items, excludeIds: {'q_kn_t_core'}, seed: 3);
      expect(chosen.map((it) => it['id']).toList(), ['q_kn_t_core']);
    });

    test('没有手写题时，模板题照旧兜底（不删题库、不出空卷）', () {
      final items = [_item('q_kn_t_easy', node: 'kn_t', stem: _template)];
      final chosen = LocalQuiz.selectItems(items, seed: 1);
      expect(chosen.map((it) => it['id']).toList(), ['q_kn_t_easy']);
    });
  });

  group('出厂资产门禁（assets/offline/quiz.json）', () {
    late Map<String, dynamic> asset;
    setUpAll(() {
      final f = File('assets/offline/quiz.json');
      expect(f.existsSync(), isTrue, reason: '先跑 scripts/export_offline_assets.py');
      asset = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    });

    test('没有「只剩模板客观题」的知识点', () {
      final sections = asset['sections'] as Map<String, dynamic>;
      final bad = <String>[];
      sections.forEach((sec, list) {
        final obj = <String, List<Map<String, dynamic>>>{};
        for (final raw in (list as List)) {
          final it = (raw as Map).cast<String, dynamic>();
          if (LocalQuiz.challengeKind(it).isNotEmpty) continue; // 主观/应用题不算
          obj.putIfAbsent('${it['node_id']}', () => <Map<String, dynamic>>[]).add(it);
        }
        obj.forEach((node, items) {
          if (items.every(LocalQuiz.isFormulaItem)) bad.add('$sec/$node');
        });
      });
      expect(bad, isEmpty, reason: '这些知识点只有模板客观题：$bad');
    });

    test('19 个补题的知识点都带上了（D213 _core 题）', () {
      const nodes = [
        'kn_a01_practice', 'kn_a04_reflect', 'kn_a06_bourgeois', 'kn_a07_contradiction',
        'kn_a08_accumulation', 'kn_a09_state', 'kn_a11_dialectic', 'kn_a12_communism',
        'kn_b04_cadre', 'kn_b06_five', 'kn_b06_monopoly', 'kn_b06_onesided',
        'kn_b08_leadership', 'kn_b09_investigate', 'kn_b10_method',
        'kn_c05_universality', 'kn_c05_basesuper', 'kn_c06_origin', 'kn_c07_popularize',
      ];
      final sections = asset['sections'] as Map<String, dynamic>;
      final have = <String>{};
      sections.forEach((sec, list) {
        for (final raw in (list as List)) {
          final it = (raw as Map).cast<String, dynamic>();
          if ('${it['id']}'.endsWith('_core')) have.add('${it['node_id']}');
        }
      });
      final missing = nodes.where((n) => !have.contains(n)).toList();
      expect(missing, isEmpty, reason: '离线资产缺这些节点的补题：$missing');
    });
  });
}
