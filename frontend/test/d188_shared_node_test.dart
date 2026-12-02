// D188：《哥达纲领批判》三个知识点在 A/C 两章共用，单机侧掌握度也只能算一份。
//
// 后端 `test_d188_shared_nodes.py` 是同一套断言的镜像。这里注入同一份共享分组
// （单元测试读不到 assets/offline/knowledge.json），验证四件事：
// 写入归一、跨路线读补齐、复习队列不重复、徽章不重复计数。
import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/local_badge.dart';

const _groups = <List<String>>[
  ['kn_a05_transition', 'kn_c01_transition'],
  ['kn_a05_twostage', 'kn_c01_twostage'],
  ['kn_a05_distribution', 'kn_c01_distribution'],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    setSharedNodeGroupsForTest(_groups);
    resetSharedNodeMigrationForTest();
    LocalDb.mastery.clear();
    LocalDb.attempts.clear();
    await LocalDb.ensure();
  });

  tearDown(() {
    resetSharedNodeGroupsForTest();
    LocalDb.mastery.clear();
  });

  group('共享映射', () {
    test('canonicalNodeId 把别名映射到组内第一个 id', () {
      expect(canonicalNodeId('kn_c01_transition'), 'kn_a05_transition');
      expect(canonicalNodeId('kn_a05_transition'), 'kn_a05_transition');
      // 非共享节点绝不能被误归一
      expect(canonicalNodeId('kn_a00_basic'), 'kn_a00_basic');
    });

    test('nodeFamily 返回全组；非共享节点返回自身', () {
      expect(nodeFamily('kn_c01_twostage'),
          ['kn_a05_twostage', 'kn_c01_twostage']);
      expect(nodeFamily('kn_a00_basic'), ['kn_a00_basic']);
    });

    test('nodeRoute 由 id 段推路线', () {
      expect(nodeRoute('kn_a05_transition'), 'route_A');
      expect(nodeRoute('kn_c01_transition'), 'route_C');
    });

    test('normalizeNodeScope 连路线一起归一', () {
      expect(normalizeNodeScope('route_C', 'kn_c01_distribution'),
          ('route_A', 'kn_a05_distribution'));
      expect(normalizeNodeScope('route_A', 'kn_a00_basic'),
          ('route_A', 'kn_a00_basic'));
    });
  });

  group('写入归一', () {
    test('从 C 线写别名的分，落在 canonical 节点 + canonical 路线', () async {
      await LocalMastery.upsert(
          'route_C', 'kn_c01_transition', {'accuracy': 0.9}, 'quiz');
      expect(LocalDb.masteryFor('route_A').containsKey('kn_a05_transition'), isTrue);
      expect(LocalDb.masteryFor('route_A')['kn_a05_transition']['node_id'],
          'kn_a05_transition');
      // C 线自己那条路线上不该再出现一份
      expect(LocalDb.masteryFor('route_C').containsKey('kn_c01_transition'), isFalse);
    });

    test('两条快速提交只产生一份记录', () async {
      await LocalMastery.upsert(
          'route_A', 'kn_a05_twostage', {'accuracy': 0.8}, 'quiz');
      await LocalMastery.upsert(
          'route_C', 'kn_c01_twostage', {'difficulty': 0.8}, 'quiz');
      final recs = LocalDb.masteryFor('route_A');
      expect(recs.keys.where((k) => nodeFamily(k).contains('kn_a05_twostage')).length, 1);
      final basis = recs['kn_a05_twostage']['basis'] as Map;
      expect(basis['accuracy'], 0.8);   // 先写的没丢
      expect(basis['difficulty'], 0.8); // 后写的补上来
    });
  });

  group('跨路线读', () {
    test('masteryMap(route_C) 也拿得到三个知识点，分数与 A 线一致', () async {
      await LocalMastery.upsert('route_A', 'kn_a05_transition',
          {'accuracy': 0.9, 'difficulty': 0.9}, 'quiz');
      final a = LocalMastery.masteryMap('route_A');
      final c = LocalMastery.masteryMap('route_C');
      for (final id in ['kn_a05_transition', 'kn_c01_transition']) {
        expect(a.containsKey(id), isTrue, reason: id);
        expect(c.containsKey(id), isTrue, reason: id);
        expect(c[id]['score'], a['kn_a05_transition']['score']);
      }
    });

    test('expandSharedNodes 已存在的值优先，不覆盖', () {
      final out = <String, dynamic>{
        'kn_a05_transition': {'node_id': 'kn_a05_transition', 'score': 0.9, 'updated_at': '2026-01-02'},
        'kn_c01_transition': {'node_id': 'kn_c01_transition', 'score': 0.2, 'updated_at': '2026-01-01'},
      };
      expandSharedNodes(out);
      expect(out['kn_c01_transition']['score'], 0.2);
      // 组内另一个节点缺失时补上
      final out2 = <String, dynamic>{
        'kn_a05_twostage': {'node_id': 'kn_a05_twostage', 'score': 0.7},
      };
      expandSharedNodes(out2);
      expect(out2['kn_c01_twostage']['score'], 0.7);
      expect(out2['kn_c01_twostage']['node_id'], 'kn_c01_twostage');
    });
  });

  group('复习队列', () {
    test('同一知识点在两条路线里各一条，id 用各自章节的', () async {
      await LocalMastery.upsert('route_C', 'kn_c01_distribution',
          {'accuracy': 0.9, 'stability': 0.1}, 'quiz', scheduleReview: true);
      // 让记录看起来已经放了很多天
      final rec = LocalDb.masteryFor('route_A')['kn_a05_distribution'];
      rec['last_reviewed_at'] = '2020-01-01T00:00:00.000Z';
      rec['next_review_at'] = '2020-01-02T00:00:00.000Z';

      final dueA = LocalMastery.dueReviews('route_A');
      final dueC = LocalMastery.dueReviews('route_C');
      expect(dueA.where((d) => d['node_id'] == 'kn_a05_distribution').length, 1);
      expect(dueC.where((d) => d['node_id'] == 'kn_c01_distribution').length, 1);
      // 不能出现两条（补齐后组内两个 id 都在 map 里）
      expect(dueA.where((d) => (d['node_id'] as String).contains('distribution')).length, 1);
      expect(dueC.where((d) => (d['node_id'] as String).contains('distribution')).length, 1);
    });

    test('跨路线 applyReview 找得到同一条记录', () async {
      await LocalMastery.upsert('route_A', 'kn_a05_transition',
          {'accuracy': 0.9, 'stability': 0.2}, 'quiz', scheduleReview: true);
      final res = await LocalMastery.applyReview('route_C', 'kn_c01_transition', 1.0);
      expect(res['applied'], isTrue);
      expect(res['node_id'], 'kn_c01_transition'); // 回给调用方的仍是它自己那一章的 id
      expect(LocalMastery.record('route_A', 'kn_a05_transition')['review_count'], 2);
    });
  });

  group('徽章计数', () {
    test('同一个知识点在两条路线各出现一次，只算一个', () async {
      await LocalMastery.upsert('route_A', 'kn_a05_transition',
          {'accuracy': 1.0, 'difficulty': 1.0, 'feynman': 0.9}, 'quiz');
      final m = LocalBadge.collectMetrics('route_A');
      expect(m['mastered_count'], 1.0);
      expect(m['journey_count'], 1.0);
    });
  });

  group('历史数据迁移', () {
    test('别名记录并到 canonical：分项覆盖、次数相加、旧键消失', () async {
      LocalDb.putMastery('route_A', 'kn_a05_twostage', {
        'node_id': 'kn_a05_twostage', 'score': 0.5, 'level': 'familiar',
        'basis': {'accuracy': 0.5}, 'source_flags': {}, 'review_count': 1,
        'updated_at': '2026-01-01T00:00:00.000Z',
      });
      LocalDb.putMastery('route_C', 'kn_c01_twostage', {
        'node_id': 'kn_c01_twostage', 'score': 0.9, 'level': 'proficient',
        'basis': {'accuracy': 0.9}, 'source_flags': {}, 'review_count': 2,
        'updated_at': '2026-02-01T00:00:00.000Z',
      });

      await LocalMastery.migrateSharedNodes();

      final a = LocalDb.masteryFor('route_A');
      expect(a['kn_a05_twostage']['review_count'], 3);
      expect((a['kn_a05_twostage']['basis'] as Map)['accuracy'], 0.9);
      // 别名键被清掉
      expect(LocalDb.masteryFor('route_C').containsKey('kn_c01_twostage'), isFalse);
    });

    test('迁移幂等：再跑一遍不改变数据', () async {
      LocalDb.putMastery('route_C', 'kn_c01_transition', {
        'node_id': 'kn_c01_transition', 'score': 0.6, 'level': 'familiar',
        'basis': {'accuracy': 0.6}, 'source_flags': {}, 'review_count': 1,
        'updated_at': '2026-01-01T00:00:00.000Z',
      });
      await LocalMastery.migrateSharedNodes();
      final before = LocalDb.masteryFor('route_A')['kn_a05_transition']['review_count'];
      resetSharedNodeMigrationForTest();
      await LocalMastery.migrateSharedNodes();
      expect(LocalDb.masteryFor('route_A')['kn_a05_transition']['review_count'], before);
    });
  });
}
