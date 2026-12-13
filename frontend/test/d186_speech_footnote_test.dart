// D186 —— 朗读不要把书目注释编号念出来。
//
// 原著正文里带 `[1]` `［4］` `〔2〕` 这类注释编号（本馆 152 部著作共 6800 余处），
// 屏幕上必须照录（原文一字不改），但念出来只有噪声：引擎要么念成「一」，要么直接吞掉，
// 还会把句子停顿切碎。所以只在**朗读**这一路剥掉，显示文本一律不动。
//
// 剥的位置只有两处，都是朗读的唯一出口：
//   · `widgets/speak_button.dart`（所有喇叭按钮，含 resolveText 拿到的完整分片）
//   · `screens/work_reader_screen.dart` 的 `_pageSpeechAt`（连续朗读 / 预取下一页）

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/utils/speech_text.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  group('stripFootnoteMarkers', () {
    test('去掉半角注释编号', () {
      expect(
        stripFootnoteMarkers('根据卡·马克思的手稿校订过的1888年的版本刊印 [1]“关于费尔巴哈的提纲”是卡·马'),
        '根据卡·马克思的手稿校订过的1888年的版本刊印 “关于费尔巴哈的提纲”是卡·马',
      );
    });

    test('去掉全角方括号与六角括号', () {
      expect(stripFootnoteMarkers('（第7页）［4］指《黑格尔全集》'), '（第7页）指《黑格尔全集》');
      expect(stripFootnoteMarkers('见上文〔2〕的说明'), '见上文的说明');
    });

    test('不误伤正文里的括注与页码', () {
      for (final s in <String>[
        '（1）国家的本质',
        '（第6-7页）',
        '第三卷（1894 年）',
        '［附］恩格斯的说明',
        '《国家与革命（马克思主义关于国家的学说与无产阶级在革命中的任务）》',
      ]) {
        expect(stripFootnoteMarkers(s), s, reason: '不该动：$s');
      }
    });

    test('没有方括号的文本原样返回（不做无谓的复制）', () {
      const s = '革命的根本问题是国家政权问题。';
      expect(identical(stripFootnoteMarkers(s), s), isTrue);
    });

    test('一本书连读时每段都被清过', () {
      const page = '刊印 [1] 又说：“[2] 国家是阶级统治的机关。”[3]';
      expect(stripFootnoteMarkers(page), '刊印  又说：“ 国家是阶级统治的机关。”');
    });
  });

  group('剥编号的调用点', () {
    test('喇叭按钮先剥再念（否则 resolveText 拿到的完整分片照样带编号）', () {
      final btn = _src('lib/widgets/speak_button.dart');
      expect(btn.contains("import '../utils/speech_text.dart';"), isTrue);
      // D201 ????? StatefulWidget?????????????id ? widget.id?
      // D285：剥编号之外还要洗掉导入书的控制字符/分章标记，洗空了要明说而不是空转。
      expect(btn.contains('sanitizeForSpeech(stripFootnoteMarkers(body))'), isTrue);
      expect(btn.contains('ttsSpeak(speakText, id: widget.id);'), isTrue);
    });

    test('连续朗读的取文本入口先剥再念', () {
      final reader = _src('lib/screens/work_reader_screen.dart');
      expect(reader.contains("import '../utils/speech_text.dart';"), isTrue);
      expect(reader.contains('stripFootnoteMarkers(doc.pages[page].text)'), isTrue);
    });

    test('显示文本不许被顺手改掉（原文一字不改）', () {
      final reader = _src('lib/screens/work_reader_screen.dart');
      // 分页渲染取的是原始 text，不能变成 strip 过的版本。
      expect(reader.contains('stripFootnoteMarkers(_doc'), isFalse);
      expect(reader.contains('Text(stripFootnoteMarkers'), isFalse);
    });
  });
}
