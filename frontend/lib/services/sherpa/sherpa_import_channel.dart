// 选文件 + 解压的原生通道（仅安卓，dart:io 侧才会 import 本文件）。
//
// 为什么让 Kotlin 干这两件事：
//   · 选文件只能用系统 SAF（Intent.ACTION_OPEN_DOCUMENT），Dart 侧没有免权限的路径；
//   · 解压一个 120 MB 的 zip，纯 Dart 要整包读进内存（几百 MB 峰值，低端机会被杀）；
//     Kotlin 用 ZipInputStream 流式解，内存只占几 MB。
//
// 通道：xxmz/voicepack
//   pickZip({outDir: String}) -> {dir: String, entries: int} | null（用户取消）
//     异常：code=not_zip / no_space / io / bad_out，message 是能直接显示的中文。
import 'dart:io';

import 'package:flutter/services.dart';

import 'sherpa_progress.dart';

/// 单独抽成常量，方便门禁核对通道名与 Kotlin 侧一致（写错不报编译错误，只会静默失效）。
const MethodChannel kVoicePackChannel = MethodChannel('xxmz/voicepack');

/// 一个包解压到多大就不再解（防 zip 炸弹 / 防解压到一半把手机塞满）。
/// 最大型号实测 121.9 MB，留一倍余量。
const int kImportMaxUnzippedBytes = 320 * 1024 * 1024;

class VoicePackPicker {
  const VoicePackPicker();

  /// 拉起系统文件选择器选中一个语音包 zip，并流式解压到 [outDir]。
  ///
  /// 返回 null 表示用户取消了（不是错误，界面不该报红）。
  Future<Directory?> pickAndUnzip(Directory outDir) async {
    final Map<Object?, Object?>? res;
    try {
      res = await kVoicePackChannel.invokeMethod<Map<Object?, Object?>>(
        'pickZip',
        <String, Object?>{
          'outDir': outDir.path,
          'maxBytes': kImportMaxUnzippedBytes,
        },
      );
    } on PlatformException catch (e) {
      throw SherpaImportException(
        (e.message?.trim().isNotEmpty ?? false) ? e.message!.trim() : '解压失败（${e.code}）',
      );
    } on MissingPluginException {
      throw const SherpaImportException('这台设备不支持从文件导入（缺少系统通道）。');
    }
    if (res == null) return null;
    final path = (res['dir'] as String?) ?? '';
    if (path.isEmpty) return null;
    return Directory(path);
  }
}
