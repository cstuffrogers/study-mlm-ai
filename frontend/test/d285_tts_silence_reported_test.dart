// D285 门禁：点了喇叭 / 耳机却没有声音，必须**说出原因**，不许静默。
//
// 用户实报：「导入书籍，原文界面，喇叭和耳机按钮都不能发音」。
// 排查结论：导入的书和内置原著的朗读走的是同一条管线（同一个 SpeakButton、
// 同一个 ttsSpeak、同一个自动连续朗读）。唯一的差别是**文本**——
// PDF/DOCX/EPUB/MOBI 抽出来的正文带 NUL、换页符、软连字符、BOM/零宽字符，
// 以及 MOBI 分章用的 `@@CHAPTER@@` 标记；这些字符会让安卓引擎整段拒读，
// 在网页版则会破坏 `/api/tts/speak` 的查询串。而这条路上**所有失败当时都只
// 写进 debugPrint**，于是用户侧看到的就是「图标亮一下就灭、一句声都没有」。
//
// 钉住四件事：
//  ① 朗读前清洗文本（控制字符/零宽/BOM/分章标记），洗空了要明说；
//  ② 安卓引擎拒读、引擎没就绪、本地语音包载入失败，都要产出可读原因；
//  ③ 喇叭按钮只提示「刚才那一条」，连续朗读则收摊 + 说明（不许默默翻页）；
//  ④ 原生侧真的把 failed 回调 / TextToSpeech.ERROR 接住了（源码门禁）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/services/sherpa/sherpa_backend.dart';
import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_progress.dart';
import 'package:marxism_reader/services/sherpa/sherpa_voice.dart';
import 'package:marxism_reader/services/tts_failure.dart';
import 'package:marxism_reader/services/tts_native.dart' as native;
import 'package:marxism_reader/services/tts_settings.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:marxism_reader/utils/speech_text.dart';
import 'package:marxism_reader/widgets/speak_button.dart';

/// 最小的本地语音包后端：真机上是 sherpa，测试里只关心「出错会不会传上来」。
class _FakeBackend implements SherpaBackend {
  _FakeBackend({this.failWith});

  final Set<String> installed = const <String>{'melo_zh_en'};
  final String? failWith;
  final List<String> spoken = <String>[];

  @override
  bool get supported => true;

  @override
  bool get engineLoaded => false;

  @override
  Future<Set<String>> scanInstalled(List<SherpaPack> packs) async =>
      installed.where((id) => packs.any((p) => p.id == id)).toSet();

  @override
  Future<int> installedBytes() async => SherpaPacks.melo.bytes;

  @override
  Future<void> download(
    SherpaPack pack, {
    required void Function(SherpaProgress) onProgress,
  }) async {}

  @override
  void cancelDownload() {}

  @override
  Future<SherpaPack?> importPack({void Function(String status)? onStatus}) async =>
      null;

  @override
  Future<void> removePack(SherpaPack pack) async {}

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
    spoken.add(text);
    final f = failWith;
    if (f != null) {
      onError?.call(f);
      return;
    }
    onDone?.call();
  }

  @override
  void pauseSpeaking() {}

  @override
  void resumeSpeaking() {}

  @override
  void stopSpeaking() {}

  @override
  void unload() {}

  @override
  Future<void> cleanTemp() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('① 朗读前洗文本 sanitizeForSpeech', () {
    test('导入书常见的控制字符 / 零宽 / BOM / 软连字符都清掉', () {
      const raw = '第一段\u0000正文\u000C还在\uFEFF继续\u00AD这里\u200B说完。';
      expect(sanitizeForSpeech(raw), '第一段 正文 还在 继续 这里 说完。');
    });

    test('MOBI 的分章标记不进朗读（否则会念出一串 @）', () {
      expect(sanitizeForSpeech('第一章@@CHAPTER@@正文。'), '第一章 正文。');
    });

    test('换行归一成单个换行（自然段边界），制表 / 全角空格 / NBSP 归一成单个半角空格', () {
      expect(sanitizeForSpeech('甲\r\n\r\n乙\u3000\u3000丙\u00A0丁\t戊'), '甲\n乙 丙 丁 戊');
    });

    test('正常中文一字不改（只洗不给引擎吃的字符）', () {
      const s = '实践是检验真理的唯一标准。［1］这句话带注释编号，显示照录。';
      expect(sanitizeForSpeech(s), s);
    });

    test('洗空了返回空串（调用方据此提示，而不是静默不响）', () {
      expect(sanitizeForSpeech('\u0000\u0001\u200B \r\n'), '');
      expect(sanitizeForSpeech(''), '');
    });
  });

  group('② 安卓：没出声必须留下可读原因', () {
    late List<MethodCall> sent;
    late bool speakResult;

    setUp(() {
      sent = <MethodCall>[];
      speakResult = true;
      native.ttsSpeakError.value = null;
      native.debugSetTtsAvailable(true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), (call) async {
        sent.add(call);
        switch (call.method) {
          case 'init':
            return {'ready': true, 'chinese': true, 'engine': 'com.google.android.tts'};
          case 'voices':
            return {'ready': true, 'chinese': true, 'voices': const []};
          case 'speak':
            return speakResult;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      native.debugSetTtsAvailable(false);
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), null);
    });

    test('送给引擎的文本已经洗过（控制字符不会原样下发）', () async {
      await native.ttsInit();
      sent.clear();
      native.ttsSpeak('导入书的\u0000第一段@@CHAPTER@@正文。', id: 'imp:a-0');
      await Future<void>.delayed(Duration.zero);
      final speak = sent.firstWhere((c) => c.method == 'speak');
      expect((speak.arguments as Map)['text'], '导入书的 第一段 正文。');
      expect(native.ttsSpeakError.value, isNull);
    });

    test('洗空了：不调引擎，而是报「没有可朗读的文字」', () async {
      await native.ttsInit();
      sent.clear();
      native.ttsSpeak('\u0000\u200B', id: 'imp:b-0');
      await Future<void>.delayed(Duration.zero);
      expect(sent.where((c) => c.method == 'speak'), isEmpty);
      expect(native.ttsSpeakError.value?.id, 'imp:b-0');
      expect(native.ttsSpeakError.value!.message, contains('没有可朗读的文字'));
    });

    test('引擎没有接下（返回 false）：记一条原因并熄灭高亮', () async {
      await native.ttsInit();
      speakResult = false;
      native.ttsSpeak('实践是检验真理的唯一标准。', id: 'imp:c-0');
      await Future<void>.delayed(Duration.zero);
      expect(native.ttsSpeakError.value?.id, 'imp:c-0');
      expect(native.ttsSpeakError.value!.message, contains('中文语音'));
      expect(native.ttsCurrent.value, isNull);
    });

    test('原生回调 failed（引擎拒读）：原因照样送到界面', () async {
      await native.ttsInit();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        'xxmz/tts',
        const StandardMethodCodec().encodeMethodCall(MethodCall('failed', {
          'id': 'imp:d-0',
          'message': '手机朗读引擎拒绝朗读这段文字（可能没装中文语音包）',
        })),
        (_) {},
      );
      expect(native.ttsSpeakError.value?.id, 'imp:d-0');
      expect(native.ttsSpeakError.value!.message, contains('拒绝朗读'));
    });
  });

  group('② 本地语音包失败也要讲出来', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      SherpaVoice.instance.debugReset();
      TtsSettings.instance.debugReset();
      native.ttsSpeakError.value = null;
      native.debugSetTtsAvailable(true);
    });

    tearDown(() {
      SherpaVoice.instance.debugReset();
      SherpaVoice.instance.debugSetBackend(SherpaBackend());
      native.debugSetTtsAvailable(false);
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
    });

    test('包载入失败 → 用户看得到「本地语音包朗读失败」', () async {
      final fake = _FakeBackend(failWith: '语音包载入失败：模型文件缺失');
      SherpaVoice.instance.debugSetBackend(fake);
      await SherpaVoice.instance.init();
      await SherpaVoice.instance.select('melo_zh_en');
      expect(SherpaVoice.instance.canSpeakOffline, isTrue,
          reason: '前置条件：已装好并使用本地语音包');

      native.ttsSpeak('导入书的一页正文。', id: 'imp:e-0');
      await Future<void>.delayed(Duration.zero);

      expect(fake.spoken.single, '导入书的一页正文。');
      expect(native.ttsSpeakError.value?.id, 'imp:e-0');
      expect(native.ttsSpeakError.value!.message, contains('本地语音包朗读失败'));
      expect(native.ttsSpeakError.value!.message, contains('模型文件缺失'));
      expect(native.ttsCurrent.value, isNull);
    });

    test('本地语音包朗读成功时不报错', () async {
      final fake = _FakeBackend();
      SherpaVoice.instance.debugSetBackend(fake);
      await SherpaVoice.instance.init();
      await SherpaVoice.instance.select('melo_zh_en');

      native.ttsSpeak('导入书的一页正文。', id: 'imp:f-0');
      await Future<void>.delayed(Duration.zero);
      expect(native.ttsSpeakError.value, isNull);
      expect(fake.spoken.single, '导入书的一页正文。');
    });
  });

  group('③ 喇叭按钮', () {
    setUp(() {
      native.ttsSpeakError.value = null;
      native.debugSetTtsAvailable(true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), (call) async {
        switch (call.method) {
          case 'init':
            return {'ready': true, 'chinese': true, 'engine': 'com.google.android.tts'};
          case 'voices':
            return {'ready': true, 'chinese': true, 'voices': const []};
          case 'speak':
            return true;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      native.debugSetTtsAvailable(false);
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), null);
    });

    testWidgets('只有控制字符的段落：点了明说「没有可朗读的文字」', (t) async {
      await native.ttsInit();
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const Scaffold(
          body: SpeakButton(text: '\u0000\u200B', id: 'imp:g-0'),
        ),
      ));
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

      await t.tap(find.byIcon(Icons.volume_up_rounded));
      await t.pump();
      expect(find.textContaining('没有可朗读的文字'), findsOneWidget);
    });

    testWidgets('引擎报错：只有「刚才那一条」弹提示', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(),
        home: const Scaffold(
          body: Column(children: [
            SpeakButton(text: '第一段正文。', id: 'imp:h-0'),
            SpeakButton(text: '第二段正文。', id: 'imp:h-1'),
          ]),
        ),
      ));
      native.ttsCurrent.value = 'imp:h-0';
      native.ttsSpeakError.value = const TtsFailure('imp:h-0', '这台手机没有可用的中文语音引擎，点喇叭不会出声');
      await t.pump();

      expect(find.textContaining('没有可用的中文语音引擎'), findsOneWidget);
      // 另一条不受影响（同页多个喇叭不会一起弹）
      native.ttsSpeakError.value = const TtsFailure('别人的 id', '不该由我提示');
      await t.pump();
      expect(find.textContaining('不该由我提示'), findsNothing);
    });
  });

  group('④ 源码门禁', () {
    final kt = File(
            'android/app/src/main/kotlin/com/weiwu/marxism_reader/MainActivity.kt')
        .readAsStringSync();
    final nativeSrc = File('lib/services/tts_native.dart').readAsStringSync();
    final reader = File('lib/screens/work_reader_screen.dart').readAsStringSync();
    final button = File('lib/widgets/speak_button.dart').readAsStringSync();

    test('原生侧接住引擎拒读并回调 failed', () {
      expect(kt, contains('TextToSpeech.ERROR'));
      expect(kt, contains('"failed"'));
    });

    test('Dart 侧有 failed 分支，且没出声都走 _failSpeak', () {
      expect(nativeSrc, contains("call.method == 'failed'"));
      expect(nativeSrc, contains('ttsSpeakError.value = TtsFailure(id, message)'));
      expect(nativeSrc, contains('final body = sanitizeForSpeech(text)'));
    });

    test('喇叭按钮：洗文本 + 提示接口', () {
      expect(button, contains('sanitizeForSpeech(stripFootnoteMarkers(body))'));
      expect(button, contains('_snack(f.message'));
    });

    test('连续朗读：收到失败就收摊并说明（不许默默翻页）', () {
      expect(reader, contains('ttsSpeakError.addListener(_onSpeakErrorChanged)'));
      expect(reader, contains('连续朗读已停止'));
    });
  });
}
