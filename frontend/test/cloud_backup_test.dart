// 自动云备份门禁：WebDAV / S3 客户端 + 多设备合并 + 3-way 标注 + 冲突重试。
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:marxism_reader/offline/data_change_hook.dart';
import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/backup_reminder.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_backup_service.dart';
import 'package:marxism_reader/services/cloud/cloud_config.dart';
import 'package:marxism_reader/services/cloud/cloud_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _work = '《国家与革命》';
const _notesKey = 'reader_${_work}_nt';

CloudBackupConfig _cfg() => const CloudBackupConfig(
      enabled: true,
      autoSync: false,
      webdavUrl: 'https://dav.example.com/dav/',
      webdavUser: 'me@example.com',
      webdavPassword: 'app-pass',
      webdavPath: 'xxmz/backup.json',
    );

Future<void> _blankDevice([Map<String, Object>? prefs]) async {
  SharedPreferences.setMockInitialValues(Map<String, Object>.from(prefs ?? {}));
  LocalDb.reloadForTest();
  ImportedBooks.resetForTest();
  await LocalDb.ensure();
}

Future<Map<String, Object>> _dumpPrefs() async {
  final sp = await SharedPreferences.getInstance();
  final out = <String, Object>{};
  for (final k in sp.getKeys()) {
    final v = sp.get(k);
    if (v != null) out[k] = v;
  }
  return out;
}

class _MemoryCloud {
  String? body;
  String? etag;
  int fetches = 0;
  int saves = 0;
  bool conflictOnce = false;
}

class _MemoryStorage implements CloudStorage {
  _MemoryStorage(this.cloud);
  final _MemoryCloud cloud;

  @override
  Future<CloudRemoteFile?> fetch() async {
    cloud.fetches++;
    final b = cloud.body;
    if (b == null) return null;
    return CloudRemoteFile(b, etag: cloud.etag);
  }

  @override
  Future<void> save(String body, {String? ifMatch}) async {
    cloud.saves++;
    if (cloud.conflictOnce) {
      cloud.conflictOnce = false;
      throw CloudConflictException();
    }
    if (ifMatch != null && cloud.etag != null && ifMatch != cloud.etag) {
      throw CloudConflictException();
    }
    cloud.body = body;
    cloud.etag = '"e${cloud.saves}"';
  }

  @override
  Future<String> testConnection() async => 'ok';
}

CloudBackupService _svc(_MemoryCloud cloud, {DateTime? now}) => CloudBackupService(
      storageBuilder: (_) => _MemoryStorage(cloud),
      clock: () => now ?? DateTime(2026, 1, 2, 8, 30),
    );

class _BlockingSaveStorage implements CloudStorage {
  _BlockingSaveStorage(this.cloud, this.started, this.release);
  final _MemoryCloud cloud;
  final Completer<void> started;
  final Completer<void> release;

  @override
  Future<CloudRemoteFile?> fetch() async => null;

  @override
  Future<void> save(String body, {String? ifMatch}) async {
    started.complete();
    await release.future;
    cloud.body = body;
    cloud.saves++;
  }

  @override
  Future<String> testConnection() async => 'ok';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await _blankDevice();
    await BackupReminder.clear();
  });

  group('WebDAV 客户端', () {
    test('404 表示还没有备份；PUT 先建目录再上传；带 Basic 认证与 If-Match', () async {
      final calls = <String>[];
      var puts = 0;
      final client = MockClient((req) async {
        calls.add('${req.method} ${req.url}');
        expect(req.headers['authorization'],
            'Basic ${base64Encode(utf8.encode('me@example.com:app-pass'))}');
        if (req.method == 'GET') return http.Response('', 404);
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PUT') {
          puts++;
          if (puts == 1) return http.Response('', 404); // 目录尚不存在
          expect(req.headers['if-match'], '"e0"');
          expect(utf8.decode(req.bodyBytes), contains('"app": "xxmz"'));
          return http.Response('', 201);
        }
        return http.Response('', 500);
      });
      final storage = WebDavStorage(_cfg(), client: client);
      expect(await storage.fetch(), isNull);
      await storage.save('{"app": "xxmz"}', ifMatch: '"e0"');
      expect(calls, [
        'GET https://dav.example.com/dav/xxmz/backup.json',
        'PUT https://dav.example.com/dav/xxmz/backup.json',
        'MKCOL https://dav.example.com/dav/xxmz',
        'PUT https://dav.example.com/dav/xxmz/backup.json',
      ]);
    });

    test('MKCOL 只接受带尾斜杠：无斜杠 409 时补斜杠重试，随后 PUT 成功', () async {
      final calls = <String>[];
      var created = false;
      final client = MockClient((req) async {
        calls.add('${req.method} ${req.url}');
        if (req.method == 'GET') return http.Response('', 404);
        if (req.method == 'PUT') {
          return http.Response('', created ? 201 : 409);
        }
        if (req.method == 'MKCOL') {
          if (req.url.path.endsWith('/')) {
            created = true;
            return http.Response('', 201);
          }
          return http.Response('', 409);
        }
        return http.Response('', 500);
      });
      await WebDavStorage(_cfg(), client: client).save('{"app":"xxmz"}');
      expect(calls, [
        'PUT https://dav.example.com/dav/xxmz/backup.json',
        'MKCOL https://dav.example.com/dav/xxmz',
        'MKCOL https://dav.example.com/dav/xxmz/',
        'PUT https://dav.example.com/dav/xxmz/backup.json',
      ]);
    });

    test('坚果云地址漏写 /dav 自动补齐；409 给出可操作提示', () async {
      final urls = <String>[];
      var puts = 0;
      final client = MockClient((req) async {
        urls.add(req.url.toString());
        if (req.method == 'GET') return http.Response('', 404);
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PUT') {
          puts++;
          return http.Response('', puts == 1 ? 409 : 201);
        }
        return http.Response('', 500);
      });
      const nut = CloudBackupConfig(
        enabled: true,
        autoSync: false,
        webdavUrl: 'https://dav.jianguoyun.com/',
        webdavUser: 'me@example.com',
        webdavPassword: 'app-pass',
        webdavPath: 'xxmz/backup.json',
      );
      final nutStore = WebDavStorage(nut, client: client);
      expect(await nutStore.fetch(), isNull);
      await nutStore.save('{}');
      expect(urls.first, 'https://dav.jianguoyun.com/dav/xxmz/backup.json');
      expect(urls, contains('https://dav.jianguoyun.com/dav/xxmz'));

      final blocked = WebDavStorage(
          _cfg(),
          client: MockClient((req) async =>
              req.method == 'GET' ? http.Response('', 404) : http.Response('', 409)));
      await expectLater(
        blocked.save('{}'),
        throwsA(isA<CloudException>()
            .having((e) => e.message, 'message', contains('HTTP 409'))
            .having((e) => e.message, 'message', contains('备份目录'))),
      );
    });

    test('GET 404 / 409 都按云端无备份处理（父目录未建）', () async {
      for (final status in [404, 409]) {
        final storage = WebDavStorage(
            _cfg(), client: MockClient((_) async => http.Response('', status)));
        expect(await storage.fetch(), isNull, reason: 'GET $status');
        expect(await storage.testConnection(), contains('连接成功'));
      }
    });

    test('认证失败与 412 冲突给出明确错误', () async {
      final unauth = WebDavStorage(
          _cfg(), client: MockClient((_) async => http.Response('', 401)));
      await expectLater(
        unauth.fetch(),
        throwsA(isA<CloudException>()
            .having((e) => e.message, 'message', contains('认证失败'))),
      );
      final conflict = WebDavStorage(
          _cfg(), client: MockClient((_) async => http.Response('', 412)));
      await expectLater(
        conflict.save('{}', ifMatch: '"old"'),
        throwsA(isA<CloudConflictException>()),
      );
      final missing = WebDavStorage(
          _cfg(),
          client: MockClient((req) async => req.method == 'GET'
              ? http.Response('', 404)
              : http.Response('', 500)));
      expect(await missing.testConnection(), contains('连接成功'));
    });
  });

  group('S3 兼容客户端', () {
    test('SigV4 签名与独立计算结果一致', () {
      final headers = S3Signer.sign(
        method: 'GET',
        hostHeader: 'examplebucket.s3.amazonaws.com',
        canonicalUri: '/test.txt',
        payloadHash: S3Signer.emptyPayloadHash(),
        region: 'us-east-1',
        accessKey: 'AKIAIOSFODNN7EXAMPLE',
        secretKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
        now: DateTime.utc(2013, 5, 24, 0, 0, 0),
      );
      expect(headers['x-amz-date'], '20130524T000000Z');
      expect(
        headers['Authorization'],
        'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, '
        'SignedHeaders=host;x-amz-content-sha256;x-amz-date, '
        'Signature=df548e2ce037944d03f3e68682813b093763996d597cf890ca3d9037fd231eb4',
      );
      expect(S3Signer.awsEncode('a b/中'), 'a%20b%2F%E4%B8%AD');
      expect(S3Signer.awsEncode('a b/中', encodeSlash: false), 'a%20b/%E4%B8%AD');
    });

    test('Path-style：PUT / GET 地址与签名头正确，NoSuchKey 视为无备份', () async {
      final seen = <http.Request>[];
      final client = MockClient((req) async {
        seen.add(req);
        if (req.method == 'GET') {
          return http.Response(
              '<Error><Code>NoSuchKey</Code></Error>', 404);
        }
        return http.Response('', 200);
      });
      const cfg = CloudBackupConfig(
        enabled: true,
        autoSync: false,
        provider: CloudProvider.s3,
        s3Endpoint: 'https://s3.amazonaws.com',
        s3Region: 'us-east-1',
        s3Bucket: 'study-bucket',
        s3AccessKey: 'AKIAIOSFODNN7EXAMPLE',
        s3SecretKey: 'secret',
        s3Key: 'xxmz/backup.json',
        s3PathStyle: true,
      );
      final storage = S3Storage(cfg,
          client: client, clock: () => DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(await storage.fetch(), isNull);
      await storage.save('{"app":"xxmz"}');
      expect(seen.length, 2);
      expect(seen[0].url.toString(),
          'https://s3.amazonaws.com/study-bucket/xxmz/backup.json');
      expect(seen[1].url.toString(),
          'https://s3.amazonaws.com/study-bucket/xxmz/backup.json');
      expect(seen[1].headers['authorization'],
          startsWith('AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20260102/us-east-1/s3/aws4_request'));
      expect(seen[1].headers['x-amz-date'], '20260102T030405Z');
      expect(seen[1].headers['x-amz-content-sha256'], isNotEmpty);
      expect(utf8.decode(seen[1].bodyBytes), '{"app":"xxmz"}');
      // 失败响应要能区分认证 / Bucket 不存在
      final noBucket = S3Storage(cfg,
          client: MockClient((_) async => http.Response(
              '<Error><Code>NoSuchBucket</Code></Error>', 404)));
      await expectLater(
        noBucket.fetch(),
        throwsA(isA<CloudException>()
            .having((e) => e.message, 'message', contains('Bucket 不存在'))),
      );
    });

    test('Virtual-host style 地址：bucket.endpoint/key', () async {
      Uri? hit;
      final client = MockClient((req) async {
        hit = req.url;
        return http.Response('{"ok":true}', 200);
      });
      const cfg = CloudBackupConfig(
        enabled: true,
        autoSync: false,
        provider: CloudProvider.s3,
        s3Endpoint: 'https://s3.us-east-1.amazonaws.com',
        s3Region: 'us-east-1',
        s3Bucket: 'my-bucket',
        s3AccessKey: 'AK',
        s3SecretKey: 'SK',
        s3Key: 'xxmz/backup.json',
        s3PathStyle: false,
      );
      final storage = S3Storage(cfg, client: client);
      final remote = await storage.fetch();
      expect(remote?.body, '{"ok":true}');
      expect(hit.toString(),
          'https://my-bucket.s3.us-east-1.amazonaws.com/xxmz/backup.json');
    });
  });

  group('自动云备份同步', () {
    test('首次上传 → 新设备恢复 → 双方修改合并（含 3-way 标注与删除传播）', () async {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
          LocalStoreKeys.dialogues,
          jsonEncode({
            'd-1': {
              'id': 'd-1',
              'title': '旧标题',
              'created_at': '2026-01-01T09:00:00',
              'updated_at': '2026-01-01T09:01:00',
              'messages': [
                {'role': 'user', 'content': '旧问题', 'created_at': '2026-01-01T09:00:00'},
              ],
            },
          }));
      await sp.setString(
          _notesKey,
          jsonEncode([
            {'para': 1, 'text': 'A 的笔记', 't': '2026-01-01T09:00:00'},
          ]));
      LocalDb.reloadForTest();
      await LocalDb.ensure();

      final cloud = _MemoryCloud();
      final cfg = _cfg();

      // —— 设备 A 首次上传
      final a1 = _svc(cloud);
      await a1.load();
      await a1.configure(cfg);
      final r1 = await a1.syncNow();
      expect(r1.ok, isTrue);
      expect(r1.uploaded, isTrue);
      expect(cloud.body, isNotNull);
      expect(await BackupReminder.readLastTs(), isNotNull);
      final prefsA = await _dumpPrefs();
      a1.dispose();

      // —— 设备 B 空白机：拉取合并，不再重复上传
      await _blankDevice();
      final b1 = _svc(cloud);
      await b1.load();
      await b1.configure(cfg);
      final r2 = await b1.syncNow();
      expect(r2.ok, isTrue);
      expect(r2.merged, isTrue);
      expect(r2.uploaded, isFalse);
      expect(LocalDb.dialogues.containsKey('d-1'), isTrue);
      final notesB = (jsonDecode((await SharedPreferences.getInstance())
          .getString(_notesKey)!) as List);
      expect(notesB.length, 1);

      // —— 设备 B 新增对话、更新 d-1、新增一条笔记后上传
      final spB = await SharedPreferences.getInstance();
      await spB.setString(
          _notesKey,
          jsonEncode([
            ...notesB,
            {'para': 9, 'text': 'B 的笔记', 't': '2026-02-01T09:00:00'},
          ]));
      await spB.setString(
          LocalStoreKeys.dialogues,
          jsonEncode({
            'd-1': {
              'id': 'd-1',
              'title': 'B 更新后的标题',
              'created_at': '2026-01-01T09:00:00',
              'updated_at': '2026-03-01T09:01:00',
              'messages': [
                {'role': 'user', 'content': '旧问题', 'created_at': '2026-01-01T09:00:00'},
                {'role': 'ai', 'content': '新回答', 'created_at': '2026-03-01T09:01:00'},
              ],
            },
            'd-2': {
              'id': 'd-2',
              'title': 'B 的新对话',
              'created_at': '2026-02-01T10:00:00',
              'updated_at': '2026-02-01T10:01:00',
              'messages': [],
            },
          }));
      LocalDb.reloadForTest();
      await LocalDb.ensure();
      final r3 = await b1.syncNow();
      expect(r3.ok, isTrue);
      expect(r3.uploaded, isTrue);

      // —— 设备 B 删除自己那条笔记后同步（3-way 基线为两条笔记）
      await spB.setString(_notesKey, jsonEncode(notesB));
      LocalDb.reloadForTest();
      await LocalDb.ensure();
      final r5 = await b1.syncNow();
      expect(r5.ok, isTrue);
      expect(r5.uploaded, isTrue);
      b1.dispose();

      // —— 设备 A 回到第一轮之后的本地状态再同步：
      //    收到 B 的新对话 / 较新记录 / 删除传播（未被本机旧副本盖掉）
      await _blankDevice(prefsA);
      final a2 = _svc(cloud);
      await a2.load();
      expect(a2.config.enabled, isTrue);
      final r4 = await a2.syncNow();
      expect(r4.ok, isTrue);
      expect(LocalDb.dialogues.containsKey('d-2'), isTrue);
      expect(LocalDb.dialogues['d-1']?['title'], 'B 更新后的标题');
      final notesAfter = (jsonDecode((await SharedPreferences.getInstance())
          .getString(_notesKey)!) as List);
      expect(notesAfter.map((e) => e['text']).toList(), ['A 的笔记']);
      a2.dispose();
    });

    test('412 冲突：重新拉取合并后重试一次', () async {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_notesKey,
          jsonEncode([{'para': 1, 'text': '本机笔记'}]));
      LocalDb.reloadForTest();
      await LocalDb.ensure();
      final cloud = _MemoryCloud();
      final svc = _svc(cloud);
      await svc.load();
      await svc.configure(_cfg());
      cloud.conflictOnce = true;
      final r = await svc.syncNow();
      expect(r.ok, isTrue);
      expect(r.uploaded, isTrue);
      expect(cloud.fetches, 2);
      expect(cloud.saves, 2);
      svc.dispose();
    });

    test('云端文件损坏：报错且不覆盖云端、不记备份时间', () async {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_notesKey,
          jsonEncode([{'para': 1, 'text': '本机笔记'}]));
      LocalDb.reloadForTest();
      await LocalDb.ensure();
      final cloud = _MemoryCloud()..body = '{not json';
      final svc = _svc(cloud);
      await svc.load();
      await svc.configure(_cfg());
      final r = await svc.syncNow();
      expect(r.ok, isFalse);
      expect(r.message, contains('无法识别'));
      expect(cloud.body, '{not json');
      expect(cloud.saves, 0);
      expect(await BackupReminder.readLastTs(), isNull);
      expect(svc.state.lastOk, isFalse);
      svc.dispose();
    });

    test('同步上传期间用户产生的新改动不会被当成“无改动”清掉', () async {
      final cloud = _MemoryCloud();
      final started = Completer<void>();
      final release = Completer<void>();
      final svc = CloudBackupService(
        storageBuilder: (_) => _BlockingSaveStorage(cloud, started, release),
        clock: () => DateTime(2026, 1, 2, 8, 30),
      );
      await svc.start();
      await svc.configure(_cfg());
      final fut = svc.syncNow();
      await started.future;
      DataChangeHook.notify(); // 模拟上传过程中用户又答了一题/写了笔记
      release.complete();
      final r = await fut;
      expect(r.ok, isTrue);
      expect(svc.dirty, isTrue);
      svc.dispose();
    });

    test('配置校验与未开启提示（不联网）', () async {
      final cloud = _MemoryCloud();
      final svc = _svc(cloud);
      await svc.load();
      expect((await svc.syncNow()).ok, isFalse);
      await expectLater(
        svc.testConnection(const CloudBackupConfig(
            enabled: true,
            webdavUrl: 'ftp://x',
            webdavUser: 'u',
            webdavPassword: 'p')),
        throwsA(isA<CloudException>()),
      );
      expect(const CloudBackupConfig(enabled: true).validate(), isNotNull);
      final data = jsonDecode(await DataCompat.exportJson());
      expect(data['app'], 'xxmz');
      svc.dispose();
    });
  });
}
