// 学习使用情况采集器（D317）。
//
// 采集范围：页面访问/停留、前后台会话时长；学习数据本身（对话、答题、掌握度等）
// 由 UsageSnapshot 在每次上报时从 LocalDb 读取快照，不在这里重复存一份。
//
// 红线：
//   · 未同意前不记录任何事件、不持久化追踪状态（只保留当前页面名，供同意后补记）；
//   · 状态存 SharedPreferences，不进 LocalDb 文档/备份；
//   · 页面耗时只在路由切换、切后台时结算，不常驻 Timer。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/local_store_keys.dart';
import 'usage_consent.dart';

class UsageTracker with WidgetsBindingObserver {
  UsageTracker._();

  static final UsageTracker instance = UsageTracker._();

  /// 待上报事件上限：防止长期离线把 SharedPreferences 撑得过大。
  static const int maxEvents = 3000;

  SharedPreferences? _sp;
  bool _enabled = false;
  int _nextId = 1;
  final List<Map<String, dynamic>> _events = [];
  bool _loaded = false;

  /// 事件变化回调：由 UsageReportService 注册，用于防抖上传。
  void Function()? onEventsChanged;

  Timer? _persistTimer;
  bool _persistDirty = false;

  // —— 当前页面/前台状态（即使未同意也维护当前页面名，同意后立即补记）——
  final Map<Route<dynamic>, String> _routeNames = {};
  Route<dynamic>? _activeRoute;
  String? _activePage;
  DateTime? _activeSince;
  String? _lastPageName;
  DateTime? _foregroundSince;
  bool _foreground = true;

  bool get enabled => _enabled;
  int get pendingCount => _events.length;

  Future<void> load() async {
    if (_loaded) {
      // 测试里 SharedPreferences 会被重置，允许显式重载。
      _loaded = false;
      _events.clear();
      _nextId = 1;
    }
    final sp = await SharedPreferences.getInstance();
    _sp = sp;
    final consent = await UsageConsentStore.read();
    _enabled = consent.decided && consent.granted;
    try {
      final raw = sp.getString(LocalStoreKeys.usageTracker);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final next = (decoded['next_id'] as num?)?.toInt() ?? 1;
          _nextId = next < 1 ? 1 : next;
          final list = decoded['events'];
          if (list is List) {
            for (final item in list) {
              if (item is Map) {
                _events.add(item.cast<String, dynamic>());
              }
            }
          }
        }
      }
    } catch (_) {
      // 状态损坏就丢弃事件，不阻塞启动
      _events.clear();
      _nextId = 1;
    }
    _loaded = true;
    if (_enabled && _foreground) {
      _foregroundSince = DateTime.now();
    }
  }

  Future<void> reloadForTest() async {
    _loadingReset();
    await load();
  }

  void _loadingReset() {
    _loaded = false;
  }

  void resetForTest() {
    _enabled = false;
    _nextId = 1;
    _events.clear();
    _routeNames.clear();
    _activeRoute = null;
    _activePage = null;
    _activeSince = null;
    _lastPageName = null;
    _foregroundSince = null;
    _foreground = true;
    _persistTimer?.cancel();
    _persistTimer = null;
    _persistDirty = false;
    _loaded = false;
    _sp = null;
  }

  /// 同意状态变化时启用/停用采集。
  void setEnabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (!value) {
      _foregroundSince = null;
      _activeSince = null;
      _persistTimer?.cancel();
      _persistTimer = null;
      _persistDirty = false;
      return;
    }
    final now = DateTime.now();
    if (_foreground) _foregroundSince = now;
    if (_activePage != null) {
      // 同意前已经在某页面：补一条页面访问，让统计从同意时刻开始。
      _addEvent({
        'type': 'page_view',
        'page': _activePage,
        'at': _iso(now),
      });
      _activeSince = now;
    } else if (_lastPageName != null) {
      _addEvent({
        'type': 'page_view',
        'page': _lastPageName,
        'at': _iso(now),
      });
    }
  }

  /// 供路由观察者调用：即使未同意也记录当前页面名，方便同意后补记。
  void noteCurrentPage(String name) {
    _lastPageName = name;
  }

  void enterRoute(Route<dynamic> route, String name) {
    if (route is! PageRoute) return;
    noteCurrentPage(name);
    if (!_enabled) {
      // 未同意不发事件，但记住当前路由；同意瞬间从这里补 page_view。
      _routeNames[route] = name;
      _activeRoute = route;
      _activePage = name;
      return;
    }
    if (_activeRoute == route) return;
    _settleActive(now: DateTime.now());
    _routeNames[route] = name;
    _activeRoute = route;
    _activePage = name;
    _activeSince = DateTime.now();
    _addEvent({
      'type': 'page_view',
      'page': name,
      'at': _iso(_activeSince!),
    });
  }

  void leaveRoute(Route<dynamic> route, {Route<dynamic>? previousRoute}) {
    if (route is! PageRoute) return;
    final wasActive = _activeRoute == route;
    if (wasActive) {
      _settleActive(now: DateTime.now());
    }
    _routeNames.remove(route);
    if (wasActive) {
      _activeRoute = null;
      _activePage = null;
      _activeSince = null;
      final prev = previousRoute;
      if (prev is PageRoute && _routeNames.containsKey(prev)) {
        _activeRoute = prev;
        _activePage = _routeNames[prev];
        final now = DateTime.now();
        _activeSince = now;
        if (_enabled) {
          _addEvent({
            'type': 'page_view',
            'page': _activePage,
            'at': _iso(now),
          });
        }
      }
    }
  }

  void replaceRoute(Route<dynamic> newRoute, Route<dynamic> oldRoute) {
    leaveRoute(oldRoute, previousRoute: null);
    if (newRoute is PageRoute) {
      final name = _routeNames[oldRoute] ?? _lastPageName ?? 'page';
      enterRoute(newRoute, name);
    }
  }

  void _settleActive({required DateTime now}) {
    final since = _activeSince;
    final page = _activePage;
    _activeSince = null;
    if (!_enabled || since == null || page == null) return;
    final ms = now.difference(since).inMilliseconds;
    if (ms < 0) return;
    _addEvent({
      'type': 'page_dwell',
      'page': page,
      'duration_ms': ms,
      'at': _iso(now),
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    if (isForeground == _foreground) return;
    _foreground = isForeground;
    final now = DateTime.now();
    if (!_enabled) return;
    if (!isForeground) {
      final since = _foregroundSince ?? now;
      final ms = now.difference(since).inMilliseconds;
      if (ms > 0) {
        _addEvent({
          'type': 'app_session',
          'duration_ms': ms,
          'at': _iso(now),
        });
      }
      _foregroundSince = null;
      _settleActive(now: now);
      _activeSince = null;
      unawaited(flushNow());
    } else {
      _foregroundSince = now;
      if (_activeRoute != null) {
        _activeSince = now;
      }
      _addEvent({'type': 'app_resume', 'at': _iso(now)});
    }
  }

  void _addEvent(Map<String, dynamic> event) {
    if (!_enabled) return;
    event['id'] = _nextId++;
    event['at'] ??= _iso(DateTime.now());
    _events.add(event);
    if (_events.length > maxEvents) {
      _events.removeRange(0, _events.length - maxEvents);
    }
    _schedulePersist();
    onEventsChanged?.call();
  }

  void _schedulePersist() {
    _persistDirty = true;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 2), () {
      unawaited(flushNow());
    });
  }

  /// 把待上报事件与游标写入 SharedPreferences。
  Future<void> flushNow() async {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (!_persistDirty) return;
    _persistDirty = false;
    final sp = _sp ?? await SharedPreferences.getInstance();
    _sp = sp;
    await sp.setString(
      LocalStoreKeys.usageTracker,
      jsonEncode({'next_id': _nextId, 'events': _events}),
    );
  }

  /// 取最早的一批待上报事件（返回副本）。
  List<Map<String, dynamic>> pendingEvents({int limit = 500}) {
    if (limit <= 0) return const [];
    final take = _events.length > limit ? limit : _events.length;
    return [
      for (var i = 0; i < take; i++) Map<String, dynamic>.from(_events[i]),
    ];
  }

  /// 上报成功后确认删除已发送事件（按 id <= maxId）。
  Future<void> ackEvents(int maxId) async {
    final before = _events.length;
    _events.removeWhere((e) {
      final id = (e['id'] as num?)?.toInt() ?? 0;
      return id <= maxId;
    });
    if (_events.length != before) {
      _persistDirty = true;
      await flushNow();
    }
  }

  /// 用户撤回同意时丢弃未发送事件，避免以后重新同意时补传旧行为。
  Future<void> clearPendingEvents() async {
    if (_events.isEmpty) return;
    _events.clear();
    _persistDirty = true;
    await flushNow();
  }

  /// 强制写盘（即使当前没有标记 dirty，用于后台/退出前）。
  Future<void> persistNow() async {
    _persistDirty = true;
    await flushNow();
  }

  static String _iso(DateTime t) => t.toUtc().toIso8601String();
}

/// 页面访问观察者（仿 TtsStopOnRouteChange：只做轻量回调，不常驻 Timer/动画）。
class UsageRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 刚入栈就被替换/弹出时不再记录
      if (!route.isActive) return;
      final name = UsageTracker.instance._resolvePageName(route);
      UsageTracker.instance.enterRoute(route, name);
    });
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    UsageTracker.instance.leaveRoute(route, previousRoute: previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PageRoute) {
      UsageTracker.instance.leaveRoute(oldRoute);
    }
    if (newRoute is PageRoute) {
      final name = UsageTracker.instance._resolvePageName(newRoute);
      UsageTracker.instance.enterRoute(newRoute, name);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    UsageTracker.instance.leaveRoute(route, previousRoute: previousRoute);
  }
}

extension on UsageTracker {
  // 放扩展里避免把页面映射塞进公共 API；仍与 UsageTracker 同库可访问私有状态。
  String _resolvePageName(Route<dynamic> route) {
    final settingsName = route.settings.name;
    if (settingsName != null &&
        settingsName.isNotEmpty &&
        settingsName != '/' &&
        settingsName != '/home') {
      return _normalizePageName(settingsName);
    }
    final ctx = route is ModalRoute ? route.subtreeContext : null;
    final found = _findScreenName(ctx);
    if (found != null) return _normalizePageName(found);
    if (settingsName != null && settingsName.isNotEmpty) {
      return _normalizePageName(settingsName);
    }
    return '页面';
  }

  String _normalizePageName(String raw) {
    var name = raw.trim();
    if (name.startsWith('/')) name = name.substring(1);
    if (name.isEmpty) return '页面';
    final label = _pageLabels[name];
    if (label != null) return label;
    if (name.endsWith('Screen') || name.endsWith('Page')) return name;
    return name;
  }

  String? _findScreenName(BuildContext? ctx) {
    if (ctx is! Element) return null;
    final queue = <Element>[ctx];
    var steps = 0;
    while (queue.isNotEmpty && steps < 600) {
      final el = queue.removeAt(0);
      steps++;
      final name = el.widget.runtimeType.toString();
      if (_pageLabels.containsKey(name)) return name;
      if (name.endsWith('Screen') && name != '_ModalScope') return name;
      el.visitChildren(queue.add);
    }
    return null;
  }
}

/// 页面类名 → 可读名称（用于上报统计；不在界面展示）。
const Map<String, String> _pageLabels = {
  'HomeScreen': '首页',
  'ToolsScreen': '功能中心',
  'ProfileDashboardScreen': '学情档案',
  'AnalyticsDashboardScreen': '学习分析',
  'RouteMapScreen': '路线地图',
  'ChapterGuideScreen': '章节导读',
  'ReaderScreen': '原文阅读',
  'ThemeReadingScreen': '主题阅读',
  'ChapterTestScreen': '章节测试',
  'DiagnosticTestScreen': '摸底测试',
  'ReviewScreen': '复习',
  'ConceptDictionaryScreen': '概念词典',
  'ConceptGraphScreen': '概念图谱',
  'ConceptPathScreen': '概念路径',
  'DialogueHistoryScreen': '对话历史',
  'CloudAnalysisScreen': '云端对话分析',
  'CloudBackupScreen': '自动云备份',
  'DataBackupScreen': '本机数据',
  'LlmConfigScreen': 'LLM 配置',
  'TtsSettingsScreen': '语音包设置',
  'LegalScreen': '法律与隐私',
  'AboutScreen': '关于',
  'BadgeScreen': '勋章',
  'NotesScreen': '笔记',
  'ImitationScreen': '仿写',
  'ImitationPracticeScreen': '仿写练习',
  'ImportedBooksScreen': '导入书籍',
  'StudyCalendarScreen': '学习日历',
  'WrongBookScreen': '错题本',
  'FeynmanScreen': '费曼自述',
};
