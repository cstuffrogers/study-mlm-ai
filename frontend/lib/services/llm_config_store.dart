// 大模型 API 配置（单机版）。
//
// 与后端 `services/llm_config_service.py` 同构：
//   · 「功能中心 → AI 对话引擎」页填写 API Key / Base URL / 模型；
//   · 填写后对话走真实大模型（OpenAI 兼容协议），不填则用本机检索式引擎；
//   · 凭证只写本机 SharedPreferences，不上传、不写正文库；
//   · GET 只回掩码，绝不回传完整密钥。
//
// 与后端的差异（必须如实告知用户，不能假装等同）：
//   本机没有 .env 概念，因此「清空字段」= 恢复内置缺省值，不存在环境变量回落。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../offline/local_db.dart';
import '../offline/local_store_keys.dart';

/// 生效中的大模型配置
class LlmConfig {
  const LlmConfig({
    this.apiKey = '',
    this.baseUrl = '',
    this.model = '',
    this.maxConcurrent = 3,
    this.maxRetries = 2,
    this.timeout = 60,
    this.interactiveTimeout = 30,
    this.maxTokens = 2048,
    this.disableThinking = true,
    this.historyRounds = defaultHistoryRounds,
  });

  final String apiKey;
  final String baseUrl;
  final String model;
  final int maxConcurrent;
  final int maxRetries;
  final double timeout;
  final double interactiveTimeout;
  final int maxTokens;
  final bool disableThinking;

  /// 提问时随 prompt 交给在线模型的「此前对话轮数」。
  ///
  /// 0 = 不带历史（每条提问都当新问题）；默认 4：实测连续追问一般不超过
  /// 三四个来回，4 轮足够消解「那它呢」「刚才那个」这类指代；再往前的旧话题
  /// 对当前作答没有帮助，只会多花 token、变慢，还会把回答带偏。
  final int historyRounds;

  /// 默认加载轮次（与后端 `LLM_HISTORY_ROUNDS` 默认值一致）
  static const int defaultHistoryRounds = 4;

  /// 上限：再多就超出多数模型的性价比区间，也容易超出上下文长度
  static const int maxHistoryRounds = 10;

  /// 三项齐全才认为可走真实模型
  bool get enabled =>
      apiKey.isNotEmpty && baseUrl.isNotEmpty && model.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'LLM_API_KEY': apiKey,
        'LLM_BASE_URL': baseUrl,
        'LLM_MODEL': model,
        'LLM_MAX_CONCURRENT': '$maxConcurrent',
        'LLM_MAX_RETRIES': '$maxRetries',
        'LLM_TIMEOUT': _num(timeout),
        'LLM_INTERACTIVE_TIMEOUT': _num(interactiveTimeout),
        'LLM_MAX_TOKENS': '$maxTokens',
        'LLM_HISTORY_ROUNDS': '$historyRounds',
        'LLM_DISABLE_THINKING': disableThinking ? '1' : '0',
      };

  static String _num(double v) =>
      v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  factory LlmConfig.fromJson(Map<String, dynamic> raw) {
    num n(String key, num fallback) {
      final v = raw[key];
      if (v is num) return v;
      return num.tryParse('${v ?? ''}') ?? fallback;
    }

    final flag = '${raw['LLM_DISABLE_THINKING'] ?? '1'}'.toLowerCase();
    return LlmConfig(
      apiKey: '${raw['LLM_API_KEY'] ?? ''}',
      baseUrl: '${raw['LLM_BASE_URL'] ?? ''}',
      model: '${raw['LLM_MODEL'] ?? ''}',
      maxConcurrent: n('LLM_MAX_CONCURRENT', 3).toInt().clamp(1, 16),
      maxRetries: n('LLM_MAX_RETRIES', 2).toInt().clamp(0, 5),
      timeout: n('LLM_TIMEOUT', 60).toDouble(),
      interactiveTimeout: n('LLM_INTERACTIVE_TIMEOUT', 30).toDouble(),
      maxTokens: n('LLM_MAX_TOKENS', 2048).toInt().clamp(128, 8192),
      historyRounds: n('LLM_HISTORY_ROUNDS', defaultHistoryRounds)
          .toInt()
          .clamp(0, maxHistoryRounds),
      disableThinking: const ['1', 'true', 'yes'].contains(flag),
    );
  }
}

/// 配置校验失败（对应后端 ValueError → 400）
class LlmConfigError implements Exception {
  LlmConfigError(this.message);
  final String message;
  @override
  String toString() => message;
}

class LlmConfigStore {
  LlmConfigStore._();

  static const String _key = 'llm_config';

  /// 国产模型 OpenAI 兼容端点速查（只帮用户填地址，不涉及任何密钥）
  static const Map<String, Map<String, String>> presets = {
    'qwen': {
      'label': '通义千问',
      'base_url': 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      'model': 'qwen-plus',
    },
    'deepseek': {
      'label': 'DeepSeek',
      'base_url': 'https://api.deepseek.com/v1',
      'model': 'deepseek-chat',
    },
    'wenxin': {
      'label': '文心一言',
      'base_url': 'https://qianfan.baidubce.com/v2',
      'model': 'ernie-4.0-8k',
    },
    'moonshot': {
      'label': 'Kimi',
      'base_url': 'https://api.moonshot.cn/v1',
      'model': 'moonshot-v1-8k',
    },
    'zhipu': {
      'label': '智谱 GLM',
      'base_url': 'https://open.bigmodel.cn/api/paas/v4',
      'model': 'glm-4-flash',
    },
  };

  static const String defaultBaseUrl =
      'https://dashscope.aliyuncs.com/compatible-mode/v1';
  static const String defaultModel = 'qwen-plus';

  static Map<String, dynamic> _raw() {
    final v = LocalDb.settings[_key];
    final shadow = _shadowRaw();
    if (v is Map) {
      final cfg = v.cast<String, dynamic>();
      // 主存储里有配置、但密钥没了（设置文档被半截写坏、或被「不含密钥」的
      // 备份覆盖过）：把副本里的密钥补回来，别让用户重填一遍（D220）。
      final mine = cfg['LLM_API_KEY'];
      final spare = shadow['LLM_API_KEY'];
      if (mine is! String || mine.isEmpty) {
        if (spare is String && spare.isNotEmpty) {
          final merged = <String, dynamic>{...cfg, 'LLM_API_KEY': spare};
          _restoreFromShadow(merged);
          return merged;
        }
      }
      return cfg;
    }
    // 主存储里没有（或整份设置文档读坏了）：用冗余副本顶上并写回主存储。
    // 为什么会出现这种情况：settings 是「一次读出 + 整篇回写」的一份大 JSON，
    // 升级装包时进程被杀、写到一半被截断，LocalDb 就会隔离它并按空数据启动，
    // 表现为「更新后 AI 用不了、又得重填密钥」（见 D174）。
    if (shadow.isEmpty) return const {};
    _restoreFromShadow(shadow);
    return shadow;
  }

  /// 读冗余副本（只在 LocalDb 启动时读进内存，这里不碰磁盘）。
  static Map<String, dynamic> _shadowRaw() {
    final raw = LocalDb.extra(LocalStoreKeys.llmConfigShadow);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final v = jsonDecode(raw);
      return v is Map ? v.cast<String, dynamic>() : const {};
    } catch (_) {
      return const {};
    }
  }

  /// 本次进程里是否用冗余副本救回过配置（界面据此提示用户「不用重填」）。
  static bool restoredFromShadow = false;

  /// 本次进程里是否用**独立文件副本**救回过配置：只有主存储与独立小键一起没了
  /// （应用被卸载重装 / 系统清理了本机数据）才会走到，提示语要说实话。
  static bool restoredFromFileCopy = false;

  static void _restoreFromShadow(Map<String, dynamic> shadow) =>
      _restoreFromCopy(shadow);

  /// 把副本写回主存储。同步改内存 + 异步落盘，不阻塞调用方（load 是同步的）。
  ///
  /// 不做「只恢复一次」的门闩：写回后 settings 里就有 llm_config 了，下次 _raw()
  /// 不会再走到这里；真加了门闩反而会让「恢复一次后被用户清掉」的情形再也不救。
  static void _restoreFromCopy(Map<String, dynamic> cfg,
      {bool fileCopy = false}) {
    if (fileCopy) {
      restoredFromFileCopy = true;
    } else {
      restoredFromShadow = true;
    }
    debugPrint('LlmConfigStore: 主存储里的 AI 配置不完整，已从'
        '${fileCopy ? '独立文件副本' : '冗余副本'}自愈');
    LocalDb.settings[_key] = jsonDecode(jsonEncode(cfg)) as Map;
    LocalDb.flushKey('settings').catchError((Object e) {
      debugPrint('LlmConfigStore: 自愈写回失败（内存已可用）：$e');
    });
  }

  // ------------------------------------------------------------ 独立文件副本
  //
  // 为什么还要第三份：前两份（设置大文档里的 llm_config、独立小键）都住在
  // SharedPreferences 里，那是同一个存储后端——它整体出问题（文件损坏、被系统
  // 清理、插件迁移换了文件名）时两份会一起丢。文件副本走另一个子系统，多撑一层。
  // 这份只是副本，读写失败一律忽略：任何一侧坏掉都不能让配置页打不开（D233）。
  static const String _fileName = 'llm_config.json';

  /// 仅供测试：把文件副本指到临时目录（`flutter test` 里没有 path_provider）。
  @visibleForTesting
  static Directory? debugDirOverride;

  static Future<File?> _file() async {
    if (kIsWeb) return null; // Web 只有 localStorage 一个存储后端，没有第二处可放
    try {
      final dir = debugDirOverride ?? await getApplicationSupportDirectory();
      return File('${dir.path}${Platform.pathSeparator}$_fileName');
    } catch (e) {
      debugPrint('LlmConfigStore: 拿不到本机目录，跳过文件副本：$e');
      return null;
    }
  }

  /// 读文件副本（读不出来当作没有）。
  static Future<Map<String, dynamic>> _fileRaw() async {
    try {
      final f = await _file();
      if (f == null || !await f.exists()) return const {};
      final v = jsonDecode(await f.readAsString());
      return v is Map ? v.cast<String, dynamic>() : const {};
    } catch (e) {
      debugPrint('LlmConfigStore: 文件副本读不出来（当作没有）：$e');
      return const {};
    }
  }

  /// 写/删文件副本（`cfg` 为 null 即删除）。失败只记日志，绝不抛给界面。
  static Future<void> _writeFile(Map<String, dynamic>? cfg) async {
    try {
      final f = await _file();
      if (f == null) return;
      if (cfg == null) {
        if (await f.exists()) await f.delete();
        return;
      }
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(cfg), flush: true);
    } catch (e) {
      debugPrint('LlmConfigStore: 文件副本写不进去（忽略）：$e');
    }
  }

  /// 启动时补两份副本（幂等）。
  ///
  /// 老用户升级上来时主存储里已有密钥、副本还是空的：这一跑就等于把副本「种」上，
  /// 以后这份大文档再读坏就丢不了密钥了。反过来，主存储与副本都空了（整份本机
  /// 数据被清），就从文件副本里救回来并写回——不用用户重填一遍（D233）。
  static Future<void> ensureShadow() async {
    await LocalDb.ensure();
    final shadow = _shadowRaw();
    final disk = await _fileRaw();
    final cur = LocalDb.settings[_key];

    if (cur is! Map) {
      // 主存储整份没了（设置文档读坏 / 被清）：启动时就补回来并写回主存储，
      // 这样「本机数据」统计与导出也立刻看得到密钥（D220）。
      if (shadow.isNotEmpty) {
        _restoreFromCopy(shadow);
        if (jsonEncode(disk) != jsonEncode(shadow)) await _writeFile(shadow);
        return;
      }
      if (disk.isNotEmpty) {
        _restoreFromCopy(disk, fileCopy: true);
        await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, jsonEncode(disk));
      }
      return;
    }

    final cfg = Map<String, dynamic>.from(cur);
    final mine = cfg['LLM_API_KEY'];
    if (mine is! String || mine.isEmpty) {
      // 只剩残缺配置（少了密钥）：先问独立小键，再问文件副本，补回后三处对齐。
      final spare = shadow['LLM_API_KEY'];
      final onDisk = disk['LLM_API_KEY'];
      if (spare is String && spare.isNotEmpty) {
        cfg['LLM_API_KEY'] = spare;
        _restoreFromCopy(cfg);
        await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, jsonEncode(cfg));
        await _writeFile(cfg);
        return;
      }
      if (onDisk is String && onDisk.isNotEmpty) {
        cfg['LLM_API_KEY'] = onDisk;
        _restoreFromCopy(cfg, fileCopy: true);
        await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, jsonEncode(cfg));
        await _writeFile(cfg);
        return;
      }
    }

    // 主存储是唯一权威（含用户主动清空密钥后的空配置）：启动时把两份副本对齐。
    final want = jsonEncode(cfg);
    if (LocalDb.extra(LocalStoreKeys.llmConfigShadow) != want) {
      await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, want);
    }
    if (jsonEncode(disk) != want) await _writeFile(cfg);
  }

  /// 生效配置（缺省值补齐）
  static LlmConfig load() {
    final raw = _raw();
    return LlmConfig.fromJson({
      'LLM_BASE_URL': defaultBaseUrl,
      'LLM_MODEL': defaultModel,
      ...raw,
    });
  }

  static String masked(String secret) {
    if (secret.isEmpty) return '';
    if (secret.length <= 8) return '••••••••';
    return '${secret.substring(0, 4)}••••${secret.substring(secret.length - 4)}';
  }

  /// 给界面的状态：只回掩码
  static Map<String, dynamic> status() {
    final cfg = load();
    return {
      'configured': cfg.enabled,
      'enabled': cfg.enabled,
      'masked_api_key': masked(cfg.apiKey),
      'api_key_set': cfg.apiKey.isNotEmpty,
      'base_url': cfg.baseUrl,
      'model': cfg.model,
      'max_concurrent': cfg.maxConcurrent,
      'max_retries': cfg.maxRetries,
      'timeout': cfg.timeout,
      'interactive_timeout': cfg.interactiveTimeout,
      'max_tokens': cfg.maxTokens,
      'history_rounds': cfg.historyRounds,
      'history_rounds_default': LlmConfig.defaultHistoryRounds,
      'history_rounds_max': LlmConfig.maxHistoryRounds,
      'disable_thinking': cfg.disableThinking,
      'mode': cfg.enabled ? 'cloud' : 'local',
      'mode_label': cfg.enabled ? '在线大模型' : '本机引擎',
      'storage': '本机（仅存于本设备）',
      // 本机存储不可用时（存储满 / 被拦截）界面要说实话，别显示「已保存」。
      'persisted': LocalDb.persistent,
      'source': {
        'LLM_API_KEY': cfg.apiKey.isEmpty ? '未配置' : '本机配置',
        'LLM_BASE_URL': '本机配置',
        'LLM_MODEL': '本机配置',
      },
      'presets': {
        for (final e in presets.entries)
          e.key: {'base_url': e.value['base_url'], 'model': e.value['model']},
      },
      'preset_labels': {
        for (final e in presets.entries) e.key: e.value['label'],
      },
      'note': cfg.enabled
          ? '已启用在线大模型；断网或调用失败时自动回落到本机引擎。'
          : '未配置密钥，对话使用本机检索式引擎（不联网）。',
    };
  }

  /// 保存配置。语义与后端一致：
  /// · api_key 传空字符串 = 保留原密钥；传 `__CLEAR__` = 明确清空；
  /// · base_url / model 传 null = 本次不修改，传空 = 恢复缺省值。
  static Future<Map<String, dynamic>> save(Map<String, dynamic> body) async {
    await LocalDb.ensure();
    final saved = Map<String, dynamic>.from(_raw());

    final newKey = '${body['api_key'] ?? ''}'.trim();
    if (newKey == '__CLEAR__') {
      saved.remove('LLM_API_KEY');
    } else if (newKey.isNotEmpty) {
      if (!RegExp(r'^[\x20-\x7e]+$').hasMatch(newKey)) {
        throw LlmConfigError('API Key 只能包含 ASCII 可打印字符');
      }
      saved['LLM_API_KEY'] = newKey;
    }

    final baseRaw = body['base_url'];
    if (baseRaw != null) {
      final base = '$baseRaw'.trim();
      if (base.isNotEmpty) {
        if (!RegExp(r'^https?://\S+$').hasMatch(base)) {
          throw LlmConfigError('Base URL 必须是 http(s):// 开头的合法地址');
        }
        saved['LLM_BASE_URL'] = _stripSlash(base);
      } else {
        saved['LLM_BASE_URL'] = defaultBaseUrl;
      }
    }

    final modelRaw = body['model'];
    if (modelRaw != null) {
      final model = '$modelRaw'.trim();
      saved['LLM_MODEL'] = model.isEmpty ? defaultModel : model;
    }

    for (final spec in const [
      ('max_concurrent', 'LLM_MAX_CONCURRENT', 1.0, 16.0, true),
      ('max_retries', 'LLM_MAX_RETRIES', 0.0, 5.0, true),
      ('timeout', 'LLM_TIMEOUT', 3.0, 180.0, false),
      ('interactive_timeout', 'LLM_INTERACTIVE_TIMEOUT', 3.0, 120.0, false),
      ('max_tokens', 'LLM_MAX_TOKENS', 128.0, 8192.0, true),
      // 对话上下文轮数：0 合法（= 不带历史），上限 10（再多只会更慢更贵）
      ('history_rounds', 'LLM_HISTORY_ROUNDS', 0.0, 10.0, true),
    ]) {
      if (!body.containsKey(spec.$1) || body[spec.$1] == null) continue;
      final raw = '${body[spec.$1]}'.trim();
      if (raw.isEmpty) {
        saved.remove(spec.$2);
        continue;
      }
      final num = double.tryParse(raw);
      if (num == null) throw LlmConfigError('${spec.$1} 必须是数字');
      if (num < spec.$3 || num > spec.$4) {
        throw LlmConfigError(
            '${spec.$1} 必须在 ${spec.$3.toInt()}–${spec.$4.toInt()} 之间');
      }
      saved[spec.$2] = spec.$5 ? '${num.toInt()}' : LlmConfig._num(num);
    }

    if (body.containsKey('disable_thinking') && body['disable_thinking'] != null) {
      final v = '${body['disable_thinking']}'.toLowerCase();
      saved['LLM_DISABLE_THINKING'] =
          const ['1', 'true', 'yes'].contains(v) ? '1' : '0';
    }

    LocalDb.settings[_key] = jsonDecode(jsonEncode(saved)) as Map;
    await LocalDb.flushKey('settings');
    // 同步维护独立副本：主存储（settings 这一整份文档）万一读坏了，密钥还能自愈回来。
    await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, jsonEncode(saved));
    // 再落一份到独立文件（不同的存储子系统）：共享存储整体出问题时还能救回来。
    await _writeFile(saved);
    return status();
  }

  /// 清空全部配置（回到本机引擎）
  static Future<Map<String, dynamic>> clear() async {
    await LocalDb.ensure();
    LocalDb.settings.remove(_key);
    await LocalDb.flushKey('settings');
    await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, null);
    // 三份一起清：否则下次启动会从文件副本把刚清掉的密钥「复活」回来。
    await _writeFile(null);
    return status();
  }

  static String _stripSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}
