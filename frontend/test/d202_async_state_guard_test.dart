// D202 门禁：`await` 之后的 `setState` 必须有 mounted 守卫。
//
// 为什么：`setState() called after dispose` 在 debug 是红屏，在 release 会把这段
// 后续逻辑（含本地落盘、进度上报、翻页）整段吞掉。而「点进去看一眼就退回来」是
// 最常见的操作 —— 请求回来时 State 早已 dispose。本轮实测 10 处真实命中
// （测试记录、勋章页、导读页、章节测试、摸底测、原文阅读、数据备份、大模型配置、
// 学习分析重置、路线图三处 push 返回）。
//
// 扫法：逐个 async 函数（认单行签名的常见写法），从每个 `await` 往后找第一条
// `setState(`，两者之间（含 setState 那一行）必须出现 `mounted`。先剥行注释再比对，
// 免得注释里写过的 mounted 蒙混过关。
//
// 另含本轮的文案/隐私/预热门禁：文案不许描述已经被红线否决的行为。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String p) => File(p).readAsStringSync();

/// 剥掉行注释（`://` 里的 // 不算），返回按行拆好的代码。
List<String> _codeLines(String src) {
  return src.split('\n').map((raw) {
    final line = raw.replaceAll('\r', '');
    final i = line.indexOf('//');
    if (i < 0) return line;
    if (i >= 1 && line[i - 1] == ':') return line; // https:// 之类
    return line.substring(0, i);
  }).toList();
}

/// 取某个 async 函数的函数体（按「签名行缩进 + 整行只有 `}`」定位结束）。
/// 必须这样才能不数大括号：签名里的命名参数 `{` 不是函数体开头。
String _bodyOf(String src, String signature) {
  final code = _codeLines(src);
  for (var i = 0; i < code.length; i++) {
    if (!code[i].contains(signature)) continue;
    final indent = RegExp(r'^\s*').stringMatch(code[i]) ?? '';
    final close = RegExp('^${RegExp.escape(indent)}\\}[ \\t]*\$');
    for (var j = i + 1; j < code.length; j++) {
      if (close.hasMatch(code[j])) {
        return code.sublist(i + 1, j).join('\n');
      }
    }
    fail('$signature 没找到函数体结尾');
  }
  fail('源码里找不到 $signature');
}

/// 扫一个文件里所有「await 之后 setState 且中间没有 mounted」的点。
List<String> _awaitSetStateWithoutMounted(String path) {
  final code = _codeLines(_read(path));
  final sig = RegExp(r'^(\s*)(?:Future<[^>]*>|void)\s+_?\w+\s*\(.*\)\s*async\s*\{');
  final out = <String>[];
  for (var i = 0; i < code.length; i++) {
    final m = sig.firstMatch(code[i]);
    if (m == null) continue;
    final indent = m.group(1)!;
    final close = RegExp('^${RegExp.escape(indent)}\\}[ \\t]*\$');
    var end = -1;
    for (var j = i + 1; j < code.length; j++) {
      if (close.hasMatch(code[j])) {
        end = j;
        break;
      }
    }
    if (end < 0) continue;
    final body = code.sublist(i + 1, end);
    for (var k = 0; k < body.length; k++) {
      if (!body[k].contains('await ')) continue;
      for (var t = k + 1; t < body.length; t++) {
        if (!body[t].contains('setState(')) continue;
        final seg = body.sublist(k, t + 1).join('\n');
        if (!seg.contains('mounted')) {
          out.add('$path:${i + 2 + t}: ${body[t].trim()}');
        }
        break;
      }
    }
  }
  return out;
}

void main() {
  group('D202 · await 之后的 setState 必须有 mounted 守卫', () {
    test('全部 lib：没有一处 await→setState 缺 mounted', () {
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.path.replaceAll('\\', '/'))
          .toList()
        ..sort();
      expect(files.length, greaterThan(60), reason: '扫不到源码说明路径不对');

      final offenders = <String>[];
      for (final f in files) {
        offenders.addAll(_awaitSetStateWithoutMounted(f));
      }
      expect(
        offenders,
        isEmpty,
        reason: 'await 回来后 State 可能已 dispose，必须先 if (!mounted) return;：\n'
            '${offenders.join('\n')}',
      );
    });

    test('摸底测：拉题失败要给出错误与「重试」，不许一直转圈', () {
      final body = _bodyOf(_read('lib/screens/diagnostic_test.dart'),
          'Future<void> _start() async {');
      expect(body, contains('catch (e)'), reason: '拉题异常没人接，_loading 永远为 true');
      expect(body, contains('_error = '), reason: '要把错误原文留下来给界面显示');
      expect(body, contains('if (!mounted) return;'), reason: 'await 回来先看 mounted');

      final src = _read('lib/screens/diagnostic_test.dart');
      expect(src, contains('_error == null'), reason: '空题库那一屏要区分「加载失败」和「真没题」');
      expect(src, contains("'重试'"), reason: '失败必须能重试，而不是只能退出');
    });

    test('摸底测：提交要有重复提交守卫与失败提示', () {
      final body = _bodyOf(_read('lib/screens/diagnostic_test.dart'),
          'Future<void> _submit() async {');
      final firstLine = body.split('\n').firstWhere((l) => l.trim().isNotEmpty);
      expect(firstLine, contains('if (_submitting) return;'),
          reason: '连点两次会提交两份摸底结果，第二次还带着已经清空的作答');
      expect(body, contains('catch (e)'), reason: '提交失败必须给提示，不能静默');
      expect(body, contains('finally'), reason: '守卫标志必须复位，否则一次失败就再也提交不了');
    });
  });

  group('D202 · 文案与 D201 新口径一致', () {
    test('语音包设置页不许再说「会退回浏览器语音」', () {
      final src = _read('lib/screens/tts_settings_screen.dart');
      expect(src, isNot(contains('退回浏览器语音')),
          reason: 'D201 红线：失败只停读提示，绝不换引擎 —— 旧文案描述的是被否决的行为');
      expect(src, contains('不会偷偷换成浏览器语音'));
    });

    test('手选语音包要讲清后果（改用本机引擎、不会再自动换回）', () {
      final src = _read('lib/screens/tts_settings_screen.dart');
      expect(src, contains('本机引擎'), reason: '卡描述要说清这些项来自本机语音引擎');
      expect(src, contains('不会再自动换回神经语音'),
          reason: '手滑点一下 = 之后每篇朗读都变机器腔，必须提前讲明白');
      expect(src, contains('自动优选（推荐）'), reason: '必须留着回到神经语音的入口');
      expect(src, contains("_pickVoice('')"), reason: '「自动优选」要真的能切回神经语音');
    });

    test('隐私说明要写清朗读请求发出去的是什么', () {
      final src = _read('lib/screens/legal_screen.dart');
      expect(src, contains('要念的那一段原文'),
          reason: '朗读会把正文发到服务端合成，隐私说明只写了「发往部署它的那台服务」不够');
      expect(src, contains('语速、音色参数'));
    });

    test('切到本机语音时放掉神经语音的预热（不再白耗流量）', () {
      final src = _read('lib/services/tts_web.dart');
      final iDisabled = src.indexOf('if (_neuralDisabled) {');
      final iClear = src.indexOf('_warm.clear();', iDisabled);
      final iBrowser = src.indexOf('_browserSpeak(t, id, rate);', iDisabled);
      expect(iDisabled, greaterThanOrEqualTo(0));
      expect(iClear, greaterThan(iDisabled),
          reason: '手选本机语音后，神经语音的预热元素还在后台下载');
      expect(iClear, lessThan(iBrowser), reason: '要在走本机语音之前释放');
    });
  });
}
