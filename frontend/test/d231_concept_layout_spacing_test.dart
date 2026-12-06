// D231：概念图谱节点不再挤在一起（用户实报：政治经济学、科学社会主义
// 等分类里的知识点挤成一团，而且看起来没有连线、像孤立的）。
//
// 根因：旧布局把所有节点放在一个半径 ~k 的圆环上（n=53 时环周长仅
// ~266px，平均间距 5px），又没有足够的斥力与最小间距约束把孤立节点
// 推开，最终节点圆心间距只有 4~7px，视觉上完全重叠。
//
// 修复：初始位置改为网格铺开 + 斥力强度加倍 + 居中引力 + 归一化后
// 做一次最小间距（44px）硬性推开。节点半径进一步缩小到 6~10px，
// 让点与点之间留出更宽的可读间距。
//
// 这里验可视口径：全图与分类筛选视图下，任意两个节点圆心间距
// 都不小于 minSep（44px），且页面渲染无异常。
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

/// 从页面里取当前布局的节点坐标表。
/// `_GraphPainter` 是文件私有类，用 dynamic 取它的 pos 字段。
Map<String, Offset> _grabPos(WidgetTester tester) {
  // 页面上可能有多个 CustomPaint（图例等），找 _GraphPainter
  for (final cp in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
    final painter = cp.painter;
    if (painter == null) continue;
    if (painter.runtimeType.toString().contains('GraphPainter')) {
      return (painter as dynamic).pos as Map<String, Offset>;
    }
  }
  fail('画布上应有 _GraphPainter，但没有 CustomPaint 带 GraphPainter');
}

/// 取 _GraphPainter 记录的画布尺寸（用于校验节点不溢出画布）。
Size _grabCanvas(WidgetTester tester) {
  for (final cp in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
    final painter = cp.painter;
    if (painter == null) continue;
    if (painter.runtimeType.toString().contains('GraphPainter')) {
      return (painter as dynamic).canvasSize as Size;
    }
  }
  fail('画布上应有 _GraphPainter，但没有 CustomPaint 带 GraphPainter');
}

/// 断言所有节点都在画布内（留 1px 浮点容差）。
void _assertInside(Map<String, Offset> pos, Size cs) {
  for (final o in pos.values) {
    expect(o.dx, inInclusiveRange(0.0, cs.width),
        reason: '节点 x ${o.dx.toStringAsFixed(1)} 超出画布宽 ${cs.width}');
    expect(o.dy, inInclusiveRange(0.0, cs.height),
        reason: '节点 y ${o.dy.toStringAsFixed(1)} 超出画布高 ${cs.height}');
  }
}

/// 计算 pos 中任意两点的最小间距。
double _minPairDistance(Map<String, Offset> pos) {
  final pts = pos.values.toList();
  if (pts.length < 2) return double.infinity;
  var min = double.infinity;
  for (var i = 0; i < pts.length; i++) {
    for (var j = i + 1; j < pts.length; j++) {
      final dx = pts[i].dx - pts[j].dx;
      final dy = pts[i].dy - pts[j].dy;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < min) min = d;
    }
  }
  return min;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const minSep = 44.0;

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
    // 不能用 pumpAndSettle：页面里常有常驻动画
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> tapCategory(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('全图：任意两个节点圆心间距不小于 44px', (tester) async {
    await pumpGraph(tester);

    final pos = _grabPos(tester);
    // 全图应有 53 个节点
    expect(pos.length, greaterThanOrEqualTo(20),
        reason: '全图节点数应足够多，实际 ${pos.length}');

    final minD = _minPairDistance(pos);
    expect(minD, greaterThanOrEqualTo(minSep),
        reason: '最小节点间距 ${minD.toStringAsFixed(1)}px < ${minSep}px，\n'
            '节点仍挤在一起。节点坐标：\n$pos');
    _assertInside(pos, _grabCanvas(tester));
    expect(tester.takeException(), isNull);
  });

  testWidgets('政治经济学分类：节点不再挤在一起', (tester) async {
    await pumpGraph(tester);
    await tapCategory(tester, '政治经济学');

    final pos = _grabPos(tester);
    expect(pos.length, greaterThanOrEqualTo(3),
        reason: '政治经济学分类应有多个节点，实际 ${pos.length}');

    final minD = _minPairDistance(pos);
    expect(minD, greaterThanOrEqualTo(minSep),
        reason: '政治经济学分类下最小节点间距 ${minD.toStringAsFixed(1)}px '
            '< ${minSep}px，节点仍挤在一起。坐标：\n$pos');
    _assertInside(pos, _grabCanvas(tester));
    expect(tester.takeException(), isNull);
  });

  testWidgets('科学社会主义分类：节点不再挤在一起', (tester) async {
    await pumpGraph(tester);
    await tapCategory(tester, '科学社会主义');

    final pos = _grabPos(tester);
    expect(pos.length, greaterThanOrEqualTo(3),
        reason: '科学社会主义分类应有多个节点，实际 ${pos.length}');

    final minD = _minPairDistance(pos);
    expect(minD, greaterThanOrEqualTo(minSep),
        reason: '科学社会主义分类下最小节点间距 ${minD.toStringAsFixed(1)}px '
            '< ${minSep}px，节点仍挤在一起。坐标：\n$pos');
    _assertInside(pos, _grabCanvas(tester));
    expect(tester.takeException(), isNull);
  });
}
