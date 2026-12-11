// 导入「已经在网盘/浏览器下载好的语音包 zip」。
//
// 为什么有这条路（用户口径）：
//   App 内直接下载 60~125 MB 的模型，在国内受镜像站速度、丢包、断点影响；
//   而手机浏览器/网盘客户端下载支持多线程与断点，用户也更习惯「先存到网盘，
//   要用时再下」。所以额外给一条：网盘下好 zip → 回 App 里选它 → 装上。
//
// 与 App 内下载的分工：
//   · 两者装完后完全一样（同样落到 <sherpa>/<packId>/、同样按字节数校验）；
//   · 导入不联网、不需要网盘账号、不受蓝奏云 100 MB 单文件上限影响（这点很关键：
//     118/119 MB 的三个包放不进蓝奏云免费账户，只能走「用户自己从夸克/浏览器下」）。
//
// 这里只做「解压目录 → 认型号 → 核对大小 → 搬进安装目录」，
// 选文件与解压本身在原生侧（见 sherpa_import_channel.dart + MainActivity.kt），
// 因为 Dart 里整包 decode 一个 120 MB 的 zip 会瞬间吃掉几百 MB 内存。
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'sherpa_packs.dart';
import 'sherpa_store.dart';

/// 递归扫出解压目录里的所有文件，按**文件名**建索引。
///
/// 为什么按 basename 而不是相对路径：用户在网盘里下到的是一个文件夹，
/// zip 里常见 `<仓库名>/<仓库名>.onnx` 这种多套一层目录的结构；
/// 4 个型号的主模型文件名互不相同（theresa.onnx / eula.onnx / model.int8.onnx /
/// vits-zh-hf-fanchen-C.onnx），按文件名认型号既够用又不挑 zip 结构。
Map<String, File> indexStagedFiles(Directory staging) {
  final out = <String, File>{};
  if (!staging.existsSync()) return out;
  for (final e in staging.listSync(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final name = e.uri.pathSegments.last;
    if (name.isEmpty) continue;
    // 同名的多个文件：留体积大的那个（真正的模型是最大的那个，另一个多是占位/说明）
    final old = out[name];
    if (old == null || e.lengthSync() > old.lengthSync()) out[name] = e;
  }
  return out;
}

/// 从解压目录认出是哪个型号；认不出就抛 [SherpaImportException]（消息可直接显示）。
SherpaPack detectStagedPack(Directory staging) {
  final files = indexStagedFiles(staging);
  if (files.isEmpty) {
    throw const SherpaImportException('这个 zip 解压出来是空的，可能没下完整。');
  }
  for (final p in SherpaPacks.all) {
    if (files.containsKey(p.modelFile)) return p;
  }
  final wanted = SherpaPacks.all.map((p) => p.modelFile).join(' / ');
  throw SherpaImportException(
    '这个 zip 里没找到认识的模型文件（需要其中之一：$wanted）。'
    '请确认下的是语音包压缩包，而不是 App 安装包。',
  );
}

/// 核对解压出来的文件：缺哪个、哪个大小不对，一次都说清楚。
///
/// 大小必须对得上（登记表里的字节数来自官方仓库 HEAD 的 Content-Length）：
/// 网盘/浏览器断线时经常留下「差几 MB」的半个 onnx，装上去不会报错，
/// 但合成时会直接崩或静默不出声 —— 这种问题在用户手机上极难排查。
Future<void> verifyStagedPack(Directory staging, SherpaPack pack) async {
  final files = indexStagedFiles(staging);
  final missing = <String>[];
  final mismatched = <String>[];
  for (final f in pack.files) {
    final file = files[f.name];
    if (file == null) {
      missing.add(f.name);
      continue;
    }
    final len = await file.length();
    if (len != f.bytes) {
      mismatched.add('「${f.name}」应为 ${SherpaProgress.mb(f.bytes)}，'
          '实际 ${SherpaProgress.mb(len)}');
    }
  }
  if (missing.isEmpty && mismatched.isEmpty) return;
  final parts = <String>[];
  if (missing.isNotEmpty) {
    parts.add('缺少 ${missing.take(3).join('、')}'
        '${missing.length > 3 ? ' 等 ${missing.length} 个文件' : ''}');
  }
  if (mismatched.isNotEmpty) {
    parts.add('大小不对：${mismatched.take(3).join('；')}'
        '${mismatched.length > 3 ? ' 等' : ''}');
  }
  throw SherpaImportException(
    '这个 zip 跟「${pack.name}」对不上：${parts.join('；')}。'
    '多半是没下完整，重新下一次再导入。',
  );
}

/// 把解压出来的文件搬进安装目录（覆盖旧的、清掉旧的 .part）。
///
/// 用 rename（同一卷上是瞬完成）；跨卷（个别机型 cache 与外置目录分开）时
/// rename 会抛异常，退化成「复制 + 删源」。
Future<void> installStagedPack(
  Directory staging,
  SherpaPack pack, {
  SherpaStore? store,
}) async {
  final s = store ?? SherpaStore.instance;
  final files = indexStagedFiles(staging);
  final dir = await s.packDir(pack);
  if (!await dir.exists()) await dir.create(recursive: true);
  final sep = Platform.pathSeparator;
  for (final f in pack.files) {
    final src = files[f.name];
    if (src == null) {
      // verifyStagedPack 已经拦过，这里只是兜底，避免写出半个包
      throw SherpaImportException('解压结果里少了「${f.name}」，导入中止。');
    }
    final dst = File('${dir.path}$sep${f.name}');
    // 旧文件（含上次下载留下的半截 .part）留着没用，先删
    for (final stale in <File>[
      dst,
      File('${dir.path}$sep${f.name}.part'),
    ]) {
      try {
        if (await stale.exists()) await stale.delete();
      } catch (e) {
        debugPrint('清旧文件失败：$e');
      }
    }
    try {
      await src.rename(dst.path);
    } on FileSystemException {
      await src.copy(dst.path);
      try {
        await src.delete();
      } catch (_) {}
    }
  }
  // 装完把暂存目录清空（失败时由调用方在 finally 里清）
  try {
    if (await staging.exists()) await staging.delete(recursive: true);
  } catch (e) {
    debugPrint('清导入暂存失败：$e');
  }
}

/// 语音包 zip 的推荐文件名（给用户在网盘里对照，也用于发版时命名）。
String suggestedZipName(SherpaPack pack) => 'xxmz-voicepack-${pack.id}.zip';
