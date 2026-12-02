/// 延伸阅读卡片的两处纯计算：原文规模提示 + 默认折叠条数。
///
/// 抽出来是为了能单独测：`chapter_guide_screen.dart` 里的卡片逻辑太密，
/// 文案算错（比如把 359237 字写成「35.9 千字」）在界面上不容易发现。
library;

/// 超过这么多段就算「大书」，卡片上要提示尺寸与定位方式。
const int kBigWorkChunks = 60;

/// 默认只摆这么多条，其余折叠（头部章节有 21 条，展开是一面墙）。
const int kExtensionFoldLimit = 8;

/// 「本馆原文共 1221 段（约 35.9 万字）；本条目只需读其中一部分…」
String extensionSizeHint(int chunks, int chars) {
  final size = chars >= 10000
      ? '${(chars / 10000).toStringAsFixed(1)} 万字'
      : '${(chars / 1000).round()} 千字';
  return '本馆原文共 $chunks 段（约 $size）；本条目只需读其中一部分，'
      '打开后按小标题或搜索定位。';
}

/// 当前该显示多少条（折叠时取前 limit 条）。
int extensionVisibleCount(int total, bool showAll, {int limit = kExtensionFoldLimit}) {
  if (showAll || total <= limit) return total;
  return limit;
}

/// 条目已经定位到具体章节时的提示（D184）：不再说「自己找」，直接说读到哪。
///
/// 「本馆原文共 1221 段；本条目只取第十一至十三章（391 段），打开即从那里开始。」
String extensionScopeHint(int chunks, int scopeChunks, String label) {
  final name = label.trim();
  final head = chunks > scopeChunks
      ? '本馆原文共 $chunks 段；本条目只取'
      : '本条目只取';
  final tail = name.isEmpty ? '' : '「$name」';
  return '$head$tail${scopeChunks > 0 ? '（$scopeChunks 段）' : ''}，打开即从那里开始。';
}

/// 标题写了章号、但原文里没有可依的章标题（节选本）时的提示。
///
/// 「本馆原文共 330 段；本条只读第六章、第九章，打开后可搜索「第六章」定位。」
String extensionLocateHint(int chunks, String chapters) {
  final list = chapters.trim();
  final first = list.split('、').firstWhere((e) => e.isNotEmpty, orElse: () => '');
  final at = first.isEmpty ? '' : '，打开后可搜索「$first」定位';
  return '本馆原文共 $chunks 段；本条只读$list$at。';
}
