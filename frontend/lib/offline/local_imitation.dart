// 「学着怎么说」——真实论证句式的仿写练习（A3 / D259）。
//
// 定位：**结构练习，不评思想深度**。这里不打总分、不冒充阅卷，
// 只回答三件事：句子写够了吗、句式的两个标记按顺序用上了吗、
// 有没有把概念真的写进句子里。
//
// 红线：
//   · 例句只能来自 `imitation_patterns.json`（导出时逐句带真实 `chunk_id`），
//     界面必须能点回原文，不自己编一句「范文」；
//   · 不做义项/思想史判断，也不说「这就是某人的写法」；
//   · 提交记录复用 `LocalDb.writingSubmissions`（加 `kind: 'imitate'`），
//     不新开存储键。
import 'local_concepts.dart';
import 'local_db.dart';
import 'offline_content.dart';

class LocalImitation {
  LocalImitation._();

  /// 至少写到这么多字才给反馈（不到就只说「再写几句」，不硬打分）。
  static const int minChars = 30;

  /// 一句话里最多认几个概念（够判断「说到概念」即可）。
  static const int maxConcepts = 5;

  static Future<void> ensure() async {
    await OfflineContent.ensureImitation();
    await LocalDb.ensure();
  }

  static bool get available => OfflineContent.imitationAvailable;

  static List<Map<String, dynamic>> get patterns =>
      OfflineContent.imitationPatterns;

  static Map<String, dynamic>? patternById(String id) =>
      OfflineContent.imitationPattern(id);

  static List<String> _skeleton(Map<String, dynamic> pat) => [
        for (final m in (pat['skeleton'] as List? ?? const [])) '$m',
      ];

  /// 按顺序找标记（「不是……而是……」不能把「而是」放在前面就算）。
  static bool skeletonHit(Map<String, dynamic> pat, String body) {
    var pos = 0;
    for (final m in _skeleton(pat)) {
      if (m.isEmpty) continue;
      final i = body.indexOf(m, pos);
      if (i < 0) return false;
      pos = i + m.length;
    }
    return true;
  }

  /// 句子里出现过的概念名或别名（来自概念图谱，不靠字面猜）。
  static List<String> conceptsIn(String body) {
    final out = <String>[];
    for (final c in OfflineContent.graphConcepts) {
      final name = '${c['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final hit = body.contains(name) ||
          LocalConcepts.aliasesOf(name).any(body.contains);
      if (hit && !out.contains(name)) out.add(name);
      if (out.length >= maxConcepts) break;
    }
    return out;
  }

  /// 逐项反馈（三项全过 = 结构对齐；不合成一个「总分」冒充水平）。
  static Map<String, dynamic> grade(Map<String, dynamic> pat, String text) {
    final body = text.trim();
    final chars = body.length;
    final marks = _skeleton(pat);
    final hit = skeletonHit(pat, body);
    final concepts = conceptsIn(body);
    final missing = <String>[
      for (final m in marks)
        if (!body.contains(m)) m,
    ];
    final checks = <Map<String, dynamic>>[
      {
        'label': '写够一段话',
        'ok': chars >= minChars,
        'detail': chars >= minChars
            ? '$chars 字'
            : '还差 ${minChars - chars} 字（至少 $minChars 字）',
      },
      {
        'label': '句式用上',
        'ok': hit,
        'detail': hit
            ? '${marks.join('……')} 按顺序都用上了'
            : missing.isEmpty
                ? '标记的顺序反了：${marks.join(' / ')}'
                : '少了「${missing.join('」「')}」',
      },
      {
        'label': '说到了概念',
        'ok': concepts.isNotEmpty,
        'detail': concepts.isEmpty
            ? '整句没有出现任何概念名，读的人不知道你在说哪件事'
            : '用到了：${concepts.join('、')}',
      },
    ];
    final passed = checks.where((c) => c['ok'] == true).length;
    return {
      'chars': chars,
      'skeleton_hit': hit,
      'concepts': concepts,
      'checks': checks,
      'passed': passed,
      // 只表示「三项里过了几项」，界面须照原话写「结构对齐 3/3」，
      // **不许**换算成百分制分数。
      'aligned': passed == checks.length,
    };
  }

  /// 存一条仿写记录：与写作训练的提交同一条存储，`kind` 区分。
  static Future<Map<String, dynamic>> submit(String patternId, String text) async {
    await ensure();
    final pat = patternById(patternId);
    if (pat == null) {
      return {'error': 'pattern_not_found', 'detail': '未找到这个句式'};
    }
    final body = text.trim();
    if (body.length < minChars) {
      return {'error': 'too_short', 'detail': '至少写到 $minChars 字再提交'};
    }
    final result = grade(pat, body);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final n = [
      for (final s in LocalDb.writingSubmissions)
        if (s is Map && '${s['kind'] ?? ''}' == 'imitate' && '${s['pattern_id']}' == patternId)
          s,
    ].length;
    final submission = <String, dynamic>{
      'id': 'imi_${ts}_$patternId',
      'kind': 'imitate',
      'pattern_id': patternId,
      'prompt_id': patternId,
      'text': body,
      'version': n + 1,
      'created_at': ts,
      'chars': body.length,
      ...result,
    };
    LocalDb.writingSubmissions.add(submission);
    await LocalDb.flushKey('writingSubmissions');
    return {'submission': submission, 'pattern': pat};
  }

  static List<Map<String, dynamic>> history(String patternId) => [
        for (final s in LocalDb.writingSubmissions)
          if (s is Map &&
              '${s['kind'] ?? ''}' == 'imitate' &&
              '${s['pattern_id']}' == patternId)
            s.cast<String, dynamic>(),
      ]..sort(
          (a, b) => ((a['created_at'] as num?)?.toInt() ?? 0)
              .compareTo((b['created_at'] as num?)?.toInt() ?? 0),
        );

  static Map<String, dynamic> stats() {
    var total = 0;
    var aligned = 0;
    final byPattern = <String, int>{};
    for (final s in LocalDb.writingSubmissions) {
      if (s is! Map) continue;
      if ('${s['kind'] ?? ''}' != 'imitate') continue;
      total += 1;
      if (s['aligned'] == true) aligned += 1;
      final pid = '${s['pattern_id'] ?? ''}';
      if (pid.isNotEmpty) byPattern[pid] = (byPattern[pid] ?? 0) + 1;
    }
    return {
      'patterns': patterns.length,
      'submissions': total,
      'aligned': aligned,
      'by_pattern': byPattern,
    };
  }
}
