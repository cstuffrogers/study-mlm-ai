// D193 文案对账门禁：
//  1. 「关于」页里写的入口路径「功能 → X」，X 必须真的是「功能」页上的菜单项名。
//     原写「AI 大模型 API 配置」，而菜单里叫「LLM 大模型 API 配置」—— 用户按指引找不到。
//  2. 「关于」页对延伸阅读分档的描述，档位名必须能在渲染端 `_kindLabel` 里找到对应。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String rel) => File(rel).readAsStringSync();

void main() {
  final tools = _read('lib/screens/tools_screen.dart');
  final about = _read('lib/screens/about_screen.dart');
  final guide = _read('lib/screens/chapter_guide_screen.dart');

  test('「关于」页提到的功能入口名都真的存在', () {
    final items = RegExp(r"_ToolItem\('([^']+)'")
        .allMatches(tools)
        .map((m) => m.group(1)!)
        .toList();
    expect(items.length, greaterThan(5), reason: '没抓到功能中心菜单项');

    final paths = RegExp('「功能 → ([^」]+)」')
        .allMatches(about)
        .map((m) => m.group(1)!)
        .toList();
    expect(paths, isNotEmpty, reason: '「关于」页应当写明入口路径');
    for (final p in paths) {
      final hit = items.any((it) => it.contains(p) || p.contains(it));
      expect(hit, isTrue, reason: '「关于」页写的入口「功能 → $p」在功能中心里没有，菜单项有：$items');
    }
  });

  test('「关于」页描述的延伸阅读分档与渲染端一致', () {
    // 渲染端四档：classic / historical / private / contested
    for (final k in ['classic', 'historical', 'private', 'contested']) {
      expect(guide.contains("'$k':"), isTrue, reason: '渲染端缺少分档 $k');
    }
    final m = RegExp('延伸阅读([^。]*)').firstMatch(about);
    expect(m, isNotNull);
    final sentence = m!.group(1)!;
    for (final pair in {
      '经典': 'classic',
      '历史': 'historical',
      '民间': 'private',
      '争议': 'contested',
    }.entries) {
      if (sentence.contains(pair.key)) {
        expect(guide.contains("'${pair.value}':"), isTrue,
            reason: '「关于」页提到「${pair.key}」，渲染端应有 ${pair.value} 档');
      }
    }
  });
}
