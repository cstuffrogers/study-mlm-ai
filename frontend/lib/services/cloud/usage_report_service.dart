// 学习使用情况自动上报调度（D317）。
//
// 流程：首次启动同意 → 本机生成/复用匿名设备号 → 自动把脱敏后的学习行为快照
// 与页面/时长事件上传到内置云端地址；失败保留事件，下次启动/定时重试。
//
// 约束：
//   · 未同意不联网、不注册身份、不采集事件；
//   · 事件防抖 15s 上传、定时 10 分钟补传，和自动云备份一样只在变化后跑；
//   · 状态存 SharedPreferences（不走 LocalDb extras，避免 setExtra 触发 notify 自循环）；
//   · 内置地址为空时自动回落到「云端对话分析」里用户手填的地址，方便联调。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_meta.dart';
import '../../offline/data_change_hook.dart';
import '../../offline/data_digest.dart';
import '../../offline/local_store_keys.dart';
import 'cloud_analysis.dart';
import 'cloud_endpoint.dart';
import 'usage_consent.dart';
import 'usage_report_api.dart';
import 'usage_snapshot.dart';
import 'usage_tracker.dart';

class UsageReportService {
  UsageReportService._();

  static final UsageReportService instance = UsageReportService._();

  static const Duration debounceDelay = Duration(seconds: 15);
  static const Duration periodicInterval = Duration(minutes: 10);

  bool _enabled = false;
  bool _listenersAttached = false;
  Timer? _debounce;
  Timer? _periodic;
  Future<UsageReportResult?>? _inFlight;

  void _attachListeners() {
    if (_listenersAttached) return;
    _listenersAttached = true;
    DataChangeHook.add(_onDataChanged);
    UsageTracker.instance.onEventsChanged = schedule;
  }

  void _onDataChanged() {
    if (!_enabled) return;
    schedule();
  }

  /// 读取同意状态并应用：启用/停用采集与后台上报；已同意时立即排一次上传。
  Future<void> syncConsent() async {
    _attachListeners();
    final consent = await UsageConsentStore.read();
    final granted = consent.decided && consent.granted;
    UsageTracker.instance.setEnabled(granted);
    if (!granted) {
      _enabled = false;
      _debounce?.cancel();
      _debounce = null;
      _periodic?.cancel();
      _periodic = null;
      await UsageTracker.instance.clearPendingEvents();
      return;
    }
    _enabled = true;
    _periodic ??= Timer.periodic(periodicInterval, (_) {
      unawaited(flush());
    });
    schedule(delay: const Duration(seconds: 2));
  }

  void schedule({Duration? delay}) {
    if (!_enabled) return;
    _debounce?.cancel();
    _debounce = Timer(delay ?? debounceDelay, () {
      unawaited(flush());
    });
  }

  /// 立即尝试上传一批。并发调用共用同一个 Future；未同意/无地址/无变化返回 null。
  Future<UsageReportResult?> flush({
    Uri? baseUrl,
    http.Client? client,
    bool force = false,
  }) {
    final existing = _inFlight;
    if (existing != null) return existing;
    final run = _doFlush(baseUrl: baseUrl, client: client, force: force)
        .whenComplete(() => _inFlight = null);
    _inFlight = run;
    return run;
  }

  Future<UsageReportResult?> _doFlush({
    Uri? baseUrl,
    http.Client? client,
    bool force = false,
  }) async {
    final overridden = baseUrl != null;
    if (!overridden && !_enabled) return null;
    final base =
        baseUrl ?? CloudEndpoint.resolve(CloudAnalysisConfigStore.load().baseUrl);
    if (base == null) return null;

    final tracker = UsageTracker.instance;
    await tracker.persistNow();
    final events = tracker.pendingEvents(limit: 500);

    final snapshot = UsageSnapshot.build();
    final digest = digestJson(snapshot);
    final state = await _readState();
    final prevDigest = '${state['snapshot_digest'] ?? ''}';
    final includeSnapshot = force || prevDigest != digest;
    if (events.isEmpty && !includeSnapshot) return null;

    final payload = <String, dynamic>{
      'consent': true,
      'schema': 1,
      'client_version': AppMeta.clientVersion,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'sent_at': DateTime.now().toUtc().toIso8601String(),
      'snapshot_digest': digest,
      if (includeSnapshot) 'snapshot': snapshot,
      if (events.isNotEmpty) 'events': events,
    };

    final res = await UsageReportApi(baseUrl: base, client: client).report(payload);
    if (res.ok) {
      if (events.isNotEmpty) {
        final maxId = events.fold<int>(0, (m, e) {
          final id = (e['id'] as num?)?.toInt() ?? 0;
          return id > m ? id : m;
        });
        await tracker.ackEvents(maxId);
      }
      await _writeState({
        'last_at': DateTime.now().toUtc().toIso8601String(),
        'last_ok': true,
        'last_error': '',
        'snapshot_digest': includeSnapshot ? digest : prevDigest,
      });
      if (tracker.pendingCount > 0) {
        schedule(delay: const Duration(seconds: 1));
      }
    } else {
      await _writeState({
        'last_at': DateTime.now().toUtc().toIso8601String(),
        'last_ok': false,
        'last_error': res.message,
        'snapshot_digest': prevDigest,
      });
    }
    return res;
  }

  Future<Map<String, dynamic>> _readState() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(LocalStoreKeys.usageReportState);
      if (raw == null || raw.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _writeState(Map<String, dynamic> state) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(LocalStoreKeys.usageReportState, jsonEncode(state));
  }

  @visibleForTesting
  void resetForTest() {
    _enabled = false;
    _debounce?.cancel();
    _debounce = null;
    _periodic?.cancel();
    _periodic = null;
    _inFlight = null;
    if (_listenersAttached) {
      DataChangeHook.remove(_onDataChanged);
      _listenersAttached = false;
      UsageTracker.instance.onEventsChanged = null;
    }
    UsageTracker.instance.resetForTest();
  }
}
