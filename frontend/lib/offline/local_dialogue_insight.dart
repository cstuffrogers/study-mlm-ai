// 从对话证据回看「你在这说过什么」（D312 / Phase 3）。
//
// 口径：
//   · 只读 `LocalDb.signals` 里 `source == 'dialogue'` 的记录——也就是用户
//     自己在对话框里说过的话，不拿 AI 回答或原文选段当作用户理解；
//   · 按知识点归并（共享知识点归到同一 canonical 节点），界面只展示读者
//     可见的名称，不暴露内部 id；
//   · 每条原话保留 dialogue_id / message_seq，点一下能回到对话历史里那句话；
//   · 证据级别只做展示排序，不改掌握度——掌握度仍由 D309/D311 的只升不降
//     归并规则决定。
import 'local_concepts.dart';
import 'local_db.dart';
import 'local_evidence.dart';
import 'local_mastery.dart';
import 'offline_content.dart';

class LocalDialogueInsight {
  LocalDialogueInsight._();

  static const String statusApplication = 'application';
  static const String statusRecognition = 'recognition';
  static const String statusMisconception = 'misconception';
  static const String statusExposure = 'exposure';

  static const Map<String, String> statusLabels = {
    statusApplication: '能举例说明',
    statusRecognition: '能复述理解',
    statusMisconception: '出现过误解',
    statusExposure: '提到过',
  };

  /// 单条原话的级别标签（读者可见文案）。
  static String quoteLabel(String level, String direction) {
    if (level == LocalEvidence.levelApplication && direction == 'positive') {
      return '举例说明';
    }
    if (level == LocalEvidence.levelRecognition && direction == 'positive') {
      return '复述理解';
    }
    if (level == LocalEvidence.levelMisconception || direction == 'negative') {
      return '出现误解';
    }
    return '提问/提到';
  }

  static String _routeOf(String nodeId) {
    final node = OfflineContent.node(nodeId);
    final sid = '${node?['section_id'] ?? ''}';
    final route = '${OfflineContent.sectionMeta(sid)?['route_id'] ?? ''}';
    if (route.isNotEmpty) return route;
    return nodeRoute(nodeId);
  }

  static String _localNodeId(String canon, String routeId) {
    for (final nid in nodeFamily(canon)) {
      if (_routeOf(nid) == routeId) return nid;
    }
    return canon;
  }

  /// 按知识点归并对话证据，按「能举例 > 能复述 > 出现过误解 > 提到过」排序。
  ///
  /// [maxNodes] / [maxQuotes] 只限制返回展示量；为 0 表示不限制。
  static List<Map<String, dynamic>> byNode(
    String routeId, {
    int maxNodes = 5,
    int maxQuotes = 2,
  }) {
    final groups = <String, _Group>{};
    for (final raw in LocalDb.signals) {
      if (raw is! Map) continue;
      if ('${raw['source'] ?? ''}' != 'dialogue') continue;
      if ('${raw['signal_type'] ?? 'dialogue'}' != 'dialogue') continue;
      final rawId = '${raw['node_id'] ?? ''}'.trim();
      if (rawId.isEmpty) continue;
      final canon = canonicalNodeId(rawId);
      final family = nodeFamily(canon);
      if (!family.any((nid) => _routeOf(nid) == routeId)) continue;
      final localId = _localNodeId(canon, routeId);
      final node = OfflineContent.node(localId) ?? OfflineContent.node(canon);
      final name = '${node?['name'] ?? raw['node_name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final level = '${raw['level'] ?? LocalEvidence.levelExposure}';
      final direction = '${raw['direction'] ?? 'neutral'}';
      final quote = '${raw['quote'] ?? ''}'.trim();
      final dialogueId = '${raw['dialogue_id'] ?? ''}'.trim();
      final seqRaw = raw['message_seq'];
      final seq =
          seqRaw is int ? seqRaw : int.tryParse('${seqRaw ?? ''}') ?? -1;
      final createdAt = '${raw['created_at'] ?? ''}';

      final g = groups.putIfAbsent(
        canon,
        () => _Group(
          canon: canon,
          localId: localId,
          name: name,
          sectionId: '${node?['section_id'] ?? ''}',
        ),
      );
      final key = '$dialogueId|$seq|$level|$direction|$quote';
      if (!g.seen.add(key)) continue;
      g.total++;
      if (dialogueId.isNotEmpty) g.dialogueIds.add(dialogueId);
      if (level == LocalEvidence.levelApplication && direction == 'positive') {
        g.hasApplication = true;
      }
      if (level == LocalEvidence.levelRecognition && direction == 'positive') {
        g.hasRecognition = true;
      }
      if (level == LocalEvidence.levelMisconception || direction == 'negative') {
        g.hasMisconception = true;
      }
      if (createdAt.compareTo(g.latestAt) > 0) g.latestAt = createdAt;
      if (quote.isEmpty) continue;
      final dlg = LocalDb.dialogue(dialogueId);
      final titleRaw = '${dlg?['title'] ?? ''}'.trim();
      final title = titleRaw.isNotEmpty
          ? titleRaw
          : (quote.length > 24 ? quote.substring(0, 24) : quote);
      g.quotes.add(_Quote(
        quote: quote,
        level: level,
        direction: direction,
        dialogueId: dialogueId,
        messageSeq: seq,
        createdAt: createdAt,
        dialogueTitle: title,
      ));
    }

    final out = <Map<String, dynamic>>[];
    for (final g in groups.values) {
      String status;
      if (g.hasApplication) {
        status = statusApplication;
      } else if (g.hasRecognition) {
        status = statusRecognition;
      } else if (g.hasMisconception) {
        status = statusMisconception;
      } else {
        status = statusExposure;
      }
      g.quotes.sort((a, b) {
        final r = a.rank.compareTo(b.rank);
        if (r != 0) return r;
        final c = b.createdAt.compareTo(a.createdAt);
        if (c != 0) return c;
        return a.dialogueId.compareTo(b.dialogueId);
      });
      final picked = <Map<String, dynamic>>[];
      final seenQuotes = <String>{};
      for (final q in g.quotes) {
        if (!seenQuotes.add(q.quote)) continue;
        picked.add(q.toMap());
        if (maxQuotes > 0 && picked.length >= maxQuotes) break;
      }
      final section = OfflineContent.sectionMeta(g.sectionId);
      out.add({
        'node_id': g.localId,
        'node_name': g.name,
        'section_id': g.sectionId,
        'section_title': '${section?['title'] ?? ''}',
        'status': status,
        'status_label': statusLabels[status] ?? '提到过',
        'has_misconception': g.hasMisconception,
        'total': g.total,
        'dialogues': g.dialogueIds.length,
        'latest_at': g.latestAt,
        'quotes': picked,
      });
    }
    out.sort((a, b) {
      final r = _statusRank('${a['status']}').compareTo(
          _statusRank('${b['status']}'));
      if (r != 0) return r;
      final c = (b['total'] as int).compareTo(a['total'] as int);
      if (c != 0) return c;
      final l = '${b['latest_at']}'.compareTo('${a['latest_at']}');
      if (l != 0) return l;
      return '${a['node_name']}'.compareTo('${b['node_name']}');
    });
    if (maxNodes > 0 && out.length > maxNodes) {
      return out.sublist(0, maxNodes);
    }
    return out;
  }

  /// 概念详情用：把用户对话证据按概念对应的知识点过滤。
  ///
  /// 只认 `LocalConcepts.nodesFor` 的强映射（同名/原文别名，不做包含或同现）；
  /// 找不到对应知识点时返回空，界面不拿相邻概念的对话凑数。
  static List<Map<String, dynamic>> forConcept(
    String name, {
    int maxQuotes = 3,
  }) {
    final clean = name.trim();
    if (clean.isEmpty) return const [];
    final nodes = LocalConcepts.nodesFor(clean);
    if (nodes.isEmpty) return const [];
    final wanted = <String>{
      for (final n in nodes) canonicalNodeId('${n['id'] ?? ''}'),
    }..removeWhere((e) => e.isEmpty);
    if (wanted.isEmpty) return const [];
    final seen = <String>{};
    final picked = <_Quote>[];
    for (final raw in LocalDb.signals) {
      if (raw is! Map) continue;
      if ('${raw['source'] ?? ''}' != 'dialogue') continue;
      if ('${raw['signal_type'] ?? 'dialogue'}' != 'dialogue') continue;
      final id = '${raw['node_id'] ?? ''}'.trim();
      if (id.isEmpty || !wanted.contains(canonicalNodeId(id))) continue;
      final quote = '${raw['quote'] ?? ''}'.trim();
      if (quote.isEmpty) continue;
      final dialogueId = '${raw['dialogue_id'] ?? ''}'.trim();
      final seqRaw = raw['message_seq'];
      final seq =
          seqRaw is int ? seqRaw : int.tryParse('${seqRaw ?? ''}') ?? -1;
      final level = '${raw['level'] ?? LocalEvidence.levelExposure}';
      final direction = '${raw['direction'] ?? 'neutral'}';
      final createdAt = '${raw['created_at'] ?? ''}';
      final dedupeKey = '$dialogueId|$seq|$level|$direction|$quote';
      if (!seen.add(dedupeKey)) continue;
      final dlg = LocalDb.dialogue(dialogueId);
      final titleRaw = '${dlg?['title'] ?? ''}'.trim();
      final title = titleRaw.isNotEmpty
          ? titleRaw
          : (quote.length > 24 ? quote.substring(0, 24) : quote);
      picked.add(_Quote(
        quote: quote,
        level: level,
        direction: direction,
        dialogueId: dialogueId,
        messageSeq: seq,
        createdAt: createdAt,
        dialogueTitle: title,
      ));
    }
    picked.sort((a, b) {
      final r = a.rank.compareTo(b.rank);
      if (r != 0) return r;
      final c = b.createdAt.compareTo(a.createdAt);
      if (c != 0) return c;
      return a.dialogueId.compareTo(b.dialogueId);
    });
    final outTexts = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final q in picked) {
      if (!outTexts.add(q.quote)) continue;
      out.add(q.toMap());
      if (maxQuotes > 0 && out.length >= maxQuotes) break;
    }
    return out;
  }

  static int _statusRank(String status) {
    switch (status) {
      case statusApplication:
        return 0;
      case statusRecognition:
        return 1;
      case statusMisconception:
        return 2;
      default:
        return 3;
    }
  }
}

class _Group {
  _Group({
    required this.canon,
    required this.localId,
    required this.name,
    required this.sectionId,
  });

  final String canon;
  final String localId;
  final String name;
  final String sectionId;
  final Set<String> dialogueIds = <String>{};
  final Set<String> seen = <String>{};
  final List<_Quote> quotes = <_Quote>[];
  int total = 0;
  bool hasApplication = false;
  bool hasRecognition = false;
  bool hasMisconception = false;
  String latestAt = '';
}

class _Quote {
  _Quote({
    required this.quote,
    required this.level,
    required this.direction,
    required this.dialogueId,
    required this.messageSeq,
    required this.createdAt,
    required this.dialogueTitle,
  });

  final String quote;
  final String level;
  final String direction;
  final String dialogueId;
  final int messageSeq;
  final String createdAt;
  final String dialogueTitle;

  int get rank {
    if (level == LocalEvidence.levelApplication && direction == 'positive') {
      return 0;
    }
    if (level == LocalEvidence.levelRecognition && direction == 'positive') {
      return 1;
    }
    if (level == LocalEvidence.levelMisconception || direction == 'negative') {
      return 2;
    }
    return 3;
  }

  Map<String, dynamic> toMap() => {
        'quote': quote,
        'level': level,
        'direction': direction,
        'level_label': LocalDialogueInsight.quoteLabel(level, direction),
        'dialogue_id': dialogueId,
        'message_seq': messageSeq,
        'created_at': createdAt,
        'dialogue_title': dialogueTitle,
      };
}
