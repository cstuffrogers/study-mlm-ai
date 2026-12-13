// 选本机文件：网页版实现（<input type=file> + Blob.arrayBuffer()）。
//
// 注意两点：
//   · 隐藏的 input 必须真的挂进 DOM，否则 iOS Safari 不会弹选择框；
//   · 用户点「取消」时 change 不触发，只有 cancel 事件 —— 两条路都要兜住，
//     否则「取消」会变成一个永远转圈的死请求。
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'import_pick_types.dart';

/// 浏览器里一定能弹（网页版就是这个入口）。
bool get canPickDocument => true;

/// 可以选的扩展名，和 BookExtract.supportedExtensions 对齐。
const String _accept =
    '.txt,.text,.html,.htm,.epub,.docx,.pdf,.mobi,text/plain,text/html,application/pdf';

Future<PickedDocument?> pickDocument() async {
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.accept = _accept;
  input.multiple = false;
  input.style.display = 'none';

  final completer = Completer<web.File?>();
  void finish(web.File? f) {
    if (!completer.isCompleted) completer.complete(f);
  }

  input.onchange = ((web.Event _) {
    final list = input.files;
    if (list == null || list.length == 0) {
      finish(null);
      return;
    }
    finish(list.item(0));
  }).toJS;

  // 现代浏览器在用户取消时会发 cancel；没有这个事件的老浏览器靠 change 兜底
  input.addEventListener(
    'cancel',
    ((web.Event _) => finish(null)).toJS,
  );

  // 挂进 DOM 再点：iOS Safari 上脱离文档的 input 不弹框
  web.document.body?.append(input);
  try {
    input.click();
  } catch (_) {
    input.remove();
    throw ImportPickException('浏览器不允许直接打开文件选择器，请再点一次「导入」。');
  }

  final file = await completer.future;
  input.remove();
  if (file == null) return null;

  final size = file.size;
  if (size > kImportMaxBytes) {
    throw ImportPickException(
        '文件太大了（${(size / 1024 / 1024).toStringAsFixed(1)} MB），先拆分再导入。');
  }
  final Uint8List bytes;
  try {
    final buffer = await file.arrayBuffer().toDart;
    bytes = buffer.toDart.asUint8List();
  } catch (e) {
    throw ImportPickException('读文件失败了：$e');
  }
  if (bytes.isEmpty) {
    throw ImportPickException('这个文件是空的，换一个再试。');
  }
  final name = file.name.trim();
  return PickedDocument(name: name.isEmpty ? '导入的书' : name, bytes: bytes);
}
