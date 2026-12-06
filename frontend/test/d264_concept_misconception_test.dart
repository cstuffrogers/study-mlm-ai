// D264：概念详情「常见误解」三层（B3）—— 数据口径 + 界面口径。
//
// 钉四件事：
//  1. 有数据的 20 个高频概念能取到三层（误解话术 / 一句话纠正 / 原著原话 + 分片）；
//  2. 第③层引文**逐字**出现在真实分片里（点得回原文，不编造）；
//  3. 词典弹层显示「常见误解（教学口径，非原著原文）」块：两句话 + 「原著原话」引文
//     + 可点的「读这一段原文」；没有数据的概念整块不出现；
//  4. 前两句不许写成原著观点（「原著说」之类一律不出现）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/concept_dictionary_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  const route = 'route_A';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await OfflineContent.ensureMeta();
    LocalDb.routeId = route;
  });

  group('常见误解 · 数据', () {
    test('20 个高频概念三层齐全，其余概念不带这一层', () async {
      await LocalConcepts.ensure();
      const names = [
        '物质', '意识', '实践', '认识', '矛盾', '社会存在', '人的本质', '阶级', '国家',
        '生产力', '生产关系', '经济基础', '上层建筑', '商品', '剩余价值', '资本积累',
        '帝国主义', '无产阶级专政', '群众路线', '实事求是',
      ];
      for (final name in names) {
        final c = LocalConcepts.byName(name);
        expect(c, isNotNull, reason: '本机概念库里应当有「$name」');
        final misc = (c!['misconceptions'] as Map?)?.cast<String, dynamic>();
        expect(misc, isNotNull, reason: '「$name」是 20 个高频概念之一，应当有三层数据');
        for (final k in ['wrong', 'why', 'chunk_id', 'quote']) {
          expect('${misc![k] ?? ''}'.trim(), isNotEmpty, reason: '$name 缺 $k');
        }
      }
      // 不在名单里的概念不许出现空壳字段
      expect(LocalConcepts.byName('对立统一规律')!['misconceptions'], isNull);
    });

    test('引文逐字出现在真实分片里，且点得到原文', () async {
      await LocalConcepts.ensure();
      for (final name in ['实践', '矛盾', '人的本质', '剩余价值']) {
        final misc =
            (LocalConcepts.byName(name)!['misconceptions'] as Map).cast<String, dynamic>();
        final id = '${misc['chunk_id']}';
        final quote = '${misc['quote']}';
        await OfflineContent.ensureChunkForId(id);
        final chunk = OfflineContent.chunk(id);
        expect(chunk, isNotNull, reason: '$name 的 chunk_id 必须是真分片');
        expect('${chunk!['text'] ?? ''}', contains(quote),
            reason: '「$name」的引文必须在分片 $id 里逐字一致');
      }
    });

    test('两句话是教学口径，不冒充原著观点', () async {
      await LocalConcepts.ensure();
      for (final c in OfflineContent.graphConcepts) {
        final misc = c['misconceptions'];
        if (misc is! Map) continue;
        final text = '${misc['wrong']}${misc['why']}';
        for (final bad in ['原著说', '原文说', '马克思说', '恩格斯说', '列宁说']) {
          expect(text.contains(bad), isFalse, reason: '${c['name']} 把教学口径写成了原著观点：$bad');
        }
      }
    });
  });

  group('常见误解 · 词典弹层', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1600) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await LocalConcepts.ensure();
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ConceptDictionaryScreen(),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> openFirst(WidgetTester tester, String term) async {
      await tester.enterText(find.byType(TextField), term);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byType(ListTile).first);
      // detail() 与词典弹层都要真 IO：runAsync 里等，多轮 pump（D251 同一坑）。
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        });
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    testWidgets('有误解数据的概念：块标题 + 两句话 + 原著原话都能看到', (tester) async {
      await pump(tester);
      await openFirst(tester, '实践');
      expect(tester.takeException(), isNull);
      expect(find.text('常见误解（教学口径，非原著原文）'), findsOneWidget);
      expect(find.textContaining('容易想歪成：'), findsOneWidget);
      expect(find.textContaining('其实是：'), findsOneWidget);
      expect(find.text('原著原话'), findsOneWidget);
      expect(find.textContaining('读这一段原文'), findsOneWidget);
    });

    testWidgets('没有误解数据的概念：不显示这一块，也不写空话', (tester) async {
      await pump(tester);
      await openFirst(tester, '对立统一规律');
      expect(tester.takeException(), isNull);
      expect(find.text('常见误解（教学口径，非原著原文）'), findsNothing);
      expect(find.text('原著原话'), findsNothing);
    });
  });
}
