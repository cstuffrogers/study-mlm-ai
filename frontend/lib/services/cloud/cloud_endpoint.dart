// 云端服务内置地址（D317）。
//
// 为什么单独成文件：
//   · 自动上报与云端对话分析都只使用内置地址，界面不展示、也不允许用户手填；
//   · 部署 uniCloud 云函数并开启 URL 化后，把真实域名填到 `builtinBaseUrl`
//     （不带 /api，客户端自己拼 /api/...；也可打包时用
//     --dart-define=XXMZ_CLOUD_BASE_URL=... 覆盖，便于本地联调）；
//   · 地址非法或缺失时不联网，本地功能照常可用。
class CloudEndpoint {
  CloudEndpoint._();

  static const String builtinBaseUrl = String.fromEnvironment(
    'XXMZ_CLOUD_BASE_URL',
    defaultValue: 'https://env-00jy780njub5.dev-hz.cloudbasefunction.cn',
  );

  static Uri? get builtinBaseUri => _parse(builtinBaseUrl);

  /// 解析内置云端服务地址；不接受用户手填，避免被界面配置覆盖。
  static Uri? resolve() => builtinBaseUri;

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
