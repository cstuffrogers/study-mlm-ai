// 本地语音包的平台实现（dart:io）：接上 SherpaStore（下载/落盘）与 SherpaEngine（合成/播放）。
import 'dart:io';

import 'sherpa_engine.dart';
import 'sherpa_packs.dart';
import 'sherpa_store.dart';

class SherpaBackend {
  /// 只有安卓有原生库（sherpa_onnx_android_* 只带 Android 的 .so）。
  /// iOS/桌面即使跑 dart:io 也没有库，直接判不支持，别让用户看到能点却点不动。
  bool get supported => Platform.isAndroid;

  bool get engineLoaded => SherpaEngine.instance.loaded.value;

  Future<Set<String>> scanInstalled(List<SherpaPack> packs) async {
    if (!supported) return <String>{};
    final out = <String>{};
    for (final p in packs) {
      if (await SherpaStore.instance.isInstalled(p)) out.add(p.id);
    }
    return out;
  }

  Future<int> installedBytes() async {
    if (!supported) return 0;
    try {
      return await SherpaStore.instance.installedBytes();
    } catch (_) {
      return 0;
    }
  }

  Future<void> download(
    SherpaPack pack, {
    required void Function(SherpaProgress) onProgress,
  }) async {
    if (!supported) {
      throw const SherpaDownloadException('本机（非安卓）不支持离线语音包');
    }
    await SherpaStore.instance.download(pack, onProgress: onProgress);
  }

  void cancelDownload() => SherpaStore.instance.cancel();

  Future<void> removePack(SherpaPack pack) async {
    if (!supported) return;
    await SherpaStore.instance.remove(pack);
  }

  /// 合成并播放（后台 isolate 合成 → 原生 MediaPlayer 播放 → 播完回调 onDone）。
  Future<void> speakText({
    required SherpaPack pack,
    required String text,
    required int sid,
    required double speed,
    required String taskId,
    void Function()? onDone,
    void Function(String)? onError,
  }) async {
    if (!supported) {
      onError?.call('本机不支持离线语音包');
      return;
    }
    final dir = await SherpaStore.instance.packDir(pack);
    final sep = Platform.pathSeparator;
    String p(String name) => '${dir.path}$sep$name';
    final spec = SherpaLoadSpec(
      key: '${pack.id}:${dir.path}',
      model: p(pack.modelFile),
      lexicon: p(pack.lexicon),
      tokens: p(pack.tokens),
      ruleFsts: '${p('date.fst')},${p('number.fst')}',
      threads: _threadCount(),
    );
    try {
      await SherpaEngine.instance.load(spec);
    } catch (e) {
      onError?.call('语音包载入失败：$e');
      return;
    }
    Directory wavDir;
    try {
      wavDir = await SherpaStore.instance.tmpDir();
    } catch (e) {
      onError?.call('临时目录不可用：$e');
      return;
    }
    SherpaEngine.instance.speak(
      taskId: taskId,
      text: text,
      wavDir: wavDir,
      sid: sid.clamp(0, pack.speakers - 1),
      speed: speed,
      onDone: onDone,
      onError: onError,
    );
  }

  void stopSpeaking() => SherpaEngine.instance.stop();

  void unload() => SherpaEngine.instance.unload();

  Future<void> cleanTemp() => SherpaStore.instance.cleanTmp();

  /// 合成线程数：留一个核给 UI，最多 4 个（再多收益很小、发热明显）。
  int _threadCount() {
    final cores = Platform.numberOfProcessors;
    if (cores <= 2) return 1;
    return cores - 1 > 4 ? 4 : cores - 1;
  }
}
