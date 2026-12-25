// 云端备份用的内容摘要：只比较「数据本身」，不比较导出时间等易变字段。
//
// 为什么需要它：
//   · 自动云备份每次同步都要判断「本机与云端是否真的有差异」——不比较的话
//     每轮都会上传一次（坚果云 WebDAV 有上传流量限制，也浪费电）；
//   · 3-way 合并原文标注（笔记/书签/划线）时需要知道「这一侧自上次同步后
//     有没有改过」，存的是摘要而不是整份数据，体积小。
import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 规范化 JSON：对象键按字典序排列，数组保持顺序，编码结果唯一。
String canonicalJson(Object? value) {
  Object? norm(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((e) => '$e').toList()..sort();
      return {for (final k in keys) k: norm(v[k])};
    }
    if (v is List) return [for (final e in v) norm(e)];
    return v;
  }

  return jsonEncode(norm(value));
}

/// 任意 JSON 值的 sha256 摘要（十六进制）。
String digestJson(Object? value) =>
    sha256.convert(utf8.encode(canonicalJson(value))).toString();

/// 对 SharedPreferences 里存的单值求摘要。
///
/// `reader_*` 的标注值是 JSON 字符串：解析后按规范化 JSON 求摘要，
/// 这样字段顺序变化不会被误判成「数据变了」，也顺带兼容字符串/整型差异。
String digestStoredValue(Object? raw) {
  if (raw == null) return 'null';
  if (raw is String) {
    try {
      final decoded = jsonDecode(raw);
      return digestJson(decoded);
    } catch (_) {
      // 普通字符串（字号/旧数据等）
    }
  }
  return digestJson(raw);
}

/// 整份备份的摘要：去掉导出时间与设备/版本元信息后比较，其余全部参与。
///
/// 不计入摘要的顶层字段：
///   · exported_at —— 每次导出都变，比较它等于永远不同；
///   · client_version —— 两台设备版本不同不应互相反复覆盖；
///   · user_id / route_id —— 顶层元信息（route_id 真值在 docs.settings 里）。
String backupFingerprintFromRaw(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is Map) {
    final copy = Map<String, dynamic>.from(decoded);
    copy.remove('exported_at');
    copy.remove('client_version');
    copy.remove('user_id');
    copy.remove('route_id');
    return digestJson(copy);
  }
  return digestJson(decoded);
}
