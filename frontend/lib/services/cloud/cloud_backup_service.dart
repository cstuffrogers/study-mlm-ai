// 自动云备份服务：拉取 → 合并 → 本机有变化才上传 → 防抖/定时/回前台同步。
//
// 多设备模型（无服务端）：
//   · 云端只放一份 `DataCompat.exportJson` 备份（WebDAV / S3 上的一个 JSON 对象）；
//   · 每次同步先 GET 云端，把云端内容与本机合并（记录级 newestWins + 原文标注
//     3-way 合并），再把合并后的本机快照 PUT 回去；
//   · 双方内容指纹一致时跳过上传（省流量，也让两台设备互相同步后收敛）。
// 凭证与同步状态只存本机 SharedPreferences，不写进备份 JSON。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/data_change_hook.dart';
import '../../offline/data_compat.dart';
import '../../offline/data_digest.dart';
import '../../offline/local_store_keys.dart';
import '../backup_reminder.dart';
import 'cloud_config.dart';
import 'cloud_storage.dart';

class CloudSyncResult {
  const CloudSyncResult({
    required this.ok,
    required this.message,
    this.uploaded = false,
    this.merged = false,
  });

  final bool ok;
  final String message;
  final bool uploaded;
  final bool merged;
}

class CloudSyncState {
  const CloudSyncState({
    this.lastSyncMs,
    this.lastOk = true,
    this.lastMessage = '',
    this.readerBase = const {},
  });

  /// 上次**成功**同步的时间（毫秒）；失败不清空，仅更新 lastMessage。
  final int? lastSyncMs;
  final bool lastOk;
  final String lastMessage;

  /// 上次成功同步后原文阅读数据各键的摘要（3-way 合并基线）。
  final Map<String, String> readerBase;

  CloudSyncState copyWith({
    int? lastSyncMs,
    bool clearLastSync = false,
    bool? lastOk,
    String? lastMessage,
    Map<String, String>? readerBase,
  }) =>
      CloudSyncState(
        lastSyncMs: clearLastSync ? null : (lastSyncMs ?? this.lastSyncMs),
        lastOk: lastOk ?? this.lastOk,
        lastMessage: lastMessage ?? this.lastMessage,
        readerBase: readerBase ?? this.readerBase,
      );

  Map<String, dynamic> toJson() => {
        'last_sync_ms': lastSyncMs,
        'last_ok': lastOk,
        'last_message': lastMessage,
        'reader_base': readerBase,
      };

  factory CloudSyncState.fromJson(Map<String, dynamic> j) {
    final rawBase = j['reader_base'];
    final base = <String, String>{};
    if (rawBase is Map) {
      for (final e in rawBase.entries) {
        base['${e.key}'] = '${e.value}';
      }
    }
    final ts = j['last_sync_ms'];
    return CloudSyncState(
      lastSyncMs: ts is int ? ts : (ts is num ? ts.toInt() : int.tryParse('${ts ?? ''}')),
      lastOk: j['last_ok'] is bool ? j['last_ok'] as bool : true,
      lastMessage: j['last_message'] is String ? j['last_message'] as String : '',
      readerBase: base,
    );
  }
}

class CloudBackupService extends ChangeNotifier with WidgetsBindingObserver {
  CloudBackupService({
    CloudStorage Function(CloudBackupConfig)? storageBuilder,
    DateTime Function()? clock,
  })  : _storageBuilder = storageBuilder ?? buildCloudStorage,
        _clock = clock ?? DateTime.now;

  static final CloudBackupService instance = CloudBackupService();

  final CloudStorage Function(CloudBackupConfig) _storageBuilder;
  final DateTime Function() _clock;

  CloudBackupConfig _config = const CloudBackupConfig();
  CloudSyncState _state = const CloudSyncState();
  bool _loaded = false;
  bool _started = false;
  bool _syncing = false;
  bool _dirty = false;
  bool _suppressDirty = false;
  bool _disposed = false;
  int _changeSeq = 0;
  Future<CloudSyncResult>? _inFlight;
  Timer? _debounce;
  Timer? _periodic;

  CloudBackupConfig get config => _config;
  CloudSyncState get state => _state;
  bool get syncing => _syncing;
  bool get dirty => _dirty;

  /// 给界面用的一行状态文案。
  String get statusLine {
    if (_syncing) return '正在同步…';
    if (!_config.enabled) return '未开启自动云备份';
    final err = _config.validate();
    if (err != null) return err;
    if (_state.lastMessage.isNotEmpty) return _state.lastMessage;
    return '已配置，尚未同步';
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<CloudSyncState> _loadState() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(LocalStoreKeys.cloudSyncState);
      if (raw == null || raw.trim().isEmpty) return const CloudSyncState();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return CloudSyncState.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {
      // 状态读坏按从未同步处理
    }
    return const CloudSyncState();
  }

  Future<void> _saveState() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
          LocalStoreKeys.cloudSyncState, jsonEncode(_state.toJson()));
    } catch (_) {
      // 存状态失败不影响数据
    }
  }

  /// 读取本机配置与同步状态（UI 进入页面时调用，不启动后台调度）。
  Future<void> load() async {
    if (_loaded) return;
    _config = await CloudConfigStore.load();
    _state = await _loadState();
    _loaded = true;
    _emit();
  }

  /// 启动自动同步：启动后首轮同步 + 数据变化防抖 + 定时 + 回前台/退后台。
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await load();
    DataChangeHook.add(_onDataChanged);
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}
    _applySchedule();
    if (_config.usable && _config.autoSync) {
      _scheduleSync(delay: const Duration(seconds: 3));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_config.usable || !_config.autoSync) return;
    if (state == AppLifecycleState.paused) {
      // 退后台：趁系统还没冻结进程把未同步的改动推上去
      if (_dirty) unawaited(syncNow());
    } else if (state == AppLifecycleState.resumed) {
      final last = _state.lastSyncMs ?? 0;
      final stale = _clock().millisecondsSinceEpoch - last > 60 * 1000;
      if (_dirty || stale) unawaited(syncNow());
    }
  }

  static String _targetId(CloudBackupConfig c) => c.isWebdav
      ? 'webdav|${c.webdavUrl.trim()}|${c.webdavPath.trim()}'
      : 's3|${c.s3Endpoint.trim()}|${c.s3Region.trim()}|${c.s3Bucket.trim()}|'
          '${c.s3Key.trim()}|${c.s3PathStyle}';

  /// 保存配置并立即生效。切换存储目标时会清掉旧的 3-way 合并基线。
  Future<void> configure(CloudBackupConfig next) async {
    await load();
    final oldTarget = _targetId(_config);
    final newTarget = _targetId(next);
    await CloudConfigStore.save(next);
    _config = next;
    if (oldTarget != newTarget) {
      _state = CloudSyncState(
        lastOk: true,
        lastMessage: _config.enabled ? '' : '未开启自动云备份',
      );
      await _saveState();
    }
    _applySchedule();
    if (_config.usable && _config.autoSync) {
      _scheduleSync(delay: const Duration(seconds: 2));
    }
    _emit();
  }

  /// 清空云备份配置与同步状态（不删除云端文件）。
  Future<void> clearConfig() async {
    await load();
    await CloudConfigStore.clear();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(LocalStoreKeys.cloudSyncState);
    } catch (_) {}
    _config = const CloudBackupConfig();
    _state = const CloudSyncState();
    _dirty = false;
    _debounce?.cancel();
    _periodic?.cancel();
    _emit();
  }

  /// 仅测试连接，不保存配置。
  Future<String> testConnection(CloudBackupConfig draft) async {
    final err = draft.validate();
    if (err != null) throw CloudException(err);
    try {
      return await _storageBuilder(draft).testConnection();
    } on CloudException {
      rethrow;
    } catch (e) {
      throw CloudException('连接测试失败：$e');
    }
  }

  void _applySchedule() {
    _periodic?.cancel();
    _periodic = null;
    if (!_config.usable || !_config.autoSync) {
      _debounce?.cancel();
      _debounce = null;
      return;
    }
    _periodic = Timer.periodic(const Duration(minutes: 10), (_) {
      unawaited(syncNow());
    });
  }

  void _scheduleSync({Duration delay = const Duration(seconds: 30)}) {
    if (_disposed) return;
    if (!_config.usable || !_config.autoSync) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      _debounce = null;
      unawaited(syncNow());
    });
  }

  void _onDataChanged() {
    if (_suppressDirty) return;
    _changeSeq++;
    _dirty = true;
    if (_config.usable && _config.autoSync) {
      _scheduleSync();
    }
  }

  /// 立即同步一次（手动按钮或后台调度都走这里）。并发调用共用同一轮。
  Future<CloudSyncResult> syncNow({bool manual = false}) {
    if (_inFlight != null) return _inFlight!;
    if (!_config.usable) {
      final msg = !_config.enabled
          ? '请先开启云备份并保存配置'
          : (_config.validate() ?? '云备份配置不完整');
      return Future.value(CloudSyncResult(ok: false, message: msg));
    }
    _debounce?.cancel();
    _debounce = null;
    _syncing = true;
    _emit();
    final fut = _runSync(_config);
    _inFlight = fut;
    return fut.whenComplete(() {
      _inFlight = null;
      _syncing = false;
      _emit();
    });
  }

  Future<CloudSyncResult> _runSync(CloudBackupConfig cfg) async {
    final startSeq = _changeSeq;
    try {
      final storage = _storageBuilder(cfg);
      for (var attempt = 0; attempt < 2; attempt++) {
        final remote = await storage.fetch();

        String? beforeFp;
        if (remote != null) {
          beforeFp = backupFingerprintFromRaw(
              await DataCompat.exportJson(includeApiKey: cfg.includeApiKey));
          // 只屏蔽**导入云端数据自身**触发的变更事件；网络上传期间用户新产生的
          // 学习记录必须照常计入 _changeSeq，否则同步结束后会被误判成「无改动」
          // 而拖到 10 分钟后才上传。
          _suppressDirty = true;
          try {
            await DataCompat.importJson(
              remote.body,
              keepCurrentApiKey: true,
              newestWins: true,
              readerBase: _state.readerBase,
            );
          } on FormatException catch (e) {
            return _fail('云端备份文件无法识别（${e.message}）。为保护数据未覆盖云端，'
                '请确认路径指向本 App 导出的备份 JSON');
          } finally {
            _suppressDirty = false;
          }
        }

        final localRaw = await DataCompat.exportJson(includeApiKey: cfg.includeApiKey);
        final localFp = backupFingerprintFromRaw(localRaw);
        final merged = beforeFp != null && beforeFp != localFp;

        String? remoteFp;
        if (remote != null) {
          try {
            remoteFp = backupFingerprintFromRaw(remote.body);
          } catch (_) {
            remoteFp = null;
          }
        }

        var uploaded = false;
        if (remote == null || remoteFp != localFp) {
          try {
            await storage.save(localRaw, ifMatch: remote?.etag);
            uploaded = true;
          } on CloudConflictException {
            // 另一台设备正好也在上传：重新拉取合并再试一次
            if (attempt == 0) continue;
            rethrow;
          }
        }

        final msg = merged && uploaded
            ? '已同步：合并云端新数据并上传本机最新进度'
            : merged
                ? '已同步：已合并云端新数据'
                : uploaded
                    ? '已同步：已上传本机最新数据'
                    : '已同步：本机与云端一致';
        _state = CloudSyncState(
          lastSyncMs: _clock().millisecondsSinceEpoch,
          lastOk: true,
          lastMessage: msg,
          readerBase: await DataCompat.readerDigests(),
        );
        await _saveState();
        await BackupReminder.markExported();
        if (_changeSeq == startSeq) {
          _dirty = false;
        } else {
          _scheduleSync(delay: const Duration(seconds: 5));
        }
        return CloudSyncResult(
            ok: true, message: msg, uploaded: uploaded, merged: merged);
      }
      return _fail('云端备份反复被其他设备修改，请稍后再试');
    } on CloudException catch (e) {
      return _fail(e.message);
    } on FormatException catch (e) {
      return _fail('数据格式处理失败：${e.message}');
    } catch (e) {
      return _fail('云备份失败：$e');
    } finally {
      _suppressDirty = false;
    }
  }

  Future<CloudSyncResult> _fail(String message) async {
    _state = _state.copyWith(
      lastOk: false,
      lastMessage: message,
    );
    await _saveState();
    return CloudSyncResult(ok: false, message: message);
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _periodic?.cancel();
    DataChangeHook.remove(_onDataChanged);
    if (_started) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
    }
    super.dispose();
  }
}
