// 对话证据层（D306）：把用户在一段对话里自己说的话，转成可审计的学情证据。
//
// 口径（宁缺勿造，与 D236/D264 的内容红线一致）：
//   · 概念/知识点只认「名字、别名或核心术语在用户消息里逐字出现」，
//     不做推理式贴标签；匹配到 0 个就返回空，绝不硬凑；
//   · 只分析用户自己输入的话，不分析选中原文与 AI 回答（选中原文是史料，
//     不是用户表态，与输入侧守门同口径）；
//   · 证据分四级：exposure（提到/问过，只记关注）< recognition（能复述）
//     < application（能举例/迁移）；misconception（说到常见错误话术）单独标记，
//     且只在陈述句里成立——提问、引号内引用、否定句都不算；
//   · 证据写进 `LocalDb.signals`（带 quote / dialogue_id / message_seq），
//     可回溯、可删除；单次消息不改掌握度；
//   · D309 归并：同一知识点在**至少 2 段不同对话**里都有正向复述/举例
//     （recognition/application），才把加权值写入 `mastery.basis.dialogue`，
//     上限 0.5（单靠对话最高到 familiar，权重低于测验 accuracy）。
import 'local_concepts.dart';
import 'local_db.dart';
import 'local_mastery.dart';
import 'offline_content.dart';

class LocalEvidence {
  LocalEvidence._();

  static const int maxConcepts = 6;
  static const int maxNodes = 6;
  static const int maxQuote = 120;

  static const String levelExposure = 'exposure';
  static const String levelRecognition = 'recognition';
  static const String levelApplication = 'application';
  static const String levelMisconception = 'misconception';

  /// 证据级别对应的强度。曝光只记关注，强度最低；复述/举例略高；
  /// 误解按同等强度记录但方向为负（是否扣分由验证题/后续归并决定）。
  static const Map<String, double> levelIntensity = {
    levelExposure: 0.15,
    levelRecognition: 0.35,
    levelApplication: 0.5,
    levelMisconception: 0.5,
  };

  static final RegExp _questionRe = RegExp(
      r'[?？]|吗|呢|为什么|为何|什么|怎么|怎样|如何|哪些|哪个|哪里|是否|能否|可否|'
      r'是不是|能不能|可不可以|请问|请解释|请说明');
  static final RegExp _exampleRe = RegExp(
      r'比如|例如|举个例子|举例来说|好比|就像|拿.{1,12}来说|以.{1,12}为例');
  static final RegExp _paraphraseRe = RegExp(
      r'就是|是指|意思是|换句话说|也就是说|我的理解|所谓|本质上|因为');
  static final RegExp _assertRe = RegExp(
      r'我认为|我觉得|其实就是|也就是说|我的理解|本质上是|本质是|说到底|无非是|'
      r'就是|意味着');
  static final RegExp _quoteRe = RegExp(r'[“"「『][^”"」』]{0,80}[”"」』]');
  static final RegExp _negBeforeRe =
      RegExp(r'不|非|没有|并非|不是|反对|批判|错在|区别于|不同于');
  static final RegExp _negAfterRe = RegExp(r'错误|不对|错的|不成立|是错的');

  /// 纯本地分析一条用户消息。
  ///
  /// 返回：
  ///   `concepts`: [{id, name}]（最多 6 个，长名优先）
  ///   `nodes`:    [{id, name}]（最多 6 个，按命中强度排序）
  ///   `matches`:  [{node_id, node_name, level, direction, intensity}]
  ///   `level`:    整条消息的证据级别（空串 = 没命中任何概念/知识点）
  static Map<String, dynamic> analyze(String content, {String mode = 'chat'}) {
    final raw = content.trim();
    if (raw.isEmpty ||
        (OfflineContent.allNodes.isEmpty && !LocalConcepts.available)) {
      return const {
        'concepts': <Map<String, dynamic>>[],
        'nodes': <Map<String, dynamic>>[],
        'matches': <Map<String, dynamic>>[],
        'level': '',
      };
    }

    // 概念命中：复用概念图谱的「名称或别名逐字出现」，宁少勿滥。
    final concepts = <Map<String, dynamic>>[];
    if (LocalConcepts.available) {
      final hits = LocalConcepts.conceptsInText(raw, limit: maxConcepts);
      for (final h in hits) {
        final id = '${h['id'] ?? ''}';
        final name = '${h['name'] ?? ''}';
        if (id.isEmpty || name.isEmpty) continue;
        concepts.add({'id': id, 'name': name});
        if (concepts.length >= maxConcepts) break;
      }
    }

    // 知识点命中：节点名，或节点术语（`node_terms`）达到匹配强度。
    final stripped = raw.replaceAll(_quoteRe, ' ');
    final nodes = _matchNodes(raw, stripped);

    if (nodes.isEmpty && concepts.isEmpty) {
      return const {
        'concepts': <Map<String, dynamic>>[],
        'nodes': <Map<String, dynamic>>[],
        'matches': <Map<String, dynamic>>[],
        'level': '',
      };
    }

    final isQuestion = mode == 'dig' || _questionRe.hasMatch(raw);
    final hasMcNode =
        nodes.any((n) => (n['misconceptions'] as List).isNotEmpty);
    String level;
    if (!isQuestion && hasMcNode && _assertRe.hasMatch(stripped)) {
      level = levelMisconception;
    } else if (_exampleRe.hasMatch(raw)) {
      level = levelApplication;
    } else if (_paraphraseRe.hasMatch(stripped) && _hasParaphraseNode(nodes)) {
      level = levelRecognition;
    } else {
      level = levelExposure;
    }

    final matches = <Map<String, dynamic>>[];
    for (final n in nodes) {
      var nodeLevel = level;
      var direction = 'neutral';
      if (level == levelMisconception) {
        final hasMc = (n['misconceptions'] as List).isNotEmpty;
        nodeLevel = hasMc ? levelMisconception : levelExposure;
        direction = hasMc ? 'negative' : 'neutral';
      } else if (level == levelRecognition || level == levelApplication) {
        direction = 'positive';
      }
      matches.add({
        'node_id': '${n['id']}',
        'node_name': '${n['name']}',
        'level': nodeLevel,
        'direction': direction,
        'intensity': levelIntensity[nodeLevel] ?? levelIntensity[levelExposure],
      });
    }

    return {
      'concepts': concepts,
      'nodes': [
        for (final n in nodes) {'id': n['id'], 'name': n['name']},
      ],
      'matches': matches,
      'level': level,
    };
  }

  /// 把一次分析结果写进 `LocalDb.signals`（一个命中节点一条）。
  /// 返回实际写入条数。调用方负责 `LocalDb.flushKey('signals')`。
  static int recordFromAnalysis(
    Map<String, dynamic> analysis, {
    required String dialogueId,
    required int messageSeq,
    required String content,
    String createdAt = '',
  }) {
    final matches = (analysis['matches'] as List?) ?? const [];
    if (matches.isEmpty) return 0;
    final at = createdAt.isNotEmpty ? createdAt : nowIso();
    final quote = _quoteOf(content);
    var n = 0;
    for (final m in matches) {
      if (m is! Map) continue;
      final nodeId = '${m['node_id'] ?? ''}';
      if (nodeId.isEmpty) continue;
      LocalDb.signals.add({
        'node_id': nodeId,
        'node_name': '${m['node_name'] ?? ''}',
        'signal_type': 'dialogue',
        'level': '${m['level'] ?? levelExposure}',
        'intensity': (m['intensity'] as num?)?.toDouble() ??
            levelIntensity[levelExposure],
        'direction': '${m['direction'] ?? 'neutral'}',
        'source': 'dialogue',
        'dialogue_id': dialogueId,
        'message_seq': messageSeq,
        'quote': quote,
        'created_at': at,
      });
      n++;
    }
    return n;
  }

  /// D309：把 signals 里的正向对话证据归并进 `mastery.basis.dialogue`。
  ///
  /// 规则：只看 `source == 'dialogue'` 且 `direction == 'positive'`、
  /// `level ∈ {recognition, application}` 的记录；按 `dialogue_id` 去重，
  /// **至少 2 段不同对话**才升级（同一段里反复说不算），曝光/误解不计分。
  /// 只升不降：已有更高的 dialogue 权重（例如其它来源）保持不变。
  /// 返回本次更新的节点数。
  static int mergeIntoMastery(String routeId, {int minDialogues = 2}) {
    final byNode = <String, List<Map>>{};
    for (final raw in LocalDb.signals) {
      if (raw is! Map) continue;
      if ('${raw['source'] ?? ''}' != 'dialogue') continue;
      if ('${raw['direction'] ?? ''}' != 'positive') continue;
      final lvl = '${raw['level'] ?? ''}';
      if (lvl != levelRecognition && lvl != levelApplication) continue;
      final nid = '${raw['node_id'] ?? ''}';
      if (nid.isEmpty) continue;
      byNode.putIfAbsent(nid, () => []).add(raw);
    }
    var changed = 0;
    byNode.forEach((nid, list) {
      final dialogues = <String>{
        for (final s in list) '${s['dialogue_id'] ?? ''}',
      }..remove('');
      if (dialogues.length < minDialogues) return;
      var sum = 0.0;
      for (final s in list) {
        sum += dnum(s['intensity'], levelIntensity[levelExposure]!);
      }
      final avg = sum / list.length;
      final value = round4(
          (0.12 * dialogues.length + 0.35 * avg).clamp(0.0, 0.5));
      final (normRoute, canon) = normalizeNodeScope(routeId, nid);
      final rec = LocalMastery.record(normRoute, canon);
      final basis =
          (rec['basis'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
      if (value <= dnum(basis['dialogue']) + 1e-9) return;
      basis['dialogue'] = value;
      if (basis['stability'] == null) {
        basis['stability'] = LocalMastery.stabilitySeed(LocalMastery.computeScore(basis));
      }
      final score = LocalMastery.computeScore(basis);
      rec['basis'] = basis;
      rec['score'] = score;
      rec['level'] = LocalMastery.levelFromScore(score, basis);
      rec['updated_at'] = nowIso();
      final flags = (rec['source_flags'] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{};
      flags['dialogue'] = true;
      rec['source_flags'] = flags;
      rec['node_id'] = canon;
      LocalDb.putMastery(normRoute, canon, rec);
      changed++;
    });
    if (changed > 0) {
      // 调用方多在同步落库路径；内存已更新，持久化异步完成即可。
      LocalDb.flushKey('mastery');
    }
    return changed;
  }

  // ------------------------------------------------------------ 内部实现

  static List<Map<String, dynamic>> _matchNodes(String raw, String stripped) {
    final out = <Map<String, dynamic>>[];
    for (final n in OfflineContent.allNodes) {
      final id = '${n['id'] ?? ''}';
      final name = '${n['name'] ?? ''}'.trim();
      if (id.isEmpty || name.isEmpty) continue;
      final kw = OfflineContent.nodeTerms(id);
      final terms = [
        for (final t in (kw['terms'] as List?) ?? const [])
          if ('$t'.trim().length >= 2) '$t'.trim(),
      ];
      final nameHit = name.length >= 2 && raw.contains(name);
      final hitTerms = <String>[];
      for (final term in terms) {
        if (raw.contains(term) && !hitTerms.contains(term)) hitTerms.add(term);
      }
      var score = nameHit ? 3.0 : 0.0;
      for (final term in hitTerms) {
        score += term.length >= 4 ? 2.0 : (term.length == 3 ? 1.5 : 1.0);
      }
      // 单个 2–3 字术语不足以确定在讲这个知识点（泛词太多），
      // 必须有节点名命中、长术语（>=4 字）或至少两个术语同现。
      final strong = nameHit ||
          hitTerms.any((t) => t.length >= 4) ||
          hitTerms.length >= 2;
      if (!strong) continue;

      final mcs = <String>[];
      for (final mc in (kw['misconceptions'] as List?) ?? const []) {
        final p = '$mc'.trim();
        if (p.length < 2) continue;
        final idx = stripped.indexOf(p);
        if (idx < 0) continue;
        // 否定/纠错语境里提到错误话术，不算用户自己的误解。
        final pre = stripped.substring(idx - 4 < 0 ? 0 : idx - 4, idx);
        final after = stripped.substring(
            idx + p.length,
            (idx + p.length + 6).clamp(0, stripped.length));
        if (_negBeforeRe.hasMatch(pre) || _negAfterRe.hasMatch(after)) continue;
        mcs.add(p);
      }
      out.add({
        'id': id,
        'name': name,
        'score': score,
        'name_hit': nameHit,
        'hits': hitTerms,
        'misconceptions': mcs,
      });
    }
    out.sort((a, b) {
      final c = dnum(b['score']).compareTo(dnum(a['score']));
      return c != 0 ? c : '${a['id']}'.compareTo('${b['id']}');
    });
    return out.length <= maxNodes ? out : out.sublist(0, maxNodes);
  }

  static bool _hasParaphraseNode(List<Map<String, dynamic>> nodes) {
    for (final n in nodes) {
      if (n['name_hit'] == true) return true;
      if (((n['hits'] as List?) ?? const []).length >= 2) return true;
    }
    return false;
  }

  static String _quoteOf(String content) {
    final t = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length <= maxQuote) return t;
    return '${t.substring(0, maxQuote)}…';
  }
}
