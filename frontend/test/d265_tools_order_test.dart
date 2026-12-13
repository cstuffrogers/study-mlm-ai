// D265：功能中心按使用频率重排的门禁。
//
// 排序口径写在 `lib/screens/tools_screen.dart` 文件头：**越常用越靠上**，
// 分五组（每天用 / 每次学完会点 / 隔几天看一次 / 想深挖时才用 / 配置与说明），
// 组内按学习闭环的先后（读 → 测 → 记 → 回顾 → 配置）。
//
// 这个门禁钉三件事：
//  1. 入口数仍是 19 项，一个不多一个不少（d256 也数条目，这里再钉一次顺序）；
//  2. 顺序就是上面这套频率顺序——有人往中间随手插一条会立刻红；
//  3. 界面真的按组渲染：五个组标题各出现一次，且「今日」在「原著浏览」上面。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/screens/tools_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

/// 频率顺序（从高到低）：组名 + 该组内的入口名。
const _expected = <String, List<String>>{
  '每天用': ['今日', '原著浏览', '导入书籍', '学习计划'],
  '每次学完会点': ['错题本', '读书笔记', '概念词典'],
  '隔几天看一次': ['学习分析', '学习日历', '我的勋章', '同主题并读'],
  '想深挖时才用': ['思想史脉络', '写作训练', '对话历史'],
  '配置与说明': ['语音包设置', 'LLM 大模型 API 配置', '本机数据', '关于', '法律与隐私'],
};

List<MapEntry<String, String>> _entries() {
  final src = File('lib/screens/tools_screen.dart').readAsStringSync();
  return RegExp(r"_ToolItem\(\s*'([^']+)',\s*'([^']+)'")
      .allMatches(src)
      .map((m) => MapEntry(m.group(1)!, m.group(2)!))
      .toList();
}

void main() {
  group('排序口径', () {
    test('入口仍是 19 项，且顺序就是频率顺序', () {
      final entries = _entries();
      final expectedFlat = [
        for (final g in _expected.entries)
          for (final title in g.value) MapEntry(g.key, title),
      ];
      expect(entries.length, 19);
      expect(entries.map((e) => e.value).toList(),
          expectedFlat.map((e) => e.value).toList(),
          reason: '入口顺序被改动：越常用越靠上，别往中间随手插');
      expect(entries.map((e) => e.key).toList(),
          expectedFlat.map((e) => e.key).toList(),
          reason: '分组顺序/归属被改动');
    });

    test('每组连续出现，同一组不会拆成两段', () {
      final groups = _entries().map((e) => e.key).toList();
      final seen = <String>{};
      String? prev;
      for (final g in groups) {
        if (g != prev) {
          expect(seen.contains(g), isFalse,
              reason: '「$g」这一组被拆成两段，必须连续');
          seen.add(g);
          prev = g;
        }
      }
    });

    test('每天都用的四个入口排在最前', () {
      final titles = _entries().map((e) => e.value).take(4).toList();
      expect(titles, ['今日', '原著浏览', '导入书籍', '学习计划']);
    });
  });

  group('界面按组渲染', () {
    testWidgets('五个组标题各出现一次，且「今日」排在「原著浏览」上面',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const ToolsScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      for (final g in _expected.keys) {
        expect(find.text(g), findsOneWidget, reason: '组标题「$g」应出现一次');
      }
      // 首个入口在「原著浏览」上面（同一屏内比较纵向位置）。
      final todayY = tester.getTopLeft(find.text('今日')).dy;
      final sourceY = tester.getTopLeft(find.text('原著浏览')).dy;
      expect(todayY, lessThan(sourceY));

      // 空视口不该出现溢出：窄屏由 d219 覆盖，这里只看组标题不会挤爆。
      expect(tester.takeException(), isNull);
    });
  });
}
