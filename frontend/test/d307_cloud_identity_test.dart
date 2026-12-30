// D307 匿名云端身份与 token 存储（Phase 2 第一步）测试
//
// 关注点：
//   1. 默认零写入：没开云端时 load() 不生成 device_id，本地流程（userId=demo_user）不变；
//   2. device_id 首次生成后跨重启稳定，格式为 UUID v4；
//   3. user_id / token / 过期时间可写回、可重启读回，鉴权头拼装正确；
//   4. 存储内容损坏时安全降级，不抛异常、不阻塞本地流程；
//   5. 退出云端账号只清 token；清空本机数据才连 device_id 一起清；重置学习进度保留身份；
//   6. 身份不进导出备份、不被备份导入覆盖，也不与 WebDAV/S3 云备份配置互相干扰。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/data_change_hook.dart';
import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_config.dart';
import 'package:marxism_reader/services/cloud/cloud_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

Future<void> _blank([Map<String, Object>? seed]) async {
  SharedPreferences.setMockInitialValues(Map<String, Object>.from(seed ?? {}));
  LocalDb.reloadForTest();
  ImportedBooks.resetForTest();
  await LocalDb.ensure();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('默认零写入：未开云端不生成设备号，本地流程仍是 demo_user', () async {
    await _blank();
    final id = await CloudIdentityStore.load();
    expect(id.deviceId, isEmpty);
    expect(id.hasDevice, isFalse);
    expect(id.registered, isFalse);
    expect(id.authHeaders, isEmpty);
    expect(LocalDb.extra(LocalStoreKeys.cloudIdentity), isNull);
    // 本地流程不因新增身份层而改变
    expect(LocalDb.userId, 'demo_user');
  });

  test('ensureDevice 生成 UUID v4 并跨重启稳定', () async {
    await _blank();
    final first = await CloudIdentityStore.ensureDevice();
    expect(first.deviceId, matches(_uuidV4));
    expect(first.createdAt, isNotEmpty);
    expect(first.updatedAt, isNotEmpty);
    expect(DateTime.tryParse(first.createdAt), isNotNull);
    expect(first.registered, isFalse);

    // 再调一次原样返回，不换设备号、不改创建时间
    final again = await CloudIdentityStore.ensureDevice();
    expect(again.deviceId, first.deviceId);
    expect(again.createdAt, first.createdAt);

    // 模拟重启：从 SharedPreferences 读回同一个设备号
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    final reloaded = await CloudIdentityStore.load();
    expect(reloaded.deviceId, first.deviceId);
    expect(reloaded.createdAt, first.createdAt);

    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(LocalStoreKeys.cloudIdentity);
    expect(raw, isNotNull);
    expect((jsonDecode(raw!) as Map)['device_id'], first.deviceId);
  });

  test('注册写回 user_id/token：鉴权头、过期判断与重启读回', () async {
    await _blank();
    final dev = await CloudIdentityStore.ensureDevice();
    final reg = await CloudIdentityStore.applyRegistration(
      userId: 'u_123',
      token: 'tok_abc',
      tokenExpiresAt: '2030-01-01T00:00:00.000Z',
    );
    expect(reg.deviceId, dev.deviceId);
    expect(reg.createdAt, dev.createdAt);
    expect(reg.userId, 'u_123');
    expect(reg.token, 'tok_abc');
    expect(reg.registered, isTrue);
    expect(reg.authHeaders, {
      'X-Device-Id': dev.deviceId,
      'Authorization': 'Bearer tok_abc',
    });
    expect(reg.isTokenExpired(DateTime.utc(2029, 12, 31)), isFalse);
    expect(reg.isTokenExpired(DateTime.utc(2030, 1, 2)), isTrue);

    LocalDb.reloadForTest();
    await LocalDb.ensure();
    final reloaded = await CloudIdentityStore.load();
    expect(reloaded.userId, 'u_123');
    expect(reloaded.token, 'tok_abc');
    expect(reloaded.tokenExpiresAt, '2030-01-01T00:00:00.000Z');
    expect(reloaded.registered, isTrue);

    // 毫秒时间戳同样可判断；空/坏格式按不过期处理（交给服务端 401 兜底）
    final ms = reg.copyWith(tokenExpiresAt: '4102444800000');
    expect(ms.isTokenExpired(DateTime.utc(2030, 1, 1)), isFalse);
    expect(ms.isTokenExpired(DateTime.utc(2101, 1, 1)), isTrue);
    expect(reg.copyWith(tokenExpiresAt: '').isTokenExpired(), isFalse);
    expect(reg.copyWith(tokenExpiresAt: 'not-a-date').isTokenExpired(), isFalse);
  });

  test('空 token 不算已注册，鉴权头只带设备号', () async {
    await _blank();
    await CloudIdentityStore.ensureDevice();
    final reg = await CloudIdentityStore.applyRegistration(
      userId: 'u_empty',
      token: '  ',
    );
    expect(reg.registered, isFalse);
    expect(reg.authHeaders.containsKey('Authorization'), isFalse);
    expect(reg.authHeaders['X-Device-Id'], reg.deviceId);
  });

  test('存储内容损坏时安全降级，ensureDevice 覆盖为合法身份', () async {
    await _blank({LocalStoreKeys.cloudIdentity: '{broken'});
    final id = await CloudIdentityStore.load();
    expect(id.deviceId, isEmpty);
    expect(id.registered, isFalse);
    expect(CloudIdentityStore.peek(), isNull);

    final fixed = await CloudIdentityStore.ensureDevice();
    expect(fixed.deviceId, matches(_uuidV4));
    final sp = await SharedPreferences.getInstance();
    final decoded = jsonDecode(sp.getString(LocalStoreKeys.cloudIdentity)!);
    expect(decoded, isA<Map>());

    // 顶层不是对象也不能炸
    await _blank({LocalStoreKeys.cloudIdentity: '[]'});
    expect(CloudIdentityStore.peek(), isNull);
  });

  test('退出云端账号保留设备号；清空本机身份才连设备号一起清', () async {
    await _blank();
    await CloudIdentityStore.ensureDevice();
    await CloudIdentityStore.applyRegistration(
      userId: 'u_1',
      token: 'tok_1',
      tokenExpiresAt: '2030-01-01T00:00:00.000Z',
    );
    final devId = CloudIdentityStore.peek()!.deviceId;

    final out = await CloudIdentityStore.clearRegistration();
    expect(out.deviceId, devId);
    expect(out.userId, isEmpty);
    expect(out.token, isEmpty);
    expect(out.tokenExpiresAt, isEmpty);
    expect(out.registered, isFalse);

    await CloudIdentityStore.applyRegistration(userId: 'u_1', token: 'tok_1');
    await CloudIdentityStore.clear();
    expect(LocalDb.extra(LocalStoreKeys.cloudIdentity), isNull);
    expect((await CloudIdentityStore.load()).hasDevice, isFalse);
  });

  test('重置学习进度保留身份，清空本机数据连同身份一起清', () async {
    await _blank();
    final dev = await CloudIdentityStore.ensureDevice();
    await CloudIdentityStore.applyRegistration(userId: 'u_1', token: 'tok_1');

    await LocalDb.resetLearning();
    final afterLearning = await CloudIdentityStore.load();
    expect(afterLearning.deviceId, dev.deviceId);
    expect(afterLearning.registered, isTrue);

    await LocalDb.resetAll();
    expect(LocalDb.extra(LocalStoreKeys.cloudIdentity), isNull);
    expect((await CloudIdentityStore.load()).registered, isFalse);
  });

  test('身份不进导出备份、不被备份导入覆盖，与云备份配置互不干扰', () async {
    await _blank();
    final dev = await CloudIdentityStore.ensureDevice();
    await CloudIdentityStore.applyRegistration(
      userId: 'u_cloud_zzz',
      token: 'tok_secret_xyz',
    );

    final exported = await DataCompat.exportJson(includeApiKey: true);
    expect(exported.contains(dev.deviceId), isFalse);
    expect(exported.contains('u_cloud_zzz'), isFalse);
    expect(exported.contains('tok_secret_xyz'), isFalse);
    final top = jsonDecode(exported) as Map;
    expect((top['docs'] as Map).containsKey(LocalStoreKeys.cloudIdentity), isFalse);

    // 从备份恢复（换一台设备的数据）不应覆盖本机身份
    final backup = jsonEncode({
      'app': 'xxmz',
      'format': DataCompat.backupFormat,
      'data_schema': DataCompat.schema,
      'docs': {
        LocalStoreKeys.settings: {'route_id': 'route_B'},
      },
    });
    await DataCompat.importJson(backup);
    final kept = await CloudIdentityStore.load();
    expect(kept.deviceId, dev.deviceId);
    expect(kept.userId, 'u_cloud_zzz');
    expect(kept.token, 'tok_secret_xyz');
    expect(LocalDb.routeId, 'route_B');

    // WebDAV/S3 云备份配置是另一份独立键，保存/清除都不碰身份
    await CloudConfigStore.save(const CloudBackupConfig(
      enabled: true,
      webdavUrl: 'https://dav.example.com/dav/',
      webdavUser: 'me@example.com',
      webdavPassword: 'app-pass',
    ));
    expect((await CloudIdentityStore.load()).token, 'tok_secret_xyz');
    await CloudConfigStore.clear();
    final afterClear = await CloudIdentityStore.load();
    expect(afterClear.deviceId, dev.deviceId);
    expect(afterClear.registered, isTrue);
  });

  test('身份写入与清除会通知数据变化钩子', () async {
    await _blank();
    var n = 0;
    void listener() => n++;
    DataChangeHook.add(listener);
    try {
      await CloudIdentityStore.ensureDevice();
      expect(n, greaterThan(0));
      final before = n;
      await CloudIdentityStore.clear();
      expect(n, greaterThan(before));
    } finally {
      DataChangeHook.remove(listener);
    }
  });
}
