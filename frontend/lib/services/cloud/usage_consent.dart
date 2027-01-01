// 学习使用情况自动上传的同意状态（D317）。
//
// 为什么放 SharedPreferences 而不是 LocalDb.extras：
//   · 同意是「隐私授权」，不是学习数据：清空本机学习数据不应该让授权状态丢失，
//     也不应该被备份/恢复带到另一台设备上；
//   · 启动时要在 LocalDb 之前就能读到（参照 services/changelog_seen.dart 的做法）；
//   · 版本号变化时旧同意失效，客户端必须重新征得同意。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/local_store_keys.dart';

class UsageConsent {
  /// 是否有过明确的同意/拒绝决定（含当前版本号）。
  final bool decided;

  /// 是否同意自动上传。
  final bool granted;

  /// 同意文案版本：文案或上报范围变化时 +1，旧同意自动失效。
  final int version;

  final String decidedAt;

  const UsageConsent({
    this.decided = false,
    this.granted = false,
    this.version = 0,
    this.decidedAt = '',
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'granted': granted,
        'decided_at': decidedAt,
      };
}

class UsageConsentStore {
  UsageConsentStore._();

  static const int currentVersion = 1;
  static const String _key = LocalStoreKeys.usageConsent;

  static Future<UsageConsent> read() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_key);
      if (raw == null || raw.isEmpty) return const UsageConsent();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const UsageConsent();
      final version = (decoded['version'] as num?)?.toInt() ?? 0;
      if (version != currentVersion) return const UsageConsent();
      return UsageConsent(
        decided: true,
        granted: decoded['granted'] == true,
        version: version,
        decidedAt: '${decoded['decided_at'] ?? ''}',
      );
    } catch (_) {
      return const UsageConsent();
    }
  }

  static Future<UsageConsent> save({required bool granted}) async {
    final sp = await SharedPreferences.getInstance();
    final consent = UsageConsent(
      decided: true,
      granted: granted,
      version: currentVersion,
      decidedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await sp.setString(_key, jsonEncode(consent.toJson()));
    return consent;
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
  }
}
