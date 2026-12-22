// D291 门禁：原文页「自动连续发声」必须能暂停（内置原著与导入书籍同一套原文页）。
//
// 用户实报：连续朗读中点暂停没有用，声音照旧、还会自己接着翻页。
// 病根：暂停只照会了系统 TTS 引擎，本地语音包（sherpa）那条路的 `ttsPause/ttsResume`
// 是空门面——原生 `xxmz/audio` 只有 play/stop，没有 pause/resume，于是
// 「UI 显示已暂停，声音还在念，念完 onDone 又自动翻下一页」。
// 修法：
//  ① 原生 `xxmz/audio` 增加 pause/resume：AudioTrack.pause/play 与 MediaPlayer.pause/start；
//  ② SherpaEngine 暂停时取消兜底超时、禁止推进/开播，继续时从暂停处接上；
//  ③ ttsPause/ttsResume 按当前发声路径分流：本地语音包走 SherpaVoice.pause/resume，
//     系统引擎照旧走 xxmz/tts；
//  ④ 原文页的暂停/继续按钮沿用已有接线（内置/导入书都打开同一个 WorkReaderScreen）。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/services/sherpa/sherpa_backend.dart';
import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_progress.dart';
import 'package:marxism_reader/services/sherpa/sherpa_voice.dart';
import 'package:marxism_reader/services/tts_native.dart' as native;
import 'package:marxism_reader/services/tts_settings.dart';

String readFile(String p) => File(p).readAsStringSync();

String slice(String src, String from, String to) {
  final i = src.indexOf(from);
  expect(i, greaterThan(-1), reason: '找不到锚点：$from');
  final j = src.indexOf(to, i);
  return j < 0 ? src.substring(i) : src.substring(i, j);
}

/// 本地语音包假后端：收下朗读不回 done（保持 speaking=true，模拟正在念）。
class _HoldBackend implements SherpaBackend {
  _HoldBackend();

  final Set<String> installed = const <String>{'melo_zh_en'};
  final List<String> spoken = <String>[];
  final List<int> events = <int>[]; // 1=pause 2=resume 3=stop
  void Function()? _done;

  @override
  bool get supported => true;

  @override
  bool get engineLoaded => false;

  @override
  Future<Set<String>> scanInstalled(List<SherpaPack> packs) async => installed;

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
    _done = onDone; // 故意不回调：模拟正在朗读
  }

  void finish() => _done?.call();

  @override
  void pauseSpeaking() => events.add(1);

  @override
  void resumeSpeaking() => events.add(2);

  @override
  void stopSpeaking() => events.add(3);

  @override
  void unload() {}

  @override
  Future<void> cleanTemp() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SherpaVoice.instance.debugReset();
    TtsSettings.instance.debugReset();
    native.ttsCurrent.value = null;
    native.ttsSpeakError.value = null;
    native.debugSetTtsAvailable(true);
  });

  tearDown(() {
    SherpaVoice.instance.debugReset();
    SherpaVoice.instance.debugSetBackend(SherpaBackend());
    native.debugSetTtsAvailable(false);
    native.ttsCurrent.value = null;
    native.ttsSpeakError.value = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), null);
  });

  group('① 本地语音包路径：暂停/继续真的送到 SherpaVoice', () {
    test('暂停停住本地语音包、不熄 ttsCurrent（否则连续朗读会误判被停止）', () async {
      final fake = _HoldBackend();
      SherpaVoice.instance.debugSetBackend(fake);
      await SherpaVoice.instance.init();
      await SherpaVoice.instance.select('melo_zh_en');
      expect(SherpaVoice.instance.canSpeakOffline, isTrue);

      native.ttsSpeak('原文第一页正文。', id: 'reader-auto-某书-0');
      await Future<void>.delayed(Duration.zero);
      expect(fake.spoken, isNotEmpty);
      expect(SherpaVoice.instance.speaking.value, isTrue);

      native.ttsPause();
      expect(fake.events, [1], reason: '暂停必须调到本地语音包');
      expect(native.ttsCurrent.value, 'reader-auto-某书-0',
          reason: '暂停不是停止，连续朗读状态条与进度要保留');

      native.ttsResume();
      expect(fake.events, [1, 2], reason: '继续必须调到本地语音包');

      native.ttsStop();
      expect(fake.events, [1, 2, 3]);
      expect(SherpaVoice.instance.speaking.value, isFalse);
    });

    test('系统引擎还没初始化也不影响暂停本地语音包', () async {
      final fake = _HoldBackend();
      SherpaVoice.instance.debugSetBackend(fake);
      await SherpaVoice.instance.init();
      await SherpaVoice.instance.select('melo_zh_en');

      native.ttsSpeak('原文正文。', id: 'reader-auto-某书-1');
      await Future<void>.delayed(Duration.zero);
      native.ttsPause();
      native.ttsResume();
      expect(fake.events, [1, 2]);
    });

    test('SherpaVoice.pause/resume 只在确实在念时转发', () async {
      final fake = _HoldBackend();
      SherpaVoice.instance.debugSetBackend(fake);
      await SherpaVoice.instance.init();
      await SherpaVoice.instance.select('melo_zh_en');

      SherpaVoice.instance.pause();
      SherpaVoice.instance.resume();
      expect(fake.events, isEmpty, reason: '没在念时暂停/继续不该乱发');

      native.ttsSpeak('原文正文。', id: 'reader-auto-某书-2');
      await Future<void>.delayed(Duration.zero);
      SherpaVoice.instance.pause();
      SherpaVoice.instance.resume();
      expect(fake.events, [1, 2]);
    });
  });

  group('② 系统 TTS 路径：暂停/继续仍走 xxmz/tts，不被本地语音包分支截走', () {
    late List<String> calls;
    late Map<String, Object?> speakArgs;

    setUp(() {
      calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'init':
            return {'ready': true, 'chinese': true, 'engine': 'com.google.android.tts'};
          case 'voices':
            return {'ready': true, 'chinese': true, 'voices': const []};
          case 'speak':
            speakArgs = (call.arguments as Map).cast<String, Object?>();
            return true;
          default:
            return null;
        }
      });
    });

    test('没有本地语音包时暂停/继续发往系统引擎通道', () async {
      await native.ttsInit();
      calls.clear();
      native.ttsSpeak('原文正文。', id: 'reader-auto-某书-3');
      await Future<void>.delayed(Duration.zero);
      expect(speakArgs['id'], 'reader-auto-某书-3');

      native.ttsPause();
      native.ttsResume();
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((m) => m == 'pause'), isNotEmpty);
      expect(calls.where((m) => m == 'resume'), isNotEmpty);
    });
  });

  group('③ 源码接线门禁（原生 + 引擎 + 页面）', () {
    test('原生 xxmz/audio 支持 pause/resume，且真的暂停 AudioTrack 与 MediaPlayer', () {
      final kt = readFile(
          'android/app/src/main/kotlin/com/weiwu/marxism_reader/MainActivity.kt');
      final ch = slice(kt, 'val audioCh = MethodChannel', '// ---- 从文件导入语音包');
      expect(ch, contains('"pause" ->'));
      expect(ch, contains('"resume" ->'));

      final pause = slice(kt, 'private fun pauseSherpaAudio()', 'private fun resumeSherpaAudio()');
      expect(pause, contains('track.pause()'));
      expect(pause, contains('p.pause()'));

      final resume = slice(kt, 'private fun resumeSherpaAudio()', 'private fun stopSherpaAudio()');
      expect(resume, contains('track.play()'));
      expect(resume, contains('p.start()'));
    });

    test('SherpaEngine 暂停时取消兜底超时，暂停中不推进、不开播', () {
      final eng = readFile('lib/services/sherpa/sherpa_engine.dart');
      expect(eng, contains('Future<bool> pause() async'));
      expect(eng, contains('Future<void> resume() async'));
      expect(eng, contains("invokeMethod<bool>('pause')"));
      expect(eng, contains("invokeMethod<bool>('resume')"));

      final pause = slice(eng, 'Future<bool> pause() async', 'Future<void> resume() async');
      expect(pause, contains('t.safety?.cancel()'));
      expect(pause, contains('t.paused = true'));

      final play = slice(eng, 'void _playNext(_Task t)', 'void _armSafety(');
      expect(play, contains('t.paused'));
      final arm = slice(eng, 'void _armSafety(', '/// 一句没播起来');
      expect(arm, contains('t.paused'), reason: '兜底超时不能在暂停期间推进');
      final advance = slice(eng, 'void _advance(_Task t)', 'void _finish(_Task t');
      expect(advance, contains('t.paused'), reason: '暂停中不许推进到下一句');
    });

    test('ttsPause/ttsResume 按当前发声路径分流到本地语音包', () {
      final src = readFile('lib/services/tts_native.dart');
      final pause = slice(src, 'void ttsPause()', 'void ttsResume()');
      expect(pause, contains('SherpaVoice.instance.speaking.value'));
      expect(pause, contains('SherpaVoice.instance.pause()'));
      expect(pause, contains("invokeMethod<void>('pause')"));
      final resume = slice(src, 'void ttsResume()', 'void ttsPrefetch(');
      expect(resume, contains('SherpaVoice.instance.resume()'));
      expect(resume, contains("invokeMethod<void>('resume')"));
    });

    test('原文页暂停按钮暂停/继续分别调 ttsPause/ttsResume，且不丢状态条', () {
      final reader = readFile('lib/screens/work_reader_screen.dart');
      final toggle = slice(reader, 'void _toggleAutoPause()', 'void _onTtsFailedChanged()');
      expect(toggle, contains('ttsPause()'));
      expect(toggle, contains('ttsResume()'));
      expect(toggle, contains('_armAutoWatchdog'));
      expect(toggle, contains('_autoPaused = true'));
    });
  });
}
