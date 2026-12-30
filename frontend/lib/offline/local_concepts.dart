// 单机版概念图谱（spec 002 US2）
//
// 与 `backend/services/concept_graph_service.py` 同口径：
//   · 图谱 = 概念节点 + **有出处**的边；无出处的边在内容层就被排除了；
//   · 详情里的原文引用必须从真实分片文本里截取（不改写、不补写），
//     截不到就不返回这条出处（宁缺勿造）；
//   · `camp == criticized` 的概念是【批判对象·非借鉴】，界面必须带标记，
//     否则用户会把被批判的立场当成结论学走。
//
// 图谱**不复用** `knowledge.json` 的知识点数据：那是「章节 → 考点」索引，
// 两者粒度与用途不同（research.md D5/D6）。
import 'local_mastery.dart';
import 'offline_content.dart';

class LocalConcepts {
  LocalConcepts._();

  static const int maxQuote = 160;

  static Future<void> ensure() => OfflineContent.ensureConceptGraph();

  static bool get available => OfflineContent.conceptGraphAvailable;

  static Map<String, dynamic> stats() => {
    'concepts': OfflineContent.graphConcepts.length,
    'relations': OfflineContent.conceptRelations.length,
    'categories': OfflineContent.conceptCategories.length,
  };

  /// 完整图谱。可按分类 / 立场 / 关键词过滤（过滤只影响节点与端点都在集合内的边）。
  static Map<String, dynamic> graph({
    String category = '',
    String camp = '',
    String q = '',
  }) {
    final term = q.trim().toLowerCase();
    final concepts = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      if (category.isNotEmpty && c['category'] != category) continue;
      if (camp.isNotEmpty && c['camp'] != camp) continue;
      if (term.isNotEmpty) {
        final hay = '${c['name']} ${c['definition']}'.toLowerCase();
        if (!hay.contains(term)) continue;
      }
      concepts.add(Map<String, dynamic>.from(c));
    }
    final ids = {for (final c in concepts) '${c['id']}'};
    final relations = [
      for (final r in OfflineContent.conceptRelations)
        if (ids.contains('${r['from']}') && ids.contains('${r['to']}'))
          Map<String, dynamic>.from(r),
    ];
    return {
      'concepts': concepts,
      'relations': relations,
      'categories': OfflineContent.conceptCategories,
      'relation_types': OfflineContent.conceptRelationTypes,
      'stats': stats(),
    };
  }

  /// 搜索：名称精确 > 前缀 > 包含（名称或定义）> 别名或分类。
  /// 空查询返回空列表。
  static Map<String, dynamic> search(String q) {
    final term = q.trim();
    if (term.isEmpty) return {'items': <dynamic>[], 'total': 0};
    final exact = <Map<String, dynamic>>[];
    final prefix = <Map<String, dynamic>>[];
    final contains = <Map<String, dynamic>>[];
    final byAlias = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      final name = '${c['name']}';
      final row = {
        'id': c['id'],
        'name': name,
        'category': c['category'],
        'camp': c['camp'] ?? 'primary',
      };
      if (name == term) {
        exact.add(row);
      } else if (name.startsWith(term)) {
        prefix.add(row);
      } else if (name.contains(term) ||
          '${c['definition'] ?? ''}'.contains(term)) {
        contains.add(row);
      } else if ('${c['category'] ?? ''}'.contains(term) ||
          aliasesOf(name).any((a) => a.contains(term))) {
        // 原著词序与教材相反时（「本质和现象」），按别名也要能搜到。
        byAlias.add(row);
      }
    }
    final items = [...exact, ...prefix, ...contains, ...byAlias];
    return {'items': items, 'total': items.length};
  }

  static Map<String, dynamic>? byName(String name) {
    final term = name.trim();
    if (term.isEmpty) return null;
    final direct = OfflineContent.concept(term);
    if (direct != null) return direct;
    for (final c in OfflineContent.graphConcepts) {
      if ('${c['name']}' == term) return c;
    }
    return null;
  }

  static List<Map<String, dynamic>> neighbors(String conceptId) {
    final out = <Map<String, dynamic>>[];
    for (final r in OfflineContent.conceptRelations) {
      final from = '${r['from']}';
      final to = '${r['to']}';
      if (from != conceptId && to != conceptId) continue;
      final otherId = from == conceptId ? to : from;
      final other = OfflineContent.concept(otherId);
      if (other == null) continue;
      out.add({
        'id': other['id'],
        'name': other['name'],
        'category': other['category'],
        'camp': other['camp'] ?? 'primary',
        'type': r['type'],
        'label': r['label'],
        'note': r['note'] ?? '',
        'direction': from == conceptId ? 'out' : 'in',
        'source': r['source'],
      });
    }
    return out;
  }

  /// 概念 → 教学知识点（P1-7）。
  ///
  /// 只认**同名**与**原文别名**：实测「同现」匹配会把顺带提及的词也算上
  /// （「实践」那段里有「直观」），那样「考这个概念」考的就未必是这个概念。
  /// 59 个概念里 20 个有同名知识点，其余概念没有对应考点就明说没有。
  static List<Map<String, dynamic>> nodesFor(String name) {
    final concept = byName(name);
    if (concept == null) return const [];
    final cname = '${concept['name']}';
    final cid = '${concept['id']}';
    final aliases = aliasesOf(cname);
    final out = <Map<String, dynamic>>[];
    for (final n in OfflineContent.allNodes) {
      final nodeName = '${n['name'] ?? ''}';
      var strong = nodeName == cname || aliases.contains(nodeName);
      if (OfflineContent.hasNodeConcepts) {
        // D309：与后端 concept_quiz_service 同一张权威映射表，只认强字面
        // （name/alias），不做 contains 与同现猜测。
        strong = OfflineContent.nodeConceptsFor('${n['id']}')
            .any((h) => '${h['id']}' == cid && '${h['how']}' != 'contains');
      }
      if (!strong) continue;
      out.add({
        'id': n['id'],
        'name': nodeName,
        'section_id': n['section_id'] ?? '',
        'source_chunk_id': n['source_chunk_id'] ?? '',
      });
    }
    return out;
  }

  /// 知识点 → 图谱里的概念（章节导读「本章知识点」右侧的图谱按钮用，D261）。
  ///
  /// 两边粒度不同：图谱是 59 个核心概念，章节知识点是 112 条教学点，标题
  /// 多是「哲学唯物主义三项特征」这种概括语，本来就不是一一对应。所以只按
  /// **字面**从硬到软对，命中即停：
  ///   · `name`     知识点名 == 概念名；
  ///   · `alias`    知识点名 == 原文别名（「社会关系的总和」→ 人的本质）；
  ///   · `contains` 知识点名里含某个概念名/别名（「实践观点」→ 实践），
  ///                取最长的那个标记，避免「矛盾的主要方面」跳到「矛盾」。
  /// 长度并列的多个概念（「物质与意识」）全都返回，界面让用户自己选，
  /// 不替用户猜；一条都对不上返回空列表，界面干脆不给按钮。
  ///
  /// 这里**不做**同现匹配（P1-7），也不按 `source_chunk_id` 猜：实测
  /// 「社会关系总和」与「直观」共用同一段原文，按出处猜会跳到错的概念。
  static List<Map<String, dynamic>> nodeConcepts(String nodeName) {
    final term = nodeName.trim();
    if (term.isEmpty || !available) return const [];
    // D309：真实知识点优先读权威映射表（knowledge.json `node_concepts`）；
    // 表里没有该节点的空映射就返回空，不再临时猜。传入的不是真实节点名
    // （例如别名桥测试里的「资本主义积累」）时才退回字面三级规则。
    if (OfflineContent.hasNodeConcepts) {
      Map<String, dynamic>? node;
      for (final n in OfflineContent.allNodes) {
        if ('${n['name'] ?? ''}'.trim() == term) {
          node = n;
          break;
        }
      }
      if (node != null) {
        final byId = <String, Map<String, dynamic>>{
          for (final c in OfflineContent.graphConcepts) '${c['id']}': c,
        };
        final out = <Map<String, dynamic>>[];
        for (final h in OfflineContent.nodeConceptsFor('${node['id']}')) {
          final c = byId['${h['id']}'];
          if (c == null) continue;
          out.add({...c, 'how': '${h['how']}'});
        }
        return out;
      }
    }
    final direct = byName(term);
    if (direct != null) return [<String, dynamic>{...direct, 'how': 'name'}];
    final byAlias = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      if (aliasesOf('${c['name']}').contains(term)) {
        byAlias.add(<String, dynamic>{...c, 'how': 'alias'});
      }
    }
    if (byAlias.isNotEmpty) return byAlias;
    var best = 0;
    var hits = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      final cname = '${c['name']}';
      var len = 0;
      for (final m in <String>[cname, ...aliasesOf(cname)]) {
        if (m.length >= 2 && term.contains(m) && m.length > len) len = m.length;
      }
      if (len == 0) continue;
      if (len > best) {
        best = len;
        hits = <Map<String, dynamic>>[];
      }
      if (len == best) hits.add(<String, dynamic>{...c, 'how': 'contains'});
    }
    return hits.length <= 3 ? hits : hits.take(3).toList();
  }

  /// 分类掌握（D263）：把能对上概念的**知识点**按 6 个概念分类摊开。
  ///
  /// 为什么以知识点为单位、不以概念为单位：掌握度本来就记在知识点上，
  /// 65 个概念里 62 个有考点（剩下 3 个没有考点，永远算不出掌握，
  /// 画进进度条只会永远是「未动」）；反过来 112 条知识点里有 87 条能字面对上
  /// 概念，摊到 6 个分类上分布均匀。对不上概念的 25 条**不计入**，
  /// 返回值里的 `unmapped` 如实报数，界面须写明，不许拿它们凑满 112。
  ///
  /// 对上多个概念的知识点（如「物质与意识」）按 [nodeConcepts] 的第一个口径
  /// 只算一次（D261 的长标记优先），否则分类计数会互相重复。
  ///
  /// 三档状态只在掌握度的五级上归并，**不改写掌握度**：
  ///   · `mastered`  proficient / mastered（已经学稳）；
  ///   · `learning`  有记录但未到 proficient（入门 / 熟悉 / 复习过）；
  ///   · `untouched` 从没作答过（无记录，或记录为空壳）。
  static Map<String, dynamic> categoryMastery(String routeId) {
    final buckets = <String, Map<String, dynamic>>{};
    for (final c in OfflineContent.conceptCategories) {
      buckets[c] = {
        'category': c,
        'mastered': 0,
        'learning': 0,
        'untouched': 0,
        'nodes': 0,
      };
    }
    final mastery = LocalMastery.masteryMap(routeId);
    var classified = 0;
    var unmapped = 0;
    for (final n in OfflineContent.allNodes) {
      final hits = nodeConcepts('${n['name'] ?? ''}');
      if (hits.isEmpty) {
        unmapped++;
        continue;
      }
      final cat = '${hits.first['category'] ?? ''}';
      final row = buckets[cat];
      if (row == null) {
        unmapped++;
        continue;
      }
      final state = _stateOf(mastery['${n['id']}']);
      row[state] = (row[state] as int) + 1;
      row['nodes'] = (row['nodes'] as int) + 1;
      classified++;
    }
    return {
      'categories': [
        for (final c in OfflineContent.conceptCategories) buckets[c]!,
      ],
      'classified': classified,
      'unmapped': unmapped,
      'nodes_total': OfflineContent.allNodes.length,
    };
  }

  static String _stateOf(Object? rec) {
    if (rec is! Map) return 'untouched';
    final level = '${rec['level'] ?? 'unseen'}';
    if (level == 'proficient' || level == 'mastered') return 'mastered';
    final score = (rec['score'] as num?)?.toDouble() ?? 0;
    final reviews = (rec['review_count'] as num?)?.toInt() ?? 0;
    // 空壳记录（只建了 key 没作答）算没动过，否则第一次打开页面全变「在学」。
    if (level == 'unseen' && score <= 0 && reviews == 0) return 'untouched';
    return 'learning';
  }

  /// 「考这个概念」：概念 → 知识点 → **同一章**的一小组题。
  ///
  /// 只在一章内挑题：重练接口是章节级的，跨章的小卷开不出来。没有知识点、
  /// 或那几章没有可练的题时返回 `found: false`（界面据此不给按钮），绝不拿
  /// 相邻概念的题凑数。
  static Future<Map<String, dynamic>> quizPlan(
    String name, {
    int limit = 3,
  }) async {
    final concept = byName(name);
    if (concept == null) {
      return {'found': false, 'concept': null, 'reason': 'unknown_concept'};
    }
    final cname = '${concept['name']}';
    final nodes = nodesFor(cname);
    final ref = {'id': concept['id'], 'name': cname};
    if (nodes.isEmpty) {
      return {'found': false, 'concept': ref, 'reason': 'no_node'};
    }
    await OfflineContent.ensureQuiz();
    final nodeIds = {for (final n in nodes) '${n['id']}'};
    final bySection = <String, List<String>>{};
    for (final n in nodes) {
      final sec = '${n['section_id'] ?? ''}';
      if (sec.isEmpty) continue;
      for (final it in OfflineContent.quizItems(sec)) {
        if (!nodeIds.contains('${it['node_id'] ?? ''}')) continue;
        if ('${it['source_chunk_id'] ?? ''}'.isEmpty) continue;
        final id = '${it['id'] ?? ''}';
        if (id.isEmpty) continue;
        bySection.putIfAbsent(sec, () => <String>[]).add(id);
      }
    }
    if (bySection.isEmpty) {
      return {'found': false, 'concept': ref, 'reason': 'no_item'};
    }
    final sections = bySection.keys.toList()..sort((a, b) {
      final byCount = bySection[b]!.length.compareTo(bySection[a]!.length);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
    final section = sections.first;
    final ids = (bySection[section]!..sort()).take(limit).toList();
    return {
      'found': true,
      'concept': ref,
      'section_id': section,
      'node_ids': nodes.map((n) => '${n['id']}').toList(),
      'node_names': nodes.map((n) => '${n['name']}').toList(),
      'item_ids': ids,
      'total': bySection[section]!.length,
    };
  }

  /// 这一段话点到了哪些概念（名称或别名**真出现**在正文里，宁少勿滥）。
  ///
  /// 阅读器里「看这一段的要点」用：把「读到一段话不知道对应哪个概念」接上图谱。
  /// 单字概念名不参与（几乎每段都含，纳入等于没有筛）。
  static List<Map<String, dynamic>> conceptsInText(
    String text, {
    int limit = 8,
  }) {
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) return const [];
    final hits = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      final name = '${c['name'] ?? ''}';
      if (name.length < 2) continue;
      final term = _termIn(t, name, aliasesOf(name));
      if (term.length < 2) continue;
      hits.add({
        'id': c['id'],
        'name': name,
        'category': c['category'] ?? '',
        'camp': c['camp'] ?? 'primary',
        'definition': c['definition'] ?? '',
        'hit': term,
        'rank': term.length,
      });
    }
    // 长的命中更具体：先「矛盾的普遍性与特殊性」再「矛盾」
    hits.sort((a, b) {
      final byRank = (b['rank'] as int).compareTo(a['rank'] as int);
      if (byRank != 0) return byRank;
      return '${a['name']}'.compareTo('${b['name']}');
    });
    final out = <Map<String, dynamic>>[];
    final usedTerms = <String>{};
    for (final h in hits) {
      final term = '${h['hit']}';
      if (!usedTerms.add(term)) continue;
      out.add(Map<String, dynamic>.from(h)..remove('rank'));
      if (out.length >= limit) break;
    }
    return out;
  }

  /// 原文用词别名：概念名与原著表述不一致时（如教材说「能动的反映论」、原文写
  /// 「能动的革命的反映论」），引用按别名去同一段里找那句话，不编造、不改写。
  static List<String> aliasesOf(String name) {
    final raw = OfflineContent.conceptGraph['aliases'];
    if (raw is Map) {
      final v = raw[name];
      if (v is List) return v.map((e) => '$e').toList();
    }
    return const [];
  }

  static String _termIn(String text, String name, List<String> aliases) {
    if (name.isEmpty) return '';
    if (text.contains(name)) return name;
    for (final a in aliases) {
      if (a.isNotEmpty && text.contains(a)) return a;
    }
    return '';
  }

  /// 从真实分片里截取包含概念名的句子（不改写）。截不到返回空串。
  static String _quote(Map<String, dynamic> chunk, String name,
      [List<String> aliases = const []]) {
    final raw = '${chunk['text'] ?? ''}'
        .replaceAll('\r', '')
        .replaceAll('\n', '');
    final text = raw.trim();
    if (text.isEmpty) return '';
    final term = _termIn(text, name, aliases);
    if (term.isEmpty) return '';
    final sentences = text.split(RegExp('(?<=[。！？；!?;])'));
    for (final s0 in sentences) {
      final s = s0.trim();
      if (s.isEmpty || !s.contains(term)) continue;
      if (s.length <= maxQuote) return s;
      final i = s.indexOf(term);
      final start = i - maxQuote ~/ 2 < 0 ? 0 : i - maxQuote ~/ 2;
      return '${start > 0 ? '……' : ''}'
          '${s.substring(start, (start + maxQuote).clamp(0, s.length))}……';
    }
    final i = text.indexOf(term);
    if (i < 0) return '';
    final start = i - 40 < 0 ? 0 : i - 40;
    final end = (start + maxQuote).clamp(0, text.length);
    return '${start > 0 ? '……' : ''}${text.substring(start, end)}';
  }

  static Map<String, dynamic> _locator(Map<String, dynamic> chunk) => {
    'work': chunk['source'] ?? '',
    'section': chunk['source_location'] ?? '',
    'para': chunk['paragraph_id'] ?? '',
  };

  /// 概念详情：定义 + 双向邻居 + 真实出处。
  /// `sources` 最多 5 条（概念自身出处优先，再补关系的出处），去重。
  static Future<Map<String, dynamic>?> detail(String nameOrId) async {
    final concept = byName(nameOrId) ?? OfflineContent.concept(nameOrId.trim());
    if (concept == null) return null;
    final name = '${concept['name']}';
    final sources = <Map<String, dynamic>>[];
    final seen = <String>{};

    final ownId = '${concept['source_chunk_id'] ?? ''}';
    if (ownId.isNotEmpty) {
      await OfflineContent.ensureChunkForId(ownId);
      final chunk = OfflineContent.chunk(ownId);
      if (chunk != null) {
        final quote = _quote(chunk, name, aliasesOf(name));
        if (quote.isNotEmpty) {
          seen.add(ownId);
          sources.add({
            'chunk_id': ownId,
            'quote': quote,
            'locator': _locator(chunk),
          });
        }
      }
    }
    for (final nb in neighbors('${concept['id']}')) {
      if (sources.length >= 5) break;
      final cid = '${nb['source'] ?? ''}';
      if (cid.isEmpty || seen.contains(cid)) continue;
      await OfflineContent.ensureChunkForId(cid);
      final chunk = OfflineContent.chunk(cid);
      if (chunk == null) continue;
      // 与后端 concept_graph_service.detail() 同一口径：引文一律截**当前概念**出现的那句。
      // 截邻居那一句（给「物质」摆一段只讲社会意识的话）会让读者以为原文在这里讲了物质。
      final quote = _quote(chunk, name, aliasesOf(name));
      if (quote.isEmpty) continue;
      seen.add(cid);
      sources.add({
        'chunk_id': cid,
        'quote': quote,
        'locator': _locator(chunk),
      });
    }
    return {
      'concept': Map<String, dynamic>.from(concept),
      'neighbors': neighbors('${concept['id']}'),
      'sources': sources,
    };
  }

  static Map<String, dynamic> _ref(Map<String, dynamic> c) => {
    'id': c['id'],
    'name': c['name'],
    'category': c['category'] ?? '',
    'camp': c['camp'] ?? 'primary',
  };

  /// 两个概念之间的最短链路（无向 BFS）+ 每一步的真实原文出处。
  ///
  /// 教学上最常用的问法是「A 是怎么推到 B 的」，而图谱只给了散点关系。
  /// 这里在既有边上跑 BFS（层数优先；边类型是语义标注不是「难易度」，
  /// 加权反而会绕更远），**每条边都必须有真实分片出处**，没有出处的边
  /// 不参与连通。查不到就 `found=false`，绝不编造中间概念。
  static Future<Map<String, dynamic>> path(
    String fromNameOrId,
    String toNameOrId, {
    int maxHops = 6,
  }) async {
    final a = byName(fromNameOrId);
    final b = byName(toNameOrId);
    if (a == null || b == null) {
      return {
        'found': false,
        'from': null,
        'to': null,
        'hops': 0,
        'steps': <dynamic>[],
      };
    }
    final base = {'from': _ref(a), 'to': _ref(b)};
    final start = '${a['id']}';
    final goal = '${b['id']}';
    if (start == goal) {
      return {...base, 'found': true, 'hops': 0, 'steps': <dynamic>[]};
    }

    final adj = <String, List<(String, Map<String, dynamic>)>>{};
    for (final r in OfflineContent.conceptRelations) {
      if ('${r['source'] ?? ''}'.isEmpty) continue; // 无出处边不参与
      final from = '${r['from']}';
      final to = '${r['to']}';
      adj.putIfAbsent(from, () => []).add((to, r));
      adj.putIfAbsent(to, () => []).add((from, r));
    }

    final prev = <String, (String, Map<String, dynamic>)>{};
    final seen = <String>{start};
    var frontier = <String>[start];
    var hops = 0;
    while (frontier.isNotEmpty && hops < maxHops) {
      hops++;
      final next = <String>[];
      var hit = false;
      for (final cur in frontier) {
        for (final edge in adj[cur] ?? const []) {
          final nid = edge.$1;
          if (seen.contains(nid)) continue;
          seen.add(nid);
          prev[nid] = (cur, edge.$2);
          if (nid == goal) {
            hit = true;
            break;
          }
          next.add(nid);
        }
        if (hit) break;
      }
      if (hit) break;
      frontier = next;
    }
    if (!prev.containsKey(goal)) {
      return {...base, 'found': false, 'hops': 0, 'steps': <dynamic>[]};
    }

    final chain = <(String, Map<String, dynamic>)>[];
    var node = goal;
    while (node != start) {
      final step = prev[node]!;
      chain.add(step);
      node = step.$1;
    }
    final ordered = chain.reversed.toList();

    final steps = <Map<String, dynamic>>[];
    for (final item in ordered) {
      final frm = item.$1;
      final rel = item.$2;
      final to = '${rel['from']}' == frm ? '${rel['to']}' : '${rel['from']}';
      final head = OfflineContent.concept(frm);
      final tail = OfflineContent.concept(to);
      final step = <String, dynamic>{
        'from': head == null ? {'id': frm, 'name': frm} : _ref(head),
        'to': tail == null ? {'id': to, 'name': to} : _ref(tail),
        'type': rel['type'] ?? '',
        'label': rel['label'] ?? '',
        'note': rel['note'] ?? '',
        'source': rel['source'] ?? '',
        'quote': '',
        'locator': <String, dynamic>{},
      };
      final cid = '${rel['source'] ?? ''}';
      if (cid.isNotEmpty) {
        await OfflineContent.ensureChunkForId(cid);
        final chunk = OfflineContent.chunk(cid);
        if (chunk != null) {
          step['locator'] = _locator(chunk);
          for (final name in ['${step['from']['name']}', '${step['to']['name']}']) {
            final q = _quote(chunk, name, aliasesOf(name));
            if (q.isNotEmpty) {
              step['quote'] = q;
              break;
            }
          }
        }
      }
      steps.add(step);
    }

    return {...base, 'found': true, 'hops': steps.length, 'steps': steps};
  }
}
