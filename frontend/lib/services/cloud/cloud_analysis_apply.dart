// 云端分析结果落本机（D311 / Phase 2 收尾）。
//
// 口径：
//   · 服务端只返回证据与 `updates` 建议，**不直接覆盖**本机掌握度；
//   · 证据写回 `LocalDb.signals`（带脱敏后的 quote / dialogue_id / message_seq），
//     让第三阶段「你在这说过什么」与本地 root cause 都能继续复用；
//   · 按 `(node_id, dialogue_id, message_seq, level)` 去重：同一段对话在本地
//     已经记过证据时不会重复记一遍；
//   · 掌握度合并继续遵守本地「只升不降」：只有服务端建议值高于当前
//     `basis.dialogue` 才调用 `LocalMastery.upsert` 重算分数，避免云端把
//     本机刚刚通过测验提上去的掌握度压低。
import '../../offline/local_evidence.dart';
import '../../offline/local_mastery.dart';
import '../../offline/local_db.dart';

class CloudAnalysisApplyResult {
  const CloudAnalysisApplyResult({
    this.signalsAdded = 0,
    this.signalsSkipped = 0,
    this.masteryUpdated = 0,
    this.masterySkipped = 0,
  });

  final int signalsAdded;
  final int signalsSkipped;
  final int masteryUpdated;
  final int masterySkipped;
}

class CloudAnalysisApply {
  CloudAnalysisApply._();

  static String _signalKey(Map raw) =>
      '${raw['node_id'] ?? ''}|${raw['dialogue_id'] ?? ''}|'
      '${raw['message_seq'] ?? ''}|${raw['level'] ?? ''}|dialogue';

  static double _asDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 0.0;
  }

  /// 把一次云端分析响应合并进本机学情。返回新增/跳过计数。
  static Future<CloudAnalysisApplyResult> apply(
    String routeId,
    Map<String, dynamic> data,
  ) async {
    await LocalDb.ensure();
    await LocalMastery.migrateSharedNodes();

    final rawEvidence = (data['evidence'] as List?) ?? const [];
    final rawUpdates = (data['updates'] as List?) ?? const [];

    return LocalDb.write(() async {
      final existing = <String>{
        for (final s in LocalDb.signals)
          if (s is Map) _signalKey(s),
      };
      var added = 0;
      var skipped = 0;
      for (final item in rawEvidence) {
        if (item is! Map) continue;
        final nodeId = '${item['node_id'] ?? ''}'.trim();
        if (nodeId.isEmpty) continue;
        final key = _signalKey(item);
        if (existing.contains(key)) {
          skipped++;
          continue;
        }
        existing.add(key);
        LocalDb.signals.add({
          'node_id': nodeId,
          'node_name': '${item['node_name'] ?? ''}',
          'signal_type': 'dialogue',
          'level': '${item['level'] ?? LocalEvidence.levelExposure}',
          'intensity': _asDouble(item['intensity']),
          'direction': '${item['direction'] ?? 'neutral'}',
          'source': 'dialogue',
          'dialogue_id': '${item['dialogue_id'] ?? ''}',
          'message_seq': item['message_seq'],
          'quote': '${item['quote'] ?? ''}',
          'created_at': '${item['created_at'] ?? ''}',
        });
        added++;
      }
      if (added > 0) await LocalDb.flushKey('signals');

      var updated = 0;
      var mSkipped = 0;
      for (final item in rawUpdates) {
        if (item is! Map) continue;
        final nodeId = '${item['node_id'] ?? ''}'.trim();
        final value = _asDouble(item['dialogue']);
        if (nodeId.isEmpty || value <= 0.0) {
          mSkipped++;
          continue;
        }
        final (normRoute, canon) = normalizeNodeScope(routeId, nodeId);
        final rec = LocalMastery.record(normRoute, canon);
        final basis =
            (rec['basis'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
        final current = _asDouble(basis['dialogue']);
        if (value <= current + 1e-9) {
          mSkipped++;
          continue;
        }
        // 与本地 `mergeIntoMastery` 同口径：只写 dialogue 分量并重算分数/等级。
        await LocalMastery.upsert(
          normRoute,
          canon,
          {'dialogue': round4(value.clamp(0.0, 0.5))},
          'dialogue',
        );
        updated++;
      }
      return CloudAnalysisApplyResult(
        signalsAdded: added,
        signalsSkipped: skipped,
        masteryUpdated: updated,
        masterySkipped: mSkipped,
      );
    });
  }
}
