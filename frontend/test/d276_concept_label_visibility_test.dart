// D276：概念图上的概念名字必须看得见（用户实报两件事）。
//
// ① 「认识论」视图里「思维的此岸性」这个节点看不到文字，点一下才出来；
// ② 「矛盾的普遍性与特殊性」的名字没显示全（被省略号截了）。
//
// 根因都在标签排版：旧代码把标签当「可选的装饰」—— 按重要度依次放，跟已有
// 标签（或节点）撞上就直接 `continue`（这一档先不画），而且只有一行、
// `maxWidth: 84` + `ellipsis: '…'`。于是：
//   · 挤的地方整条标签消失，节点上只剩一个没字的圆点，看着像「字被遮住了」；
//   · 10 个汉字（~100px）在 84px 里必然截断。
//
// 现在：每个标签依次试四个方位（下 → 上 → 右 → 左），放不下再换小一号字体
// 补试四个斜角；长名字允许折两行（`maxLines: 2`）。仍未放下的会记进
// `labelHidden`，被省略号截掉的记进 `labelClipped`，都能被测试直接盯住。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

/// 取当前画布的 `_GraphPainter`（文件私有类，用 dynamic 读它的字段）。
dynamic _painter(WidgetTester tester) {
  for (final cp in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
    final p = cp.painter;
    if (p == null) continue;
    if (p.runtimeType.toString().contains('GraphPainter')) return p;
  }
  fail('画布上应有 _GraphPainter');
}

/// 当前视图里每个节点的 id → 名字。
Map<String, String> _nodeNames(WidgetTester tester) {
  final nodes = (_painter(tester).nodes as List).cast<Map>();
  return {
    for (final n in nodes) '${n['id']}': '${n['name']}',
  };
}

/// 当前视图里「名字 → 标签外框」。
Map<String, Rect> _labelRectsByName(WidgetTester tester) {
  final names = _nodeNames(tester);
  final rects = (_painter(tester).labelRects as Map).cast<String, Rect>();
  return {
    for (final e in rects.entries) names[e.key] ?? e.key: e.value,
  };
}

Set<String> _hiddenNames(WidgetTester tester) {
  final names = _nodeNames(tester);
  final hidden = (_painter(tester).labelHidden as Set).cast<String>();
  return {for (final id in hidden) names[id] ?? id};
}

Set<String> _clippedNames(WidgetTester tester) {
  final names = _nodeNames(tester);
  final clipped = (_painter(tester).labelClipped as Set).cast<String>();
  return {for (final id in clipped) names[id] ?? id};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    await LocalConcepts.ensure();
  });

  Future<void> pumpGraph(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 780) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.build(), home: const ConceptGraphScreen()),
    );
    // 页面有常驻动画，不能用 pumpAndSettle
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  /// 点分类 chip。chip 是**横向** ListView：先拖回最左（保证后面的分类能被
  /// build 出来），再横向拖到目标可见，最后 ensureVisible + 点。
  Future<void> tapCategory(WidgetTester tester, String label) async {
    final row = find.byType(ListView).first;
    await tester.drag(row, const Offset(500, 0));
    await tester.pump(const Duration(milliseconds: 300));
    final f = find.text(label);
    await tester.dragUntilVisible(f, row, const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(f.first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(f.first);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('全图：绝大多数节点带标签，且没有一个名字被省略号截断',
      (tester) async {
    await pumpGraph(tester);
    final names = _nodeNames(tester);
    final rects = _labelRectsByName(tester);
    expect(names.length, greaterThanOrEqualTo(70),
        reason: '全图概念数应足够多，实际 ${names.length}');

    final clipped = _clippedNames(tester);
    expect(clipped, isEmpty,
        reason: '这些概念的名字被省略号截了（应折两行而不是截断）：$clipped');

    // 89 个点时挤不下的会退成「只有点、没有字」，但不能大面积消失（约不超过 16%）。
    final hidden = _hiddenNames(tester);
    expect(hidden.length, lessThanOrEqualTo(14),
        reason: '全图里 ${hidden.length} 个概念没有标签（上限 14）：$hidden');
    expect(rects.length + hidden.length, names.length,
        reason: '每个节点要么有标签、要么记进 labelHidden，不能两边都漏');

    final canvas = _painter(tester).canvasSize as Size;
    for (final e in rects.entries) {
      expect(e.value.left, greaterThanOrEqualTo(0.0), reason: '${e.key} 标签出画布左边');
      expect(e.value.top, greaterThanOrEqualTo(0.0), reason: '${e.key} 标签出画布上边');
      expect(e.value.right, lessThanOrEqualTo(canvas.width),
          reason: '${e.key} 标签出画布右边');
      expect(e.value.bottom, lessThanOrEqualTo(canvas.height),
          reason: '${e.key} 标签出画布下边');
    }
  });

  testWidgets('认识论：17 个概念全部带标签，「思维的此岸性」看得见字',
      (tester) async {
    await pumpGraph(tester);
    await tapCategory(tester, '认识论');

    final names = _nodeNames(tester);
    expect(names.length, 17, reason: '认识论应有 17 个概念，实际 ${names.length}');
    expect(names.values, contains('思维的此岸性'));

    final hidden = _hiddenNames(tester);
    expect(hidden, isEmpty, reason: '认识论视图有节点没标签（点开才看得到字）：$hidden');
    final clipped = _clippedNames(tester);
    expect(clipped, isEmpty, reason: '认识论视图有名字被截断：$clipped');
    expect(_labelRectsByName(tester).containsKey('思维的此岸性'), isTrue,
        reason: '「思维的此岸性」的标签没画出来');
  });

  testWidgets('辩证法：「矛盾的普遍性与特殊性」名字完整显示（折两行，不截断）',
      (tester) async {
    await pumpGraph(tester);
    await tapCategory(tester, '辩证法');

    final names = _nodeNames(tester);
    expect(names.values, contains('矛盾的普遍性与特殊性'));

    final rects = _labelRectsByName(tester);
    final rect = rects['矛盾的普遍性与特殊性'];
    expect(rect, isNotNull, reason: '「矛盾的普遍性与特殊性」没有标签');
    expect(_clippedNames(tester), isEmpty,
        reason: '有名字被省略号截了：${_clippedNames(tester)}');
    // 10 个汉字一行放不下：标签应折成两行（高度约两倍字号），而不是被截成一行。
    expect(rect!.height, greaterThan(18.0),
        reason: '标签高度 ${rect.height} 说明没有折行（10 个汉字一行放不下）');
    expect(rect.width, greaterThan(40.0),
        reason: '标签宽度 ${rect.width} 太窄，名字大概率被截了');
  });

  testWidgets('每个分类视图：可见节点都带标签，没有截断', (tester) async {
    await pumpGraph(tester);
    for (final c in ['唯物论', '辩证法', '认识论', '历史观', '政治经济学', '科学社会主义']) {
      await tapCategory(tester, c);
      final names = _nodeNames(tester);
      expect(names, isNotEmpty, reason: '$c 视图应至少有一个概念');
      expect(_hiddenNames(tester), isEmpty, reason: '$c 视图里有节点没标签');
      expect(_clippedNames(tester), isEmpty, reason: '$c 视图里有名字被截断');
      expect(_labelRectsByName(tester).length, names.length,
          reason: '$c 视图标签数 ${_labelRectsByName(tester).length} '
              '与节点数 ${names.length} 不一致');
    }
  });
}
