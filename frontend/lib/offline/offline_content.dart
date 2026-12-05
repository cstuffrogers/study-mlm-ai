// 单机版离线内容层：把后端编译好的资产（assets/offline/）读进内存并建索引。
//
// 设计要点：
//   · meta / knowledge 很小，首次用到时同步解析；
//   · chunks 按著作拆分（chunks/w<编号>.json），精读页首屏只加载当前著作，
//     对话检索用 ensureChunks() 加载全库；
//   · chunks_index.json 倒排表（work→文件、chunk_id→work），
//     支持按 id 反查著作后按需加载；
//   · 全部按 chunk_id / work / paragraph / section 建 Map 索引，查询 O(1)；
//   · 只做读取，不写任何数据（用户学情在 LocalDb）。
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

Map<String, dynamic> _decodeMap(String s) =>
    (jsonDecode(s) as Map).cast<String, dynamic>();

class OfflineContent {
  OfflineContent._();

  static const String _dir = 'assets/offline';

  static Map<String, dynamic> _meta = const {};
  static Map<String, dynamic> _knowledge = const {};
  static Map<String, List<Map<String, dynamic>>> _workSections = const {};
  static List<Map<String, dynamic>> _chunks = const [];
  static Map<String, List<Map<String, dynamic>>> _quiz = const {};

  static final Map<String, Map<String, dynamic>> _chunkById = {};
  static final Map<String, List<Map<String, dynamic>>> _chunksByWork = {};
  static final Map<String, List<Map<String, dynamic>>> _chunksByParagraph = {};
  static final Map<String, Map<String, dynamic>> _sectionCache = {};
  static final Map<String, Map<String, dynamic>> _sectionMetaById = {};
  static final Map<String, List<Map<String, dynamic>>> _nodesBySection = {};

  /// 节点 id → 节点定义。`node()` 是作答归属解析、错题回填、复习队列的
  /// 热路径（每条作答都可能查一次），用 Map 索引把 O(节点数) 的线性扫描
  /// 降为 O(1)，避免大数据量下分析页整链被拖慢。
  static final Map<String, Map<String, dynamic>> _nodeById = {};

  static bool _metaReady = false;
  static bool _chunksReady = false;
  static bool _quizReady = false;
  static Future<void>? _metaLoading;
  static Future<void>? _chunksLoading;
  static Future<void>? _quizLoading;

  // chunks 拆分索引：work→文件、chunk_id→work
  static Map<String, Map<String, dynamic>> _workFile = const {};
  static Map<String, String> _chunkWork = const {};
  static bool _indexReady = false;
  static Future<void>? _indexLoading;

  /// 每个著作的加载 Future，防止并发请求重复加载同一文件
  static final Map<String, Future<void>> _workLoading = {};

  /// 读取失败时降级为空数据（例如未绑定 WidgetsBinding 的纯单元测试）。
  static Future<String?> _load(String name) async {
    try {
      return await rootBundle.loadString('$_dir/$name');
    } catch (e) {
      // ignore: avoid_print
      print('OfflineContent 资源缺失 $name: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------- 元数据
  static Future<void> ensureMeta() {
    if (_metaReady) return Future.value();
    return _metaLoading ??= () async {
      final metaRaw = await _load('meta.json');
      final knowledgeRaw = await _load('knowledge.json');
      final indexRaw = await _load('work_sections.json');
      _meta = metaRaw == null ? const {} : _decodeMap(metaRaw);
      _knowledge = knowledgeRaw == null ? const {} : _decodeMap(knowledgeRaw);
      if (indexRaw != null) {
        _workSections = _decodeMap(
          indexRaw,
        ).map((work, rows) => MapEntry(work, _list(rows)));
      }
      for (final s in _list(_meta['sections'])) {
        _sectionMetaById[s['id'] as String] = s;
      }
      for (final n in _list(_meta['nodes'])) {
        final sid = n['section_id'] as String? ?? '';
        (_nodesBySection[sid] ??= <Map<String, dynamic>>[]).add(n);
        _nodeById['${n['id']}'] = n;
      }
      _metaReady = true;
    }();
  }

  // ---------------------------------------------------------------- chunks

  /// 加载 chunks_index.json 倒排表（work→文件、chunk_id→work）。
  static Future<void> _ensureIndex() {
    if (_indexReady) return Future.value();
    return _indexLoading ??= () async {
      final raw = await _load('chunks_index.json');
      if (raw == null) {
        _indexReady = true;
        return;
      }
      final root = _decodeMap(raw);
      _workFile =
          (root['works'] as Map?)?.cast<String, Map<String, dynamic>>() ??
          const {};
      _chunkWork =
          (root['chunk_work'] as Map?)?.cast<String, String>() ?? const {};
      _indexReady = true;
    }();
  }

  /// 只加载指定著作的原文分片。精读页首屏用，加载量从全库 7MB 降到单著作
  /// 几百 KB~1MB，显著提速。已加载则跳过，并发请求共享同一 Future。
  static Future<void> ensureChunksForWork(String work) async {
    if (work.isEmpty || _chunksByWork.containsKey(work)) return;
    final existing = _workLoading[work];
    if (existing != null) return existing;
    final f = _loadWorkChunks(work);
    _workLoading[work] = f;
    try {
      await f;
    } finally {
      _workLoading.remove(work);
    }
  }

  static Future<void> _loadWorkChunks(String work) async {
    await _ensureIndex();
    final file = _workFile[work]?['file'] as String?;
    if (file == null) return;
    final rawText = await _load(file);
    if (rawText == null) return;
    final raw = (jsonDecode(rawText) as List);
    final list = <Map<String, dynamic>>[];
    for (final e in raw) {
      final c = (e as Map).cast<String, dynamic>();
      list.add(c);
      final id = c['id'] as String? ?? '';
      if (id.isEmpty) continue;
      _chunkById[id] = c;
      (_chunksByWork[work] ??= <Map<String, dynamic>>[]).add(c);
      final pid = c['paragraph_id'] as String? ?? '';
      if (pid.isNotEmpty) {
        (_chunksByParagraph[pid] ??= <Map<String, dynamic>>[]).add(c);
      }
    }
  }

  /// 按 chunk_id 反查著作并只加载该著作（单分片定位场景，如原文跳转）。
  static Future<void> ensureChunkForId(String chunkId) async {
    await _ensureIndex();
    final work = _chunkWork[chunkId];
    if (work != null) await ensureChunksForWork(work);
  }

  /// 加载全库所有著作（对话检索、全量测试用）。并行加载各著作文件。
  static Future<void> ensureAllChunks() async {
    await _ensureIndex();
    final works = _workFile.keys.toList();
    await Future.wait([for (final w in works) ensureChunksForWork(w)]);
    _chunks = [
      for (final w in works)
        for (final c in _chunksByWork[w] ?? const []) c,
    ];
  }

  static Future<void> ensureChunks() {
    if (_chunksReady) return Future.value();
    return _chunksLoading ??= () async {
      await ensureMeta();
      await ensureAllChunks();
      _chunksReady = true;
    }();
  }

  // ---------------------------------------------------------------- 元数据

  static Future<void> ensureQuiz() {
    if (_quizReady) return Future.value();
    return _quizLoading ??= () async {
      await ensureMeta();
      final rawText = await _load('quiz.json');
      final root = rawText == null
          ? const <String, dynamic>{}
          : _decodeMap(rawText);
      final secs =
          (root['sections'] as Map?)?.cast<String, dynamic>() ?? const {};
      _quiz = secs.map(
        (k, v) => MapEntry(
          k,
          _list(v).map((e) => (e as Map).cast<String, dynamic>()).toList(),
        ),
      );
      _quizById = null; // 重建 id 索引
      _quizReady = true;
    }();
  }

  static Future<void> ensureAll() async {
    await ensureMeta();
    await Future.wait([ensureChunks(), ensureQuiz()]);
  }

  static List<Map<String, dynamic>> _list(dynamic v) =>
      ((v as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  // ---------------------------------------------------------------- 查询
  static List<Map<String, dynamic>> get routes =>
      _list(_meta['routes']).toList(growable: false);

  static Map<String, dynamic> get knowledge => _knowledge;

  /// 跨章共享知识点分组（D188）：每组内是同一个知识点的不同 id：
  /// 《哥达纲领批判》在 A、C 两条路线各一章，两章的节点名称/定义/原文锚点完全相同。
  /// 掌握度、复习、徽章都按「一份」算，靠这张表把别名并到组内第一个 id。
  static List<List<String>> get sharedNodeGroups {
    final raw = _knowledge['shared_nodes'];
    if (raw is! List) return const [];
    return [
      for (final g in raw)
        if (g is List) [for (final n in g) n.toString()],
    ];
  }

  static Map<String, dynamic> get config =>
      (_knowledge['config'] as Map?)?.cast<String, dynamic>() ?? const {};

  static List<Map<String, dynamic>> get allSections =>
      _list(_meta['sections']).toList(growable: false);

  static List<Map<String, dynamic>> get allNodes =>
      _list(_meta['nodes']).toList(growable: false);

  static List<Map<String, dynamic>> get works => _list(_meta['works']);

  static Map<String, dynamic>? sectionMeta(String sectionId) =>
      _sectionMetaById[sectionId];

  /// 某部原著在学习路线里出现在哪些章（主线主书在前，延伸阅读在后）。
  /// 无索引数据时返回空列表（旧资产兼容）。
  static List<Map<String, dynamic>> sectionsOfWork(String work) =>
      _workSections[work] ?? const <Map<String, dynamic>>[];

  static List<Map<String, dynamic>> sectionsOf(String routeId) {
    final out = allSections.where((s) => s['route_id'] == routeId).toList();
    out.sort(
      (a, b) => (a['order_index'] as num).compareTo(b['order_index'] as num),
    );
    return out;
  }

  static List<Map<String, dynamic>> nodesOf(String sectionId) =>
      List<Map<String, dynamic>>.from(_nodesBySection[sectionId] ?? const []);

  static Map<String, dynamic>? node(String nodeId) => _nodeById[nodeId];

  static double thresholdOf(String sectionId) {
    final t = sectionMeta(sectionId)?['unlock_threshold'];
    return (t as num?)?.toDouble() ??
        (config['unlock_threshold'] as num?)?.toDouble() ??
        0.8;
  }

  /// 章节导读包（与后端 /guide 接口同构，构建期已算好 source_links）
  static Future<Map<String, dynamic>> sectionPayload(String sectionId) async {
    final cached = _sectionCache[sectionId];
    if (cached != null) return cached;
    await ensureMeta();
    Map<String, dynamic> out;
    try {
      out = _decodeMap(
        await rootBundle.loadString('$_dir/sections/$sectionId.json'),
      );
    } catch (_) {
      out = <String, dynamic>{
        'section_id': sectionId,
        'guide': {},
        'nodes': [],
        'extensions': [],
      };
    }
    return _sectionCache[sectionId] = out;
  }

  static Map<String, dynamic>? chunk(String chunkId) {
    final c = _chunkById[chunkId];
    if (c != null) return c;
    // 允许传入带括号/前缀的残留标记，如 "[CH-...]"
    final trimmed = chunkId.replaceAll(RegExp(r'[\[\]\s]'), '');
    return _chunkById[trimmed] ?? _chunkById[trimmed.toUpperCase()];
  }

  static List<Map<String, dynamic>> chunksOfWork(String work) {
    if (work == 'all' || work == '' || work == '_') {
      return List<Map<String, dynamic>>.from(_chunks);
    }
    return List<Map<String, dynamic>>.from(_chunksByWork[work] ?? const []);
  }

  /// 只读视图：不做 List.from 拷贝。检索热路径（全库 2 万多段扫描）用它，
  /// 调用方**不得修改**返回的 list 或其中的 map。
  static List<Map<String, dynamic>> get allChunksView => _chunks;

  static List<Map<String, dynamic>> chunksOfWorkView(String work) {
    if (work == 'all' || work == '' || work == '_') return _chunks;
    return _chunksByWork[work] ?? const [];
  }

  static String workOfChunk(String chunkId) =>
      _chunkWork[chunkId] ?? chunk(chunkId)?['source'] as String? ?? '';

  static List<Map<String, dynamic>> chunksForParagraph(String paragraphId) =>
      List<Map<String, dynamic>>.from(
        _chunksByParagraph[paragraphId] ?? const [],
      );

  static List<Map<String, dynamic>> quizItems(String sectionId) =>
      List<Map<String, dynamic>>.from(_quiz[sectionId] ?? const []);

  /// 按题目 id 取回题目（含 answer/explanation）。用于「错题本」「作答历史」
  /// 补全题面与解析——那边只有 attempt 记录，没有题面。
  static Map<String, Map<String, dynamic>>? _quizById;

  static Map<String, dynamic>? quiz(String quizId) {
    if (quizId.isEmpty || !_quizReady) return null;
    final idx = _quizById ??= () {
      final m = <String, Map<String, dynamic>>{};
      _quiz.forEach((_, items) {
        for (final it in items) {
          final id = '${it['id'] ?? ''}';
          if (id.isNotEmpty) m[id] = it;
        }
      });
      return m;
    }();
    return idx[quizId];
  }

  static Map<String, List<Map<String, dynamic>>> get concepts {
    final out = <String, List<Map<String, dynamic>>>{};
    for (final c in _list(_knowledge['concepts'])) {
      final id = c['id'] as String? ?? '';
      out[id] = [c];
    }
    return out;
  }

  static List<Map<String, dynamic>> get conceptList =>
      _list(_knowledge['concepts']);

  static Map<String, dynamic> nodeTerms(String nodeId) =>
      ((_knowledge['node_terms'] as Map?)?[nodeId] as Map?)
          ?.cast<String, dynamic>() ??
      const {};

  static Map<String, dynamic> get guard =>
      (_knowledge['guard'] as Map?)?.cast<String, dynamic>() ?? const {};

  static String get stageLabelOfAuto => '';

  // ------------------------------------------------------------ 成长套件资产
  // spec 002 新增四类只读资产：概念图谱、思想史时间线、全文检索语料、计划模板
  // 与写作题库。共同约定（与 US2–US6 的降级要求一致）：
  //   · 懒加载，只有打开对应页面才解析；
  //   · 资产缺失/损坏时返回空结构并把 available 置 false，**绝不抛异常**，
  //     页面显示「本机数据待更新」而不是白屏或崩；
  //   · 只读，用户数据仍全部在 LocalDb。

  static Map<String, dynamic> _conceptGraph = const {};
  static bool _conceptGraphReady = false;
  static Future<void>? _conceptGraphLoading;
  static final Map<String, Map<String, dynamic>> _conceptById = {};
  static List<Map<String, dynamic>> _conceptRelations = const [];

  static Map<String, dynamic> _worksTimeline = const {};
  static bool _timelineReady = false;
  static Future<void>? _timelineLoading;
  static final Map<String, List<Map<String, dynamic>>> _worksByEra = {};
  static final Map<String, Map<String, dynamic>> _timelineWorkByName = {};

  static Map<String, dynamic> _searchIndex = const {};
  static String _searchCorpus = '';
  static bool _searchReady = false;
  static Future<void>? _searchLoading;

  static Map<String, dynamic> _writing = const {};
  static bool _writingReady = false;
  static Future<void>? _writingLoading;
  static final Map<String, Map<String, dynamic>> _writingPromptById = {};

  static Map<String, dynamic> _planTemplates = const {};
  static bool _planReady = false;
  static Future<void>? _planLoading;
  static final Map<String, Map<String, dynamic>> _planTemplateById = {};

  static Future<Map<String, dynamic>> _loadGrowth(String name) async {
    final raw = await _load(name);
    if (raw == null) return const {};
    try {
      return _decodeMap(raw);
    } catch (e) {
      // ignore: avoid_print
      print('OfflineContent 资产损坏 $name: $e');
      return const {};
    }
  }

  static Future<void> ensureConceptGraph() {
    if (_conceptGraphReady) return Future.value();
    return _conceptGraphLoading ??= () async {
      final root = await _loadGrowth('concepts.json');
      _conceptGraph = root;
      for (final c in _list(root['concepts'])) {
        final id = c['id'] as String? ?? '';
        if (id.isNotEmpty) _conceptById[id] = c;
      }
      _conceptRelations = _list(root['relations']);
      _conceptGraphReady = true;
    }();
  }

  static Map<String, dynamic> get conceptGraph => _conceptGraph;
  static bool get conceptGraphAvailable => _conceptById.isNotEmpty;
  static List<Map<String, dynamic>> get graphConcepts =>
      _list(_conceptGraph['concepts']);
  static List<Map<String, dynamic>> get conceptRelations => _conceptRelations;
  static Map<String, dynamic>? concept(String id) => _conceptById[id];

  /// 分类就是一组中文字面量（与后端 `graph()` 同形）
  static List<String> get conceptCategories {
    final raw = _conceptGraph['categories'];
    if (raw is! List) return const [];
    return [
      for (final c in raw)
        if (c is Map) '${c['label'] ?? c['id'] ?? ''}' else '$c',
    ];
  }

  static List<Map<String, dynamic>> get conceptRelationTypes =>
      _list(_conceptGraph['relation_types']);

  static List<Map<String, dynamic>> conceptNeighbors(String id) {
    final out = <Map<String, dynamic>>[];
    for (final r in _conceptRelations) {
      if (r['from'] == id || r['to'] == id) out.add(r);
    }
    return out;
  }

  static Future<void> ensureWorksTimeline() {
    if (_timelineReady) return Future.value();
    return _timelineLoading ??= () async {
      final root = await _loadGrowth('works_timeline.json');
      _worksTimeline = root;
      for (final w in _list(root['works'])) {
        final era = w['era_id'] as String? ?? '';
        if (era.isNotEmpty) {
          (_worksByEra[era] ??= <Map<String, dynamic>>[]).add(w);
        }
        final name = w['work'] as String? ?? '';
        if (name.isNotEmpty) _timelineWorkByName[name] = w;
      }
      _timelineReady = true;
    }();
  }

  static Map<String, dynamic> get worksTimeline => _worksTimeline;
  static bool get worksTimelineAvailable => _timelineWorkByName.isNotEmpty;
  static List<Map<String, dynamic>> get timelineEras =>
      _list(_worksTimeline['eras']);
  static List<Map<String, dynamic>> get timelineWorks =>
      _list(_worksTimeline['works']);
  static List<Map<String, dynamic>> get timelineEvents =>
      _list(_worksTimeline['events']);
  static List<Map<String, dynamic>> worksInEra(String eraId) =>
      List<Map<String, dynamic>>.from(_worksByEra[eraId] ?? const []);
  static Map<String, dynamic>? timelineWork(String work) =>
      _timelineWorkByName[work];
  static int get timelineUnknownCount =>
      (_worksTimeline['unknown_era_count'] as num?)?.toInt() ??
      timelineWorks.where((w) => w['precision'] == 'unknown').length;

  /// 全文检索资产：定位表 + 一整块语料。语料是 5.76 MB 正文（UTF-8 约 17 MB），
  /// 解析成 String 后常驻内存；只在用户真的搜索时加载。
  static Future<void> ensureSearchIndex() {
    if (_searchReady) return Future.value();
    return _searchLoading ??= () async {
      final root = await _loadGrowth('search_index.json');
      _searchIndex = root;
      final corpus = await _load('search_corpus.txt');
      _searchCorpus = corpus ?? '';
      _searchReady = true;
    }();
  }

  static Map<String, dynamic> get searchIndex => _searchIndex;
  static String get searchCorpus => _searchCorpus;
  static bool get searchAvailable =>
      _searchCorpus.isNotEmpty && searchChunkRows.isNotEmpty;

  /// [著作下标, 出处, chunk_id] 三元组，顺序与语料分段一一对应。
  static List<List> get searchChunkRows {
    final raw = _searchIndex['chunks'];
    if (raw is! List) return const [];
    return [
      for (final r in raw)
        if (r is List && r.length >= 3) r,
    ];
  }

  static List<String> get searchWorks {
    final raw = _searchIndex['works'];
    if (raw is! List) return const [];
    return [for (final w in raw) w.toString()];
  }

  static Map<String, dynamic> get searchMatchRules =>
      (_searchIndex['match'] as Map?)?.cast<String, dynamic>() ?? const {};

  static Future<void> ensureWritingPrompts() {
    if (_writingReady) return Future.value();
    return _writingLoading ??= () async {
      final root = await _loadGrowth('writing_prompts.json');
      _writing = root;
      for (final p in _list(root['items'])) {
        final id = p['id'] as String? ?? '';
        if (id.isNotEmpty) _writingPromptById[id] = p;
      }
      _writingReady = true;
    }();
  }

  static Map<String, dynamic> get writingAsset => _writing;
  static bool get writingAvailable => _writingPromptById.isNotEmpty;
  static List<Map<String, dynamic>> get writingPrompts =>
      _list(_writing['items']);
  static Map<String, dynamic>? writingPrompt(String id) =>
      _writingPromptById[id];
  static Map<String, double> get writingDimensionWeights {
    final raw = (_writing['dimension_weights'] as Map?) ?? const {};
    return {
      for (final e in raw.entries)
        '${e.key}': ((e.value as num?) ?? 0).toDouble(),
    };
  }

  static Future<void> ensurePlanTemplates() {
    if (_planReady) return Future.value();
    return _planLoading ??= () async {
      final root = await _loadGrowth('plan_templates.json');
      _planTemplates = root;
      for (final t in _list(root['items'])) {
        final id = t['id'] as String? ?? '';
        if (id.isNotEmpty) _planTemplateById[id] = t;
      }
      _planReady = true;
    }();
  }

  static Map<String, dynamic> get planTemplatesAsset => _planTemplates;
  static bool get planTemplatesAvailable => _planTemplateById.isNotEmpty;
  static List<Map<String, dynamic>> get planTemplates =>
      _list(_planTemplates['items']);
  static Map<String, dynamic>? planTemplate(String id) => _planTemplateById[id];

  /// 清空所有懒加载缓存（仅测试用：d2xx 门禁要在同一进程里换资产验证降级）。
  static void resetGrowthCacheForTests() {
    _conceptGraph = const {};
    _conceptGraphReady = false;
    _conceptGraphLoading = null;
    _conceptById.clear();
    _conceptRelations = const [];
    _worksTimeline = const {};
    _timelineReady = false;
    _timelineLoading = null;
    _worksByEra.clear();
    _timelineWorkByName.clear();
    _searchIndex = const {};
    _searchCorpus = '';
    _searchReady = false;
    _searchLoading = null;
    _writing = const {};
    _writingReady = false;
    _writingLoading = null;
    _writingPromptById.clear();
    _planTemplates = const {};
    _planReady = false;
    _planLoading = null;
    _planTemplateById.clear();
  }
}
