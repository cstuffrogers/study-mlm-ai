// D283 本地语音包：**设置页 UI** 门禁（假后端，宿主机上跑「支持」这条分支）。
//
// 为什么要这组测试：
//  · 「本地语音包」这一栏是用户唯一能看到「要不要下 120 MB」的地方，四个型号、
//    代价说明、下载按钮、音色滑杆全挤在这里，窄屏 + 系统大字号下最容易溢出；
//  · 宿主机不是安卓，`SherpaVoice.supported` 恒为 false，真机上那条分支平时一行都跑不到
//    ——所以用 debugSetBackend 换一个假后端，把「已下载 / 使用中 / 下载中 / 试听」都走一遍；
//  · 取消下载不该被当成失败（页面上不该冒红字「最近一次失败：已取消」）。
//
// 两个踩过的坑，改这组测试时别再踩：
//  1. 这一页是 ListView，屏幕外的卡片**不会被创建**，用 360x640 去 find 型号列表只会
//     「找不到」；内容用例给个很高的视口，窄屏用例才用小屏 + 逐屏滚动。
//  2. 假后端的 Completer 必须在 `download()` 里当场创建（测试 body 的 FakeAsync zone 里）。
//     在 setUp 里建，完成后的回调会排进真实 event loop，pump 抽不到 → await 永远不回来，
//     还被当成「未捕获异常」判红，看着像生产代码漏了 catch。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/screens/tts_settings_screen.dart';
import 'package:marxism_reader/services/sherpa/sherpa_backend.dart';
import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_progress.dart';
import 'package:marxism_reader/services/sherpa/sherpa_voice.dart';
import 'package:marxism_reader/theme/app_theme.dart';

/// 假后端：把「装了哪些包」写死；下载的 Future 由测试决定何时成功 / 何时失败。
class _FakeBackend implements SherpaBackend {
  _FakeBackend(this.installed);

  Set<String> installed;

  SherpaPack? downloading;
  Completer<void>? _dl;
  void Function(SherpaProgress)? _onProgress;

  /// 试听 / 朗读收到的调用（packId, sid, text）。
  final List<(String, int, String)> spoken = <(String, int, String)>[];
  bool stopped = false;
  bool unloaded = false;

  @override
  bool get supported => true;

  @override
  bool get engineLoaded => false;

  @override
  Future<Set<String>> scanInstalled(List<SherpaPack> packs) async => installed;

  @override
  Future<int> installedBytes() async =>
      installed.fold<int>(0, (n, id) => n + (SherpaPacks.byId(id)?.bytes ?? 0));

  /// ---- 从文件导入（网盘 zip）----
  /// 默认「用户取消」（返回 null）；设 [importPackTo] 模拟装好，设 [importFail] 模拟失败，
  /// 设 [importGate] 把导入挂住（验证「导入中」的界面状态）。
  SherpaPack? importPackTo;
  String? importFail;
  Completer<void>? importGate;
  final List<String> importStatus = <String>[];
  int importCalls = 0;

  @override
  Future<SherpaPack?> importPack({
    void Function(String status)? onStatus,
  }) async {
    importCalls++;
    void note(String s) {
      importStatus.add(s);
      onStatus?.call(s);
    }

    note('请在文件管理里选中语音包 zip（会自动解压）');
    final gate = importGate;
    if (gate != null) await gate.future;
    final fail = importFail;
    if (fail != null) throw SherpaImportException(fail);
    final pack = importPackTo;
    if (pack != null) {
      installed = <String>{...installed, pack.id};
      note('正在安装「${pack.name}」…');
    }
    return pack;
  }

  @override
  Future<void> download(
    SherpaPack pack, {
    required void Function(SherpaProgress) onProgress,
  }) {
    downloading = pack;
    _onProgress = onProgress;
    _dl = Completer<void>();
    return _dl!.future;
  }

  void emit(SherpaProgress p) => _onProgress?.call(p);

  /// 假后端「下完了」= 记成已装 + 放行 Future。
  void completeDownload() {
    installed = <String>{...installed, downloading!.id};
    final dl = _dl;
    if (dl != null && !dl.isCompleted) dl.complete();
  }

  /// 假后端「下坏了」。
  void failDownload(String message) {
    final dl = _dl;
    if (dl != null && !dl.isCompleted) {
      dl.completeError(SherpaDownloadException(message));
    }
  }

  @override
  void cancelDownload() {
    // 真机上「取消」是从下载流里抛 SherpaDownloadException('已取消')，这里等价模拟
    final dl = _dl;
    if (dl != null && !dl.isCompleted) {
      dl.completeError(const SherpaDownloadException('已取消'));
    }
  }

  @override
  Future<void> removePack(SherpaPack pack) async {
    installed = installed.where((e) => e != pack.id).toSet();
  }

  @override
  Future<void> speakText({
    required SherpaPack pack,
    required String text,
    required int sid,
    required double speed,
    required String taskId,
    void Function()? onDone,
    void Function(String)? onError,
  }) async {
    spoken.add((pack.id, sid, text));
    onDone?.call();
  }

  @override
  void pauseSpeaking() {}

  @override
  void resumeSpeaking() {}

  @override
  void stopSpeaking() => stopped = true;

  @override
  void unload() => unloaded = true;

  @override
  Future<void> cleanTemp() async {}
}

/// 把页面挂起来。
///
/// 默认视口故意很高：这一页在 ListView 里，屏幕外的卡片根本不会创建，
/// 用 360x640 去 `find` 型号列表只会得到「找不到」。窄屏溢出另有用例，
/// 那里用真实小屏 + 逐屏滚动来验。
Future<void> _pumpScreen(
  WidgetTester tester, {
  Size size = const Size(400, 3400),
  double scale = 1.0,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(scale),
      ),
      child: MaterialApp(theme: AppTheme.build(), home: const TtsSettingsScreen()),
    ),
  );
  // 页面 initState 里有异步读盘（SharedPreferences + 扫盘）：多泵几帧让它落定。
  // 不用 pumpAndSettle：这页有入场动画，宁可手动泵固定帧数。
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// 点某处文字（可能在屏幕外，先滚到可见再点）。
Future<void> _tapText(WidgetTester tester, String text) async {
  final f = find.text(text).first;
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// 走完「点下载 → 确认框点开始下载」两步。
Future<void> _startDownload(WidgetTester tester, SherpaPack p) async {
  await _tapText(tester, '下载（${p.sizeLabel}）');
  // 确认框必须把体积 / 代价 / 授权说清楚，不能只给一个「确定」
  expect(find.text('下载「${p.name}」'), findsOneWidget);
  expect(find.textContaining('需要联网下载'), findsOneWidget);
  expect(find.textContaining('代价：${p.cost}'), findsWidgets);
  expect(find.textContaining('个人学习试听'), findsWidgets);
  await tester.tap(find.widgetWithText(FilledButton, '开始下载'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeBackend fake;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      LocalStoreKeys.ttsSherpaPack: SherpaPacks.theresa.id,
    });
    SherpaVoice.instance.debugReset();
    fake = _FakeBackend(<String>{SherpaPacks.melo.id, SherpaPacks.theresa.id});
    SherpaVoice.instance.debugSetBackend(fake);
    await SherpaVoice.instance.init();
  });

  tearDown(() {
    SherpaVoice.instance.debugReset();
    // 换回真后端（宿主机上 supported=false，最后一个用例用它验「如实说明不支持」）
    SherpaVoice.instance.debugSetBackend(SherpaBackend());
  });

  testWidgets('四个型号都在，且每个都写明音色数 / 体积 / 采样率 + 代价', (tester) async {
    await _pumpScreen(tester);

    expect(find.text('本地语音包（离线合成）'), findsOneWidget);

    // theresa 与 eula 的音色数/体积/采样率完全一样（是两个不同模型），
    // 所以按「同一行文字出现几次」来数，而不是每次都要恰好 1 个。
    final wantLines = <String, int>{};
    for (final p in SherpaPacks.all) {
      final line = '${p.speakersLabel} · ${p.sizeLabel} · ${p.rateLabel}';
      wantLines[line] = (wantLines[line] ?? 0) + 1;
      expect(find.text(p.name), findsOneWidget, reason: '缺少型号 ${p.id}');
      expect(find.text('代价：${p.cost}'), findsOneWidget, reason: '${p.id} 的代价没显示');
    }
    wantLines.forEach((line, n) {
      expect(find.text(line), findsNWidgets(n), reason: '「音色/体积/采样率」这行不对：$line');
    });

    // 授权口径必须露在页面上（既不夸大「可商用」，也不隐瞒来源）
    expect(find.textContaining('个人学习试听'), findsOneWidget);
    expect(find.textContaining('装好后完全离线'), findsOneWidget);
  });

  testWidgets('已装的两个包标「使用中 / 已下载」，没装的给出「下载（体积）」', (tester) async {
    await _pumpScreen(tester);

    // theresa 是设置里记的当前包 → 使用中；melo 装了但没选用 → 已下载
    expect(find.text('使用中'), findsOneWidget);
    expect(find.text('已下载'), findsOneWidget);

    // 没装的包给下载按钮，体积写在按钮上（用户点之前就知道要下多少）
    final wantBtns = <String, int>{};
    for (final p in SherpaPacks.all) {
      if (fake.installed.contains(p.id)) continue;
      final label = '下载（${p.sizeLabel}）';
      wantBtns[label] = (wantBtns[label] ?? 0) + 1;
    }
    for (final label in <String>{
      for (final p in SherpaPacks.all) '下载（${p.sizeLabel}）',
    }) {
      final n = wantBtns[label] ?? 0;
      if (n == 0) {
        expect(find.text(label), findsNothing, reason: '已装包不该再给下载按钮：$label');
      } else {
        expect(find.text(label), findsNWidgets(n), reason: '下载按钮数量不对：$label');
      }
    }
    // 「需联网下载」要说清楚（单机 App 里下载是例外，不能让人以为随包自带）
    expect(find.textContaining('需联网下载'), findsWidgets);
    // 已装占用要报出来
    expect(find.textContaining('已装语音包占用'), findsOneWidget);
  });

  testWidgets('确认框点「取消」不会真的开始下载', (tester) async {
    await _pumpScreen(tester);
    await _tapText(tester, '下载（${SherpaPacks.fanchenC.sizeLabel}）');
    expect(find.text('下载「${SherpaPacks.fanchenC.name}」'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(fake.downloading, isNull);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('下载（${SherpaPacks.fanchenC.sizeLabel}）'), findsOneWidget);
  });

  testWidgets('点「使用」把另一个已下载的包设为当前，并卸载旧模型', (tester) async {
    await _pumpScreen(tester);
    // melo 已下载但没在使用 → 它那张卡上有「使用」按钮
    await _tapText(tester, '使用');

    expect(SherpaVoice.instance.activeId, SherpaPacks.melo.id);
    expect(SherpaVoice.instance.canSpeakOffline, isTrue);
    expect(find.text('使用中'), findsOneWidget);
    // 换包后旧模型必须卸载（否则一直占着上一包的几十 MB 内存）
    expect(fake.unloaded, isTrue);
  });

  testWidgets('多音色包给的是音色列表：点一行换音色，试听只出声不改选择', (tester) async {
    await _pumpScreen(tester);

    final pack = SherpaPacks.theresa;
    final n = pack.speakers;
    // 804 个音色的滑条拖不准，这一栏必须是列表（一行一个编号），而不是滑条
    expect(find.byType(Slider), findsNothing);
    expect(find.text('音色列表（这个包共 $n 个）'), findsOneWidget);
    expect(find.text('#0'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
    // 每行都带状态：第一行是当前在用的那个（文案避开包卡片上的「使用中」徽标）
    expect(find.text('当前音色'), findsOneWidget);
    expect(find.textContaining('模型没给这些音色起名字'), findsOneWidget);

    // 点 #3 这一行 → 换成 3（写盘在 SherpaVoice 里，页面只是刷新）
    final row3 = find.byKey(const ValueKey('sherpa-voice-3'));
    await tester.ensureVisible(row3);
    await tester.pump();
    await tester.tap(row3);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(SherpaVoice.instance.speakerId, 3);

    // 点 #4 那一行的「试听」→ 按 4 合成，但**不改**当前选择（还是 3）
    // （注意用可见行：列表是懒加载的，滚出视口的行会被回收，finder 找不到）
    final row4 = find.byKey(const ValueKey('sherpa-voice-4'));
    await tester.tap(find.descendant(of: row4, matching: find.text('试听')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(fake.spoken.length, 1);
    expect(fake.spoken.first.$1, pack.id);
    expect(fake.spoken.first.$2, 4);
    expect(fake.spoken.first.$3, isNotEmpty);
    expect(SherpaVoice.instance.speakerId, 3, reason: '试听不该改动当前音色');
    // 试听过的行会标出来（模型没给名字，能帮上忙的就这个）
    expect(find.text('试听过了'), findsOneWidget);
  });

  testWidgets('只有一个音色的包也有一行详情，不给「挑编号」的假选择', (tester) async {
    await SherpaVoice.instance.select(SherpaPacks.melo.id);
    await _pumpScreen(tester);

    expect(find.byType(Slider), findsNothing);
    expect(find.text('音色（这个包只有 1 个）'), findsOneWidget);
    expect(find.text('#0'), findsOneWidget);
    expect(find.text('当前音色'), findsOneWidget);
    expect(find.textContaining('只有一个音色，没得挑'), findsOneWidget);
    // 还是能试听（不能因为「没得挑」就没声音可听）
    final row0 = find.byKey(const ValueKey('sherpa-voice-0'));
    await tester.tap(find.descendant(of: row0, matching: find.text('试听')));
    await tester.pump();
    expect(fake.spoken.length, 1);
    expect(fake.spoken.first.$2, 0);
  });

  testWidgets('下载中显示进度与取消；主动取消不算失败（不冒红字）', (tester) async {
    await _pumpScreen(tester);

    final target = SherpaPacks.fanchenC; // 未装：约 118 MB
    expect(fake.installed.contains(target.id), isFalse);
    await _startDownload(tester, target);

    // 进度：进度条 + 文件名 + 已下/总共 + 百分比 + 取消
    fake.emit(SherpaProgress(
      packId: target.id,
      received: target.bytes ~/ 2,
      total: target.bytes,
      fileName: target.modelFile,
    ));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining(target.modelFile), findsOneWidget);
    expect(find.textContaining('50.0%'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    await _tapText(tester, '取消');
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('最近一次失败'), findsNothing);
    expect(SherpaVoice.instance.lastError.value, isEmpty);
    expect(SherpaVoice.instance.progressOf(target.id), isNull);
    // 取消后还能重来
    expect(find.text('下载（${target.sizeLabel}）'), findsWidgets);
  });

  testWidgets('下载完记为已装，且不显示错误行', (tester) async {
    await _pumpScreen(tester);

    final target = SherpaPacks.fanchenC;
    await _startDownload(tester, target);
    fake.completeDownload();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(SherpaVoice.instance.isInstalled(target.id), isTrue);
    expect(find.textContaining('最近一次失败'), findsNothing);
    expect(find.text('下载（${target.sizeLabel}）'), findsNothing);
  });

  testWidgets('下载失败的原因照实写在页面上（不静默）', (tester) async {
    await _pumpScreen(tester);

    final target = SherpaPacks.fanchenC;
    await _startDownload(tester, target);
    fake.failDownload('下载失败：网络不通（换网络或稍后重试）');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('最近一次失败：下载失败：网络不通'), findsOneWidget);
    expect(find.text('下载（${target.sizeLabel}）'), findsOneWidget, reason: '失败后要能重试');
  });

  testWidgets('不支持本地语音包的端（Web/桌面）如实说明，不给死按钮', (tester) async {
    // 换回真后端：宿主机上 supported 恒为 false
    SherpaVoice.instance.debugSetBackend(SherpaBackend());
    SherpaVoice.instance.debugReset();
    await SherpaVoice.instance.init();
    await _pumpScreen(tester);

    expect(find.text('本地语音包（离线合成）'), findsOneWidget);
    expect(find.textContaining('浏览器版不提供'), findsOneWidget);
    expect(find.textContaining('音色列表'), findsNothing);
    expect(find.textContaining('下载（'), findsNothing);
    expect(SherpaVoice.instance.supported, isFalse);
  });

  testWidgets('有「从文件导入」入口，说明是网盘下好的 zip、导入不联网', (tester) async {
    await _pumpScreen(tester);

    expect(find.text('从文件导入（网盘里下好的 zip）'), findsOneWidget);
    expect(find.text('导入已下载的语音包'), findsOneWidget);
    expect(find.textContaining('xxmz-voicepack-'), findsOneWidget);
    expect(find.textContaining('导入不联网'), findsOneWidget);
    // 也照实说明为什么需要它，不然用户会问「App 里不是能下吗」
    expect(find.textContaining('为什么会有这条'), findsOneWidget);
  });

  testWidgets('导入时用户取消：不冒红字、不提示失败', (tester) async {
    fake.importPackTo = null; // 选择器被取消
    await _pumpScreen(tester);

    await _tapText(tester, '导入已下载的语音包');
    await tester.pump(const Duration(milliseconds: 300));

    expect(fake.importCalls, 1);
    expect(find.textContaining('最近一次失败'), findsNothing);
    expect(SherpaVoice.instance.lastError.value, isEmpty);
    expect(SherpaVoice.instance.importing.value, isEmpty);
    // 没有任何包被记成已装
    expect(SherpaVoice.instance.isInstalled(SherpaPacks.eula.id), isFalse);
  });

  testWidgets('导入成功：这个包变成「使用中」，并提示可以直接朗读', (tester) async {
    fake.importPackTo = SherpaPacks.eula;
    await _pumpScreen(tester);

    await _tapText(tester, '导入已下载的语音包');
    await tester.pump(const Duration(milliseconds: 300));

    final v = SherpaVoice.instance;
    expect(v.isInstalled(SherpaPacks.eula.id), isTrue);
    expect(v.activeId, SherpaPacks.eula.id, reason: '特意去下了网盘，就别再让用户多点一次「使用」');
    expect(find.text('使用中'), findsOneWidget);
    expect(find.textContaining('已导入「${SherpaPacks.eula.name}」'), findsOneWidget);
    expect(find.textContaining('最近一次失败'), findsNothing);
    expect(fake.unloaded, isTrue, reason: '换了模型要把上一包的内存放掉');
  });

  testWidgets('导入失败的原因照实写在页面上（不静默）', (tester) async {
    fake.importFail = '这个 zip 跟「Theresa（二次元角色声线）」对不上：大小不对：「theresa.onnx」'
        '应为 116.3 MB，实际 40.1 MB。多半是没下完整，重新下一次再导入。';
    await _pumpScreen(tester);

    await _tapText(tester, '导入已下载的语音包');
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('最近一次失败：这个 zip 跟'), findsOneWidget);
    // 卡片里一行红字 + 一次性 toast，两处都有这句（都要有，用户才不容易漏掉）
    expect(find.textContaining('多半是没下完整'), findsWidgets);
    expect(find.text('导入已下载的语音包'), findsOneWidget, reason: '失败后要能再试一次');
  });

  testWidgets('导入中：显示在做什么，按钮不给死点', (tester) async {
    fake.importPackTo = SherpaPacks.melo;
    fake.importGate = Completer<void>();
    await _pumpScreen(tester);

    await _tapText(tester, '导入已下载的语音包');
    await tester.pump();

    expect(SherpaVoice.instance.importing.value, isNotEmpty);
    expect(find.text('正在导入…'), findsOneWidget);
    expect(find.textContaining('选中语音包 zip'), findsOneWidget);
    final btn = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '正在导入…'),
    );
    expect(btn.onPressed, isNull, reason: '导入中不能再点第二下');

    fake.importGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(SherpaVoice.instance.importing.value, isEmpty);
    expect(find.text('导入已下载的语音包'), findsOneWidget);
  });

  testWidgets('窄屏 + 系统大字号：这一栏不溢出（320x568@1.5，逐屏滚动）', (tester) async {
    await _pumpScreen(tester, size: const Size(320, 568), scale: 1.5);
    // 溢出在测试里会以异常形式抛出（RenderFlex overflowed）→ 边滚边查
    expect(tester.takeException(), isNull);
    // 音色列表自己也是 ListView（嵌套）：取最外层那个来滚
    final list = find.byType(ListView).first;
    var sawLicense = false;
    var sawVoiceList = false;
    for (var i = 0; i < 30; i++) {
      await tester.drag(list, const Offset(0, -240));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '第 $i 屏滚动时溢出了');
      // 滚过去的卡片会被回收，所以要边滚边记「有没有渲染出来过」
      if (find.textContaining('个人学习试听').evaluate().isNotEmpty) sawLicense = true;
      if (find.textContaining('音色列表').evaluate().isNotEmpty) sawVoiceList = true;
    }
    expect(sawVoiceList, isTrue, reason: '滚到底都没渲染出音色列表');
    expect(sawLicense, isTrue, reason: '滚到底都没渲染出授权说明');
  });
}
