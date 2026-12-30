// 单机版本地数据仓：学情/进度/答题/对话全部存本机（SharedPreferences）。
//
// 全部文档一次读进内存、改动后整篇回写（体积都在几十 KB 级别），
// 因此业务层像操作普通 Map 一样简单，不需要 SQL。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_config.dart';
import 'data_change_hook.dart';
import 'local_store_keys.dart';
import 'offline_content.dart';

class LocalDb {
  LocalDb._();

  // 键名统一登记在 local_store_keys.dart：改键名等于把老用户数据丢在旧键里。
  static const String _kMastery = LocalStoreKeys.mastery;
  static const String _kProgress = LocalStoreKeys.progress;
  static const String _kAttempts = LocalStoreKeys.attempts;
  static const String _kTests = LocalStoreKeys.tests;
  static const String _kDialogues = LocalStoreKeys.dialogues;
  static const String _kSettings = LocalStoreKeys.settings;
  static const String _kSignals = LocalStoreKeys.signals;
  static const String _kBadges = LocalStoreKeys.badges;
  static const String _kNotesIndex = LocalStoreKeys.notesIndex;
  static const String _kPlans = LocalStoreKeys.plans;
  static const String _kWritingDrafts = LocalStoreKeys.writingDrafts;
  static const String _kWritingSubmissions = LocalStoreKeys.writingSubmissions;

  static SharedPreferences? _prefs;
  static bool _memoryOnly = false;
  static bool _ready = false;
  static Future<void>? _loading;

  /// 本机存储是否真的落了盘。
  ///
  /// 为 false（`SharedPreferences` 拿不到：存储空间耗尽、被系统拦截、
  /// 插件还没就绪）时，本进程内的读写只活在内存里，**重启即丢**。
  /// 界面必须据此说明，不能一边丢数据一边显示「已保存」（D220）。
  static bool get persistent => _prefs != null && !_memoryOnly;

  /// 连接是否已重试过（每次进程只重试一次，别让写操作卡在失败路径上）。
  static bool _attachRetried = false;

  /// 写盘前确认存储可用；先失败过就再连一次——插件晚就绪、刚腾出空间这类
  /// 情况都能自愈，用户不必重启应用后再填一遍配置。
  static Future<bool> _ensurePrefs() async {
    if (persistent) return true;
    if (_attachRetried) return false;
    _attachRetried = true;
    try {
      _prefs = await SharedPreferences.getInstance();
      _memoryOnly = false;
      debugPrint('LocalDb: 本机存储已重新连上');
      return true;
    } catch (e) {
      debugPrint('LocalDb: 本机存储仍不可用：$e');
      return false;
    }
  }

  /// 仅供测试：模拟「本机存储不可用」，验证界面不谎报「已保存」。
  @visibleForTesting
  static void simulateMemoryOnlyForTest() {
    _prefs = null;
    _memoryOnly = true;
    _attachRetried = true;
  }

  /// 写操作串行化队列的尾部（D159 并发安全）。
  ///
  /// 背景：quiz 提交 / 复习回写这类「读-改-写」跨越多个 await（flush、多次
  /// upsert）。两个并发写入会在 await 间隙交错：同一份测试可能两次都通过
  /// 「已提交」查重、同节点的稳定性增量互相覆盖。所有会变更数据的操作先
  /// 进本队列，前一个彻底写完后下一个才开始。
  ///
  /// 注意：本队列**不可重入**——写任务内部再调 LocalDb.write 会死锁；
  /// 内部调用（如 upsert 的读-改-写）保持同步段即可，不要再套锁。
  static Future<void>? _writeLock;

  /// 把写操作排进串行队列，FIFO 执行。
  static Future<T> write<T>(Future<T> Function() task) {
    final prev = _writeLock;
    final base = prev ?? Future<void>.value();
    final run = base.then<T>((_) => task());
    // 只保留尾部占位：阻塞后续写入；错误已由调用方接收，这里吞掉错误，
    // 避免队列链因未处理的异步异常而断掉。
    _writeLock = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  /// routeId -> {nodeId: record}
  static Map<String, dynamic> mastery = {};
  /// routeId -> {sectionId: {status, anchor, updated_at}}
  static Map<String, dynamic> progress = {};
  /// 作答流水（列表，最新在后）
  static List<dynamic> attempts = [];
  /// testId -> {section_id, route_id, item_ids, status, total_score, created_at}
  static Map<String, dynamic> tests = {};
  /// dialogueId -> {id, title, current_mode, created_at, updated_at, messages: []}
  static Map<String, dynamic> dialogues = {};
  /// 用户设置（当前路线、阅读偏好等）
  static Map<String, dynamic> settings = {};
  /// 学情信号（对话/费曼）：[{node_id, type, intensity, created_at}]
  static List<dynamic> signals = [];
  /// 勋章授予记录：badgeId -> {award_id, badge_id, awarded_at, source_event, read_flag}
  static Map<String, dynamic> badges = {};
  /// 笔记汇总索引：{version, last_updated, works: {著作名: 条数}, total}
  static Map<String, dynamic> notesIndex = {};
  /// 学习计划：{active_id, items: {planId: 计划对象}}
  static Map<String, dynamic> plans = {};
  /// 写作草稿：promptId -> {prompt_id, content, saved_at, char_count}
  static Map<String, dynamic> writingDrafts = {};
  /// 写作提交与批改记录（列表，最新在后）
  static List<dynamic> writingSubmissions = [];

  /// 独立小键（不属于七份文档）的运行时副本，`ensure()` 时一次读进内存。
  /// 用途：存那些「不能跟大文档一起丢」的小东西（大模型配置的冗余副本、
  /// 匿名云端身份；见 LocalStoreKeys.extras）。
  static final Map<String, String> _extras = <String, String>{};

  /// 读一个独立小键（未设置时为 null）。同步、不碰磁盘。
  static String? extra(String key) => _extras[key];

  /// 写/删一个独立小键（`value` 为 null 即删除）。
  static Future<void> setExtra(String key, String? value) async {
    await ensure();
    if (value == null) {
      _extras.remove(key);
    } else {
      _extras[key] = value;
    }
    if (!await _ensurePrefs()) return;
    final p = _prefs!;
    if (value == null) {
      await p.remove(key);
    } else {
      await p.setString(key, value);
    }
    DataChangeHook.notify();
  }

  // ------------------------------------------------------------ 数据生命周期上限
  // 作答流水与学情信号没有上限会让存储随使用无限膨胀（每条 flush 全量序列化）。
  // 界面只读最近窗口（历史 200 条 / 动机 14 天），统计也只取最近样本：
  // 保留最近 3000 条作答、500 条信号，落盘前裁剪，够覆盖正常使用的多年数据。
  static const int maxAttempts = 3000;
  static const int maxSignals = 500;
  /// 写作提交记录上限：批改记录带全文与评分，条目比作答流水大得多，
  /// 留 300 条足够回顾一整年的写作训练，也不至于把本机存储撑到几十 MB。
  static const int maxWritingSubmissions = 300;

  static String get userId => kDemoUserId;

  static String get routeId =>
      (settings['route_id'] as String?)?.isNotEmpty == true ? settings['route_id'] as String : 'route_A';

  static set routeId(String v) => settings['route_id'] = v;

  static Future<void> ensure() {
    if (_ready) return Future.value();
    return _loading ??= () async {
      try {
        _prefs = await SharedPreferences.getInstance();
      } catch (e) {
        // 测试环境没有插件实现时退化为纯内存，读写照常工作。
        _memoryOnly = true;
        debugPrint('LocalDb memory-only: $e');
      }
      mastery = _readMap(_kMastery);
      progress = _readMap(_kProgress);
      attempts = _readList(_kAttempts);
      tests = _readMap(_kTests);
      dialogues = _readMap(_kDialogues);
      settings = _readMap(_kSettings);
      signals = _readList(_kSignals);
      badges = _readMap(_kBadges);
      notesIndex = _readMap(_kNotesIndex);
      plans = _readMap(_kPlans);
      writingDrafts = _readMap(_kWritingDrafts);
      writingSubmissions = _readList(_kWritingSubmissions);
      // 独立小键（跨文档冗余副本）：启动时一次读进内存，供同步读取方（如
      // LlmConfigStore.load）在 settings 读坏时自愈使用。
      _extras.clear();
      for (final key in LocalStoreKeys.extras) {
        final v = _memoryOnly ? null : _prefs?.getString(key);
        if (v != null && v.isNotEmpty) _extras[key] = v;
      }
      _ready = true;
    }();
  }

  static Map<String, dynamic> _readMap(String key) {
    final raw = _memoryOnly ? null : _prefs?.getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      _markCorrupt(key, raw);
      return {};
    }
  }

  static List<dynamic> _readList(String key) {
    final raw = _memoryOnly ? null : _prefs?.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return jsonDecode(raw) as List;
    } catch (_) {
      _markCorrupt(key, raw);
      return [];
    }
  }

  /// 本次启动读到解析失败的文档键（已隔离到 `<键>_corrupt`）。
  /// 界面据此告知用户「设置读取异常」，不再默默丢掉。
  static final Set<String> corruptedOnLoad = <String>{};

  /// 隔离 + 记一笔：文档解析失败时不静默丢弃，已备份的原文仍在隔离键里。
  static void _markCorrupt(String key, String raw) {
    corruptedOnLoad.add(key);
    debugPrint('LocalDb: 文档 $key 解析失败（已隔离到 ${LocalStoreKeys.corruptKey(key)}）');
    _quarantine(key, raw);
  }

  /// 文档解析失败时不静默丢弃：把原文隔离保存到 `<文档键>_corrupt`，
  /// 内存里按空数据继续，用户数据不会「一坏全没」——出问题时仍可从隔离键
  /// 找回原始文本（D159 版本迁移/数据安全）。
  static void _quarantine(String key, String raw) {
    final p = _prefs;
    if (p == null) return;
    p.setString(LocalStoreKeys.corruptKey(key), raw);
  }

  static Future<void> flush() async {
    if (!_ready) return;
    // 存储可能在上一次失败后恢复（插件晚就绪 / 刚腾出空间）：写前重连一次，
    // 别再让本次会话的数据只活在内存里（D220）。
    if (!await _ensurePrefs()) return;
    _trim();
    final p = _prefs!;
    await p.setString(_kMastery, jsonEncode(mastery));
    await p.setString(_kProgress, jsonEncode(progress));
    await p.setString(_kAttempts, jsonEncode(attempts));
    await p.setString(_kTests, jsonEncode(tests));
    await p.setString(_kDialogues, jsonEncode(dialogues));
    await p.setString(_kSettings, jsonEncode(settings));
    await p.setString(_kSignals, jsonEncode(signals));
    await p.setString(_kBadges, jsonEncode(badges));
    await p.setString(_kNotesIndex, jsonEncode(notesIndex));
    await p.setString(_kPlans, jsonEncode(plans));
    await p.setString(_kWritingDrafts, jsonEncode(writingDrafts));
    await p.setString(_kWritingSubmissions, jsonEncode(writingSubmissions));
    DataChangeHook.notify();
  }

  /// 只刷某个文档（写操作后调用，避免每次都整库序列化）
  ///
  /// 注意：每个 case 必须 `break`——Dart 允许 switch 空落（fall-through），
  /// 漏掉 break 会让任意单键 flush 实际把全部文档都写一遍。
  static Future<void> flushKey(String key) async {
    if (!_ready) return;
    if (!await _ensurePrefs()) return;
    _trim();
    final p = _prefs!;
    switch (key) {
      case 'mastery':
        await p.setString(_kMastery, jsonEncode(mastery));
        break;
      case 'progress':
        await p.setString(_kProgress, jsonEncode(progress));
        break;
      case 'attempts':
        await p.setString(_kAttempts, jsonEncode(attempts));
        break;
      case 'tests':
        await p.setString(_kTests, jsonEncode(tests));
        break;
      case 'dialogues':
        await p.setString(_kDialogues, jsonEncode(dialogues));
        break;
      case 'settings':
        await p.setString(_kSettings, jsonEncode(settings));
        break;
      case 'signals':
        await p.setString(_kSignals, jsonEncode(signals));
        break;
      case 'badges':
        await p.setString(_kBadges, jsonEncode(badges));
        break;
      case 'notesIndex':
        await p.setString(_kNotesIndex, jsonEncode(notesIndex));
        break;
      case 'plans':
        await p.setString(_kPlans, jsonEncode(plans));
        break;
      case 'writingDrafts':
        await p.setString(_kWritingDrafts, jsonEncode(writingDrafts));
        break;
      case 'writingSubmissions':
        await p.setString(_kWritingSubmissions, jsonEncode(writingSubmissions));
        break;
    }
    DataChangeHook.notify();
  }

  /// 取指定路线的作答流水（学情/校准/错题等分析只应看到本路线的数据）。
  ///
  /// 解析顺序（与后端「事件自带 route_id 优先」同口径）：
  ///  ① 记录自带 `route_id` → 直接匹配；
  ///  ② 无 `route_id` 但 `test_id` 在本机测试表 → 按测试归属路线；
  ///  ③ 无 `route_id` 但 `node_id` 可定位到节点 → 按节点所在章节的路线；
  ///  ④ 三者皆无（老版本遗留的手工/损坏数据）→ 归入当前路线，避免静默丢数据。
  static List<Map<String, dynamic>> attemptsForRoute(String routeId) {
    final out = <Map<String, dynamic>>[];
    for (final a in attempts.whereType<Map>()) {
      final rec = a.cast<String, dynamic>();
      final rid = '${rec['route_id'] ?? ''}';
      if (rid.isNotEmpty) {
        if (rid == routeId) out.add(rec);
        continue;
      }
      final testId = '${rec['test_id'] ?? ''}';
      if (testId.isNotEmpty) {
        final t = tests[testId];
        if (t is Map) {
          if ('${t['route_id'] ?? ''}' == routeId) out.add(rec);
          continue;
        }
      }
      final nodeId = '${rec['node_id'] ?? ''}';
      if (nodeId.isNotEmpty) {
        final node = OfflineContent.node(nodeId);
        final secId = '${node?['section_id'] ?? ''}';
        if (secId.isNotEmpty) {
          final secRoute = '${OfflineContent.sectionMeta(secId)?['route_id'] ?? ''}';
          if (secRoute.isNotEmpty) {
            // 节点归属路线明确：严格按该路线归属，与查询路线不符即排除
            // （原先 secRoute != routeId 时会落进兜底分支被归到当前路线，
            //  跨路线数据串线）。
            if (secRoute == routeId) out.add(rec);
            continue;
          }
        }
      }
      // 完全无法归属的遗留记录：按当前路线处理（不丢数据）
      out.add(rec);
    }
    return out;
  }

  // ------------------------------------------------------------ 时间比较

  /// 时间戳尾部带时区标识：`Z`/`z` 或显式偏移（`+08:00` / `-0800`）。
  static final RegExp _hasZone = RegExp(r'(?:Z|z|[+-]\d{2}:?\d{2})$');

  static DateTime? _parseTime(dynamic v) {
    if (v is! String || v.isEmpty) return null;
    final dt = DateTime.tryParse(v);
    if (dt == null) return null;
    // 带 Z/偏移的时间戳已是 UTC；无时区信息的时间戳（如 data_compat._nowIso()
    // 的本地墙钟写法）按本地时区解释——两种格式混存时必须归一到同一时刻，
    // 否则比较会整体偏移一个时区差。
    return _hasZone.hasMatch(v) ? dt.toUtc() : dt.toLocal().toUtc();
  }

  /// 按「时刻」比较两个时间戳字符串（升序）：
  /// 优先解析成 DateTime——同一时刻可能写成 UTC `...Z` 或本地无时区两种格式，
  /// 直接比字符串会因格式差异排错序（如 `...09:00:00Z` 与 `...09:00:00.500Z`）；
  /// 解析失败退化为字符串比较，保证永不抛错。
  static int compareTimeAsc(dynamic a, dynamic b) {
    final ta = _parseTime(a);
    final tb = _parseTime(b);
    if (ta != null && tb != null) return ta.compareTo(tb);
    return '$a'.compareTo('$b');
  }

  // ------------------------------------------------------------ 便捷读写
  static Map<String, dynamic> masteryFor(String route) =>
      (mastery[route] as Map?)?.cast<String, dynamic>() ?? {};

  static Map<String, dynamic> progressFor(String route) =>
      (progress[route] as Map?)?.cast<String, dynamic>() ?? {};

  static void putMastery(String route, String nodeId, Map<String, dynamic> rec) {
    final m = (mastery[route] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    m[nodeId] = rec;
    mastery[route] = m;
  }

  static void putProgress(
      String route, String sectionId, Map<String, dynamic> rec) {
    final m = (progress[route] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    m[sectionId] = rec;
    progress[route] = m;
  }

  /// 落盘前裁剪超出上限的流水（列表按「最新在后」保留尾部）。
  static void _trim() {
    if (attempts.length > maxAttempts) {
      attempts = attempts.sublist(attempts.length - maxAttempts);
    }
    if (signals.length > maxSignals) {
      signals = signals.sublist(signals.length - maxSignals);
    }
    if (writingSubmissions.length > maxWritingSubmissions) {
      writingSubmissions =
          writingSubmissions.sublist(writingSubmissions.length - maxWritingSubmissions);
    }
  }

  static Map<String, dynamic>? dialogue(String id) =>
      (dialogues[id] as Map?)?.cast<String, dynamic>();

  static Future<void> resetAll() async {
    mastery = {};
    progress = {};
    attempts = [];
    tests = {};
    dialogues = {};
    settings = {};
    signals = [];
    badges = {};
    notesIndex = {};
    plans = {};
    writingDrafts = {};
    writingSubmissions = [];
    // 独立小键也要清：否则「清空本机数据」后 AI 密钥还会从冗余副本里活回来。
    for (final key in LocalStoreKeys.extras) {
      await setExtra(key, null);
    }
    corruptedOnLoad.clear();
    await flush();
  }

  /// 「重置学习进度」：只清**学习域**，不动设置类数据。
  ///
  /// 与 [resetAll] 的区别（用户感受上的区别）：
  ///  · 保留 `settings`：学习路线、字号与朗读设置、**大模型 API 配置**都还在。
  ///    从前这里调的是 [resetAll]，结果是用户“重置进度”后 AI 也哑了，
  ///    还得重新填一遍 API Key（D174 同一类痛点）。
  ///  · 勋章一并清空：勋章条件挂在掌握度/进度上，掌握了归零而勋章还在
  ///    就会显示成“早已达成”而实际未达标。
  static Future<void> resetLearning() async {
    mastery = {};
    progress = {};
    attempts = [];
    tests = {};
    dialogues = {};
    signals = [];
    badges = {};
    notesIndex = {};
    plans = {};
    writingDrafts = {};
    writingSubmissions = [];
    corruptedOnLoad.clear();
    await flush();
  }

  /// 仅供测试：丢掉内存缓存并重新从本机读取（模拟「升级后重启应用」）。
  /// 不会删除任何已存数据。
  @visibleForTesting
  static void reloadForTest() {
    _prefs = null;
    _memoryOnly = false;
    _attachRetried = false;
    _ready = false;
    _loading = null;
    mastery = {};
    progress = {};
    attempts = [];
    tests = {};
    dialogues = {};
    settings = {};
    signals = [];
    badges = {};
    notesIndex = {};
    plans = {};
    writingDrafts = {};
    writingSubmissions = [];
    _extras.clear();
    corruptedOnLoad.clear();
  }
}
