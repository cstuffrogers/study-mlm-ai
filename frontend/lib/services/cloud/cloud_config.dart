// 自动云备份配置（本机保存，凭证不进备份文件）。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/local_store_keys.dart';

enum CloudProvider { webdav, s3 }

class CloudBackupConfig {
  const CloudBackupConfig({
    this.enabled = false,
    this.provider = CloudProvider.webdav,
    this.autoSync = true,
    this.includeApiKey = false,
    this.webdavUrl = 'https://dav.jianguoyun.com/dav/',
    this.webdavUser = '',
    this.webdavPassword = '',
    this.webdavPath = 'xxmz/backup.json',
    this.s3Endpoint = '',
    this.s3Region = 'us-east-1',
    this.s3Bucket = '',
    this.s3AccessKey = '',
    this.s3SecretKey = '',
    this.s3Key = 'xxmz/backup.json',
    this.s3PathStyle = true,
  });

  /// 用户是否启用了云备份（总开关）。
  final bool enabled;

  /// 存储类型：WebDAV（含坚果云/通用 WebDAV）或 S3 兼容对象存储。
  final CloudProvider provider;

  /// 自动同步（启动/数据变化/定时）。关掉后只能手动点「立即同步」。
  final bool autoSync;

  /// 云备份里是否包含大模型 API Key（默认不带：云端文件是明文）。
  final bool includeApiKey;

  // —— WebDAV（坚果云 / Nextcloud / 通用）——
  final String webdavUrl;
  final String webdavUser;
  final String webdavPassword;
  final String webdavPath;

  // —— S3 兼容 ——
  final String s3Endpoint;
  final String s3Region;
  final String s3Bucket;
  final String s3AccessKey;
  final String s3SecretKey;
  final String s3Key;
  final bool s3PathStyle;

  static const String jianguoyunUrl = 'https://dav.jianguoyun.com/dav/';

  bool get isWebdav => provider == CloudProvider.webdav;
  bool get isS3 => provider == CloudProvider.s3;

  /// 必填项是否齐全；返回给用户看的中文提示，null = 配置完整。
  String? validate() {
    if (isWebdav) {
      if (webdavUrl.trim().isEmpty) return '请填写 WebDAV 服务器地址';
      final u = Uri.tryParse(webdavUrl.trim());
      if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) {
        return 'WebDAV 服务器地址需以 http:// 或 https:// 开头';
      }
      if (webdavUser.trim().isEmpty) return '请填写 WebDAV 账号';
      if (webdavPassword.isEmpty) return '请填写 WebDAV 应用密码';
      if (webdavPath.trim().isEmpty) return '请填写备份文件路径';
      return null;
    }
    if (s3Endpoint.trim().isEmpty) return '请填写 S3 Endpoint';
    final u = Uri.tryParse(s3Endpoint.trim());
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) {
      return 'S3 Endpoint 需以 http:// 或 https:// 开头';
    }
    if (s3Region.trim().isEmpty) return '请填写 S3 Region';
    if (s3Bucket.trim().isEmpty) return '请填写 Bucket 名称';
    if (s3AccessKey.trim().isEmpty) return '请填写 Access Key';
    if (s3SecretKey.isEmpty) return '请填写 Secret Key';
    if (s3Key.trim().isEmpty) return '请填写对象路径';
    return null;
  }

  bool get usable => enabled && validate() == null;

  CloudBackupConfig copyWith({
    bool? enabled,
    CloudProvider? provider,
    bool? autoSync,
    bool? includeApiKey,
    String? webdavUrl,
    String? webdavUser,
    String? webdavPassword,
    String? webdavPath,
    String? s3Endpoint,
    String? s3Region,
    String? s3Bucket,
    String? s3AccessKey,
    String? s3SecretKey,
    String? s3Key,
    bool? s3PathStyle,
  }) =>
      CloudBackupConfig(
        enabled: enabled ?? this.enabled,
        provider: provider ?? this.provider,
        autoSync: autoSync ?? this.autoSync,
        includeApiKey: includeApiKey ?? this.includeApiKey,
        webdavUrl: webdavUrl ?? this.webdavUrl,
        webdavUser: webdavUser ?? this.webdavUser,
        webdavPassword: webdavPassword ?? this.webdavPassword,
        webdavPath: webdavPath ?? this.webdavPath,
        s3Endpoint: s3Endpoint ?? this.s3Endpoint,
        s3Region: s3Region ?? this.s3Region,
        s3Bucket: s3Bucket ?? this.s3Bucket,
        s3AccessKey: s3AccessKey ?? this.s3AccessKey,
        s3SecretKey: s3SecretKey ?? this.s3SecretKey,
        s3Key: s3Key ?? this.s3Key,
        s3PathStyle: s3PathStyle ?? this.s3PathStyle,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'provider': provider.name,
        'auto_sync': autoSync,
        'include_api_key': includeApiKey,
        'webdav_url': webdavUrl,
        'webdav_user': webdavUser,
        'webdav_password': webdavPassword,
        'webdav_path': webdavPath,
        's3_endpoint': s3Endpoint,
        's3_region': s3Region,
        's3_bucket': s3Bucket,
        's3_access_key': s3AccessKey,
        's3_secret_key': s3SecretKey,
        's3_key': s3Key,
        's3_path_style': s3PathStyle,
      };

  factory CloudBackupConfig.fromJson(Map<String, dynamic> j) {
    String str(String k, String fallback) {
      final v = j[k];
      return v is String ? v : fallback;
    }

    bool flag(String k, bool fallback) {
      final v = j[k];
      return v is bool ? v : fallback;
    }

    return CloudBackupConfig(
      enabled: flag('enabled', false),
      provider: '${j['provider']}' == 's3' ? CloudProvider.s3 : CloudProvider.webdav,
      autoSync: flag('auto_sync', true),
      includeApiKey: flag('include_api_key', false),
      webdavUrl: str('webdav_url', jianguoyunUrl),
      webdavUser: str('webdav_user', ''),
      webdavPassword: str('webdav_password', ''),
      webdavPath: str('webdav_path', 'xxmz/backup.json'),
      s3Endpoint: str('s3_endpoint', ''),
      s3Region: str('s3_region', 'us-east-1'),
      s3Bucket: str('s3_bucket', ''),
      s3AccessKey: str('s3_access_key', ''),
      s3SecretKey: str('s3_secret_key', ''),
      s3Key: str('s3_key', 'xxmz/backup.json'),
      s3PathStyle: flag('s3_path_style', true),
    );
  }
}

class CloudConfigStore {
  CloudConfigStore._();

  static Future<CloudBackupConfig> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(LocalStoreKeys.cloudConfig);
      if (raw == null || raw.trim().isEmpty) return const CloudBackupConfig();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return CloudBackupConfig.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {
      // 配置读坏按未配置处理，不影响启动
    }
    return const CloudBackupConfig();
  }

  static Future<void> save(CloudBackupConfig config) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(LocalStoreKeys.cloudConfig, jsonEncode(config.toJson()));
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(LocalStoreKeys.cloudConfig);
  }
}
