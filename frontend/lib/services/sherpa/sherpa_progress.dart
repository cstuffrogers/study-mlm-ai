// 下载进度与错误类型——纯 Dart（不 import dart:io），因为设置页/Web 端也要拿到它。
import 'package:flutter/foundation.dart';

/// 下载进度（不可变，给 UI 直接读）。
@immutable
class SherpaProgress {
  const SherpaProgress({
    required this.packId,
    required this.received,
    required this.total,
    this.fileName = '',
    this.done = false,
  });

  final String packId;
  final int received;
  final int total;
  final String fileName;
  final bool done;

  double get fraction => total <= 0 ? 0 : (received / total).clamp(0.0, 1.0);

  String get receivedLabel => mb(received);
  String get totalLabel => mb(total);

  /// 字节 → 人话（「12.3 MB」）。
  static String mb(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// 下载失败的对外异常（消息已经是能直接显示的中文）。
class SherpaDownloadException implements Exception {
  const SherpaDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 导入失败（从网盘/浏览器下好的 zip 装进来）的对外异常，消息同样是中文人话。
///
/// 与下载分开一个类型，是因为页面对两者的提示不一样：下载失败要提示「可续传」、
/// 导入失败要提示「zip 里缺什么/大小不对，重新下一次」。
class SherpaImportException implements Exception {
  const SherpaImportException(this.message);
  final String message;
  @override
  String toString() => message;
}
