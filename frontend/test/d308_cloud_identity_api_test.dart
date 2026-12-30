// D308 匿名云端身份客户端测试（MockClient，不发真实网络请求）
//
// 关注点：
//   1. ensureRegistered：本机未注册 → 生成 device_id → POST /api/device/register →
//      写回 user_id/token/expires_at；再次调用直接复用（不再发请求）；
//   2. 令牌过期时自动重新注册（同设备号，user_id 不变）；
//   3. 注册失败（400/500/网络异常/返回缺字段）不写入半截令牌，返回可读文案；
//   4. me() 带上 Authorization 与 X-Device-Id，401 正确提示；
//   5. baseUrl 带路径前缀时端点拼接正确。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_identity.dart';
import 'package:marxism_reader/services/cloud/cloud_identity_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

final _base = Uri.parse('https://cloud.example.com');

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

  test('ensureRegistered 首次注册并落盘，第二次直接复用本机身份', () async {
    await _blank();
    var posts = 0;
    String? sentDevice;
    final api = CloudIdentityApi(
      baseUrl: _base,
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.toString(), 'https://cloud.example.com/api/device/register');
        expect(req.headers['content-type'], startsWith('application/json'));
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        sentDevice = body['device_id'] as String?;
        posts++;
        return _json({
          'user_id': 'a' * 32,
          'token': 'v1.token.sig',
          'token_type': 'bearer',
          'expires_at': '2099-01-01T00:00:00Z',
        });
      }),
    );

    final r = await api.ensureRegistered();
    expect(r.ok, isTrue);
    expect(r.fromCache, isFalse);
    expect(posts, 1);
    expect(sentDevice, matches(_uuidV4));
    expect(r.identity.userId, 'a' * 32);
    expect(r.identity.token, 'v1.token.sig');
    expect(r.identity.deviceId, sentDevice);
    expect(r.identity.authHeaders['Authorization'], 'Bearer v1.token.sig');

    // 已持久化，重启后仍在
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    final stored = await CloudIdentityStore.load();
    expect(stored.userId, 'a' * 32);
    expect(stored.token, 'v1.token.sig');
    expect(stored.deviceId, sentDevice);

    // 再次调用不发网络请求
    final r2 = await api.ensureRegistered();
    expect(r2.ok, isTrue);
    expect(r2.fromCache, isTrue);
    expect(posts, 1);
    expect(r2.identity.userId, 'a' * 32);
  });

  test('令牌过期时自动重新注册，设备号不变', () async {
    await _blank();
    final dev = await CloudIdentityStore.ensureDevice();
    await CloudIdentityStore.applyRegistration(
      userId: 'old_user',
      token: 'v1.expired.sig',
      tokenExpiresAt: '2020-01-01T00:00:00Z',
    );
    var posts = 0;
    final api = CloudIdentityApi(
      baseUrl: _base,
      client: MockClient((req) async {
        posts++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['device_id'], dev.deviceId);
        return _json({
          'user_id': 'b' * 32,
          'token': 'v1.fresh.sig',
          'expires_at': '2099-01-01T00:00:00Z',
        });
      }),
    );
    final r = await api.ensureRegistered();
    expect(r.ok, isTrue);
    expect(r.fromCache, isFalse);
    expect(posts, 1);
    expect(r.identity.deviceId, dev.deviceId);
    expect(r.identity.userId, 'b' * 32);
    expect(r.identity.token, 'v1.fresh.sig');
  });

  test('注册失败不写入半截令牌，返回可读错误', () async {
    await _blank();
    Future<CloudIdentityResult> run(http.Client client) async {
      final api = CloudIdentityApi(baseUrl: _base, client: client);
      return api.ensureRegistered();
    }

    // 400
    var r = await run(MockClient((_) async => _json({'detail': 'bad'}, 400)));
    expect(r.ok, isFalse);
    expect(r.statusCode, 400);
    expect(r.message, contains('设备标识'));
    expect((await CloudIdentityStore.load()).registered, isFalse);
    expect((await CloudIdentityStore.load()).hasDevice, isTrue);

    // 500
    r = await run(MockClient((_) async => http.Response('err', 500)));
    expect(r.ok, isFalse);
    expect(r.statusCode, 500);
    expect(r.message, contains('云端服务'));
    expect((await CloudIdentityStore.load()).token, isEmpty);

    // 200 但缺 token
    r = await run(MockClient((_) async => _json({'user_id': 'x'})));
    expect(r.ok, isFalse);
    expect(r.statusCode, 200);
    expect(r.message, isNotEmpty);
    expect((await CloudIdentityStore.load()).token, isEmpty);

    // 网络异常
    r = await run(MockClient((_) async => throw Exception('socked failed')));
    expect(r.ok, isFalse);
    expect(r.statusCode, isNull);
    expect(r.message, contains('无法连接'));
    expect((await CloudIdentityStore.load()).registered, isFalse);

    // 非 JSON 响应
    r = await run(MockClient((_) async => http.Response('<html>', 200)));
    expect(r.ok, isFalse);
    expect(r.message, isNotEmpty);
    expect((await CloudIdentityStore.load()).token, isEmpty);
  });

  test('me() 携带 Bearer 与设备号，401 给出失效提示', () async {
    await _blank();
    await CloudIdentityStore.ensureDevice();
    await CloudIdentityStore.applyRegistration(
      userId: 'c' * 32,
      token: 'v1.live.sig',
      tokenExpiresAt: '2099-01-01T00:00:00Z',
    );
    final stored = await CloudIdentityStore.load();

    String? auth;
    String? did;
    final api = CloudIdentityApi(
      baseUrl: _base,
      client: MockClient((req) async {
        expect(req.method, 'GET');
        expect(req.url.toString(), 'https://cloud.example.com/api/device/me');
        auth = req.headers['authorization'];
        did = req.headers['x-device-id'];
        return _json({'user_id': stored.userId, 'expires_at': '2099-01-01T00:00:00Z'});
      }),
    );
    final r = await api.me();
    expect(r.ok, isTrue);
    expect(auth, 'Bearer v1.live.sig');
    expect(did, stored.deviceId);
    expect(r.identity.userId, stored.userId);

    final expiredApi = CloudIdentityApi(
      baseUrl: _base,
      client: MockClient((_) async => _json({'detail': '令牌无效'}, 401)),
    );
    final r2 = await expiredApi.me();
    expect(r2.ok, isFalse);
    expect(r2.statusCode, 401);
    expect(r2.message, contains('失效'));
  });

  test('me() 未注册时不发请求；baseUrl 带路径前缀时端点正确', () async {
    await _blank();
    var calls = 0;
    final api = CloudIdentityApi(
      baseUrl: Uri.parse('https://cloud.example.com/xxmz/'),
      client: MockClient((req) async {
        calls++;
        expect(
          req.url.toString(),
          'https://cloud.example.com/xxmz/api/device/register',
        );
        return _json({
          'user_id': 'd' * 32,
          'token': 'v1.prefix.sig',
          'expires_at': '2099-01-01T00:00:00Z',
        });
      }),
    );
    final r0 = await api.me();
    expect(r0.ok, isFalse);
    expect(calls, 0);

    final r = await api.register();
    expect(r.ok, isTrue);
    expect(calls, 1);
    expect(r.identity.userId, 'd' * 32);
  });
}
