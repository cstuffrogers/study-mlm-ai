// 测验（单机版）：对应 backend/services/quiz_service.py
// 语义一致点：只出带 source_chunk_id 的题（正统性门禁）；只有 official 题
// （authority_status == reviewed 且非 trial_only）计入正式掌握度；
// 主观题/应用题走三维 rubric 给建议不代写。
import 'dart:math' as math;

import '../offline/local_api_exception.dart';
import '../offline/local_guard.dart';
import '../offline/offline_content.dart';
import 'local_db.dart';
import 'local_insight.dart';
import 'local_mastery.dart';
import 'local_root_cause.dart';

class LocalQuiz {
  LocalQuiz._();

  static Map<String, dynamic> publicItem(Map<String, dynamic> it) => {
        'id': it['id'],
        'node_id': it['node_id'],
        'type': it['type'],
        'stem': it['stem'],
        'options': it['options'] ?? const [],
        'difficulty': it['difficulty'] ?? 0.5,
        'subjective': it['subjective'] ?? false,
        'application': it['application'] ?? (it['type'] == 'application'),
        'source_chunk_id': it['source_chunk_id'] ?? '',
        'authority_status': it['authority_status'] ?? 'reviewed',
        'exempt_marked': it['exempt_marked'] ?? false,
        'trial_only': it['trial_only'] ?? false,
      };

  /// 错因内部编码 → 面向学习者的说法。
  static const Map<String, String> errorCategoryLabels = {
    'real_unknown': '真不会',
    'concept_layer_confusion': '概念层级混淆',
    'stance_deviation': '立场偏移',
    'careless': '粗心',
    'concept_application': '概念运用不准',
    'term_misuse': '术语使用不当',
  };

  static String errorLabel(String code) =>
      errorCategoryLabels[code.trim()] ?? code.trim();

  /// 错因诊断句：除了标签，还要告诉学习者「错在哪、怎么改」。
  static String errorAdvice(
      Map<String, dynamic> quiz, String errCat, String chosenText) {
    switch (errCat) {
      case 'stance_deviation':
        return '所选说法偏离经典立场（含非正统话语），作答时请使用正统术语与原著原意。';
      case 'concept_layer_confusion':
        return '本题考概念辨析，把不同层次或相邻概念混在了一起；先分清概念的定义边界，再判断哪一句符合原著。';
      case 'concept_application':
        return '原理本身说得过去，但扣错了现实对象或条件；先把材料里的关键条件与原理的适用范围对齐。';
      case 'term_misuse':
        return '术语用得不准：用词偏离经典表述，建议改用原著术语重述一遍论证。';
      case 'real_unknown':
        return '这一知识点还没有真正掌握：对照下方解析回看原句，再用自己的话复述一遍原理。';
      default:
        return '';
    }
  }

  static bool isOfficial(Map<String, dynamic> it) =>
      (it['authority_status'] ?? 'reviewed') == 'reviewed' &&
      it['trial_only'] != true;

  static bool isTrialOnly(Map<String, dynamic> it) =>
      it['trial_only'] == true ||
      (it['authority_status'] ?? 'reviewed') != 'reviewed';

  // ------------------------------------------------------------ 选题（D176）
  //
  // 后端同口径： `backend/services/quiz_service._select_items`。
  // 早先按「易 / 中 / 难 / 拓展」分档出题，但题库里同知识点的各档只是同一句
  // 定义换种问法 —— 一章 3 个知识点被问成 12 道题，用户看到的全是重复。
  // 现在：一个知识点只出一道；几个变体只用于重考轮换；一套卷子里最多
  // 1 道应用题 + 1 道费曼题。
  static const String challengeApply = 'apply';
  static const String challengeFeyn = 'feyn';

  /// 拓展题种类：应用题 / 费曼自述题 / 空（客观题）
  static String challengeKind(Map<String, dynamic> it) {
    if ('${it['type'] ?? ''}' == 'application') return challengeApply;
    return it['subjective'] == true ? challengeFeyn : '';
  }

  /// 客观题内部优先出「直接考表述」的题型，其次推演，最后错误诊断
  static const Map<String, int> _typeRank = {
    'concept_discrimination': 0,
    'text_location': 0,
    'logical_deduction': 1,
    'error_diagnosis': 2,
  };

  static int typeRank(Map<String, dynamic> it) {
    if (challengeKind(it).isNotEmpty) return 9; // 客观题永远排在主观/应用题前
    return _typeRank['${it['type'] ?? ''}'] ?? 3;
  }

  /// 知识点键：同一 node_id 视为同一知识点（没有 node 时退到题号）。
  static String nodeKey(Map<String, dynamic> it) {
    final node = '${it['node_id'] ?? ''}'.trim();
    return node.isNotEmpty ? node : '${it['id'] ?? ''}'.trim();
  }

  /// 题干归一化（去所有空白）：用于「同一道题重复登记」去重。
  static String _stemKey(Map<String, dynamic> it) =>
      '${it['stem'] ?? ''}'.replaceAll(RegExp(r'\s+'), '').trim();

  /// 生成式「模板题」的题干句式：四段真实定义里挑出属于「X」的那一条（D176 保留的
  /// 唯一客观题档，见 `backend/content/expand_quiz_bank.py`）。它不该被删 —— 知识点
  /// 没有手写题时还要靠它兜底；但同一章重考会撞见同一句式，所以组内排序压到最后（D213）。
  /// 不要用 ^ 锚定：有两条是带（社会主义建设视角）前缀的同一种句式。
  static final RegExp _formulaStem = RegExp(r'关于「.+」，下列说法正确的是？$');

  /// 是否为生成式模板题（题干是「关于「X」，下列说法正确的是？」固定句式）。
  static bool isFormulaItem(Map<String, dynamic> it) =>
      _formulaStem.hasMatch('${it['stem'] ?? ''}'.trim());

  /// 一个知识点只出一道（D176）。
  ///
  /// ① 题干重复的只留一条，按 [nodeKey] 分组，每个知识点只出一道；
  /// ② 组内：手写题优先（模板题压到最后），没做过的在前（[excludeIds] = 最近两次
  ///    做过的题），客观题优先，[seed] 让同一组的变体轮换；
  /// ③ 题量 = 本章知识点数（上限 `quiz_size_max`），不再凑到 8 题。
  static List<Map<String, dynamic>> selectItems(
    List<Map<String, dynamic>> items, {
    Set<String> excludeIds = const <String>{},
    int seed = 0,
  }) {
    final maxSize = inum(OfflineContent.config['quiz_size_max'], 12);

    // ① 去重 + 按知识点分组（保持首次出现顺序）
    final groups = <String, List<Map<String, dynamic>>>{};
    final order = <String>[];
    final seenStem = <String>{};
    for (final it in items) {
      final stem = _stemKey(it);
      if (stem.isNotEmpty && !seenStem.add(stem)) continue;
      final key = nodeKey(it);
      if (!groups.containsKey(key)) {
        groups[key] = <Map<String, dynamic>>[];
        order.add(key);
      }
      groups[key]!.add(it);
    }

    final nodes = order.take(maxSize).toList();
    final rnd = math.Random(seed);

    // ② 组内排序：手写题优先 → 没做过的在前 → 客观题优先 → 题型优先；同档变体用
    // seed 轮换。「手写题优先」必须排在 exclude 之前（D213）：同一知识点既有手写题
    // 又有模板题时，宁可重做那道手写题，也不要给用户换一道「关于「X」，…」。
    final ranked = <String, List<Map<String, dynamic>>>{};
    for (final key in nodes) {
      final cands = List<Map<String, dynamic>>.from(groups[key]!)..shuffle(rnd);
      // Dart 的 sort 不稳定，带上原始下标做末级键，保证同档轮换可预测
      final entries = <({int pos, Map<String, dynamic> it})>[
        for (var i = 0; i < cands.length; i++) (pos: i, it: cands[i]),
      ];
      entries.sort((a, b) {
        final fa = isFormulaItem(a.it) ? 1 : 0;
        final fb = isFormulaItem(b.it) ? 1 : 0;
        if (fa != fb) return fa - fb;
        final ka = excludeIds.contains('${a.it['id']}') ? 1 : 0;
        final kb = excludeIds.contains('${b.it['id']}') ? 1 : 0;
        if (ka != kb) return ka - kb;
        final ra = typeRank(a.it);
        final rb = typeRank(b.it);
        if (ra != rb) return ra - rb;
        return a.pos - b.pos;
      });
      ranked[key] = [for (final e in entries) e.it];
    }

    // ③ 拓展名额：费曼自述题**每卷必出**（它是「能不能用自己的话讲清」的唯一
    // 信号）；知识点够多（≥ 6）时再配一道应用题，两者评分维度互补。
    // 写主观题费时，所以最多就这两道，不因知识点多而线性变多。
    final slots = <String>[];
    if (nodes.length >= 6) {
      slots.addAll([challengeFeyn, challengeApply]);
    } else if (nodes.length >= 2) {
      slots.add(challengeFeyn);
    }

    final picked = <String, Map<String, dynamic>>{};
    for (final kind in slots) {
      final shuffled = List<String>.from(nodes)..shuffle(rnd);
      for (final key in shuffled) {
        if (picked.containsKey(key)) continue;
        Map<String, dynamic>? cand;
        for (final it in ranked[key]!) {
          if (challengeKind(it) == kind && !excludeIds.contains('${it['id']}')) {
            cand = it;
            break;
          }
        }
        if (cand != null) {
          picked[key] = cand;
          break;
        }
      }
    }

    for (final key in nodes) {
      if (picked.containsKey(key)) continue;
      final cands = ranked[key]!;
      final objective = cands.where((it) => challengeKind(it).isEmpty).toList();
      picked[key] = (objective.isNotEmpty ? objective : cands).first;
    }

    // 客观题在前，拓展题在卷末（稳定：组内保持知识点顺序）
    final objective = <Map<String, dynamic>>[];
    final challenge = <Map<String, dynamic>>[];
    for (final key in nodes) {
      final it = picked[key]!;
      (challengeKind(it).isEmpty ? objective : challenge).add(it);
    }
    return [...objective, ...challenge];
  }

  /// 同一章最近两次做过的题号：重考时优先换一批，不再原样重复。
  static Set<String> recentItemIds(String sectionId, {int lastTests = 2}) {
    final tests = LocalDb.tests.values
        .where((t) => '${t['section_id'] ?? ''}' == sectionId)
        .toList()
      ..sort((a, b) =>
          '${b['created_at'] ?? ''}'.compareTo('${a['created_at'] ?? ''}'));
    final out = <String>{};
    for (final t in tests.take(lastTests)) {
      for (final id in (t['item_ids'] as List?) ?? const []) {
        out.add('$id');
      }
    }
    return out;
  }

  /// 出题随机种子：同一章的考次越多，种子越不同（重考换题）。
  static int seedForSection(String sectionId) {
    final n = LocalDb.tests.values
        .where((t) => '${t['section_id'] ?? ''}' == sectionId)
        .length;
    return (sectionId.hashCode ^ (0x9E3779B9 * (n + 1))) & 0x7fffffff;
  }

  static Future<Map<String, dynamic>> start(
      String sectionId, String routeId) async {
    await OfflineContent.ensureQuiz();
    await LocalDb.ensure();
    final raw = OfflineContent.quizItems(sectionId);
    // 与后端 `_public_item()` 同红线：无溯源 chunk_id 的题**拒绝出题**，
    // 不得静默过滤后照常开考（那等于悄悄放行未溯源题）。
    for (final it in raw) {
      if ('${it['source_chunk_id'] ?? ''}'.isEmpty) {
        throw LocalApiException(422,
            '题目 ${it['id']} 缺少溯源 chunk_id，拒绝出题');
      }
    }
    final items = List<Map<String, dynamic>>.from(raw);
    if (items.isEmpty) {
      // D135：无题库章在联网侧是 409（`OrthodoxyViolation` → HTTPException(409)），
      // 单机原先回 200 + 空 items，界面于是开出一张没有题的测验；对齐成抛 409。
      throw LocalApiException(
          409, '章节 $sectionId 暂无题库，降级为按段落学习 + 简化测试');
    }
    final selected = selectItems(
      items,
      excludeIds: recentItemIds(sectionId),
      seed: seedForSection(sectionId),
    );
    final testId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    LocalDb.tests[testId] = {
      'id': testId,
      'section_id': sectionId,
      'route_id': routeId,
      'item_ids': selected.map((e) => '${e['id']}').toList(),
      'status': 'open',
      'created_at': nowIso(),
    };
    await LocalDb.flushKey('tests');
    return {
      'test_id': testId,
      'section_id': sectionId,
      'items': selected.map(publicItem).toList(),
    };
  }

  /// 弱项专练（D239）：从薄弱知识点里挑出**能在同一章练**的一小组题。
  ///
  /// 为什么按章归组：一节课只考一章（`retry/start` 是章节级接口），而薄弱点往往散在
  /// 好几章里。与其给用户「薄弱点 12 个，你自己去找题」，不如先把**薄弱点最集中的
  /// 那一章**的题练掉 —— 练完再点一次，会落到下一个还有题的薄弱章节。
  ///
  /// 返回 null 表示「当前没有可练的薄弱题」（要么没有薄弱点，要么那几章没有题库），
  /// 界面据此给提示而不是塞一张空卷。
  static Future<
      ({
        String sectionId,
        String sectionTitle,
        List<String> itemIds,
        List<String> nodeNames,
        int weakTotal,
      })?> weakPracticePlan(String routeId,
      {int maxItems = 3, int scanWeak = 30}) async {
    await OfflineContent.ensureQuiz();
    await OfflineContent.ensureMeta();
    final rawWeak = ((LocalInsight.profile(routeId)['weak_points'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    if (rawWeak.isEmpty) return null;
    // D309：先沿前置闭包找根因，把它排到薄弱点最前——同一章里优先练基础缺口，
    // 而不是反复刷结果节点；选章规则（可练题最多）保持不变。
    final weakIds = [
      for (final w in rawWeak.take(scanWeak)) '${w['node_id'] ?? ''}'
    ];
    final root = LocalRootCause.diagnose(
        LocalMastery.masteryMap(routeId), weakIds,
        misconceptionIds: LocalRootCause.misconceptionNodes());
    final rootId = '${root?['node_id'] ?? ''}';
    final weak = [
      for (final w in rawWeak)
        if ('${w['node_id'] ?? ''}' == rootId) w,
      for (final w in rawWeak)
        if (rootId.isEmpty || '${w['node_id'] ?? ''}' != rootId) w,
    ];
    // 章节 -> 该章可练的 (题号, 知识点名)；按薄弱点顺序（最弱在前）依次收
    final bySection = <String, List<List<String>>>{};
    final order = <String>[];
    for (final w in weak.take(scanWeak)) {
      final secId = '${w['section_id'] ?? ''}';
      final nodeId = '${w['node_id'] ?? ''}';
      if (secId.isEmpty || nodeId.isEmpty) continue;
      final items = OfflineContent.quizItems(secId);
      String? pick;
      for (final it in items) {
        if ('${it['node_id'] ?? ''}' != nodeId) continue;
        if ('${it['id'] ?? ''}'.isEmpty) continue;
        pick = '${it['id']}';
        break;
      }
      if (pick == null) continue;
      bySection.putIfAbsent(secId, () {
        order.add(secId);
        return <List<String>>[];
      }).add([pick, '${w['name'] ?? ''}']);
    }
    if (bySection.isEmpty) return null;
    // 挑「能练的题最多」的章节；并列取最薄弱的那一章（order 里先出现的）
    String? best;
    for (final sec in order) {
      final n = bySection[sec]!.length;
      if (best == null || n > bySection[best]!.length) best = sec;
    }
    final picked = bySection[best]!.take(maxItems).toList();
    final sec = OfflineContent.sectionMeta(best!) ?? const {};
    return (
      sectionId: best,
      sectionTitle: '${sec['title'] ?? best}',
      itemIds: picked.map((e) => e[0]).toList(),
      nodeNames: picked.map((e) => e[1]).toList(),
      weakTotal: weak.length,
    );
  }

  /// 错题重练 / 同类重练（D238）：按指定题号开一张小卷，不出新题。
  ///
  /// 与 `start()` 共用同一套提交流水（`submit()`）：重练成绩照常判分、写掌握度、
  /// 记作答流水，所以错题本里再答对一次就能看到掌握度回升。
  /// 题号在本章题库里找不到的（题库更新过）直接跳过；一个都不剩才报 409，
  /// 免得界面上开出一张空的「重练」卷。
  static Future<Map<String, dynamic>> startRetry(
      String sectionId, List<String> itemIds, String routeId) async {
    await OfflineContent.ensureQuiz();
    await LocalDb.ensure();
    final byId = <String, Map<String, dynamic>>{};
    for (final it in OfflineContent.quizItems(sectionId)) {
      byId['${it['id']}'] = it;
    }
    final chosen = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final iid in itemIds) {
      final it = byId[iid];
      if (it == null || seen.contains(iid)) continue;
      if ('${it['source_chunk_id'] ?? ''}'.isEmpty) {
        throw LocalApiException(422, '题目 $iid 缺少溯源 chunk_id，拒绝出题');
      }
      seen.add(iid);
      chosen.add(it);
    }
    if (chosen.isEmpty) {
      throw LocalApiException(409, '章节 $sectionId 里找不到可重练的题目');
    }
    final testId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    LocalDb.tests[testId] = {
      'id': testId,
      'section_id': sectionId,
      'route_id': routeId,
      'item_ids': chosen.map((e) => '${e['id']}').toList(),
      'status': 'open',
      'retry': true,
      'created_at': nowIso(),
    };
    await LocalDb.flushKey('tests');
    return {
      'test_id': testId,
      'section_id': sectionId,
      'items': chosen.map(publicItem).toList(),
    };
  }

  // ------------------------------------------------------------ 摸底测
  /// 摸底测抽题上限：一章最多 3 题（同一知识点更只留 1 道，避免一章内问三遍）。
  static const int _diagCapPerSection = 3;

  /// 摸底测最低题量。
  static const int _diagMinItems = 12;

  /// 摸底测出题 —— 与后端 `quiz_service.start_diagnostic()` 同口径。
  ///
  /// 抽法（D215 修）：**先保证路线每一章都至少有 1 道题**，再按章节顺序回填第 2、3 道，
  /// 直到题量到上限 `max(12, 章节数)`。原先的「每章取前 3 题、累计截断到 12 题」
  /// 结果是 12 ÷ 3 = 只有前 4 章进得了卷子：A 线 14 章里后 10 章一道题都没有，
  /// 全答对时「建议起点」必然是第 5 章，与用户对后半条路线的真实水平无关（D215 实跑查证）。
  ///
  /// 单机版原先直接回 `items: []`，界面就成了「点进去空的」：用户看不到一道题，
  /// 只能跳过。题库（`assets/offline/quiz.json`）本来就随包发，没理由不出题。
  static Future<Map<String, dynamic>> startDiagnostic(String routeId) async {
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
    final secs = OfflineContent.sectionsOf(routeId);
    // 每章一份候选池：只要能点选项的题（应用题/主观题走三维 rubric，摸底测里点了
    // 也答不了），并按知识点去重。
    final pools = <String, List<Map<String, dynamic>>>{};
    for (final sec in secs) {
      final sid = '${sec['id'] ?? ''}';
      if (sid.isEmpty) continue;
      final seen = <String>{};
      final pool = <Map<String, dynamic>>[];
      for (final it in OfflineContent.quizItems(sid)) {
        if (((it['options'] as List?) ?? const []).length <= 1) continue;
        if (!seen.add('${it['node_id'] ?? it['id']}')) continue;
        pool.add(it);
      }
      if (pool.isNotEmpty) pools[sid] = pool;
    }
    if (pools.isEmpty) {
      // 该路线确实没有题库：与后端一样返回空，由界面提示可跳过（不伪造题）。
      return {
        'diag_id': null,
        'items': <Map<String, dynamic>>[],
        'note': '该路线题库建设中，可跳过摸底直接选起点',
      };
    }
    final cap = secs.length > _diagMinItems ? secs.length : _diagMinItems;
    final picks = <String, List<Map<String, dynamic>>>{};
    var total = 0;
    // 第 1 轮把每章都铺上一道；之后按章序回填第 2、3 道。
    for (var round = 0; round < _diagCapPerSection; round++) {
      if (total >= cap) break;
      for (final sec in secs) {
        if (total >= cap) break;
        final sid = '${sec['id'] ?? ''}';
        final pool = pools[sid];
        if (pool == null || pool.length <= round) continue;
        (picks[sid] ??= <Map<String, dynamic>>[]).add(pool[round]);
        total++;
      }
    }
    // 按章序摊平：同一章的题必须连在一起（「一章只出现一段连续区间」是门禁）。
    final picked = <Map<String, dynamic>>[];
    for (final sec in secs) {
      picked.addAll(picks['${sec['id'] ?? ''}'] ?? const []);
    }
    final ids = picked.map((e) => '${e['id']}').toList();
    return {
      'diag_id': diagIdFor(routeId, ids),
      'items': picked.map(publicItem).toList(),
    };
  }

  /// 单机版的「诊断测试记录」不落库，直接把路线与题号编进 id（同一台设备内自洽）。
  /// 分隔符用 `~`：题号只含字母数字下划线，不会撞。
  static String diagIdFor(String routeId, List<String> itemIds) =>
      'local_diag_$routeId~${itemIds.join('~')}';

  static (String, List<String>)? parseDiagId(String diagId) {
    if (!diagId.startsWith('local_diag_')) return null;
    final parts = diagId.substring('local_diag_'.length).split('~');
    if (parts.length < 2) return null;
    return (parts.first, parts.sublist(1));
  }

  /// 摸底判定 —— 与后端 `quiz_service.submit_diagnostic()` 同口径：
  /// 逐章正确率 ≥ 解锁阈值（默认 0.8）判「可跳过」，否则为「需从该章开始」；
  /// 无题数据的章视为需从该章开始；起点 = 第一张不可跳过的章；
  /// **整条路线全可跳过时不给假起点**（`recommended_start: null` + `all_cleared`），
  /// 免得界面把「全都可以跳过」说成「从第 1 章开始」。
  ///
  /// 注：`diag_id` 里编着当时抽到的题号，所以旧版（只抽前 4 章）留下的 id 提交时仍然
  /// 按当年的题算 —— 没作答数据的章照旧算「要从该章开始」，不会因为换口径而误判可跳过。
  static Future<Map<String, dynamic>> submitDiagnostic(
      String diagId, List<Map<String, dynamic>> answers) async {
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
    final parsed = parseDiagId(diagId);
    if (parsed == null) {
      throw LocalApiException(404, '诊断测试不存在或已过期: $diagId');
    }
    final (routeId, itemIds) = parsed;
    final ansById = {
      for (final a in answers) '${a['item_id'] ?? ''}': '${a['answer'] ?? ''}'
    };
    // 题面（publicItem）不下发 section_id（与后端 `_public_item()` 一致），
    // 所以按路线章节反查「题号 → 章号」。
    final itemSec = <String, String>{};
    for (final sec in OfflineContent.sectionsOf(routeId)) {
      final sid = '${sec['id'] ?? ''}';
      for (final it in OfflineContent.quizItems(sid)) {
        itemSec['${it['id']}'] = sid;
      }
    }
    final secCorrect = <String, List<int>>{};
    final nodeCorrect = <String, List<int>>{};
    for (final qid in itemIds) {
      final it = OfflineContent.quiz(qid);
      if (it == null) continue;
      final ok =
          normChoice(ansById[qid] ?? '') == normChoice('${it['answer'] ?? ''}')
              ? 1
              : 0;
      final sid = itemSec[qid] ?? '';
      if (sid.isNotEmpty) (secCorrect[sid] ??= <int>[]).add(ok);
      final nid = '${it['node_id'] ?? ''}';
      if (nid.isNotEmpty) (nodeCorrect[nid] ??= <int>[]).add(ok);
    }
    final threshold =
        double.tryParse('${OfflineContent.config['unlock_threshold'] ?? 0.8}') ??
            0.8;
    String? recommendedStart;
    final order = <String>[];
    final skippable = <String>[];
    final secs = OfflineContent.sectionsOf(routeId);
    for (final sec in secs) {
      final sid = '${sec['id'] ?? ''}';
      final vals = secCorrect[sid];
      if (vals == null) {
        recommendedStart ??= sid;
        order.add(sid);
        continue;
      }
      final avg = vals.reduce((a, b) => a + b) / vals.length;
      if (avg >= threshold) {
        skippable.add(sid);
      } else {
        recommendedStart ??= sid;
        order.add(sid);
      }
    }
    final toReinforce = <Map<String, dynamic>>[];
    nodeCorrect.forEach((nodeId, vals) {
      final avg = vals.reduce((a, b) => a + b) / vals.length;
      if (avg >= threshold) return;
      final n = OfflineContent.node(nodeId);
      toReinforce.add({
        'node_id': nodeId,
        'name': '${n?['name'] ?? nodeId}',
        'reason': '摸底正确率偏低',
      });
    });
    // 整条路线每一章都达标 → 没有「应从哪一章开始」可说，如实回 null（界面改口「全部达标」）。
    // 以前这里回落到第一章，等于一边说「全都可以跳过」一边让你从第 1 章开始（D215）。
    final allCleared = secs.isNotEmpty && order.isEmpty;
    return {
      'diag_id': diagId,
      'recommended_start': allCleared ? null : recommendedStart,
      'all_cleared': allCleared,
      'order': order,
      'skippable': skippable,
      'to_reinforce': toReinforce,
    };
  }

  // ------------------------------------------------------------ 判分
  /// 客观题选项归一化 —— **必须与后端 `quiz_service._norm_choice` 同口径**：
  /// 去掉首尾空白、转大写、取第一个字符。
  ///
  /// 曾经这里是把所有空白和「. 、 。」删干净再整串比：用户答「A．」（全角点）
  /// 或「A、因为…」时后端判对、单机版判错——同一道题两个结论。
  static String normChoice(String s) {
    final t = s.trim().toUpperCase();
    return t.isEmpty ? '' : t[0];
  }

  static List<String> termsFor(String nodeId) {
    final t = OfflineContent.nodeTerms(nodeId)['terms'];
    return ((t as List?) ?? const []).map((e) => '$e').toList();
  }

  static List<String> misconceptionsFor(String nodeId) {
    final t = OfflineContent.nodeTerms(nodeId)['misconceptions'];
    return ((t as List?) ?? const []).map((e) => '$e').toList();
  }

  static String classifyError(Map<String, dynamic> quiz, String chosenText) {
    if (OfflineGuard.deviationKeywords.any(chosenText.contains)) {
      return 'stance_deviation';
    }
    final type = '${quiz['type'] ?? ''}';
    if (type == 'concept_discrimination' || type == 'error_diagnosis') {
      return 'concept_layer_confusion';
    }
    return 'real_unknown';
  }

  static Map<String, dynamic> gradeSubjective(
      Map<String, dynamic> quiz, String answer) {
    final guard = OfflineGuard.check(answer);
    final hasDeviation = OfflineGuard.deviationKeywords.any(answer.contains);
    final terminology = guard.blocked || hasDeviation ? 0.35 : 1.0;
    var logic = answer.trim().length >= 20 ? 0.9 : 0.5;
    if (['因为', '所以', '因此', '只有', '才能'].any(answer.contains)) {
      logic = math.min(1.0, logic + 0.05);
    }
    var conceptLayer = guard.blocked || hasDeviation ? 0.3 : 1.0;
    // 与后端 `_grade_subjective()` 同口径：极短作答（几乎未答）不给分，
    // 否则一个 “X” 能靠「术语没写错」拿到 ≈0.83 而被当成答对。
    var term = terminology;
    if (answer.trim().length < 10) {
      term = math.min(term, 0.2);
      logic = math.min(logic, 0.1);
      conceptLayer = math.min(conceptLayer, 0.2);
    }
    final suggestions = <String>[];
    if (term < 0.6) suggestions.add('建议使用正统术语，避免西马/修正主义话语');
    if (logic < 0.7) suggestions.add('论证偏简，建议补充"原理—推理—结论"的完整链条');
    if (conceptLayer < 0.6) suggestions.add('存在概念层次混淆，注意区分"实践"与"理论活动"');
    return {
      'terminology_orthodoxy': round4(term),
      'logic_coherence': round4(logic),
      'concept_layer': round4(conceptLayer),
      'suggestions':
          suggestions.isEmpty ? ['表述基本符合要求，可补充一个原文例证'] : suggestions,
      'score': round4((term + logic + conceptLayer) / 3),
      'stance': guard.blocked || hasDeviation ? 'block' : 'pass',
      'grading_source': 'heuristic',  // 离线本地近似评分
    };
  }

  static Map<String, dynamic> gradeApplication(
      Map<String, dynamic> quiz, String answer) {
    final nodeId = '${quiz['node_id'] ?? ''}';
    var terms = termsFor(nodeId);
    final misconceptions = misconceptionsFor(nodeId);
    if (terms.isEmpty) {
      // 概念词典没覆盖到这条节点时，退回到题干里的「引号词」，
      // 否则 concept_use 恒为 0、应用题永远判不及格（D169 新题多为新节点）。
      final m = RegExp(r'「([^」]{2,20})」').firstMatch('${quiz['stem'] ?? ''}');
      final fallback = m?.group(1) ?? '';
      if (fallback.isNotEmpty) terms = [fallback];
    }
    final hits = terms.where(answer.contains).toList();
    final conceptUse = round4(
        math.min(1.0, hits.length / math.max(1, math.min(3, terms.length))));
    var structure = 0.5;
    if (answer.trim().length >= 30) structure += 0.2;
    if (['例如', '比如', '因为', '所以', '因此', '这体现', '这说明', '可见']
        .any(answer.contains)) {
      structure += 0.2;
    }
    structure = round4(math.min(1.0, structure));
    final misHit = misconceptions.where(answer.contains).toList();
    final exempt = quiz['exempt_marked'] == true;
    final hasDeviation = OfflineGuard.deviationKeywords.any(answer.contains);
    final guard = OfflineGuard.check(answer);
    final stance = exempt || (!guard.blocked && !hasDeviation && misHit.isEmpty)
        ? 1.0
        : 0.3;
    final suggestions = <String>[];
    if (conceptUse < 0.6) {
      suggestions.add('答题较少运用核心概念，建议显式引入：${terms.take(4).join('、')}');
    }
    if (structure < 0.7) {
      suggestions.add('论证结构偏弱，建议按『原理—结合具体案例—得出结论』展开');
    }
    if (stance < 0.6) {
      suggestions.add('存在概念误用或立场偏移，注意运用正统术语（避免：'
          '${misconceptions.take(3).join('、')}）');
    }
    return {
      'structure': structure,
      'concept_use': conceptUse,
      'stance': stance,
      'matched_terms': hits,
      'suggestions':
          suggestions.isEmpty ? ['论证完整、概念运用准确，可再举一个现实例证升华'] : suggestions,
      'score': round4(0.4 * structure + 0.4 * conceptUse + 0.2 * stance),
    };
  }

  static String dominantError(
      List<Map<String, dynamic>> review, String nodeId) {
    final counts = <String, int>{};
    for (final r in review) {
      if ('${r['node_id'] ?? ''}' != nodeId && r['node_id'] != null) continue;
      final cat = '${r['error_category'] ?? ''}'.trim();
      if (cat.isEmpty) continue;
      counts[cat] = (counts[cat] ?? 0) + 1;
    }
    if (counts.isEmpty) return '';
    var best = '';
    var bestN = 0;
    counts.forEach((k, v) {
      if (v > bestN) {
        best = k;
        bestN = v;
      }
    });
    return best;
  }

  static Map<String, dynamic> computeCalibration(
    List<Map<String, dynamic>> answers,
    Map<String, Map<String, dynamic>> quizMap,
    List<Map<String, dynamic>> review,
  ) {
    final calCfg =
        ((OfflineContent.config['calibration']) as Map?)?.cast<String, dynamic>() ??
            const {};
    final confMap = ((calCfg['confidence_map'] as Map?) ?? const {
      'low': 0.3,
      'mid': 0.6,
      'high': 0.9,
    })
        .map((k, v) => MapEntry('$k', dnum(v)));
    final gapLimit = dnum(calCfg['overconfident_gap'], 0.25);
    final correct = <String, bool>{
      for (final r in review) '${r['item_id']}': r['is_correct'] == true
    };
    final expected = <double>[];
    final actual = <double>[];
    for (final a in answers) {
      final conf = '${a['confidence'] ?? ''}'.toLowerCase();
      if (!confMap.containsKey(conf)) continue;
      final qid = '${a['item_id'] ?? ''}';
      if (!correct.containsKey(qid)) continue;
      expected.add(confMap[conf]!);
      actual.add(correct[qid]! ? 1.0 : 0.0);
    }
    if (expected.isEmpty) {
      return {'n': 0, 'available': false, 'verdict': 'unknown', 'tip': ''};
    }
    final exp = expected.reduce((a, b) => a + b) / expected.length;
    final act = actual.reduce((a, b) => a + b) / actual.length;
    final gap = exp - act;
    String verdict;
    String tip;
    if (gap > gapLimit) {
      verdict = 'overconfident';
      tip = '你对自己的把握偏高，部分"觉得会"的题实际错了；建议对存疑点先自测再下结论。';
    } else if (gap < -gapLimit) {
      verdict = 'underconfident';
      tip = '你实际掌握得比自评好，可以更有信心；不必过度复核。';
    } else {
      verdict = 'calibrated';
      tip = '自评与实测大体一致，元认知较准确，保持这种"知之为知之"的判断。';
    }
    return {
      'n': expected.length,
      'available': true,
      'overall': {
        'expected': round4(exp),
        'actual': round4(act),
        'gap': round4(gap),
      },
      'verdict': verdict,
      'tip': tip,
    };
  }

  // ------------------------------------------------------------ 提交
  static Future<Map<String, dynamic>> submit(
      String testId, List<Map<String, dynamic>> answers) async {
    await OfflineContent.ensureQuiz();
    await LocalDb.ensure();
    // D159 并发安全：从「已提交」查重到掌握度回写跨越多个 await（flush×2、
    // 每个节点一次 upsert）。两个并发提交会在 await 间隙交错：同一份测试
    // 两次都通过查重 → 重复判分与重复作答流水；同节点的稳定性增量按旧快照
    // 计算互相覆盖。整个写阶段走 LocalDb.write 串行队列，后一个提交读到的
    // 状态必是前一个写完的终态。
    return LocalDb.write(() => _submitLocked(testId, answers));
  }

  /// submit 的写阶段（调用方已持 LocalDb.write 串行锁，内部不得再进锁）。
  static Future<Map<String, dynamic>> _submitLocked(
      String testId, List<Map<String, dynamic>> answers) async {
    final raw = LocalDb.tests[testId];
    // D135：这两处原来抛裸 `Exception`，界面上拿不到状态码，只能显示
    // 「Exception: …」；后端是 404（测试不存在）/ 409（重复提交），这里对齐。
    if (raw is! Map) {
      throw LocalApiException(404, '测试不存在');
    }
    final test = raw.cast<String, dynamic>();
    if (test['status'] == 'submitted') {
      throw LocalApiException(409, '该测试已提交，请勿重复提交');
    }
    final sectionId = '${test['section_id'] ?? ''}';
    final routeId = '${test['route_id'] ?? LocalDb.routeId}';
    final itemIds =
        ((test['item_ids'] as List?) ?? const []).map((e) => '$e').toList();
    final quizMap = <String, Map<String, dynamic>>{};
    for (final it in OfflineContent.quizItems(sectionId)) {
      if (itemIds.contains('${it['id']}')) quizMap['${it['id']}'] = it;
    }
    final ansById = {for (final a in answers) '${a['item_id']}': a};
    final review = <Map<String, dynamic>>[];
    final itemScores = <double>[];
    final nodeStats = <String, Map<String, dynamic>>{};
    final attempts = <Map<String, dynamic>>[];

    Map<String, dynamic> statsFor(String nodeId, bool official) =>
        nodeStats.putIfAbsent(
            nodeId,
            () => {
                  'correct': 0,
                  'total': 0,
                  'diff_sum': 0.0,
                  'feynman': null,
                  'official': official,
                });

    for (final qid in itemIds) {
      final quiz = quizMap[qid];
      if (quiz == null) continue;
      final a = (ansById[qid] ?? const <String, dynamic>{});
      final ansText = '${a['answer'] ?? ''}';
      final official = isOfficial(quiz);
      final nodeId = '${quiz['node_id'] ?? ''}';
      final difficulty = dnum(quiz['difficulty'], 0.5);
      final isApplication =
          quiz['application'] == true || '${quiz['type']}' == 'application';
      final isSubjective = quiz['subjective'] == true;
      final st = statsFor(nodeId, official);

      void account(double score, {double? feynman}) {
        itemScores.add(score);
        st['total'] = inum(st['total']) + 1;
        st['diff_sum'] = dnum(st['diff_sum']) + difficulty;
        if (score >= 0.6) st['correct'] = inum(st['correct']) + 1;
        if (feynman != null) st['feynman'] = feynman;
      }

      if (isApplication) {
        final fb = gradeApplication(quiz, ansText);
        final score = dnum(fb['score']);
        final errCat = score >= 0.6 ? '' : 'concept_application';
        account(score);
        review.add({
          'item_id': qid,
          'node_id': nodeId,
          'stem': quiz['stem'],
          'type': quiz['type'],
          'is_correct': score >= 0.6,
          'answer': ansText,
          'explanation': quiz['explanation'] ?? '',
          'source_chunk_id': quiz['source_chunk_id'],
          'application_feedback': fb,
          'error_category': errCat,
          'error_label': errorLabel(errCat),
          'error_reason': errorAdvice(quiz, errCat, ansText),
          'exempt_marked': quiz['exempt_marked'] == true,
        });
        attempts.add({
          'node_id': nodeId,
          'quiz_id': qid,
          'test_id': testId,
          'route_id': routeId,
          'answer': ansText,
          'reference': quiz['explanation'] ?? '',
          'source_chunk_id': quiz['source_chunk_id'],
          'is_correct': score >= 0.6,
          'score': score,
          'error_category': errCat,
          'confidence': '${a['confidence'] ?? ''}',
        });
      } else if (isSubjective) {
        final fb = gradeSubjective(quiz, ansText);
        final score = dnum(fb['score']);
        final errCat = score >= 0.6 ? '' : 'term_misuse';
        account(score, feynman: score);
        review.add({
          'item_id': qid,
          'node_id': nodeId,
          'stem': quiz['stem'],
          'type': quiz['type'],
          'is_correct': score >= 0.6,
          'answer': ansText,
          'explanation': quiz['explanation'] ?? '',
          'source_chunk_id': quiz['source_chunk_id'],
          'subjective_feedback': fb,
          'error_category': errCat,
          'error_label': errorLabel(errCat),
          'error_reason': errorAdvice(quiz, errCat, ansText),
          'exempt_marked': quiz['exempt_marked'] == true,
        });
        attempts.add({
          'node_id': nodeId,
          'quiz_id': qid,
          'test_id': testId,
          'route_id': routeId,
          'answer': ansText,
          'reference': quiz['explanation'] ?? '',
          'source_chunk_id': quiz['source_chunk_id'],
          'is_correct': score >= 0.6,
          'score': score,
          'error_category': errCat,
          'confidence': '${a['confidence'] ?? ''}',
        });
      } else {
        final correct = normChoice(ansText) == normChoice('${quiz['answer']}');
        var chosenText = '';
        final options = (quiz['options'] as List?) ?? const [];
        final norm = normChoice(ansText);
        if (options.isNotEmpty && norm.isNotEmpty) {
          final idx = norm.codeUnitAt(0) - 65;
          if (idx >= 0 && idx < options.length) chosenText = '${options[idx]}';
        }
        final errCat = correct ? '' : classifyError(quiz, chosenText);
        account(correct ? 1.0 : 0.0);
        review.add({
          'item_id': qid,
          'node_id': nodeId,
          'stem': quiz['stem'],
          'type': quiz['type'],
          'options': options,
          'is_correct': correct,
          'answer': quiz['answer'],
          'answer_key': quiz['answer'],
          'chosen': chosenText,
          'explanation': quiz['explanation'] ?? '',
          'source_chunk_id': quiz['source_chunk_id'],
          'error_category': errCat,
          'error_label': errorLabel(errCat),
          'error_reason': errorAdvice(quiz, errCat, chosenText),
          'exempt_marked': quiz['exempt_marked'] == true,
          'trial_only': isTrialOnly(quiz),
        });
        attempts.add({
          'node_id': nodeId,
          'quiz_id': qid,
          'test_id': testId,
          'route_id': routeId,
          'answer': ansText,
          'reference': quiz['explanation'] ?? '',
          'source_chunk_id': quiz['source_chunk_id'],
          'is_correct': correct,
          'score': correct ? 1.0 : 0.0,
          'error_category': errCat,
          'confidence': '${a['confidence'] ?? ''}',
        });
      }
    }

    final totalScore = itemScores.isEmpty
        ? 0.0
        : round4(itemScores.reduce((a, b) => a + b) / itemScores.length);
    test['status'] = 'submitted';
    test['submitted_at'] = nowIso();
    test['total_score'] = totalScore;
    LocalDb.tests[testId] = test;
    for (final a in attempts) {
      LocalDb.attempts.add({...a, 'created_at': nowIso()});
    }
    await LocalDb.flushKey('tests');
    await LocalDb.flushKey('attempts');

    final prior = LocalMastery.masteryMap(routeId);
    final masteryOut = <Map<String, dynamic>>[];
    for (final entry in nodeStats.entries) {
      final st = entry.value;
      if (st['official'] != true) continue;
      final total = inum(st['total']);
      final correct = inum(st['correct']);
      final accuracy = total > 0 ? correct / total : 0.0;
      final difficulty =
          total > 0 ? round4(dnum(st['diff_sum']) / total) : 0.5;
      final priorBasis =
          ((prior[entry.key] as Map?)?['basis'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      final priorStability = dnum(priorBasis['stability']);
      final stability = math.min(
          1.0, math.max(0.0, priorStability + (accuracy >= 0.999 ? 0.3 : -0.1)));
      final patch = <String, dynamic>{
        'accuracy': round4(accuracy),
        'difficulty': difficulty,
        'stability': round4(stability),
      };
      if (st['feynman'] != null) patch['feynman'] = st['feynman'];
      final domErr = dominantError(review, entry.key);
      if (domErr.isNotEmpty) patch['error_category'] = domErr;
      final rec = await LocalMastery.upsert(routeId, entry.key, patch, 'quiz',
          scheduleReview: true);
      final node = OfflineContent.node(entry.key);
      masteryOut.add({
        'node_id': entry.key,
        'name': node?['name'] ?? entry.key,
        'level': rec['level'],
        'score': rec['score'],
        'error_category': domErr,
        'section_id': node?['section_id'] ?? '',
      });
    }

    final calibration = computeCalibration(answers, quizMap, review);
    final gating = LocalMastery.computeGating(
        LocalMastery.masteryMap(routeId), routeId, sectionId);
    test['gating'] = gating;
    test['calibration'] = calibration;
    LocalDb.tests[testId] = test;
    await LocalDb.flushKey('tests');
    return {
      'test_id': testId,
      'total_score': totalScore,
      'mastery': masteryOut,
      'review': review,
      'gating': gating,
      'calibration': calibration,
    };
  }

  // ------------------------------------------------------------ 历史
  static Map<String, dynamic> history(
      {bool onlyWrong = false, int limit = 100, String? sectionId}) {
    var rows = LocalDb.attempts
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    if (onlyWrong) rows = rows.where((r) => r['is_correct'] != true).toList();
    // D136：一次提交里所有小题的 `created_at` 相同，只按时间倒序等于没定义顺序
    // （后端原为 SQL 无 tie-break，单机为不稳定排序）。并列按 quiz_id 升序，两端同式。
    rows.sort((a, b) {
      // D159：按时刻比较而非字符串——created_at 混有 `…Z` 与无时区两种格式
      // 时字符串序会排错（如 `09:00:00Z` 与 `09:00:00.500Z`）。并列仍按 quiz_id 升序。
      final c = LocalDb.compareTimeAsc(b['created_at'], a['created_at']);
      return c != 0 ? c : '${a['quiz_id']}'.compareTo('${b['quiz_id']}');
    });
    // D135：与后端 `quiz_routes.history()` 同式钳制 `max(1, min(limit, 500))`。
    // 原先 limit<=0 时单机回空表、联网回 1 条（同一次点击两种结果）。
    final lim = limit.clamp(1, 500);
    if (rows.length > lim) rows = rows.sublist(0, lim);
    final enriched = rows.map((r) {
      final test = LocalDb.tests['${r['test_id']}'] as Map?;
      final node = OfflineContent.node('${r['node_id']}');
      final quizId = '${r['quiz_id'] ?? ''}';
      final quiz = quizId.isEmpty ? null : OfflineContent.quiz(quizId);
      final errCat = '${r['error_category'] ?? ''}'.trim();
      final chosen = normChoice('${r['answer'] ?? ''}');
      String chosenText = '';
      final options = (quiz?['options'] as List?) ?? const [];
      if (chosen.isNotEmpty) {
        final idx = chosen.codeUnitAt(0) - 65;
        if (idx >= 0 && idx < options.length) chosenText = '${options[idx]}';
      }
      final sectionId = '${test?['section_id'] ?? node?['section_id'] ?? ''}';
      final sec = sectionId.isEmpty ? null : OfflineContent.sectionMeta(sectionId);
      // D167：本题是否申诉过（章节测试结果页记在 test['appeals'] 里），错题本条目标出
      final appeals = (test?['appeals'] as List?) ?? const [];
      Map? appeal;
      for (final e in appeals) {
        if (e is Map && '${e['item_id'] ?? ''}' == quizId) {
          appeal = e;
          break;
        }
      }
      return {
        ...r,
        'attempt_id': '${r['test_id'] ?? ''}/$quizId',
        'section_id': sectionId,
        'section_title': '${sec?['title'] ?? ''}',
        'node_name': '${node?['name'] ?? ''}',
        'stem': '${quiz?['stem'] ?? ''}',
        'type': '${quiz?['type'] ?? ''}',
        'options': options,
        'chosen': chosenText,
        'answer_key': '${quiz?['answer'] ?? ''}',
        'explanation':
            '${r['reference'] ?? quiz?['explanation'] ?? ''}',
        'error_label': errorLabel(errCat),
        'error_reason': quiz == null
            ? ''
            : errorAdvice(quiz, errCat, chosenText),
        'source_chunk_id': r['source_chunk_id'] ?? node?['source_chunk_id'] ?? '',
        'appealed': appeal != null,
        'appeal_reason': '${appeal?['reason'] ?? ''}',
      };
    }).toList();
    if (sectionId != null && sectionId.isNotEmpty) {
      enriched.removeWhere((r) => r['section_id'] != sectionId);
    }
    // 与后端 /api/quiz/history 同构（total / wrong / rows），
    // 前端 TestHistoryScreen 只认这套字段，早先只回 items/count 会导致错题本永远是 0。
    final wrong = enriched.where((r) => r['is_correct'] != true).length;
    return {
      'user_id': LocalDb.userId,
      'total': enriched.length,
      'wrong': wrong,
      'rows': enriched,
      'items': enriched,
      'count': enriched.length,
    };
  }

  /// 删除单条错题/作答记录（错题本删除）。
  /// [attemptId] 为 history 返回的 `attempt_id`（单机侧格式 `test_id/quiz_id`；
  /// 若记录自带 `id` 字段也兼容）。只删记录，不回滚已累积的掌握度信号。
  static Future<Map<String, dynamic>> deleteAttempt(String attemptId) async {
    // 与后端 DELETE /api/quiz/attempt/{id} 同语义：只删一条记录。
    // （同一章重复作答可能产生相同 test_id/quiz_id，不能一次抹完）
    final attempts = LocalDb.attempts;
    var idx = -1;
    for (var i = 0; i < attempts.length; i++) {
      final e = attempts[i];
      if (e is! Map) continue;
      final rec = e.cast<String, dynamic>();
      final composed = '${rec['test_id'] ?? ''}/${rec['quiz_id'] ?? ''}';
      if (composed == attemptId || '${rec['id'] ?? ''}' == attemptId) {
        idx = i;
        break;
      }
    }
    if (idx < 0) {
      throw LocalApiException(404, '作答记录不存在');
    }
    attempts.removeAt(idx);
    await LocalDb.flushKey('attempts');
    return {'deleted': attemptId};
  }

  static Map<String, dynamic> listTests({int limit = 50}) {
    final out = LocalDb.tests.entries
        .where((e) => e.value is Map)
        .map((e) => (e.value as Map).cast<String, dynamic>())
        .toList();
    out.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return {
      'items': out.take(limit).toList(),
      'count': out.length,
    };
  }
}
