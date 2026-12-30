// D313：27 个未映射概念的知识点补齐 node_terms 覆盖率（对话证据层）。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_evidence.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

List<String> _nodeIds(Map<String, dynamic> a) =>
    ((a['nodes'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => '${e['id']}')
        .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    LocalDb.signals.clear();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunks();
    await OfflineContent.ensureConceptGraph();
    await LocalConcepts.ensure();
  });

  test('全部 123 个知识点都有 node_terms 术语', () {
    for (final n in OfflineContent.allNodes) {
      final id = '${n['id']}';
      final kw = OfflineContent.nodeTerms(id);
      final terms = ((kw['terms'] as List?) ?? const [])
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      expect(terms, isNotEmpty, reason: '$id 缺 node_terms');
      expect(terms.every((t) => t.length >= 2), isTrue, reason: '$id 有单字术语');
    }
  });

  test('新补术语可识别复述与误解，否定语境不算误解', () {
    final a = LocalEvidence.analyze('我的理解是没有调查就没有发言权。', mode: 'chat');
    expect(_nodeIds(a), contains('kn_b05_survey'));
    expect(a['level'], LocalEvidence.levelRecognition);
    final m = (a['matches'] as List)
        .whereType<Map>()
        .firstWhere((e) => e['node_id'] == 'kn_b05_survey');
    expect(m['direction'], 'positive');

    final bad = LocalEvidence.analyze('我认为文艺与政治无关。', mode: 'chat');
    expect(bad['level'], LocalEvidence.levelMisconception);
    final bm = (bad['matches'] as List)
        .whereType<Map>()
        .firstWhere((e) => e['node_id'] == 'kn_c07_politics');
    expect(bm['direction'], 'negative');

    final neg = LocalEvidence.analyze('文艺不是与政治无关，而是从属于政治。', mode: 'chat');
    expect(neg['level'], isNot(LocalEvidence.levelMisconception));
  });
}
