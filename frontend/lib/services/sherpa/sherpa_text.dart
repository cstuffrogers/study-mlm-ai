// 把文本切成短句（纯 Dart，可单测），再按小批合并成朗读块。
//
// 为什么要切：
//   · 离线 VITS 在手机上大概比实时慢（见项目记忆里的 RTF 数据），整段一次合成
//     用户要干等十几秒，所以按句切成小段；
//   · D294 把单块上限放宽到 8 句/200 字，减少每句单独开播带来的启动耗时与
//     首尾静音叠加；
//   · D319 改为「均衡分块」：以前首句永远单独一块，翻页后页首往往只是上一页
//     残留的半句（2~10 字），这一块播完不到 1 秒，下一块 200 字还没合成好，
//     用户就会听到「先读完残留首句 → 长停顿 → 再继续」。现在按总字数和硬上限
//     先算需要几块，再让每块长度大致均衡（短页直接一块），既保留较短首块，
//     又不会出现极短首块被后面大块饿死。
// 切法：
//   · 先按中文句末标点（。！？；…）与换行切；
//   · 单句过长再按逗号/顿号/冒号切成小段（不进小数点、不进省略号中间）；
//   · 去掉纯空白与纯标点片段，避免给引擎喂空串（引擎会返回空音频或报错）。
import 'dart:math' as math;

/// 一句的最长字数；超过就按逗号类标点再切。
const int kSherpaSentenceMax = 40;

/// 超过这个长度还找不到次级标点时，硬切。
const int kSherpaSentenceHard = 80;

/// 句末标点（切完保留在句尾，带着停顿更自然）。
const String _endPunct = '。！？；!?;…';

/// 次级停顿（太长时才用）。
const String _softPunct = '，、：,:';

/// 需要「跟前后标点黏在一起」的收尾符号，避免把它们切到下一句开头。
const String _closers = '”’」』）)》】”’';

List<String> splitSentences(String text, {int maxLen = kSherpaSentenceMax}) {
  final body = text.replaceAll('\r', '');
  if (body.trim().isEmpty) return const <String>[];

  final out = <String>[];
  final buf = StringBuffer();

  void flush() {
    final s = buf.toString().trim();
    buf.clear();
    if (s.isEmpty) return;
    for (final piece in _splitLong(s, maxLen)) {
      if (_meaningful(piece)) out.add(piece);
    }
  }

  final chars = body.runes.toList();
  for (var i = 0; i < chars.length; i++) {
    final ch = String.fromCharCode(chars[i]);
    if (ch == '\n') {
      flush();
      continue;
    }
    buf.write(ch);
    if (_endPunct.contains(ch)) {
      // 连续的句末标点算**一个**终止符（「……」「？！」）：
      // 以前遇到「……」就在第一个「…」处断开，句子变成拿半个省略号结尾，听着很怪。
      while (i + 1 < chars.length) {
        final nx = String.fromCharCode(chars[i + 1]);
        if (!_endPunct.contains(nx) && !_closers.contains(nx)) break;
        buf.write(nx);
        i++;
      }
      // 吃掉紧跟的收尾引号/括号，再吐一句
      while (i + 1 < chars.length) {
        final nx = String.fromCharCode(chars[i + 1]);
        if (!_closers.contains(nx)) break;
        buf.write(nx);
        i++;
      }
      flush();
    }
  }
  flush();
  return out;
}

/// 单句过长：按逗号类标点切成 <= maxLen 的小段；实在没有标点就硬切。
List<String> _splitLong(String s, int maxLen) {
  if (s.length <= maxLen) return <String>[s];
  final out = <String>[];
  final buf = StringBuffer();
  var count = 0;

  void cut() {
    final t = buf.toString().trim();
    buf.clear();
    count = 0;
    if (t.isNotEmpty) out.add(t);
  }

  for (final ch in s.split('')) {
    buf.write(ch);
    count++;
    if (_softPunct.contains(ch) && count >= maxLen * 0.5) cut();
    if (count >= kSherpaSentenceHard) cut();
  }
  cut();

  // 太短的尾段并回上一段（「好的。」这种独立成句反而更啰嗦）
  if (out.length > 1 && out.last.length < 6) {
    out[out.length - 2] = '${out[out.length - 2]}${out.removeLast()}';
  }
  return out;
}

/// 至少得有一个汉字/字母/数字才值得合成（纯标点会被引擎吃掉，白等一次）。
bool _meaningful(String s) {
  return s.runes.any((r) {
    final isCjk = (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF);
    final isAlpha = (r >= 0x30 && r <= 0x39) ||
        (r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A);
    return isCjk || isAlpha;
  });
}

/// 按「字数 × 平均语速」估一个朗读时长（毫秒），给播放兜底用。
int estimateSpeechMs(int chars, {double speed = 1.0}) {
  final s = speed <= 0 ? 1.0 : speed;
  final perChar = 165 / s; // 中文约 165ms/字（正常语速）
  return math.max(400, (chars * perChar).round());
}


/// 单块上限：句数与字数双封顶，兼顾「少开播几次」与「低端机内存」。
/// 停顿治理 v3：一次合成的句子越多，段间空白越少，故上限放宽到 8 句/200 字。
const int kSherpaChunkMaxSentences = 8;
const int kSherpaChunkMaxChars = 200;

/// 把 [splitSentences] 的短句合并成朗读块（D319 均衡分块）。
///
/// 旧做法把首句单独切一块，翻页后页首的「上一页残留半句」就会变成极短块：
/// 它不到 1 秒播完，下一块还在合成，中间就空出一大段停顿。现在先按总字数和
/// 句数上限算出**至少需要几块**，再把句子尽量平均地分进去：
///   · 短页（总长 <= [maxChars] 且句数 <= [maxSentences]）直接合成一块；
///   · 长页每块大小接近目标长度，首块不再是被后面大块饿死的碎片；
///   · 仍严格遵守每块最多 [maxSentences] 句、不超过 [maxChars] 字
///     （单句本身超限时独占一块）。
/// 每块仍由一次 generate 产出（内部逐句合成后拼接），一个 wav 一次播放。
List<String> groupSentencesForTts(
  List<String> sentences, {
  int maxSentences = kSherpaChunkMaxSentences,
  int maxChars = kSherpaChunkMaxChars,
}) {
  if (sentences.isEmpty) return const <String>[];
  final capSentences = math.max(1, maxSentences);
  final capChars = math.max(1, maxChars);

  var totalChars = 0;
  for (final s in sentences) {
    totalChars += s.length;
  }
  // 硬上限决定最少块数；目标块长 = 总字数 / 块数，向上取整。
  final byChars = (totalChars / capChars).ceil();
  final byCount = (sentences.length / capSentences).ceil();
  final targetChunks = math.max(1, math.max(byChars, byCount));
  final targetChars = math.max(1, (totalChars / targetChunks).ceil());

  final out = <String>[];
  final buf = StringBuffer();
  var bufLen = 0;
  var bufCount = 0;

  void flush() {
    if (bufCount == 0) return;
    out.add(buf.toString());
    buf.clear();
    bufLen = 0;
    bufCount = 0;
  }

  for (final s in sentences) {
    // 先看当前块是否已经够大/放不下了，再决定把这一句留给下一块。
    if (bufCount > 0 &&
        (bufCount >= capSentences ||
            bufLen + s.length > capChars ||
            bufLen >= targetChars)) {
      flush();
    }
    buf.write(s);
    bufLen += s.length;
    bufCount++;
  }
  flush();
  return out;
}
