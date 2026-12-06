// 「这句在哪本书里」——原文归属小游戏（A2 / D259）。
//
// 为什么单独做这个而不是把检索做回来：检索是「我知道词、帮我定位」，
// 这里是「我不认识这句，让我认出来」。前者要语料+索引（D256 已删掉约 18 MB），
// 后者只要从本机已有的 22,374 个分片里随机抽一句，零新增资产。
//
// 口径红线：
//   · 抽句必须来自真实分片的原文，**不拼接、不改写、不跨段合并**；
//   · 抽句要是一句完整的句子（12–40 字，按句末标点切），带内部标记的段不抽；
//   · 干扰项优先取「同一时期、同一类型」的著作，不能靠「哪本最有名」瞎猜；
//   · 年代待考（precision=unknown）的著作不当干扰项 —— 用户没法用年代推理，
//     那一题直接重抽；真的凑不出四个选项，就少出题，不硬编一个选项。
import 'dart:math' as math;

import 'local_db.dart';
import 'offline_content.dart';

class LocalOriginQuiz {
  LocalOriginQuiz._();

  /// 成绩存 `LocalDb.settings` 里，**不新开存储键**（与 A4 错题队列同口径）。
  static const String key = 'origin_quiz';

  static const int roundSize = 10;
  static const int minChars = 12;
  static const int maxChars = 40;
  static const int optionCount = 4;

  /// 抽句里不该出现的东西（内部标记、网址之类）。
  static const List<String> _forbidden = ['【', '】', 'http', 'www.', '……'];

  static String flatten(String s) => s.replaceAll(RegExp(r'\s+'), '');

  /// 按句末标点切句（不切分号：分号还在同一句论证里）。
  static List<String> sentences(String text) {
    final flat = text.replaceAll('\r', '').replaceAll('\n', '');
    return [
      for (final raw in flat.split(RegExp(r'(?<=[。！？])')))
        if (raw.trim().isNotEmpty) raw.trim(),
    ];
  }

  /// 这一句能不能当题目：长度合适、不含内部标记。
  static bool usable(String s) {
    if (s.length < minChars || s.length > maxChars) return false;
    for (final f in _forbidden) {
      if (s.contains(f)) return false;
    }
    return true;
  }

  /// 是不是「一句完整的话」（有句末标点，不是被截断的半句）。
  static bool complete(String s) =>
      s.endsWith('。') || s.endsWith('！') || s.endsWith('？');

  static String? _pick(String text) {
    for (final s in sentences(text)) {
      if (complete(s) && usable(s)) return s;
    }
    return null;
  }

  static Map<String, dynamic> _row(String work) =>
      OfflineContent.timelineWork(work) ?? const <String, dynamic>{};

  /// 三个干扰项：同世纪分段 → 同年代 → 任何有年代的著作，逐级放宽。
  static List<String>? _distractors(
    String answer,
    math.Random rnd,
  ) {
    final answerRow = _row(answer);
    final era = '${answerRow['era_id'] ?? ''}';
    final kind = '${answerRow['kind'] ?? ''}';
    final candidates = <String>[];
    for (final w in OfflineContent.timelineWorks) {
      final name = '${w['work'] ?? ''}'.trim();
      if (name.isEmpty || name == answer) continue;
      // 年代待考的著作不当选项：用户无从判断，只会变成运气题。
      if ('${w['precision'] ?? 'unknown'}' == 'unknown') continue;
      candidates.add(name);
    }
    if (candidates.isEmpty) return null;

    List<String> sameEra() => [
          for (final w in OfflineContent.timelineWorks)
            if ('${w['work'] ?? ''}'.trim() != answer &&
                '${w['precision'] ?? 'unknown'}' != 'unknown' &&
                '${w['era_id'] ?? ''}' == era &&
                (kind.isEmpty || '${w['kind'] ?? ''}' == kind))
              '${w['work']}'.trim(),
        ];

    List<String> sameDecade() {
      final from = (answerRow['year_start'] as num?)?.toInt();
      if (from == null) return const [];
      final lo = from - (from % 10);
      return [
        for (final w in OfflineContent.timelineWorks)
          if ('${w['work'] ?? ''}'.trim() != answer &&
              '${w['precision'] ?? 'unknown'}' != 'unknown' &&
              (w['year_start'] as num?) != null &&
              ((w['year_start'] as num).toInt() ~/ 10) * 10 == lo)
            '${w['work']}'.trim(),
      ];
    }

    final picked = <String>[];
    for (final pool in [sameEra(), sameDecade(), candidates]) {
      if (picked.length >= optionCount - 1) break;
      final rest = pool.where((e) => !picked.contains(e)).toList()..shuffle(rnd);
      for (final e in rest) {
        if (picked.length >= optionCount - 1) break;
        if (e.isNotEmpty && e != answer) picked.add(e);
      }
    }
    if (picked.length < optionCount - 1) return null;
    return picked;
  }

  /// 生成一轮题目。
  ///
  /// 返回：
  /// ```
  /// {items: [{id, quote, answer, options:[...], answer_index, locator:{work,section,para}}],
  ///  total, scanned}
  /// ```
  /// 同一轮里一部著作只出一道，避免「十道题五道都是宣言」。
  static Future<Map<String, dynamic>> round({int n = roundSize, int? seed}) async {
    await OfflineContent.ensureChunks();
    final rnd = math.Random(seed ?? DateTime.now().microsecondsSinceEpoch);
    final chunks = [...OfflineContent.allChunksView]..shuffle(rnd);
    final items = <Map<String, dynamic>>[];
    final usedWorks = <String>{};
    for (final c in chunks) {
      if (items.length >= n) break;
      final work = '${c['source'] ?? ''}'.trim();
      if (work.isEmpty || usedWorks.contains(work)) continue;
      if (_row(work).isEmpty) continue; // 没有年代资料就没法出干扰项
      final quote = _pick('${c['text'] ?? ''}');
      if (quote == null) continue;
      final others = _distractors(work, rnd);
      if (others == null) continue;
      final options = [work, ...others]..shuffle(rnd);
      usedWorks.add(work);
      items.add({
        'id': '${c['id'] ?? ''}',
        'quote': quote,
        'answer': work,
        'options': options,
        'answer_index': options.indexOf(work),
        'locator': {
          'work': work,
          'section': c['source_location'] ?? '',
          'para': c['paragraph_id'] ?? '',
        },
      });
    }
    return {'items': items, 'total': items.length};
  }

  // ---------------------------------------------------------------- 成绩
  static Map<String, dynamic> stats() {
    final raw = LocalDb.settings[key];
    final m = raw is Map ? raw.cast<String, dynamic>() : const <String, dynamic>{};
    return {
      'best': (m['best'] as num?)?.toInt() ?? 0,
      'played': (m['played'] as num?)?.toInt() ?? 0,
      'correct': (m['correct'] as num?)?.toInt() ?? 0,
      'rounds': (m['rounds'] as num?)?.toInt() ?? 0,
    };
  }

  /// 记一轮成绩：`best` 只升不降，`played` 累计题数（不记零题的轮）。
  static Future<Map<String, dynamic>> submit({
    required int correct,
    required int total,
  }) async {
    final before = stats();
    if (total <= 0 || correct < 0) return before;
    final n = correct.clamp(0, total);
    final next = <String, dynamic>{
      'best': math.max(before['best'] as int, n),
      'played': (before['played'] as int) + total,
      'correct': (before['correct'] as int) + n,
      'rounds': (before['rounds'] as int) + 1,
      'last_at': DateTime.now().toIso8601String(),
    };
    await LocalDb.ensure();
    LocalDb.settings[key] = next;
    await LocalDb.flushKey('settings');
    return next;
  }
}
