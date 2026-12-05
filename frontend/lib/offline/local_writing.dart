// 单机版写作训练（spec 002 US6）
//
// **只编排，不重写评分**（SC-14）：三维度分（结构 0.4 / 概念运用 0.4 / 立场 0.2）
// 直接复用章节测试里同一套 `LocalQuiz.gradeApplication()`，立场校验复用
// `OfflineGuard`。这样「同一段文字在写作页和在章节测试页拿到的分数一致」，
// 用户不会看到两套标准。
//
// `engine` 诚实标识：这条链路全程本机规则，没有大模型参与，所以恒为 `local`，
// 界面必须写「本机引擎批改」（SC-16），不能让人以为有云端老师在看。
import 'local_db.dart';
import 'local_guard.dart';
import 'local_quiz.dart';
import 'offline_content.dart';

class LocalWriting {
  LocalWriting._();

  static const Map<String, double> dimensionWeights = {
    'structure': 0.4,
    'concept_use': 0.4,
    'stance': 0.2,
  };

  static const Map<String, String> dimensionLabels = {
    'structure': '论证结构',
    'concept_use': '概念运用',
    'stance': '立场准确',
  };

  /// 低于这个字数不批改（只说「再写几句」，不给一个假分数）。
  static const int minCharsHard = 60;

  static Future<void> ensure() async {
    await OfflineContent.ensureWritingPrompts();
    await LocalDb.ensure();
  }

  static bool get available => OfflineContent.writingAvailable;

  static List<Map<String, dynamic>> get prompts =>
      OfflineContent.writingPrompts;

  static Map<String, dynamic>? promptById(String id) =>
      OfflineContent.writingPrompt(id);

  static Map<String, dynamic> promptsPayload() => {
    'items': prompts,
    'total': prompts.length,
    'dimension_weights': dimensionWeights,
    'dimension_labels': dimensionLabels,
  };

  // ---------------------------------------------------------------- 评分
  static List<String> _nodeTerms(Map<String, dynamic> prompt) {
    final out = <String>[];
    for (final nid in (prompt['node_ids'] as List? ?? const [])) {
      out.addAll(LocalQuiz.termsFor('$nid'));
    }
    return out;
  }

  /// 核心术语来源：知识点术语 ∪ 题目关键术语（去重保序）。
  ///
  /// `LocalQuiz.termsFor()` 只认概念词典登记过的术语，而写作题库里有几个节点
  /// （国家、两类矛盾）词典没登记 —— 那样用户写对了也拿 0 分。这里只**扩术语
  /// 来源**，命中比例公式（min(1, 命中数 / min(3, 术语数))）不动。
  static List<String> conceptTerms(Map<String, dynamic> prompt) {
    final out = <String>[];
    for (final t in [
      ..._nodeTerms(prompt),
      for (final t in (prompt['key_terms'] as List? ?? const [])) '$t',
    ]) {
      final s = t.trim();
      if (s.isNotEmpty && !out.contains(s)) out.add(s);
    }
    return out;
  }

  static List<String> _misconceptions(Map<String, dynamic> prompt) {
    final out = <String>[];
    for (final nid in (prompt['node_ids'] as List? ?? const [])) {
      for (final m in LocalQuiz.misconceptionsFor('$nid')) {
        if (!out.contains(m)) out.add(m);
      }
    }
    return out;
  }

  static Map<String, dynamic> _pseudoQuiz(Map<String, dynamic> prompt) {
    final ids = (prompt['node_ids'] as List? ?? const []);
    return {
      'id': 'writing_${prompt['id']}',
      'node_id': ids.isEmpty ? '' : '${ids.first}',
      'type': 'subjective',
      'stem': '${prompt['title'] ?? ''}',
      'exempt_marked': false,
      'misconceptions': _misconceptions(prompt),
    };
  }

  /// 参考要点对照：要点切成 6 字片段，命中 ≥2 片即算「已涉及」。
  /// 粗糙但可解释，只用来提示「哪条还没谈到」，**不参与分数**。
  static List<Map<String, dynamic>> referenceMatch(
    Map<String, dynamic> prompt,
    String text,
  ) {
    final out = <Map<String, dynamic>>[];
    for (final p0 in (prompt['reference_points'] as List? ?? const [])) {
      final point = '$p0';
      final grams = <String>[];
      for (var i = 0; i + 6 <= point.length; i++) {
        grams.add(point.substring(i, i + 6));
      }
      if (grams.isEmpty && point.isNotEmpty) grams.add(point);
      final hits = grams.where((g) => text.contains(g)).length;
      out.add({'point': point, 'hit': hits >= 2});
    }
    return out;
  }

  static Map<String, dynamic> grade(Map<String, dynamic> prompt, String text) {
    final body = text.trim();
    final quiz = _pseudoQuiz(prompt);
    final graded = LocalQuiz.gradeApplication(quiz, body);
    final terms = conceptTerms(prompt);
    var conceptUse = (graded['concept_use'] as num?)?.toDouble() ?? 0.0;
    var matched = <String>[
      for (final t in (graded['matched_terms'] as List? ?? const [])) '$t',
    ];
    if (terms.isNotEmpty) {
      final hit = [
        for (final t in terms)
          if (body.contains(t)) t,
      ];
      conceptUse = (hit.length / (3 < terms.length ? 3 : terms.length)).clamp(
        0,
        1,
      );
      matched = hit;
    }
    final guard = OfflineGuard.check(body);
    final issues = <String>[];
    if (guard.blocked) {
      issues.add(guard.reason.isEmpty ? '立场偏离：表述与正统口径不一致' : guard.reason);
    }
    for (final note in guard.notes) {
      final t = (note['term'] ?? '').trim();
      if (t.isNotEmpty) issues.add('立场待核：「$t」的用法请确认语境');
    }
    final passed = !guard.blocked && issues.isEmpty;
    final scores = <String, dynamic>{};
    final suggestions = [
      for (final s in (graded['suggestions'] as List? ?? const [])) '$s',
    ];
    for (final entry in dimensionWeights.entries) {
      final double val = entry.key == 'concept_use'
          ? conceptUse
          : ((graded[entry.key] as num?)?.toDouble() ?? 0.0);
      scores[entry.key] = {
        'score': val,
        'max': 1.0,
        'weight': entry.value,
        'comment': val < 0.7 && suggestions.isNotEmpty ? suggestions.first : '',
      };
    }
    var total = 0.0;
    for (final entry in dimensionWeights.entries) {
      total += (scores[entry.key]['score'] as double) * entry.value;
    }
    return {
      'scores': scores,
      'total': total,
      'stance': {
        'passed': passed,
        'issues': issues,
        'guidance': passed
            ? ''
            : '存在立场或术语问题：请用正统术语重述你的论证，若在辨析错误说法，'
                  '请明确标注那是批判对象。',
      },
      'suggestions': suggestions,
      'matched_terms': matched,
      'reference_match': referenceMatch(prompt, body),
      'engine': 'local',
    };
  }

  // ---------------------------------------------------------------- 草稿
  static Map<String, dynamic> draft(String promptId) {
    final v = LocalDb.writingDrafts[promptId];
    if (v is! Map) {
      return {'prompt_id': promptId, 'text': '', 'updated_at': 0};
    }
    return {
      'prompt_id': promptId,
      'text': '${v['content'] ?? ''}',
      'updated_at': (v['saved_at'] as num?)?.toInt() ?? 0,
    };
  }

  static Future<Map<String, dynamic>> saveDraft(
    String promptId,
    String text,
  ) async {
    await ensure();
    if (promptById(promptId) == null) {
      return {'error': 'prompt_not_found', 'detail': '未找到该题目'};
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    LocalDb.writingDrafts[promptId] = {
      'prompt_id': promptId,
      'content': text,
      'saved_at': ts,
      'char_count': text.trim().length,
    };
    await LocalDb.flushKey('writingDrafts');
    return {'ok': true, 'prompt_id': promptId, 'updated_at': ts};
  }

  // ---------------------------------------------------------------- 提交
  static Future<Map<String, dynamic>> submit(
    String promptId,
    String text,
  ) async {
    await ensure();
    final prompt = promptById(promptId);
    if (prompt == null) {
      return {'error': 'prompt_not_found', 'detail': '未找到该题目'};
    }
    final body = text.trim();
    if (body.length < minCharsHard) {
      return {'error': 'too_short', 'detail': '至少写到 $minCharsHard 字再提交批改'};
    }
    final result = grade(prompt, body);
    final version = submissionsOf(promptId).length + 1;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final submission = <String, dynamic>{
      'id': '${ts}_${promptId}_v$version',
      'prompt_id': promptId,
      'text': body,
      'version': version,
      'created_at': ts,
      'chars': body.length,
      ...result,
    };
    LocalDb.writingSubmissions.add(submission);
    await LocalDb.flushKey('writingSubmissions');
    return {'submission': submission, 'prompt': prompt};
  }

  static List<Map<String, dynamic>> submissionsOf(String promptId) =>
      [
        for (final s in LocalDb.writingSubmissions)
          if (s is Map && '${s['prompt_id']}' == promptId)
            s.cast<String, dynamic>(),
      ]..sort(
        (a, b) => ((a['created_at'] as num?)?.toInt() ?? 0).compareTo(
          (b['created_at'] as num?)?.toInt() ?? 0,
        ),
      );

  static Map<String, dynamic> history(String promptId) {
    final rows = submissionsOf(promptId);
    return {'prompt_id': promptId, 'items': rows, 'total': rows.length};
  }

  static Map<String, dynamic> stats() {
    final subs = [
      for (final s in LocalDb.writingSubmissions)
        if (s is Map) s.cast<String, dynamic>(),
    ];
    final byPrompt = <String, int>{};
    for (final s in subs) {
      final pid = '${s['prompt_id'] ?? ''}';
      if (pid.isEmpty) continue;
      byPrompt[pid] = (byPrompt[pid] ?? 0) + 1;
    }
    final sum = subs.fold<double>(
      0,
      (acc, s) => acc + ((s['total'] as num?)?.toDouble() ?? 0),
    );
    return {
      'prompts': prompts.length,
      'submissions': subs.length,
      'by_prompt': byPrompt,
      'avg_total': subs.isEmpty ? 0.0 : sum / subs.length,
    };
  }

  /// 评分卡：术语与常见误用直接取离线知识资产（与章节测试同一份）。
  static Map<String, dynamic> rubricFor(String promptId) {
    final prompt = promptById(promptId);
    if (prompt == null) {
      return {'error': 'prompt_not_found', 'detail': '未找到该题目'};
    }
    final ids = [
      for (final n in (prompt['node_ids'] as List? ?? const [])) '$n',
    ];
    final first = ids.isEmpty ? '' : ids.first;
    final nodeTerms = first.isEmpty ? <String>[] : LocalQuiz.termsFor(first);
    final keyTerms = [
      for (final t in (prompt['key_terms'] as List? ?? const [])) '$t',
    ];
    return {
      'prompt_id': promptId,
      // 节点术语查不到时（术语词典没登记该节点）退回题目自带的关键术语，
      // 别让提示区空着
      'terms': nodeTerms.isEmpty ? keyTerms : nodeTerms,
      'misconceptions': first.isEmpty
          ? <String>[]
          : LocalQuiz.misconceptionsFor(first),
      'terms_by_node': {for (final nid in ids) nid: LocalQuiz.termsFor(nid)},
      'key_terms': keyTerms,
    };
  }
}
