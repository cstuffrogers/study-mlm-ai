// D183：「大众哲学还是没有分开」——范围数据齐了，入口却没用上。
//
// 用户实报：v1.5.9 装好后点章节页右上角书本图标，仍然从全书第一段开始读。
// 根因不在数据（后端/离线包都带 `scope`），而在**入口**：`ChapterGuideScreen`
// 的 AppBar 图标把 `WorkReaderScreen(work, title)` 写死了，既没传 `scopeChapters`，
// 也就是全页唯一的书本图标 = 「永远整本」。
//
// 本文件钉两件事：
//   ① 真实的离线资产（assets/offline）按范围确实能裁到 86 / 160 段，且两段首尾相接；
//   ② 入口源码不许再退回「整本」：AppBar 菜单、`_openReader` 必须带范围参数，
//      延伸阅读卡片只在「同属本章主著作」时才套范围（否则会裁错书）。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'helpers/offline_assets_guard.dart';

Map<String, dynamic> _json(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _chunksOf(String work) {
  final index = _json('assets/offline/chunks_index.json');
  final meta = (index['works'] as Map)[work] as Map;
  final list = jsonDecode(
          File('assets/offline/${meta['file']}').readAsStringSync()) as List;
  return list.map((e) => (e as Map).cast<String, dynamic>()).toList();
}

Finder _pageLabel() => find.byWidgetPredicate(
      (w) => w is Text && RegExp(r'^\d+/\d+$').hasMatch(w.data ?? ''),
    );

String _label(WidgetTester tester) =>
    (tester.firstWidget(_pageLabel()) as Text).data ?? '';

int _total(String label) => int.tryParse(label.split('/').last) ?? -1;

Future<void> _pump(WidgetTester tester,
    {List<String> chapters = const <String>[], String scopeTitle = ''}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        padding: EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(1.0),
      ),
      child: MaterialApp(
        theme: AppTheme.build(),
        home: WorkReaderScreen(
          // 同一个测试里换范围 = 换 State：给 key 才能真的重建（否则 initState
          // 不重跑，量到的还是上一份分页结果）。
          key: ValueKey('reader-${chapters.length}'),
          work: '大众哲学',
          title: '第一章 建坐标系',
          scopeChapters: chapters,
          scopeTitle: scopeTitle,
          scopeKey: chapters.isEmpty ? '' : 'sec_A_00',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunks();
  });

  group('阅读器运行时：范围真的进了分页', () {
    testWidgets('带范围打开：标题写明范围，页数远少于整本', (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      final whole = _total(_label(tester));

      await _pump(tester,
          chapters: const ['第一章', '第二章'],
          scopeTitle: '第一章 绪论 ～ 第二章 唯心论、二元论和唯物论');
      await tester.pumpAndSettle();
      final scoped = _total(_label(tester));

      expect(whole, greaterThan(scoped),
          reason: '整本 $whole 页，范围 $scoped 页 —— 范围没生效');
      expect(scoped, greaterThan(0));
      // 86/380 ≈ 0.23，允许排版差异，但必须明显小于整本
      expect(scoped, lessThan((whole * 0.6).ceil()),
          reason: '范围只该含第一、二章（86 段），实际 $scoped/$whole 页');
      expect(find.textContaining('本章原文 · 第一章 绪论'), findsOneWidget,
          reason: '标题栏要说清读的是哪一段，读者才知道没在读全书');
    });
  });

  group('离线包真实数据：范围能裁出来', () {
    for (final c in const [
      ('sec_A_00', 86, 'CH-DZ-001', 'CH-DZ-086'),
      ('sec_A_01', 160, 'CH-DZ-087', 'CH-DZ-246'),
    ]) {
      test('${c.$1} → ${c.$2} 段（${c.$3} … ${c.$4}）', () {
        final sec = _json('assets/offline/sections/${c.$1}.json');
        final chapter = (sec['source_links'] as Map)['chapter'] as Map;
        final scope = chapter['scope'] as Map;
        final chapters =
            (scope['chapters'] as List).map((e) => '$e').toList();
        final picked =
            scopeReaderChunks(_chunksOf('大众哲学'), chapters);
        expect(picked.length, c.$2);
        expect(picked.first['id'], c.$3);
        expect(picked.last['id'], c.$4);
        // 范围自身的元数据必须和裁出来的段数一致（两边分别算，防止各说各的）
        expect(scope['chunk_count'], c.$2);
        expect(scope['first_chunk_id'], c.$3);
        expect(scope['last_chunk_id'], c.$4);
      });
    }

    test('范围之外不夹带：第五章一片不进，前四章一片不落', () {
      final sec = _json('assets/offline/sections/sec_A_00.json');
      final scope = ((sec['source_links'] as Map)['chapter'] as Map)['scope']
          as Map;
      final all = _chunksOf('大众哲学');
      final a00 = scopeReaderChunks(
          all, (scope['chapters'] as List).map((e) => '$e').toList());
      final sec1 = _json('assets/offline/sections/sec_A_01.json');
      final scope1 = ((sec1['source_links'] as Map)['chapter'] as Map)['scope']
          as Map;
      final a01 = scopeReaderChunks(
          all, (scope1['chapters'] as List).map((e) => '$e').toList());
      expect(a00.length + a01.length, 246);
      expect(a00.any((c) => c['id'] == 'CH-DZ-247'), isFalse);
      expect(a01.any((c) => c['id'] == 'CH-DZ-001'), isFalse);
      // id 连续不重叠
      expect({...a00.map((c) => c['id']), ...a01.map((c) => c['id'])}.length,
          246);
    });
  });

  group('入口源码门禁（防回退）', () {
    final src = File('lib/screens/chapter_guide_screen.dart').readAsStringSync();

    test('AppBar 用的是 _readerEntry()，不再是硬编码整本的 IconButton', () {
      expect(src, contains('if (_localWork.isNotEmpty) _readerEntry(),'));
      // 无范围的章节才走单图标（IconButton + 整本）；有范围时必须走菜单。
      expect(src, contains('if (_scopeChapters.isEmpty) {'));
      expect(src, contains('return PopupMenuButton<String>('));
      expect(src, isNot(contains('builder: (_) => WorkReaderScreen(\n                    work: _localWork,')));
    });

    test('_openReader 会把范围参数传给阅读器', () {
      expect(src, contains('scopeChapters: scoped ? _scopeChapters'));
      expect(src, contains("scopeKey: scoped ? _scopeKey : ''"));
      expect(src, contains('scopeKey: scoped ? _scopeKey : '),
          reason: '范围视图的阅读进度必须和整本分开存');
    });

    test('有范围时同时给「读本章原文」与「读整本原文」两个入口', () {
      expect(src, contains("title: '读本章原文'"));
      expect(src, contains("title: '读整本原文'"));
      expect(src, contains("onSelected: (v) => _openReader(whole: v == 'whole')"));
    });

    test('延伸阅读卡片只在同属本章主著作时才套范围', () {
      expect(src, contains('localWork == _localWork'),
          reason: '延伸阅读指向别的书时套用本章章名会把那本书裁错');
    });
  });
}
