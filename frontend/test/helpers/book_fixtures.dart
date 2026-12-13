// 导入书籍测试用的「真文件」样本：全部用代码现场拼字节。
//
// 为什么要拼真文件而不是打桩抽取层：抽取层的 bug 全在「字节布局」上
// （zip 里的路径、PDF 的 stream 边界、MOBI 的记录目录），
// 打桩就测不到；这里用 `archive` 按各格式的最小合法结构写出来，
// 走的是和真文件完全一样的那条解析路径。
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 用 zip 装一组文本文件（EPUB / DOCX 都是 zip 容器）。
Uint8List zipOf(Map<String, String> files) {
  final ar = Archive();
  files.forEach((name, content) {
    final b = utf8.encode(content);
    ar.addFile(ArchiveFile(name, b.length, b));
  });
  return Uint8List.fromList(ZipEncoder().encode(ar)!);
}

/// 最小 EPUB：container.xml → OPF → 一章 XHTML。
Uint8List epubOf({
  String bookTitle = '测试书',
  String chapterTitle = '第一章 起头',
  String body = '这是第一章的正文，用来验证 EPUB 抽取能拿到中文。',
}) {
  final chapter = '<html><head><title>$chapterTitle</title></head><body>'
      '<h1>$chapterTitle</h1><p>$body</p></body></html>';
  return zipOf({
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': '<?xml version="1.0"?>'
        '<container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>',
    'OEBPS/content.opf': '<?xml version="1.0" encoding="utf-8"?>'
        '<package xmlns="http://www.idpf.org/2007/opf" version="2.0">'
        '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:title>$bookTitle</dc:title></metadata>'
        '<manifest><item id="c1" href="ch1.xhtml" '
        'media-type="application/xhtml+xml"/></manifest>'
        '<spine><itemref idref="c1"/></spine></package>',
    'OEBPS/ch1.xhtml': chapter,
  });
}

/// 最小 DOCX：word/document.xml 里放一段中文。
Uint8List docxOf({String text = '这是一个 Word 文档里的段落。'}) {
  final doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body><w:p><w:r><w:t>$text</w:t></w:r></w:p>'
      '<w:p><w:r><w:t>第二段。</w:t></w:r></w:p></w:body></w:document>';
  return zipOf({
    '[Content_Types].xml': '<?xml version="1.0"?><Types/>',
    'word/document.xml': doc,
  });
}

/// 最小 PDF：一页，内容流用 **zlib** 包（真实 PDF 的 /FlateDecode 就是 zlib）。
///
/// [flate] = false 时写成不压缩的流，用来覆盖「裸流」那条分支。
Uint8List pdfOf({
  String text = 'Hello PDF text',
  bool flate = true,
}) {
  final content = 'BT /F1 12 Tf 72 720 Td ($text) Tj ET';
  final raw = utf8.encode(content);
  final streamBytes = flate ? const ZLibEncoder().encode(raw) : raw;
  final dict = flate ? '/Filter /FlateDecode ' : '';
  final head = '%PDF-1.4\n'
      '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'
      '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'
      '3 0 obj\n<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>\nendobj\n'
      '4 0 obj\n<< /Length ${streamBytes.length} $dict>>\nstream\n';
  final tail = '\nendstream\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n';
  return Uint8List.fromList([
    ...latin1.encode(head),
    ...streamBytes,
    ...latin1.encode(tail),
  ]);
}

/// 最小 MOBI（PDB 容器 + PalmDOC 头 + 一条正文记录）。
///
/// [compression] = 1 表示不压缩；= 2 表示 PalmDOC LZ77。
///
/// 注意 LZ77 的数据单位是**字节**：UTF-8 的中文一字节就 ≥0x80，会被当成
/// 「字节对」指令解成乱码。所以压缩路径只能喂 ASCII（真文件里压缩器也是
/// 按同样规则编的，中文会被编成字节对，不会留裸字节）。中文正文用
/// compression=1 那条测。
Uint8List mobiOf({
  String name = '测试书',
  String html = '<html><body><p>Chapter One body.</p></body></html>',
  int compression = 1,
  int encoding = 65001,
  List<int>? textRecordBytes,
  int? textLength,
}) {
  final textBytes = textRecordBytes ?? utf8.encode(html);

  // PalmDOC 头 16 字节 + MOBI 头占位（这里不给书名，走文件名兜底）
  final rec0 = Uint8List(0x100);
  ByteData.view(rec0.buffer)
    ..setUint16(0x00, compression, Endian.big)
    // textLength 是**解压后**的字节数；传 0 表示不裁（压缩样本用）。
    ..setUint32(0x04, textLength ?? textBytes.length, Endian.big)
    ..setUint16(0x08, 1, Endian.big)
    ..setUint16(0x0A, 4096, Endian.big)
    ..setUint16(0x0C, 0, Endian.big);
  rec0.setRange(16, 20, ascii.encode('MOBI'));
  ByteData.view(rec0.buffer)
    ..setUint32(0x14, 0, Endian.big) // MOBI 头长度 0 → 不解析 EXTH
    ..setUint32(0x1C, encoding, Endian.big)
    ..setUint32(0x80, 0, Endian.big); // EXTH 开关关

  final records = <List<int>>[rec0, textBytes];

  final header = Uint8List(78);
  header.setRange(0, name.length > 31 ? 31 : name.length, utf8.encode(name));
  header.setRange(60, 64, ascii.encode('BOOK'));
  header.setRange(64, 68, ascii.encode('MOBI'));
  ByteData.view(header.buffer).setUint16(0x4C, records.length, Endian.big);

  final table = Uint8List(records.length * 8);
  var offset = 78 + records.length * 8;
  for (var i = 0; i < records.length; i++) {
    ByteData.view(table.buffer).setUint32(i * 8, offset, Endian.big);
    offset += records[i].length;
  }

  return Uint8List.fromList([
    ...header,
    ...table,
    for (final r in records) ...r,
  ]);
}

/// PalmDOC LZ77 的一条「字节对」指令：距离 [distance]、长度 [length]（3–10）。
///
/// 指令布局（PalmDOC 规格）：11 位距离在高位、3 位（长度-3）在低位，首字节置 0x80。
List<int> palmDocPair(int distance, int length) {
  assert(length >= 3 && length <= 10, 'LZ77 字节对长度只能是 3–10');
  final pair = ((distance & 0x7FF) << 3) | ((length - 3) & 0x07);
  return [0x80 | (pair >> 8), pair & 0xFF];
}

/// 一本「有目录页 + 三章」的纯文本，多处格式测试共用。
String plainBookText() => '''
书名：测试书

目录

第一章 起头 ······· 1
第二章 中间 ······· 5
第三章 收尾 ······· 9

第一章 起头

第一章的第一段正文，说清楚一件事：读书要读原文。

第一章的第二段正文，接着上文往下说，不要太短。

第二章 中间

第二章的正文段落，用来验证章节切分。

第三章 收尾

第三章的正文段落，收个尾。
''';

/// [plainBookText] 的 UTF-8 字节（当作一本 TXT 文件）。
Uint8List plainBookBytes() => Uint8List.fromList(utf8.encode(plainBookText()));
