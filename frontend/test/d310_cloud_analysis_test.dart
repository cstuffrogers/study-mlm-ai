// D310 云端对话分析客户端测试（MockClient，不发真实网络请求）
//
// 关注点：
//   1. 上传前脱敏：邮箱/网址/手机号/证件号替换，普通句子与概念原话保留；
//   2. 载荷只含用户消息，不含 AI 回答/被拦截消息；未同意直接拒绝构造；
//   3. 云端地址与同意开关存 extras（随清空本机数据清除，不进学习备份）；
//   4. 分析请求带 Bearer，解析 200 结果；401/超时等返回可读文案；
//   5. 未注册身份时先自动注册再发分析请求。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_analysis.dart';
import 'package:marxism_reader/services/cloud/cloud_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('脱敏替换可识别信息，保留概念原话', () {
    final s = CloudAnalysisPayload.sanitize(
      ' 联系我 a@b.com 或 13800138000，证件 110101199003071234，'
      '资料 https://example.com/x?y=1 。我认为实践就是改造世界的物质活动  ',
    );
    expect(s, contains('[邮箱]'));
    expect(s, contains('[手机号]'));
    expect(s, contains('[证件号]'));
    expect(s, contains('[链接]'));
    expect(s, isNot(contains('a@b.com')));
    expect(s, isNot(contains('13800138000')));
    expect(s, contains('我认为实践就是改造世界的物质活动'));
    // 普通数字与年份不被误伤
    expect(CloudAnalysisPayload.sanitize('1848 年发表了宣言'), '1848 年发表了宣言');
  });

  test('载荷只含用户消息，未同意拒绝构造', () {
    final dialogues = [
      {
        'id': 'd1',
        'messages': [
          {'role': 'ai', 'content': 'AI 回答不应上传 实践'},
          {'role': 'user', 'content': '我的理解是实践就是改造世界', 'mode': 'chat'},
          {'role': 'user', 'content': '被拦截的话', 'blocked': true},
          {'role': 'user', 'content': '联系我 x@y.com'},
        ],
      },
      {
        'id': 'd2',
        'messages': [
          {'role': 'ai', 'content': '只有回答'},
        ],
      },
    ];
    final p = CloudAnalysisPayload.build(
      dialogues: dialogues,
      mastery: {
        'kn_practice': {
          'score': 0.4,
          'level': 'beginner',
          'basis': {'accuracy': 0.4, 'hack': 1.0},
        },
      },
      routeId: 'route_A',
      consent: true,
    );
    expect(p['consent'], isTrue);
    expect(p['route_id'], 'route_A');
    final ds = p['dialogues'] as List;
    expect(ds.length, 1);
    final msgs = (ds.first as Map)['messages'] as List;
    expect(msgs.length, 2);
    expect(msgs[0]['seq'], 1);
    expect(msgs[0]['content'], '我的理解是实践就是改造世界');
    expect(msgs[1]['content'], contains('[邮箱]'));
    final m = p['mastery'] as Map;
    final basis = (m['kn_practice'] as Map)['basis'] as Map;
    expect(basis.containsKey('accuracy'), isTrue);
    expect(basis.containsKey('hack'), isFalse);
    expect(CloudAnalysisPayload.previewCounts(p), {
      'dialogues': 1,
      'messages': 2,
      'nodes': 1,
    });
    expect(
      () => CloudAnalysisPayload.build(dialogues: dialogues, consent: false),
      throwsA(isA<CloudAnalysisError>()),
    );
  });

  test('云端地址与同意开关落 extras，校验非法地址并可清空', () async {
    await _blank();
    expect(CloudAnalysisConfigStore.load().configured, isFalse);
    final saved = await CloudAnalysisConfigStore.save(
      baseUrl: 'https://cloud.example.com/prefix///',
      consent: true,
    );
    expect(saved.baseUrl, 'https://cloud.example.com/prefix');
    expect(saved.consent, isTrue);
    expect(saved.configured, isTrue);
    // 重启读回
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    final loaded = CloudAnalysisConfigStore.load();
    expect(loaded.baseUrl, 'https://cloud.example.com/prefix');
    expect(loaded.consent, isTrue);
    expect(
      () => CloudAnalysisConfigStore.save(baseUrl: 'ftp://cloud.example.com', consent: true),
      throwsA(isA<CloudAnalysisError>()),
    );
    await CloudAnalysisConfigStore.clear();
    expect(LocalDb.extra(LocalStoreKeys.cloudAnalysis), isNull);
    expect(CloudAnalysisConfigStore.load().configured, isFalse);
  });

  test('分析请求带 Bearer 并解析结果；401 给出可读提示', () async {
    await _blank();
    await CloudIdentityStore.applyRegistration(
      userId: 'u' * 32,
      token: 'v1.test.sig',
      tokenExpiresAt: '2099-01-01T00:00:00Z',
    );
    final payload = CloudAnalysisPayload.build(
      dialogues: [
        {
          'id': 'd1',
          'messages': [
            {'role': 'user', 'content': '实践就是改造世界'},
          ],
        },
      ],
      consent: true,
    );
    String? auth;
    Map<String, dynamic>? sent;
    final ok = CloudAnalysisApi(
      baseUrl: _base,
      client: MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.toString(), 'https://cloud.example.com/api/analyze/dialogue');
        auth = req.headers['authorization'];
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({
          'route_id': 'route_A',
          'summary': {'evidence_count': 1},
          'updates': [],
          'root_cause': null,
          'next_step': null,
        });
      }),
    );
    final r = await ok.analyze(payload);
    expect(r.ok, isTrue);
    expect(r.statusCode, 200);
    expect(auth, 'Bearer v1.test.sig');
    expect(sent!['consent'], isTrue);
    expect((r.data['summary'] as Map)['evidence_count'], 1);

    final unauthorized = CloudAnalysisApi(
      baseUrl: _base,
      client: MockClient((req) async => _json({'detail': 'bad'}, 401)),
    );
    final e = await unauthorized.analyze(payload);
    expect(e.ok, isFalse);
    expect(e.statusCode, 401);
    expect(e.message, contains('身份'));

    final bad = CloudAnalysisApi(
      baseUrl: _base,
      client: MockClient((req) async => _json({'detail': '需要先同意'}, 400)),
    );
    final e2 = await bad.analyze(payload);
    expect(e2.ok, isFalse);
    expect(e2.message, contains('同意'));
  });

  test('未注册身份时先注册再分析', () async {
    await _blank();
    var registerPosts = 0;
    var analyzePosts = 0;
    final payload = CloudAnalysisPayload.build(
      dialogues: [
        {
          'id': 'd1',
          'messages': [
            {'role': 'user', 'content': '实践'},
          ],
        },
      ],
      consent: true,
    );
    final api = CloudAnalysisApi(
      baseUrl: _base,
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/device/register')) {
          registerPosts++;
          return _json({
            'user_id': 'a' * 32,
            'token': 'v1.fresh.sig',
            'token_type': 'bearer',
            'expires_at': '2099-01-01T00:00:00Z',
          });
        }
        if (req.url.path.endsWith('/api/analyze/dialogue')) {
          analyzePosts++;
          expect(req.headers['authorization'], 'Bearer v1.fresh.sig');
          return _json({'route_id': 'route_A', 'summary': {}});
        }
        return _json({'detail': 'not found'}, 404);
      }),
    );
    final r = await api.analyze(payload);
    expect(r.ok, isTrue);
    expect(registerPosts, 1);
    expect(analyzePosts, 1);
    // 注册结果已落盘
    final stored = await CloudIdentityStore.load();
    expect(stored.registered, isTrue);
    expect(stored.userId, 'a' * 32);
  });
}
