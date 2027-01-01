// D317 学习使用情况自动上报：同意存储、事件采集、快照脱敏、上报客户端与首启弹窗。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_endpoint.dart';
import 'package:marxism_reader/services/cloud/cloud_identity.dart';
import 'package:marxism_reader/services/cloud/usage_consent.dart';
import 'package:marxism_reader/services/cloud/usage_report_api.dart';
import 'package:marxism_reader/services/cloud/usage_report_service.dart';
import 'package:marxism_reader/services/cloud/usage_snapshot.dart';
import 'package:marxism_reader/services/cloud/usage_tracker.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:marxism_reader/widgets/usage_consent_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

Future<void> _blank() async {
  SharedPreferences.setMockInitialValues({});
  LocalDb.reloadForTest();
  ImportedBooks.resetForTest();
  await LocalDb.ensure();
}

http.Response _json(Map<String, dynamic> body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    UsageReportService.instance.resetForTest();
  });

  test('云端地址解析：内置为空时回落手填地址，非法地址不联网', () {
    expect(CloudEndpoint.resolve('https://cloud.example.com/api/'),
        Uri.parse('https://cloud.example.com/api/'));
    expect(CloudEndpoint.resolve('http://127.0.0.1:8787'), isNotNull);
    expect(CloudEndpoint.resolve(''), isNull);
    expect(CloudEndpoint.resolve('ftp://cloud.example.com'), isNull);
    expect(CloudEndpoint.resolve('not a url'), isNull);
  });

  test('同意状态存 SharedPreferences：未决定 / 同意 / 版本升级失效', () async {
    await _blank();
    var c = await UsageConsentStore.read();
    expect(c.decided, isFalse);
    expect(c.granted, isFalse);

    c = await UsageConsentStore.save(granted: true);
    expect(c.decided, isTrue);
    expect(c.granted, isTrue);
    expect(c.version, UsageConsentStore.currentVersion);
    expect(c.decidedAt, isNotEmpty);
    final again = await UsageConsentStore.read();
    expect(again.granted, isTrue);

    // 旧版本同意不自动沿用
    SharedPreferences.setMockInitialValues({
      LocalStoreKeys.usageConsent:
          jsonEncode({'version': 0, 'granted': true, 'decided_at': 'x'}),
    });
    c = await UsageConsentStore.read();
    expect(c.decided, isFalse);

    await UsageConsentStore.save(granted: false);
    expect((await UsageConsentStore.read()).decided, isTrue);
    expect((await UsageConsentStore.read()).granted, isFalse);
  });

  test('采集器：未同意不记录；同意后补 page_view，切页结算时长并落盘', () async {
    await _blank();
    await UsageConsentStore.save(granted: false);
    final tracker = UsageTracker.instance;
    tracker.resetForTest();
    await tracker.load();
    expect(tracker.enabled, isFalse);

    final home = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final reader = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    tracker.enterRoute(home, '首页');
    expect(tracker.pendingCount, 0, reason: '未同意前不允许记录任何事件');

    tracker.setEnabled(true);
    expect(tracker.pendingCount, 1, reason: '同意瞬间要给当前页补一条访问');
    var ev = tracker.pendingEvents(limit: 10);
    expect(ev.single['type'], 'page_view');
    expect(ev.single['page'], '首页');
    expect(ev.single['id'], 1);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    tracker.enterRoute(reader, '原文阅读');
    expect(tracker.pendingCount, 3);
    ev = tracker.pendingEvents(limit: 10);
    expect(ev[1]['type'], 'page_dwell');
    expect(ev[1]['page'], '首页');
    expect(ev[1]['duration_ms'], isA<int>());
    expect(ev[2]['type'], 'page_view');
    expect(ev[2]['page'], '原文阅读');

    await tracker.persistNow();
    await UsageConsentStore.save(granted: true);
    final raw = (await SharedPreferences.getInstance())
        .getString(LocalStoreKeys.usageTracker);
    expect(raw, isNotNull);
    expect(raw, contains('page_view'));
    expect(raw, isNot(contains('off_usage_consent')));

    // 模拟重启后读回
    tracker.resetForTest();
    await tracker.load();
    expect(tracker.enabled, isTrue);
    expect(tracker.pendingCount, 3);
    expect(tracker.pendingEvents(limit: 2).length, 2);

    // 上报确认：只删 <= maxId，之后撤回同意会清空剩余事件
    await tracker.ackEvents(1);
    expect(tracker.pendingCount, 2);
    await tracker.clearPendingEvents();
    expect(tracker.pendingCount, 0);
  });

  test('生命周期切换结算学习时长，关闭采集后不再记录', () async {
    await _blank();
    await UsageConsentStore.save(granted: true);
    final tracker = UsageTracker.instance;
    tracker.resetForTest();
    await tracker.load();

    await Future<void>.delayed(const Duration(milliseconds: 3));
    tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(tracker.pendingCount, 1);
    expect(tracker.pendingEvents().single['type'], 'app_session');
    tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(tracker.pendingCount, 2);
    expect(tracker.pendingEvents()[1]['type'], 'app_resume');

    tracker.setEnabled(false);
    tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(tracker.pendingCount, 2);

    // 事件上限：超限丢最早
    tracker.setEnabled(true);
    final page = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    for (var i = 0; i < UsageTracker.maxEvents ~/ 2 + 5; i++) {
      tracker.enterRoute(page, '首页');
      tracker.leaveRoute(page);
    }
    expect(tracker.pendingCount, UsageTracker.maxEvents);
  });

  test('学习快照：含对话/答题/掌握度，脱敏且绝不带 settings 与拦截消息', () async {
    await _blank();
    LocalDb.settings['llm_api_key'] = 'sk-secret';
    LocalDb.dialogues['d1'] = {
      'id': 'd1',
      'title': '联系 a@b.com',
      'created_at': '2026-01-01T00:00:00Z',
      'messages': [
        {'role': 'user', 'content': '邮箱 a@b.com，手机 13800138000', 'message_seq': 0},
        {'role': 'blocked', 'content': '这段被拦截不应上传'},
        {'role': 'ai', 'content': '回答 https://example.com/x', 'message_seq': 1},
      ],
    };
    LocalDb.attempts.add({'correct': false, 'answer': '联系 13900139000'});
    LocalDb.mastery['route_A'] = {
      'kn_a01': {'score': 0.8, 'status': 'stable'}
    };

    final snap = UsageSnapshot.build();
    final text = jsonEncode(snap);
    expect(snap.containsKey('settings'), isFalse);
    expect(text, isNot(contains('sk-secret')));
    expect(text, isNot(contains('这段被拦截不应上传')));
    expect(text, isNot(contains('a@b.com')));
    expect(text, isNot(contains('13800138000')));
    expect(text, isNot(contains('13900139000')));
    expect(text, isNot(contains('https://example.com/x')));
    expect(text, contains('[邮箱]'));
    expect(text, contains('[手机号]'));
    expect(text, contains('[链接]'));
    expect(snap['dialogues'][0]['messages'].length, 2);
    expect(snap['mastery']['route_A']['kn_a01']['score'], 0.8);
    expect(snap['attempts'].length, 1);
  });

  test('学习快照：超大单条对话按预算裁掉最早消息', () async {
    await _blank();
    final msgs = [
      for (var i = 0; i < 300; i++)
        {
          'role': 'user',
          'content': '实' * 2000 + '#$i',
          'message_seq': i,
        },
    ];
    LocalDb.dialogues['huge'] = {
      'id': 'huge',
      'title': '超长对话',
      'messages': msgs,
    };
    final snap = UsageSnapshot.build();
    final bytes = utf8.encode(jsonEncode(snap)).length;
    expect(bytes, lessThanOrEqualTo(UsageSnapshot.maxSnapshotBytes));
    final outMsgs = snap['dialogues'][0]['messages'] as List;
    expect(outMsgs.length, lessThan(300));
    expect(outMsgs, isNotEmpty);
    // 保留的是最近的消息
    expect(outMsgs.last['message_seq'], 299);
  });

  test('上报客户端：401 自动续签一次后重试，并带 Bearer 与请求体', () async {
    await _blank();
    await CloudIdentityStore.save(const CloudIdentity(
      deviceId: '11111111-1111-4111-8111-111111111111',
      userId: '',
    ));
    var reportCalls = 0;
    var registerCalls = 0;
    final api = UsageReportApi(
      baseUrl: Uri.parse('https://cloud.example.com'),
      client: MockClient((req) async {
        if (req.url.path == '/api/device/register') {
          registerCalls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['device_id'], matches(_uuidV4));
          return _json({
            'user_id': 'a' * 32,
            'token': 'v1.new.sig',
            'token_type': 'bearer',
            'expires_at': '2099-01-01T00:00:00Z',
          });
        }
        expect(req.url.path, '/api/usage/report');
        reportCalls++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['consent'], isTrue);
        expect(body['schema'], 1);
        if (reportCalls == 1) {
          expect(req.headers['authorization'], 'Bearer v1.old.sig');
          return _json({'detail': '令牌已过期'}, 401);
        }
        expect(req.headers['authorization'], 'Bearer v1.new.sig');
        return _json({
          'ok': true,
          'accepted_events': 0,
          'snapshot_updated': true,
        });
      }),
    );

    final res = await api.report(
      {'consent': true, 'schema': 1},
      identityOverride: const CloudIdentity(
        deviceId: '11111111-1111-4111-8111-111111111111',
        userId: 'user1',
        token: 'v1.old.sig',
        tokenExpiresAt: '2099-01-01T00:00:00Z',
      ),
    );
    expect(res.ok, isTrue);
    expect(res.statusCode, 200);
    expect(res.snapshotUpdated, isTrue);
    expect(reportCalls, 2);
    expect(registerCalls, 1);
  });

  test('上报服务：注册身份→上传事件与快照→确认事件；无变化不重复上传', () async {
    await _blank();
    UsageReportService.instance.resetForTest();
    await UsageConsentStore.save(granted: true);
    await UsageTracker.instance.load();
    final route = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    UsageTracker.instance.enterRoute(route, '首页');
    LocalDb.dialogues['d1'] = {
      'id': 'd1',
      'title': '测试对话',
      'messages': [
        {'role': 'user', 'content': '什么是实践', 'message_seq': 0},
      ],
    };
    expect(UsageTracker.instance.pendingCount, 1);

    var reportCalls = 0;
    Map<String, dynamic>? captured;
    final client = MockClient((req) async {
      if (req.url.path == '/api/device/register') {
        return _json({
          'user_id': 'b' * 32,
          'token': 'v1.token.sig',
          'token_type': 'bearer',
          'expires_at': '2099-01-01T00:00:00Z',
        });
      }
      expect(req.url.path, '/api/usage/report');
      reportCalls++;
      captured = jsonDecode(req.body) as Map<String, dynamic>;
      expect(req.headers['authorization'], 'Bearer v1.token.sig');
      return _json({
        'ok': true,
        'accepted_events': (captured!['events'] as List).length,
        'snapshot_updated': captured!.containsKey('snapshot'),
      });
    });

    final base = Uri.parse('https://cloud.example.com');
    final res =
        await UsageReportService.instance.flush(baseUrl: base, client: client);
    expect(res, isNotNull);
    expect(res!.ok, isTrue);
    expect(reportCalls, 1);
    expect(captured!['consent'], isTrue);
    expect(captured!['client_version'], isNotEmpty);
    expect(captured!['events'], hasLength(1));
    expect(captured!['snapshot'], isA<Map>());
    expect(captured!['snapshot_digest'], isNotEmpty);
    expect(UsageTracker.instance.pendingCount, 0);

    final state = (await SharedPreferences.getInstance())
        .getString(LocalStoreKeys.usageReportState);
    expect(state, contains('b'));
    // 没有新事件且快照摘要没变 -> 不再联网
    final again =
        await UsageReportService.instance.flush(baseUrl: base, client: client);
    expect(again, isNull);
    expect(reportCalls, 1);
  });

  testWidgets('首次启动授权弹窗：拒绝/同意都会写入决定', (tester) async {
    await _blank();
    bool? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await maybeShowUsageConsent(context);
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('隐私与学习数据'), findsOneWidget);
    expect(find.textContaining('页面访问与每页停留时长'), findsOneWidget);
    expect(find.textContaining('不会上传大模型 API Key'), findsOneWidget);

    await tester.tap(find.text('暂不同意'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect((await UsageConsentStore.read()).decided, isTrue);
    expect((await UsageConsentStore.read()).granted, isFalse);

    // 已决定后不再弹
    final ctx = tester.element(find.byType(Scaffold));
    await _blank();
    await UsageConsentStore.save(granted: false);
    final second =
        await tester.runAsync(() => maybeShowUsageConsent(ctx));
    expect(second, isNull);
    await tester.pump();
    expect(find.text('隐私与学习数据'), findsNothing);
  });
}
