// 匿名云端身份与访问令牌（D307，Phase 2 第一步）。
//
// 口径：
//   · 本地学习、本地学情分析、本地证据落库**永远不需要登录**；只有把数据送到
//     自建云端（云端分析 / 跨设备）时才用得上这份身份；
//   · device_id 在第一次需要时生成（随机 UUID v4），此后长期不变；
//     user_id / token 由服务端注册接口签发（本层只负责读写与校验，不发网络请求）；
//   · 只存 LocalDb 的独立小键（LocalStoreKeys.cloudIdentity），不放进 settings，
//     也不进导出的备份 JSON / 自动云备份：身份是本机凭证，跟着备份同步到另一台
//     设备会让两台设备共用一个云端账号（数据归属、配额、按账号删除都会串）；
//   · 备份导入不会覆盖身份；「清空本机数据」(LocalDb.resetAll) 会随 extras 一并
//     清掉，「重置学习进度」(LocalDb.resetLearning) 保留身份。
import 'dart:convert';
import 'dart:math';

import '../../offline/local_db.dart';
import '../../offline/local_store_keys.dart';

class CloudIdentity {
  const CloudIdentity({
    this.deviceId = '',
    this.userId = '',
    this.token = '',
    this.tokenExpiresAt = '',
    this.createdAt = '',
    this.updatedAt = '',
  });

  /// 本机设备标识（UUID v4，匿名，不含硬件/账号信息）。
  final String deviceId;

  /// 服务端签发的用户标识；空 = 未在云端注册。
  final String userId;

  /// 长期访问令牌；空 = 未注册 / 已退出。
  final String token;

  /// 令牌过期时间（ISO8601 UTC 或毫秒时间戳字符串）；空 = 不过期。
  final String tokenExpiresAt;

  final String createdAt;
  final String updatedAt;

  bool get hasDevice => deviceId.isNotEmpty;

  /// 是否已拿到服务端签发的身份与令牌（不检查令牌过期）。
  bool get registered => userId.isNotEmpty && token.isNotEmpty;

  /// 令牌是否已过期；没写过期时间按不过期处理，格式坏也按不过期处理
  /// （宁可让服务端返回 401 再刷新，也不因本地解析问题把用户踢回未注册）。
  bool isTokenExpired([DateTime? now]) {
    if (tokenExpiresAt.isEmpty) return false;
    final text = tokenExpiresAt.trim();
    final at = DateTime.tryParse(text);
    if (at != null) {
      return (now ?? DateTime.now()).toUtc().isAfter(at.toUtc());
    }
    final ms = int.tryParse(text);
    if (ms != null) {
      return (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch >= ms;
    }
    return false;
  }

  /// 可直接用于后续云端请求的鉴权头；未注册时只含设备标识。
  Map<String, String> get authHeaders => {
        if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  Map<String, dynamic> toJson() => {
        'version': 1,
        'device_id': deviceId,
        'user_id': userId,
        'token': token,
        'token_expires_at': tokenExpiresAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory CloudIdentity.fromJson(Map<String, dynamic> j) {
    String str(String k) {
      final v = j[k];
      if (v is String) return v;
      if (v == null) return '';
      return '$v';
    }

    return CloudIdentity(
      deviceId: str('device_id'),
      userId: str('user_id'),
      token: str('token'),
      tokenExpiresAt: str('token_expires_at'),
      createdAt: str('created_at'),
      updatedAt: str('updated_at'),
    );
  }

  CloudIdentity copyWith({
    String? deviceId,
    String? userId,
    String? token,
    String? tokenExpiresAt,
    String? createdAt,
    String? updatedAt,
  }) =>
      CloudIdentity(
        deviceId: deviceId ?? this.deviceId,
        userId: userId ?? this.userId,
        token: token ?? this.token,
        tokenExpiresAt: tokenExpiresAt ?? this.tokenExpiresAt,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}

class CloudIdentityStore {
  CloudIdentityStore._();

  /// 存放身份 JSON 的独立小键（登记于 LocalStoreKeys，不许改名）。
  static const String storageKey = LocalStoreKeys.cloudIdentity;

  /// 同步读内存副本；未设置或内容损坏返回 null。
  static CloudIdentity? peek() {
    final raw = LocalDb.extra(storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return CloudIdentity.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {
      // 身份读坏按未注册处理：本地流程不依赖它，重新 ensureDevice 会生成新设备号。
    }
    return null;
  }

  /// 读当前身份；没有则返回空身份（不主动生成设备号，避免没开云端也在写盘）。
  static Future<CloudIdentity> load() async {
    await LocalDb.ensure();
    return peek() ?? const CloudIdentity();
  }

  /// 写入身份，自动补 createdAt/updatedAt。
  static Future<CloudIdentity> save(CloudIdentity identity) async {
    await LocalDb.ensure();
    final now = _nowIso();
    final saved = identity.copyWith(
      createdAt: identity.createdAt.isEmpty ? now : identity.createdAt,
      updatedAt: now,
    );
    await LocalDb.setExtra(storageKey, jsonEncode(saved.toJson()));
    return saved;
  }

  /// 保证有稳定的 device_id：已有就原样返回，没有才生成并落盘。
  static Future<CloudIdentity> ensureDevice() async {
    final cur = await load();
    if (cur.deviceId.isNotEmpty) return cur;
    return save(cur.copyWith(deviceId: _newDeviceId()));
  }

  /// 云端注册/重新登录成功后写回服务端签发的 userId 与 token。
  static Future<CloudIdentity> applyRegistration({
    required String userId,
    required String token,
    String tokenExpiresAt = '',
  }) async {
    final cur = await ensureDevice();
    return save(CloudIdentity(
      deviceId: cur.deviceId,
      userId: userId.trim(),
      token: token.trim(),
      tokenExpiresAt: tokenExpiresAt.trim(),
      createdAt: cur.createdAt,
    ));
  }

  /// 退出云端账号：保留 device_id（设备还是这台），清掉 userId/token/过期时间。
  static Future<CloudIdentity> clearRegistration() async {
    final cur = await load();
    if (cur.userId.isEmpty && cur.token.isEmpty && cur.tokenExpiresAt.isEmpty) {
      return cur;
    }
    return save(cur.copyWith(userId: '', token: '', tokenExpiresAt: ''));
  }

  /// 彻底清掉本机身份（含 device_id）。仅「清空本机数据」或用户主动要求时调用。
  static Future<void> clear() async {
    await LocalDb.ensure();
    await LocalDb.setExtra(storageKey, null);
  }

  static String _nowIso() => DateTime.now().toUtc().toIso8601String();

  static String _newDeviceId() {
    Random rnd;
    try {
      rnd = Random.secure();
    } catch (_) {
      rnd = Random();
    }
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}
