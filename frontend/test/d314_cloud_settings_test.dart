// D314 云端配置区：匿名身份连接/退出、删除云端数据、隐私文案条数。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/screens/cloud_analysis_screen.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_analysis.dart';
import 'package:marxism_reader/services/cloud/cloud_identity.dart';
import 'package:marxism_reader/services/cloud/cloud_identity_api.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('删除云端数据：DELETE 带令牌并返回删除条数', () async {
    await _blank();
    await CloudIdentityStore.applyRegistration(
      userId: 'u' * 32,
      token: 'v1.test.sig',
      tokenExpiresAt: '2099-01-01T00:00:00Z',
    );
    final api = CloudIdentityApi(
      baseUrl: Uri.parse('https://cloud.example.com'),
      client: MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.url.path, '/api/device/data');
        expect(req.headers['authorization'], 'Bearer v1.test.sig');
        return _json({'ok': true, 'total': 3, 'deleted': {'lr_mastery_records': 3}});
      }),
    );
    final r = await api.deleteCloudData();
    expect(r.ok, isTrue);
    expect(r.message, '已删除 3 条云端学习记录');
    expect(r.statusCode, 200);
  });

  test('未连接身份时删除云端数据不发请求；401 给出重连提示', () async {
    await _blank();
    var calls = 0;
    final api = CloudIdentityApi(
      baseUrl: Uri.parse('https://cloud.example.com'),
      client: MockClient((req) async {
        calls++;
        return _json({'detail': '缺少云端身份令牌'}, 401);
      }),
    );
    final r0 = await api.deleteCloudData();
    expect(r0.ok, isFalse);
    expect(r0.message, '尚未连接云端身份');
    expect(calls, 0);

    await CloudIdentityStore.applyRegistration(
      userId: 'u' * 32,
      token: 'v1.test.sig',
      tokenExpiresAt: '2099-01-01T00:00:00Z',
    );
    final r1 = await api.deleteCloudData();
    expect(r1.ok, isFalse);
    expect(r1.message, '云端身份已失效，请重新连接');
    expect(calls, 1);
  });

  testWidgets('界面：已连接可退出云端身份，且不展示内部标识', (tester) async {
    await _blank();
    await CloudIdentityStore.applyRegistration(
      userId: 'u' * 32,
      token: 'v1.test.sig',
      tokenExpiresAt: '2099-01-01T00:00:00Z',
    );
    await CloudAnalysisConfigStore.save(
      baseUrl: 'https://cloud.example.com',
      consent: false,
    );
    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const CloudAnalysisScreen(routeId: 'route_A'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('云端匿名身份与数据'), findsOneWidget);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.textContaining('u' * 32), findsNothing);
    expect(find.textContaining('v1.test.sig'), findsNothing);
    expect(find.textContaining('2099-01-01'), findsOneWidget);

    final signOut = find.text('退出云端身份');
    await tester.ensureVisible(signOut);
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.text('退出云端身份？'), findsOneWidget);
    await tester.tap(find.text('确认退出'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();

    expect(find.text('未连接'), findsOneWidget);
    expect(find.text('连接云端身份'), findsOneWidget);
    expect(find.textContaining('已退出云端身份'), findsOneWidget);
    expect(CloudIdentityStore.peek()?.registered ?? false, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('界面：连接云端身份 → 删除云端数据，本机数据不受影响', (tester) async {
    await _blank();
    await CloudAnalysisConfigStore.save(
      baseUrl: 'https://cloud.example.com',
      consent: true,
    );
    LocalDb.dialogues['d1'] = {
      'id': 'd1',
      'title': '练习对话',
      'messages': [
        {'role': 'user', 'content': '实践就是改造世界的活动'},
      ],
    };
    await LocalDb.flushKey('dialogues');

    var deleteCalls = 0;
    final identityApi = CloudIdentityApi(
      baseUrl: Uri.parse('https://cloud.example.com'),
      client: MockClient((req) async {
        if (req.method == 'POST' && req.url.path == '/api/device/register') {
          return _json({
            'user_id': 'a' * 32,
            'token': 'v1.new.sig',
            'token_type': 'bearer',
            'expires_at': '2099-01-01T00:00:00Z',
          });
        }
        if (req.method == 'DELETE' && req.url.path == '/api/device/data') {
          deleteCalls++;
          expect(req.headers['authorization'], 'Bearer v1.new.sig');
          return _json({'ok': true, 'total': 2, 'deleted': {'lr_mastery_records': 2}});
        }
        return _json({'detail': 'not found'}, 404);
      }),
    );

    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: CloudAnalysisScreen(routeId: 'route_A', identityApi: identityApi),
    ));
    await tester.pumpAndSettle();
    expect(find.text('未连接'), findsOneWidget);

    final connect = find.text('连接云端身份');
    await tester.ensureVisible(connect);
    await tester.tap(connect);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(find.text('已连接'), findsOneWidget);
    expect(CloudIdentityStore.peek()?.token, 'v1.new.sig');
    expect(find.textContaining('已连接云端匿名身份'), findsOneWidget);
    expect(find.textContaining('a' * 32), findsNothing);

    final del = find.text('删除云端数据');
    await tester.ensureVisible(del);
    await tester.tap(del);
    await tester.pumpAndSettle();
    expect(find.text('删除云端数据？'), findsOneWidget);
    await tester.tap(find.text('确认删除'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(deleteCalls, 1);
    expect(find.textContaining('已删除 2 条云端学习记录'), findsOneWidget);
    expect(LocalDb.dialogues.containsKey('d1'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
