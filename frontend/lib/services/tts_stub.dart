// 非 Web 平台空实现（保证跨平台编译通过）。
import 'package:flutter/foundation.dart';

import 'tts_failure.dart';
import 'tts_settings.dart';

final ValueNotifier<String?> ttsCurrent = ValueNotifier<String?>(null);

/// 空实现恒为 false（与 Web/原生实现保持 API 一致）。
final ValueNotifier<bool> ttsNeuralFailed = ValueNotifier<bool>(false);

/// 与原生/Web 实现保持 API 一致（空实现永不就绪）
final ValueNotifier<int> ttsReadyTick = ValueNotifier<int>(0);

/// 空实现恒为 null（与 Web/原生实现保持 API 一致）。
final ValueNotifier<TtsFailure?> ttsSpeakError = ValueNotifier<TtsFailure?>(null);


Future<void> ttsInit() async {}

bool ttsAvailable() => false;
bool ttsHasChineseVoice() => false;
bool ttsVoicesLoaded() => false;
bool ttsNeuralReady() => false;
bool ttsOfflineReady() => false;
bool ttsNeedsPackHint() => false;
Future<List<TtsVoiceOption>> ttsListVoices() async =>
    const <TtsVoiceOption>[];
Future<bool> ttsSetVoice(String name) async => false;
void ttsSpeak(
  String text, {
  String id = '__default__',
  double rate = 1.0,
  void Function()? onDone,
}) {}
void ttsPrefetch(String text, {double rate = 1.0}) {}
void ttsStop() {}
void ttsPause() {}
void ttsResume() {}
void ttsSetBackgroundKeepAlive(bool on) {}
