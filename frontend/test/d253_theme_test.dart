// D253：同主题并读（B6）—— D255 起记忆抽认卡已下线，本文件只留并读。
//
// 并读钉三件事：
//  1. 只列「真的提到这个概念」的段落，命中不到就说没有；
//  2. 每部著作最多 2 条、总共最多 12 条（再多就成了检索结果列表）；
//  3. 每条的句子都来自真实分片（`chunk_id` 可溯源）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_theme.dart';
import 'package:marxism_reader/offline/offline_content.dart';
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

    test('组合式词条整词零命中时拆词兜底（物质与意识）', () async {
      // 知识点标题常写「A与B」，原文从来不这样连写。整词零命中时按 A、B 各搜一遍，
      // 并把用了哪几个词如实交给界面（不能假装这些段落是同一句里并提的）。
      final r = await LocalTheme.paragraphs('物质与意识');
      expect(r['found'], true);
      final split = (r['split'] as List).map((e) => '$e').toList();
      expect(split, containsAll(<String>['物质', '意识']));
      expect((r['works'] as List).length, greaterThanOrEqualTo(2));
      for (final w in (r['works'] as List).cast<Map>()) {
        expect((w['chunks'] as List).length,
            lessThanOrEqualTo(LocalTheme.maxPerWork));
      }
    });

    test('拆词兜底不吞掉真正的零命中', () async {
      final r = await LocalTheme.paragraphs('量子纠缠zzz');
      expect(r['found'], false);
      expect((r['split'] as List?) ?? const [], isEmpty);
    });

    test('splitPhrase 只拆组合式写法，不拆单一名词', () {
      expect(LocalTheme.splitPhrase('物质与意识'), ['物质', '意识']);
      expect(LocalTheme.splitPhrase('普及与提高·两个标准'), ['普及', '提高', '两个标准']);
      expect(LocalTheme.splitPhrase('实践'), isEmpty);
      expect(LocalTheme.splitPhrase('革命不是请客吃饭'), isEmpty);
    });

    test('总结句切主词兜底，只报真正命中的那一个词', () async {
      // 知识点标题常是总结句（「实践的直接现实性」），原文不会这样连写；整词与拆词都
      // 零命中时切出主词再搜。切法只认明确切分点（是 / 的 / ： / 括号 / 名词尾巴）。
      final a = await LocalTheme.paragraphs('实践的直接现实性');
      expect(a['found'], true);
      expect(a['splitKind'], 'head');
      expect((a['split'] as List).map((e) => '$e').toList(), ['实践']);
      expect((a['works'] as List), isNotEmpty);

      // 「A是B」只留 A，不能把「对立统一是辩证法」这种半句也报给用户
      final b = await LocalTheme.paragraphs('对立统一是辩证法的核心');
      expect(b['found'], true);
      expect((b['split'] as List).map((e) => '$e').toList(), ['对立统一']);

      // 括号里的补充说明、名词尾巴都削掉
      final c = await LocalTheme.paragraphs('调查研究（领导方法）');
      expect(c['found'], true);
      expect((c['split'] as List).map((e) => '$e').toList(), ['调查研究']);
      final d = await LocalTheme.paragraphs('巴黎公社经验');
      expect(d['found'], true);
      expect((d['split'] as List).map((e) => '$e').toList(), ['巴黎公社']);
    });

    test('切主词不误切：单一名词与真零命中都不动', () async {
      final a = await LocalTheme.paragraphs('实践');
      expect(a['splitKind'], '');
      expect((a['split'] as List?) ?? const [], isEmpty);
      // 原文确实没这个说法（「农民同盟军」是后人概括）→ 如实报没有，不硬凑
      final b = await LocalTheme.paragraphs('农民同盟军');
      expect(b['found'], false);
      expect((b['split'] as List?) ?? const [], isEmpty);
    });

    test('headPhrases 只给主词候选，不产生碎词', () {
      expect(LocalTheme.headPhrases('调查研究（领导方法）'), ['调查研究']);
      expect(LocalTheme.headPhrases('阶级斗争是历史动力'), ['阶级斗争']);
      expect(LocalTheme.headPhrases('帝国主义五大基本特征'), ['帝国主义']);
      expect(LocalTheme.headPhrases('异化劳动四重规定'), ['异化劳动']);
      expect(LocalTheme.headPhrases('农民同盟军'), isEmpty);
      expect(LocalTheme.headPhrases('实践'), isEmpty);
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

    testWidgets('切主词找到的段落，页面写明是按哪个词找的', (tester) async {
      tester.view.physicalSize = const Size(390, 1800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await LocalTheme.paragraphs('实践的直接现实性');
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ThemeReadingScreen(initialName: '实践的直接现实性'),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.textContaining('这样连写'), findsOneWidget);
      expect(find.textContaining('按「实践」找的段落'), findsOneWidget);
      // 这一层不是「两半各找各的」，不能套用拆词那句
      expect(find.textContaining('两半不是同一句里并提'), findsNothing);
    });
  });
}
