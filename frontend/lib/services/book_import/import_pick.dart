// 选本机文件：入口（按平台选实现）。
//
// 三份实现：
//   · import_pick_io.dart ：安卓/iOS —— MethodChannel('xxmz/import') 调原生 SAF；
//   · import_pick_web.dart：网页版 —— <input type=file> + Blob.arrayBuffer()；
//   · import_pick_stub.dart：都没有的场合（纯 VM 单测）—— 明确报「不支持」。
import 'import_pick_stub.dart'
    if (dart.library.io) 'import_pick_io.dart'
    if (dart.library.html) 'import_pick_web.dart' as impl;
import 'import_pick_types.dart';

export 'import_pick_types.dart';

/// 当前平台能不能弹系统文件选择器（决定界面上「导入」按钮是否可用）。
bool get canPickDocument => impl.canPickDocument;

/// 弹系统的文件选择器。用户取消返回 null（不报错）。
///
/// 失败抛 [ImportPickException]（message 给用户看）。
Future<PickedDocument?> pickDocument() => impl.pickDocument();
