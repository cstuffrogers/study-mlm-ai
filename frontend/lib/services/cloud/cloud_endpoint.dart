// 云端服务内置地址（D317）。
//
// 为什么单独成文件：
//   · 自动上报不能再让用户手填地址，App 必须自带一个默认入口；
//   · 部署 uniCloud 云函数并开启 URL 化后，把真实地址填到
//     `builtinBaseUrl`（或打包时用 --dart-define=XXMZ_CLOUD_BASE_URL=...）；
//   · 留空时自动上报不会联网，但「云端对话分析」里手填的地址仍可作为兜底，
//     方便本地联调/自部署。
class CloudEndpoint {
  CloudEndpoint._();

  static const String builtinBaseUrl = String.fromEnvironment(
    'XXMZ_CLOUD_BASE_URL',
    defaultValue: '',
  );

  static Uri? get builtinBaseUri => _parse(builtinBaseUrl);

  /// 解析具体上传地址：优先内置地址，其次用户手填的云端分析地址。
  static Uri? resolve([String manualBaseUrl = '']) {
    return builtinBaseUri ?? _parse(manualBaseUrl);
  }

  static Uri? _parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    return uri;
  }
}
