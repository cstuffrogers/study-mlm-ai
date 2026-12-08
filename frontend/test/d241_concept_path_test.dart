// P1-5：概念链路查询（「A 是怎么推到 B 的」）。
//
// 锁五件事：
//  1. 同一对概念每次都给出同一条最短链（BFS 确定性）；
//  2. 每一步都带真实分片出处（`source` 是本机语料里真存在的前缀 id）与原文句子；
//  3. 分属两条链的概念之间 `found=false`，**不编造桥接概念**；
//  4. 自己到自己 0 步；
//  5. 页面把每一步渲染出来并带「原文：」与步数。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/concept_path_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    await LocalConcepts.ensure();
  });

  test('最短链路每一步都有真实出处与原文句子', () async {
    final r = await LocalConcepts.path('商品', '国家');
    expect(r['found'], isTrue);
    final steps = (r['steps'] as List).cast<Map<String, dynamic>>();
    expect(steps, isNotEmpty);
    expect(r['hops'], steps.length);
    for (final s in steps) {
      final cid = '${s['source']}';
      expect(cid.isNotEmpty, isTrue, reason: '没有出处的边不该参与连通');
      // 出处必须是本机语料里真存在的分片
      await OfflineContent.ensureChunkForId(cid);
      expect(OfflineContent.chunk(cid), isNotNull, reason: '出处分片必须真实存在: $cid');
      expect('${s['quote']}'.isNotEmpty, isTrue, reason: '每步要能读出原文句子');
      expect('${s['from']['name']}', isNotEmpty);
      expect('${s['to']['name']}', isNotEmpty);
    }
    // 首尾对上
    expect('${steps.first['from']['name']}', '商品');
    expect('${steps.last['to']['name']}', '国家');
  });

  test('同一对概念查两次给出同一条链（不随机）', () async {
    final a = await LocalConcepts.path('商品', '国家');
    final b = await LocalConcepts.path('商品', '国家');
    String sig(Map<String, dynamic> r) => (r['steps'] as List)
        .cast<Map<String, dynamic>>()
        .map((s) => '${s['from']['name']}>${s['to']['name']}')
        .join('|');
    expect(sig(a), sig(b));
  });

  test('跨领域也走得出链路，每一步都有原文出处', () async {
    // D272 之前这里断言的是「连不上」（唯物论那一簇自成一座岛）；
    // 补了「社会存在→物质」「社会意识→意识」「生产方式→商品」之后两簇接通，
    // 这条改成钉「接通之后每一步仍然有真实出处」。
    final r = await LocalConcepts.path('哲学基本问题', '商品');
    expect(r['found'], isTrue);
    final steps = (r['steps'] as List).cast<Map<String, dynamic>>();
    expect(steps, isNotEmpty);
    expect(r['hops'], steps.length);
    for (final s in steps) {
      expect('${s['source']}', startsWith('CH-'));
      expect('${s['quote']}', isNotEmpty);
    }
  });

  test('同一个概念 0 步，未收录的名字不报链路', () async {
    final same = await LocalConcepts.path('实践', '实践');
    expect(same['found'], isTrue);
    expect(same['hops'], 0);
    final none = await LocalConcepts.path('实践', '根本不存在的概念');
    expect(none['found'], isFalse);
    expect(none['from'], isNull);
  });

  testWidgets('链路页渲染每一步与原文出处', (tester) async {
    tester.view.physicalSize = const Size(420, 2400) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const ConceptPathScreen(fromName: '商品', toName: '国家'),
    ));
    // 页面进来会自动查一次链路：真实异步（取分片原文），交给 runAsync 跑完
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump(const Duration(milliseconds: 120));
      if (find.textContaining('原文：').evaluate().isNotEmpty) break;
    }

    expect(find.text('概念链路'), findsOneWidget);
    expect(find.textContaining('共 '), findsWidgets);
    expect(find.text('商品 → 生产关系'), findsOneWidget);
    expect(find.textContaining('原文：'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
