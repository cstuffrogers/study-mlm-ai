// 「选一个本机文件」的公共契约（平台无关）。
//
// 安卓/iOS 没有 Dart 层能直接调用的文件选择器，网页版则靠 <input type=file>：
// 两端实现完全不同，所以这里只放类型，具体实现在
// import_pick_io.dart（MethodChannel → 原生 SAF）与 import_pick_web.dart。
import 'dart:typed_data';

/// 用户选中的文件。
class PickedDocument {
  const PickedDocument({required this.name, required this.bytes});

  /// 显示名（一般就是文件名，含扩展名）。扩展名决定按哪种格式解析。
  final String name;

  /// 文件全部字节。解析在 Dart 里做，原生层只负责把字节捞上来。
  final Uint8List bytes;
}

/// 选文件失败 / 当前平台不支持（message 直接给用户看）。
class ImportPickException implements Exception {
  ImportPickException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 单份导入文件的大小上限（字节）。
///
/// 64 MB：正常电子书（含带图 EPUB、可复制文字的 PDF）远小于它；
/// 超过基本是扫描版 PDF 或整本图册——那种本书也抽不出文字，
/// 与其把内存撑爆，不如早点说明白。
const int kImportMaxBytes = 64 * 1024 * 1024;
