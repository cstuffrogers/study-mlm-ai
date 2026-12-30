// 匿名云端身份客户端（D308）：对接后端 `POST /api/device/register` 与
// `GET /api/device/me`。
//
// 口径：
//   · 只在真正需要云端能力时调用；本地学习/本地分析永远不触发注册；
//   · 首次调用 ensureRegistered()：确保本机有 device_id → 注册拿 user_id/token →
//     写入 CloudIdentityStore（LocalDb 独立小键，不进备份）；
//   · 令牌未过期且已注册时直接复用，不发网络请求；
//   · 失败返回 CloudIdentityResult（不抛异常），调用方据此回落本地流程；
//     注册失败不写入半截令牌，设备号会保留，下次重试仍是同一设备/同一身份；
//   · 响应与错误文案面向后续 UI：不包含内部路径、堆栈或原始设备号。
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cloud_identity.dart';

class CloudIdentityResult {
  const CloudIdentityResult({
    required this.ok,
    this.identity = const CloudIdentity(),
    this.message = '',
    this.statusCode,
    this.fromCache = false,
  });

  const CloudIdentityResult.ok(CloudIdentity value, {this.fromCache = false})
      : ok = true,
        identity = value,
        message = '',
        statusCode = 200;

  final bool ok;
  final CloudIdentity identity;
  final String message;

  /// HTTP 状态码；网络异常/解析失败时为 null。
  final int? statusCode;

  /// 未发网络请求、直接复用本机有效身份。
  final bool fromCache;
}

class CloudIdentityApi {
  CloudIdentityApi({
    required this.baseUrl,
    http.Client? client,
    Duration timeout = const Duration(seconds: 15),
  })  : _http = client,
        _requestTimeout = timeout;

  final Uri baseUrl;
  final http.Client? _http;
  final Duration _requestTimeout;

  Uri _endpoint(String path) {
    var basePath = baseUrl.path;
    while (basePath.endsWith('/')) {
      basePath = basePath.substring(0, basePath.length - 1);
    }
    return baseUrl.replace(path: '$basePath$path');
  }

  Future<_HttpReply> _send(Future<http.Response> Function(http.Client) call) async {
    final owned = _http == null;
    final c = _http ?? http.Client();
    try {
      final res = await call(c).timeout(_requestTimeout);
      return _HttpReply(res.statusCode, res.bodyBytes);
    } on TimeoutException {
      return const _HttpReply(null, null, message: '连接云端超时，请稍后再试');
    } catch (_) {
      return const _HttpReply(null, null, message: '无法连接云端服务，请检查网络');
    } finally {
      if (owned) c.close();
    }
  }

  /// 强制向云端注册/续签（同设备重复调用得到同一 user_id 与新令牌）。
  Future<CloudIdentityResult> register() async {
    final device = await CloudIdentityStore.ensureDevice();
    final reply = await _send((c) => c.post(
          _endpoint('/api/device/register'),
          headers: const {
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode({'device_id': device.deviceId}),
        ));
    if (reply.statusCode == null) {
      return CloudIdentityResult(ok: false, message: reply.message);
    }
    final code = reply.statusCode!;
    final map = reply.jsonMap;
    if (code == 200) {
      final userId = _str(map?['user_id']);
      final token = _str(map?['token']);
      final expiresAt = _str(map?['expires_at']);
      if (userId.isEmpty || token.isEmpty) {
        return CloudIdentityResult(
          ok: false,
          message: '云端返回的身份信息不完整',
          statusCode: code,
        );
      }
      final saved = await CloudIdentityStore.applyRegistration(
        userId: userId,
        token: token,
        tokenExpiresAt: expiresAt,
      );
      return CloudIdentityResult.ok(saved);
    }
    return CloudIdentityResult(
      ok: false,
      message: _errorMessage(code),
      statusCode: code,
    );
  }

  /// 取可用身份：本机已有未过期令牌直接复用；否则注册一次。
  Future<CloudIdentityResult> ensureRegistered() async {
    final cur = await CloudIdentityStore.load();
    if (cur.registered && !cur.isTokenExpired()) {
      return CloudIdentityResult.ok(cur, fromCache: true);
    }
    return register();
  }

  /// 用当前令牌探测云端身份是否仍有效（`GET /api/device/me`）。
  Future<CloudIdentityResult> me() async {
    final cur = await CloudIdentityStore.load();
    if (!cur.registered) {
      return const CloudIdentityResult(ok: false, message: '尚未注册云端身份');
    }
    final reply = await _send((c) => c.get(
          _endpoint('/api/device/me'),
          headers: {
            'accept': 'application/json',
            ...cur.authHeaders,
          },
        ));
    if (reply.statusCode == null) {
      return CloudIdentityResult(ok: false, message: reply.message);
    }
    final code = reply.statusCode!;
    if (code == 200) {
      final userId = _str(reply.jsonMap?['user_id']);
      if (userId.isNotEmpty && userId != cur.userId) {
        return CloudIdentityResult(
          ok: false,
          message: '云端身份与本机记录不一致',
          statusCode: code,
        );
      }
      return CloudIdentityResult.ok(cur);
    }
    if (code == 401) {
      return CloudIdentityResult(
        ok: false,
        message: '云端身份已失效，请重新绑定',
        statusCode: code,
      );
    }
    return CloudIdentityResult(
      ok: false,
      message: _errorMessage(code),
      statusCode: code,
    );
  }

  /// 删除当前匿名身份在云端的全部学习记录（`DELETE /api/device/data`）。
  /// 只清理该身份自己的云端记录，不影响本机数据；未连接时直接返回失败。
  Future<CloudIdentityResult> deleteCloudData() async {
    final cur = await CloudIdentityStore.load();
    if (!cur.registered) {
      return const CloudIdentityResult(ok: false, message: '尚未连接云端身份');
    }
    final reply = await _send((c) => c.delete(
          _endpoint('/api/device/data'),
          headers: {
            'accept': 'application/json',
            ...cur.authHeaders,
          },
        ));
    if (reply.statusCode == null) {
      return CloudIdentityResult(ok: false, message: reply.message);
    }
    final code = reply.statusCode!;
    if (code == 200) {
      final total = (reply.jsonMap?['total'] as num?)?.toInt() ?? 0;
      return CloudIdentityResult(
        ok: true,
        identity: cur,
        statusCode: code,
        message: '已删除 $total 条云端学习记录',
      );
    }
    if (code == 401) {
      return CloudIdentityResult(
        ok: false,
        message: '云端身份已失效，请重新连接',
        statusCode: code,
      );
    }
    if (code >= 500) {
      return CloudIdentityResult(
        ok: false,
        message: '云端服务暂时不可用，请稍后再试',
        statusCode: code,
      );
    }
    return CloudIdentityResult(
      ok: false,
      message: '删除云端数据失败（错误码 $code）',
      statusCode: code,
    );
  }

  static String _str(Object? v) => v is String ? v.trim() : '';

  static String _errorMessage(int code) {
    if (code == 400) return '设备标识无效，无法注册云端身份';
    if (code == 401) return '云端身份已失效，请重新绑定';
    if (code >= 500) return '云端服务暂时不可用，请稍后再试';
    return '云端身份注册失败（错误码 $code）';
  }
}

class _HttpReply {
  const _HttpReply(this.statusCode, this.body, {this.message = ''});

  final int? statusCode;
  final List<int>? body;
  final String message;

  Map<String, dynamic>? get jsonMap {
    final bytes = body;
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map) return decoded.cast<String, dynamic>();
      return null;
    } catch (_) {
      return null;
    }
  }
}
