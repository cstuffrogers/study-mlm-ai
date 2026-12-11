// D280：修「查找说有 22 处，实际只看到 10 几处 / 跳到那页却没有这个词」。
//
// 两个真因（都已在这里门禁住）：
//   1. 下标口径不一致：段落里可能带 `\n`，分页与渲染先把它去掉，查找却在原始
//      段落上算下标 —— 每遇到一个换行就比页面上的真实位置多一位，染底错位。
//   2. 跨页段落：命中下标是「整段坐标」，页面上渲染的只是这一截；跳转又用的是
//      「段首在哪一页」，于是跳到第 1 页而词在第 3 页，跳过去当然看不见。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/reader_paginator.dart';

const _style = TextStyle(fontSize: 16, height: 1.6);

/// 一段长正文：重复整句，保证跨多页。
String _longParagraph({int times = 60}) => List<String>.generate(
        times,
        (i) => '第$i句：马克思和恩格斯在《德意志意识形态》里把这件事说得很清楚，'
            '这一段故意写长以便跨页。')
    .join();

void main() {
  group('readerFindTexts（页面口径）', () {
    test('去换行：下标落在页面上真正渲染的文字里', () {
      final texts = readerFindTexts(const ['马克思\n主义', '  平等\n\n']);
      expect(texts, ['马克思主义', '平等']);
      // 原始段落里 主义 在 4，页面口径里在 3
      expect(readerFindHits(texts, '主义').single.start, 3);
    });

    test('与段落一一对应，数量不变', () {
      final texts = readerFindTexts(const ['甲', '乙\n丙', '丁']);
      expect(texts.length, 3);
    });
  });

  group('跨页段落的命中定位', () {
    late ReaderDoc doc;
    late List<Map<int, int>> starts;
    late List<String> paragraphs;
    late List<String> texts;
    late List<ReaderFindHit> hits;

    setUp(() {
      paragraphs = <String>[
        '开头一段说明为什么读这篇。',
        _longParagraph(),
        '结尾一段收束。',
      ];
      texts = readerFindTexts(paragraphs);
      doc = ReaderPaginator.paginate(
        paragraphs: paragraphs,
        width: 320,
        height: 420,
        style: _style,
      );
      starts = ReaderPaginator.pieceStarts(doc);
      hits = readerFindHits(texts, '马克思');
    });

    test('这一段确实跨了好几页（否则本测试没意义）', () {
      final pagesWithPara1 = <int>[
        for (var i = 0; i < doc.pages.length; i++)
          if (doc.pages[i].paraIndexes.contains(1)) i
      ];
      expect(pagesWithPara1.length, greaterThan(1));
      expect(hits.length, greaterThan(pagesWithPara1.length));
    });

    test('每处命中都定位到「真的含这个词」的那一页', () {
      for (final h in hits) {
        final page = readerFindHitPage(doc, starts, h.para, h.start);
        expect(page, isNotNull, reason: '命中 ${h.para}:${h.start} 找不到页');
        final block = doc.pages[page!].text.split('\n\n')[doc.pages[page].paraIndexes.indexOf(h.para)];
        final base = starts[page][h.para]!;
        final ranges = readerFindRangesInBlock(block, [h], base);
        expect(ranges, hasLength(1), reason: '命中 ${h.para}:${h.start} 不在第 $page 页的那一截里');
        final r = ranges.single;
        expect(block.substring(r.$1, r.$2), '马克思',
            reason: '第 $page 页 base=$base 换算后染错了字');
      }
    });

    test('跨页命中不会被误当成段首那一页（旧口径的错法）', () {
      // 旧口径：`_pageOfParaIn` = 「含这一段的**第一页**」
      final firstPage = doc.pages.indexWhere((p) => p.paraIndexes.contains(1));
      final wrong = <ReaderFindHit>[
        for (final h in hits)
          if (readerFindHitPage(doc, starts, h.para, h.start) != firstPage) h
      ];
      expect(wrong, isNotEmpty,
          reason: '若全都落在段首页，说明测试没造出跨页情形');
    });

    test('不属于本页那一截的命中被丢掉（不能染到别的页上）', () {
      final page2 = doc.pages.indexWhere((p) => p.paraIndexes.contains(1));
      final block =
          doc.pages[page2].text.split('\n\n')[doc.pages[page2].paraIndexes.indexOf(1)];
      final base = starts[page2][1]!;
      // 造两处：一处在下一页的坐标里，一处在更后面
      final outside = <ReaderFindHit>[
        ReaderFindHit(1, base + block.length + 5, base + block.length + 7),
        ReaderFindHit(1, base + block.length + 50, base + block.length + 52),
      ];
      expect(readerFindRangesInBlock(block, outside, base), isEmpty);
    });

    test('页内命中：区间正好覆盖关键词，且互不重叠', () {
      final page = doc.pages.indexWhere((p) => p.paraIndexes.contains(1));
      final block =
          doc.pages[page].text.split('\n\n')[doc.pages[page].paraIndexes.indexOf(1)];
      final base = starts[page][1]!;
      final ranges = readerFindRangesInBlock(block, hits, base);
      expect(ranges, isNotEmpty);
      var last = -1;
      for (final r in ranges) {
        expect(r.$1, greaterThanOrEqualTo(last));
        expect(block.substring(r.$1, r.$2), '马克思');
        last = r.$2;
      }
    });
  });

  test('pieceStarts：跨页段落的截起点单调递增，且拼起来等于整段', () {
    final paragraphs = <String>[_longParagraph(), '短段'];
    final texts = readerFindTexts(paragraphs);
    final doc = ReaderPaginator.paginate(
      paragraphs: paragraphs,
      width: 320,
      height: 420,
      style: _style,
    );
    final starts = ReaderPaginator.pieceStarts(doc);
    expect(starts.length, doc.pages.length);
    var consumed = 0;
    for (var i = 0; i < doc.pages.length; i++) {
      final base = starts[i][0];
      if (base == null) continue;
      expect(base, consumed, reason: '第 $i 页的截起点应接在上一页之后');
      consumed += ReaderPaginator.pieceLength(doc, i, 0);
    }
    expect(consumed, texts[0].length);
  });

  test('displayText 与分页器测量口径一致（去换行与首尾空白）', () {
    expect(ReaderPaginator.displayText(' 甲\n乙\r\n丙 '), '甲乙丙');
  });
}
