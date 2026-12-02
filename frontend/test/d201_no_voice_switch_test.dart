// D201 门禁：神经语音合成失败**不许**回退浏览器语音（那是「突然变声」）。
//
// 用户实报两条需求叠在一起：
//   1) 朗读不许静默截断（>1800 字被 substring 掉，后面的字永远不念）；
//   2) 截断/失败也**不能**退回浏览器声音、不能变声。
//
// 所以最终口径是：不截断、失败原地重试，重试用尽就**停读 + 提示**，
// 由用户决定重试还是自己去设置里手选本机语音。
//
// 纯源码门禁：tts_web.dart 走 dart:html，测试环境里跑不起来；
// 能锁住的只有「接线与判据」这一层，逻辑靠注释写清。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _codeOnly(String path) {
  final src = File(path).readAsStringSync();
  return src
      .split('\n')
      .where((l) {
        final t = l.trimLeft();
        return !(t.startsWith('//') || t.startsWith('///'));
      })
      .join('\n');
}

String _read(String path) => File(path).readAsStringSync();

/// 取出某个函数的函数体（按「缩进 + }」配平），用于「这段里不许出现 X」。
///
/// 不用数大括号：签名里带命名参数（`{ void Function()? onDone }`）时，
/// 第一个 `{` 是参数表而不是函数体。这里改成找「同样缩进的收尾 `}`」。
String _bodyOf(String src, String signature) {
  final i = src.indexOf(signature);
  expect(i, greaterThan(0), reason: '找不到 $signature');
  final lineStart = src.lastIndexOf('\n', i) + 1;
  final indent = src.substring(lineStart, i);
  final start = src.indexOf('\n', i);
  // 只认「整行只有缩进 + }」：命名参数收尾的 `}) {` 也长着 \n}，不能当成函数体结束。
  final closer = RegExp('^${RegExp.escape(indent)}\\}[ \t\r]*\$', multiLine: true);
  final m = closer.firstMatch(src.substring(start));
  expect(m, isNotNull, reason: '$signature 的收尾 } 没找到');
  return src.substring(start, start + m!.start);
}

void main() {
  group('D201 · 神经语音失败不许变声', () {
    test('tts_web 里没有「失败 → 浏览器语音」这条路径', () {
      final code = _codeOnly('lib/services/tts_web.dart');
      // 曾经的 fallback() 会把剩余全文交给 speechSynthesis —— 那就是变声。
      expect(code, isNot(contains('void fallback()')));
      expect(code, isNot(contains('fellBack')));
      // 失败重试的整个函数体里不许出现浏览器合成。
      final body = _bodyOf(code, 'void _playNeuralAttempt(');
      expect(body, isNot(contains('_browserSpeak')),
          reason: '神经语音路径一失败就切本机语音 = 用户听到「突然变声」');
      expect(body, contains('_neuralMaxAttempts'));
    });

    test('浏览器语音只由「用户手选」触发，不由失败触发', () {
      final code = _codeOnly('lib/services/tts_web.dart');
      // _neuralDisabled 为真（设置页手选了本机语音）时直接走浏览器语音。
      expect(code, contains('_browserSpeak(t, id, rate)'));
      // 且这唯一一次调用必须挂在 _neuralDisabled 分支里。
      final i = code.indexOf('void ttsSpeak(');
      expect(i, greaterThan(0));
      final body = _bodyOf(code, 'void ttsSpeak(');
      expect(body, contains('if (_neuralDisabled)'));
      final g = body.indexOf('if (_neuralDisabled)');
      final b = body.indexOf('_browserSpeak(t, id, rate)');
      expect(b, greaterThan(g), reason: '浏览器语音只能出现在手选分支之后');
    });

    test('失败标志先置位、后清 ttsCurrent（喇叭靠这个顺序认领提示）', () {
      final code = _codeOnly('lib/services/tts_web.dart');
      final body = _bodyOf(code, 'void giveUp()');
      final failed = body.indexOf('ttsNeuralFailed.value = true');
      final cleared = body.indexOf('ttsCurrent.value = null');
      expect(failed, greaterThan(0));
      expect(cleared, greaterThan(failed),
          reason: '先清 ttsCurrent 的话，喇叭按钮就不知道是「自己那条」失败了，提示会丢');
      // 收摊时要带走分段队列，避免下一条请求接着念上一个任务的剩余段落。
      expect(body, contains('_segments = const <String>[]'));
    });

    test('重试次数 ≥ 3（首次 + 2 次重试）', () {
      final code = _codeOnly('lib/services/tts_web.dart');
      final m = RegExp(r'_neuralMaxAttempts = (\d+)').firstMatch(code);
      expect(m, isNotNull);
      expect(int.parse(m!.group(1)!), greaterThanOrEqualTo(3),
          reason: '瞬时抖动多，只重试 1 次太容易失败（失败现在会停读）');
    });

    test('失败不再截断文本，也不因超长静默少念', () {
      final code = _codeOnly('lib/services/tts_web.dart');
      expect(code, isNot(contains('substring(0, 1800)')));
      expect(code, contains('assert(text.length <= _segMaxLen'));
      expect(code, contains("'text': text"),
          reason: '传完整分段，不许传截断后的前缀');
    });

    test('三端都导出 ttsNeuralFailed（API 一致，UI 才能统一读）', () {
      for (final p in [
        'lib/services/tts_web.dart',
        'lib/services/tts_native.dart',
        'lib/services/tts_stub.dart',
      ]) {
        expect(_read(p), contains('final ValueNotifier<bool> ttsNeuralFailed'),
            reason: '$p 没跟上改名，UI 会读到旧标志（永远 false）');
      }
    });
  });

  group('D201 · 界面必须把失败讲明白', () {
    test('连续朗读状态条不再有「已切本机语音」（失败一律停读，这行文案不可能出现）', () {
      final code = _codeOnly('lib/screens/work_reader_screen.dart');
      expect(code, isNot(contains('已切本机语音')));
      expect(code, isNot(contains('ttsNeuralFallback')));
    });

    test('连续朗读失败即收摊 + 提示，且只管自己（单段提示交给喇叭）', () {
      final code = _codeOnly('lib/screens/work_reader_screen.dart');
      final body = _bodyOf(code, 'void _onTtsFailedChanged()');
      expect(body, contains('_autoMode == null'));
      expect(body, contains('_finishAuto()'));
      expect(body, contains('_snack('));
      // 顺序：先收摊再提示（ttsStop 会把失败标志复位）。
      expect(body.indexOf('_finishAuto()'), lessThan(body.indexOf('_snack(')));
    });

    test('喇叭按钮监听失败，且只在「刚才是本按钮」时提示', () {
      final src = _read('lib/widgets/speak_button.dart');
      expect(src, contains('class SpeakButton extends StatefulWidget'));
      expect(src, contains('ttsNeuralFailed.addListener(_onTtsFailed)'));
      expect(src, contains('ttsNeuralFailed.removeListener(_onTtsFailed)'));
      expect(src, contains('if (ttsCurrent.value != widget.id) return;'),
          reason: '一个页面可能挂好几个喇叭，不认领就会排队弹好几条同样的提示');
      expect(src, contains('语音合成失败'));
    });
  });
}
