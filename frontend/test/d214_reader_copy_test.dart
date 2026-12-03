// D214：读者可见文案里不许出现内部数据结构名「分片」
//
// 问题（D214 体检）：`分片` 是 chunk 的直译，读者读不出它是「原文段落」。
// 它出现在读者真会点的地方：结果页/测试页/错题本的「溯源 原文分片」按钮、
// 申诉提示与回执、站内帮助的错题本说明、溯源失败提示、导读溯源说明。
//
// 这里钉住三件事：
//   ① lib/ 里**非注释**代码（含字符串）不出现「分片」；
//   ② 三处溯源按钮统一写「溯源 原文段落」；
//   ③ 申诉回执与失败提示的新措辞在源码里。
// 注释里保留「分片」是对的 —— 那是给维护者看的 chunk 术语。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 把行内注释截掉（引号里的 `//` 不算注释）。
String _stripComment(String line) {
  String? inS;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inS != null) {
      if (ch == '\\') {
        i++;
        continue;
      }
      if (ch == inS) inS = null;
    } else if (ch == '"' || ch == "'") {
      inS = ch;
    } else if (ch == '/' && i + 1 < line.length && line[i + 1] == '/') {
      return line.substring(0, i);
    }
  }
  return line;
}

void main() {
  test('lib/ 的非注释代码里不出现「分片」', () {
    final hits = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = _stripComment(lines[i]);
        if (code.contains('分片')) hits.add('${f.path}:${i + 1}: ${code.trim()}');
      }
    }
    expect(hits, isEmpty,
        reason: '「分片」是内部数据结构名，读者看不懂，应改成「原文段落」：\n${hits.join('\n')}');
  });

  test('三处溯源按钮统一写「溯源 原文段落」', () {
    for (final p in const [
      'lib/widgets/quiz_review_card.dart',
      'lib/screens/chapter_test.dart',
      'lib/screens/test_history_screen.dart',
    ]) {
      final src = File(p).readAsStringSync();
      expect(src.contains("label: '溯源 原文段落'"), isTrue, reason: '$p 的溯源按钮文案没改');
    }
  });

  test('申诉提示、回执、溯源失败提示都是「原文段落」口径', () {
    expect(File('lib/offline/local_insight.dart').readAsStringSync(),
        contains('请对照原文段落再核一遍'));
    expect(File('lib/widgets/quiz_appeal_dialog.dart').readAsStringSync(),
        contains('「溯源 原文段落」核对原句'));
    expect(File('lib/widgets/chunk_tag.dart').readAsStringSync(),
        contains('未找到这段原文'));
    expect(File('lib/widgets/guide_dialog.dart').readAsStringSync(),
        contains('「溯源 原文段落」按钮'));
  });
}
