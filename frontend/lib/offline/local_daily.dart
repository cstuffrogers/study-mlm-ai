// 每日一题 / 每日一句（A3）
//
// 为什么要有：单机版的知识都在库里，但「今天学点什么」得用户自己翻。
// 这一屏每天给一条原文、一道题——**同一天重开还是同一条**（按日期定种子），
// 第二天自动换，不会一刷新就换一条（那样等于随机，起不到「今天就读这句」的作用）。
//
// 两条红线：
//   · 「每日一句」只能从真实分片里截取（截不到就换下一个概念，绝不编造句子）；
//   · 「每日一题」只用理解型/判断题（跳过主观题与 `trial_only` 的试用题），
//     且**不计入学情**——它是「随手看一眼」，不是一次章节测验。
import 'local_concepts.dart';
import 'local_quiz.dart';
import 'offline_content.dart';

class LocalDaily {
  LocalDaily._();

  static const int maxQuote = LocalConcepts.maxQuote;

  /// 只在「同一份数据 + 同一天」下稳定的种子（FNV-1a 32 位）。
  ///
  /// 不用 `Random(seed)` 直接取下标：Dart 的 `Random` 实现随 SDK 版本变化，
  /// 跨版本会挑出不同的条目；这里用固定算术，任何设备算出的下标都一样。
  static int seedOf(String key) {
    var h = 0x811C9DC5;
    for (final c in key.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String dayKey(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  /// 今天的「一句话原文」+「一道题」。
  ///
  /// 返回：
  /// ```
  /// {
  ///   date,
  ///   quote: {concept, concept_id, category, camp, quote, work, locator:{...},
  ///           chunk_id, term} | null,
  ///   item:  {id, stem, options, section_id, section_title, node_name, type} | null,
  /// }
  /// ```
  /// 任一为空表示「本机数据里今天没有可给的」，界面说明而不是塞占位。
  static Future<Map<String, dynamic>> today({
    String routeId = 'route_A',
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final date = dayKey(at);
    final seed = seedOf('daily|$date');
    await LocalConcepts.ensure();

    final quote = await _pickQuote(seed, date);
    final item = await _pickItem(routeId, seed);
    return {'date': date, 'quote': quote, 'item': item};
  }

  /// 每日一句：从概念清单里按种子挑一个，再取它的**真实出处**（D236 口径）。
  /// 该概念没有可用的原文句子就顺延下一个（最多找 5 个），都不行就返回 null。
  static Future<Map<String, dynamic>?> _pickQuote(int seed, String date) async {
    final concepts = OfflineContent.graphConcepts;
    if (concepts.isEmpty) return null;
    final offset = seed % concepts.length;
    for (var i = 0; i < 5 && i < concepts.length; i++) {
      final c = concepts[(offset + i) % concepts.length];
      final name = '${c['name'] ?? ''}';
      if (name.isEmpty) continue;
      final detail = await LocalConcepts.detail(name);
      if (detail == null) continue;
      final sources = (detail['sources'] as List? ?? const []);
      for (final s in sources) {
        if (s is! Map) continue;
        final quote = '${s['quote'] ?? ''}'.trim();
        if (quote.isEmpty) continue;
        final locator =
            (s['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
        return {
          'concept': name,
          'concept_id': c['id'],
          'category': c['category'] ?? '',
          'camp': c['camp'] ?? 'primary',
          'quote': quote,
          'chunk_id': s['chunk_id'] ?? '',
          'work': locator['work'] ?? '',
          'locator': locator,
          'term': name,
          'date': date,
        };
      }
    }
    return null;
  }

  /// 每日一题：本路线所有章节里挑一道理解型题（跳过主观题与试用题）。
  ///
  /// 只在**题库里有的题**里挑：题目池按 (章节 id, 题 id) 排好序再取模，
  /// 不依赖 Map 的遍历顺序（不同 Dart 版本的 Map 顺序不稳定）。
  static Future<Map<String, dynamic>?> _pickItem(
      String routeId, int seed) async {
    await OfflineContent.ensureQuiz();
    final sections = OfflineContent.sectionsOf(routeId);
    final pool = <Map<String, dynamic>>[];
    for (final s in sections) {
      final sid = '${s['id'] ?? ''}';
      if (sid.isEmpty) continue;
      for (final it in OfflineContent.quizItems(sid)) {
        if (it['subjective'] == true) continue;
        if (it['trial_only'] == true) continue;
        final opts = (it['options'] as List?) ?? const [];
        if (opts.length < 2) continue;
        pool.add({...it, '_section_id': sid, '_section_title': '${s['title'] ?? ''}'});
      }
    }
    if (pool.isEmpty) return null;
    pool.sort((a, b) {
      final c = '${a['_section_id']}'.compareTo('${b['_section_id']}');
      return c != 0 ? c : '${a['id']}'.compareTo('${b['id']}');
    });
    final pick = pool[seed % pool.length];
    final pub = LocalQuiz.publicItem(pick);
    final node = OfflineContent.node('${pick['node_id'] ?? ''}');
    return {
      ...pub,
      'section_id': pick['_section_id'],
      'section_title': pick['_section_title'],
      'node_name': '${node?['name'] ?? ''}',
    };
  }

  /// 揭晓答案用的正文（题面 + 正解 + 解析）。`answer` 不在公开题面里，
  /// 点击「看答案」时再按题 id 取回，避免把它提前塞进界面状态。
  static Map<String, dynamic> reveal(String itemId) {
    final q = OfflineContent.quiz(itemId);
    if (q == null) return const {};
    final answer = '${q['answer'] ?? ''}'.trim();
    final options = (q['options'] as List?) ?? const [];
    String answerText = answer;
    if (answer.length <= 2) {
      final idx = answer.isEmpty ? -1 : answer.codeUnitAt(0) - 65;
      if (idx >= 0 && idx < options.length) answerText = '${options[idx]}';
    }
    return {
      'id': itemId,
      'answer': answer,
      'answer_text': answerText,
      'explanation': '${q['explanation'] ?? ''}',
      'source_chunk_id': '${q['source_chunk_id'] ?? ''}',
    };
  }
}
