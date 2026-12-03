// D215 门禁（单机版）：摸底测要摸到整条路线，答满分不能只跳前 4 章。
//
// 实跑症状：三条路线全答对，建议起点一律「第 5 章」——根因是抽样口径
// 「每章取前 3 题 + 累计截断 12 题」= 12 ÷ 3 只覆盖前 4 章，后段章节从未进卷，
// 判分侧就变成「没有作答数据 → 要从该章开始」。
//
// 本门禁锁：
//   1. 一条路线每章至少抽到 1 题，题量 ≤ max(12, 章节数)，一章最多 3 题；
//   2. 全答对 → 全线可跳过、order 空、recommended_start 为 null、all_cleared true；
//   3. 只有前几章有作答数据时，没数据的章不得判可跳过；
//   4. 结果页在全章达标时改口「全部章节达标」，不再摆空的「建议起点」。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_router.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
  final r = await LocalRouter.post(path, {'user_id': 'demo_user', ...body});
  return (r as Map).cast<String, dynamic>();
}

List<String> _sectionIds(String routeId) =>
    OfflineContent.sectionsOf(routeId).map((s) => '${s['id']}').toList();

/// 题面不下发 section_id（与后端 `_public_item()` 一致），按题库反查题号所属章。
String _secOf(String routeId, Object? itemId) {
  for (final sid in _sectionIds(routeId)) {
    if (OfflineContent.quizItems(sid).any((it) => '${it['id']}' == '$itemId')) {
      return sid;
    }
  }
  return '';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
  });

  test('三条路线每章至少 1 题，题量不超 max(12, 章节数)，一章最多 3 题', () async {
    for (final rid in ['route_A', 'route_B', 'route_C']) {
      final order = _sectionIds(rid);
      final j = await _post('/api/routes/$rid/diagnostic', const {});
      final items = (j['items'] as List).cast<Map<String, dynamic>>();
      final seq = items.map((it) => _secOf(rid, it['id'])).toList();

      final uniq = <String>[];
      for (final s in seq) {
        if (uniq.isEmpty || uniq.last != s) uniq.add(s);
      }
      expect(uniq, order, reason: '$rid 每章至少 1 题，且按章序走');
      expect(items.length,
          lessThanOrEqualTo(order.length > 12 ? order.length : 12),
          reason: '题量上限 = max(12, 章节数)');
      final counts = <String, int>{};
      for (final s in seq) {
        counts[s] = (counts[s] ?? 0) + 1;
      }
      for (final e in counts.entries) {
        expect(e.value, lessThanOrEqualTo(3), reason: '每章最多 3 题：${e.key}');
      }
    }
  });

  test('全答对：全线可跳过、没有假起点、all_cleared 为 true', () async {
    for (final rid in ['route_A', 'route_B', 'route_C']) {
      final start = await _post('/api/routes/$rid/diagnostic', const {});
      final items = (start['items'] as List).cast<Map<String, dynamic>>();
      final answers = <Map<String, dynamic>>[];
      for (final it in items) {
        final full = OfflineContent.quiz('${it['id']}')!;
        answers.add({'item_id': it['id'], 'answer': '${full['answer']}'});
      }
      final res = await _post(
          '/api/routes/diagnostic/${start['diag_id']}/submit',
          {'answers': answers});
      final order = _sectionIds(rid).toSet();
      expect((res['skippable'] as List).toSet(), order,
          reason: '$rid 全对就该全标可跳过');
      expect(res['order'], isEmpty, reason: '$rid 全章达标 → 没有要学的章');
      expect(res['recommended_start'], isNull, reason: '$rid 全章达标时不给假起点');
      expect(res['all_cleared'], isTrue);
      expect(res['to_reinforce'], isEmpty);
    }
  });

  test('只有前几章有作答数据：没数据的章不得判可跳过', () async {
    const rid = 'route_A';
    final order = _sectionIds(rid);
    final start = await _post('/api/routes/$rid/diagnostic', const {});
    final items = (start['items'] as List).cast<Map<String, dynamic>>();
    final head = order.take(3).toSet();
    final answers = <Map<String, dynamic>>[];
    for (final it in items) {
      if (!head.contains(_secOf(rid, it['id']))) continue;
      final full = OfflineContent.quiz('${it['id']}')!;
      answers.add({'item_id': it['id'], 'answer': '${full['answer']}'});
    }
    final res = await _post(
        '/api/routes/diagnostic/${start['diag_id']}/submit',
        {'answers': answers});
    expect((res['skippable'] as List).toSet(), head);
    expect(res['recommended_start'], order[3]);
    expect((res['order'] as List).map((e) => '$e').toList(), order.sublist(3));
    expect(res['all_cleared'], isFalse);
  });

  test('结果页在全章达标时改口「全部章节达标」，不再摆空的「建议起点」', () {
    final src = File('lib/screens/diagnostic_test.dart').readAsStringSync();
    expect(src.contains("_result!['all_cleared'] == true"), isTrue,
        reason: '结果页要认 all_cleared');
    expect(src.contains("'全部章节达标'"), isTrue);
    expect(src.contains('每一章都已达标，可以从任意一章开始'), isTrue);
    // note（题库建设中）也要有人话，不能把空卡片当结论
    expect(src.contains("'题库情况'"), isTrue);
  });
}
