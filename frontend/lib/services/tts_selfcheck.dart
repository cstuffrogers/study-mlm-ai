// 朗读自检：不用去翻书，在「语音包设置」里就能把「合成 → 播放」跑一遍，
// 把每一步的结果摊开写进朗读诊断。
//
// 为什么要有它：用户报「没声音」时，我们手上只有一句结论，看不到断在哪一步
// （语音包没载入 / 合成出空音频 / 音频没落地 / 播放器打不开）。自检把这几步
// 各自的结果都记下来，用户复制一次就够定位，不用靠猜。
import 'dart:async';

import 'sherpa/sherpa_voice.dart';
import 'tts.dart';
import 'tts_diag.dart';

/// 自检用的固定文本：短句 + 标点 + 一个连接词，能顺带看出分词和停顿是否正常。
const String kSelfCheckText = '唯物辩证法认为，世界是普遍联系和永恒发展的。';

/// 跑一遍朗读自检，返回可直接复制给我们的报告文本。
///
/// 只走用户当前选的那条路（本地语音包 / 手机自带朗读），不改变任何设置。
Future<String> runTtsSelfCheck({
  Duration timeout = const Duration(seconds: 45),
  String text = kSelfCheckText,
}) async {
  final voice = SherpaVoice.instance;
  final pack = voice.activePack;
  final route = voice.canSpeakOffline ? '本地语音包' : '手机自带朗读';
  final lines = <String>[
    '路：$route${pack == null ? '' : '（${pack.name}）'}',
    '文本：${text.length} 字',
  ];

  final before = ttsDiagLines().length;
  final done = Completer<String>();
  void listener() {
    final f = ttsSpeakError.value;
    if (f != null && !done.isCompleted) done.complete('失败：${f.message}');
  }

  ttsSpeakError.addListener(listener);
  final timer = Timer(timeout, () {
    if (!done.isCompleted) {
      done.complete('${timeout.inSeconds} 秒内没有任何回调（既没念完也没报错）');
    }
  });
  try {
    // 自检前清一次上次的判断，免得旧消息被当成这次的结果。
    ttsSpeakError.value = null;
    ttsSpeak(text, id: 'selfcheck', onDone: () {
      if (!done.isCompleted) done.complete('念完了，应该听到一句话');
    });
    lines.add('结果：${await done.future}');
  } finally {
    timer.cancel();
    ttsSpeakError.removeListener(listener);
    ttsStop();
  }

  final all = ttsDiagLines();
  final fresh = all.length > before ? all.sublist(before) : <String>[];
  if (fresh.isEmpty) {
    lines.add('诊断：这一次没有留下新记录');
  } else {
    lines.add('诊断：');
    lines.addAll(fresh.map((l) => '  $l'));
  }
  return lines.join('\n');
}
