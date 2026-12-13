// 目录 / 正文自动识别的门禁。
//
// 外部书籍抽出来只是一大段文字，阅读器要的是「章」。这里盯的是：
// 目录页能被认出来并从正文里剔掉、章标题能回正文里定位、认不出来时
// 宁可整本当一章也不能吐出空白书。
import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/services/book_import/book_toc.dart';

import 'helpers/book_fixtures.dart';

void main() {
  group('分页标记优先', () {
    test('MOBI 的 @@CHAPTER@@ 直接切章，每块首行当标题', () {
      final chapters = BookToc.split(
        '第一章 起头\n正文一。\n\n@@CHAPTER@@\n第二章 继续\n正文二。\n',
        bookTitle: '某书',
      );
      expect(chapters.map((c) => c.title), ['第一章 起头', '第二章 继续']);
      expect(chapters[0].text, '正文一。');
      expect(chapters[1].text, '正文二。');
    });

    test('块首行不像标题时用「第 N 部分」，不丢正文', () {
      final chapters = BookToc.split(
          '正文一。\n@@CHAPTER@@\n正文二。\n', bookTitle: '某书');
      expect(chapters.length, 2);
      expect(chapters.first.title, '第 1 部分');
    });
  });

  group('目录页', () {
    test('目录行被剔掉，标题按点线清单回正文定位', () {
      final chapters = BookToc.split(plainBookText(), bookTitle: '测试书');
      expect(chapters.length, 3);
      expect(chapters[0].title, '第一章 起头');
      expect(chapters[1].title, '第二章 中间');
      expect(chapters[2].title, '第三章 收尾');
      // 目录页的「第一章 起头 …… 1」不能留在正文里
      expect(chapters[0].text, isNot(contains('……')));
      expect(chapters[0].text, contains('读书要读原文'));
    });

    test('两条点线不算目录页（巧合太多）', () {
      final chapters = BookToc.split(
        '甲 …… 1\n乙 …… 2\n\n第一章 真标题\n正文。\n',
        bookTitle: '某书',
      );
      expect(chapters.first.title, '第一章 真标题');
    });
  });

  group('逐行认标题', () {
    test('没有目录页时按「第X章」切', () {
      final chapters = BookToc.split(
        '第一章 起头\n正文一。\n第二章 继续\n正文二。\n',
        bookTitle: '某书',
      );
      expect(chapters.map((c) => c.title), ['第一章 起头', '第二章 继续']);
    });

    test('序言 / 一、 / Chapter 1 都认得', () {
      expect(BookToc.isHeadingLine('序言'), isTrue);
      expect(BookToc.isHeadingLine('一、问题的提出'), isTrue);
      expect(BookToc.isHeadingLine('Chapter 1 Beginning'), isTrue);
      expect(BookToc.isHeadingLine('（二）展开'), isTrue);
    });

    test('句子不会被当成标题', () {
      expect(BookToc.isHeadingLine('第一章讲了什么？'), isFalse); // 问号收尾
      expect(BookToc.isHeadingLine('1.5 倍的增长率'), isFalse);
      expect(BookToc.isHeadingLine('他读到第三章时停了下来，'), isFalse);
      expect(BookToc.isHeadingLine('长' * 60), isFalse); // 超长一定是正文
    });
  });

  group('兜底', () {
    test('一条标题都认不出来 → 整本一章，用书名命名', () {
      final chapters =
          BookToc.split('只有一整段没有章名的正文。\n还有第二段。', bookTitle: '某书');
      expect(chapters.length, 1);
      expect(chapters.single.title, '某书');
      expect(chapters.single.text, contains('还有第二段。'));
    });

    test('空文本 → 空列表（不生成空章）', () {
      expect(BookToc.split('   \n\n  '), isEmpty);
    });

    test('卷首语够长时单列一章「开篇」，不够就并进第一章', () {
      final longPreface = '序前的一段说明文字。' * 30; // > 200 字
      final withPreface = BookToc.split(
          '$longPreface\n第一章 起头\n正文。\n', bookTitle: '某书');
      expect(withPreface.first.title, '开篇');

      final shortPreface = BookToc.split(
          '前言短句。\n第一章 起头\n正文。\n', bookTitle: '某书');
      expect(shortPreface.length, 1);
      expect(shortPreface.single.text, contains('前言短句。'));
    });
  });

  group('段落与指纹', () {
    test('paragraphs 按空行分段并去掉空段', () {
      final paras = BookToc.paragraphs('第一段。\n\n\n第二段。\n\n第三段。\n');
      expect(paras, ['第一段。', '第二段。', '第三段。']);
    });

    test('fingerprint 相同文字一致、改头尾就变', () {
      final a = BookToc.fingerprint('一' * 400);
      final b = BookToc.fingerprint('一' * 400);
      final c = BookToc.fingerprint('二${'一' * 400}');
      expect(a, b);
      expect(a, isNot(c));
    });
  });
}
