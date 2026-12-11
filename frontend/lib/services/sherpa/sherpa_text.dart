// 把一个自然段切成「一次合成一句」的短句（纯 Dart，可单测）。
//
// 为什么要切：
//   · 离线 VITS 在手机上大概比实时慢（见项目记忆里的 RTF 数据），整段一次合成
//     用户要干等十几秒；切成 20~40 字一句，第一声 1~3 秒就能出来；
//   · 相邻两句分别合成再排队播放，等于「边合成边播」，等待感最低。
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
