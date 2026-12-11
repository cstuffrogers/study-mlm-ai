// 从 zip 导入语音包（「网盘下好再导入」）的纯逻辑测试。
//
// 为什么单独测这一层：选文件/解压交给原生侧没法在宿主机跑，但**认型号、核对字节数、
// 搬进安装目录**这三步是纯 Dart，恰恰是最容易出错的地方 ——
// 认错型号 → 引擎静默不出声；不核对大小 → 半个 onnx 装上去运行时崩；
// 搬错目录 → 每次开念都「找不到语音包」。这里逐个锁住。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/services/sherpa/sherpa_import.dart';
import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_store.dart';

/// 造一个「恰好 n 字节」的文件（truncate 出的空洞文件，不真写 n 字节）。
/// 语音包真实 60~125 MB，测试里不可能真写盘，但长度必须对得上。
Future<File> _sparse(File f, int bytes) async {
  await f.create(recursive: true);
  final raf = await f.open(mode: FileMode.write);
  await raf.truncate(bytes);
  await raf.close();
  return f;
}

/// 照登记表造一个完整的解压目录（文件名与字节数都对）。
Future<Directory> _stagePack(Directory parent, SherpaPack pack, {String? sub}) async {
  final dir = Directory('${parent.path}${Platform.pathSeparator}${sub ?? pack.id}');
  await dir.create(recursive: true);
  for (final f in pack.files) {
    await _sparse(File('${dir.path}${Platform.pathSeparator}${f.name}'), f.bytes);
  }
  return dir;
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('xxmz_import_');
  });

  tearDown(() async {
    SherpaStore.instance.debugSetRoot(null);
    try {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    } catch (_) {}
  });

  group('认型号 detectStagedPack', () {
    test('四个型号都能从主模型文件名认出来（不依赖 zip 的目录结构）', () async {
      for (final p in SherpaPacks.all) {
        final dir = await _stagePack(tmp, p, sub: '包${p.id}');
        expect(detectStagedPack(dir).id, p.id, reason: p.name);
      }
    });

    test('多套一层目录（网盘常见 <仓库名>/<仓库名>.onnx）照样认', () async {
      final p = SherpaPacks.theresa;
      final dir = DirentHelper.nested(tmp, 'vits-zh-hf-theresa', p);
      await dir.create(recursive: true);
      for (final f in p.files) {
        await _sparse(File('${dir.path}${Platform.pathSeparator}${f.name}'), f.bytes);
      }
      expect(detectStagedPack(tmp).id, p.id);
    });

    test('空目录 / 认不出的包：消息直接说清要什么文件', () async {
      final empty = Directory('${tmp.path}${Platform.pathSeparator}empty');
      await empty.create();
      expect(
        () => detectStagedPack(empty),
        throwsA(isA<SherpaImportException>().having(
            (e) => e.message, 'message', contains('解压出来是空的'))),
      );

      final junk = Directory('${tmp.path}${Platform.pathSeparator}junk');
      await junk.create();
      await _sparse(File('${junk.path}${Platform.pathSeparator}app-release.apk'), 1024);
      expect(
        () => detectStagedPack(junk),
        throwsA(isA<SherpaImportException>().having(
            (e) => e.message, 'message', allOf(
                  contains('没找到认识的模型文件'),
                  contains('theresa.onnx'),
                  contains('不是 App 安装包'),
                ))),
      );
    });

    test('同名文件取体积最大的那个（目录里混进小的占位文件也不认错）', () async {
      final p = SherpaPacks.melo;
      final dir = await _stagePack(tmp, p);
      // 另一个子目录里同名但明显小一半的 model.int8.onnx（模拟说明/占位文件）
      final other = Directory('${dir.path}${Platform.pathSeparator}other');
      await other.create();
      await _sparse(File('${other.path}${Platform.pathSeparator}${p.modelFile}'), 1024);
      expect(indexStagedFiles(dir)[p.modelFile]!.lengthSync(), p.files.first.bytes);
      await expectLater(verifyStagedPack(dir, p), completes);
    });
  });

  group('核对 verifyStagedPack', () {
    test('文件齐全、字节数对得上才放行', () async {
      final p = SherpaPacks.eula;
      final dir = await _stagePack(tmp, p);
      await expectLater(verifyStagedPack(dir, p), completes);
    });

    test('缺文件：指出缺哪个', () async {
      final p = SherpaPacks.theresa;
      final dir = await _stagePack(tmp, p);
      await File('${dir.path}${Platform.pathSeparator}date.fst').delete();
      expect(
        () => verifyStagedPack(dir, p),
        throwsA(isA<SherpaImportException>().having(
            (e) => e.message, 'message',
            allOf(contains('对不上'), contains('缺少 date.fst'), contains('重新下一次')))),
      );
    });

    test('大小不对（网盘断线留下半截）：把应为/实际都写出来', () async {
      final p = SherpaPacks.theresa;
      final dir = await _stagePack(tmp, p);
      final model = File('${dir.path}${Platform.pathSeparator}${p.modelFile}');
      final raf = await model.open(mode: FileMode.write);
      await raf.truncate(p.files.first.bytes ~/ 2); // 只下了一半
      await raf.close();
      expect(
        () => verifyStagedPack(dir, p),
        throwsA(isA<SherpaImportException>().having(
            (e) => e.message, 'message',
            allOf(
              contains('大小不对'),
              contains(p.modelFile),
              contains('应为 ${SherpaProgress.mb(p.files.first.bytes)}'),
              contains('实际 ${SherpaProgress.mb(p.files.first.bytes ~/ 2)}'),
            ))),
      );
    });
  });

  group('安装 installStagedPack', () {
    test('落到 <root>/<packId>/，暂存目录被清掉，包算「已装」', () async {
      final store = SherpaStore.instance;
      final root = Directory('${tmp.path}${Platform.pathSeparator}sherpa');
      await root.create();
      store.debugSetRoot(root);

      final p = SherpaPacks.melo;
      final staging = Directory('${root.path}${Platform.pathSeparator}import');
      final dir = await _stagePack(staging, p);

      await installStagedPack(dir, p, store: store);

      expect(await store.isInstalled(p), isTrue);
      expect(await dir.exists(), isFalse, reason: '装完不能把几十 MB 的暂存留着');
      final packDir = await store.packDir(p);
      for (final f in p.files) {
        expect(File('${packDir.path}${Platform.pathSeparator}${f.name}').existsSync(), isTrue,
            reason: f.name);
      }
    });

    test('覆盖已有的包：旧的半截 .part 一起清掉（不留垃圾）', () async {
      final store = SherpaStore.instance;
      final root = Directory('${tmp.path}${Platform.pathSeparator}sherpa2');
      await root.create();
      store.debugSetRoot(root);

      final p = SherpaPacks.fanchenC;
      final packDir = await store.packDir(p);
      await packDir.create(recursive: true);
      await _sparse(
          File('${packDir.path}${Platform.pathSeparator}${p.modelFile}.part'), 4096);

      final staging = Directory('${root.path}${Platform.pathSeparator}import');
      final dir = await _stagePack(staging, p);
      await installStagedPack(dir, p, store: store);

      expect(
        File('${packDir.path}${Platform.pathSeparator}${p.modelFile}.part').existsSync(),
        isFalse,
      );
      expect(await store.isInstalled(p), isTrue);
    });
  });

  test('推荐的 zip 文件名带上型号 id（发版/网盘里对照用）', () {
    expect(suggestedZipName(SherpaPacks.theresa), 'xxmz-voicepack-theresa.zip');
    expect(suggestedZipName(SherpaPacks.melo), 'xxmz-voicepack-melo_zh_en.zip');
  });
}

/// 造「`<parent>/<sub>/<pack.id>/`」这样的两层目录。
class DirentHelper {
  static Directory nested(Directory parent, String sub, SherpaPack pack) => Directory(
        '${parent.path}${Platform.pathSeparator}$sub${Platform.pathSeparator}${pack.id}',
      );
}
