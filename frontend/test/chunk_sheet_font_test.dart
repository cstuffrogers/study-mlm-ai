// 「相关原文」底部弹层的字号门禁（v1.5.5）。
//
// 用户实报：底部弹层正文太小、且选中文字不弹本应用的追问面板。
// 这里锁住两件事，避免以后改小或改回「只屏蔽、不挂面板」：
//  1. 两个弹层（原著分片卡片 / 本章导读卡片）都要挂 SheetSelectionAsk；
//  2. 正文基准字号不许退回 14（卡片）/ 12.5（导读卡片）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/theme/app_theme.dart';
import 'package:marxism_reader/widgets/chat_markdown.dart';

String _read(String p) => File(p).readAsStringSync();

void main() {
  group('「相关原文」弹层字号', () {
    test('原著分片卡片：正文 16.5、标题 17、徽章 12、溯源说明 13', () {
      final src = _read('lib/widgets/chunk_tag.dart');
      expect(src, contains('baseFontSize: 16.5'),
          reason: '卡片正文要走 ChatMarkdown 的放大基准字号');
      expect(src, contains('fontSize: 17'), reason: '标题 17');
      expect(src, contains('fontSize: 12, color: color, fontWeight: FontWeight.w700'),
          reason: '层级/权威度徽章 12');
      expect(src, contains('fontSize: 13, color: AppColors.ink500, height: 1.55'),
          reason: '底部溯源说明 13');
    });

    test('本章导读卡片：正文 16、小题 14、标题 17', () {
      final src = _read('lib/widgets/chunk_tag.dart');
      expect(src, contains('fontSize: 16, height: 1.6, color: AppColors.ink700'),
          reason: '导读说明正文 16');
      expect(src, contains('fontSize: 16, height: 1.65, color: AppColors.ink700'),
          reason: '本题解析正文 16');
      expect(src, contains('fontSize: 14, fontWeight: FontWeight.w700'),
          reason: '「本题解析」小标题 14');
    });

    test('两个弹层都挂 SheetSelectionAsk（选中即浮出五模式面板）', () {
      final src = _read('lib/widgets/chunk_tag.dart');
      expect('SheetSelectionAsk('.allMatches(src).length, 2);
      expect(src, isNot(contains('child: SelectionArea(')));
    });

    test('ChatMarkdown 暴露 baseFontSize，默认仍是对话用的 14', () {
      final src = _read('lib/widgets/chat_markdown.dart');
      expect(src, contains('this.baseFontSize = 14'));
      expect(src, contains('_md(context, d, fontSize: baseFontSize)'));
    });

    test('原著卡片里的 ChatMarkdown 必须关掉自带选择（否则浮框不弹）', () {
      final src = _read('lib/widgets/chunk_tag.dart');
      expect(src, contains('selectable: false'),
          reason: 'MarkdownBody(selectable: true) 会渲染 SelectableText.rich，'
              '抢走长按手势，外层 SelectionArea 收不到选区 → 释义浮框永不出现');
      final md = _read('lib/widgets/chat_markdown.dart');
      expect(md, contains('this.selectable = true'), reason: '聊天气泡仍默认可选');
      expect(md, contains('selectable: selectable'), reason: '开关要真的传给 MarkdownBody');
    });

    testWidgets('弹层正文不能渲染 SelectableText（它会抢走长按手势）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: SelectionArea(
            child: ChatMarkdown(text: '测试一段原著正文。', selectable: false),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing,
          reason: 'SelectableText 在外层 SelectionArea 里会赢走手势，浮框不弹');
      expect(find.textContaining('测试一段原著正文'), findsWidgets);

      // 聊天气泡仍然自带选择（默认 true）
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const Scaffold(body: ChatMarkdown(text: '测试一段原著正文。')),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsWidgets);
    });

    test('弹层选区上限放宽到 2000 字，拖过头不会把浮框弄消失', () {
      final src = _read('lib/widgets/sheet_selection_ask.dart');
      expect(src, contains('_maxSelection = 2000'));
      expect(src, isNot(contains('t.length >= 500')));
    });
  });
}
