// 选本机文件：原生实现（安卓/iOS）。
//
// 走自建通道而不是引第三方插件（file_picker 之类的）：
//   · 少一个依赖 = 少一套要跟着 Flutter 版本升级的原生工程；
//   · 我们只需要「选一个文件 + 把字节拿回来」，原生侧三十行就够；
//   · 与语音包导入（`xxmz/voicepack`）同一套 SAF 写法，行为一致，好维护。
import 'dart:io';

import 'package:flutter/services.dart';

import 'import_pick_types.dart';

const MethodChannel _channel = MethodChannel('xxmz/import');

/// 桌面板（Windows/macOS/Linux）没接这个通道，按钮直接置灰，别让用户点了才报错。
bool get canPickDocument => Platform.isAndroid || Platform.isIOS;

Future<PickedDocument?> pickDocument() async {
  try {
    final res = await _channel.invokeMethod<Object?>(
      'pickDocument',
      {'maxBytes': kImportMaxBytes},
    );
    if (res == null) return null; // 用户取消
    if (res is! Map) {
      throw ImportPickException('没读到文件内容，请重试。');
    }
    final raw = res['bytes'];
    final bytes = raw is Uint8List
        ? raw
        : raw is List<int>
            ? Uint8List.fromList(raw)
            : null;
    if (bytes == null || bytes.isEmpty) {
      throw ImportPickException('这个文件是空的，换一个再试。');
    }
    if (bytes.length > kImportMaxBytes) {
      throw ImportPickException(
          '文件太大了（${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB），先拆分再导入。');
    }
    final name = (res['name'] ?? '').toString().trim();
    return PickedDocument(name: name.isEmpty ? '导入的书' : name, bytes: bytes);
  } on MissingPluginException {
    throw ImportPickException('这个版本没有接入文件选择器，请用网页版或升级到最新版。');
  } on PlatformException catch (e) {
    final msg = (e.message ?? '').trim();
    if (msg.isEmpty) throw ImportPickException('选文件时出错了（${e.code}），再试一次。');
    throw ImportPickException(msg);
  }
}
