/// 朗读用文本清理。
///
/// 原著正文里带**书目注释编号**：`[1]`、`［4］`、`〔2］`（本馆 152 部著作共 6800 余处）。
/// 屏幕上这些编号必须照录 —— 原文一字不改。但念出来只有噪声：引擎要么念成「一」，
/// 要么干脆吞掉，还会把句子停顿切碎（「……刊印 [1] “关于费尔巴哈的提纲”是……」）。
///
/// 所以只在**朗读**这一路剥掉它们，显示文本一律不动。
library;

/// 行内脚注 / 注释编号：`[1]` `［4］` `〔2］`（含全角、最多三位数字）。
final RegExp _footnoteMarker = RegExp(r'[\[［〔]\s*[0-9０-９]{1,3}\s*[\]］〕]');

/// 去掉行内注释编号，供朗读使用。对没有编号的文本原样返回。
String stripFootnoteMarkers(String s) {
  if (s.isEmpty || !s.contains(RegExp(r'[\[［〔]'))) return s;
  return s.replaceAll(_footnoteMarker, '');
}

/// 导入书籍的抽取层留下的「引擎吃不下的字符」。
///
/// 内置原著的文本是我们自己清洗过的，**导入**的书不是：PDF/DOCX/EPUB/MOBI 抽出来
/// 常夹带 NUL、换页符、软连字符、BOM/零宽字符，以及 MOBI 分章用的 `@@CHAPTER@@` 标记。
/// 这些字符在网页版会进合成请求的 URL（后端直接报错），安卓引擎遇到也有整段拒读、
/// 一声不出的情况 —— 用户报的「导入的书点喇叭、耳机都没声音」就是这么来的。
///
/// 只在**朗读**这一路清洗，屏幕上的原文一字不动。
final RegExp _speechJunk = RegExp(
  // C0/C1 控制字符（换行/制表单独按空白归一，不在这一档）、软连字符、零宽、双向控制、私用对齐符
  r'[\u0000-\u0008\u000B-\u001F\u007F-\u009F'
  r'\u00AD\u200B-\u200F\u202A-\u202E'
  r'\u2060-\u2064\u206A-\u206F\uFEFF\uFFFD]',
);

/// 换行类空白（`\r\n` / `\r` / `\n` / 行分隔符，含连续多个）：归一成**单个** `\n`，
/// 作为自然段边界保留，切分时能在段落处断句（见 tts_web.dart 的 `_splitForTts`）。
final RegExp _speechNewline = RegExp(r'[\r\n\u2028\u2029]+');

/// 需要归一成单个半角空格的空白（含全角空格与 NBSP；换行单独处理，见 [_speechNewline]）。
final RegExp _speechSpace =
    RegExp(r'[\t\u000B\u000C\u0085\u3000\u00A0]+');

/// 连续半角空格压成一个。
final RegExp _speechGap = RegExp(r' {2,}');

/// 「念得出来」的字符白名单。
///
/// 导入的书是用户自己的 PDF/EPUB/DOCX/MOBI，抽取层常带 emoji、私用区字形、
/// 数学符号、带圈数字、制表符方块……这些字符会让安卓引擎**整段哑掉**：
/// `speak()` 返回成功，却既不 onStart 也不 onError，用户看到的就是
/// 「喇叭一直亮着、一点声音都没有」（只有导入的书这样，原著是我们自己清洗过的正文）。
///
/// 所以朗读这一路只保留「引擎念得出来」的字符：汉字、拉丁/希腊/西里尔字母、
/// 数字、常用标点；其余一律换成空格——宁可少念一个符号，也不要整段不出声。
/// 类里显式放行 `\n`：它是自然段边界，由 [_speechNewline] 归一后保留给切分，
/// 不能在这里被当「念不出来的字符」吞掉。
final RegExp _speechUnspeakable = RegExp(
  r'[^\u0020-\u007E'
  r'\u00A1-\u024F'
  r'\u0370-\u04FF'
  r'\u2010-\u2027'
  r'\u2030\u2032-\u2037\u20AC'
  r'\u3001-\u303F'
  r'\u4E00-\u9FFF\u3400-\u4DBF'
  r'\uFF01-\uFF65\n]',
);

/// 朗读前把文本洗成「引擎一定吃得下」的样子：无控制字符、无零宽、空白归一。
///
/// 换行保留为**自然段边界**（归一成单个 `\n`）：朗读切分先按段落断，段落之间
/// 才念，切点不再落在段落中间；sherpa 侧的分句器与安卓系统的 `splitForTts`
/// 本来就把 `\n` 当切句点，三端口径一致。制表/全角空格/NBSP 仍归一成单个
/// 半角空格（段落内的空白不产生断句）。
/// 洗空了返回空串 —— 调用方据此提示「这一段没有可朗读的文字」，而不是静默不响。
String sanitizeForSpeech(String s) {
  if (s.isEmpty) return '';
  var out = s.replaceAll('@@CHAPTER@@', ' ');
  // 换行最先归一：`\r\n` / `\r` / `\n` → 单个 `\n`，作为自然段边界保留。
  // 必须放在 _speechJunk / _speechUnspeakable 之前——它们会把 `\r`、`\n`
  // 当控制字符/念不出来的字符换成空格，段落边界就丢了。
  out = out.replaceAll(_speechNewline, '\n');
  out = out.replaceAll(_speechJunk, ' ');
  // 罕用字符（emoji / 私用区 / 数学符号 / 非 BMP 汉字）：引擎会整段哑掉，换成空格。
  out = out.replaceAll(_speechUnspeakable, ' ');
  out = out.replaceAll(_speechSpace, ' ');
  // 一次 replaceAll 收不干净（4 个空格 → 2 个），用 + 量词直接压成 1 个。
  out = out.replaceAll(_speechGap, ' ');
  return out.trim();
}
