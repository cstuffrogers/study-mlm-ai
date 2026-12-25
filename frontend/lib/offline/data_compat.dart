// 升级兼容闸门 + 本机数据备份/恢复。
//
// 设计红线（改动前先读）：
//   · 升级只做**加法**：补默认字段、补新键；绝不删除、绝不重命名、绝不清空；
//   · 每次启动跑一遍 run()，必须幂等——第二遍不能再改动任何东西；
//   · 备份/恢复只覆盖同名记录，**不删除**备份里没有的数据；
//   · API Key 默认不进备份（导出即字符串，容易外泄），用户显式勾选才带；
//   · 备份格式带 format 版本号，将来格式变化要能在 import 里识别并兼容。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_meta.dart';
import '../services/book_import/imported_books.dart';
import '../services/llm_config_store.dart';
import 'data_digest.dart';
import 'local_db.dart';
import 'local_store_keys.dart';

class DataCompat {
  DataCompat._();

  /// 本机数据格式版本。升级时只在需要迁移时 +1。
  ///
  /// v3：备份里多了 `imported`（用户自己导入的书：元数据 + 正文）。
  /// 加这一节不需要迁移本机老数据，但**必须**让 v2 客户端拒绝恢复 v3 备份，
  /// 否则「恢复完书不见了」——v2 不认识这一节，会静默丢掉。
  static const int schema = 3;

  static const int backupFormat = 1;

  /// 启动时调用一次。幂等。
  static Future<void> run() async {
    await LocalDb.ensure();
    await _normalizeDialogues();
    final known = LocalDb.settings['data_schema'];
    if (known is! int || known < schema) {
      // 1 号是「首个正式发布」的隐式版本（没有登记过）。
      LocalDb.settings['data_schema'] = schema;
      LocalDb.settings['data_schema_updated_at'] = _nowIso();
      await LocalDb.flushKey('settings');
      debugPrint('DataCompat: 本机数据已登记到 schema=$schema（未删除任何数据）');
    }
    // 给已有密钥的老用户补一份独立副本（幂等）：这一份不进 settings 大文档，
    // 那份文档读坏时 AI 配置能自愈，用户不用重新填一遍（D174）。
    await LlmConfigStore.ensureShadow();
    // 日/夜模式：旧版只有阅读器独立的 reader_night，升级到全局模式后
    // 把它迁移成 off_ui_mode 的初值（只在新键不存在时做一次，幂等，不删旧键）。
    await _migrateUiMode();
  }

  static Future<void> _migrateUiMode() async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return;
    if (prefs.containsKey(LocalStoreKeys.uiMode)) return;
    if (!prefs.containsKey(LocalStoreKeys.readerNight)) return;
    final legacy = prefs.getBool(LocalStoreKeys.readerNight) ?? false;
    await prefs.setBool(LocalStoreKeys.uiMode, legacy);
  }

  /// 老版本写下的消息可能缺 mode / created_at；补默认值即可，
  /// 不动正文、不动时间戳、不删任何一条消息。
  static Future<void> _normalizeDialogues() async {
    var touched = false;
    for (final entry in LocalDb.dialogues.entries) {
      final doc = entry.value;
      if (doc is! Map) continue;
      final msgs = doc['messages'];
      if (msgs is! List) continue;
      for (final m in msgs) {
        if (m is! Map) continue;
        if (!m.containsKey('mode')) {
          m['mode'] = doc['current_mode'] ?? 'explain';
          touched = true;
        }
        if (!m.containsKey('created_at')) {
          m['created_at'] = doc['created_at'] ?? '';
          touched = true;
        }
      }
    }
    if (touched) await LocalDb.flushKey('dialogues');
  }

  // ------------------------------------------------------- 本机数据统计 / 备份
  /// 界面上「本机数据」那一屏的数字，全部现算，不做缓存。
  ///
  /// 注意：这里只有统计与导出/恢复，**没有**「体检」功能（D193 把功能中心里
  /// 那句「数据体检」的副标题改掉了），注释别再写成体检。
  static Future<Map<String, int>> stats() async {
    await LocalDb.ensure();
    var messages = 0;
    for (final d in LocalDb.dialogues.values) {
      if (d is Map && d['messages'] is List) {
        messages += (d['messages'] as List).length;
      }
    }
    var masteryNodes = 0;
    for (final r in LocalDb.mastery.values) {
      if (r is Map) masteryNodes += r.length;
    }
    final reader = await _readerValues();
    var notes = 0;
    var bookmarks = 0;
    var highlights = 0;
    // 按**著作名**去重：同一部书可能同时有「整本」与多个「本章范围」的阅读记录键
    // （`reader_书_last`、`reader_书@sec_X_last`…），按键计数会把一本书记成两三四本。
    final readWorks = <String>{};
    for (final e in reader.entries) {
      final key = e.key;
      final value = e.value;
      int countOf(String suffix) {
        if (!key.endsWith('_$suffix')) return 0;
        if (value is! String || value.isEmpty) return 0;
        try {
          final list = jsonDecode(value);
          return list is List ? list.length : 0;
        } catch (_) {
          return 0;
        }
      }

      notes += countOf(LocalStoreKeys.readerNotes);
      bookmarks += countOf(LocalStoreKeys.readerBookmarks);
      highlights += countOf(LocalStoreKeys.readerHighlights);
      if (key.endsWith('_${LocalStoreKeys.readerLastPage}')) {
        final page = value is int ? value : int.tryParse('$value');
        if (page != null && page > 0) {
          final work = LocalStoreKeys.readerWorkOf(key);
          if (work != null) readWorks.add(work);
        }
      }
    }
    return {
      'dialogues': LocalDb.dialogues.length,
      'messages': messages,
      'attempts': LocalDb.attempts.length,
      'tests': LocalDb.tests.length,
      'mastery_nodes': masteryNodes,
      'badges': LocalDb.badges.length,
      'notes': notes,
      'bookmarks': bookmarks,
      'highlights': highlights,
      'read_works': readWorks.length,
      'llm_configured':
          (LocalDb.settings['llm_config'] is Map) && _hasApiKey() ? 1 : 0,
    };
  }

  static bool _hasApiKey() {
    final cfg = LocalDb.settings['llm_config'];
    if (cfg is! Map) return false;
    final k = cfg['LLM_API_KEY'];
    return k is String && k.isNotEmpty;
  }

  // ---------------------------------------------------------------- 导出
  /// 导出为 JSON 字符串。includeApiKey=false 时抹掉密钥（默认）。
  static Future<String> exportJson({bool includeApiKey = false}) async {
    await LocalDb.ensure();
    Map<String, dynamic> settings =
        jsonDecode(jsonEncode(LocalDb.settings)) as Map<String, dynamic>;
    if (!includeApiKey) {
      final cfg = settings['llm_config'];
      if (cfg is Map) {
        final copy = Map<String, dynamic>.from(cfg);
        copy.remove('LLM_API_KEY');
        settings['llm_config'] = copy;
      }
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'xxmz',
      'format': backupFormat,
      'data_schema': schema,
      'client_version': AppMeta.clientVersion,
      'user_id': LocalDb.userId,
      'route_id': LocalDb.routeId,
      'exported_at': _nowIso(),
      'docs': {
        LocalStoreKeys.mastery: LocalDb.mastery,
        LocalStoreKeys.progress: LocalDb.progress,
        LocalStoreKeys.attempts: LocalDb.attempts,
        LocalStoreKeys.tests: LocalDb.tests,
        LocalStoreKeys.dialogues: LocalDb.dialogues,
        LocalStoreKeys.settings: settings,
        LocalStoreKeys.signals: LocalDb.signals,
        LocalStoreKeys.badges: LocalDb.badges,
        // 学习成长包（spec 002）：笔记索引 / 学习计划 / 写作草稿与批改记录。
        // 这些也是用户数据，且本机是唯一副本，备份必须带上。
        LocalStoreKeys.notesIndex: LocalDb.notesIndex,
        LocalStoreKeys.plans: LocalDb.plans,
        LocalStoreKeys.writingDrafts: LocalDb.writingDrafts,
        LocalStoreKeys.writingSubmissions: LocalDb.writingSubmissions,
      },
      // 用户自己导入的书：章节正文在本机、没有别处的副本，不带上等于丢书。
      'imported': await ImportedBooks.exportForBackup(),
      'reader': (await _readerValues())
        ..removeWhere((k, v) => v == null || (v is String && v.isEmpty)),
      'tts': await _ttsValues(),
    });
  }

  // ---------------------------------------------------------------- 恢复
  /// 合并恢复：同名记录以备份为准，备份里没有的本机数据**原样保留**。
  /// 返回各项恢复条数；解析失败抛 [FormatException]。
  static Future<Map<String, int>> importJson(String raw,
      {bool keepCurrentApiKey = true,
      bool newestWins = false,
      Map<String, String>? readerBase}) async {
    await LocalDb.ensure();
    final Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } catch (e) {
      throw FormatException('不是合法的 JSON：$e');
    }
    if (parsed is! Map) throw const FormatException('备份文件顶层必须是对象');
    if (parsed['app'] != null && parsed['app'] != 'xxmz') {
      throw const FormatException('这不是本软件的备份文件');
    }
    final format = parsed['format'];
    if (format is int && format > backupFormat) {
      throw FormatException('备份格式 v$format 比本版本（v$backupFormat）新，请先升级软件');
    }
    // D159：数据结构版本同样不可高于本版本——否则新版写下的新增字段会被
    // 老代码静默丢弃（老代码不认识、merge 不进去，也不报错）。
    final bSchema = parsed['data_schema'];
    if (bSchema is int && bSchema > DataCompat.schema) {
      throw FormatException(
          '备份数据结构 v$bSchema 比本版本（v$schema）新，请先升级软件再恢复');
    }

    final counts = <String, int>{};
    final docs = parsed['docs'];
    if (docs is Map) {
      counts.addAll(_mergeDocs(docs.cast<String, dynamic>(),
          keepCurrentApiKey: keepCurrentApiKey, newestWins: newestWins));
    }
    final reader = parsed['reader'];
    if (reader is Map || readerBase != null) {
      final prefs = await _prefsOrNull();
      final incoming =
          reader is Map ? reader.cast<String, dynamic>() : <String, dynamic>{};
      var n = 0;
      if (prefs != null) {
        final keys = <String>{};
        keys.addAll(incoming.keys);
        keys.addAll(readerBase?.keys ?? const <String>[]);
        for (final k in prefs.getKeys()) {
          if (k.startsWith(LocalStoreKeys.readerPrefix)) keys.add(k);
        }
        for (final key in keys) {
          if (LocalStoreKeys.readerWorkOf(key) == null) continue;
          final hasLocal = prefs.containsKey(key);
          final localVal = prefs.get(key);
          final hasRemote = incoming.containsKey(key);
          final remoteVal = incoming[key];
          if (readerBase == null) {
            // 手动从文件恢复：同名键以备份为准（保持既有口径）
            if (!hasRemote || remoteVal == null) continue;
            if (remoteVal is int) {
              await prefs.setInt(key, remoteVal);
            } else if (remoteVal is double) {
              await prefs.setDouble(key, remoteVal);
            } else {
              await prefs.setString(key, '$remoteVal');
            }
            n++;
            continue;
          }
          // 云同步 3-way 合并：以上次同步时的摘要为基线，只把对侧真正改动的
          // 内容带过来；两侧同时改动的列表（标注明细）做并集，不丢任何一边。
          const absent = 'absent';
          final baseHash = readerBase[key] ?? absent;
          final localHash =
              hasLocal ? digestStoredValue(localVal) : absent;
          final remoteHash =
              hasRemote && remoteVal != null ? digestStoredValue(remoteVal) : absent;
          final localChanged = localHash != baseHash;
          final remoteChanged = remoteHash != baseHash;
          if (!remoteChanged) continue;
          if (!localChanged) {
            // 本机自上次同步没动过：以云端为准（含云端删除）
            if (!hasRemote || remoteVal == null) {
              if (hasLocal) {
                await prefs.remove(key);
                n++;
              }
            } else {
              if (localHash == remoteHash) continue;
              if (remoteVal is int) {
                await prefs.setInt(key, remoteVal);
              } else if (remoteVal is double) {
                await prefs.setDouble(key, remoteVal);
              } else {
                await prefs.setString(key, '$remoteVal');
              }
              n++;
            }
            continue;
          }
          // 两侧都改过：列表做并集，标量保持本机（随后会上传本机版本）
          if (hasRemote && remoteVal != null) {
            final merged = _mergeReaderList(localVal, hasLocal, remoteVal);
            if (merged != null && merged.$2) {
              final v = merged.$1;
              if (v is int) {
                await prefs.setInt(key, v);
              } else if (v is double) {
                await prefs.setDouble(key, v);
              } else {
                await prefs.setString(key, '$v');
              }
              n++;
            }
          }
        }
      }
      counts['reader_keys'] = n;
    }
    final imported = parsed['imported'];
    if (imported is Map) {
      final n = await ImportedBooks.importFromBackup(
          imported.cast<String, dynamic>());
      if (n > 0) counts['imported_books'] = n;
    }
    final tts = parsed['tts'];
    if (tts is Map) {
      final prefs = await _prefsOrNull();
      var n = 0;
      for (final e in tts.entries) {
        final key = '${e.key}';
        if (key != LocalStoreKeys.ttsPreset && key != LocalStoreKeys.ttsVoice) continue;
        if (prefs != null) {
          await prefs.setString(key, '${e.value}');
          n++;
        }
      }
      counts['tts_keys'] = n;
    }
    await LocalDb.flush();
    // 恢复完后补一份密钥冗余副本：备份里带了 API Key 时，这份副本也要立刻种上，
    // 否则「先恢复、后又碰上设置文档读坏」还是会丢一次。
    await LlmConfigStore.ensureShadow();
    return counts;
  }

  /// 两侧都改过的原文标注列表做并集（按规范化 JSON 去重）。
  /// 返回 (新值, 是否有变化)；不是列表时返回 null 表示保持本机。
  static (Object?, bool)? _mergeReaderList(
      Object? local, bool hasLocal, Object? remote) {
    List<dynamic>? asList(Object? v) {
      try {
        final decoded = v is String ? jsonDecode(v) : v;
        return decoded is List ? decoded : null;
      } catch (_) {
        return null;
      }
    }

    final r = asList(remote);
    if (r == null) return null;
    final l = hasLocal ? asList(local) : <dynamic>[];
    if (l == null) return null;
    final before = digestJson(l);
    final merged = List<dynamic>.from(l);
    final seen = merged.map(canonicalJson).toSet();
    for (final item in r) {
      final key = canonicalJson(item);
      if (seen.add(key)) merged.add(item);
    }
    if (digestJson(merged) == before) return (local, false);
    return (jsonEncode(merged), true);
  }

  /// 记录级时间比较：返回 >0 表示 a 比 b 新；无法比较返回 0。
  static int _compareRecordTime(dynamic a, dynamic b) {
    if (a == null || b == null) return 0;
    if (a is num && b is num) return a.compareTo(b);
    final da = DateTime.tryParse('$a');
    final db = DateTime.tryParse('$b');
    if (da != null && db != null) {
      return da.toUtc().compareTo(db.toUtc());
    }
    return '$a'.compareTo('$b');
  }

  static dynamic _recordTime(Map record) {
    for (final k in const [
      'updated_at',
      'saved_at',
      'last_updated',
      'awarded_at',
      'created_at',
      'createdAt',
      'ts',
      'at',
    ]) {
      final v = record[k];
      if (v != null && '$v'.isNotEmpty) return v;
    }
    return null;
  }

  /// 云端合并模式：云端记录时间更新才覆盖本机；时间相同/缺失时保留本机。
  static bool _incomingNewer(Object? existing, Map incoming) {
    if (existing is! Map) return true;
    final a = _recordTime(incoming);
    final b = _recordTime(existing);
    if (a == null || b == null) return false;
    return _compareRecordTime(a, b) > 0;
  }

  /// 原文阅读数据的字段摘要（云同步 3-way 基线，键 -> 摘要）。
  static Future<Map<String, String>> readerDigests() async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return {};
    return {
      for (final k in prefs.getKeys())
        if (k.startsWith(LocalStoreKeys.readerPrefix) &&
            LocalStoreKeys.readerWorkOf(k) != null)
          k: digestStoredValue(prefs.get(k)),
    };
  }

  static Map<String, int> _mergeDocs(Map<String, dynamic> docs,
      {required bool keepCurrentApiKey, bool newestWins = false}) {
    final counts = <String, int>{};
    // 单层对象文档：只合并 Map 条目（非对象条目静默丢弃，防止备份把
    // 对话/测验文档里的既有记录整体换成非法值）。
    void mergeMap(String key, Map<String, dynamic> current, Object? incoming) {
      if (incoming is! Map) return;
      for (final e in incoming.entries) {
        if (e.value is! Map) continue;
        // 字段级合并：同名记录以备份为准，但备份记录里缺失的字段保留本地
        // 已有值，避免旧备份（缺新字段）整体覆盖把本地字段清空。
        // newestWins（云同步）：记录带时间戳时，只有云端更新才覆盖本机。
        final existing = current[e.key];
        final inc = e.value.cast<String, dynamic>();
        if (existing is Map) {
          final ex = existing.cast<String, dynamic>();
          current[e.key] = (!newestWins || _incomingNewer(existing, inc))
              ? {...ex, ...inc}
              : {...inc, ...ex};
        } else {
          current[e.key] = e.value;
        }
      }
      counts[key] = incoming.length;
    }

    /// 两层文档（routeId -> {nodeId / sectionId: 记录}）必须**逐条合并**：
    /// 直接 addAll 会把整条路线的旧记录盖掉，造成「恢复一次丢了一条线」。
    ///
    /// 防御：备份可能被篡改/伪造。`inner` 不是 Map 时**跳过**而不是照单覆盖——
    /// 否则一个字符串就能把某条路线的整份掌握/进度文档盖成垃圾，后续读取整线失效。
    void mergeNested(String key, Map<String, dynamic> current, Object? incoming) {
      if (incoming is! Map) return;
      var added = 0;
      for (final e in incoming.entries) {
        final route = '${e.key}';
        final inner = e.value;
        if (inner is! Map) continue; // 非对象条目丢弃，保护既有路线文档
        final existing = current[route];
        if (existing is Map) {
          // 逐条字段级合并：同名节点记录以备份为准，但备份缺失的字段保留
          // 本地已有值，避免旧备份把新字段整体覆盖掉。
          final merged = Map<String, dynamic>.from(existing);
          for (final r in inner.entries) {
            final ex = merged[r.key];
            if (r.value is Map) {
              final inc = r.value.cast<String, dynamic>();
              if (ex is Map) {
                final exMap = ex.cast<String, dynamic>();
                merged[r.key] = (!newestWins || _incomingNewer(ex, inc))
                    ? {...exMap, ...inc}
                    : {...inc, ...exMap};
              } else {
                merged[r.key] = r.value;
              }
            }
          }
          current[route] = merged;
        } else {
          current[route] = inner;
        }
        added += inner.length;
      }
      counts[key] = added;
    }

    mergeNested(LocalStoreKeys.mastery, LocalDb.mastery, docs[LocalStoreKeys.mastery]);
    mergeNested(LocalStoreKeys.progress, LocalDb.progress,
        docs[LocalStoreKeys.progress]);
    mergeMap(LocalStoreKeys.tests, LocalDb.tests, docs[LocalStoreKeys.tests]);
    mergeMap(
        LocalStoreKeys.dialogues, LocalDb.dialogues, docs[LocalStoreKeys.dialogues]);

    mergeMap(LocalStoreKeys.badges, LocalDb.badges, docs[LocalStoreKeys.badges]);
    mergeMap(
        LocalStoreKeys.notesIndex, LocalDb.notesIndex, docs[LocalStoreKeys.notesIndex]);
    mergeMap(LocalStoreKeys.plans, LocalDb.plans, docs[LocalStoreKeys.plans]);
    mergeMap(LocalStoreKeys.writingDrafts, LocalDb.writingDrafts,
        docs[LocalStoreKeys.writingDrafts]);

    final settingsIn = docs[LocalStoreKeys.settings];
    if (settingsIn is Map) {
      final incoming = settingsIn.cast<String, dynamic>();
      // 备份里默认没有密钥：保留本机现有的，避免「恢复一次把 API 配好又丢了」
      final localCfg = LocalDb.settings['llm_config'];
      if (newestWins) {
        // 云同步：本机已有设置优先，云端只补齐本机缺的键/字段
        // （避免别的设备较旧的界面偏好盖掉本机刚改的设置）
        for (final e in incoming.entries) {
          final localVal = LocalDb.settings[e.key];
          if (localVal == null) {
            LocalDb.settings[e.key] = e.value;
          } else if (localVal is Map && e.value is Map) {
            LocalDb.settings[e.key] = {
              ...e.value.cast<String, dynamic>(),
              ...localVal.cast<String, dynamic>(),
            };
          }
        }
      } else {
        LocalDb.settings.addAll(incoming);
      }
      if (keepCurrentApiKey && localCfg is Map) {
        final merged = (LocalDb.settings['llm_config'] as Map?) ?? {};
        final localKey = localCfg['LLM_API_KEY'];
        if (localKey is String && localKey.isNotEmpty) {
          final m = Map<String, dynamic>.from(merged);
          m['LLM_API_KEY'] = localKey;
          LocalDb.settings['llm_config'] = m;
        }
      }
      counts[LocalStoreKeys.settings] = incoming.length;
    }

    for (final key in [
      LocalStoreKeys.attempts,
      LocalStoreKeys.signals,
      LocalStoreKeys.writingSubmissions,
    ]) {
      final incoming = docs[key];
      if (incoming is! List) continue;
      final current = switch (key) {
        LocalStoreKeys.attempts => LocalDb.attempts,
        LocalStoreKeys.signals => LocalDb.signals,
        _ => LocalDb.writingSubmissions,
      };
      // 按内容去重合并，顺序保留（本机在前、备份在后），不丢任一侧。
      // 只接受 Map 条目：非对象条目（字符串/数字等伪造数据）直接丢弃，
      // 避免脏条目混进作答/信号流水，拖垮后续按 Map 读取的统计。
      final seen = current.whereType<Map>().map((e) => jsonEncode(e)).toSet();
      var added = 0;
      for (final item in incoming) {
        if (item is! Map) continue;
        if (seen.add(jsonEncode(item))) {
          current.add(item);
          added++;
        }
      }
      counts[key] = added;
    }
    return counts;
  }

  // ---------------------------------------------------------------- 底层
  static Future<SharedPreferences?> _prefsOrNull() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null; // 测试 / 无插件环境
    }
  }

  /// 取出全部 `reader_*` 键值（键 -> 原始值）。
  static Future<Map<String, Object?>> _readerValues() async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return {};
    return {
      for (final k in prefs.getKeys())
        if (k.startsWith(LocalStoreKeys.readerPrefix)) k: prefs.get(k),
    };
  }

  /// 取出 TTS 朗读设置（预设风格 + 语音包），这两个键走 SharedPreferences 直读，
  /// 不经过 LocalDb 文档，因此与 reader_* 一样单独处理。
  static Future<Map<String, String>> _ttsValues() async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return {};
    final map = <String, String>{};
    for (final key in [LocalStoreKeys.ttsPreset, LocalStoreKeys.ttsVoice]) {
      final v = prefs.getString(key);
      if (v != null && v.isNotEmpty) map[key] = v;
    }
    return map;
  }

  static String _nowIso() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${two(n.month)}-${two(n.day)}T'
        '${two(n.hour)}:${two(n.minute)}:${two(n.second)}';
  }
}
