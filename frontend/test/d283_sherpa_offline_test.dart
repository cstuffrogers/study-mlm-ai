// D283 本地语音包（sherpa-onnx 离线合成）的基础部件。
//
// 覆盖三件最容易悄悄坏掉、坏了又只表现为「点了不出声」的事：
//   · 型号清单的数字要自洽（总体积 = 各文件之和、模型文件名确实在文件表里）；
//   · 分句不能把句子切碎也不能无限长（切碎了语气断裂，太长了首句要等很久）；
//   · WAV 头必须是对的（头写错 MediaPlayer 直接解不开，听起来就是「没声音」）。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/services/sherpa/sherpa_packs.dart';
import 'package:marxism_reader/services/sherpa/sherpa_text.dart';
import 'package:marxism_reader/services/sherpa/sherpa_voice.dart';
import 'package:marxism_reader/services/sherpa/wav_pcm16.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('型号清单 sherpa_packs', () {
    test('id 唯一，byId 能查回来', () {
      final ids = SherpaPacks.all.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final p in SherpaPacks.all) {
        expect(SherpaPacks.byId(p.id), same(p));
      }
      expect(SherpaPacks.byId('不存在的包'), isNull);
      expect(SherpaPacks.byId(''), isNull);
    });

    test('总体积 = 各文件之和，主模型确实在文件表里', () {
      for (final p in SherpaPacks.all) {
        final sum = p.files.fold<int>(0, (a, f) => a + f.bytes);
        expect(p.bytes, sum, reason: '${p.id} 的文件字节数之和与 bytes 不一致');
        expect(p.files.map((f) => f.name), contains(p.modelFile));
        expect(p.files.map((f) => f.name), contains(p.lexicon));
        expect(p.files.map((f) => f.name), contains(p.tokens));
        // 每份文件都要有正字节数，否则下载校验会退化成「永远通过」
        for (final f in p.files) {
          expect(f.bytes, greaterThan(0), reason: '${p.id}/${f.name} 字节数不合法');
        }
      }
    });

    test('展示文案照实（音色数/体积/采样率）', () {
      expect(SherpaPacks.melo.speakersLabel, '1 个音色');
      expect(SherpaPacks.melo.rateLabel, '44.1 kHz');
      expect(SherpaPacks.fanchenC.speakersLabel, '187 个音色');
      expect(SherpaPacks.fanchenC.rateLabel, '16 kHz');
      expect(SherpaPacks.theresa.rateLabel, '22.05 kHz');
      // 804 个说话人不许被写小或写大
      expect(SherpaPacks.theresa.speakersLabel, '804 个音色');
      expect(SherpaPacks.eula.speakers, 804);
      // 体积文案按 1024² 算，且与实际文件和对得上
      expect(SherpaPacks.melo.bytes, 60479392);
      expect(SherpaPacks.melo.sizeLabel, '约 58 MB');
      expect(SherpaPacks.fanchenC.sizeMb, greaterThan(100));
    });

    test('每个型号都要写清代价（不能只讲优点）', () {
      for (final p in SherpaPacks.all) {
        expect(p.tagline.trim(), isNotEmpty);
        expect(p.cost.trim(), isNotEmpty);
        expect(p.cost.length, greaterThan(8), reason: '${p.id} 的代价写得太敷衍');
      }
      expect(SherpaPacks.licenseNote, contains('个人学习'));
    });
  });

  group('分句 sherpa_text', () {
    test('按中文句末标点断开', () {
      final r = splitSentences('第一句。第二句！第三句？');
      expect(r, <String>['第一句。', '第二句！', '第三句？']);
    });

    test('省略号与分号也算句末', () {
      final r = splitSentences('他想了想……然后说；算了。');
      expect(r.length, 3);
      expect(r.first.endsWith('……'), isTrue);
    });

    test('没有句末标点时按逗号切成不太长的段', () {
      final long = '${'这是一个很长的从句，' * 12}结束了';
      final r = splitSentences(long);
      expect(r.length, greaterThan(1));
      for (final s in r) {
        expect(s.length, lessThanOrEqualTo(kSherpaSentenceMax + 8), reason: s);
      }
      // 拼回去不能丢字（断句只加不删）
      final joined = r.join();
      expect(joined.replaceAll('\n', ''), long.replaceAll('\n', ''));
    });

    test('一句超长也必须硬切，不能让首句等太久', () {
      final s = '啊' * 400;
      final r = splitSentences(s);
      expect(r.length, greaterThan(2));
      for (final x in r) {
        expect(x.length, lessThanOrEqualTo(kSherpaSentenceHard + 4));
      }
      expect(r.join(), s);
    });

    test('空文本与纯标点没有句子', () {
      expect(splitSentences(''), isEmpty);
      expect(splitSentences('   \n\t '), isEmpty);
      expect(splitSentences('。。。？？'), isEmpty);
    });

    test('后引号跟着上一句，不要单独成句', () {
      final r = splitSentences('他说：“你好。”然后走了。');
      expect(r.length, 2);
      expect(r.first.contains('”'), isTrue);
      expect(r[1], '然后走了。');
    });

    test('均衡分块：句数/字数上限不破，短页直接合成一块', () {
      final sentences = <String>[
        '第一句。', '第二句。', '第三句。', '第四句。', '第五句。',
        '第六句。', '第七句。', '第八句。', '第九句。', '第十句。',
      ];
      final chunks = groupSentencesForTts(sentences);
      // D319：10 句超过 8 句上限 → 2 块各 5 句，不再让首句单独成块
      expect(chunks, <String>[
        '第一句。第二句。第三句。第四句。第五句。',
        '第六句。第七句。第八句。第九句。第十句。',
      ]);
      expect(chunks.every((c) => c.length <= kSherpaChunkMaxChars), isTrue);

      // 短页（<=200 字且 <=8 句）整页一块，页内不再有合成断点
      final short = groupSentencesForTts(
        splitSentences('完了。接下来是一段完整的话，用来说明后面的道理。再补一句收尾的话。'),
      );
      expect(short.length, 1);

      // 句数没到上限但字数超 200 字也要切块，每块都不能超字数上限
      final long = <String>['开头。', '${'长' * 110}。', '${'句' * 110}。'];
      final byLen = groupSentencesForTts(long);
      expect(byLen.length, 2, reason: '总量 225 字均衡切成 2 块，而不是 3 块');
      expect(byLen.every((c) => c.length <= kSherpaChunkMaxChars), isTrue);
      expect(byLen.join(), long.join());
      expect(groupSentencesForTts(const <String>[]), isEmpty);
    });

    test('D319 翻页残留的短首句不能单独成块（否则播完就等下一大块合成）', () {
      // 模拟上一页末尾被分页切断，下一页开头只剩「完了。」这种残句
      final sentences = <String>[
        '完了。',
        for (var i = 1; i <= 12; i++) '这是第$i句完整的话，用来说明一段完整的道理。',
      ];
      final chunks = groupSentencesForTts(sentences);
      expect(chunks.length, greaterThan(1));
      expect(chunks.first, isNot('完了。'),
          reason: '残留短首句必须与后文合并，不能自己占一块');
      expect(chunks.first.length, greaterThan(80),
          reason: '首块要接近目标块长，才能盖住下一块的合成时间');
      // 所有块拼起来一字不差，且不超硬上限
      expect(chunks.join(), sentences.join());
      String tailOf(String c) => c.endsWith('。') ? c.substring(0, c.length - 1) : c;
      for (final c in chunks) {
        expect(c.length, lessThanOrEqualTo(kSherpaChunkMaxChars), reason: c);
        expect(tailOf(c).split('。').length,
            lessThanOrEqualTo(kSherpaChunkMaxSentences),
            reason: c);
      }
      // 任意相邻两块长度不能相差悬殊（均衡分块）
      for (var i = 1; i < chunks.length; i++) {
        final diff = (chunks[i].length - chunks[i - 1].length).abs();
        expect(diff, lessThanOrEqualTo(60), reason: '块长应大致均衡');
      }
    });

    test('时长估算随字数增长，且带下限', () {
      expect(estimateSpeechMs(0), 400);
      expect(estimateSpeechMs(10), greaterThanOrEqualTo(400));
      expect(estimateSpeechMs(100), greaterThan(estimateSpeechMs(10)));
      // 语速加快 → 估算时长变短（播放超时兜底依赖这个单调性）
      expect(estimateSpeechMs(100, speed: 2), lessThan(estimateSpeechMs(100)));
    });
  });

  group('WAV 写出 wav_pcm16', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('xxmz_wav_test');
    });

    tearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    test('44 字节头 + PCM16 数据，采样率与长度对得上', () async {
      // 用 1600 个样本（16 kHz 下 100 ms）才能拿到正的时长
      final samples = Float32List.fromList(<double>[
        for (var i = 0; i < 1600; i++) (i % 2 == 0 ? 0.5 : -0.5),
      ]);
      samples[100] = 1.0;
      samples[101] = -1.0;
      final file = File('${dir.path}${Platform.pathSeparator}a.wav');
      final ms = writeWavPcm16(file, samples, 16000);
      final bytes = await file.readAsBytes();
      expect(bytes.length, 44 + samples.length * 2);
      expect(ms, greaterThan(50));
      expect(ms, lessThan(200));

      final hdr = ByteData.sublistView(bytes);
      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(bytes.sublist(12, 16)), 'fmt ');
      expect(String.fromCharCodes(bytes.sublist(36, 40)), 'data');
      expect(hdr.getUint32(4, Endian.little), 36 + samples.length * 2);
      expect(hdr.getUint16(20, Endian.little), 1, reason: '必须是 PCM(1)');
      expect(hdr.getUint16(22, Endian.little), 1, reason: '必须单声道');
      expect(hdr.getUint32(24, Endian.little), 16000);
      expect(hdr.getUint16(34, Endian.little), 16, reason: '必须 16 bit');
      expect(hdr.getUint32(40, Endian.little), samples.length * 2);

      // 采样值：±1 → 满量程附近，不是全零（全零 = 静音 = 「没声音」）
      final data = Int16List.sublistView(bytes, 44);
      expect(data[100], greaterThan(30000));
      expect(data[101], lessThan(-30000));
      expect(data.any((v) => v != 0), isTrue);
    });

    test('NaN / 越界不炸，钳到量程内', () async {
      final samples = Float32List.fromList(<double>[
        double.nan,
        double.infinity,
        double.negativeInfinity,
        2.5,
        -2.5,
      ]);
      final bytes = encodeWavPcm16(samples, 22050);
      final data = Int16List.sublistView(bytes, 44);
      // 不出现 NaN 转换出来的怪值：全部落在 short 范围内（Int16List 天然保证）
      expect(data.length, 5);
      expect(data[3], 32767);
      expect(data[4], -32767);
    });

    test('裁掉首尾静音但保留中间信号，整段静音原样返回', () {
      const sr = 16000;
      final samples = Float32List(sr); // 1 秒静音
      for (var i = 0; i < 1600; i++) {
        samples[4000 + i] = (i % 2 == 0) ? 0.5 : -0.5; // 中间 100ms 有声
      }
      final trimmed = trimSilenceEdges(samples, sr);
      // 有声段 1600 + 左右各 20ms 余量（320 × 2）
      expect(trimmed.length, 2240);
      expect(trimmed.any((v) => v.abs() > 0.1), isTrue);
      expect(trimmed.first.abs(), lessThan(0.01));
      expect(trimmed.last.abs(), lessThan(0.01));

      final silent = Float32List(1000);
      expect(trimSilenceEdges(silent, sr).length, 1000,
          reason: '整段静音别把它裁成 0 时长，交由上层判空报错');
      expect(trimSilenceEdges(Float32List(0), sr).length, 0);
    });

    test('空样本也写出合法头（44 字节）', () {
      final bytes = encodeWavPcm16(Float32List(0), 44100);
      expect(bytes.length, 44);
      expect(ByteData.sublistView(bytes).getUint32(40, Endian.little), 0);
    });
  });

  group('本地语音包门面 sherpa_voice', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      SherpaVoice.instance.debugReset();
      await SherpaVoice.instance.init();
    });

    tearDown(() {
      SherpaVoice.instance.debugReset();
    });

    test('非安卓宿主：不支持、也没有可用包', () {
      final v = SherpaVoice.instance;
      // 测试跑在 Windows/桌面上，没有安卓原生库
      expect(v.supported, isFalse);
      expect(v.canSpeakOffline, isFalse);
      expect(v.hasAnyPack, isFalse);
      expect(v.isInstalled('melo_zh_en'), isFalse);
      expect(v.activePack, isNull);
      expect(v.installedBytes, 0);
    });

    test('不支持时 speak 返回 false 而不是静默成功', () {
      final v = SherpaVoice.instance;
      var err = '';
      final ok = v.speak('你好', onError: (String m) => err = m);
      expect(ok, isFalse);
      expect(err, isNotEmpty);
      expect(v.speaking.value, isFalse);
    });

    test('不支持时下载给出可读的中文原因，不留半截进度', () async {
      final v = SherpaVoice.instance;
      await v.download(SherpaPacks.melo);
      expect(v.lastError.value, contains('不支持'));
      expect(v.progressOf('melo_zh_en'), isNull);
      expect(v.downloading, isFalse);
    });

    test('select 一个没下载的包不会把设置改掉', () async {
      final v = SherpaVoice.instance;
      await v.select('melo_zh_en');
      expect(v.activeId, isEmpty);
      expect(v.canSpeakOffline, isFalse);
      expect(v.lastError.value, contains('还没下载'));
    });

    test('预览没装的包是空操作，不报错也不出声', () async {
      final v = SherpaVoice.instance;
      await v.preview('theresa', 3);
      expect(v.speaking.value, isFalse);
    });

    test('清空临时音频在非安卓宿主上是空操作', () async {
      await SherpaVoice.instance.cleanTempAudio();
      expect(SherpaVoice.instance.lastError.value, isEmpty);
    });
  });
}
