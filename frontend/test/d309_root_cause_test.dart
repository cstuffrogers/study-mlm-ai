// D309：概念↔知识点映射表接入 + 根因定位 + 对话证据归并。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/material.dart';

import 'package:marxism_reader/models/learning_models.dart';
import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_quiz.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_evidence.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/local_root_cause.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/widgets/recommendation_card.dart';

import 'helpers/offline_assets_guard.dart';

Map<String, dynamic> rec(double score, {String level = 'beginner'}) =>
    {'score': score, 'level': level};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    LocalDb.signals.clear();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
    await OfflineContent.ensureConceptGraph();
    await LocalConcepts.ensure();
    LocalDb.routeId = 'route_A';
  });

  test('导出资产带 node_concepts 权威表', () {
    expect(OfflineContent.hasNodeConcepts, isTrue);
    final practice = OfflineContent.nodeConceptsFor('kn_practice');
    expect(practice.length, 1);
    expect(practice.first['id'], 'C-实践');
    expect(practice.first['how'], 'name');
    expect(OfflineContent.nodeConceptsFor('kn_a00_basic'), isEmpty);
  });

  test('LocalConcepts.nodeConcepts 读表并保留 how', () {
    final hits = LocalConcepts.nodeConcepts('实践');
    expect(hits.any((h) => h['id'] == 'C-实践' && h['how'] == 'name'), isTrue);
    final social = LocalConcepts.nodeConcepts('社会关系的总和');
    expect(social.any((h) => h['id'] == 'C-人的本质' && h['how'] == 'alias'),
        isTrue);
    expect(LocalConcepts.nodeConcepts('革命不是请客吃饭'), isEmpty);
  });

  test('根因链：沿前置闭包拓扑扫描，第一个是最基础缺口', () {
    final chain = LocalRootCause.unresolvedChain(
        {'kn_socialsum': rec(0.2)}, ['kn_socialsum']);
    final ids = chain.map((c) => '${c['node_id']}').toList();
    expect(ids.first, 'kn_practice');
    expect(ids, contains('kn_humannature'));
    expect(ids, contains('kn_socialsum'));
    expect(chain.first['kind'], 'unseen');
    final kinds = {for (final c in chain) '${c['node_id']}': c['kind']};
    expect(kinds['kn_socialsum'], 'weak');
  });

  test('前置已达标时跳过，定位到下一个未达标节点', () {
    final m = {
      'kn_practice': rec(0.95, level: 'proficient'),
      'kn_humannature': rec(0.3),
      'kn_socialsum': rec(0.2),
    };
    final chain = LocalRootCause.unresolvedChain(m, ['kn_socialsum']);
    expect(chain.map((c) => c['node_id']).toList(),
        ['kn_humannature', 'kn_socialsum']);
    final root = LocalRootCause.diagnose(m, ['kn_socialsum']);
    expect(root!['node_id'], 'kn_humannature');
    expect(root['name'], '人的本质');
  });

  test('全部达标返回空；误解标记优先', () {
    final ok = {
      'kn_practice': rec(0.9),
      'kn_humannature': rec(0.9),
      'kn_socialsum': rec(0.9),
    };
    expect(LocalRootCause.unresolvedChain(ok, ['kn_socialsum']), isEmpty);
    expect(LocalRootCause.diagnose(ok, ['kn_socialsum']), isNull);

    final m = {
      'kn_practice': rec(0.95),
      'kn_humannature': rec(0.4),
      'kn_socialsum': rec(0.2),
    };
    final root = LocalRootCause.diagnose(m, ['kn_socialsum'],
        misconceptionIds: {'kn_humannature'});
    expect(root!['node_id'], 'kn_humannature');
    expect(root['kind'], 'misconception');
  });

  test('computeGating：blocking_nodes 是根因链，need_reinforce 不变', () {
    final m = {'kn_socialsum': rec(0.2)};
    final g = LocalMastery.computeGating(m, 'route_A', 'sec_A_02');
    final blockers = (g['blocking_nodes'] as List).map((e) => '$e').toList();
    expect(blockers.first, 'kn_practice');
    expect(blockers, contains('kn_humannature'));
    expect((g['need_reinforce'] as List).map((e) => '$e').toList(),
        ['kn_socialsum']);
    expect('${g['reason']}', contains('需先补强 实践'));
  });

  test('misconceptionNodes 读 signals 的负向节点', () {
    LocalDb.signals.add({
      'node_id': 'kn_humannature',
      'direction': 'negative',
      'source': 'dialogue',
    });
    LocalDb.signals.add({
      'node_id': 'kn_practice',
      'direction': 'positive',
      'source': 'dialogue',
    });
    expect(LocalRootCause.misconceptionNodes(), {'kn_humannature'});
  });

  test('验证题复用同章 official 题；不存在节点返回 null', () async {
    final q = await LocalRootCause.validationQuestion('kn_practice');
    expect(q, isNotNull);
    expect(q!['node_id'], 'kn_practice');
    expect(q['section_id'], 'sec_A_02');
    expect('${q['item_id']}', isNotEmpty);
    expect(await LocalRootCause.validationQuestion('kn_not_exist'), isNull);
  });

  test('薄弱点专练：根因节点排在同章最前', () async {
    // 只留 kn_practice 薄弱（其余全达标），weak_points 只有它，选章必然落到 sec_A_02。
    for (final n in OfflineContent.allNodes) {
      final id = '${n['id']}';
      await LocalMastery.upsert('route_A', id, {
        'accuracy': id == 'kn_practice' ? 0.3 : 1.0,
        'difficulty_fit': 1.0,
        'stability': 1.0,
        'dialogue': 1.0,
        'feynman': 1.0,
      }, 'quiz');
    }
    final plan = await LocalQuiz.weakPracticePlan('route_A');
    expect(plan, isNotNull);
    expect(plan!.sectionId, 'sec_A_02');
    final firstId = plan.itemIds.first;
    final item = OfflineContent.quizItems('sec_A_02')
        .firstWhere((e) => '${e['id']}' == firstId);
    expect('${item['node_id']}', 'kn_practice');
  });

  testWidgets('推荐卡可带「先做一道验证题」入口，无题时不显示', (t) async {
    var validated = false;
    final rec = Recommendation(
        recType: 'reinforce',
        targetSectionId: 'sec_A_02',
        targetNodeId: 'kn_practice',
        reason: '先补最基础的《实践》');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: RecommendationCard(
                rec: rec, onValidate: () => validated = true))));
    expect(find.text('先做一道验证题'), findsOneWidget);
    await t.tap(find.text('先做一道验证题'));
    expect(validated, isTrue);

    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: RecommendationCard(rec: rec))));
    expect(find.text('先做一道验证题'), findsNothing);
  });

  test('对话证据：跨 2 段对话才归并进 basis.dialogue，上限 0.5', () {
    Map<String, dynamic> sig(String dlg, {double intensity = 0.35}) => {
          'node_id': 'kn_practice',
          'signal_type': 'dialogue',
          'source': 'dialogue',
          'level': LocalEvidence.levelRecognition,
          'direction': 'positive',
          'intensity': intensity,
          'dialogue_id': dlg,
        };
    LocalDb.signals.add(sig('d1'));
    expect(LocalEvidence.mergeIntoMastery('route_A'), 0);
    expect(LocalDb.masteryFor('route_A')['kn_practice'], isNull);

    LocalDb.signals.add(sig('d2'));
    expect(LocalEvidence.mergeIntoMastery('route_A'), 1);
    final m = LocalMastery.masteryMap('route_A')['kn_practice'] as Map;
    final dlg = (m['basis'] as Map)['dialogue'] as num;
    expect(dlg, greaterThan(0));
    expect(dlg, lessThanOrEqualTo(0.5));
    expect('${m['level']}', isNot('mastered'));
    // 再次调用幂等，不重复降/升
    expect(LocalEvidence.mergeIntoMastery('route_A'), 0);
  });
}
