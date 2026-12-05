// D224：思想史时间线（spec 002 US4）
//
// 年代口径是内容红线（research.md D8）：**年份必须如实**。没登记年份的著作
// 一律 `precision=unknown`、单独列出、不进任何年代带 —— 不允许为了凑整齐
// 而「推定」一个年份。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_timeline.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await LocalTimeline.ensure();
    await OfflineContent.ensureMeta();
  });

  test('原型清单里的每部著作都在时间线里出现一次', () {
    final payload = LocalTimeline.worksPayload();
    final works = (payload['works'] as List).cast<Map<String, dynamic>>();
    final names = works.map((w) => '${w['work']}').toList();
    expect(names.toSet().length, names.length);
    for (final w in OfflineContent.works) {
      final name = '${w['work'] ?? w}';
      expect(names.contains(name), isTrue, reason: '$name 未出现在时间线里');
    }
  });

  test('年代待考单独计数，不进年代带', () {
    final payload = LocalTimeline.worksPayload();
    final works = (payload['works'] as List).cast<Map<String, dynamic>>();
    final unknown =
        works.where((w) => '${w['precision']}' == 'unknown').toList();
    expect((payload['unknown_era_count'] as num).toInt(), unknown.length);
    for (final w in unknown) {
      expect(w['year_start'], isNull);
      expect(w['era_id'], isNull);
    }
  });

  test('precision 只有四档，标 exact 的必须有确切年份', () {
    const allowed = {'exact', 'approx', 'decade', 'unknown'};
    for (final w in LocalTimeline.worksPayload()['works'] as List) {
      final row = (w as Map).cast<String, dynamic>();
      final p = '${row['precision']}';
      expect(allowed.contains(p), isTrue, reason: '${row['work']} 的精度 $p');
      if (p == 'unknown') continue;
      expect((row['year_start'] as num).toInt(), isA<int>());
      if (p == 'exact') {
        expect(row['year_start'], (row['year_end'] as num).toInt());
      }
    }
  });

  test('年代带按年份升序、互不重叠', () {
    final eras = OfflineContent.timelineEras;
    expect(eras.length, greaterThanOrEqualTo(5));
    for (var i = 0; i < eras.length; i++) {
      final e = eras[i];
      final from = (e['year_from'] as num).toInt();
      final to = (e['year_to'] as num).toInt();
      expect(from, lessThanOrEqualTo(to));
      if (i > 0) {
        final prevTo = (eras[i - 1]['year_to'] as num).toInt();
        expect(prevTo, lessThan(from), reason: '${e['label']} 与上一段重叠');
      }
      expect('${e['label']}'.isNotEmpty, isTrue);
      expect('${e['evolution_note']}'.isNotEmpty, isTrue);
    }
  });

  test('每部有年代的著作都落在一个年代带内', () {
    final eras = OfflineContent.timelineEras;
    for (final w in LocalTimeline.worksPayload()['works'] as List) {
      final row = (w as Map).cast<String, dynamic>();
      if ('${row['precision']}' == 'unknown') continue;
      final y = (row['year_start'] as num).toInt();
      final hit = eras.where((e) {
        final from = (e['year_from'] as num).toInt();
        final to = (e['year_to'] as num).toInt();
        return y >= from && y <= to;
      });
      expect(hit.length, 1, reason: '${row['work']}（$y）不属于任何年代带');
      expect('${row['era_id']}', '${hit.first['id']}');
    }
  });

  test('年份标签按精度说话，不冒充确年', () {
    expect(LocalTimeline.precisionLabels['exact'], contains('确'));
    expect(LocalTimeline.precisionLabels['unknown'], contains('待考'));

    expect(
      LocalTimeline.yearLabel({
        'year_start': 1848,
        'year_end': 1848,
        'precision': 'exact',
      }),
      '1848 年',
    );
    expect(
      LocalTimeline.yearLabel({
        'year_start': 1850,
        'year_end': 1856,
        'precision': 'approx',
      }),
      contains('约'),
    );
    final decade = LocalTimeline.yearLabel({
      'year_start': 1843,
      'year_end': 1846,
      'precision': 'decade',
    });
    expect(decade, contains('1840'));
    expect(decade, contains('年代'));
    expect(
      LocalTimeline.yearLabel(const {'precision': 'unknown'}),
      LocalTimeline.precisionLabels['unknown'],
    );
  });

  test('事件按年代归入年代带，且描述了思想史背景', () {
    final events = LocalTimeline.eventsPayload()['events'] as List;
    expect(events, isNotEmpty);
    for (final e in events) {
      final row = (e as Map).cast<String, dynamic>();
      expect('${row['title']}'.isNotEmpty, isTrue);
      expect('${row['description']}'.isNotEmpty, isTrue);
      final y = (row['year'] as num).toInt();
      final era = OfflineContent.timelineEras.firstWhere((x) {
        final from = (x['year_from'] as num).toInt();
        final to = (x['year_to'] as num).toInt();
        return y >= from && y <= to;
      });
      expect(LocalTimeline.eventsInEra(era).any((x) => x['id'] == row['id']),
          isTrue);
    }
  });

  test('统计口径自洽', () {
    final s = LocalTimeline.stats();
    final works = (LocalTimeline.worksPayload()['works'] as List);
    expect(s['works_total'], works.length);
    expect(
      (s['works_dated'] as num).toInt() + (s['works_unknown'] as num).toInt(),
      works.length,
    );
    expect(s['eras'], OfflineContent.timelineEras.length);
    expect((s['events'] as num).toInt(), greaterThan(0));
  });
}
