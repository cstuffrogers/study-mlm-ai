// D286 门禁：导入的书朗读**静默无声**不许再发生，至少不能「没声音也没原因」。
//
// 用户实报（装了 1.7.23 之后）：「还是没有声音」，三问定位为
// ①安卓 App ②点喇叭后**图标一直亮着、一句声音都没有、也没任何提示**
// ③原著有声、只有导入的书没声。
//
// D285 修的是「引擎拒读要报错」（speak 返回 ERROR）。这一轮是**成功路径上的静默**：
// 引擎收下了任务，之后既不开口也不报错，界面只能一直亮着喇叭。
// 原因链（都在这条路上，原著走不到）：
//  ① 导入书正文带 emoji / 私用区字形 / 数学符号 / 带圈数字 / 非 BMP 汉字，
//     引擎念不出来，整段哑掉（`speak()` 依然返回成功）；
//  ② 一页导入书上万字 → 上百段一起塞进宿主队列，个别引擎整队丢弃；
//  ③ 本地语音包一句 wav 都没合成出来（内存不足 / 包不完整）、合成线程没起来、
//     或 MediaPlayer 打不开 wav 时，旧代码只是「跳过这一句」，一句不剩就成了整页静音。
//
// 钉住：
//  ① 清洗阶段把「引擎念不出来」的字符换成空格（正常中文标点一字不动）；
//  ② 系统引擎接任务后 8 秒没开口 → 报「接了任务却没出声」并熄灭图标；
//     引擎真开口（原生 started）→ 不许误报；
//  ③ 本地语音包：合成超时 / 线程没起来 / 连续两句播不出来，都要报错；
//  ④ 原生侧分批投喂 + 开口回报 + 失败如实上报（源码门禁）；
//  ⑤ 用户能自查：语音包设置页有「朗读诊断」，记录不含正文，只有字数与结果。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_progress.dart';
import 'package:marxism_reader/services/sherpa/sherpa_voice.dart';
import 'package:marxism_reader/services/sherpa/sherpa_backend.dart';
import 'package:marxism_reader/services/tts_diag.dart';
import 'package:marxism_reader/services/tts_native.dart' as native;
import 'package:marxism_reader/services/tts_settings.dart';
import 'package:marxism_reader/utils/speech_text.dart';

/// 「合成一句都吐不出来」的本地语音包后端（D286 ③ 的三种静音之一）。
class _SilentBackend implements SherpaBackend {
  _SilentBackend({this.error});

  final String? error;
  final List<String> spoken = <String>[];

  @override
  bool get supported => true;

  @override
  bool get engineLoaded => false;

  @override
  Future<Set<String>> scanInstalled(List<SherpaPack> packs) async =>
      packs.map((p) => p.id).toSet();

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
  Future<SherpaPack?> importPack({void Function(String status)? onStatus}) async => null;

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
    final e = error;
    if (e != null) onError?.call(e);
    // 注意：不给 e 时**故意什么回调都不给**，模拟「引擎收下任务就没下文」。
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

  group('① 念不出来的字符不进朗读（否则整段哑掉）', () {
    test('emoji / 私用区字形 / 数学符号 / 带圈数字 / 非 BMP 汉字 → 空格', () {
      const raw = '实践\u{1F600}是检验\uE000真理\u2200的唯一\u2460标准\u{20BB7}。';
      final out = sanitizeForSpeech(raw);
      expect(out, '实践 是检验 真理 的唯一 标准 。');
      expect(out.contains('\u{1F600}'), isFalse);
      expect(out.contains('\uE000'), isFalse);
    });

    test('正常中文与常用标点一字不动（含全角括号与顿号）', () {
      const s = '第五章 思想和范畴：物质、意识（第一性），以及“实践”的作用——完。［1］';
      expect(sanitizeForSpeech(s), s);
    });

    test('清洗结果里不留私用区 / 非 BMP 字符', () {
      final out = sanitizeForSpeech('甲\uE123乙\u{1F4D8}丙');
      for (final r in out.runes) {
        expect(r < 0xE000 || r > 0xF8FF, isTrue, reason: '私用区残留');
        expect(r <= 0xFFFF, isTrue, reason: '非 BMP 残留');
      }
    });
  });

  group('② 系统引擎接了任务却没开口 → 报错并熄灯', () {
    late List<MethodCall> sent;

    setUp(() {
      sent = <MethodCall>[];
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
      native.debugSetTtsAvailable(true);
      native.debugSetOpenWatchdogDelay(const Duration(milliseconds: 40));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), (call) async {
        sent.add(call);
        switch (call.method) {
          case 'init':
            return {'ready': true, 'chinese': true, 'engine': 'com.google.android.tts'};
          case 'voices':
            return {'ready': true, 'chinese': true, 'voices': const []};
          case 'speak':
            return true; // 引擎说「收下了」，之后就什么都不做
          default:
            return null;
        }
      });
    });

    tearDown(() {
      native.debugSetTtsAvailable(false);
      native.debugSetOpenWatchdogDelay(const Duration(seconds: 8));
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), null);
    });

    Future<void> sendStarted(String id) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        'xxmz/tts',
        const StandardMethodCodec().encodeMethodCall(MethodCall('started', id)),
        (_) {},
      );
    }

    test('8 秒没开口：报「接了任务却没出声」，图标不再常亮', () async {
      await native.ttsInit();
      native.ttsSpeak('导入书的一整段正文。', id: 'imp:book1-3-8');
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(native.ttsSpeakError.value?.id, 'imp:book1-3-8');
      expect(native.ttsSpeakError.value!.message, contains('没出声'));
      expect(native.ttsCurrent.value, isNull, reason: '图标必须熄灭，否则用户以为在念');
    });

    test('引擎开口（started）之后不报错', () async {
      await native.ttsInit();
      native.ttsSpeak('导入书的一整段正文。', id: 'imp:book1-3-9');
      // speak 是异步发出去的，等它到通道再发 started
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sendStarted('imp:book1-3-9');
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(native.ttsSpeakError.value, isNull);
      expect(native.ttsCurrent.value, 'imp:book1-3-9');
      native.ttsStop();
    });

    test('念完（done）之后也不报错，且看门狗已撤', () async {
      await native.ttsInit();
      native.ttsSpeak('导入书的一整段正文。', id: 'imp:book1-3-10');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        'xxmz/tts',
        const StandardMethodCodec().encodeMethodCall(MethodCall('done', 'imp:book1-3-10')),
        (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(native.ttsSpeakError.value, isNull);
    });
  });

  group('③ 本地语音包静默也要报错', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      SherpaVoice.instance.debugReset();
      TtsSettings.instance.debugReset();
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
      native.debugSetTtsAvailable(true);
    });

    tearDown(() {
      SherpaVoice.instance.debugReset();
      SherpaVoice.instance.debugSetBackend(SherpaBackend());
      TtsSettings.instance.debugReset();
      native.debugSetTtsAvailable(false);
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
    });

    test('本地包合成报错：原因送到界面（不静音）', () async {
      SherpaVoice.instance.debugSetBackend(_SilentBackend(error: '语音包还没载入'));
      await SherpaVoice.instance.init();
      await SherpaVoice.instance.select(SherpaPacks.melo.id);

      native.ttsSpeak('导入书的一整段正文。', id: 'imp:book2-0-1');
      await Future<void>.delayed(Duration.zero);

      expect(native.ttsSpeakError.value?.id, 'imp:book2-0-1');
      expect(native.ttsSpeakError.value!.message, contains('本地语音包朗读失败'));
      expect(native.ttsCurrent.value, isNull);
    });
  });

  group('④ 原生 / 合成侧源码门禁', () {
    final kt = File('android/app/src/main/kotlin/com/weiwu/marxism_reader/MainActivity.kt')
        .readAsStringSync();
    final engine = File('lib/services/sherpa/sherpa_engine.dart').readAsStringSync();
    final dart = File('lib/services/tts_native.dart').readAsStringSync();
    final settings = File('lib/screens/tts_settings_screen.dart').readAsStringSync();

    test('分批投喂：长文不再一次塞满宿主队列', () {
      expect(kt, contains('private fun enqueueBatch('));
      expect(kt, contains('private val ttsBatchSize'));
      expect(kt, contains('private fun continueQueue('));
      expect(kt, contains('if (continueQueue(utteranceId)) return'));
    });

    test('真开口才回报 started（Dart 侧据此撤看门狗）', () {
      expect(kt, contains('invokeMethod("started", taskId)'));
      expect(dart, contains("call.method == 'started'"));
      expect(dart, contains('_armOpenWatchdog(id)'));
      expect(dart, contains('_cancelOpenWatchdog()'));
    });

    test('notifyFailed 不再冒充「念完了」', () {
      final m = RegExp(r'private fun notifyFailed[\s\S]*?\r?\n    \}').firstMatch(kt);
      expect(m, isNotNull);
      final body = m!.group(0)!;
      expect(body, contains('"failed"'));
      expect(body, isNot(contains('notifyDone')));
    });

    test('本地语音包：合成超时 / 线程没起来 / 连续两句播不出来都报错', () {
      expect(engine, contains('Timer? stall'));
      expect(engine, contains('本地语音包合成超时'));
      expect(engine, contains('语音合成线程没起来'));
      expect(engine, contains('_playFailed'));
      expect(engine, contains('放不出声音'));
    });

    test('语音包设置页有「朗读诊断」（用户能自己把证据拿出来）', () {
      expect(settings, contains('朗读诊断'));
      expect(settings, contains('ttsDiagLines()'));
      expect(settings, contains('ttsDiagTick'));
    });
  });

  group('⑤ 诊断记录只说事实、不含正文', () {
    setUp(() {
      ttsDiagClear();
      native.ttsSpeakError.value = null;
      native.ttsCurrent.value = null;
      native.debugSetTtsAvailable(true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), (call) async {
        switch (call.method) {
          case 'init':
            return {'ready': true, 'chinese': true, 'engine': 'com.google.android.tts'};
          case 'voices':
            return {'ready': true, 'chinese': true, 'voices': const []};
          case 'speak':
            return false;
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

    test('记下走哪条路 / 多少字 / 结果，不记原文', () async {
      await native.ttsInit();
      ttsDiagClear();
      native.ttsSpeak('这是一段不该出现在诊断里的正文。', id: 'imp:book3-0-0');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final lines = ttsDiagLines();
      expect(lines, isNotEmpty);
      expect(lines.any((l) => l.contains('speak id=imp:book3-0-0')), isTrue);
      expect(lines.any((l) => l.contains('系统引擎')), isTrue);
      expect(lines.any((l) => l.contains('失败')), isTrue);
      expect(lines.any((l) => l.contains('不该出现在诊断里')), isFalse,
          reason: '诊断里绝不许出现书里的正文');

      ttsDiagClear();
      expect(ttsDiagLines(), isEmpty);
    });
  });
}
