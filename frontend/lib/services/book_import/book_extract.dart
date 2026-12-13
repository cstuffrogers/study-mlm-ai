// 导入书籍的**文本抽取**（纯 Dart，可单测，不依赖平台）。
//
// 支持用户常见、正文可复制的格式：txt / html / epub / docx / pdf / mobi。
// 统一产出「纯文本 + 推断书名/作者」，交给 book_toc 做目录/正文识别。
//
// 各格式的抽取策略：
//   · txt   ：UTF-8 严格解码，失败退回宽松解码（GBK 等老编码不崩，只出现替换符）；
//   · html  ：去 script/style，剥标签、解实体，按块级标签分段；
//   · epub  ：zip 容器 → container.xml 定位 OPF → 按 spine 顺序读 XHTML → 剥标签；
//   · docx  ：zip 容器 → word/document.xml → 取 w:t 文本、按 w:p 分段；
//   · pdf   ：尽力抽取——解 FlateDecode 流，解析 Tj/TJ 文本算子，
//             有 ToUnicode CMap 就用它还原中文，否则按 UTF-16BE/八进制转义猜测；
//   · mobi  ：尽力抽取——按 PDB 记录目录读正文记录，裁掉尾随条目，PalmDOC(LZ77) 解压，
//             正文是 HTML（统一走 html 抽取）；HUFF/CDIC 压缩与 DRM 加密明确不支持。
//
// pdf / mobi 结构复杂、编码多样，属于「尽力而为」：抽不出文本时抛 [BookExtractException]，
// 由界面明确告知用户，绝不静默生成空书。
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 抽取失败（格式不认识 / 文件损坏 / 抽不出文本）。
class BookExtractException implements Exception {
  final String message;
  const BookExtractException(this.message);
  @override
  String toString() => 'BookExtractException: $message';
}

/// 抽取结果。
class ExtractResult {
  final String text;
  final String title;
  final String author;
  const ExtractResult(this.text, {this.title = '', this.author = ''});
}

class BookExtract {
  BookExtract._();

  /// 按扩展名分派抽取。`ext` 小写、不含点（如 `txt` / `epub` / `docx` / `pdf` / `mobi` / `html`）。
  static ExtractResult extract({
    required List<int> bytes,
    required String ext,
  }) {
    final e = ext.toLowerCase().replaceAll('.', '').trim();
    final data = Uint8List.fromList(bytes);
    switch (e) {
      case 'txt':
      case 'text':
        return _txt(data);
      case 'html':
      case 'htm':
        return _html(data);
      case 'epub':
        return _epub(data);
      case 'docx':
        return _docx(data);
      case 'pdf':
        return _pdf(data);
      case 'mobi':
        return _mobi(data);
      default:
        throw BookExtractException('暂不支持该格式：$e');
    }
  }

  /// 供界面展示「支持哪些格式」的清单。
  static const List<String> supportedExtensions = [
    'txt',
    'html',
    'htm',
    'epub',
    'docx',
    'pdf',
    'mobi',
  ];

  // ──────────────────────────── txt ────────────────────────────

  static ExtractResult _txt(Uint8List data) {
    // 别用宽松解码糊过去：GBK 的老 TXT 宽松解出来全是「锟斤拷」，
    // 用户只会以为导入坏了。认不出编码就直说要另存为 UTF-8。
    final text = _decodePlainText(data);
    if (text.trim().isEmpty) {
      throw const BookExtractException('这个文件是空的，没有正文');
    }
    return ExtractResult(_cleanLines(text), title: _guessTitleFromText(text));
  }

  /// 纯文本解码：认 UTF-8 / UTF-8 BOM / UTF-16（记事本「Unicode」）。
  ///
  /// 认不出（多半是 GBK/GB18030）就抛错并给出可执行的下一步，
  /// 不返回一堆乱码让用户以为书里的字本来就长这样。
  static String _decodePlainText(Uint8List data) {
    if (data.length >= 2) {
      if (data[0] == 0xFF && data[1] == 0xFE) {
        return _decodeUtf16(data, 2, littleEndian: true);
      }
      if (data[0] == 0xFE && data[1] == 0xFF) {
        return _decodeUtf16(data, 2, littleEndian: false);
      }
    }
    var start = 0;
    if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
      start = 3; // UTF-8 BOM
    }
    try {
      return utf8.decode(data.sublist(start));
    } on FormatException {
      throw const BookExtractException(
          '这个 TXT 不是 UTF-8 编码（老文件常见 GBK）。用记事本打开，'
          '「另存为」时把编码选成 UTF-8，再导入就行了。');
    }
  }

  static String _decodeUtf16(Uint8List data, int from, {required bool littleEndian}) {
    final units = <int>[];
    for (var i = from; i + 1 < data.length; i += 2) {
      units.add(littleEndian
          ? (data[i] | (data[i + 1] << 8))
          : ((data[i] << 8) | data[i + 1]));
    }
    return String.fromCharCodes(units);
  }

  // ──────────────────────────── html ───────────────────────────

  static ExtractResult _html(Uint8List data) {
    final raw = _decodeText(data);
    final title = _guessTitleFromHtml(raw);
    final text = _htmlToText(raw);
    if (text.trim().isEmpty) {
      throw const BookExtractException('这个 HTML 里没有可提取的正文');
    }
    return ExtractResult(text, title: title);
  }

  /// 去 script/style，剥标签、解实体，按块级标签分段。
  static String _htmlToText(String html) {
    final noJs = html
        .replaceAll(RegExp(r'<script[^>]*>.*?</script>', caseSensitive: false, multiLine: true, dotAll: true), '')
        .replaceAll(RegExp(r'<style[^>]*>.*?</style>', caseSensitive: false, multiLine: true, dotAll: true), '')
        .replaceAll(RegExp(r'<!--.*?-->', multiLine: true, dotAll: true), '');
    // MOBI/Calibre 的分页标记先换成占位文本，再剥标签 —— 直接剥掉就会丢掉章节边界。
    // （BookToc.split 就是按这个占位切章的，两处常量必须一致。）
    final withPages = noJs
        .replaceAll(
            RegExp(r'<mbp:pagebreak[^>]*?/?>', caseSensitive: false),
            '\n@@CHAPTER@@\n')
        .replaceAll(
            RegExp(r'''<div[^>]*class=["']?[^"'<>]*pagebreak[^"'<>]*["']?[^>]*>''',
                caseSensitive: false),
            '\n@@CHAPTER@@\n');
    // 块级标签 → 换行，保证段落分隔
    final withBreaks = withPages.replaceAll(
      RegExp(r'</(p|div|br|li|h[1-6]|tr|section|article|header|footer|blockquote)>', caseSensitive: false),
      '\n',
    );
    // 剥标签
    final noTags = withBreaks.replaceAll(RegExp(r'<[^>]+>'), '');
    // 解实体（含常见中文命名实体）
    final decoded = _decodeEntities(noTags);
    return _cleanLines(decoded);
  }

  static String _guessTitleFromHtml(String html) {
    final m = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, multiLine: true, dotAll: true)
        .firstMatch(html);
    if (m != null) {
      final t = _decodeEntities(m.group(1)!).trim();
      if (t.isNotEmpty) return t;
    }
    return '';
  }

  // ──────────────────────────── epub ───────────────────────────

  static ExtractResult _epub(Uint8List data) {
    final archive = _zip(data);
    // 1) container.xml 定位 OPF
    String opfPath = '';
    final container = archive.findFile('META-INF/container.xml');
    if (container != null) {
      final cText = utf8.decode(container.content, allowMalformed: true);
      final m = RegExp(r'''rootfile[^>]*full-path=["']([^"']+)["']''', caseSensitive: false)
          .firstMatch(cText);
      if (m != null) opfPath = m.group(1)!;
    }
    if (opfPath.isEmpty) {
      // 退而求其次：找唯一的 .opf
      for (final f in archive.files) {
        if (f.isFile && f.name.toLowerCase().endsWith('.opf')) {
          opfPath = f.name;
          break;
        }
      }
    }
    if (opfPath.isEmpty) {
      throw const BookExtractException('这个 EPUB 里找不到内容清单（OPF）');
    }

    final opfText = utf8.decode(
        archive.findFile(opfPath)!.content, allowMalformed: true);
    final manifest = _parseEpubManifest(opfText);
    final spine = _parseEpubSpine(opfText);

    final title = _guessTitleFromOpf(opfText);
    final sb = StringBuffer();
    final baseDir = opfPath.contains('/')
        ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
        : '';
    for (final idref in spine) {
      final item = manifest[idref];
      if (item == null) continue;
      final path = _joinPath(baseDir, item['href'] ?? '');
      final file = archive.findFile(path) ?? archive.findFile(item['href'] ?? '');
      if (file == null) continue;
      final body = utf8.decode(file.content, allowMalformed: true);
      sb.write(_htmlToText(body));
      sb.write('\n\n');
    }
    final text = sb.toString();
    if (text.trim().isEmpty) {
      throw const BookExtractException('这个 EPUB 里没有可提取的正文');
    }
    return ExtractResult(text, title: title);
  }

  static Map<String, Map<String, dynamic>> _parseEpubManifest(String opf) {
    final out = <String, Map<String, dynamic>>{};
    final re = RegExp(r'<item\s+([^>]*?)/?>', caseSensitive: false, multiLine: true, dotAll: true);
    for (final m in re.allMatches(opf)) {
      final attrs = m.group(1) ?? '';
      final idM = RegExp(r'''id=["']([^"']+)["']''').firstMatch(attrs);
      final hrefM = RegExp(r'''href=["']([^"']+)["']''').firstMatch(attrs);
      final typeM = RegExp(r'''media-type=["']([^"']+)["']''').firstMatch(attrs);
      if (idM == null || hrefM == null) continue;
      final id = idM.group(1)!;
      // 只收正文类（xhtml/html）；图片/字体/样式不进正文
      final type = (typeM?.group(1) ?? '').toLowerCase();
      if (type.isNotEmpty && !type.contains('html')) continue;
      out[id] = {'href': hrefM.group(1)!, 'type': type};
    }
    return out;
  }

  static List<String> _parseEpubSpine(String opf) {
    final out = <String>[];
    final spineRe = RegExp(r'<spine[^>]*>(.*?)</spine>', caseSensitive: false, multiLine: true, dotAll: true)
        .firstMatch(opf);
    final body = spineRe?.group(1) ?? '';
    final re = RegExp(r'<itemref\s+([^>]*?)/?>', caseSensitive: false, multiLine: true, dotAll: true);
    for (final m in re.allMatches(body)) {
      final idM = RegExp(r'''idref=["']([^"']+)["']''').firstMatch(m.group(1) ?? '');
      if (idM != null) out.add(idM.group(1)!);
    }
    return out;
  }

  static String _guessTitleFromOpf(String opf) {
    final m = RegExp(r'<dc:title[^>]*>(.*?)</dc:title>', caseSensitive: false, multiLine: true, dotAll: true)
        .firstMatch(opf);
    if (m != null) return _decodeEntities(m.group(1)!).trim();
    return '';
  }

  // ──────────────────────────── docx ───────────────────────────

  static ExtractResult _docx(Uint8List data) {
    final archive = _zip(data);
    final doc = archive.findFile('word/document.xml');
    if (doc == null) {
      throw const BookExtractException('这个 Word 文件里找不到正文（document.xml）');
    }
    final xml = utf8.decode(doc.content, allowMalformed: true);
    // w:p 分段；w:t 取文本；w:br / w:cr 视为换行。
    final sb = StringBuffer();
    final paraRe = RegExp(r'<w:p[ >].*?</w:p>', caseSensitive: false, multiLine: true, dotAll: true);
    for (final m in paraRe.allMatches(xml)) {
      final para = m.group(0)!;
      final tRe = RegExp(r'<w:t(?:\s[^>]*)?>(.*?)</w:t>', caseSensitive: false, multiLine: true, dotAll: true);
      final parts = <String>[];
      for (final t in tRe.allMatches(para)) {
        parts.add(_decodeEntities(t.group(1) ?? ''));
      }
      final line = parts.join('');
      // 空段落也保留为换行，避免整篇挤成一团
      sb.write(line);
      sb.write('\n\n');
    }
    final text = _cleanLines(sb.toString());
    if (text.trim().isEmpty) {
      throw const BookExtractException('这个 Word 文件里没有可提取的正文');
    }
    return ExtractResult(text, title: _guessTitleFromDocx(archive, xml));
  }

  static String _guessTitleFromDocx(Archive archive, String documentXml) {
    final core = archive.findFile('docProps/core.xml');
    if (core != null) {
      final c = utf8.decode(core.content, allowMalformed: true);
      final m = RegExp(r'<dc:title[^>]*>(.*?)</dc:title>', caseSensitive: false, multiLine: true, dotAll: true)
          .firstMatch(c);
      if (m != null && m.group(1)!.trim().isNotEmpty) return _decodeEntities(m.group(1)!).trim();
    }
    // 退回正文首个标题样式段落
    final m = RegExp(r'''<w:pStyle[^>]*w:val=["'](?:Title|Heading1)["'][^>]*>(.*?)</w:p>''', caseSensitive: false, multiLine: true, dotAll: true)
        .firstMatch(documentXml);
    if (m != null) {
      final t = RegExp(r'<w:t(?:\s[^>]*)?>(.*?)</w:t>', caseSensitive: false, multiLine: true, dotAll: true)
          .firstMatch(m.group(1) ?? '');
      if (t != null) return _decodeEntities(t.group(1) ?? '').trim();
    }
    return '';
  }

  // ──────────────────────────── pdf ───────────────────────────

  static ExtractResult _pdf(Uint8List data) {
    final text = _pdfExtractText(data);
    if (text.trim().isEmpty) {
      throw const BookExtractException(
          '没能从这个 PDF 里提取到文本（可能是扫描版或加密，无法直接复制文字）');
    }
    return ExtractResult(text, title: '');
  }

  /// 尽力抽取 PDF 文本：解 FlateDecode 流，收集 ToUnicode CMap，再从内容流里取 Tj/TJ。
  ///
  /// 直接在**字节**上扫描 `obj … stream … endstream`，避免把二进制转成文本再解析。
  static String _pdfExtractText(Uint8List data) {
    // 1) 收集所有流对象，记录其 dict 与解压后内容
    final streams = <_PdfStream>[];
    // 直接用 codeUnits，别手写 ASCII 码：手抄错一个字节，扫描就永远找不到关键字
    // （之前这里 stream 被写成 "styynd"，PDF 永远抽不出文字）。
    final streamKw = 'stream'.codeUnits;
    final endKw = 'endstream'.codeUnits;
    final objKw = 'obj'.codeUnits;

    var from = 0;
    while (true) {
      final s = _indexOf(data, streamKw, from);
      if (s < 0) break;
      // dict：从最近的 obj 到 stream
      final objPos = _lastIndexOf(data, objKw, s);
      final dictBytes = objPos >= 0
          ? data.sublist(objPos, s)
          : data.sublist(0, s);
      final dict = _ascii(dictBytes);
      // 跳过 stream 后的换行
      var c = s + streamKw.length;
      if (c < data.length && data[c] == 13) c++;
      if (c < data.length && data[c] == 10) c++;
      final e = _indexOf(data, endKw, c);
      if (e < 0) break;
      final raw = data.sublist(c, e);
      final isFlate = dict.contains('/FlateDecode');
      Uint8List body;
      if (isFlate) {
        final inflated = _pdfInflate(raw);
        if (inflated == null) {
          from = s + streamKw.length;
          continue; // 解不开的流跳过（多为图片/DCTDecode 之类，本来也不含文字）
        }
        body = inflated;
      } else {
        body = raw;
      }
      streams.add(_PdfStream(dict, body));
      from = e + endKw.length;
    }

    // 2) 从 CMap 流里收集「编码 → Unicode」映射
    final codeToUnicode = <String, String>{};
    for (final s in streams) {
      final c = utf8.decode(s.body, allowMalformed: true);
      if (!c.contains('beginbfchar') && !c.contains('beginbfrange')) continue;
      _parseCMap(c, codeToUnicode);
    }

    // 3) 从内容流里抽取文本
    final sb = StringBuffer();
    for (final s in streams) {
      final c = utf8.decode(s.body, allowMalformed: true);
      if (!c.contains('BT')) continue; // 不是内容流
      _pdfContentText(c, codeToUnicode, sb);
    }
    return _cleanLines(sb.toString());
  }

  /// 解析 ToUnicode CMap 的 bfchar / bfrange，写入 [map]。
  static void _parseCMap(String cmap, Map<String, String> map) {
    // <src> <dst> 形式的 bfchar
    final bfchar = RegExp(r'beginbfchar(.*?)endbfchar', multiLine: true, dotAll: true)
        .firstMatch(cmap);
    if (bfchar != null) {
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>', multiLine: true)
          .allMatches(bfchar.group(1) ?? '')) {
        map[_hexKey(m.group(1)!)] = _hexToUnicode(m.group(2)!);
      }
    }
    // <lo> <hi> <dst> 形式的 bfrange（含区间起点偏移写法）
    final bfrange = RegExp(r'beginbfrange(.*?)endbfrange', multiLine: true, dotAll: true)
        .firstMatch(cmap);
    if (bfrange != null) {
      final body = bfrange.group(1) ?? '';
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(<([0-9A-Fa-f]+)>|\{([^}]*)\})',
              multiLine: true)
          .allMatches(body)) {
        final lo = _hexKey(m.group(1)!);
        final hi = _hexKey(m.group(2)!);
        final loInt = int.parse(lo, radix: 16);
        final hiInt = int.parse(hi, radix: 16);
        if (m.group(4) != null) {
          // 单一目标 + 递增：dst, dst+1, ...
          final base = _hexToUnicode(m.group(4)!);
          for (var v = loInt; v <= hiInt; v++) {
            final k = v.toRadixString(16).toUpperCase().padLeft(4, '0');
            map[k] = _shiftUnicode(base, v - loInt);
          }
        } else if (m.group(5) != null) {
          // 数组形式 {<a> <b> ...}
          final arr = m.group(5)!;
          var idx = 0;
          for (final e in RegExp(r'<([0-9A-Fa-f]+)>').allMatches(arr)) {
            if (loInt + idx > hiInt) break;
            final k = (loInt + idx).toRadixString(16).toUpperCase().padLeft(4, '0');
            map[k] = _hexToUnicode(e.group(1)!);
            idx++;
          }
        }
      }
    }
  }

  /// 解开一个 PDF 流。
  ///
  /// PDF 的 `/FlateDecode` 是 **zlib 格式**（2 字节头 + deflate 数据 + 4 字节 adler32），
  /// 不是裸 deflate。真实文件两种都见过：正常 PDF 走 zlib，个别生成器写裸 deflate，
  /// 所以按「zlib → 裸 → 去 2 字节头 → 去头去尾」逐个试，全失败就返回 null 让上层跳过。
  static Uint8List? _pdfInflate(Uint8List raw) {
    if (raw.isEmpty) return null;
    // 流尾常带换行（stream 与 endstream 之间），zlib 的 adler32 就挪位了。
    // 先按原样试，失败再把尾部空白去掉重试 —— 反过来会破坏正常流。
    final bodies = <List<int>>[raw];
    var end = raw.length;
    while (end > 0) {
      final b = raw[end - 1];
      if (b == 10 || b == 13 || b == 32) {
        end--;
      } else {
        break;
      }
    }
    if (end > 0 && end < raw.length) bodies.add(raw.sublist(0, end));
    for (final body in bodies) {
      final attempts = <List<int> Function()>[
        () => const ZLibDecoder().decodeBytes(body),
        () => Inflate(body).getBytes(),
        if (body.length > 2) () => Inflate(body.sublist(2)).getBytes(),
        if (body.length > 6) () => Inflate(body.sublist(2, body.length - 4)).getBytes(),
      ];
      for (final f in attempts) {
        try {
          final out = f();
          if (out.isNotEmpty) return Uint8List.fromList(out);
        } catch (_) {
          // 换下一种解压方式
        }
      }
    }
    return null;
  }

  /// 从内容流文本里取 Tj / TJ / ' / " 算子输出的文字。
  ///
  /// PDF 文本是按「串 + 定位算子」流式排版：串本身带文字，Td/TD/T* 换行，
  /// 所以按 token 扫描、遇定位算子记一个待换行标记即可，不额外造段落。
  static void _pdfContentText(String c, Map<String, String> cmap, StringBuffer sb) {
    final tokenRe = RegExp(
      r'''(?:\((?:\\.|[^\\()])*\)|<[0-9A-Fa-f\s]+>|\[|\]|[-+]?[0-9]*\.?[0-9]+|[A-Za-z*'"])''',
    );
    final out = StringBuffer();
    var lastNl = true;
    var pendingBreak = false;
    void emit(String s) {
      if (s.isEmpty) return;
      out.write(s);
      lastNl = false;
    }

    void newline() {
      if (lastNl) return;
      out.write('\n');
      lastNl = true;
    }

    for (final m in tokenRe.allMatches(c)) {
      final tok = m.group(0)!;
      if (tok.startsWith('(') && tok.endsWith(')')) {
        emit(_pdfDecodeLiteral(tok, cmap));
      } else if (tok.startsWith('<') && tok.endsWith('>')) {
        emit(_pdfDecodeHex(tok, cmap));
      } else if (tok == 'Td' || tok == 'TD' || tok == 'T*' ||
          tok == "'" || tok == '"' || tok == 'ET') {
        pendingBreak = true;
      } else if (tok == 'Tj' || tok == 'TJ' || tok == 'BT') {
        if (pendingBreak && tok != 'BT') newline();
        pendingBreak = false;
      }
    }
    sb.write(out.toString());
    sb.write('\n\n');
  }

  static String _pdfDecodeLiteral(String tok, Map<String, String> cmap) {
    // (...)：处理八进制/转义
    final inner = tok.substring(1, tok.length - 1);
    final bytes = <int>[];
    final re = RegExp(r'\\([0-7]{1,3})|\\(.)|(.)', multiLine: true);
    for (final m in re.allMatches(inner)) {
      if (m.group(1) != null) {
        bytes.add(int.parse(m.group(1)!, radix: 8));
      } else if (m.group(2) != null) {
        // 转义字符
        final e = m.group(2)!.codeUnitAt(0);
        switch (e) {
          case 0x6E: // n
            bytes.add(10);
          case 0x72: // r
            bytes.add(13);
          case 0x74: // t
            bytes.add(9);
          case 0x62: // b
            bytes.add(8);
          case 0x66: // f
            bytes.add(12);
          case 0x28: // (
            bytes.add(40);
          case 0x29: // )
            bytes.add(41);
          case 0x5C: // 反斜杠
            bytes.add(92);
          default:
            bytes.add(e);
        }
      } else if (m.group(3) != null) {
        bytes.add(m.group(3)!.codeUnitAt(0));
      }
    }
    return _pdfBytesToText(Uint8List.fromList(bytes), cmap);
  }

  static String _pdfDecodeHex(String tok, Map<String, String> cmap) {
    final hex = tok.substring(1, tok.length - 1).replaceAll(RegExp(r'\s+'), '');
    final bytes = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    if (bytes.length % 2 == 1) bytes.add(0); // 补齐偶数字节
    return _pdfBytesToText(Uint8List.fromList(bytes), cmap);
  }

  /// 把一段字节按「UTF-16BE / CMap / UTF-8」猜测成文本。
  static String _pdfBytesToText(Uint8List bytes, Map<String, String> cmap) {
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _utf16be(bytes, 2);
    }
    // 奇数位大量 0x00 → UTF-16BE
    var zeroOdd = 0;
    var even = 0;
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      if (bytes[i + 1] == 0) zeroOdd++;
      even++;
    }
    if (even > 0 && zeroOdd / even > 0.6) return _utf16be(bytes, 0);

    // 字体内码：先用 CMap 的 2 字节编码查，查不到再按 1 字节查（个别子集字体）
    if (cmap.isNotEmpty) {
      final two = StringBuffer();
      var hits = 0;
      for (var i = 0; i + 1 < bytes.length; i += 2) {
        final key = ((bytes[i] << 8) | bytes[i + 1])
            .toRadixString(16)
            .toUpperCase()
            .padLeft(4, '0');
        final v = cmap[key];
        if (v != null) {
          two.write(v);
          hits++;
        }
      }
      if (hits > 0 && hits * 2 >= bytes.length ~/ 2) return two.toString();
      final one = StringBuffer();
      var hits1 = 0;
      for (final b in bytes) {
        final v = cmap[b.toRadixString(16).toUpperCase().padLeft(4, '0')];
        if (v != null) {
          one.write(v);
          hits1++;
        }
      }
      if (hits1 > 0 && hits1 * 2 >= bytes.length) return one.toString();
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// 按 UTF-16BE 解一段字节（PDF 里的中文字面串常见形态）。
  static String _utf16be(Uint8List b, int from) {
    final units = <int>[];
    for (var i = from; i + 1 < b.length; i += 2) {
      units.add((b[i] << 8) | b[i + 1]);
    }
    if ((b.length - from).isOdd) units.add(b.last);
    return String.fromCharCodes(units);
  }  // ──────────────────────────── mobi ───────────────────────────

  static ExtractResult _mobi(Uint8List data) {
    // MOBI = Palm Database（PDB）容器：78 字节文件头 + 记录目录 + 记录。
    //   · 文件头 0x4C（2 字节大端）：记录条数；
    //   · 记录目录从 78 起，每条 8 字节（4 字节大端偏移 + 4 字节属性）；
    //   · 记录 0 前 16 字节是 PalmDOC 头，随后（偏移 16）是 MOBI 头。
    //
    // 规格来源：MobileRead「MOBI」页（PalmDOC 头 / MOBI 头 / Trailing entries）
    // 与「PalmDOC」页（byte pair LZ77），不凭记忆猜字段。
    if (data.length < 86) {
      throw const BookExtractException('这个 MOBI 文件太小，读不出正文');
    }
    final pdbRecords = _u16be(data, 0x4C);
    if (pdbRecords < 2 || 78 + pdbRecords * 8 > data.length) {
      throw const BookExtractException('这个 MOBI 文件的记录目录不完整');
    }

    int recordStart(int i) => _u32be(data, 78 + i * 8);
    Uint8List? record(int i) {
      if (i < 0 || i >= pdbRecords) return null;
      final start = recordStart(i);
      final end = i + 1 < pdbRecords ? recordStart(i + 1) : data.length;
      if (start <= 0 || end > data.length || end <= start) return null;
      return data.sublist(start, end);
    }

    final rec0 = record(0);
    if (rec0 == null || rec0.length < 16) {
      throw const BookExtractException('这个 MOBI 文件的头部损坏');
    }

    // PalmDOC 头（记录 0 前 16 字节，大端）：
    //   0x00 压缩：1=未压缩 2=PalmDOC(LZ77) 17480=HUFF/CDIC
    //   0x04 正文总长（未压缩）  0x08 正文记录数  0x0A 每条记录大小（通常 4096）
    //   0x0C 加密：0=未加密 1/2=加密
    final compression = _u16be(rec0, 0x00);
    final textLength = _u32be(rec0, 0x04);
    final textRecords = _u16be(rec0, 0x08);
    final encrypt = _u16be(rec0, 0x0C);
    if (encrypt != 0) {
      throw const BookExtractException('这个 MOBI 带加密（DRM），读不出正文');
    }
    if (compression == 17480) {
      throw const BookExtractException('这个 MOBI 用了 HUFF/CDIC 高压缩，暂不支持');
    }
    if (compression != 1 && compression != 2) {
      throw BookExtractException('这个 MOBI 的压缩方式（$compression）暂不支持');
    }

    // 正文记录：1 .. textRecords（记录 0 只放头部）
    final lastText = textRecords > 0 ? textRecords : pdbRecords - 1;
    // 尾随条目开关（MOBI 头 0xF0 位图）与文本编码（MOBI 头 0x1C：1252 / 65001）。
    final extraFlags = rec0.length >= 0xF4 ? _u32be(rec0, 0xF0) : 0;
    final encoding = rec0.length >= 0x20 ? _u32be(rec0, 0x1C) : 65001;

    final raw = BytesBuilder(copy: false);
    for (var i = 1; i <= lastText && i < pdbRecords; i++) {
      var r = record(i);
      if (r == null) break;
      // 尾随条目不参与压缩，先按位图裁掉再解压，否则每条记录尾部会混进垃圾字节。
      r = _trimMobiTrailing(r, extraFlags);
      if (compression == 2) r = _palmDocInflate(r);
      raw.add(r);
    }
    var bytes = raw.takeBytes();
    if (textLength > 0 && bytes.length > textLength) {
      bytes = bytes.sublist(0, textLength);
    }
    if (bytes.isEmpty) {
      throw const BookExtractException('没能从这个 MOBI 里提取到正文');
    }

    final meta = _mobiMeta(rec0);
    // MOBI 正文是 HTML：统一走 html 抽取，去掉标签、按块级标签分段。
    final html = encoding == 1252
        ? _decodeCp1252(bytes)
        : _decodeText(bytes);
    final text = _htmlToText(html);
    if (text.trim().isEmpty) {
      throw const BookExtractException('没能从这个 MOBI 里提取到正文');
    }
    return ExtractResult(text, title: meta.title, author: meta.author);
  }

  /// 从记录 0 取书名与作者：先读 MOBI 头的完整书名（0x54/0x58），再用 EXTH 覆盖。
  static ({String title, String author}) _mobiMeta(Uint8List rec0) {
    var title = '';
    var author = '';
    if (rec0.length >= 0x5C) {
      final off = _u32be(rec0, 0x54);
      final len = _u32be(rec0, 0x58);
      if (off > 0 && len > 0 && off + len <= rec0.length) {
        title = _decodeText(rec0.sublist(off, off + len)).trim();
      }
    }
    // EXTH 头紧跟在 MOBI 头之后：MOBI 头长度含自身 4 字节 identifier（记录 0 的 0x14）。
    final exthFlags = rec0.length >= 0x84 ? _u32be(rec0, 0x80) : 0;
    final mobiLen = rec0.length >= 0x18 ? _u32be(rec0, 0x14) : 0;
    if ((exthFlags & 0x40) == 0 || mobiLen <= 0) {
      return (title: title, author: author);
    }
    var p = 16 + mobiLen;
    if (p + 12 > rec0.length ||
        String.fromCharCodes(rec0.sublist(p, p + 4)) != 'EXTH') {
      // 少数生成器的头长度口径不一，退回到记录 0 里搜 EXTH。
      final alt = _indexOf(rec0, 'EXTH'.codeUnits, 16);
      if (alt < 0) return (title: title, author: author);
      p = alt;
    }
    if (p + 12 > rec0.length) return (title: title, author: author);
    final count = _u32be(rec0, p + 8);
    var q = p + 12;
    for (var i = 0; i < count && q + 8 <= rec0.length; i++) {
      final type = _u32be(rec0, q);
      final len = _u32be(rec0, q + 4);
      if (len < 8 || q + len > rec0.length) break;
      // 503 = 更新后的书名，100 = 作者
      if (type == 503 || type == 100) {
        final v = _decodeText(rec0.sublist(q + 8, q + len)).trim();
        if (type == 503 && v.isNotEmpty) title = v;
        if (type == 100 && v.isNotEmpty) author = v;
      }
      q += len;
    }
    return (title: title, author: author);
  }

  /// 裁掉 MOBI 文本记录末尾的「尾随条目」（Extra Record Data Flags）。
  ///
  /// 位图按 bit 顺序对应从记录末尾往前排列的条目：
  ///   · bit0（0x1）：多字节字符溢出字节，末尾 1 字节的低 2 位 = 溢出字节数；
  ///   · bit1 起：`<data><size>`，size 是后向编码的变长整数（含自身）。
  static Uint8List _trimMobiTrailing(Uint8List rec, int flags) {
    var end = rec.length;
    var bits = flags >> 1;
    var guard = 0;
    while (bits != 0 && end > 0 && guard++ < 16) {
      if ((bits & 1) != 0) {
        final (size, used) = _readBackVarint(rec, end);
        if (used <= 0 || size < used || size > end) break;
        end -= size;
      }
      bits >>= 1;
    }
    if ((flags & 0x1) != 0 && end > 0) {
      end -= (rec[end - 1] & 0x3) + 1;
    }
    if (end <= 0 || end >= rec.length) return rec;
    return rec.sublist(0, end);
  }

  /// 从 `end-1` 往前读一个后向编码的 MOBI 变长整数，返回（值, 占用字节数）。
  /// 编码：7 位一组，最高位为 1 的那一段是最高位段（示例 0x11111 → 0x84 0x22 0x11）。
  static (int, int) _readBackVarint(Uint8List d, int end) {
    var value = 0;
    var shift = 0;
    var i = end - 1;
    while (i >= 0 && shift <= 28) {
      final b = d[i];
      value |= (b & 0x7F) << shift;
      shift += 7;
      i--;
      if ((b & 0x80) != 0) break;
    }
    return (value, end - 1 - i);
  }

  /// PalmDOC LZ77 解压（MOBI compression == 2）。
  ///
  /// 规格（MobileRead PalmDOC「PalmDoc byte pair compression」）：
  ///   · 0x00 或 0x09..0x7F：字面字节，原样输出；
  ///   · 0x01..0x08：其后 N 个字节原样输出（N = 该字节，1..8）；
  ///   · 0x80..0xBF：两字节「长度-距离」对：去掉首字节最高 2 位后与下一字节拼成 14 位，
  ///       高 11 位 = 距离，低 3 位 = 长度 - 3，即从已输出末尾往前 distance 字节处
  ///       复制 length + 3（3..10）字节（允许重叠展开）；
  ///   · 0xC0..0xFF：先输出一个空格，再输出 (该字节 ^ 0x80)。
  static Uint8List _palmDocInflate(Uint8List record) {
    final buf = <int>[];
    var i = 0;
    while (i < record.length) {
      final c = record[i++];
      if (c == 0x00 || (c >= 0x09 && c <= 0x7F)) {
        buf.add(c);
      } else if (c <= 0x08) {
        for (var n = 0; n < c && i < record.length; n++) {
          buf.add(record[i++]);
        }
      } else if (c <= 0xBF) {
        if (i >= record.length) break;
        final pair = ((c & 0x3F) << 8) | record[i++];
        final distance = pair >> 3;
        final length = (pair & 0x07) + 3;
        // 损坏数据里的距离越界：跳过这段引用，保留上下文（不静默产出空书）
        if (distance <= 0 || distance > buf.length) continue;
        final from = buf.length - distance;
        for (var n = 0; n < length; n++) {
          buf.add(buf[from + n]);
        }
      } else {
        buf.add(0x20);
        buf.add(c ^ 0x80);
      }
      if (buf.length > 16 * 1024 * 1024) {
        throw const BookExtractException('MOBI 正文解压后过大，已中止');
      }
    }
    return Uint8List.fromList(buf);
  }

  /// CP1252（WinLatin1，MOBI text encoding = 1252）解码。
  static String _decodeCp1252(Uint8List d) {
    const high = <int, int>{
      0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
      0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
      0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
      0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
      0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
      0x9E: 0x017E, 0x9F: 0x0178,
    };
    final sb = StringBuffer();
    for (final b in d) {
      sb.writeCharCode(high[b] ?? b);
    }
    return sb.toString();
  }

  // ──────────────────────────── 公共工具 ────────────────────────

  /// 打开 zip，失败抛异常。
  static Archive _zip(Uint8List data) {
    try {
      return ZipDecoder().decodeBytes(data.toList(), verify: false);
    } catch (e) {
      throw BookExtractException('这个压缩包（epub/docx）打不开：${e is Exception ? e.toString() : e}');
    }
  }

  /// 按名字（含路径）在 zip 里找文件，兼容大小写与目录前缀。
  static ArchiveFile? _findFile(Archive archive, String name) {
    final exact = archive.findFile(name);
    if (exact != null) return exact;
    final target = name.toLowerCase();
    for (final f in archive.files) {
      if (f.isFile && f.name.toLowerCase() == target) return f;
    }
    return null;
  }

  // 把 archive.findFile 包一层，便于测试替换；实际用 _findFile。
  static ArchiveFile? findFile(Archive archive, String name) => _findFile(archive, name);

  static String _decodeText(Uint8List data) {
    try {
      return utf8.decode(data);
    } catch (_) {
      return utf8.decode(data, allowMalformed: true);
    }
  }

  /// HTML 实体解码（数字 + 常见命名）。
  static String _decodeEntities(String s) {
    return s.replaceAllMapped(RegExp(r'&(#?[0-9a-zA-Z]+);'), (Match m) {
      final ent = m.group(1)!;
      if (ent.startsWith('#')) {
        var code = 0;
        try {
          code = ent.substring(1).startsWith('x') || ent.substring(1).startsWith('X')
              ? int.parse(ent.substring(1), radix: 16)
              : int.parse(ent.substring(1));
        } catch (_) {
          return m.group(0)!;
        }
        if (code <= 0 || code > 0x10FFFF) return m.group(0)!;
        return String.fromCharCode(code);
      }
      return switch (ent) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        'nbsp' => ' ',
        'copy' => '©',
        'reg' => '®',
        'trade' => '™',
        'mdash' => '—',
        'ndash' => '–',
        'hellip' => '…',
        'ldquo' => '“',
        'rdquo' => '”',
        'lsquo' => '‘',
        'rsquo' => '’',
        _ => m.group(0)!,
      };
    });
  }

  /// 规整行文：去掉每行首尾空白、合并多余空行，保留段落结构。
  static String _cleanLines(String text) {
    final parts = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    final List<String> lines = <String>[];
    for (final part in parts) {
      lines.add(part.trimRight());
    }
    final sb = StringBuffer();
    var blank = false;
    var n = 0;
    while (n < lines.length) {
      final line = lines[n];
      n++;
      if (line.trim().isEmpty) {
        if (!blank) {
          sb.write('\n');
          blank = true;
        }
      } else {
        sb.write(line);
        sb.write('\n');
        blank = false;
      }
    }
    return sb.toString();
  }

  /// 从纯文本首部猜书名：取首个非空行，截断过长的行。
  static String _guessTitleFromText(String text) {
    for (final line in text.split('\n')) {
      var t = line.trim();
      // 「书名：xx」「《xx》」是导出纯文本里常见的首行写法，去掉标记只留书名
      t = t.replaceFirst(
          RegExp(r'^(书名|标题|title)\s*[:：]\s*', caseSensitive: false),
          '');
      final book = RegExp(r'^《(.+)》$').firstMatch(t);
      if (book != null) t = book.group(1)!.trim();
      if (t.length >= 2 && t.length <= 40) return t;
    }
    return '';
  }

  static String _joinPath(String base, String href) {
    if (href.startsWith('/')) return href.substring(1);
    if (base.isEmpty) return href;
    return '$base$href';
  }

  static String _hexKey(String h) {
    return h.toUpperCase().padLeft(4, '0');
  }

  static String _hexToUnicode(String hex) {
    // CMap 的目标是 UTF-16BE 十六进制串：每 4 位一个码位（个别老文件写 2 位）。
    final h = hex.replaceAll(RegExp(r'\s+'), '');
    final sb = StringBuffer();
    final step = h.length % 4 == 0 && h.length >= 4 ? 4 : 2;
    for (var i = 0; i + step - 1 < h.length; i += step) {
      final code = int.parse(h.substring(i, i + step), radix: 16);
      if (code > 0) sb.write(String.fromCharCode(code));
    }
    return sb.toString();
  }  /// bfrange 递增目标：UTF-16BE 串里只把最后一个码位 +offset。
  static String _shiftUnicode(String base, int offset) {
    if (base.isEmpty) return base;
    final units = base.codeUnits.toList();
    units[units.length - 1] = units.last + offset;
    return String.fromCharCodes(units);
  }

  static int _u16be(Uint8List d, int off) => (d[off] << 8) | d[off + 1];

  /// 读大端 32 位。
  static int _u32be(Uint8List d, int off) =>
      ((d[off] << 24) |
              (d[off + 1] << 16) |
              (d[off + 2] << 8) |
              d[off + 3]) &
          0xFFFFFFFF;

  /// 在字节序列里找子串，返回起始下标，找不到返回 -1。
  static int _indexOf(Uint8List data, List<int> pat, int from) {
    final n = data.length;
    final m = pat.length;
    if (m == 0 || n < m) return -1;
    outer: for (var i = from; i <= n - m; i++) {
      for (var j = 0; j < m; j++) {
        if (data[i + j] != pat[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  /// 在 [0..to] 范围内反向找子串，返回起始下标，找不到返回 -1。
  static int _lastIndexOf(Uint8List data, List<int> pat, int to) {
    final n = data.length;
    final m = pat.length;
    if (m == 0 || n < m) return -1;
    for (var i = to - m; i >= 0; i--) {
      var ok = true;
      for (var j = 0; j < m; j++) {
        if (data[i + j] != pat[j]) { ok = false; break; }
      }
      if (ok) return i;
    }
    return -1;
  }

  /// 按 ASCII/Latin-1 宽松解码（dict 里只有可读关键字）。
  static String _ascii(Uint8List d) {
    return String.fromCharCodes(d);
  }
}

/// PDF 流的中间结构。
class _PdfStream {
  final String dict;
  final Uint8List body;
  _PdfStream(this.dict, this.body);
}
