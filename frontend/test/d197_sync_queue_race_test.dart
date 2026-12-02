// D197 门禁：离线同步队列的并发口径。
//
// 原状两个真缺陷（都出在「读队列 → 上报 → 写回」不是原子的）：
//  ① 首页启动、SyncNotice 重试、pullAnchor 都会调 flush()，同一批事件被并行
//     上报两次 → 服务端重复记账（作答流重复、掌握度被算两遍）；
//  ② flush 用启动时的旧快照覆盖队列，把上报期间用户新产生的事件抹掉，
//     界面上还显示「已同步」—— 用户根本不知道丢了。
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/services/sync_service_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可卡住的上报桩：批量上报（>1 条）卡在 gate 上，单条上报直接抛（模拟离线）。
class _SlowApi implements SyncApi {
  final Completer<void> gate = Completer<void>();
  int batchPushes = 0;
  int singlePushes = 0;

  @override
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> events,
      {String routeId = 'route_A', String userId = 'demo_user'}) async {
    if (events.length <= 1) {
      singlePushes++;
      throw Exception('offline');
    }
    batchPushes++;
    await gate.future;
    return {
      'applied': events.length,
      'skipped': 0,
      'details': const <Map<String, dynamic>>[],
    };
  }

  @override
  Future<Map<String, dynamic>> pull(
          {String routeId = 'route_A', String userId = 'demo_user'}) async =>
      {'route_id': routeId};

  @override
  Future<Map<String, dynamic>> saveProgress(String sectionId, int lastPosition,
          {String routeId = 'route_A',
          String status = 'in_progress',
          String userId = 'demo_user'}) async =>
      {'section_id': sectionId};
}

Future<List<Map<String, dynamic>>> _queued() async {
  final sp = await SharedPreferences.getInstance();
  final raw = sp.getString(LocalStoreKeys.syncQueue);
  if (raw == null || raw.isEmpty) return const [];
  return (jsonDecode(raw) as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('并发 flush 只上报一次', () async {
    await SharedPreferences.getInstance();
    final api = _SlowApi();
    final c = SyncController(api: api);
    // 预置两条待同步事件
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
        LocalStoreKeys.syncQueue,
        jsonEncode([
          {'type': 'progress', 'section_id': 'sec_A_01', 'route_id': 'route_A'},
          {'type': 'progress', 'section_id': 'sec_A_02', 'route_id': 'route_A'},
        ]));

    final f1 = c.flush();
    final f2 = c.flush();
    final f3 = c.flush();
    // 等队列读完、真正进到 push（被 gate 卡住）
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(api.batchPushes, 1, reason: '三个调用必须复用同一次上报');
    api.gate.complete();
    await Future.wait([f1, f2, f3]);

    expect(api.batchPushes, 1);
    expect(await _queued(), isEmpty);
  });

  test('上报期间新产生的事件不会被 flush 覆盖掉', () async {
    final api = _SlowApi();
    final c = SyncController(api: api);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
        LocalStoreKeys.syncQueue,
        jsonEncode([
          {'type': 'progress', 'section_id': 'sec_A_01', 'route_id': 'route_A'},
          {'type': 'progress', 'section_id': 'sec_A_02', 'route_id': 'route_A'},
        ]));

    final f = c.flush(); // 卡在 gate 上
    // 上报进行中，用户又离线产生了一条新事件（单条上报抛错 → 入队）
    final p = c.reportProgress('sec_A_09', 5);
    await Future<void>.delayed(Duration.zero);
    api.gate.complete();
    await Future.wait([f, p]);

    final q = await _queued();
    expect(q, hasLength(1), reason: '旧事件已上报，新事件必须留在队列里');
    expect(q.single['section_id'], 'sec_A_09');
    expect(api.batchPushes, 1);
  });
}
