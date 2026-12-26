// 蓝奏云（国内下载通道）：查出文件夹里最新的 APK 是哪一版，并给出该文件的下载页地址。
//
// 为什么要这一层（应用内检查更新只走蓝奏云）：
//  · GitHub 在国内经常连不上 / 慢到超时，而蓝奏云是国内直连；
//  · 但蓝奏云**没有 API**，最后一跳到 CDN 还挂着阿里云 ESA 的 JS 反爬
//    （实测：`X-Tengine-Error: denied by http_custom` + 混淆 JS 算 acw_sc__v2），
//    App 内硬算那套随时会被站点改版打断，也不该把这种对抗逻辑塞进阅读器。
//
// 所以这里只做「不碰反爬」的两步（都实测可用、纯 HTTP + JSON）：
//  ① GET 分享页 → 抠出文件列表接口需要的参数（fid/uid/puid/t/k）；
//  ② POST 文件列表接口 → 干净的 JSON 文件列表（文件名 / 大小 / 文件 id）。
// 接口地址跟着页面里写的走，不写死：旧版是分享主机下的 `/filemoreajax.php`，
// 2026-12-26 起改成 `https://apifile2.woozooo.com/ajaxfolder.php?file=<fid>`。
// 拿到文件 id 后拼出 `https://<分享主机>/<文件id>`，交给系统浏览器去打开下载 ——
// 反爬由浏览器过，我们不出手。
//
// 口径（别越线）：
//  · 只读公开分享页，不登录、不采集用户信息；
//  · 拿不到就返回 null（调用方按无更新处理，绝不弹错误打扰阅读）；
//  · 版本号只从**文件名**里读（发版时命名固定 `xxmz-<版本>-android-universal.apk`），
//    不猜、不编造。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_meta.dart';
import 'app_update.dart';

/// 分享页里抠出来的请求参数（蓝奏的字段名就叫这些，不是我们起的）。
@immutable
class LanzouShareParams {
  const LanzouShareParams({
    required this.origin,
    required this.apiUrl,
    required this.fid,
    required this.uid,
    required this.puid,
    required this.t,
    required this.k,
  });

  /// 分享主机（如 `https://wwawm.lanzouv.com`），后面拼文件页地址要用。
  final String origin;

  /// 文件列表接口的完整地址（从分享页 HTML 里抠出来的，别写死）。
  ///
  /// 旧版页面写的是 `/filemoreajax.php?file=14338738`（相对分享主机），
  /// 新版写的是 `https://apifile2.woozooo.com/ajaxfolder.php?file=14338738`。
  final String apiUrl;
  final String fid;
  final String uid;
  final String puid;
  final String t;
  final String k;
}

// 注意：**不要伪装浏览器 UA**。实测（2026-12-10）带桌面 Chrome UA 请求分享页，
// 阿里云 ESA 会直接甩一个 4KB 的混淆 JS 页（算 acw_sc__v2），抠不到任何参数；
// 不带 UA 反而拿到正常的分享页 HTML。我们只要那几行参数，不做对抗。

/// 从分享页 HTML 里抠参数。抠不全返回 null（页面改版时走这条，别抛异常）。
LanzouShareParams? parseShareParams(String html, {String? origin}) {
  // 文件列表接口地址以页面里写的为准（旧版 filemoreajax / 新版 ajaxfolder）。
  final endpoint = RegExp(
    r"""url\s*:\s*['"]([^'"]*(?:filemoreajax|ajaxfolder)\.php\?file=(\d+)[^'"]*)['"]""",
  ).firstMatch(html);
  final uid = RegExp(r"'uid'\s*:\s*'(\d+)'").firstMatch(html);
  final puid = RegExp(r"'puid'\s*:\s*'([^']+)'").firstMatch(html);
  // 蓝奏把这两个变量名随机化（如 ibhahh / _hfmja），只能按值形状认
  final t = RegExp(r"var\s+\w+\s*=\s*'(\d{6,})'\s*;").firstMatch(html);
  final k = RegExp(r"var\s+\w+\s*=\s*'([0-9a-f]{32})'\s*;").firstMatch(html);
  if (endpoint == null || uid == null || puid == null || t == null || k == null) {
    return null;
  }
  final base = origin ?? Uri.parse(AppMeta.lanzouShareUrl).origin;
  final originStr = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final apiUrl = Uri.parse('$originStr/').resolve(endpoint.group(1)!).toString();
  return LanzouShareParams(
    origin: originStr,
    apiUrl: apiUrl,
    fid: endpoint.group(2)!,
    uid: uid.group(1)!,
    puid: puid.group(1)!,
    t: t.group(1)!,
    k: k.group(1)!,
  );
}

/// 从文件名读版本号：`xxmz-1.7.15-android-universal.apk` → `1.7.15`。
String? versionFromApkName(String name) {
  final m = RegExp(r'^xxmz-(\d+(?:\.\d+){1,3})(?:[-.]|$)', caseSensitive: false)
      .firstMatch(name.trim());
  return m?.group(1);
}

/// `80.8 M` / `512 K` / `1.2 G` → 字节数（拿不到返回 0，只用于显示大小）。
int sizeLabelToBytes(String label) {
  final m = RegExp(r'([\d.]+)\s*([KMGT])', caseSensitive: false)
      .firstMatch(label);
  if (m == null) return 0;
  final v = double.tryParse(m.group(1)!) ?? 0;
  final unit = m.group(2)!.toUpperCase();
  final mul = switch (unit) {
    'K' => 1024.0,
    'M' => 1024.0 * 1024,
    'G' => 1024.0 * 1024 * 1024,
    'T' => 1024.0 * 1024 * 1024 * 1024,
    _ => 1.0,
  };
  return (v * mul).round();
}

/// 这个文件名是不是「只含 64 位」的包（`xxmz-1.7.20-android-arm64-v8a.apk`）。
///
/// 为什么要有这个概念：通用包 107.7 MB，过了蓝奏云免费账户 100 MB 的上限传不上去，
/// 所以蓝奏云那份是只打 64 位的（约 67 MB）。32 位老机装它只会得到
/// `INSTALL_FAILED_NO_MATCHING_ABIS`，宁可当没查到、按无更新处理。
bool isArmOnlyApkName(String name) =>
    RegExp(r'-arm64', caseSensitive: false).hasMatch(name.trim());

/// 文件夹列表 JSON → 最新 APK 的 [ReleaseInfo]（没有 APK 返回 null）。
///
/// [origin] 用来拼文件页地址；[jsonText] 是文件列表接口的原样响应。
/// [deviceIs64Bit] 为 false 时跳过只含 64 位的包（见 [isArmOnlyApkName]）。
ReleaseInfo? pickLatestApk(
  String jsonText, {
  required String origin,
  bool deviceIs64Bit = true,
}) {
  final Map<String, dynamic> map;
  try {
    map = jsonDecode(jsonText) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
  // zt: 1=成功，2=空文件夹，3=密码错，6=其它提示
  if ('${map['zt']}' != '1') return null;
  final items = (map['text'] as List?) ?? const [];
  ReleaseInfo? best;
  var bestArmOnly = false;
  for (final raw in items) {
    if (raw is! Map) continue;
    final name = '${raw['name_all'] ?? raw['name'] ?? ''}';
    if (!name.toLowerCase().endsWith('.apk')) continue;
    final version = versionFromApkName(name);
    if (version == null) continue;
    final id = '${raw['id'] ?? ''}';
    if (id.isEmpty) continue;
    final armOnly = isArmOnlyApkName(name);
    if (armOnly && !deviceIs64Bit) continue;
    if (best != null) {
      // 同一版本同时有通用包和 64 位包时，通用包优先：谁装都能用。
      final same = !isNewerVersion(version, best.version) &&
          !isNewerVersion(best.version, version);
      final upgrade = isNewerVersion(version, best.version) ||
          (same && bestArmOnly && !armOnly);
      if (!upgrade) continue;
    }
    bestArmOnly = armOnly;
    best = ReleaseInfo(
      version: version,
      tagName: 'v$version',
      apkUrl: null,
      apkSize: sizeLabelToBytes('${raw['size'] ?? ''}'),
      notes: '',
      downloadPageUrl: '$origin/$id',
      sourceLabel: '蓝奏云',
    );
  }
  return best;
}

/// 查蓝奏云分享文件夹里最新的 APK。失败（网络 / 改版 / 无文件）一律 null。
Future<ReleaseInfo?> fetchLanzouRelease({
  http.Client? client,
  bool deviceIs64Bit = true,
}) async {
  final c = client ?? http.Client();
  try {
    final shareUrl = Uri.parse(AppMeta.lanzouShareUrl);
    // 默认不设 UA（见文件里关于阿里云 ESA 的说明），只声明接受的类型。
    // 抽两下：实测这台机器的出口偶尔被 WAF 甩一个空 400（连发几次会更明显），
    // 隔 5 秒再取一次就好，再多就是站点限流，不硬撞（查不到就按无更新处理）。
    http.Response? page;
    for (var i = 0; i < 2; i++) {
      final resp = await c
          .get(shareUrl, headers: {'Accept': 'text/html'})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        page = resp;
        break;
      }
      debugPrint('蓝奏分享页 HTTP ${resp.statusCode}（第 ${i + 1} 次）');
      if (i < 1) await Future<void>.delayed(const Duration(seconds: 5));
    }
    if (page == null) return null;
    final html = utf8.decode(page.bodyBytes, allowMalformed: true);
    final realOrigin = page.request?.url.host.isNotEmpty == true
        ? page.request!.url.origin
        : shareUrl.origin;
    final params = parseShareParams(html, origin: realOrigin);
    if (params == null) {
      debugPrint('蓝奏分享页结构变了（抠不到参数）');
      return null;
    }
    final api = Uri.parse(params.apiUrl);
    final resp = await c
        .post(api, headers: {
          'Referer': AppMeta.lanzouShareUrl,
          'Origin': params.origin,
          'X-Requested-With': 'XMLHttpRequest',
        }, body: {
          'lx': '2',
          'fid': params.fid,
          'uid': params.uid,
          'puid': params.puid,
          'pg': '1',
          'rep': '0',
          't': params.t,
          'k': params.k,
          'up': '1',
          'ls': '1',
          'pwd': AppMeta.lanzouSharePwd,
        })
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) {
      debugPrint('蓝奏文件列表 HTTP ${resp.statusCode}');
      return null;
    }
    return pickLatestApk(utf8.decode(resp.bodyBytes, allowMalformed: true),
        origin: params.origin, deviceIs64Bit: deviceIs64Bit);
  } catch (e) {
    debugPrint('查蓝奏云失败：$e');
    return null;
  } finally {
    if (client == null) c.close();
  }
}
