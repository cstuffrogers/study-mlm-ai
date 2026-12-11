// 「升级替掉旧版本，别把用户下好的语音包删了」的守护测试。
//
// 背景（用户实报过类似的担心）：本地语音包装一次 60~125 MB，用户下一半天下完，
// 结果装个新版本就没了 —— 这比「装不上」更让人恼火。所以这里把三条边界都钉住：
//  1. 语音包目录来自 applicationSupport（覆盖安装不动它），绝不来自 temporary；
//  2. 已有的清理逻辑只碰两样东西：自己下载的安装包 xxmz-*.apk、缓存目录里的朗读音频；
//  3. 语音包目录里自己产生的派生物（tmp/ 试听 wav、import/ 解压暂存）不算进「已装占用」。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/services/app_update.dart';
import 'package:marxism_reader/services/cache_sweep.dart';
import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_store.dart';

Future<File> _touch(File f, int bytes, {bool old = false}) async {
  await f.create(recursive: true);
  await f.writeAsBytes(List<int>.filled(bytes, 0));
  if (old) {
    final t = DateTime.now().subtract(const Duration(hours: 3));
    await f.setLastModified(t);
  }
  return f;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('xxmz_keep_');
    SherpaStore.instance.debugSetRoot(null);
  });

  tearDown(() async {
    SherpaStore.instance.debugSetRoot(null);
    try {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('语音包目录必须是「应用支持目录」，不能用会被系统清的临时目录', () {
    // 纯文本门禁：宿主机上 getApplicationSupportDirectory 不可用，
    // 但「写在哪个目录」是这整件事的根，直接从源码钉住最省事。
    final src = File('lib/services/sherpa/sherpa_store.dart').readAsStringSync();
    expect(src.contains('getApplicationSupportDirectory'), isTrue);
    expect(src.contains('getTemporaryDirectory'), isFalse,
        reason: '放进缓存目录 / 临时目录，系统或清理逻辑随时可能把它删掉');
    // 目录名带版本无关的固定串，升级包不能改它（改了等于换目录 = 用户白下）
    expect(src.contains('}sherpa'), isTrue);
  });

  test('清安装包只删自己下载的 xxmz-*.apk，别的一概不动', () async {
    final dir = Directory('${tmp.path}${Platform.pathSeparator}apks');
    await dir.create();
    final apk = await _touch(File('${dir.path}${Platform.pathSeparator}xxmz-1.7.19.apk'), 64);
    final otherApk = await _touch(
        File('${dir.path}${Platform.pathSeparator}xxmz.apk'), 64); // 名字规则不同
    final pack = await _touch(
        File('${dir.path}${Platform.pathSeparator}theresa.onnx'), 64); // 万一放在一起
    final note = await _touch(File('${dir.path}${Platform.pathSeparator}说明.txt'), 8);

    await cleanDownloadedApks(dir: dir);

    expect(apk.existsSync(), isFalse, reason: '自己下的旧安装包该删，不然越攒越多');
    expect(otherApk.existsSync(), isTrue, reason: '不匹配 xxmz-*.apk 的一律不碰');
    expect(pack.existsSync(), isTrue, reason: '语音包绝不能被安装包清理误伤');
    expect(note.existsSync(), isTrue);
  });

  test('清朗读缓存只删「够旧 + 音频后缀」的文件', () async {
    final dir = Directory('${tmp.path}${Platform.pathSeparator}tmp');
    await dir.create();
    final oldWav = await _touch(File('${dir.path}${Platform.pathSeparator}a.wav'), 32, old: true);
    final freshWav = await _touch(File('${dir.path}${Platform.pathSeparator}b.mp3'), 32);
    final oldOnnx =
        await _touch(File('${dir.path}${Platform.pathSeparator}c.onnx'), 32, old: true);
    final oldPart =
        await _touch(File('${dir.path}${Platform.pathSeparator}d.onnx.part'), 32, old: true);

    await cleanTempAudio(dir: dir);

    expect(oldWav.existsSync(), isFalse);
    expect(freshWav.existsSync(), isTrue, reason: '新的可能正在播，不能删');
    expect(oldOnnx.existsSync(), isTrue, reason: '模型文件再旧也不是缓存');
    expect(oldPart.existsSync(), isTrue, reason: '断点续传的 .part 要留着');
  });

  test('已装判定按登记表逐文件比字节数，半截的不算装好', () async {
    final store = SherpaStore.instance;
    final root = Directory('${tmp.path}${Platform.pathSeparator}sherpa');
    await root.create();
    store.debugSetRoot(root);

    final p = SherpaPacks.eula;
    final packDir = await store.packDir(p);
    await packDir.create(recursive: true);

    // 只放了主模型（还少了 tokens/lexicon/…）→ 不能当已装，否则引擎一开念就崩
    await _touch(
        File('${packDir.path}${Platform.pathSeparator}${p.modelFile}'), p.files.first.bytes);
    expect(await store.isInstalled(p), isFalse);

    for (final f in p.files.skip(1)) {
      await _touch(File('${packDir.path}${Platform.pathSeparator}${f.name}'), f.bytes);
    }
    expect(await store.isInstalled(p), isTrue);

    // 主模型少一个字节（网盘断线）→ 立刻不算装好
    final raf = await File('${packDir.path}${Platform.pathSeparator}${p.modelFile}')
        .open(mode: FileMode.write);
    await raf.truncate(p.files.first.bytes - 1);
    await raf.close();
    expect(await store.isInstalled(p), isFalse);
  });

  test('「已装占用」不含 tmp / import 这类派生物（导入失败也不虚报）', () async {
    final store = SherpaStore.instance;
    final root = Directory('${tmp.path}${Platform.pathSeparator}sherpa3');
    await root.create();
    store.debugSetRoot(root);

    final p = SherpaPacks.fanchenC;
    final packDir = await store.packDir(p);
    await packDir.create(recursive: true);
    for (final f in p.files) {
      await _touch(File('${packDir.path}${Platform.pathSeparator}${f.name}'), f.bytes);
    }
    final installedBytes = await store.installedBytes();
    expect(installedBytes, p.bytes);

    // 试听 wav / 解压暂存都不该算进「已装占用」
    await _touch(File('${root.path}${Platform.pathSeparator}tmp'
        '${Platform.pathSeparator}a.wav'), 4096);
    await _touch(File('${root.path}${Platform.pathSeparator}import'
        '${Platform.pathSeparator}half.onnx'), 8192);
    expect(await store.installedBytes(), installedBytes);
  });
}
