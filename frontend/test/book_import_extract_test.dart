// 导入书籍的「文本抽取」门禁：能不能从真文件里拿到文字。
//
// 用户口径（需求原话）：能导入 word / txt / EPUB / HTML / pdf / MOBI；
// PDF 只处理能直接复制文字的那种，扫描版/加密的**要明确提示**，
// 不能静默导成一本空书（那样用户只会觉得「导入坏了」）。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/services/book_import/book_extract.dart';

import 'helpers/book_fixtures.dart';

void main() {
  group('支持的格式清单', () {
    test('六种格式都在清单里', () {
      for (final ext in ['txt', 'html', 'htm', 'epub', 'docx', 'pdf', 'mobi']) {
        expect(BookExtract.supportedExtensions, contains(ext));
      }
    });
  });

  group('txt', () {
    test('UTF-8 中文按行为段', () {
      final r = BookExtract.extract(
        bytes: Uint8List.fromList(utf8.encode(plainBookText())),
        ext: 'txt',
      );
      expect(r.text, contains('第一章 起头'));
      expect(r.text, contains('读书要读原文'));
      // 段落之间保留换行（阅读器按行分段）
      expect(r.text.split('\n').where((l) => l.trim().isNotEmpty).length,
          greaterThan(5));
    });

    test('GBK 老文件不糊成乱码，而是告诉用户怎么转', () {
      // 「第一章」的 GBK 字节（不是合法 UTF-8）
      final gbk = Uint8List.fromList(
          [0xB5, 0xDA, 0xD2, 0xBB, 0xD5, 0xC2, 0x0A, 0xD5, 0xFD, 0xCE, 0xC4]);
      expect(
        () => BookExtract.extract(bytes: gbk, ext: 'txt'),
        throwsA(predicate((e) =>
            e is BookExtractException &&
            e.message.contains('UTF-8') &&
            e.message.contains('另存为'))),
      );
    });

    test('UTF-8 BOM 不留在正文首行', () {
      final bom = <int>[0xEF, 0xBB, 0xBF];
      final r = BookExtract.extract(
        bytes: Uint8List.fromList([...bom, ...utf8.encode('第一章 起头\n正文。')]),
        ext: 'txt',
      );
      expect(r.text.startsWith('第一章'), isTrue);
    });

    test('UTF-16LE（记事本「Unicode」）能读', () {
      final s = '第一章 起头';
      final bytes = <int>[0xFF, 0xFE];
      for (final u in s.codeUnits) {
        bytes.add(u & 0xFF);
        bytes.add(u >> 8);
      }
      final r = BookExtract.extract(bytes: Uint8List.fromList(bytes), ext: 'txt');
      expect(r.text, contains('第一章 起头'));
    });

    test('空文件明确报错，不返回空串', () {
      expect(
        () => BookExtract.extract(bytes: Uint8List(0), ext: 'txt'),
        throwsA(isA<BookExtractException>()),
      );
    });
  });

  group('html', () {
    test('剥标签、段落之间留换行、解中文实体', () {
      final html = '<html><head><title>网页书</title>'
          '<script>var a=1;</script><style>p{color:red}</style></head>'
          '<body><h1>第一章</h1><p>第一段&nbsp;正文</p>'
          '<p>第二段&mdash;正文</p></body></html>';
      final r = BookExtract.extract(
        bytes: Uint8List.fromList(utf8.encode(html)),
        ext: 'html',
      );
      expect(r.title, '网页书');
      expect(r.text, contains('第一段 正文'));
      expect(r.text, contains('第二段—正文'));
      expect(r.text, isNot(contains('var a=1')));
      expect(r.text, isNot(contains('color:red')));
    });
  });

  group('epub', () {
    test('按 OPF 的 spine 顺序取正文，书名从 dc:title 来', () {
      final r = BookExtract.extract(
        bytes: epubOf(bookTitle: '一本 EPUB 书', body: '这是 EPUB 的正文段落。'),
        ext: 'epub',
      );
      expect(r.title, '一本 EPUB 书');
      expect(r.text, contains('这是 EPUB 的正文段落。'));
    });

    test('不是 zip 的文件报「不是 EPUB」', () {
      expect(
        () => BookExtract.extract(
            bytes: Uint8List.fromList(utf8.encode('not a zip')), ext: 'epub'),
        throwsA(isA<BookExtractException>()),
      );
    });
  });

  group('docx', () {
    test('取 word/document.xml 里的段落文字', () {
      final r = BookExtract.extract(
        bytes: docxOf(text: 'Word 里的第一段中文。'),
        ext: 'docx',
      );
      expect(r.text, contains('Word 里的第一段中文。'));
      expect(r.text, contains('第二段。'));
    });
  });

  group('pdf', () {
    test('zlib 压缩的内容流能取出 Tj 文字', () {
      final r = BookExtract.extract(bytes: pdfOf(text: 'Hello PDF text'), ext: 'pdf');
      expect(r.text, contains('Hello PDF text'));
    });

    test('不压缩的内容流也能取出', () {
      final r = BookExtract.extract(
          bytes: pdfOf(text: 'Plain stream', flate: false), ext: 'pdf');
      expect(r.text, contains('Plain stream'));
    });

    test('抽不出文字（扫描版）→ 明确告诉用户，不导成空书', () {
      // 只有页面对象、没有内容流 —— 等价于扫描版
      final scanned = Uint8List.fromList(latin1.encode(
          '%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF\n'));
      expect(
        () => BookExtract.extract(bytes: scanned, ext: 'pdf'),
        throwsA(predicate((e) =>
            e is BookExtractException && e.message.contains('复制'))),
      );
    });
  });

  group('mobi', () {
    test('不压缩（compression=1）能读中文，分页标记变章边界', () {
      final r = BookExtract.extract(
        bytes: mobiOf(
            html: '<html><body><p>第一部中文正文。</p>'
                '<mbp:pagebreak/>'
                '<p>第二部中文正文。</p></body></html>',
            compression: 1),
        ext: 'mobi',
      );
      expect(r.text, contains('第一部中文正文。'));
      expect(r.text, contains('第二部中文正文。'));
      // 分页标记要变成占位行，否则章节会粘成一章
      expect(r.text, contains('@@CHAPTER@@'));
    });

    test('PalmDOC LZ77（compression=2）的字节对能还原成重复文字', () {
      // '<html><body><p>' 后面是 'ab' 再跟一条字节对（距离 2、长度 8）：
      // 解出来是 'ab' + 'abababab'，等价于 'ab' 重复 5 遍。
      final head = utf8.encode('<html><body><p>ab');
      final tail = utf8.encode('</p></body></html>');
      final r = BookExtract.extract(
        bytes: mobiOf(
          compression: 2,
          textRecordBytes: [...head, ...palmDocPair(2, 8), ...tail],
          textLength: 0, // 压缩样本：解压后才 43 字节，别按记录长度裁
        ),
        ext: 'mobi',
      );
      expect(r.text.trim(), 'ab' * 5);
    });

    test('DRM 加密的 MOBI 明确报「读不出」', () {
      final bytes = mobiOf();
      // 把加密标志（记录 0 的 0x0C）改成 1：记录 0 在记录表之后
      final rec0Start = 78 + 2 * 8;
      ByteData.view(bytes.buffer).setUint16(rec0Start + 0x0C, 1, Endian.big);
      expect(
        () => BookExtract.extract(bytes: bytes, ext: 'mobi'),
        throwsA(predicate((e) =>
            e is BookExtractException && e.message.contains('加密'))),
      );
    });

    test('HUFF/CDIC 高压缩明确报「暂不支持」', () {
      final bytes = mobiOf();
      final rec0Start = 78 + 2 * 8;
      ByteData.view(bytes.buffer)
          .setUint16(rec0Start + 0x00, 17480, Endian.big);
      expect(
        () => BookExtract.extract(bytes: bytes, ext: 'mobi'),
        throwsA(predicate((e) =>
            e is BookExtractException && e.message.contains('HUFF'))),
      );
    });
  });

  group('不认识的格式', () {
    test('extract 抛异常而不是返回空串', () {
      expect(
        () => BookExtract.extract(
            bytes: Uint8List.fromList([1, 2, 3]), ext: 'rtf'),
        throwsA(isA<BookExtractException>()),
      );
    });
  });
}
