// 根因定位（D309 / Phase 1）：沿知识点依赖图找「最基础的那个未掌握缺口」。
//
// 与后端 `services/root_cause_service.py` 同口径：
//   · 对目标知识点求前置闭包，按 DAG 拓扑序从根往下扫描；
//   · 第一个未达门槛（未评估也算未达）的节点就是根因；
//   · 区分 unseen（从没测过）/ weak（测过未达标）/ misconception（对话证据
//     标了误解，由调用方传入）。
// 只读掌握度与依赖图，不写库；验证题复用离线题库（同章、有出处）。
import 'local_db.dart';
import 'local_mastery.dart';
import 'offline_content.dart';

class LocalRootCause {
  LocalRootCause._();

  static List<Map<String, dynamic>> unresolvedChain(
    Map<String, dynamic> mastery,
    List<String> targetIds, {
    double threshold = 0.8,
    Set<String> misconceptionIds = const {},
  }) {
    final nodes = OfflineContent.allNodes;
    final order = <String, int>{
      for (var i = 0; i < nodes.length; i++) '${nodes[i]['id']}': i,
    };
    final targets = [
      for (final t in targetIds)
        if (order.containsKey(t)) t,
    ];
    if (targets.isEmpty) return const [];

    // 前置闭包（节点自带 prerequisites）
    final closure = <String>{...targets};
    final stack = <String>[...targets];
    while (stack.isNotEmpty) {
      final cur = stack.removeLast();
      final pre = (OfflineContent.node(cur)?['prerequisites'] as List?) ?? const [];
      for (final p in pre) {
        final pid = '$p';
        if (!order.containsKey(pid) || !closure.add(pid)) continue;
        stack.add(pid);
      }
    }

    // 子边 + 入度，拓扑序按定义顺序稳定出堆
    final indeg = {for (final id in closure) id: 0};
    final children = {for (final id in closure) id: <String>[]};
    for (final id in closure) {
      final pre = (OfflineContent.node(id)?['prerequisites'] as List?) ?? const [];
      for (final p in pre) {
        final pid = '$p';
        if (!closure.contains(pid)) continue;
        children[pid]!.add(id);
        indeg[id] = indeg[id]! + 1;
      }
    }
    final ready = [
      for (final id in closure)
        if (indeg[id] == 0) id,
    ]..sort((a, b) => order[a]!.compareTo(order[b]!));
    final topo = <String>[];
    while (ready.isNotEmpty) {
      final cur = ready.removeAt(0);
      topo.add(cur);
      for (final nxt in children[cur]!) {
        indeg[nxt] = indeg[nxt]! - 1;
        if (indeg[nxt] == 0) {
          ready.add(nxt);
          ready.sort((a, b) => order[a]!.compareTo(order[b]!));
        }
      }
    }
    if (topo.length < closure.length) {
      final rest = closure.difference(topo.toSet()).toList()
        ..sort((a, b) => order[a]!.compareTo(order[b]!));
      topo.addAll(rest);
    }

    final out = <Map<String, dynamic>>[];
    for (final id in topo) {
      final rec = mastery[id];
      final hasRec = rec is Map;
      final score = hasRec ? dnum(rec['score']) : 0.0;
      if (hasRec && score >= threshold) continue;
      final node = OfflineContent.node(id);
      final kind = misconceptionIds.contains(id)
          ? 'misconception'
          : (!hasRec ? 'unseen' : 'weak');
      out.add({
        'node_id': id,
        'name': '${node?['name'] ?? id}',
        'section_id': '${node?['section_id'] ?? ''}',
        'score': round4(score),
        'level': hasRec ? '${rec['level'] ?? 'unseen'}' : 'unseen',
        'kind': kind,
      });
    }
    return out;
  }

  static Map<String, dynamic>? diagnose(
    Map<String, dynamic> mastery,
    List<String> targetIds, {
    double threshold = 0.8,
    Set<String> misconceptionIds = const {},
  }) {
    final chain = unresolvedChain(
      mastery,
      targetIds,
      threshold: threshold,
      misconceptionIds: misconceptionIds,
    );
    return chain.isEmpty ? null : chain.first;
  }

  /// 从对话证据里取出「被标为误解」的节点（只读 `LocalDb.signals`）。
  static Set<String> misconceptionNodes() {
    final out = <String>{};
    for (final s in LocalDb.signals) {
      if (s is! Map) continue;
      if ('${s['direction'] ?? ''}' != 'negative') continue;
      final id = '${s['node_id'] ?? ''}';
      if (id.isNotEmpty) out.add(id);
    }
    return out;
  }

  /// 根因验证题：复用离线题库里该知识点的第一道同章、有出处的题。
  /// 没有可用的题就返回 null（不硬凑）。
  static Future<Map<String, dynamic>?> validationQuestion(String nodeId) async {
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
    final node = OfflineContent.node(nodeId);
    if (node == null) return null;
    final sectionId = '${node['section_id'] ?? ''}';
    if (sectionId.isEmpty) return null;
    for (final it in OfflineContent.quizItems(sectionId)) {
      if ('${it['node_id'] ?? ''}' != nodeId) continue;
      if ('${it['source_chunk_id'] ?? ''}'.trim().isEmpty) continue;
      if (it['trial_only'] == true) continue;
      if ('${it['authority_status'] ?? 'reviewed'}' != 'reviewed') continue;
      final id = '${it['id'] ?? ''}';
      if (id.isEmpty) continue;
      return {
        'node_id': nodeId,
        'node_name': '${node['name'] ?? ''}',
        'section_id': sectionId,
        'item_id': id,
      };
    }
    return null;
  }
}
