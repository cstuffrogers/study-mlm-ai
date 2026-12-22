// Web 端的「本地语音包」后端：这里一律不支持。
//
// 为什么 Web 不做：sherpa-onnx 的 Web 版要额外加载 10+ MB 的 wasm，且浏览器端
// 已经有系统 speechSynthesis / 后端神经语音可用；页面只需如实说明「本端不支持」。
import 'sherpa_packs.dart';
import 'sherpa_progress.dart';

class SherpaBackend {
  /// Web 端永远不支持本地语音包。
  bool get supported => false;

  /// 引擎（模型）是否已载入内存。
  bool get engineLoaded => false;

  Future<Set<String>> scanInstalled(List<SherpaPack> packs) async => <String>{};

  Future<int> installedBytes() async => 0;

  Future<void> download(
    SherpaPack pack, {
    required void Function(SherpaProgress) onProgress,
  }) async {
    throw const SherpaDownloadException('浏览器版不支持下载本地语音包');
  }

  void cancelDownload() {}

  /// 从文件导入语音包——浏览器版没有本地安装目录，只能如实拒绝。
  Future<SherpaPack?> importPack({
    void Function(String status)? onStatus,
  }) async {
    throw const SherpaImportException('浏览器版不支持导入本地语音包，请用手机端');
  }

  Future<void> removePack(SherpaPack pack) async {}

  Future<void> speakText({
    required SherpaPack pack,
    required String text,
    required int sid,
    required double speed,
    required String taskId,
    void Function()? onDone,
    void Function(String)? onError,
  }) async {
    onError?.call('浏览器版不支持离线语音包，请用手机端');
  }

  void stopSpeaking() {}

  void pauseSpeaking() {}

  void resumeSpeaking() {}

  void unload() {}

  Future<void> cleanTemp() async {}
}
