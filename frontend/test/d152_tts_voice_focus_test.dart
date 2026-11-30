// D152 门禁：连续朗读时通知声打断，下一页必须重新应用语音包。
//
// 用户实报：原文界面连续播放朗读声音时，声音会突然发生变化，过段时间又恢复正常。
// 猜测是手机信息提示声打断了声音的正常生成。
//
// 根因：`MainActivity.speakNow` 每次开念前设置了语速（setSpeechRate）和音调（setPitch），
// 但**没有重新应用语音包**（applyVoice）。当通知声等打断触发音频焦点丢失时，
// Android 系统 TTS 引擎会丢掉 setVoice 的状态，下一页念的是引擎默认音色 ——
// 表现就是「声音突然变了」。等用户重新选语音包或引擎内部恢复后才变回正常。
//
// 修复：每次 speakNow 开念前重新应用语音包（applyVoice），保证通知声打断后
// 连续朗读下一页仍然是用户选好的音色。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String readFile(String path) => File(path).readAsStringSync();

String slice(String src, String from, String to) {
  final i = src.indexOf(from);
  if (i < 0) throw StateError('找不到锚点：$from');
  final j = src.indexOf(to, i);
  return j < 0 ? src.substring(i) : src.substring(i, j);
}

void main() {
  final kt = readFile(
      'android/app/src/main/kotlin/com/weiwu/marxism_reader/MainActivity.kt');

  group('每次开念前重新应用语音包（通知声打断音频焦点）', () {
    test('speakNow 里，每次开念前都要调用 applyVoice', () {
      // speakNow 是唯一开念的地方，必须重新应用语音包
      expect(kt, contains('applyVoice(voiceName ?: "")'),
          reason: 'speakNow 每次开念前都要重新应用语音包，防止打断后音色被引擎重置');
    });

    test('applyVoice 里调用 setVoice 恢复用户选的语音包', () {
      final applyVoice = slice(kt, 'private fun applyVoice(', '/** 惰性初始化');
      expect(applyVoice, contains('engine.setVoice(null)'),
          reason: '空串 = 恢复引擎默认音色，通知声打断后引擎可能丢掉状态');
      expect(applyVoice, contains('engine.setVoice(target)'),
          reason: '非空 = 恢复用户选的语音包');
    });

    test('每次开念前在 engine.stop 之前清 lastUtteranceId', () {
      // 先清再停：engine.stop() 之后可能还有迟到的 onDone，不清会错接
      final fn = slice(kt, 'private fun speakNow(', 'private fun splitForTts(');
      // 先清再停（用 \n+缩进 匹配真正的代码行，跳过注释里提到的 engine.stop()）
      final clearId = fn.indexOf('lastUtteranceId = null');
      final stopId = fn.indexOf('\n            engine.stop()');
      expect(clearId, greaterThan(-1), reason: 'speakNow 开头要先清 lastUtteranceId，再停引擎');
      expect(stopId, greaterThan(-1), reason: '找不到 engine.stop() 代码行');
      expect(clearId, lessThan(stopId),
          reason: '先清 lastUtteranceId 再停引擎，顺序不能反，否则迟到的 onDone 会错接');
    });

    test('speakNow 里，开念前重新应用语音包的顺序：先 stop 再 applyVoice', () {
      final fn = slice(kt, 'private fun speakNow(', 'private fun splitForTts(');
      final clearId = fn.indexOf('lastUtteranceId = null');
      final stopId = fn.indexOf('\n            engine.stop()');
      final voiceId = fn.indexOf('applyVoice(voiceName');
      // 清在停前
      expect(clearId, lessThan(stopId),
          reason: '先清 lastUtteranceId 再停引擎');
      // 停引擎在重新应用语音包之前
      expect(stopId, lessThan(voiceId),
          reason: '先停引擎再重新应用语音包');
    });

    test('speakNow 里，重新应用语音包在切音调之后', () {
      final fn = slice(kt, 'private fun speakNow(', 'private fun splitForTts(');
      final stopId = fn.indexOf('\n            engine.stop()');
      final rateId = fn.indexOf('engine.setSpeechRate');
      final pitchId = fn.indexOf('engine.setPitch');
      final voiceId = fn.indexOf('applyVoice(voiceName');
      // 先设语速，再设音调，最后重新应用语音包
      expect(rateId, lessThan(pitchId), reason: '先设语速再设音调');
      expect(pitchId, lessThan(voiceId), reason: '开念前要重新应用语音包');
      expect(stopId, lessThan(voiceId), reason: '先停引擎再重新应用语音包');
    });
  });
}
