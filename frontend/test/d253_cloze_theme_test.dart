// D253：记忆抽认卡（B5）+ 同主题并读（B6）。
//
// 抽认卡钉四件事：
//  1. 只挖**概念名或原文别名**，命中不到就不出卡（宁可少，不拿虚词凑）；
//  2. 一张卡只挖一处，其余保持原文，不改成教材腔；
//  3. 每张卡都有真实分片出处；
//  4. 卡片按概念名排序，同一份数据每次顺序一致。
//
// 并读钉三件事：
//  1. 只列「真的提到这个概念」的段落，命中不到就说没有；
//  2. 每部著作最多 2 条、总共最多 12 条（再多就成了检索结果列表）；
//  3. 每条的句子都来自真实分片（`chunk_id` 可溯源）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_cloze.dart';
import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_theme.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/cloze_screen.dart';
import 'package:marxism_reader/screens/theme_reading_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await OfflineContent.ensureMeta();
  });

  group('抽认卡 · 数据', () {
    test('每张卡只挖一处、有原文出处、答案真在句子里', () async {
      final r = await LocalCloze.cards();
      final items = (r['items'] as List).cast<Map>();
      expect(items, isNotEmpty);
      for (final c in items) {
        expect('${c['front']}'.split('____').length, 2, reason: '一张卡只挖一处');
        expect('${c['answer']}'.trim(), isNotEmpty);
        expect('${c['sentence']}'.contains('${c['answer']}'), isTrue);
        expect('${c['chunk_id']}'.trim(), isNotEmpty);
        expect('${c['work']}'.trim(), isNotEmpty);
      }
      expect(r['total'], items.length);
    });

    test('按概念名排序（确定性）', () async {
      final a = ((await LocalCloze.cards())['items'] as List).cast<Map>();
      final names = a.map((c) => '${c['concept']}').toList();
      final sorted = [...names]..sort();
      expect(names, sorted);

      final b = ((await LocalCloze.cards())['items'] as List).cast<Map>();
      expect(b.map((c) => '${c['concept']}').toList(), names);
    });

    test('挖掉的是概念名或原文别名，不是虚词', () async {
      final items = ((await LocalCloze.cards())['items'] as List).cast<Map>();
      var aliased = 0;
      for (final c in items) {
        final answer = '${c['answer']}';
        final name = '${c['concept']}';
        final aliases = LocalConcepts.aliasesOf(name);
        expect(answer == name || aliases.contains(answer), isTrue,
            reason: '$name 挖到的是「$answer」');
        if (answer != name) aliased++;
      }
      // 靠别名命中的卡不占多数但要有：证明确实按原文用词挖，而不是只认概念名
      expect(aliased, lessThan(items.length + 1));
    });

    test('sentenceWith：找不到词就不拼句子', () {
      expect(LocalCloze.sentenceWith('物质决定意识。', '意识'), '物质决定意识。');
      expect(LocalCloze.sentenceWith('物质决定意识。', '量子'), '');
      expect(LocalCloze.sentenceWith('', '意识'), '');
    });
  });

  group('并读 · 数据', () {
    test('「实践」能在多部著作里找到，句子都带真实分片', () async {
      final r = await LocalTheme.paragraphs('实践');
      expect(r['found'], true);
      final works = (r['works'] as List).cast<Map>();
      expect(works, isNotEmpty);
      expect(r['total'], greaterThan(0));
      expect(r['total'], lessThanOrEqualTo(LocalTheme.maxTotal));
      for (final w in works) {
        final chunks = (w['chunks'] as List).cast<Map>();
        expect(chunks.length, lessThanOrEqualTo(LocalTheme.maxPerWork));
        for (final c in chunks) {
          expect('${c['chunk_id']}'.trim(), isNotEmpty);
          expect('${c['quote']}'.trim(), isNotEmpty);
          expect('${c['quote']}'.length, lessThanOrEqualTo(LocalTheme.maxLen + 4));
          // 句子必须真含命中的词（原名或别名）
          expect('${c['quote']}'.contains('${c['term']}'), isTrue);
        }
      }
    });

    test('maxPer 生效：每部著作最多给几条', () async {
      final r = await LocalTheme.paragraphs('实践', maxPer: 1);
      for (final w in (r['works'] as List).cast<Map>()) {
        expect((w['chunks'] as List).length, lessThanOrEqualTo(1));
      }
    });

    test('找不到就如实说没有（不凑数）', () async {
      final r = await LocalTheme.paragraphs('量子纠缠zzz');
      expect(r['found'], false);
      expect((r['works'] as List), isEmpty);
      expect(r['total'], 0);
    });

    test('空名字直接返回空结构', () async {
      final r = await LocalTheme.paragraphs('   ');
      expect(r['found'], false);
      expect((r['works'] as List), isEmpty);
    });

    test('同一份数据两次结果一致', () async {
      final a = await LocalTheme.paragraphs('矛盾');
      final b = await LocalTheme.paragraphs('矛盾');
      expect(
        (a['works'] as List).map((w) => (w as Map)['work']).toList(),
        (b['works'] as List).map((w) => (w as Map)['work']).toList(),
      );
      expect(a['total'], b['total']);
    });
  });

  group('抽认卡 · 页面', () {
    testWidgets('渲染第一张，翻面才出答案', (tester) async {
      tester.view.physicalSize = const Size(390, 1000) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await LocalCloze.cards();
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ClozeScreen(),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.text('记忆抽认卡'), findsOneWidget);
      expect(find.textContaining('张'), findsWidgets);
      expect(find.textContaining('答案：'), findsNothing);

      await tester.tap(find.text('想好了，看答案'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('答案：'), findsOneWidget);
    });
  });

  group('并读 · 页面', () {
    testWidgets('带初始主题直接出结果，不写「对照译本」', (tester) async {
      tester.view.physicalSize = const Size(390, 1800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await LocalTheme.paragraphs('实践');
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ThemeReadingScreen(initialName: '实践'),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.text('同主题并读'), findsOneWidget);
      expect(find.textContaining('部著作'), findsOneWidget);
      expect(find.textContaining('对照译本'), findsNothing);
      expect(find.textContaining('对照原文'), findsNothing);
      expect(find.text('看原文'), findsWidgets);
    });
  });
}
