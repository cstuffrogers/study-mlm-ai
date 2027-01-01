// 使用情况上报的学习数据快照（D317）。
//
// 原则：
//   · 只取「学习行为」文档：对话、答题流水、测试、掌握度、进度、学情信号、
//     勋章、笔记索引、学习计划、写作草稿/提交；**绝不包含 settings**
//     （里面有 LLM API Key 等配置）与云端身份/备份配置；
//   · 所有字符串先走 CloudAnalysisPayload.sanitize（邮箱/链接/证件号/手机号）；
//   · 请求体有上限，超出时从最早的数据开始裁，优先保留最近行为。
import 'dart:convert';

import '../../offline/local_db.dart';
import 'cloud_analysis.dart';

class UsageSnapshot {
  UsageSnapshot._();

  /// 单次上报的请求体预算（UTF-8 字节）。uniCloud 请求体过大时会失败，
  /// 留出余量给事件与元信息。
  static const int maxSnapshotBytes = 780 * 1024;

  static Map<String, dynamic> build() {
    final snapshot = <String, dynamic>{
      'route_id': LocalDb.routeId,
      'dialogues': _dialogues(),
      'attempts': _list(LocalDb.attempts, max: 1500),
      'tests': _map(LocalDb.tests, max: 300),
      'mastery': _map(LocalDb.mastery),
      'progress': _map(LocalDb.progress),
      'signals': _list(LocalDb.signals, max: 500),
      'badges': _map(LocalDb.badges),
      'notes_index': _sanitizeAny(LocalDb.notesIndex),
      'plans': _sanitizeAny(LocalDb.plans),
      'writing_drafts': _map(LocalDb.writingDrafts, max: 100),
      'writing_submissions': _list(LocalDb.writingSubmissions, max: 100),
    };
    return _shrinkToFit(snapshot);
  }

  static List<dynamic> _dialogues() {
    final entries = LocalDb.dialogues.values.toList();
    // 保留最近的对话（LocalDb 文档按插入顺序，最新在后）。
    final start = entries.length > 150 ? entries.length - 150 : 0;
    final out = <dynamic>[];
    for (final raw in entries.sublist(start)) {
      if (raw is! Map) continue;
      final doc = raw.cast<String, dynamic>();
      final msgs = <Map<String, dynamic>>[];
      final rawMsgs = (doc['messages'] as List?) ?? const [];
      final mStart = rawMsgs.length > 300 ? rawMsgs.length - 300 : 0;
      for (final m in rawMsgs.sublist(mStart)) {
        if (m is! Map) continue;
        final mm = m.cast<String, dynamic>();
        if (mm['blocked'] == true || mm['role'] == 'blocked') continue;
        msgs.add({
          'role': '${mm['role'] ?? ''}',
          'content': CloudAnalysisPayload.sanitize('${mm['content'] ?? ''}'),
          if (mm['mode'] != null) 'mode': '${mm['mode']}',
          if (mm['message_seq'] != null) 'message_seq': mm['message_seq'],
          if (mm['created_at'] != null) 'created_at': '${mm['created_at']}',
        });
      }
      out.add({
        'id': '${doc['id'] ?? ''}',
        'title': CloudAnalysisPayload.sanitize('${doc['title'] ?? ''}'),
        if (doc['current_mode'] != null)
          'current_mode': '${doc['current_mode']}',
        'created_at': '${doc['created_at'] ?? ''}',
        if (doc['updated_at'] != null) 'updated_at': '${doc['updated_at']}',
        'messages': msgs,
      });
    }
    return out;
  }

  static List<dynamic> _list(List<dynamic> raw, {int? max}) {
    final start = max != null && raw.length > max ? raw.length - max : 0;
    return [for (final e in raw.sublist(start)) _sanitizeAny(e)];
  }

  static Map<String, dynamic> _map(Map<String, dynamic> raw, {int? max}) {
    final entries = raw.entries.toList();
    final start = max != null && entries.length > max
        ? entries.length - max
        : 0;
    return {
      for (final e in entries.sublist(start))
        e.key: _sanitizeAny(e.value),
    };
  }

  static dynamic _sanitizeAny(dynamic v) {
    if (v is String) return CloudAnalysisPayload.sanitize(v);
    if (v is Map) {
      return {
        for (final e in v.entries)
          '${e.key}': _sanitizeAny(e.value),
      };
    }
    if (v is List) return [for (final e in v) _sanitizeAny(e)];
    if (v is num || v is bool || v == null) return v;
    return CloudAnalysisPayload.sanitize('$v');
  }

  static Map<String, dynamic> _shrinkToFit(Map<String, dynamic> snapshot) {
    int size() => utf8.encode(jsonEncode(snapshot)).length;
    var bytes = size();
    if (bytes <= maxSnapshotBytes) return snapshot;

    // 先裁对话 / 答题 / 提交等列表的最旧项；仍超再裁小的 map。
    const listKeys = [
      'dialogues',
      'attempts',
      'signals',
      'writing_submissions',
      'writing_drafts',
      'tests',
    ];
    const mapKeys = ['badges', 'plans', 'progress', 'mastery'];
    var changed = true;
    while (bytes > maxSnapshotBytes && changed) {
      changed = false;
      for (final k in listKeys) {
        final v = snapshot[k];
        if (v is List && v.length > 1) {
          // 每次至少去掉四分之一，避免超大数据时循环过久。
          final drop = (v.length ~/ 4).clamp(1, v.length - 1);
          v.removeRange(0, drop);
          changed = true;
          bytes = size();
          if (bytes <= maxSnapshotBytes) break;
        } else if (v is Map && v.length > 1) {
          final drop = (v.length ~/ 4).clamp(1, v.length - 1);
          final keys = v.keys.take(drop).toList();
          for (final kk in keys) {
            v.remove(kk);
          }
          changed = true;
          bytes = size();
          if (bytes <= maxSnapshotBytes) break;
        }
      }
      if (bytes <= maxSnapshotBytes) break;
      if (!changed) {
        for (final k in mapKeys) {
          final v = snapshot[k];
          if (v is Map && v.length > 1) {
            final drop = (v.length ~/ 4).clamp(1, v.length - 1);
            final keys = v.keys.take(drop).toList();
            for (final kk in keys) {
              v.remove(kk);
            }
            changed = true;
            bytes = size();
            if (bytes <= maxSnapshotBytes) break;
          }
        }
      }
      // 单条超长对话：只剩一个对话时继续从最早的聊天消息开始裁。
      if (!changed) {
        final ds = snapshot['dialogues'];
        if (ds is List) {
          for (final d in ds) {
            if (d is! Map) continue;
            final ms = d['messages'];
            if (ms is List && ms.length > 1) {
              final drop = (ms.length ~/ 4).clamp(1, ms.length - 1);
              ms.removeRange(0, drop);
              changed = true;
              bytes = size();
              if (bytes <= maxSnapshotBytes) break;
            }
          }
        }
      }
    }
    return snapshot;
  }
}
