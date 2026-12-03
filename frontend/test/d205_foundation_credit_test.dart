// D205 门禁：地基卡「学完一次，三条路线都算数」对《提纲》也要成立（单机版）
//
// 要钉住的问题：
//   B/C 的地基卡上写着「《大众哲学》两章 + 《关于费尔巴哈的提纲》一章，只在
//   『纯理论研究』路线里上课；学完一次，三条路线都算数」。但三条路线的记录分开记：
//     · 《大众哲学》两章只排在 route_A → 地基卡锚 route_A（D152）；
//     · 《提纲》在 B/C 有占位章（sec_B_00 / sec_C_00），D152 让占位章读当前路线的
//       记录 → 在 A 学完 sec_A_02，切到 B 仍显示「待补 / 0.00」，页头还写「已读 2/3」。
//   所以占位章的进度要与地基本体取优（与后端 `shared_foundation()` 同口径）。
import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

const _full = {
  'accuracy': 1.0,
  'difficulty': 1.0,
  'stability': 1.0,
  'dialogue': 1.0,
  'feynman': 1.0,
};

Future<void> learn(String routeId, String sectionId, Map<String, dynamic> basis) async {
  for (final n in OfflineContent.nodesOf(sectionId)) {
    await LocalMastery.upsert(routeId, '${n['id']}', Map<String, dynamic>.from(basis), 'quiz');
  }
}

Future<Map<String, dynamic>> foundationRow(String routeId, String sectionId) async {
  final j = await LocalMastery.routesSections(routeId);
  final rows = (j['foundation'] as List).cast<Map<String, dynamic>>();
  return rows.firstWhere((r) => r['id'] == sectionId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    await OfflineContent.ensureMeta();
    await LocalDb.resetAll();
    LocalDb.routeId = 'route_A';
  });

  test('在 A 学完《提纲》→ B/C 的地基行也是「已读」', () async {
    await learn('route_A', 'sec_A_02', _full);
    final a = await foundationRow('route_A', 'sec_A_02');
    expect(a['status'], 'completed');

    for (final rid in ['route_B', 'route_C']) {
      final row = await foundationRow(rid, 'sec_A_02');
      expect(row['covered_by'], rid == 'route_B' ? 'sec_B_00' : 'sec_C_00');
      expect(row['status'], 'completed',
          reason: '$rid 把已经学完的地基又算成没学 → 卡片显示「待补」、页头少算一章');
      expect(row['mastery_score'], a['mastery_score']);
    }
  });

  test('只在 B 学完占位章 → A 的本体章仍是未开始（不串味）', () async {
    await learn('route_B', 'sec_B_00', _full);
    expect((await foundationRow('route_B', 'sec_A_02'))['status'], 'completed');
    final a = await foundationRow('route_A', 'sec_A_02');
    expect(a['status'], 'unlocked', reason: '占位章的知识点不该给 A 线本体章发学分');
    expect(a['mastery_score'], 0.0);
  });

  test('两边都学过时取优（合并而非覆盖）', () async {
    await learn('route_A', 'sec_A_02', _full);
    await learn('route_C', 'sec_C_00', {'accuracy': 0.5, 'difficulty': 0.5});
    final row = await foundationRow('route_C', 'sec_A_02');
    expect(row['status'], 'completed');
    expect(row['mastery_score'], 1.0);
  });

  test('三章都在 A 学完 → B/C 的地基卡计数是 3/3', () async {
    for (final sid in ['sec_A_00', 'sec_A_01', 'sec_A_02']) {
      await learn('route_A', sid, _full);
    }
    for (final rid in ['route_B', 'route_C']) {
      final rows = ((await LocalMastery.routesSections(rid))['foundation'] as List)
          .cast<Map<String, dynamic>>();
      final done = rows.where((r) => r['status'] == 'completed').length;
      expect(done, 3, reason: '$rid 页头写「已读 $done/3」，与卡片上「学完一次都算数」矛盾');
    }
  });
}
