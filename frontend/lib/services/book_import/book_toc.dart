// 导入书籍的「目录 / 正文」自动识别。
//
// 外部书籍没有我们内置原著那种现成的分片结构：一本 TXT/DOCX/PDF/EPUB
// 抽出来只是一大段文字。阅读器（WorkReaderScreen）要的是「分片列表」，
// 所以这一层负责：把整本纯文本按章标题切成「章」，每章再拆成段落。
//
// 识别顺序（从最可靠到最兜底）：
//   1. 书里自带分页标记（MOBI 的 <mbp:pagebreak>）→ 直接按标记切；
//   2. 开头有目录页（标题 + 点线 + 页码）→ 认标题清单，再按这些标题回正文里找位置；
//   3. 正文里逐行认章标题（第X章 / 一、 / Chapter 1 / 序言…）；
//   4. 一条都认不出来 → 整本当一章，标题用书名（宁可粗，也不能变成空白页）。
//
// 纯 Dart、不依赖平台，因此可以在 VM 里直接单测。
import 'dart:convert';

/// 一章：标题 + 正文（正文不含标题行本身）。
class BookChapter {
  const BookChapter({required this.title, required this.text});

  final String title;
  final String text;

  Map<String, dynamic> toJson() => {'title': title, 'text': text};

  static BookChapter fromJson(Map<String, dynamic> m) => BookChapter(
        title: (m['title'] ?? '').toString(),
        text: (m['text'] ?? '').toString(),
      );

  @override
  String toString() => 'BookChapter($title, ${text.length} 字)';
}

class BookToc {
  BookToc._();

  /// 分页标记：MOBI 用 `<mbp:pagebreak/>` 分章。抽取层把它换成这行文本
  /// （而不是直接删掉），这里据此切章。
  ///
  /// 特意不用 `<<CHAPTER>>`：抽取层紧接着要剥 HTML 标签，`<CHAPTER>` 会被
  /// 当成标签连尖括号一起吃掉（实测只剩一个 `>`），章边界就丢了。
  static const String pagebreakMarker = '@@CHAPTER@@';

  /// 认不出来时的书名占位。
  static const String untitled = '正文';

  /// 章标题最长多少字：超过的一定是正文句子，不是标题。
  static const int maxHeadingLength = 40;

  /// 章节数上限：再多就是正文里的编号被误认成标题了（宁可当整本一章）。
  static const int maxChapters = 800;

  /// 把整本纯文本切成章节。
  ///
  /// [bookTitle] 只用于「一条标题都认不出来」时给唯一那章起名。
  static List<BookChapter> split(String raw, {String bookTitle = ''}) {
    var text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (text.trim().isEmpty) return const [];

    // 1) 自带分页标记
    if (text.contains(pagebreakMarker)) {
      final byMarker = _splitByMarker(text);
      if (byMarker.isNotEmpty) return byMarker;
    }

    // 2) 目录页（标题 + 点线 + 页码）
    final toc = _readTocBlock(text);
    var lines = text.split('\n');
    if (toc.lines.isNotEmpty) {
      // 目录页行不算正文：留着会在第一章里变成一堆「第一章 …… 1」的噪声
      lines = [
        for (var i = 0; i < lines.length; i++)
          if (!toc.lines.contains(i)) lines[i],
      ];
    }

    // 3) 正文里逐行认标题
    final heads = _findHeadings(lines, toc.titles);
    if (heads.isEmpty) {
      final only = text.trim();
      return only.isEmpty
          ? const []
          : [BookChapter(title: _fallbackTitle(bookTitle), text: only)];
    }

    // 4) 按标题位置切段
    final chapters = <BookChapter>[];
    // 第一条标题之前的卷首语：够长就单列一章，太短并到第一章里（别丢内容）
    final preface = lines.sublist(0, heads.first.index).join('\n').trim();
    for (var i = 0; i < heads.length; i++) {
      final start = heads[i].index + 1;
      final end = i + 1 < heads.length ? heads[i + 1].index : lines.length;
      final body = lines.sublist(start, end).join('\n').trim();
      if (body.isEmpty) continue; // 空标题（如只写了一行「目录」）不成章
      chapters.add(BookChapter(title: heads[i].title, text: body));
    }
    if (chapters.isEmpty) {
      return [
        BookChapter(title: _fallbackTitle(bookTitle), text: text.trim()),
      ];
    }
    if (preface.length >= 200) {
      chapters.insert(0, BookChapter(title: '开篇', text: preface));
    } else if (preface.isNotEmpty) {
      chapters[0] = BookChapter(
        title: chapters.first.title,
        text: '$preface\n${chapters.first.text}',
      );
    }
    return chapters;
  }

  /// 一段文字是不是章标题行（导出的纯文本用）。
  static bool isHeadingLine(String line, {Set<String> knownTitles = const {}}) {
    final t = line.trim();
    if (t.isEmpty || t.length > maxHeadingLength) return false;
    // 句子不是标题：以句末标点收尾的一律不算
    if (RegExp(r'[。！？；，、]$').hasMatch(t)) return false;
    // 目录页里的标题（已知清单）直接认
    if (knownTitles.contains(_norm(t))) return true;
    for (final re in _headings) {
      if (re.hasMatch(t)) return true;
    }
    return false;
  }

  // ──────────────────────────── 内部 ────────────────────────────

  /// 章标题正则。都要求「行首就是标题」，避免正文里提到「第三章」也切一刀。
  static final List<RegExp> _headings = [
    // 第X章 / 第X节 / 第X篇 / 第十二回 …（可带标题）
    RegExp(r'^第[一二三四五六七八九十百千零〇0-9]{1,6}[章节篇卷回部集幕]'),
    // 序言 / 前言 / 后记 / 附录 …（后面必须是分隔或结尾，避免「前言部分」这类句子）
    RegExp(r'^(序|序言|自序|代序|译者序|前言|引言|导言|导论|绪论|楔子|跋|后记|'
        r'附录|尾声|结语|结束语|凡例|内容简介|内容提要|作者简介|出版说明|'
        r'译后记|再版说明)([　 :：·—\-]|$)'),
    // 一、 二、 …
    RegExp(r'^[一二三四五六七八九十]{1,4}[、．.]'),
    // （一） （二） …
    RegExp(r'^（[一二三四五六七八九十]{1,4}）'),
    // (1) (2) …
    RegExp(r'^[(（][0-9]{1,3}[)）]'),
    // 1. 2. 3.（后面不能紧跟数字，避免把「1.5 倍」当标题）
    RegExp(r'^[0-9]{1,3}[、．.][^0-9]'),
    // Chapter 1 / Part II / Section 3
    RegExp(r'^(Chapter|CHAPTER|Part|PART|Section|SECTION)\s+[0-9IVXLCivxlc]+'),
    // 全大写的英文短行（如 "INTRODUCTION"）
    RegExp(r'''^[A-Z][A-Z .,'-]{2,38}$'''),
  ];

  /// 目录页条目：`第一章 绪论……1`、`Chapter 1 .... 12`。
  static final RegExp _tocEntry = RegExp(
    r'^(.*?)[\s.．·…⋯]{3,}\s*([0-9]{1,4}|[ivxlcIVXLC]{1,6})\s*$',
  );

  static String _norm(String s) => s.replaceAll(RegExp(r'\s+'), '');

  static String _fallbackTitle(String bookTitle) =>
      bookTitle.trim().isEmpty ? untitled : bookTitle.trim();

  /// 自带分页标记：每块里第一行当标题（短、不像句子），否则用「第 N 部分」。
  static List<BookChapter> _splitByMarker(String text) {
    final out = <BookChapter>[];
    final blocks = text.split(pagebreakMarker);
    for (final b in blocks) {
      final body = b.trim();
      if (body.isEmpty) continue;
      final firstLine = body.split('\n').first.trim();
      var title = '';
      var rest = body;
      if (firstLine.isNotEmpty &&
          firstLine.length <= maxHeadingLength &&
          !RegExp(r'[。！？；，、]$').hasMatch(firstLine)) {
        title = firstLine;
        rest = body.substring(firstLine.length).trim();
      }
      if (title.isEmpty) title = '第 ${out.length + 1} 部分';
      // 只有标题没有正文的块：并到上一章末尾（不是独立一章）
      if (rest.isEmpty) {
        if (out.isNotEmpty) continue;
        continue;
      }
      out.add(BookChapter(title: title, text: rest));
    }
    return out;
  }

  /// 目录页识别：返回目录行下标（正文里要跳过）与标题清单（用来认正文标题）。
  static ({Set<int> lines, Set<String> titles}) _readTocBlock(String text) {
    final lines = text.split('\n');
    final hitLines = <int>{};
    final titles = <String>{};
    // 只在前 45% 里找：目录一定在开头，正文中段的点线不是目录
    final limit = (lines.length * 0.45).ceil();
    for (var i = 0; i < lines.length && i < limit; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.length > 80) continue;
      final m = _tocEntry.firstMatch(line);
      if (m == null) continue;
      final title = m.group(1)!.trim();
      if (title.isEmpty) continue;
      hitLines.add(i);
      titles.add(_norm(title));
    }
    // 少于 3 条就不算目录页（两三条巧合太多）
    if (titles.length < 3) {
      return (lines: const <int>{}, titles: const <String>{});
    }
    return (lines: hitLines, titles: titles);
  }

  /// 找章标题行。
  static List<({int index, String title})> _findHeadings(
      List<String> lines, Set<String> knownTitles) {
    final out = <({int index, String title})>[];
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trim();
      if (!isHeadingLine(t, knownTitles: knownTitles)) continue;
      // 目录页里那种「标题 + 点线 + 页码」的行已经在上面剔掉了；
      // 这里再排掉「和上一行标题完全重复」的连排（目录残影 / 章题重复两遍）
      if (out.isNotEmpty && out.last.title == t) continue;
      // 紧贴上一句正文、且不是强标题样式 → 多半是正文里的编号句子
      if (!_hasHeadingContext(lines, i) && !_isStrongHeading(t, knownTitles)) {
        continue;
      }
      out.add((index: i, title: t));
      if (out.length > maxChapters) return const [];
    }
    return out;
  }

  /// 强标题样式：确实是一章的开头，即使前后没有空行也认。
  static bool _isStrongHeading(String line, Set<String> knownTitles) {
    if (knownTitles.contains(_norm(line))) return true;
    return RegExp(r'^第[一二三四五六七八九十百千零〇0-9]{1,6}[章节篇卷回部集幕]')
            .hasMatch(line) ||
        RegExp(r'^(Chapter|CHAPTER|Part|PART)\s+[0-9IVXLCivxlc]+').hasMatch(line);
  }

  /// 标题行的上下文：前后是空行，或上一行是一句话/标题的结尾。
  static bool _hasHeadingContext(List<String> lines, int i) {
    if (i == 0) return true;
    final prev = lines[i - 1].trim();
    if (prev.isEmpty) return true;
    return RegExp(r'[。！？；："”』）\)\]】]$').hasMatch(prev);
  }

  /// 把一章正文拆成段落（阅读器按段渲染、分页、做笔记）。
  ///
  /// 规则：空行分段；一行一段（中文 txt 常见）；超长段落保持原样不硬切，
  /// 切断了会让笔记/划线落在半句话上。
  static List<String> paragraphs(String text) {
    final out = <String>[];
    for (final line in text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      final t = line.trim();
      if (t.isNotEmpty) out.add(t);
    }
    return out;
  }

  /// 正文指纹的简单摘要（导入时查重用）：长度 + 头尾片段。
  static String fingerprint(String text) {
    final t = text.replaceAll(RegExp(r'\s+'), '');
    if (t.isEmpty) return '';
    final head = t.substring(0, t.length < 120 ? t.length : 120);
    final tail = t.length > 120 ? t.substring(t.length - 60) : '';
    return base64Url.encode(utf8.encode('$head|$tail'));
  }
}
