// D231：概念图谱节点不再挤在一起（用户实报：政治经济学、科学社会主义
// 等分类里的知识点挤成一团，而且看起来没有连线、像孤立的）。
//
// 根因：旧布局把所有节点放在一个半径 ~k 的圆环上（n=53 时环周长仅
// ~266px，平均间距 5px），又没有足够的斥力与最小间距约束把孤立节点
// 推开，最终节点圆心间距只有 4~7px，视觉上完全重叠。
//
// 修复：初始位置改为网格铺开 + 斥力强度加倍 + 归一化后做最小间距硬性推开。
//
// D233（用户二次实报）：只看「最小间距 ≥ N」不够 —— 用户要的是
//   ① 全图里「点与点之间距离再大一点」；
//   ② 唯物论 / 政治经济学 / 科学社会主义 / 辩证法 / 认识论 这几个分类
//      内部的点别散那么开（分类要成一团）。
// 所以布局改成「按分类成簇」：节点吸向本簇锚点，最小间距分两档 ——
// 同簇 inSep(48)、异簇 outSep(86)，簇内紧凑、簇与簇之间留白。
// 筛选到单个分类时也不再为了铺满画布把点拉到 100px+（上限 56px）。
//
// 这里验可视口径：
//   · 全图：任意两点 ≥ 46px（D275 概念涨到 78 个后按 sqrt(65/点数) 收缩，
//     下限 42px，见下面「几何上限」的注释）；跨分类的最近一对 ≥ 1.4× 同分类最近一对；
//   · 分类筛选视图：任意两点 ≥ 44px，且不超过 62px（别散得太开）；
//   · 节点不溢出画布、渲染无异常。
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

/// 取当前布局里每个节点的分类（画家手里有 nodes 原始数据）。
Map<String, String> _categoryOf(WidgetTester tester) {
  for (final cp in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
    final painter = cp.painter;
    if (painter == null) continue;
    if (painter.runtimeType.toString().contains('GraphPainter')) {
      final nodes = (painter as dynamic).nodes as List;
      return {
        for (final n in nodes) '${(n as Map)['id']}': '${n['category'] ?? ''}',
      };
    }
  }
  fail('画布上应有 _GraphPainter，但没有 CustomPaint 带 GraphPainter');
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
  // 单分类视图里点距的上限：不希望为了铺满画布把点拉到 100px+
  const maxSpread = 62.0;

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
    // 分类 chip 是一条**横向** ListView，后面的分类（政治经济学 / 科学社会主义）
    // 一开始根本没 build。旧写法用 `Scrollable.first` 竖向滚，滚不到它们；
    // 点坐标落在 390 宽的视口外面 → 点击没命中 → 筛选没生效，断言其实在
    // 量全图（D275 前靠这个巧合一直是绿的）。这里改成横向拖到可见，再用
    // ensureVisible 保证 chip 完整落在视口内。
    final f = find.text(label);
    await tester.dragUntilVisible(f, find.byType(ListView).first, const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(f);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('全图：簇内够紧但不相压，簇与簇之间明显更开', (tester) async {
    await pumpGraph(tester);

    final pos = _grabPos(tester);
    expect(pos.length, greaterThanOrEqualTo(20),
        reason: '全图节点数应足够多，实际 ${pos.length}');

    final cat = _categoryOf(tester);
    final same = <double>[];
    final cross = <double>[];
    final keys = pos.keys.toList();
    for (var i = 0; i < keys.length; i++) {
      for (var j = i + 1; j < keys.length; j++) {
        final a = pos[keys[i]]!, b = pos[keys[j]]!;
        final d = math.sqrt(
            (a.dx - b.dx) * (a.dx - b.dx) + (a.dy - b.dy) * (a.dy - b.dy));
        (cat[keys[i]] == cat[keys[j]] ? same : cross).add(d);
      }
    }
    expect(same, isNotEmpty, reason: '全图里应有同分类的节点对');
    expect(cross, isNotEmpty, reason: '全图里应有跨分类的节点对');

    final minSame = same.reduce(math.min);
    final minCross = cross.reduce(math.min);
    // 同簇：65 个点时是 46px（比 D231 的 44 再大一点，点更好认）。
    //
    // D275 概念从 65 涨到 78 后，46px 在 390 宽的手机画布上已经几何上放不下：
    // 六边形铺满的极限平均点距 sqrt(面积/点数/0.866) 只有 ~55px，还要再留
    // 1.4 倍的簇间空隙。硬卡 46 只会逼着布局把点塞到边界上（实测同簇最近
    // 一对反而掉到 32px）。所以阈值按 sqrt(65/点数) 随点数收缩，下限 42px，
    // 并且下面「簇间 > 1.4 倍」的比值要求原封不动地保留。
    final sameTarget =
        math.min(46.0, math.max(42.0, 46.0 * math.sqrt(65 / pos.length)));
    expect(minSame, greaterThanOrEqualTo(sameTarget),
        reason: '同分类最近两点 ${minSame.toStringAsFixed(1)}px '
            '< ${sameTarget.toStringAsFixed(1)}px（${pos.length} 个点的目标），\n'
            '分类内部仍挤在一起。坐标：\n$pos');
    // 异簇：至少比同簇宽 1.4 倍（用户要求：分类内部收拢、簇与簇拉开）
    expect(minCross, greaterThan(minSame * 1.4),
        reason: '簇间最近 ${minCross.toStringAsFixed(1)}px 与簇内最近 '
            '${minSame.toStringAsFixed(1)}px 差得不够（不足 1.4 倍），\n'
            '分类之间看不出分界。坐标：\n$pos');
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
    expect(minD, lessThanOrEqualTo(maxSpread),
        reason: '政治经济学分类下最小节点间距 ${minD.toStringAsFixed(1)}px '
            '> ${maxSpread}px，为了铺满画布把点拉太开了。坐标：\n$pos');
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
    expect(minD, lessThanOrEqualTo(maxSpread),
        reason: '科学社会主义分类下最小节点间距 ${minD.toStringAsFixed(1)}px '
            '> ${maxSpread}px，为了铺满画布把点拉太开了。坐标：\n$pos');
    _assertInside(pos, _grabCanvas(tester));
    expect(tester.takeException(), isNull);
  });
}
