// 云备份存储客户端：WebDAV（坚果云 / Nextcloud / 通用）与 S3 兼容对象存储。
//
// 只用 HTTP + 手写 AWS SigV4（crypto 包的 HMAC-SHA256），不引入笨重 SDK：
//   · WebDAV：GET / PUT / MKCOL；坚果云地址 https://dav.jianguoyun.com/dav/
//   · S3：支持自定义 Endpoint / Region / Path-style（MinIO、R2、OSS 等 S3 兼容）
// 凭证只在本机使用，随请求发送到用户配置的服务端。
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'cloud_config.dart';

class CloudException implements Exception {
  CloudException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CloudRemoteFile {
  const CloudRemoteFile(this.body, {this.etag});
  final String body;
  final String? etag;
}

/// 云端版本已被别的设备改动（WebDAV If-Match 412），需要重新拉取合并。
class CloudConflictException extends CloudException {
  CloudConflictException() : super('云端备份已更新，正在合并重试');
}

abstract class CloudStorage {
  Future<CloudRemoteFile?> fetch();
  Future<void> save(String body, {String? ifMatch});
  Future<String> testConnection();
}

CloudStorage buildCloudStorage(CloudBackupConfig config, {http.Client? client}) {
  if (config.isS3) return S3Storage(config, client: client);
  return WebDavStorage(config, client: client);
}

const Duration _cloudTimeout = Duration(seconds: 25);

// ---------------------------------------------------------------- WebDAV

class WebDavStorage implements CloudStorage {
  WebDavStorage(this.config, {http.Client? client})
      : _client = client ?? http.Client();

  final CloudBackupConfig config;
  final http.Client _client;

  /// 坚果云 WebDAV 的根路径固定挂在 `/dav/` 下；用户少填 `/dav` 时自动补齐，
  /// 避免 MKCOL / PUT 一直收到 409（找不到父目录）。
  Uri get _base {
    final parsed = Uri.parse(config.webdavUrl.trim());
    if (parsed.host.toLowerCase() != 'dav.jianguoyun.com') return parsed;
    final segs = parsed.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isEmpty || segs.first != 'dav') {
      return parsed.replace(pathSegments: ['dav', ...segs]);
    }
    return parsed;
  }

  Uri get _uri {
    final base = _base;
    final segs = <String>[
      ...base.pathSegments.where((s) => s.isNotEmpty),
      ...config.webdavPath.trim().split('/').where((s) => s.isNotEmpty),
    ];
    return base.replace(pathSegments: segs);
  }

  Map<String, String> get _auth => {
        'Authorization':
            'Basic ${base64Encode(utf8.encode('${config.webdavUser.trim()}:${config.webdavPassword}'))}',
      };

  Future<http.Response> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    List<int>? body,
  }) async {
    final req = http.Request(method, uri);
    req.headers.addAll(_auth);
    if (headers != null) req.headers.addAll(headers);
    if (body != null) req.bodyBytes = body;
    try {
      final streamed = await _client.send(req).timeout(_cloudTimeout);
      return await http.Response.fromStream(streamed).timeout(_cloudTimeout);
    } on TimeoutException {
      throw CloudException('连接 WebDAV 超时：请检查网络或服务器地址');
    } on CloudException {
      rethrow;
    } catch (e) {
      throw CloudException('无法连接 WebDAV：请检查服务器地址与网络（$e）');
    }
  }

  void _checkAuth(int status) {
    if (status == 401 || status == 403) {
      throw CloudException('WebDAV 认证失败：请检查账号与应用密码（坚果云需要用「应用密码」，不是登录密码）');
    }
  }

  @override
  Future<CloudRemoteFile?> fetch() async {
    final uri = _uri;
    final res = await _send('GET', uri);
    // 文件不存在返回 404；部分 WebDAV 服务端（父目录尚未创建时）会返回 409，
    // 同样表示「云端还没有备份」，随后首次上传会先建父目录。
    if (res.statusCode == 404 || res.statusCode == 409) return null;
    _checkAuth(res.statusCode);
    if (res.statusCode == 200) {
      return CloudRemoteFile(
        utf8.decode(res.bodyBytes, allowMalformed: true),
        etag: res.headers['etag'],
      );
    }
    throw CloudException('WebDAV 读取失败（HTTP ${res.statusCode}）');
  }

  static bool _mkcolRetryWithSlash(int status) =>
      status == 301 ||
      status == 302 ||
      status == 307 ||
      status == 308 ||
      status == 400 ||
      status == 404 ||
      status == 409;

  Future<void> _ensureParentDirs() async {
    final path = config.webdavPath.trim();
    final parts = path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length <= 1) return;
    final base = _base;
    final baseSegs = base.pathSegments.where((s) => s.isNotEmpty).toList();
    for (var i = 1; i < parts.length; i++) {
      final parents = [...baseSegs, ...parts.sublist(0, i)];
      var res = await _send(
          'MKCOL', base.replace(pathSegments: parents));
      _checkAuth(res.statusCode);
      // 有些 WebDAV 服务端（含部分坚果云/网关实现）只接受带尾斜杠的 MKCOL；
      // 不带斜杠会返回 409/400，目录其实没建出来，随后 PUT 也一直 409。
      if (_mkcolRetryWithSlash(res.statusCode)) {
        res = await _send(
            'MKCOL', base.replace(pathSegments: [...parents, '']));
        _checkAuth(res.statusCode);
      }
      if (res.statusCode >= 400 &&
          res.statusCode != 405 &&
          res.statusCode != 409) {
        throw CloudException('WebDAV 创建目录失败（HTTP ${res.statusCode}）');
      }
    }
  }

  @override
  Future<void> save(String body, {String? ifMatch}) async {
    final bytes = utf8.encode(body);
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      if (ifMatch != null && ifMatch.isNotEmpty) 'If-Match': ifMatch,
    };
    var res = await _send('PUT', _uri, headers: headers, body: bytes);
    if (res.statusCode == 404 || res.statusCode == 409) {
      // 目录还没建（或用户首次使用）：建好父目录再传一次
      await _ensureParentDirs();
      res = await _send('PUT', _uri, headers: headers, body: bytes);
    }
    if (res.statusCode == 412) throw CloudConflictException();
    _checkAuth(res.statusCode);
    if (res.statusCode == 200 || res.statusCode == 201 || res.statusCode == 204) {
      return;
    }
    if (res.statusCode == 409) {
      final nested = config.webdavPath.trim().split('/').where((s) => s.isNotEmpty).length > 1;
      throw CloudException(nested
          ? 'WebDAV 上传失败（HTTP 409）：备份目录无法创建。请确认服务器地址（坚果云为 https://dav.jianguoyun.com/dav/）与账号有写入权限；也可把备份路径先改成 backup.json 再试'
          : 'WebDAV 上传失败（HTTP 409）：云端路径冲突。请确认服务器地址（坚果云为 https://dav.jianguoyun.com/dav/）与备份路径正确');
    }
    throw CloudException('WebDAV 上传失败（HTTP ${res.statusCode}）');
  }

  @override
  Future<String> testConnection() async {
    final remote = await fetch();
    return remote == null
        ? '连接成功（云端还没有备份，首次同步会上传本机数据）'
        : '连接成功（云端已有备份，同步时会合并双方数据）';
  }
}

// ---------------------------------------------------------------- S3

/// AWS Signature Version 4 签名（S3）。
class S3Signer {
  S3Signer._();

  /// RFC3986 编码：只保留未保留字符（A-Z a-z 0-9 - _ . ~），斜杠按需保留。
  static String awsEncode(String input, {bool encodeSlash = true}) {
    final bytes = utf8.encode(input);
    final out = StringBuffer();
    for (final b in bytes) {
      final c = String.fromCharCode(b);
      final unreserved = (b >= 48 && b <= 57) ||
          (b >= 65 && b <= 90) ||
          (b >= 97 && b <= 122) ||
          c == '-' ||
          c == '_' ||
          c == '.' ||
          c == '~' ||
          (!encodeSlash && c == '/');
      if (unreserved) {
        out.write(c);
      } else {
        out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static List<int> _hmac(List<int> key, String data) =>
      Hmac(sha256, key).convert(utf8.encode(data)).bytes.toList();

  /// 返回需要附加到请求上的头（Authorization / x-amz-date / x-amz-content-sha256）。
  ///
  /// [hostHeader] 必须与实际发送的 Host 一致（含非默认端口）；
  /// [canonicalUri] 是已经按 RFC3986 编码好的路径（以 / 开头）。
  static Map<String, String> sign({
    required String method,
    required String hostHeader,
    required String canonicalUri,
    required String payloadHash,
    required String region,
    required String accessKey,
    required String secretKey,
    required DateTime now,
  }) {
    final utc = now.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    final amzDate = '${utc.year.toString().padLeft(4, '0')}${two(utc.month)}${two(utc.day)}'
        'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
    final dateStamp = amzDate.substring(0, 8);

    final canonicalHeaders =
        'host:$hostHeader\nx-amz-content-sha256:$payloadHash\nx-amz-date:$amzDate\n';
    const signedHeaders = 'host;x-amz-content-sha256;x-amz-date';
    final canonicalRequest = '$method\n$canonicalUri\n\n'
        '$canonicalHeaders\n$signedHeaders\n$payloadHash';
    final scope = '$dateStamp/${region.trim()}/s3/aws4_request';
    final stringToSign = 'AWS4-HMAC-SHA256\n$amzDate\n$scope\n'
        '${sha256.convert(utf8.encode(canonicalRequest))}';
    List<int> key = utf8.encode('AWS4${secretKey.trim()}');
    key = _hmac(key, dateStamp);
    key = _hmac(key, region.trim());
    key = _hmac(key, 's3');
    key = _hmac(key, 'aws4_request');
    final signature = _hex(_hmac(key, stringToSign));

    return {
      'x-amz-date': amzDate,
      'x-amz-content-sha256': payloadHash,
      'Authorization': 'AWS4-HMAC-SHA256 Credential=${accessKey.trim()}/$scope, '
          'SignedHeaders=$signedHeaders, Signature=$signature',
    };
  }

  static String emptyPayloadHash() =>
      sha256.convert(const <int>[]).toString();
}

class S3Storage implements CloudStorage {
  S3Storage(this.config, {http.Client? client, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  final CloudBackupConfig config;
  final http.Client _client;
  final DateTime Function() _clock;

  ({Uri uri, String hostHeader, String canonicalUri}) _buildTarget() {
    final ep = Uri.parse(config.s3Endpoint.trim());
    final baseSegs = ep.pathSegments.where((s) => s.isNotEmpty).toList();
    final bucket = config.s3Bucket.trim();
    final keySegs = config.s3Key.trim().split('/').where((s) => s.isNotEmpty).toList();
    final segs = config.s3PathStyle
        ? [...baseSegs, bucket, ...keySegs]
        : [...baseSegs, ...keySegs];
    final host = config.s3PathStyle ? ep.host : '$bucket.${ep.host}';
    final hasExplicitPort = ep.hasPort;
    final hostHeader = hasExplicitPort ? '$host:${ep.port}' : host;
    final canonicalUri = '/${segs.map((s) => S3Signer.awsEncode(s)).join('/')}';
    final raw = '${ep.scheme}://$hostHeader$canonicalUri';
    return (uri: Uri.parse(raw), hostHeader: hostHeader, canonicalUri: canonicalUri);
  }

  Future<http.Response> _send(
    String method,
    ({Uri uri, String hostHeader, String canonicalUri}) target, {
    String? body,
  }) async {
    final payload = body == null ? const <int>[] : utf8.encode(body);
    final payloadHash = sha256.convert(payload).toString();
    final signed = S3Signer.sign(
      method: method,
      hostHeader: target.hostHeader,
      canonicalUri: target.canonicalUri,
      payloadHash: payloadHash,
      region: config.s3Region,
      accessKey: config.s3AccessKey,
      secretKey: config.s3SecretKey,
      now: _clock(),
    );
    final req = http.Request(method, target.uri);
    req.headers.addAll(signed);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json; charset=utf-8';
      req.bodyBytes = payload;
    }
    try {
      final streamed = await _client.send(req).timeout(_cloudTimeout);
      return await http.Response.fromStream(streamed).timeout(_cloudTimeout);
    } on TimeoutException {
      throw CloudException('连接 S3 超时：请检查网络或 Endpoint');
    } on CloudException {
      rethrow;
    } catch (e) {
      throw CloudException('无法连接 S3 服务：请检查 Endpoint 与网络（$e）');
    }
  }

  static String? _xmlTag(String body, String tag) {
    final m = RegExp('<$tag>([^<]*)</$tag>').firstMatch(body);
    return m?.group(1);
  }

  CloudException _errorFrom(http.Response res) {
    final code = _xmlTag(res.body, 'Code') ?? '';
    final msg = _xmlTag(res.body, 'Message') ?? '';
    final status = res.statusCode;
    if (code == 'InvalidAccessKeyId' ||
        code == 'SignatureDoesNotMatch' ||
        code == 'AccessDenied' ||
        code == 'Forbidden' ||
        status == 401 ||
        status == 403) {
      final extra = msg.isNotEmpty ? '（$code：$msg）' : (code.isNotEmpty ? '（$code）' : '');
      return CloudException(
          'S3 认证失败或无权限：请检查 Access Key / Secret Key / Region / Bucket$extra');
    }
    if (code == 'NoSuchBucket') {
      return CloudException('S3 Bucket 不存在：请先创建 Bucket，或检查 Bucket / Endpoint / Region');
    }
    if (code == 'AuthorizationHeaderMalformed' || code == 'PermanentRedirect') {
      return CloudException('S3 Region 或 Endpoint 不匹配${msg.isNotEmpty ? '：$msg' : ''}');
    }
    final detail = code.isNotEmpty ? '（$code${msg.isNotEmpty ? '：$msg' : ''}）' : '';
    if (status == 409) {
      return CloudException(
          'S3 请求失败（HTTP 409）：存储端拒绝执行$detail，请检查 Bucket、对象路径与写入权限');
    }
    return CloudException('S3 请求失败（HTTP $status）$detail');
  }

  @override
  Future<CloudRemoteFile?> fetch() async {
    final target = _buildTarget();
    final res = await _send('GET', target);
    if (res.statusCode == 200) {
      return CloudRemoteFile(
        utf8.decode(res.bodyBytes, allowMalformed: true),
        etag: res.headers['etag'],
      );
    }
    if (res.statusCode == 404) {
      final code = _xmlTag(res.body, 'Code') ?? '';
      if (code == 'NoSuchBucket') throw _errorFrom(res);
      // 对象还没上传过：不算错误
      if (code.isEmpty || code == 'NoSuchKey') return null;
    }
    throw _errorFrom(res);
  }

  @override
  Future<void> save(String body, {String? ifMatch}) async {
    final target = _buildTarget();
    final res = await _send('PUT', target, body: body);
    if (res.statusCode == 200 || res.statusCode == 201 || res.statusCode == 204) {
      return;
    }
    throw _errorFrom(res);
  }

  @override
  Future<String> testConnection() async {
    final remote = await fetch();
    return remote == null
        ? '连接成功（云端还没有备份，首次同步会上传本机数据）'
        : '连接成功（云端已有备份，同步时会合并双方数据）';
  }
}
