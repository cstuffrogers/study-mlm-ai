// P3-12：按考试日期自动排程。
//
// 模板给的是「四周读完某条线」的推荐节奏，但考试日期是死的：只剩 10 天就得
// 10 天读完。排法只有一个原则 —— 章节顺序不动（顺序是导读给的先后），
// 把章节平均分到 ceil(天数/7) 周里，余数先给靠前的周。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_plans.dart';
import 'package:marxism_reader/offline/offline_content.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineContent.ensureMeta();
    await LocalPlans.ensure();
    await LocalDb.resetAll();
  });

  const weeks4 = [
    ['a', 'b'],
    ['c', 'd'],
    ['e', 'f'],
    ['g', 'h'],
  ];

  test('顺序不动，章节均摊到剩下的周', () {
    final out = LocalPlans.squeezeWeeks(
        weeks4, DateTime(2026, 3, 1), DateTime(2026, 3, 11));
    expect(out.length, 2);
    expect(out.first, ['a', 'b', 'c', 'd']);
    expect(out.last, ['e', 'f', 'g', 'h']);
    expect(out.expand((w) => w).toList(), ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']);
  });

  test('余数先给靠前的周', () {
    final out = LocalPlans.squeezeWeeks(
        weeks4, DateTime(2026, 3, 1), DateTime(2026, 3, 16)); // 3 周
    expect(out.length, 3);
    expect(out.map((w) => w.length).toList(), [3, 3, 2]);
  });

  test('考试就在这几天时压成 1 周，不会排出空周', () {
    final out = LocalPlans.squeezeWeeks(
        weeks4, DateTime(2026, 3, 1), DateTime(2026, 3, 2));
    expect(out.length, 1);
    expect(out.first.length, 8);
  });

  test('章节比周数还少时不重复章节', () {
    final out = LocalPlans.squeezeWeeks([
      ['a']
    ], DateTime(2026, 3, 1), DateTime(2026, 6, 1));
    expect(out.length, 1);
    expect(out.first, ['a']);
  });

  test('按考试日期建计划：周数变短且记下考试日期', () async {
    final id = '${OfflineContent.planTemplates.first['id']}';
    final res = await LocalPlans.create(
      id,
      startDate: '2026-03-01',
      examDate: '2026-03-11',
    );
    expect(res['error'], isNull);
    final plan = (res['plan'] as Map).cast<String, dynamic>();
    expect('${plan['exam_date']}', '2026-03-11');
    expect((plan['weeks'] as List).length, lessThan(4));
    final flat = [(plan['weeks'] as List)];
    expect(flat, isNotEmpty);
  });

  test('考试日期早于开始日期直接报错，不建出逆向计划', () async {
    final id = '${OfflineContent.planTemplates.first['id']}';
    final res = await LocalPlans.create(
      id,
      startDate: '2026-03-05',
      examDate: '2026-03-01',
    );
    expect(res['error'], 'bad_exam_date');
  });

  test('不填考试日期时仍按模板节奏，exam_date 为空串', () async {
    final id = '${OfflineContent.planTemplates.first['id']}';
    final res = await LocalPlans.create(id, startDate: '2026-03-01');
    final plan = (res['plan'] as Map).cast<String, dynamic>();
    expect('${plan['exam_date']}', '');
    expect(
      (plan['weeks'] as List).length,
      (OfflineContent.planTemplate(id)!['weeks'] as List).length,
    );
  });
}
