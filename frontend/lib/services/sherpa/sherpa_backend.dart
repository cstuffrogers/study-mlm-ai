// 本地语音包的**平台层**开关：
//   · 安卓/iOS/桌面（dart:io）→ sherpa_backend_io.dart（真下载、真合成）
//   · Web（无 dart:io）      → sherpa_backend_stub.dart（全部不支持，页面只显示说明）
// 上层（sherpa_voice.dart / 设置页）不需要写任何平台判断。
export 'sherpa_backend_stub.dart' if (dart.library.io) 'sherpa_backend_io.dart';
