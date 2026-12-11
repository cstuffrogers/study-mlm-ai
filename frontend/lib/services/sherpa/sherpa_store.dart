// 本地语音包的**落盘与下载**（Android 专用，仅 dart:io）。
//
// 目录约定：
//   <应用私有目录>/sherpa/<packId>/<模型文件>       —— 装好的包（可以整目录删）
//   <应用私有目录>/sherpa/<packId>/`<文件>.part`      —— 下到一半的文件（续传用）
//   <应用私有目录>/sherpa/tmp/                      —— 合成出来的 wav（播完可清）
//
// 为什么要自己写下载器（不用 http 包）：
//   · 一个包 60~125 MB，必须边下边报进度、能中断、能续传，http 包要自己拼流；
//   · 国内直连 huggingface.co 经常抽风，需要 hf-mirror.com 兜底；
//   · 下完要按字节数核对，避免拿到半个 onnx（半截 onnx 会让引擎直接崩 / 静默不出声）。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'sherpa_packs.dart';
import 'sherpa_progress.dart';

// 进度类型与异常定义在 sherpa_progress.dart（纯 Dart，设置页/Web 端也用）。
export 'sherpa_progress.dart';

/// 下载源，按顺序尝试；命中一次的域名会被记住，后面的文件优先用它。
///
/// 镜像放第一位：国内直连 huggingface.co 基本超时，放前面每次开 App 的第一
/// 个文件都要白等 20 秒连接超时（用户看到的就是「一直 0%」）。
/// 镜像挂了也能自动回退到官方站。
const List<String> kSherpaSources = <String>[
  'https://hf-mirror.com',
  'https://huggingface.co',
];

/// 一个包在磁盘上的管理。
class SherpaStore {
  SherpaStore._();

  static final SherpaStore instance = SherpaStore._();

  Directory? _root;
  String _preferredSource = kSherpaSources.first;

  /// 仅供测试：把根目录指到一个临时目录（宿主机上跑不走 path_provider）。
  @visibleForTesting
  void debugSetRoot(Directory? dir) => _root = dir;

  /// 是否已有正在进行的下载（同时只允许一个：内存与带宽都吃不消）。
  bool get busy => _active != null;

  _ActiveDownload? _active;

  Future<Directory> root() async {
    final cached = _root;
    if (cached != null) return cached;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}sherpa');
    if (!await dir.exists()) await dir.create(recursive: true);
    _root = dir;
    return dir;
  }

  /// 某个包的安装目录（不保证存在）。
  Future<Directory> packDir(SherpaPack pack) async {
    final r = await root();
    return Directory('${r.path}${Platform.pathSeparator}${pack.id}');
  }

  /// 包是否真的完整（每个文件存在且字节数对得上）。
  Future<bool> isInstalled(SherpaPack pack) async {
    final dir = await packDir(pack);
    for (final f in pack.files) {
      final file = File('${dir.path}${Platform.pathSeparator}${f.name}');
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len != f.bytes) return false;
    }
    return true;
  }

  /// 已装好的包总体积（字节）。
  Future<int> installedBytes() async {
    final r = await root();
    var total = 0;
    await for (final e in r.list(followLinks: false)) {
      if (e is File) {
        total += await e.length();
      } else if (e is Directory) {
        final name = e.path.split(Platform.pathSeparator).last;
        // tmp/ 是试听 wav，import/ 是解压暂存 —— 都不是「装好的包」，别算进占用
        if (name == 'tmp' || name == 'import') continue;
        await for (final f in e.list(recursive: true)) {
          // 半截的 .part 也不是装好的：下载中显示的体积不该虚高
          if (f is File && !f.path.endsWith('.part')) total += await f.length();
        }
      }
    }
    return total;
  }

  /// 删除某个包（含半截文件）。
  Future<void> remove(SherpaPack pack) async {
    if (_active?.pack.id == pack.id) cancel();
    final dir = await packDir(pack);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// 临时目录（试听 wav 放这儿，不占安装目录）。
  Future<Directory> tmpDir() async {
    final r = await root();
    final dir = Directory('${r.path}${Platform.pathSeparator}tmp');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 导入 zip 的解压暂存区（每次导入前会清空重建）。
  ///
  /// 放在 sherpa 根目录下（不放 cache）：解压完要 rename 到 `<packId>/`，
  /// 跟目标是同一卷，rename 是秒完成的；放 cache 里跨卷就只能退化成复制。
  Future<Directory> importDir() async {
    final r = await root();
    final dir = Directory('${r.path}${Platform.pathSeparator}import');
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    await dir.create(recursive: true);
    return dir;
  }

  /// 清掉临时目录里的旧 wav（每次开念前调，避免越积越多）。
  Future<void> cleanTmp() async {
    try {
      final dir = await tmpDir();
      await for (final e in dir.list()) {
        if (e is File) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// 取消正在进行的下载（半截 .part 留着，下次续传）。
  void cancel() {
    final a = _active;
    if (a == null) return;
    a.cancelled = true;
    try {
      a.client?.close(force: true);
    } catch (_) {}
  }

  /// 下载并校验一个包。[onProgress] 只在主线程调用、已节流（≤ 每 200ms 一次）。
  ///
  /// 失败会抛 [SherpaDownloadException]，消息是能直接给用户看的中文。
  Future<void> download(
    SherpaPack pack, {
    void Function(SherpaProgress)? onProgress,
  }) async {
    if (busy) {
      throw const SherpaDownloadException('已有一个语音包在下载，等它下完再试');
    }
    final a = _ActiveDownload(pack);
    _active = a;
    try {
      await _downloadInner(pack, a, onProgress);
    } finally {
      if (identical(_active, a)) _active = null;
    }
  }

  Future<void> _downloadInner(
    SherpaPack pack,
    _ActiveDownload a,
    void Function(SherpaProgress)? onProgress,
  ) async {
    final dir = await packDir(pack);
    if (!await dir.exists()) await dir.create(recursive: true);
    final total = pack.bytes;
    var received = 0;

    // 已经完整的文件不重下（重试 / 断点后继续时很有用）。
    for (final f in pack.files) {
      final file = File('${dir.path}${Platform.pathSeparator}${f.name}');
      if (await file.exists() && await file.length() == f.bytes) received += f.bytes;
    }
    onProgress?.call(SherpaProgress(
      packId: pack.id,
      received: received,
      total: total,
      fileName: '',
    ));

    for (final f in pack.files) {
      if (a.cancelled) throw const SherpaDownloadException('已取消');
      final target = File('${dir.path}${Platform.pathSeparator}${f.name}');
      if (await target.exists() && await target.length() == f.bytes) continue;

      await _fetchFile(
        pack: pack,
        file: f,
        target: target,
        alreadyDone: received,
        total: total,
        a: a,
        onProgress: onProgress,
      );

      // 校验：字节数必须对得上，否则当做失败（半截 onnx 比没有更糟）。
      final got = await target.length();
      if (got != f.bytes) {
        try {
          await target.delete();
        } catch (_) {}
        throw SherpaDownloadException('${f.name} 只下到 ${SherpaProgress.mb(got)}，'
            '应为 ${SherpaProgress.mb(f.bytes)}；请重试');
      }
      received += f.bytes;
      onProgress?.call(SherpaProgress(
        packId: pack.id,
        received: received,
        total: total,
        fileName: f.name,
      ));
    }

    // 全下完了才允许 write "完成"：中途失败时 UI 不该显示已装好。
    if (!await isInstalled(pack)) {
      throw const SherpaDownloadException('下载完成但校验没通过，请删除后重新下载');
    }
    a.done = true;
    onProgress?.call(SherpaProgress(
      packId: pack.id,
      received: total,
      total: total,
      done: true,
    ));
  }

  /// 抓单个文件：先直连 HF，失败再换镜像；支持 206 续传。
  Future<void> _fetchFile({
    required SherpaPack pack,
    required SherpaPackFile file,
    required File target,
    required int alreadyDone,
    required int total,
    required _ActiveDownload a,
    void Function(SherpaProgress)? onProgress,
  }) async {
    final part = File('${target.path}.part');
    final sources = <String>[
      _preferredSource,
      ...kSherpaSources.where((s) => s != _preferredSource),
    ];
    Object? lastErr;
    for (final base in sources) {
      if (a.cancelled) throw const SherpaDownloadException('已取消');
      try {
        final url = Uri.parse('$base/${pack.repo}/resolve/main/${file.name}');
        await _fetchOnce(
          url: url,
          part: part,
          target: target,
          offset: alreadyDone,
          total: total,
          a: a,
          onProgress: onProgress,
          packId: pack.id,
          fileName: file.name,
        );
        _preferredSource = base;
        return;
      } catch (e) {
        lastErr = e;
        if (a.cancelled) throw const SherpaDownloadException('已取消');
        // 换下一个源；.part 保留，下个源若能续传就从断点接着写。
        debugPrint('语音包下载源失败 $base：$e');
      }
    }
    throw SherpaDownloadException(_explain(lastErr));
  }

  Future<void> _fetchOnce({
    required Uri url,
    required File part,
    required File target,
    required int offset,
    required int total,
    required _ActiveDownload a,
    void Function(SherpaProgress)? onProgress,
    required String packId,
    required String fileName,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 20);
    a.client = client;
    try {
      var start = 0;
      if (await part.exists()) {
        start = await part.length();
      }
      final req = await client.getUrl(url);
      if (start > 0) {
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
      }
      final resp = await req.close();

      final int expected;
      IOSink sink;
      if (resp.statusCode == HttpStatus.partialContent && start > 0) {
        expected = (resp.contentLength >= 0 ? resp.contentLength : 0);
        sink = part.openWrite(mode: FileMode.append);
      } else if (resp.statusCode == HttpStatus.ok) {
        // 服务器不支持续传（或本地没有半截文件）：整份重下。
        expected = resp.contentLength;
        start = 0;
        sink = part.openWrite(mode: FileMode.write);
      } else {
        await resp.drain<void>();
        throw HttpException('HTTP ${resp.statusCode}', uri: url);
      }

      var written = 0;
      var lastReport = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        await for (final chunk in resp) {
          if (a.cancelled) break;
          sink.add(chunk);
          written += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastReport).inMilliseconds >= 200) {
            lastReport = now;
            onProgress?.call(SherpaProgress(
              packId: packId,
              received: offset + written,
              total: total,
              fileName: fileName,
            ));
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      if (a.cancelled) throw const SherpaDownloadException('已取消');
      final have = await part.length();
      final want = start + (expected > 0 ? expected : 0);
      if (expected > 0 && have < want) {
        // 连接被掐断：留着 .part，抛错让上层换源/重试。
        throw HttpException('连接中断（$have/$want）', uri: url);
      }
      // 长度齐了才改名，避免把半截文件当成成品（isInstalled 校验的是 target）。
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  String _explain(Object? err) {
    if (err == null) return '下载失败，请检查网络后重试';
    if (err is SocketException || err is HttpException) {
      return '下载失败：网络不通（${_short(err)}）。换个网络或稍后重试';
    }
    if (err is FileSystemException) {
      return '下载失败：本机存储写入出错（可能空间不足）。清理空间后重试';
    }
    return '下载失败：${_short(err)}';
  }

  String _short(Object err) {
    final s = err.toString().replaceAll('\n', ' ');
    return s.length <= 80 ? s : '${s.substring(0, 80)}…';
  }
}

/// 一次进行中的下载（取消开关 + 连接句柄）。
class _ActiveDownload {
  _ActiveDownload(this.pack);
  final SherpaPack pack;
  bool cancelled = false;
  bool done = false;
  HttpClient? client;
}

/// 让下载状态可调试化（临时排查用）。
String debugDownloadJson(SherpaProgress p) =>
    '{"pack":"${p.packId}","received":${p.received},"total":${p.total}}';
