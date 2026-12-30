// 云端对话分析客户端（D310 / Phase 2）。
//
// 与单机 LocalEvidence 同口径：
//   · 上传前先脱敏（邮箱/网址/手机号/身份证号）并只保留用户自己输入的消息；
//   · 必须用户显式同意（consent=true）才能构造上传载荷；
//   · 只把分析结果当作「带出处的证据」，不自动覆盖本地掌握度——
//     调用方拿到 updates 后仍按本地规则只升不降地合并；
//   · 不保存原始对话到云端数据库；失败返回结果对象、不抛给界面。
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../offline/local_db.dart';
import '../../offline/local_mastery.dart';
import '../../offline/local_store_keys.dart';
import 'cloud_identity.dart';
import 'cloud_identity_api.dart';

class CloudAnalysisError implements Exception {
  CloudAnalysisError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 上传前脱敏与载荷裁剪
class CloudAnalysisPayload {
  CloudAnalysisPayload._();

  static const int maxMessagesPerDialogue = 500;
  static const int maxDialogues = 200;
  static const int maxChars = 2000;
  static const int maxQuote = 120;

  static final RegExp _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
  static final RegExp _url = RegExp(r'https?://[^\s，。；、）)】\]>]+', caseSensitive: false);
  static final RegExp _phone = RegExp(r'(?<!\d)1[3-9]\d{9}(?!\d)');
  static final RegExp _idCard = RegExp(r'(?<!\d)\d{17}[\dXx](?!\d)');
  static final RegExp _space = RegExp(r'\s+');
  static final RegExp _control = RegExp(r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]');

  /// 脱敏并压缩空白；保留概念/观点原话，只替换可识别个人信息的片段。
  static String sanitize(String raw) {
    var t = raw.replaceAll(_control, ' ');
    t = t.replaceAll(_email, '[邮箱]');
    t = t.replaceAll(_url, '[链接]');
    t = t.replaceAll(_idCard, '[证件号]');
    t = t.replaceAll(_phone, '[手机号]');
    t = t.replaceAll(_space, ' ').trim();
    if (t.length > maxChars) {
      t = '${t.substring(0, maxChars)}…';
    }
    return t;
  }

  static String _clip(String s, int max) => s.length <= max ? s : s.substring(0, max);

  /// 从本地对话文档构造载荷；AI 回答、被拦截消息、非用户角色的消息都不上传。
  static Map<String, dynamic> build({
    required List<Map<String, dynamic>> dialogues,
    Map<String, dynamic> mastery = const {},
    String routeId = 'route_A',
    required bool consent,
  }) {
    if (!consent) {
      throw CloudAnalysisError('需要先同意上传脱敏后的对话用于分析');
    }
    final out = <Map<String, dynamic>>[];
    for (final d in dialogues.take(maxDialogues)) {
      final id = _clip('${d['id'] ?? ''}'.trim(), 100);
      final rawMsgs = (d['messages'] as List?) ?? const [];
      final msgs = <Map<String, dynamic>>[];
      for (var i = 0; i < rawMsgs.length && msgs.length < maxMessagesPerDialogue; i++) {
        final m = rawMsgs[i];
        if (m is! Map) continue;
        if ('${m['role'] ?? ''}' != 'user') continue;
        // 被立场层拦截的输入不产生学情证据；role 已不是 user，这里再兜一层。
        if (m['blocked'] == true) continue;
        final clean = sanitize('${m['content'] ?? ''}');
        if (clean.isEmpty) continue;
        msgs.add({
          'role': 'user',
          'seq': i,
          'content': clean,
          'mode': _clip('${m['mode'] ?? 'chat'}', 20),
          if ('${m['created_at'] ?? ''}'.isNotEmpty)
            'created_at': _clip('${m['created_at']}', 40),
        });
      }
      if (msgs.isNotEmpty) out.add({'id': id, 'messages': msgs});
    }
    final m = <String, dynamic>{};
    mastery.forEach((nid, rec) {
      if (rec is! Map) return;
      final basis = <String, dynamic>{};
      final rawBasis = rec['basis'];
      if (rawBasis is Map) {
        for (final k in const ['accuracy', 'difficulty', 'stability', 'dialogue', 'feynman']) {
          if (rawBasis[k] is num) basis[k] = rawBasis[k];
        }
      }
      m[nid] = {
        'node_id': nid,
        'score': rec['score'] is num ? rec['score'] : 0.0,
        'level': '${rec['level'] ?? 'unseen'}',
        'basis': basis,
      };
    });
    return {
      'consent': true,
      'route_id': routeId,
      'dialogues': out,
      'mastery': m,
    };
  }

  /// 便捷入口：直接读取 LocalDb 的对话与当前路线掌握度。
  static Map<String, dynamic> fromLocal({
    required String routeId,
    required bool consent,
  }) {
    final docs = LocalDb.dialogues.values
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    return build(
      dialogues: docs,
      mastery: LocalMastery.masteryMap(routeId),
      routeId: routeId,
      consent: consent,
    );
  }

  /// 本地证据摘要：用于「上传前预览条数」，不落库。
  static Map<String, int> previewCounts(Map<String, dynamic> payload) {
    final ds = (payload['dialogues'] as List?) ?? const [];
    final m = (payload['mastery'] as Map?) ?? const {};
    var msgs = 0;
    for (final d in ds) {
      if (d is Map) msgs += ((d['messages'] as List?) ?? const []).length;
    }
    return {'dialogues': ds.length, 'messages': msgs, 'nodes': m.length};
  }
}

class CloudAnalysisResult {
  const CloudAnalysisResult({
    required this.ok,
    this.data = const {},
    this.message = '',
    this.statusCode,
  });

  final bool ok;
  final Map<String, dynamic> data;
  final String message;
  final int? statusCode;
}

class CloudAnalysisApi {
  CloudAnalysisApi({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : _http = client;

  final Uri baseUrl;
  final http.Client? _http;
  final Duration timeout;

  Uri _endpoint(String path) {
    var basePath = baseUrl.path;
    while (basePath.endsWith('/')) {
      basePath = basePath.substring(0, basePath.length - 1);
    }
    return baseUrl.replace(path: '$basePath$path');
  }

  /// 分析一条已构造好的载荷；需要有效匿名身份，没有则先注册。
  Future<CloudAnalysisResult> analyze(
    Map<String, dynamic> payload, {
    CloudIdentity? identityOverride,
  }) async {
    var identity = identityOverride;
    if (identity == null) {
      final cur = await CloudIdentityStore.load();
      if (cur.registered && !cur.isTokenExpired()) {
        identity = cur;
      } else {
        final reg = await CloudIdentityApi(
          baseUrl: baseUrl,
          client: _http,
          timeout: const Duration(seconds: 15),
        ).ensureRegistered();
        if (!reg.ok || reg.identity.token.isEmpty) {
          return CloudAnalysisResult(
            ok: false,
            message: reg.message.isEmpty ? '无法连接云端身份服务' : reg.message,
            statusCode: reg.statusCode,
          );
        }
        identity = reg.identity;
      }
    }
    if (identity.token.isEmpty) {
      return const CloudAnalysisResult(ok: false, message: '云端身份尚未注册');
    }
    final owned = _http == null;
    final c = _http ?? http.Client();
    try {
      final resp = await c
          .post(
            _endpoint('/api/analyze/dialogue'),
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
        return CloudAnalysisResult(ok: true, data: map, statusCode: 200);
      }
      return CloudAnalysisResult(
        ok: false,
        message: _errorMessage(resp.statusCode, map),
        statusCode: resp.statusCode,
      );
    } on TimeoutException {
      return const CloudAnalysisResult(ok: false, message: '云端分析超时，请稍后再试');
    } catch (_) {
      return const CloudAnalysisResult(ok: false, message: '无法连接云端分析服务，请检查网络');
    } finally {
      if (owned) c.close();
    }
  }

  static String _errorMessage(int code, Map<String, dynamic>? map) {
    final detail = map?['detail'];
    if (code == 400) {
      return detail is String && detail.isNotEmpty ? detail : '请求内容有误，无法分析';
    }
    if (code == 401) return '云端身份已失效，请重新连接';
    if (code == 413) return '对话内容过多，请减少后重试';
    if (code == 429) return '请求过于频繁，请稍后再试';
    if (code >= 500) return '云端服务暂时不可用，请稍后再试';
    return '云端分析失败（错误码 $code）';
  }
}

class CloudAnalysisConfig {
  const CloudAnalysisConfig({this.baseUrl = '', this.consent = false});

  final String baseUrl;
  final bool consent;

  bool get configured => baseUrl.isNotEmpty;
}

class CloudAnalysisConfigStore {
  CloudAnalysisConfigStore._();

  static CloudAnalysisConfig load() {
    final raw = LocalDb.extra(LocalStoreKeys.cloudAnalysis);
    if (raw == null || raw.isEmpty) return const CloudAnalysisConfig();
    try {
      final v = jsonDecode(raw);
      if (v is! Map) return const CloudAnalysisConfig();
      return CloudAnalysisConfig(
        baseUrl: '${v['base_url'] ?? ''}',
        consent: v['consent'] == true,
      );
    } catch (_) {
      return const CloudAnalysisConfig();
    }
  }

  static Future<CloudAnalysisConfig> save({
    required String baseUrl,
    required bool consent,
  }) async {
    final clean = _normalizeBaseUrl(baseUrl);
    final cfg = CloudAnalysisConfig(baseUrl: clean, consent: consent);
    await LocalDb.setExtra(
      LocalStoreKeys.cloudAnalysis,
      jsonEncode({'base_url': cfg.baseUrl, 'consent': cfg.consent}),
    );
    return cfg;
  }

  static Future<void> clear() => LocalDb.setExtra(LocalStoreKeys.cloudAnalysis, null);

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      throw CloudAnalysisError('云端地址需要以 http:// 或 https:// 开头');
    }
    if (uri.query.isNotEmpty || uri.fragment.isNotEmpty) {
      throw CloudAnalysisError('云端地址不要带查询参数或 # 片段');
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return uri.replace(path: path).toString();
  }
}
