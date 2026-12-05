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
///
/// D185：原文阅读器画面里没有搜索框（全文搜索是功能中心里的独立入口），
/// 所以这里不能写「打开后搜索定位」——那是一个并不存在的按钮。
/// 只说“按小标题往后翻”。
String extensionSizeHint(int chunks, int chars) {
  final size = chars >= 10000
      ? '${(chars / 10000).toStringAsFixed(1)} 万字'
      : '${(chars / 1000).round()} 千字';
  return '本馆原文共 $chunks 段（约 $size）；本条目只需读其中一部分，'
      '打开后按小标题往后翻到需要的地方即可。';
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

/// 标题写了章号、但范围裁不了（原文没有章标题可依 / 同名章标题出现两次）时的提示。
///
/// 「本馆原文共 330 段；本条只读第六章、第九章，打开后请逐段往后翻找。」
///
/// D185：
/// - 原文阅读器画面里没有搜索框，删掉了「可搜索『第X章』定位」那句假承诺；
/// - 也不能断言「原文是不带章标题的节选本」——《中国职工运动简史》确实有章标题，
///   只是正文与附录章号撞了才没裁，那样写等于对这本书说谎。只说怎么做，
///   不解释为什么（读者不需要知道我们内部的裁不了原因）。
String extensionLocateHint(int chunks, String chapters) {
  final list = chapters.trim();
  final tail = list.isEmpty ? '' : '；本条只读$list';
  return '本馆原文共 $chunks 段$tail，打开后请逐段往后翻找。';
}
