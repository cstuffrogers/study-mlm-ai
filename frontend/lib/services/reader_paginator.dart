// 分页引擎（纯逻辑，可单测）——把连续正文按「行」精确切分为多页。
// 用 TextPainter 逐行测量（真实行高，而非字号×行距估算），按可用高度累加，保证：
//   · 每页渲染高度不超过可视区（不溢出、不需滚动）
//   · 把所有页按序拼接 == 原文（不丢字、不重复）

import 'package:flutter/material.dart';

class ReaderPage {
  final String text; // 段间以 \n\n 分隔
  final List<int> paraIndexes; // 本页涉及的全局段落下标（升序去重）
  /// 本页要在其首段上方画节标题的段落下标（= 新一节的第一段）。
  /// 分页时已经为标题行留了高度，渲染端必须用同一份数据画，否则页面溢出。
  final List<int> headingParas;
  const ReaderPage(this.text, this.paraIndexes, {this.headingParas = const []});
}

class TocEntry {
  final String title;
  final int page; // 0-based
  const TocEntry(this.title, this.page);
}

class ReaderDoc {
  final List<ReaderPage> pages;
  final List<TocEntry> toc;
  const ReaderDoc(this.pages, this.toc);
}

class _Line {
  final String text;
  final double height;
  const _Line(this.text, this.height);
}

class ReaderPaginator {
  /// 段落文本的「页面上真正渲染的那串字」：去换行、去首尾空白。
  ///
  /// 分页、查找、标注三处必须用同一个口径。分页是去掉 `\n` 再测量的，页面上
  /// 渲染的也是去掉换行后的文字；查找若按原始段落（段落里可能带 `\n`）算下标，
  /// 每遇到一个换行就比页面上的真实位置多一位 —— 染底落到别的字上，跨页之后
  /// 直接落空（用户实报「显示命中 22 处，跳到那页却没有这个词」）。
  static String displayText(String paragraph) =>
      paragraph.replaceAll('\r', '').replaceAll('\n', '').trim();

  static const double paraGap = 12; // 段间距（分页与渲染必须一致）
  static const double cushion = 16; // 底部安全余量
  // 渲染时每个段落块外层 Container 的左右/上下内边距；分页测量必须扣除，
  // 否则「测出来装得下」的最后一行会被容器下沿挤出可视区（只露上半截）。
  static const double blockPaddingH = 2;
  static const double blockPaddingV = 1;
  // 文本实际可用宽度 = 阅读器传入的内容宽度 - 每个段落块左右内边距。
  static double textWidth(double width) => width - blockPaddingH * 2;
  // 每个段落块在渲染时比纯文字行高多出的垂直开销（上下内边距）。
  static double blockOverhead() => blockPaddingV * 2;
  /// 节标题与其下方正文之间的间距（分页与渲染必须一致）。
  static const double headingGap = 10;

  /// [textScaler] 必须与渲染侧一致：系统「字体大小/显示大小」放大后，
  /// 渲染出来的行比按 1.0 测出来的高，分页就会多塞一行，最后一行被裁掉
  /// （用户实报「原文页最后一行显示不全」）。实测 1.3 倍时**每一页**都溢出。
  ///
  /// [headings]：段落下标 → 节标题。传了才为标题行留高度（并在
  /// [ReaderPage.headingParas] 里记下该在哪一页画），不传时行为与以前完全一致。
  static ReaderDoc paginate(
      {required List<String> paragraphs,
      required double width,
      required double height,
      required TextStyle style,
      TextScaler textScaler = TextScaler.noScaling,
      Map<int, String> headings = const {},
      TextStyle? headingStyle}) {
    final usable = height - cushion;
    final measureWidth = textWidth(width);
    // 节标题行高：和渲染端用同一个样式量，量偏了就是「标题把正文挤下页」。
    double headingHeight(String text) {
      final lines = _splitLines(
          text.replaceAll('\n', ' ').trim(),
          measureWidth,
          headingStyle ?? style,
          textScaler);
      var h = 0.0;
      for (final l in lines) {
        h += l.height;
      }
      return h;
    }

    final pages = <ReaderPage>[];
    var buf = StringBuffer();
    final pars = <int>[];
    var heads = <int>[];
    var curH = 0.0;

    void flush() {
      if (pars.isEmpty && buf.isEmpty) return;
      pages.add(ReaderPage(buf.toString(), List.of(pars),
          headingParas: List.of(heads)));
      buf = StringBuffer();
      pars.clear();
      heads.clear();
      curH = 0.0;
    }

    for (var i = 0; i < paragraphs.length; i++) {
      final text = displayText(paragraphs[i]);
      if (text.isEmpty) continue;
      final headText = (headings[i] ?? '').trim();
      // 标题高度只在本段的**第一块**上算一次：段落跨页时后半段不再留标题位。
      var headH =
          headText.isEmpty ? 0.0 : headingHeight(headText) + headingGap;
      final lines = _splitLines(text, measureWidth, style, textScaler);
      var idx = 0;
      while (idx < lines.length) {
        final needGap = pars.isNotEmpty;
        // 每个新段落块在渲染时额外占 blockOverhead()，段间另有 paraGap。
        final avail =
            usable - curH - headH - blockOverhead() - (needGap ? paraGap : 0);
        // 贪心取「实际高度累加不超过可用高度」的整行
        var take = 0;
        var acc = 0.0;
        while (idx + take < lines.length) {
          final lh = lines[idx + take].height;
          if (acc + lh > avail) break;
          acc += lh;
          take++;
        }
        if (take == 0) {
          if (pars.isNotEmpty) {
            // 当前页已有内容，且连一行都放不下 → 先满页，换新页重排本段
            flush();
            continue;
          }
          // 空页仍放不下（超长单行）→ 至少放一行，避免死循环
          take = 1;
          acc = lines[idx].height;
        }
        final piece = lines.sublist(idx, idx + take).map((l) => l.text).join('');
        if (buf.isNotEmpty) buf.write('\n\n');
        buf.write(piece);
        if (pars.isEmpty || pars.last != i) pars.add(i);
        final headAdd = headH;
        if (headAdd > 0) {
          heads.add(i);
          headH = 0;
        }
        curH += headAdd + blockOverhead() + (needGap ? paraGap : 0) + acc;
        idx += take;
        if (idx < lines.length) flush();
      }
    }
    flush();
    if (pages.isEmpty) pages.add(const ReaderPage('', []));

    // 目录锚点：
    // 1) 优先用内容资产登记的节标题（[headings]，权威标题，如《大众哲学》等）；
    // 2) 其次识别原文里的章节标题行（第X章/篇/卷、一、、（一）、(1)、1、、A、、· 序言、
    //    《书名》标题等编号格式），不把正文短句误判为标题；
    // 3) 都不足 2 条时才回退为「每 20 页一个页码」。
    final toc = <TocEntry>[];
    final seen = <String>{};
    void addToc(String raw, int page) {
      final t = raw.trim();
      if (t.isEmpty || seen.contains(t)) return;
      seen.add(t);
      toc.add(TocEntry(t.length > 26 ? '${t.substring(0, 26)}…' : t, page));
    }
    for (final entry in headings.entries) {
      final t = entry.value.trim();
      if (t.isEmpty) continue;
      final p = pages.indexWhere((pg) => pg.paraIndexes.contains(entry.key));
      if (p >= 0) addToc(t, p);
    }
    if (toc.length < 2) {
      for (var p = 0; p < pages.length; p++) {
        for (final pi in pages[p].paraIndexes) {
          // 标题行可能与正文合并在同一分片（旧数据），按行逐行检查。
          for (final line in paragraphs[pi].split('\n')) {
            final t = line.trim();
            if (_isHeadingLine(t)) addToc(t, p);
          }
        }
      }
    }
    if (toc.isEmpty) {
      toc.clear();
      seen.clear();
      for (var p = 0; p < pages.length; p += 20) {
        toc.add(TocEntry('第 ${p + 1} 页', p));
      }
    }
    return ReaderDoc(pages, toc);
  }

  /// 判断一段文字是否是「章节标题行」。
  ///
  /// 覆盖中文原著常见编号格式：第X章/篇/卷、一、/二、、一　（数字编号）、
  /// （一）、(1)、(a)、1、、A、、· 序言、《书名》标题。
  /// 要求不以句末标点（。！？）结尾，避免把正文短句误判为标题。
  static bool _isHeadingLine(String t) {
    if (t.isEmpty || t.length > 40) return false;
    if (t.endsWith('。') || t.endsWith('！') || t.endsWith('？')) return false;
    return _headingPattern.hasMatch(t);
  }

  static final RegExp _headingPattern = RegExp(
    r'^(?:'
    r'第[一二三四五六七八九十百零〇0-9]+[章篇卷节]'
    r'|[一二三四五六七八九十]+[、　 ]'
    r'|（[一二三四五六七八九十0-9]+）'
    r'|\([一二三四五六七八九十0-9a-zA-Z]+\)'
    r'|[0-9]+、'
    r'|[A-Z]、'
    r'|·\s'
    r'|《[^》]+》'
    r')',
  );

  /// 每页里各段在「整段渲染文字」中的起点：`pages[i] -> {段落下标: 起点}`。
  ///
  /// 一段太长会跨页，页面上那一截是整段的**后半部分**；而查找命中的下标是
  /// 整段坐标。没有这张表，命中只能被当成页内坐标：染色整体前移，落在页尾的
  /// 那些直接超出本截长度、整段落空（用户实报的「命中数对不上」）。
  static List<Map<int, int>> pieceStarts(ReaderDoc doc) {
    final out = <Map<int, int>>[];
    final consumed = <int, int>{}; // 段落下标 -> 前面各页已经渲染掉的字数
    for (final page in doc.pages) {
      final blocks = page.text.split('\n\n');
      final m = <int, int>{};
      final n = blocks.length < page.paraIndexes.length
          ? blocks.length
          : page.paraIndexes.length;
      for (var k = 0; k < n; k++) {
        final p = page.paraIndexes[k];
        final start = consumed[p] ?? 0;
        m[p] = start;
        consumed[p] = start + blocks[k].length;
      }
      out.add(m);
    }
    return out;
  }

  /// 第 [page] 页里第 [para] 段那一截的字数（用于判断命中落在哪一页）。
  static int pieceLength(ReaderDoc doc, int page, int para) {
    if (page < 0 || page >= doc.pages.length) return 0;
    final pg = doc.pages[page];
    final k = pg.paraIndexes.indexOf(para);
    if (k < 0) return 0;
    final blocks = pg.text.split('\n\n');
    return k < blocks.length ? blocks[k].length : 0;
  }

  /// 把一段无换行文本按给定宽度切成若干「行」，并给出每行真实高度。
  static List<_Line> _splitLines(String text, double width, TextStyle style,
      [TextScaler textScaler = TextScaler.noScaling]) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: width);
    final metrics = tp.computeLineMetrics();
    final lines = <_Line>[];
    var prevEnd = 0;
    for (var ln = 0; ln < metrics.length; ln++) {
      final m = metrics[ln];
      final y = m.baseline - 2;
      var s = tp.getPositionForOffset(Offset(0, y)).offset;
      var e = tp.getPositionForOffset(Offset(width, y)).offset;
      if (s < prevEnd) s = prevEnd;
      if (e < s) e = s;
      if (ln == metrics.length - 1) e = text.length;
      s = s.clamp(0, text.length);
      e = e.clamp(0, text.length);
      lines.add(_Line(text.substring(s, e), m.height));
      prevEnd = e;
    }
    tp.dispose();
    if (lines.isEmpty) lines.add(_Line(text, style.fontSize! * style.height!));
    return lines;
  }
}
