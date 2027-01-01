// 学习使用情况自动上报客户端（D317）。
//
// 与云端对话分析共用匿名设备身份：首次上报前自动注册/复用令牌；
// 401 时自动续签一次（换服务端密钥或令牌损坏），仍失败就保留事件等待下次。
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cloud_identity.dart';
import 'cloud_identity_api.dart';

class UsageReportResult {
  const UsageReportResult({
    required this.ok,
    this.message = '',
    this.statusCode,
    this.acceptedEvents = 0,
    this.snapshotUpdated = false,
  });

  final bool ok;
  final String message;
  final int? statusCode;
  final int acceptedEvents;
  final bool snapshotUpdated;
}

class UsageReportApi {
  UsageReportApi({
    required this.baseUrl,
    this.client,
    this.timeout = const Duration(seconds: 30),
  });

  final Uri baseUrl;
  final http.Client? client;
  final Duration timeout;

  Uri _endpoint(String path) {
    var basePath = baseUrl.path;
    while (basePath.endsWith('/')) {
      basePath = basePath.substring(0, basePath.length - 1);
    }
    return baseUrl.replace(path: '$basePath$path');
  }

  Future<UsageReportResult> report(
    Map<String, dynamic> payload, {
    CloudIdentity? identityOverride,
  }) async {
    final owned = client == null;
    final c = client ?? http.Client();
    try {
      var identity = identityOverride ?? await _ensureIdentity(c);
      if (identity == null) {
        return const UsageReportResult(ok: false, message: '云端身份注册失败');
      }
      var res = await _post(c, payload, identity);
      if (res.statusCode == 401) {
        // 自动续签一次：设备号不变，user_id 不变。
        final reg = await CloudIdentityApi(baseUrl: baseUrl, client: c).register();
        if (!reg.ok) {
          return UsageReportResult(
            ok: false,
            message: reg.message.isEmpty ? '云端身份已失效，请重新连接' : reg.message,
            statusCode: reg.statusCode,
          );
        }
        identity = reg.identity;
        res = await _post(c, payload, identity);
      }
      return res;
    } finally {
      if (owned) c.close();
    }
  }

  Future<CloudIdentity?> _ensureIdentity(http.Client c) async {
    final reg =
        await CloudIdentityApi(baseUrl: baseUrl, client: c).ensureRegistered();
    if (!reg.ok) return null;
    return reg.identity;
  }

  Future<UsageReportResult> _post(
    http.Client c,
    Map<String, dynamic> payload,
    CloudIdentity identity,
  ) async {
    try {
      final resp = await c
          .post(
            _endpoint('/api/usage/report'),
            headers: {
              'content-type': 'application/json',
              'accept': 'application/json',
              'authorization': 'Bearer ${identity.token}',
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
      Map<String, dynamic>? map;
      try {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        if (decoded is Map) map = decoded.cast<String, dynamic>();
      } catch (_) {
        map = null;
      }
      if (resp.statusCode == 200 && map != null) {
        return UsageReportResult(
          ok: true,
          statusCode: 200,
          acceptedEvents: (map['accepted_events'] as num?)?.toInt() ?? 0,
          snapshotUpdated: map['snapshot_updated'] == true,
        );
      }
      return UsageReportResult(
        ok: false,
        statusCode: resp.statusCode,
        message: _errorMessage(resp.statusCode, map),
      );
    } on TimeoutException {
      return const UsageReportResult(ok: false, message: '上传使用情况超时，请稍后再试');
    } catch (_) {
      return const UsageReportResult(
        ok: false,
        message: '无法连接云端服务，请检查网络',
      );
    }
  }

  static String _errorMessage(int code, Map<String, dynamic>? map) {
    final detail = map?['detail'];
    if (code == 400) {
      return detail is String && detail.isNotEmpty ? detail : '上传内容有误';
    }
    if (code == 401) return '云端身份已失效，请重新连接';
    if (code == 413) return '上传内容过多，已等待下次重试';
    if (code == 429) return '请求过于频繁，请稍后再试';
    if (code >= 500) return '云端服务暂时不可用，请稍后再试';
    return '上传使用情况失败（错误码 $code）';
  }
}
