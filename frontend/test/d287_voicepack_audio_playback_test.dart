// D287 门禁：本地语音包的「播不出来」不许再只说一句含糊话，且要有兜底播放器。
//
// 用户实报（装了 1.7.24 之后，这次终于报出来了）：
//   连续朗读已停止：本地语音包朗读失败：本地语音包放不出声音（手机的音频播放器打不开这段音频）
//
// 1.7.24 把「静默」修成了「有提示」，提示又指向真正的病根：原生 `playSherpaAudio`
// 只走 MediaPlayer + setDataSource(wav)，个别机型/ROM 的 media 框架解不开 WAV 容器，
// `prepare()` 抛异常 → 每句都 false → 整页哑掉。
//
// 钉住（D287）：
//  ① 原生首选 AudioTrack 直接喂 PCM16（不经过容器解封装），MediaPlayer 只做兜底；
//  ② 两者都失败时把原因带回 Dart，用户看到的是「本地语音包放不出声音：手机…」而不是空的括号；
//  ③ 兜底播放器中途报错回 `failed`（不许再伪装成 `done` 混过去）；
//  ④ Dart 侧回执解析兼容老版本的 true/false 与新的 {ok, reason}；
//  ⑤ wav 头部口径：Dart 写出去的偏移 = 原生读的偏移（两边谁也不许单方面改）。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/services/sherpa/sherpa_engine.dart';
import 'package:marxism_reader/services/sherpa/wav_pcm16.dart';

void main() {
  group('④ 原生播放回执解析（兼容新旧原生）', () {
    test('新原生：ok 为 true 即算播起来，原因被丢掉', () {
      final out = parsePlayResult(<String, Object?>{
        'ok': true,
        'engine': 'audiotrack',
        'detail': 'audiotrack unavailable',
      });
      expect(out.ok, isTrue);
      expect(out.reason, isEmpty);
    });

    test('新原生：失败时带回中文原因', () {
      final out = parsePlayResult(<String, Object?>{
        'ok': false,
        'reason': '手机的音频播放器放不出这段语音',
        'detail': 'mediaplayer: IllegalStateException: prepare',
      });
      expect(out.ok, isFalse);
      expect(out.reason, '手机的音频播放器放不出这段语音');
      // 技术细节不许漏进用户看的那句话
      expect(out.reason, isNot(contains('IllegalStateException')));
    });

    test('老原生（bool）与异常值都不崩', () {
      expect(parsePlayResult(true).ok, isTrue);
      expect(parsePlayResult(false).ok, isFalse);
      expect(parsePlayResult(false).reason, isEmpty);
      expect(parsePlayResult(null).ok, isFalse);
      expect(parsePlayResult('weird').ok, isFalse);
      // 原因里只有空白 = 当没给
      expect(parsePlayResult(<String, Object?>{'ok': false, 'reason': '  '}).reason, isEmpty);
    });
  });

  group('③ 源码门禁：原生播放器与 Dart 侧口径', () {
    final kt = File('android/app/src/main/kotlin/com/weiwu/marxism_reader/MainActivity.kt')
        .readAsStringSync();
    final engine = File('lib/services/sherpa/sherpa_engine.dart').readAsStringSync();

    test('首选 AudioTrack 喂裸 PCM，MediaPlayer 只做兜底', () {
      expect(kt, contains('import android.media.AudioTrack'));
      expect(kt, contains('private fun playWithAudioTrack('));
      expect(kt, contains('AudioTrack.MODE_STATIC'));
      expect(kt, contains('AudioFormat.ENCODING_PCM_16BIT'));
      expect(kt, contains('private fun playWithMediaPlayer('));
      // AudioTrack 拿到 PCM 后先开播，再交给兜底
      expect(kt, contains('track.write(pcm, 0, pcm.size)'));
      expect(kt, contains('track.play()'));
      final m = RegExp(r'private fun playSherpaAudio[\s\S]*?\r?\n    \}').firstMatch(kt);
      expect(m, isNotNull);
      final body = m!.group(0)!;
      final audio = body.indexOf('playWithAudioTrack');
      final media = body.indexOf('playWithMediaPlayer');
      expect(audio, greaterThan(-1));
      expect(media, greaterThan(audio), reason: 'AudioTrack 必须排在 MediaPlayer 前面');
    });

    test('播不出来要说原因：原生回 {ok, reason, detail}，不再只回 bool', () {
      expect(kt, contains('"reason" to "手机的音频播放器放不出这段语音"'));
      expect(kt, contains('"detail" to'));
      // 旧的 `catch (e: Exception) { false }` 那种「吞掉异常」的写法不许回来
      expect(kt, contains('private fun describeError('));
    });

    test('兜底播放器中途报错回 failed，不许伪装成 done', () {
      final m = RegExp(r'private fun playWithMediaPlayer[\s\S]*?\r?\n    \}')
          .firstMatch(kt);
      expect(m, isNotNull);
      final body = m!.group(0)!;
      expect(body, contains('"failed"'));
      final err = body.indexOf('setOnErrorListener');
      expect(err, greaterThan(-1));
      final tail = body.substring(err);
      expect(tail, isNot(contains('"done"')));
    });

    test('Dart 侧：失败的句子会带上原生原因', () {
      expect(engine, contains("call.method == 'failed'"));
      expect(engine, contains('parsePlayResult'));
      expect(engine, contains("'本地语音包放不出声音"));
      expect(engine, contains(r'：$reason'));
    });
  });

  group('⑤ wav 头部口径：Dart 写的偏移 = 原生（AudioTrack）读的偏移', () {
    // 原生 playWithAudioTrack 里读的是这四处 + 数据区从 44 字节开始：
    //   ascii[0..4) == "RIFF"、ascii[8..12) == "WAVE"、短整型 22=声道、24=采样率、34=位深。
    test('44 字节标准头：声道 1、位深 16、数据区紧接在 44 字节后', () {
      final samples = Float32List.fromList(<double>[0.0, 0.5, -0.5, 1.0, -1.0]);
      const rate = 22050;
      final bytes = encodeWavPcm16(samples, rate);
      final view = ByteData.view(bytes.buffer);
      String ascii(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));

      expect(ascii(0), 'RIFF');
      expect(ascii(8), 'WAVE');
      expect(ascii(12), 'fmt ');
      expect(ascii(36), 'data');
      expect(view.getUint16(20, Endian.little), 1, reason: 'PCM');
      expect(view.getUint16(22, Endian.little), 1, reason: '原生读的声道偏移 22');
      expect(view.getUint32(24, Endian.little), rate, reason: '原生读的采样率偏移 24');
      expect(view.getUint16(34, Endian.little), 16, reason: '原生读的位深偏移 34');
      expect(view.getUint32(40, Endian.little), bytes.length - 44,
          reason: 'data 块长度 = 文件长度 − 44');
      expect(bytes.length, 44 + samples.length * 2);
    });

    test('写文件后长度对得上（AudioTrack 的 pcmLen = 文件长度 − 44）', () {
      final dir = Directory.systemTemp.createTempSync('d287_wav_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}${Platform.pathSeparator}a.wav');
      final ms = writeWavPcm16(f, Float32List.fromList(<double>[0.1, 0.2, 0.3]), 16000);
      final len = f.lengthSync();
      expect(len, 44 + 3 * 2);
      expect(f.readAsBytesSync().sublist(0, 4), <int>[0x52, 0x49, 0x46, 0x46]);
      // 3 个采样 @16k ≈ 0.19ms，四舍五入到 0
      expect(ms, (3 * 1000 / 16000).round());
    });
  });
}
