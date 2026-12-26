// 语音朗读（TTS）—— 两个引擎，但**用哪个由用户说了算，绝不在两者之间偷偷切换**：
//
//   1) 默认：后端「微软神经语音」合成（真人级，如 zh-CN-Xiaoxiao「晓晓」/ Yunxi「云希」）。
//   2) 只在用户去「语音包设置」**手选**了某个本机语音时，才用浏览器原生
//      speechSynthesis（Win10/夸克上只有老式「机器腔」语音）。
//
// 关键设计（避免「异步导致自动播放被拦 → 退回机器人声」）：
//   把 <audio> 的 src 直接指向后端 URL 并**在当前点击手势内同步 play()**，
//   浏览器不会因「用户手势失效」拦截播放；合成在后端边生成边下载（可能等 1~3 秒）。
//
// 红线（用户实报「突然变声」后定的）：神经语音失败**不许**自动回退浏览器语音。
// 两个引擎音色差得极远，回退在听感上就是「换了个陌生人在念」。
// 现在的口径：失败原地重试，重试用尽就**停读 + 界面明确提示**（ttsNeuralFailed），
// 由用户决定重试，还是自己去设置里手动选本机语音。
//
// 只在 conditionally import 的场景下被真正使用：
//   services/tts.dart      —— 跨平台门面（永远可 import）
//   services/tts_web.dart  —— Web 实现
//   services/tts_stub.dart —— 非 Web 空实现
//
// 性能红线：无常驻动画/Timer（仅一次性看门狗），只通过 ttsCurrent 局部刷新。
//
// 说明：本文件仅在 Web 构建被引入（条件导入），故 dart:html 的 web-only 告警为误报；
// dart:html 对 <audio> 的用法比 package:web 更简洁可靠，这里显式忽略相关 lint。
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../utils/speech_text.dart';
import 'tts_failure.dart';
import 'tts_settings.dart';
import 'tts_voice_pick.dart';

/// 当前正在朗读的「条目 id」。null 表示空闲。全局同一时刻只朗读一段。
final ValueNotifier<String?> ttsCurrent = ValueNotifier<String?>(null);

/// 神经语音合成失败（重试全部用尽）：朗读已停止，**没有**切到本机语音。
///
/// 为什么不回退：浏览器 speechSynthesis 与微软神经语音差得极远，回退在用户听感
/// 上就是「突然变声」。用户明确要求「不能退回浏览器声音、不能变声」，所以失败
/// 一律走「停读 + 提示」：喇叭按钮与连续朗读状态条读这个值向用户交代。
final ValueNotifier<bool> ttsNeuralFailed = ValueNotifier<bool>(false);

/// 与原生实现保持 API 一致：Web 端不存在异步初始化，这里只在语音列表就绪时自增。
final ValueNotifier<int> ttsReadyTick = ValueNotifier<int>(0);

/// 「这段没出声」的原因（与 ttsNeuralFailed 分工：那条讲神经语音合成失败，
/// 已有专门的提示口径；这条讲「压根没有可朗读的文字」这类前置失败）。
final ValueNotifier<TtsFailure?> ttsSpeakError = ValueNotifier<TtsFailure?>(null);


/// 启动时调用：预取浏览器语音列表（拿不到也会在首次朗读时重试）。
Future<void> ttsInit() async {
  _ensureVoices();
  if (_voices.isEmpty) _refreshVoices();
  ttsReadyTick.value++;
}

// 正在播放的 <audio>（神经语音路径）。
html.AudioElement? _audio;
Timer? _watchdog;

/// 「提前一页」预热缓存：url → 已经开始下载的 <audio>。
///
/// 连续朗读换页时直接复用它，接得上、不断档。**只预热一段**（不超过 _segMaxLen），
/// 绝不预生成整篇——那样会把后端语音合成排满，且用户明确要求「不要全文生成」。
final Map<String, html.AudioElement> _warm = <String, html.AudioElement>{};

// ---- 浏览器语音（只在用户手选时使用）相关状态 ----
List<web.SpeechSynthesisVoice> _voices = [];

/// 「语音包设置」里手选的浏览器语音名（null = 自动优选 / 走神经语音）。
String? _voiceOverride;

/// 用户在设置页点了「本机浏览器语音」，因此不再走后端神经语音。
///
/// 为什么需要它：Web 端的音色来自**后端微软神经语音**（晓晓/晓伊/云扬/云健），
/// 而浏览器 speechSynthesis 的音色完全取决于本机系统装了哪些语音。
/// 两者是不同引擎：用户在「语音包设置」里明确挑了某个浏览器语音，就该真的用它，
/// 否则会出现「选了却不生效」的假开关。
bool get _neuralDisabled => (_voiceOverride ?? TtsSettings.instance.voiceName).isNotEmpty;
bool _hooked = false;
final List<void Function()> _pending = <void Function()>[];

void _refreshVoices() {
  try {
    _voices = web.window.speechSynthesis.getVoices().toDart.toList();
  } catch (_) {
    _voices = [];
  }
  if (_voices.isNotEmpty && _pending.isNotEmpty) {
    final queued = List<void Function()>.from(_pending);
    _pending.clear();
    for (final f in queued) {
      try {
        f();
      } catch (_) {}
    }
  }
}

void _ensureVoices() {
  if (_hooked) return;
  _hooked = true;
  _refreshVoices();
  try {
    web.window.speechSynthesis.onvoiceschanged =
        ((web.Event e) => _refreshVoices()).toJS;
  } catch (_) {}
}

int _voiceScore(web.SpeechSynthesisVoice v) =>
    voiceScore(name: v.name, lang: v.lang);

web.SpeechSynthesisVoice? _bestVoice() {
  _ensureVoices();
  if (_voices.isEmpty) _refreshVoices();
  final override = _voiceOverride ?? TtsSettings.instance.voiceName;
  if (override.isNotEmpty) {
    for (final v in _voices) {
      if (v.name == override) return v;
    }
  }
  web.SpeechSynthesisVoice? best;
  int bestScore = 0;
  for (final v in _voices) {
    final sc = _voiceScore(v);
    if (sc > bestScore) {
      bestScore = sc;
      best = v;
    }
  }
  return best;
}

/// 浏览器语音的性别。
///
/// 浏览器不提供性别字段，能用的线索只有语音名里的 female/male（Edge/Chrome 的
/// "Microsoft Yunxi Online (Natural) - Chinese" 这类名字里就带）。名字里没有就返回空，
/// 界面显示「未知」——不按音高去猜。
String _genderOf(web.SpeechSynthesisVoice v) {
  final low = v.name.toLowerCase();
  if (low.contains('female') || low.contains(' woman')) return 'female';
  if (low.contains('male') || low.contains(' man')) return 'male';
  return '';
}

bool ttsHasChineseVoice() {
  _ensureVoices();
  if (_voices.isEmpty) _refreshVoices();
  return _voices.any((v) => _voiceScore(v) > 0);
}

bool ttsVoicesLoaded() {
  _ensureVoices();
  if (_voices.isEmpty) _refreshVoices();
  return _voices.isNotEmpty;
}

bool ttsAvailable() => true;

/// Web 端用不到「本地语音包」（离线模型只发安卓版，见 services/sherpa/）。
bool ttsOfflineReady() => false;

/// Web 端不需要「去下载语音包」的提示：浏览器语音/后端神经语音与手机语音包无关。
bool ttsNeedsPackHint() => false;

/// 浏览器里的语音包（**只列中文，英文等非中文语音一律不出现**）。
///
/// 用户要求「语音包不要英文的」：避免用户手选英文语音去读普通话，导致发音怪异。
/// 后端神经语音（晓晓等）本就是高质量中文语音，浏览器语音只在用户手选时使用，故这里只保留
/// voiceScore>0 的中文项；无任何中文语音时返回空表（朗读仍会走后端神经语音或
/// 自动优选，不会因此静默）。
Future<List<TtsVoiceOption>> ttsListVoices() async {
  _ensureVoices();
  if (_voices.isEmpty) _refreshVoices();
  final out = <TtsVoiceOption>[];
  for (final v in _voices) {
    if (_voiceScore(v) <= 0) continue; // 非中文（英文等）一律不列
    out.add(TtsVoiceOption(
      name: v.name,
      label: v.name,
      locale: v.lang,
      network: v.localService == false,
      chinese: true,
      gender: _genderOf(v),
    ));
  }
  // 仅剩中文，保持引擎给的顺序
  return out;
}

/// 选中某个浏览器语音；空串 = 回到自动优选。浏览器没有「设置失败」，
/// 只要名字非空且能在列表里找到就算成功。
Future<bool> ttsSetVoice(String name) async {
  _ensureVoices();
  if (_voices.isEmpty) _refreshVoices();
  final target = name.trim();
  if (target.isEmpty) {
    _voiceOverride = null;
    await TtsSettings.instance.setVoiceName('');
    return true;
  }
  final hit = _voices.where((v) => v.name == target);
  if (hit.isEmpty) return false;
  _voiceOverride = target;
  await TtsSettings.instance.setVoiceName(target);
  return true;
}

// ------------------- 浏览器语音（只在用户手选时使用） -------------------

void _speakNowBrowser(String text, String id, double rate) {
  final synth = web.window.speechSynthesis;
  final utter = web.SpeechSynthesisUtterance(text);
  final preset = TtsSettings.instance.preset;
  utter.rate = rate * preset.rate;
  utter.pitch = preset.pitch;
  utter.lang = 'zh-CN';
  final v = _bestVoice();
  if (v != null) {
    utter.voice = v;
    utter.lang = v.lang;
  }
  void clearIfMine() {
    if (ttsCurrent.value == id) _finishChain();
  }

  utter.onstart = ((web.Event e) {
    ttsCurrent.value = id;
  }).toJS;
  utter.onend = ((web.Event e) => clearIfMine()).toJS;
  utter.onerror = ((web.Event e) => clearIfMine()).toJS;
  synth.speak(utter);
  ttsCurrent.value = id;
}

void _browserSpeak(String text, String id, double rate) {
  try {
    final synth = web.window.speechSynthesis;
    synth.cancel();
    _ensureVoices();
    _pending.clear();
    void doSpeak() => _speakNowBrowser(text, id, rate);
    if (_voices.isEmpty) {
      _pending.add(doSpeak);
      Future.delayed(const Duration(milliseconds: 800), () {
        if (_pending.remove(doSpeak)) {
          try {
            doSpeak();
          } catch (_) {
            ttsCurrent.value = null;
          }
        }
      });
    } else {
      doSpeak();
    }
  } catch (_) {
    ttsCurrent.value = null;
  }
}

// ------------------------- 神经语音（后端 URL，同步播放） -------------------------

/// 每段神经语音最多尝试次数；用完就停读并提示（**不回退浏览器语音**）。
///
/// 为什么要重试：连续朗读中最常见的失败是微软侧/网络的**瞬时**抖动（连接重置、
/// 限流、响应变慢），这类失败重试一两次基本就能成功。3 次 = 首次 + 2 次重试。
const int _neuralMaxAttempts = 3;

/// 神经语音看门狗：这段时间内一个音频字节都没到（后端挂起/离线且未触发
/// onError），才判定失败。
///
/// 口径：后端单次合成有 20 秒超时，且响应是**缓冲式**的——第一字节要等合成
/// 完才下发。35 秒 = 20 秒合成 + 下载/网络余量。旧版 15 秒会在合成仍在进行
/// 时误判失败、切到机器腔，正是「突然变声」的直接原因之一。
const Duration _neuralWatchdog = Duration(seconds: 35);

String _rateToEdge(double rate) {
  final pct = ((rate - 1.0) * 100).round();
  if (pct == 0) return '+0%';
  return pct > 0 ? '+$pct%' : '$pct%';
}

String _neuralUrl(String text, String rateStr) {
  // 不许再「超长就截断」（旧版在这里静默截到 1800 字）：截掉的部分用户永远
  // 听不到，而且没有任何提示 —— 看起来就是「朗读突然断了」。
  // 口径：两个调用点传进来的都是 `_splitForTts()` 分出的单段（≤ _segMaxLen）。
  // 万一以后有人把整章直接丢进来，开发期 assert 就报；发布版不截断、也不借
  // 「少念一点」蒙混：让这一段请求失败，走统一的失败口径（停读 + 提示），
  // 用户至少知道「刚才那段没念完」，而不是听到一半没了声音还查不出原因。
  assert(text.length <= _segMaxLen,
      '朗读未分段：单段 ${text.length} 字，上限 $_segMaxLen');
  // 相对路径：由当前页面的静态服务（8080）反代到后端 8190 的 /api/tts。
  // 同源 → 无跨端口/CORS 问题，且任何 host 打开页面都能用。
  //
  // voice：Web 端的「温柔女声 / 广播员男声」等预设**就是**这几个微软神经语音，
  // 不带 voice 参数就永远是默认晓晓，页面上选了也没用。
  final preset = TtsSettings.instance.preset;
  // 年代播音腔等预设用 pitchHz 给神经语音下压音调：只有 != 0 时才传，
  // 传空串会让后端用微软默认，且空 pitch 不进缓存 key（与旧缓存兼容）。
  final Map<String, String> pitchEntry = preset.pitchHz != 0
      ? <String, String>{
          'pitch': '${preset.pitchHz > 0 ? '+' : ''}${preset.pitchHz}Hz',
        }
      : const <String, String>{};
  final uri = Uri.parse('/api/tts/speak').replace(queryParameters: {
    'text': text,
    'rate': rateStr,
    'voice': TtsSettings.instance.slot.neuralVoice,
    ...pitchEntry,
  });
  return uri.toString();
}

/// 真正放掉一个 <audio>：暂停、断开 src、再 load()。
///
/// 只 pause() 不够：预热的元素还在后台继续下载，解码后的缓冲也不会释放；
/// `removeAttribute('src') + load()` 才会中止请求、把已下载/已解码的数据丢掉。
void _release(html.AudioElement? a) {
  if (a == null) return;
  try {
    a.pause();
    a.removeAttribute('src');
    a.load();
  } catch (_) {}
}

void _stopAudio() {
  _watchdog?.cancel();
  _watchdog = null;
  final a = _audio;
  if (a != null) {
    _release(a);
    _audio = null;
  }
}

/// 用后端 URL 同步播放；失败**先重试**，重试用尽就停读并提示（**不切本机语音**）。
/// [onDone] 在本段播放自然结束时回调（用于「整页长文」分段续播与连续朗读换页）。
void _playNeuralUrl(
  String url,
  String id,
  double rate, {
  void Function()? onDone,
}) {
  _playNeuralAttempt(url, id, rate, onDone, attempt: 0);
}

/// 单次尝试：[attempt] 从 0 开始，失败且还有余量时原地重试（同 URL 重新请求）。
///
/// 重试会新建 <audio> 并 `_stopAudio()` 放掉上一个：只 pause 不够，
/// 上一个的下载/缓冲不释放，重试等于白费。
void _playNeuralAttempt(
  String url,
  String id,
  double rate,
  void Function()? onDone, {
  required int attempt,
}) {
  _stopAudio();
  ttsNeuralFailed.value = false;
  // 命中了「下一页预热」：这一段音频已经在下或在缓存里了，直接拿来播，换页没空档。
  final warm = _warm.remove(url);
  final audio = warm ?? html.AudioElement();
  audio.preload = 'auto';
  _audio = audio;
  bool settled = false;
  /// 重试用尽：**不回退浏览器语音**（那是变声），直接收摊并把失败摆给界面。
  ///
  /// 顺序很关键：先把 ttsNeuralFailed 置位、再清 ttsCurrent —— 喇叭按钮靠
  /// 「ttsCurrent 还是我」判断「刚才是本条在念、该由我提示」，反过来就抢不到了。
  /// 连续朗读则靠 ttsCurrent 变空自己收摊（见 work_reader_screen）。
  void giveUp() {
    if (settled) return;
    settled = true;
    _stopAudio();
    // 预热元素一并放掉：它们还在后台拉音频，再留着就是白耗流量。
    for (final a in _warm.values) {
      _release(a);
    }
    _warm.clear();
    _segments = const <String>[];
    _segIndex = 0;
    _segOnDone = null;
    ttsNeuralFailed.value = true;
    ttsCurrent.value = null;
  }

  /// 本次尝试失败：还有余量就重试，否则按失败收摊。
  void fail() {
    if (settled) return;
    if (attempt + 1 < _neuralMaxAttempts) {
      _playNeuralAttempt(url, id, rate, onDone, attempt: attempt + 1);
      return;
    }
    giveUp();
  }

  audio.onEnded.listen((_) {
    if (ttsCurrent.value != id) return;
    if (onDone != null) {
      onDone();
    } else {
      ttsCurrent.value = null;
    }
  });
  audio.onError.listen((_) => fail());
  // 预热过的元素不重设 src：按 HTML 规范重设会走一遍加载算法，白白丢掉已下载的数据。
  if (warm == null) audio.src = url;
  // 关键：在点击手势内同步 play()（异步后才 play 会被自动播放策略拦截）。
  audio.play().then((_) {}).catchError((_) {
    fail();
    return null;
  });
  ttsCurrent.value = id;

  // 看门狗：若 _neuralWatchdog 内仍没有任何音频数据（后端挂起/离线且未触发
  // onError），按失败处理（重试，再不行就停读）。
  _watchdog = Timer(_neuralWatchdog, () {
    if (ttsCurrent.value == id && audio.readyState == 0) {
      fail();
    }
  });
}

/// 把 [url] 对应的音频提前拉进预热池（已在拉就跳过）。
///
/// 段边界的空档来源：页内分段是**串行**的——前一段 onDone 后才请求下一段，
/// 请求要等后端合成（1~3 秒）+ 下载，用户听到的就是秒级长停顿。所以在一段
/// 开始播放时就把下一段的 URL 拉进来，`_playNeuralAttempt()` 命中预热池
/// 直接播，段边界零等待。
void _warmUrl(String url) {
  if (_warm.containsKey(url)) return; // 已经在拉了
  try {
    final a = html.AudioElement();
    a.preload = 'auto';
    // 预热失败（后端 500 / 断网）就丢掉，别让调用方以为「已就绪」。
    a.onError.listen((_) => _warm.remove(url));
    a.src = url;
    _warm[url] = a;
    // 只留最近 3 条：多读几页后旧的不再需要，继续下载纯属浪费流量。
    while (_warm.length > 3) {
      final key = _warm.keys.first;
      if (key == url) break;
      _release(_warm.remove(key));
    }
  } catch (_) {}
}

/// 提前抓取 [text] 开头的这一段音频（只一段，<= _segMaxLen）。
///
/// 连续朗读换页时用它把「下一页的第一段」先拉下来，避免念完一页要等 1~3 秒合成。
/// 已经选了本机浏览器语音（不走后端）时无事可做；安卓端不等网络，见 tts_native.dart。
void ttsPrefetch(String text, {double rate = 1.0}) {
  if (_neuralDisabled) return;
  final t = sanitizeForSpeech(text);
  if (t.isEmpty) return;
  final segs = _splitForTts(t);
  if (segs.isEmpty) return;
  _warmUrl(_neuralUrl(segs.first, _rateToEdge(rate)));
}

/// 连续朗读的「后台保活」开关（D295）：Web 端无事可做。
///
/// 浏览器切标签页/最小化后 `<audio>` 本就会接着播，没有「进程被冻结」这回事；
/// 这里只保证与安卓端的门面签名一致（安卓那边要起前台服务 + WakeLock）。
void ttsSetBackgroundKeepAlive(bool on) {}

// ------------------------- 长文分段（整页朗读） -------------------------

// 当前朗读任务的分段队列（整页长文按句切分，逐段合成播放，避免 URL/合成超长被截断）。
List<String> _segments = const <String>[];
int _segIndex = 0;
double _segRate = 1.0;
String _segId = '__default__';

/// 本次朗读任务全部念完后的一次性回调（连续朗读用它接下一页）。
void Function()? _segOnDone;
// 单次合成上限：尽量把整页并成少数几次请求——每多一次请求，音频自带
// 首尾静音就多一份，段边界听起来就是一次停顿。后端单次上限 4000 字。
const int _segMaxLen = 2400;

/// 一条「朗读任务」结束（念完 / 手选的本机语音念完）。
///
/// 顺序很关键：**先**清状态、**再**回调。回调里通常会立刻开始念下一段（连续朗读下一页），
/// 它会把 ttsCurrent 设成新的 id，不能被这里的清理覆盖。
void _finishChain() {
  final done = _segOnDone;
  _segOnDone = null;
  _segments = const <String>[];
  _segIndex = 0;
  ttsCurrent.value = null;
  done?.call();
}

/// 按句末标点切句，再把句子合并到 <= maxLen，保证语义边界不被切断。
/// 把整页文本切成「一次合成/一次播放」的朗读单元：
///
/// ① 先按自然段（`\n`）拆开，段落是天然的朗读停顿边界；
/// ② 单个自然段不超过 [maxLen] 时整段不拆；超长段落才按句末标点切到 [maxLen] 内；
/// ③ 再把相邻段落合并进同一个单元（用 `\n` 保留段边界），直到接近 [maxLen]。
///    早先每段单独一次请求，段与段之间要串行等合成、还要各带一段首尾静音，
///    用户听到的就是「每一段之间停顿太长」。合并后一页通常只需一次请求。
List<String> _splitForTts(String text, {int maxLen = _segMaxLen}) {
  final paras = <String>[];
  for (final p in text.split('\n')) {
    final t = p.trim();
    if (t.isNotEmpty) paras.add(t);
  }
  if (paras.isEmpty) return <String>[text];

  // 每段先拆成不超过 maxLen 的片段；普通段落整段就是一个片段。
  final units = <String>[];
  for (final p in paras) {
    if (p.length <= maxLen) {
      units.add(p);
      continue;
    }
    // 超长段落：按句末标点切，再合并到 maxLen 以内。
    final sentences = <String>[];
    final cur = StringBuffer();
    for (final r in p.runes) {
      final s = String.fromCharCode(r);
      cur.write(s);
      if (s == '。' ||
          s == '！' ||
          s == '？' ||
          s == '；' ||
          s == '!' ||
          s == '?' ||
          s == ';') {
        sentences.add(cur.toString());
        cur.clear();
      }
    }
    if (cur.isNotEmpty) sentences.add(cur.toString());

    final sbuf = StringBuffer();
    for (final s in sentences) {
      if (sbuf.length + s.length > maxLen && sbuf.isNotEmpty) {
        units.add(sbuf.toString());
        sbuf.clear();
      }
      // 单句本身超长（无标点长段）时按硬长度再切
      if (s.length > maxLen) {
        for (var i = 0; i < s.length; i += maxLen) {
          final end = (i + maxLen < s.length) ? i + maxLen : s.length;
          units.add(s.substring(i, end));
        }
      } else {
        sbuf.write(s);
      }
    }
    if (sbuf.isNotEmpty) units.add(sbuf.toString());
  }

  // 合并相邻片段：段边界用单个换行保留（服务端会转成短停顿）。
  final parts = <String>[];
  final buf = StringBuffer();
  for (final u in units) {
    if (buf.isEmpty) {
      buf.write(u);
    } else if (buf.length + 1 + u.length <= maxLen) {
      buf.write('\n');
      buf.write(u);
    } else {
      parts.add(buf.toString());
      buf.clear();
      buf.write(u);
    }
  }
  if (buf.isNotEmpty) parts.add(buf.toString());
  return parts;
}

void _playSegment() {
  if (_segIndex >= _segments.length) {
    _finishChain();
    return;
  }
  final seg = _segments[_segIndex];
  _playNeuralUrl(
    _neuralUrl(seg, _rateToEdge(_segRate)),
    _segId,
    _segRate,
    onDone: () {
      _segIndex++;
      if (ttsCurrent.value == _segId) _playSegment();
    },
  );
  // 当前段出声的同时预热下一段：否则段边界要干等后端合成 1~3 秒，
  // 用户听到的就是「念着念着突然停一大截」。（只预热一段，不预生成整篇。）
  if (_segIndex + 1 < _segments.length) {
    _warmUrl(_neuralUrl(_segments[_segIndex + 1], _rateToEdge(_segRate)));
  }
}

// ------------------------- 对外接口 -------------------------

/// 开始朗读。默认走后端神经语音（同步播放）；只有用户手选了本机语音才用浏览器
/// speechSynthesis。神经语音失败**不切本机语音**，而是停读 + 提示。
/// 长文本自动分段续播，可「一次点开、整页读完」。
/// [onDone] 整段文本念完时回调一次（连续朗读靠它接下一页）。
void ttsSpeak(
  String text, {
  String id = '__default__',
  double rate = 1.0,
  void Function()? onDone,
}) {
  // 导入的书（PDF/EPUB/MOBI 抽取）常带控制字符、BOM、`@@CHAPTER@@` 标记：
  // 它们会原样进 `/api/tts/speak` 的查询串，后端合成直接失败。
  final t = sanitizeForSpeech(text);
  if (t.isEmpty) {
    ttsSpeakError.value = TtsFailure(id, '这一段没有可朗读的文字');
    return;
  }
  // 先停掉旧的（含浏览器语音）
  try {
    web.window.speechSynthesis.cancel();
  } catch (_) {}
  _pending.clear();
  _stopAudio();
  _segOnDone = onDone;
  // 新一轮朗读开始：失败标志复位（不代表上一次失败已不复存在，只是这笔新请求要试）。
  ttsNeuralFailed.value = false;
  if (_neuralDisabled) {
    // 用户在设置页手选了浏览器语音：直接用它，不再先试神经语音。
    // 同时把神经语音的预热放掉：已经切引擎了，再下载那几段音频纯属白耗流量。
    for (final a in _warm.values) {
      _release(a);
    }
    _warm.clear();
    _segments = const <String>[];
    _segIndex = 0;
    _segRate = rate;
    _segId = id;
    ttsCurrent.value = id;
    _browserSpeak(t, id, rate);
    return;
  }
  _segments = _splitForTts(t);
  _segIndex = 0;
  _segRate = rate;
  _segId = id;
  ttsCurrent.value = id;
  _playSegment();
}

/// 停止朗读。
void ttsStop() {
  _stopAudio();
  try {
    web.window.speechSynthesis.cancel();
  } catch (_) {}
  _pending.clear();
  // 预热元素也要放掉：只 pause 的话它还在后台继续拉下一页的音频，
  // 而且解码后的缓冲一直占着（语音是临时产物，声一停就该释放干净）。
  for (final a in _warm.values) {
    _release(a);
  }
  _warm.clear();
  _segments = const <String>[];
  _segIndex = 0;
  _segOnDone = null;
  ttsCurrent.value = null;
  ttsNeuralFailed.value = false;
}

/// 暂停朗读（保留当前进度，可继续）。只暂停，不释放音频缓冲。
///
/// 神经语音路径只 `pause()` 当前 `<audio>`，保留 src 与 currentTime，
/// 继续时能从暂停处接上；同时取消看门狗，避免暂停期间误判读完。
/// 手选本机语音时用原生 speechSynthesis.pause()。
void ttsPause() {
  if (_audio != null && !_neuralDisabled) {
    _watchdog?.cancel();
    _watchdog = null;
    try {
      _audio!.pause();
    } catch (_) {}
    return;
  }
  try {
    web.window.speechSynthesis.pause();
  } catch (_) {}
}

/// 继续朗读（从暂停处接上）。
void ttsResume() {
  if (_audio != null && !_neuralDisabled) {
    try {
      _audio!.play().catchError((_) {});
    } catch (_) {}
    return;
  }
  try {
    web.window.speechSynthesis.resume();
  } catch (_) {}}