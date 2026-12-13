// D178 门禁：连续朗读「有提示音时还是会变声 / 断在半句」。
//
// 用户实报（v1.5.7 之后）：手机来信息提示时，连续朗读的声音还是会变。
// 上一版（D173）只做了两件事：开念前 `applyVoice`、跨页时重新应用。
// 但那两个动作都落在**页边界**，漏掉了页内部：
//
//   阅读器一页会被 splitForTts 切成多段、用 QUEUE_ADD 排队播（每段 <= 200 字）。
//   提示音抢走音频焦点 → 引擎可能把 setVoice 的音色丢了 → **这一页剩下的排队段
//   全用默认音念完**，下一页才被 applyVoice 恢复。听感就是「念着念着突然变了一个人，
//   过一会儿又回来」。另外被打断后引擎不会自己续播，onDone 也不来，只能等
//   阅读器的看门狗（最短 20 秒、长页可达 15 分钟）——用户听到的是「突然没声了」。
//
// 钉住四件事：
//  ① 每个分段**开口前**检查音色（onStart → ensureVoice），漂移了才重设；
//  ② 只在段界重设、且用 `engine.voice?.name` 判断，不在朗读中途无脑切音；
//  ③ 外部打断（onStop interrupted=true）从断点续播一次，且不与引擎自愈叠音；
//  ④ Dart 侧预设音色切换失败时不记「已切」，下次开念前重试。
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
  final native = readFile('lib/services/tts_native.dart');

  group('① 每个分段开口前检查音色（页内不只页边界）', () {
    test('onStart 里先记时刻、再检音色', () {
      final onStart = slice(kt, 'override fun onStart(utteranceId: String?)',
          'override fun onDone(utteranceId: String?)');
      final iStart = onStart.indexOf('lastStartMs = SystemClock.uptimeMillis()');
      final iVoice = onStart.indexOf('ensureVoice()');
      expect(iStart, greaterThan(0), reason: '被打断续播要靠这个时刻判断「有没有自己恢复」');
      expect(iVoice, greaterThan(iStart), reason: '段界守护必须挂在 onStart 里，否则页内剩余段没人管');
    });

    test('重设音色的入口只有 ensureVoice（不是每段都硬切）', () {
      final ensure = slice(kt, 'private fun ensureVoice()', '/**');
      expect(ensure, contains('if (!ready || voiceName == null) return'),
          reason: '没选过音色时不能 setVoice(null) 把用户设置抹掉');
      expect(ensure, contains('if (!voiceDrifted()) return'),
          reason: '每段都无脑 setVoice 会在朗读中途切音 —— 那正是「变声」本身');
      expect(ensure, contains('applyVoice(voiceName ?: "")'));
    });

    test('漂移判断读的是引擎实际音色', () {
      final drifted = slice(kt, 'private fun voiceDrifted()', '/**');
      expect(drifted, contains('tts?.voice?.name'),
          reason: '拿自己记的 voiceName 比是自己跟自己比，永远不漂移');
      expect(drifted, contains('return cur != want'));
    });
  });

  group('② 外部打断：恢复音色 + 从断点续播', () {
    test('接管 onStop，且只认 interrupted=true', () {
      expect(kt, contains('override fun onStop(utteranceId: String?, interrupted: Boolean)'));
      final onStop = slice(kt, 'override fun onStop(utteranceId: String?',
          'override fun onError(utteranceId: String?)');
      expect(onStop, contains('if (!interrupted) return'),
          reason: '我们自己的 stop()/pause() 也会走 onStop，认了就会自己跟自己对打');
    });

    test('续播要等提示音过去，且有防叠音的三道闸', () {
      final resume =
          slice(kt, 'private fun resumeAfterInterruption(', '/** 惰性初始化');
      expect(resume, contains('if (speakSeq != seq) return@postDelayed'),
          reason: '延迟窗口里用户可能已停止/换页/继续，任务代数变了就不能再补念');
      expect(resume, contains('if (lastUtteranceId != expectedId) return@postDelayed'),
          reason: '等待期间用户已经停止/换页，就不能再补念');
      expect(resume, contains('if (lastStartMs >= stopMs) return@postDelayed'),
          reason: '引擎自己已经接着念了还补一次，就是两路声音叠在一起');
      expect(resume, contains('speakNow(remaining, id, currentRate)'));
      expect(kt, contains('private val interruptionResumeDelayMs = 350L'));
    });

    test('断点只重念「还没念完的那一段」，不重念整页', () {
      final resume =
          slice(kt, 'private fun resumeAfterInterruption(', '/** 惰性初始化');
      expect(resume, contains('val from = speakingIndex.coerceIn(0, chunks.size - 1)'));
      expect(resume, contains('chunks.drop(from).joinToString("")'));
    });

    test('D173 的「开口前先切音」仍在（没被这版改回去）', () {
      final speak = slice(kt, 'private fun speakNow(', 'private fun clearPaused');
      final iVoice = speak.indexOf('applyVoice(voiceName ?: "")');
      // D286 把它挪进了分批投喂的 enqueueBatch：speakNow → enqueueBatch → engine.speak，
      // 同一通道 FIFO 的保证不变，门禁跟着认调用点。
      final iStack = speak.indexOf('enqueueBatch(engine, id, params)');
      expect(iVoice, greaterThan(0));
      expect(iVoice, lessThan(iStack), reason: 'setVoice 必须排在 speak 之前（同通道 FIFO）');
    });
  });

  group('③ Dart 侧：切音失败不记「已切」', () {
    test('只有 ok == true 才记 _appliedSlot，失败下次开念前重试', () {
      final fn = slice(
          native, 'Future<void> _switchSlotVoice(', '/// 进行中的语音包切换');
      expect(fn, contains('if (ok == true)'));
      expect(fn, contains('下一次开念前重试'),
          reason: '记下了就整个会话都回到默认音色，等于「一打断就永久变声」');
      // 失败分支之后不允许再无条件赋值（那等于把失败也当成功）
      final after = fn.substring(fn.indexOf('下一次开念前重试'));
      expect(after.contains('_appliedSlot = slot.id'), isFalse);
    });
  });
}
