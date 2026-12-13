// D288（2026-12-13）：导入的书点喇叭没声音，原著正常。
//
// 两条硬证据只能靠源码钉死：
//   ① 临时 wav 的文件名不许掺任务 id（导入书的 id 里带 `imp:` 冒号）；
//   ② 开念前不许再「异步删整个临时目录」（会删掉刚落地的新 wav）。
// 再加两条「失败必须能带走」的口径：自检入口、失败原因可复制。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/services/sherpa/sherpa_engine.dart';

String _read(String rel) => File(rel).readAsStringSync();

void main() {
  group('D288 临时 wav 文件名', () {
    test('只用 ASCII 任务号 + 句号，绝不掺任务 id', () {
      final p = sherpaWavPath(Directory('/tmp/tts'), 42, 3);
      expect(p.endsWith('/tts_42_3.wav') || p.endsWith(r'\tts_42_3.wav'), isTrue);
      expect(p.contains(':'), isFalse);
      expect(p.contains('#'), isFalse);
      // 全部落在 ASCII 可见字符里（个别 ROM 的播放器对非 ASCII 名字不友好）
      expect(p.runes.every((r) => r >= 0x20 && r < 0x7f), isTrue);
    });

    test('引擎发合成任务时用的是它', () {
      final src = _read('lib/services/sherpa/sherpa_engine.dart');
      expect(src.contains('sherpaWavPath(t.wavDir, t.seq, i)'), isTrue,
          reason: '临时 wav 路径必须经过 sherpaWavPath');
      expect(src.contains("t.id.replaceAll('#', '_')"), isFalse,
          reason: '任务 id 不许拼进文件名（导入书的 imp: 冒号）');
    });
  });

  group('D288 清理不再和新 wav 撞车', () {
    test('引擎按任务号只清别人的文件', () {
      final src = _read('lib/services/sherpa/sherpa_engine.dart');
      expect(src.contains('_cleanStaleWav'), isTrue);
      expect(src.contains('if (seq == null || seq == keepSeq) continue;'), isTrue,
          reason: '本任务号的文件必须保留');
    });

    test('tts_native 开念前不再整目录删除', () {
      final src = _read('lib/services/tts_native.dart');
      expect(src.contains('sherpa.cleanTempAudio()'), isFalse,
          reason: '整目录异步删除会删掉刚写出来的新 wav → 「放不出声音」');
    });
  });

  group('D288 没合成出音频不许静悄悄念完', () {
    test('空音频当「没合成出来」处理', () {
      final src = _read('lib/services/sherpa/sherpa_engine.dart');
      expect(src.contains('_wavPlayable'), isTrue);
      expect(src.contains("'这句没合成出声音（合成结果里没有音频数据）'"), isTrue);
      expect(src.contains('_finishIfSilent'), isTrue);
      expect(src.contains("'本地语音包念不出这一页（文字里没有它能念的字）'"), isTrue);
    });
  });

  group('D288 失败原因要能带走', () {
    test('喇叭的失败提示有「详情」（可复制 / 可截图 / 可去设置）', () {
      final src = _read('lib/widgets/speak_button.dart');
      expect(src.contains("label: '详情'"), isTrue);
      expect(src.contains('_showDetail'), isTrue);
      expect(src.contains("child: const Text('复制')"), isTrue);
    });

    test('连续朗读被停止时给一键复制', () {
      final src = _read('lib/screens/work_reader_screen.dart');
      final i = src.indexOf("'连续朗读已停止：");
      expect(i, greaterThan(0));
      final tail = src.substring(i, i + 400);
      expect(tail.contains("actionLabel: '复制'"), isTrue);
      expect(tail.contains('Clipboard.setData'), isTrue);
    });

    test('设置页能跑朗读自检', () {
      expect(_read('lib/services/tts_selfcheck.dart').contains('runTtsSelfCheck'), isTrue);
      final src = _read('lib/screens/tts_settings_screen.dart');
      expect(src.contains('跑一次朗读自检'), isTrue);
      expect(src.contains('runTtsSelfCheck'), isTrue);
    });
  });
}
