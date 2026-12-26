// 语音朗读（TTS）—— Android 原生实现（系统 TextToSpeech 引擎，离线可用）。
//
// 为什么要有它：Web 端走浏览器 speechSynthesis / 后端神经语音，但**单机安卓包没有后端**，
// 之前非 Web 平台直接落到空实现（ttsAvailable()==false），于是全站喇叭按钮被隐藏，
// 表现为「释义浮框、章节导读顶端、原文阅读器的喇叭都不见了」。
// 现在改用系统 TTS（android.speech.tts.TextToSpeech），走 MethodChannel 调用，无需网络。
//
// 与 tts_web.dart 保持同一套 API（ttsCurrent / ttsAvailable / ttsSpeak / ttsStop ...），
// UI 侧（widgets/speak_button.dart）不需要区分平台。
//
// 性能红线：无常驻 Timer / 动画，只通过 ttsCurrent 局部刷新单个按钮。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/speech_text.dart';
import 'sherpa/sherpa_voice.dart';
import 'tts_diag.dart';
import 'tts_failure.dart';
import 'tts_settings.dart';
import 'tts_voice_slots.dart';

/// 当前正在朗读的「条目 id」。null 表示空闲。全局同一时刻只朗读一段。
final ValueNotifier<String?> ttsCurrent = ValueNotifier<String?>(null);

/// 安卓走系统 TTS 单引擎，不存在「神经语音合成失败 → 切另一个引擎」这回事，
/// 恒为 false。（与 Web 实现保持 API 一致，喇叭/状态条可统一读取。）
final ValueNotifier<bool> ttsNeuralFailed = ValueNotifier<bool>(false);

/// 引擎就绪状态：初始化是异步的，就绪后自增一次，让喇叭按钮重新求值。
final ValueNotifier<int> ttsReadyTick = ValueNotifier<int>(0);

/// 「点了喇叭却没出声」的原因（只报给发起这次朗读的那一条）。
///
/// 以前这些失败只写 debugPrint：用户看到的是「图标亮一下就灭、一句声都没有」，
/// 分不清是没装中文语音、本地语音包坏了，还是这一页本来没字。
/// 带上 id 之后，喇叭按钮 / 连续朗读只给「刚才那一条」弹提示，同页多个喇叭不会一起弹。
final ValueNotifier<TtsFailure?> ttsSpeakError = ValueNotifier<TtsFailure?>(null);


const MethodChannel _ch = MethodChannel('xxmz/tts');

/// 每条朗读任务「念完」时的一次性回调（按 id 存）。
/// 安卓侧在最后一段播完后回 `done(id)`，这里对应上就把它调出来——
/// 连续朗读靠它接下一页，不用去轮询 ttsCurrent。
final Map<String, void Function()> _doneById = <String, void Function()>{};

bool _inited = false;
bool _ready = false;
bool _hasChinese = false;

/// 测试用开关：可在非安卓宿主上验证通道协议。
bool? _forceAvailable;

/// 只有安卓有原生实现；iOS/桌面仍返回 false（按钮自动隐藏，不会点了没反应）。
bool ttsAvailable() => _forceAvailable ?? Platform.isAndroid;

/// 仅供测试：强制认为引擎可用（配合 TestDefaultBinaryMessengerBinding 断言通道协议）。
@visibleForTesting
void debugSetTtsAvailable(bool v) => _forceAvailable = v;

/// 测试用：把「接了任务却没开口」的看门狗超时改短。
void debugSetOpenWatchdogDelay(Duration d) => _openWatchdogDelay = d;

bool ttsHasChineseVoice() => _hasChinese;
bool ttsVoicesLoaded() => _ready;
bool ttsNeuralReady() => false;

/// 本机是否已装好本地语音包（装了就不再依赖系统引擎，见 services/sherpa/）。
bool ttsOfflineReady() => SherpaVoice.instance.canSpeakOffline;

/// 「点了喇叭也不会出声」：安卓上系统引擎没就绪/没中文语音，且没有本地语音包。
///
/// 用途：喇叭按钮被点时据此顶一个「要不要下个语音包」的提示，
/// 而不是让用户对着一个不响的按钮反复点（这正是用户报的原问题）。
bool ttsNeedsPackHint() =>
    ttsAvailable() &&
    !SherpaVoice.instance.canSpeakOffline &&
    (!_ready || !_hasChinese);

/// 启动时调一次：初始化系统 TTS 引擎并探测中文支持。
Future<void> ttsInit() async {
  if (!TtsSettings.instance.loaded) await TtsSettings.instance.load();
  // 本地语音包：读设置 + 扫盘（毫秒级，不扫大文件）。不 await，别拖冷启动。
  unawaited(SherpaVoice.instance.init());
  if (!ttsAvailable()) return;
  if (_inited) return;
  try {
    final map = await _ch.invokeMapMethod<String, dynamic>('init');
    _ready = map?['ready'] == true;
    _hasChinese = map?['chinese'] == true;
    // 上次选过的语音包：重装/重启后继续用它（引擎没装这个包时保持默认）
    final saved = TtsSettings.instance.voiceName;
    if (_ready && saved.isNotEmpty) {
      try {
        await _ch.invokeMethod<bool>('setVoice', {'name': saved});
      } catch (_) {}
    }
    // 把当前预设的语音包提前切好：用户一开始朗读，音色就已经是目标状态，
    // speak 时的 _applySlotVoice 直接是空操作（手选过语音包时上面已生效）。
    await _applySlotVoice();
    _ch.setMethodCallHandler((call) async {
      // 原生引擎自己报「这段念不了」（例如引擎拒读 / 不支持的字符）：
      // 直接交给界面讲清楚，别让它表现成静音。
      if (call.method == 'started') {
        // 引擎真的开口了：撤掉看门狗，并把「出声了」记进诊断。
        final id = call.arguments as String?;
        if (id != null) {
          _clearOpenWatchdog(id);
          ttsDiag('开口 id=$id');
        }
        return null;
      }
      if (call.method == 'failed') {
        final m = (call.arguments as Map?)?.cast<String, dynamic>();
        _failSpeak(
          '${m?['id'] ?? ''}',
          '${m?['message'] ?? '手机朗读引擎拒绝了这段文字'}',
        );
        return null;
      }
      if (call.method == 'done') {
        final id = call.arguments as String?;
        if (id != null) {
          _clearOpenWatchdog(id);
          ttsDiag('念完 id=$id');
        }
        void Function()? cb;
        if (id != null) {
          cb = _doneById.remove(id);
        } else if (_doneById.isNotEmpty) {
          // 引擎没报 id（少见）：只可能有一个在念的任务，取它。
          cb = _doneById.remove(_doneById.keys.first);
        }
        if (id == null || ttsCurrent.value == id) ttsCurrent.value = null;
        cb?.call();
      }
      return null;
    });
    // 初始化成功才记 _inited：失败（引擎没装/驱动异常）时下次点喇叭会重试，
    // 否则整个进程生命周期只试一次，用户重启 App 之前一直「点了没反应」。
    _inited = true;
  } catch (e) {
    _ready = false;
    debugPrint('TTS 初始化失败：$e');
  }
  ttsReadyTick.value++;
}

/// 本机已装的中文语音包（引擎未就绪时为空表）。
Future<List<TtsVoiceOption>> ttsListVoices() async {
  if (!ttsAvailable()) return const <TtsVoiceOption>[];
  try {
    final map = await _ch.invokeMapMethod<String, dynamic>('voices');
    // voices 现在会先 ensureTts：引擎刚初始化完成时，这里能一并拿到 ready/chinese，
    // 顺手同步本地状态——否则会出现「设置页读到了语音包，朗读却以为引擎没就绪」。
    if (map != null) {
      if (map['ready'] != null) _ready = map['ready'] == true;
      if (map['chinese'] != null) _hasChinese = map['chinese'] == true;
    }
    final raw = (map?['voices'] as List?) ?? const [];
    return raw.map((e) {
      final m = (e as Map).cast<String, dynamic>();
      return TtsVoiceOption(
        name: '${m['name'] ?? ''}',
        label: '${m['label'] ?? ''}',
        locale: '${m['locale'] ?? ''}',
        network: m['network'] == true,
        gender: '${m['gender'] ?? ''}',
      );
    }).where((v) => v.name.isNotEmpty).toList();
  } catch (e) {
    debugPrint('读取语音包列表失败：$e');
    return const <TtsVoiceOption>[];
  }
}

/// 切换语音包；[name] 为空串表示恢复引擎默认。返回是否切换成功。
Future<bool> ttsSetVoice(String name) async {
  if (!ttsAvailable()) return false;
  try {
    final ok = await _ch.invokeMethod<bool>('setVoice', {'name': name}) ?? false;
    if (ok) {
      // 手选语音包会改变「谁优先」：清掉预设的已切标记，
      // 回到「自动优选」时下一次朗读才会重新匹配预设音色。
      _appliedSlot = null;
      // 手选系统语音包 = 想用系统引擎：把「本地语音包」的选用撤掉，
      // 否则本地包一直优先，用户会以为「切了语音包没反应」。
      await SherpaVoice.instance.clearActive();
      await TtsSettings.instance.setVoiceName(name);
    }
    return ok;
  } catch (e) {
    debugPrint('切换语音包失败：$e');
    return false;
  }
}

/// 按当前风格档去系统语音包里找对应音色（找不到就返回 null，只做音调语速近似）。
///
/// 安卓没法内置语音包，只能从**已装**的里面挑：各厂家命名五花八门，
/// 所以这里按关键词匹配（见 TtsVoiceSlots.nativeHints），命中 displayName/name 任意其一即用。
/// 用户手动选过语音包时不动——手选优先于预设。
Future<String?> _voiceForSlot(TtsVoiceSlot slot) async {
  if (slot.nativeHints.isEmpty) return null;
  final list = await ttsListVoices();
  if (list.isEmpty) return null;
  // 引擎明确报了性别的，先按性别挑（比关键词可靠得多）
  final wantGender = slot.nativeHints.contains('female')
      ? 'female'
      : (slot.nativeHints.contains('male') ? 'male' : '');
  if (wantGender.isNotEmpty) {
    for (final v in list) {
      if (v.gender == wantGender) return v.name;
    }
  }
  for (final hint in slot.nativeHints) {
    final h = hint.toLowerCase();
    for (final v in list) {
      if ('${v.label} ${v.name}'.toLowerCase().contains(h)) return v.name;
    }
  }
  return null;
}

/// 记一次「这次没出声」：清掉高亮、丢掉一次性回调，把原因交给界面。
void _failSpeak(String id, String message) {
  _clearOpenWatchdog(id);
  _doneById.remove(id);
  if (ttsCurrent.value == id) ttsCurrent.value = null;
  debugPrint('朗读没出声：$message（id=$id）');
  ttsDiag('失败 id=$id $message');
  ttsSpeakError.value = TtsFailure(id, message);
}

/// 「接了任务却没开口」的看门狗（D286）。
///
/// 安卓引擎遇到它念不出的字符时，可能 `speak()` 返回成功之后**什么都不做**：
/// 不 onStart、不 onError、不 onDone —— 界面上的表现就是喇叭一直亮着、
/// 一点声音都没有，用户连「为什么」都看不到（用户实报的原话就是这句）。
/// 这里在投出任务后挂一个一次性定时器：引擎真开口（原生 `started` 回调）就撤掉，
/// 8 秒还没开口就当作失败讲清楚，并清掉高亮的图标。
///
/// 只用一次性 Timer，开口/念完/失败立刻取消——没有常驻定时器（性能红线）。
Timer? _openWatchdog;
String? _watchdogId;

/// 看门狗超时（测试里改成毫秒级）。
Duration _openWatchdogDelay = const Duration(seconds: 8);

void _armOpenWatchdog(String id) {
  _cancelOpenWatchdog();
  _watchdogId = id;
  _openWatchdog = Timer(_openWatchdogDelay, () {
    if (_watchdogId != id || ttsCurrent.value != id) return;
    ttsDiag('8 秒没开口 id=$id');
    _failSpeak(
      id,
      '手机朗读引擎接了任务却没出声：这段文字里有它念不出的字符。'
      '可以在「语音包设置」里装一个本地语音包再试，'
      '或者把「朗读诊断」里的内容发给我们',
    );
  });
}

void _clearOpenWatchdog(String id) {
  if (_watchdogId != id) return;
  _cancelOpenWatchdog();
}

void _cancelOpenWatchdog() {
  _openWatchdog?.cancel();
  _openWatchdog = null;
  _watchdogId = null;
}

void ttsSpeak(
  String text, {
  String id = '__default__',
  double rate = 1.0,
  void Function()? onDone,
}) {
  // 导入的书（PDF/EPUB/MOBI 抽取）常带控制字符、BOM、`@@CHAPTER@@` 标记：
  // 安卓引擎遇到会整段拒读，用户听到的就是「一句都没有」。
  final body = sanitizeForSpeech(text);
  ttsDiag('speak id=$id 原=${text.length}字 待念=${body.length}字 '
      '路=${SherpaVoice.instance.canSpeakOffline ? '本地语音包' : '系统引擎'}');
  if (body.isEmpty) {
    _failSpeak(id, '这一段没有可朗读的文字');
    return;
  }
  // ---- 本地语音包优先 ----
  // 用户选了本地包（或手机根本没有系统引擎）时，合成与播报全走 sherpa，
  // 不再碰系统 TTS：这条路能出声的概率 100%（模型是自己下载的）。
  final sherpa = SherpaVoice.instance;
  if (sherpa.canSpeakOffline) {
    _doneById.remove(id);
    ttsCurrent.value = id;
    final speed = rate * TtsSettings.instance.preset.rate;
    // 临时 wav 的清理交给引擎按任务号做（sherpaWavPath / _cleanStaleWav）：
    // 早先在这里「开念前异步删整个目录」，会和刚写出来的新 wav 撞车——
    // 新文件刚落地就被删，播放器拿到的路径指向空气，用户听到的是「放不出声音」。
    final accepted = sherpa.speak(
      body,
      taskId: id,
      speed: speed,
      onDone: () {
        if (ttsCurrent.value == id) ttsCurrent.value = null;
        onDone?.call();
      },
      onError: (String m) {
        // 载入失败 / 合成失败：以前只写 debugPrint，用户侧就是「点了没声音」。
        // 这里必须让界面说话，否则用户只能报「不能发音」，我们连原因都拿不到。
        _failSpeak(id, '本地语音包朗读失败：$m');
      },
    );
    // 选用的本地语音包不在盘上（被清理/装坏）时 speak() 直接返回 false，
    // 不会有任何回调 —— 不接住就是永远的静音。
    ttsDiag('本地语音包已接下 id=$id accepted=$accepted');
    if (!accepted && ttsCurrent.value == id) {
      _failSpeak(id, '本地语音包没接住这段朗读，去「语音包设置」里重新安装一次');
    }
    return;
  }
  if (!_inited) {
    // 首次点击才初始化（正常路径在 main() 里已经 init 过）
    ttsInit().then((_) {
      // 引擎没就绪但装了本地语音包：重投一次，走上面 sherpa 那条路。
      if (_ready || SherpaVoice.instance.canSpeakOffline) {
        ttsSpeak(body, id: id, rate: rate, onDone: onDone);
      } else {
        _failSpeak(id, '这台手机没有可用的中文语音引擎，点喇叭不会出声');
      }
    });
    return;
  }
  _doneById.remove(id);
  if (onDone != null) _doneById[id] = onDone;
  ttsCurrent.value = id;
  // 风格预设：语速在调用方的 rate 上再乘预设倍数，音调交给预设（安卓引擎范围 0.5~2.0）
  final preset = TtsSettings.instance.preset;
  // 先切语音包、再发 speak：setVoice 与 speak 走同一条 MethodChannel、按序到达，
  // 保证 speak 到达时音色已是目标状态——否则异步切音落在朗读中途，就是「突然变声」。
  _applySlotVoice().then((_) {
    // 切音完成时本任务可能已被更新的任务取代（用户点了别的喇叭 / 停止 / 切换模式）：
    // 只给「当前任务」发 speak，避免旧任务的 speak 迟到后插队。
    if (ttsCurrent.value != id) return;
    _ch.invokeMethod<bool>('speak', {
      'text': body,
      'id': id,
      'rate': rate * preset.rate,
      'pitch': preset.pitch,
    }).then((ok) {
      if (ok != true && ttsCurrent.value == id) {
        _failSpeak(id, '手机朗读引擎没有接下这段朗读（可能没装中文语音包）');
      } else if (ok == true) {
        ttsDiag('系统引擎接下 id=$id');
        // 接下了不等于会出声：引擎可能静默丢掉任务。等它真开口（started）。
        _armOpenWatchdog(id);
      }
    }).catchError((Object e) {
      if (ttsCurrent.value == id) _failSpeak(id, '朗读通道出错：$e');
    });
  });
}

/// 把当前风格档对应的系统语音包设上去（手选过语音包、或档位没关键词时跳过）。
/// 失败/没找到都静默：音调语速预设仍然生效，不该因为选不到音色就静默不读。
///
/// **必须在 speak 之前 await**：`engine.setVoice` 在系统引擎上立即生效，落在
/// 朗读中途就是突兀的「变声」——连续朗读首段念白很长，异步切音几乎必然落在中途。
/// MethodChannel 调用按通道 FIFO，等切音完成再发 speak，setVoice 必先于 speak 到达。
///
/// 同一档位一次会话只切一次（完成后才记 [_appliedSlot]）；进行中的切音对同档位
/// 调用方共享，避免重复 setVoice。
Future<void> _applySlotVoice() {
  final settings = TtsSettings.instance;
  if (settings.voiceName.isNotEmpty) return Future.value();
  final slot = TtsVoiceSlots.byId(settings.presetId);
  if (slot.nativeHints.isEmpty) return Future.value();
  if (_appliedSlot == slot.id) return Future.value();
  if (_slotVoicePending != null && _slotVoiceSlotId == slot.id) {
    return _slotVoicePending!;
  }
  final f = _switchSlotVoice(slot, settings);
  _slotVoicePending = f;
  _slotVoiceSlotId = slot.id;
  f.whenComplete(() {
    if (_slotVoicePending == f) {
      _slotVoicePending = null;
      _slotVoiceSlotId = null;
    }
  });
  return f;
}

/// 真正切语音包：按预设找音色并调用 setVoice。
/// 无论成功、失败还是没匹配到语音包，都记入 [_appliedSlot]——
/// 播放中途反复重切，就是反复「变声」。
Future<void> _switchSlotVoice(TtsVoiceSlot slot, TtsSettings settings) async {
  final name = await _voiceForSlot(slot);
  if (name == null) {
    // 没匹配到语音包：只做音调语速近似，不切音色。
    _appliedSlot = slot.id;
    return;
  }
  if (settings.voiceName.isNotEmpty) {
    // 等语音包列表期间用户手选了语音包：以手选为准。
    _appliedSlot = slot.id;
    return;
  }
  try {
    final ok = await _ch.invokeMethod<bool>('setVoice', {'name': name});
    if (ok == true) {
      _appliedSlot = slot.id;
      return;
    }
  } catch (_) {}
  // 切换失败：**不**记入 [_appliedSlot]，下一次开念前重试一次。
  // 重试只会发生在「开口前」（ttsSpeak 里 await 完再 speak），不在朗读中途，
  // 所以不会带来变声；反过来若记入了，引擎一旦丢了音色就整个会话都回到默认音。
  debugPrint('预设语音包切换失败，下次开念前重试：$name');
}

/// 进行中的语音包切换 Future（同档位调用方共享）。
Future<void>? _slotVoicePending;
String? _slotVoiceSlotId;

/// 上一次按风格档设过的系统语音（避免每次朗读都重设一遍）。
/// 只在切换完成后记录，避免「切音落在朗读中途」的变声问题。
String? _appliedSlot;

void ttsStop() {
  ttsCurrent.value = null;
  _doneById.clear();
  _cancelOpenWatchdog();
  // 本地语音包可能正在念：两条路都要停，否则停完还在响
  SherpaVoice.instance.stop();
  if (!_inited) return;
  _ch.invokeMethod<void>('stop').catchError((Object _) {});
}

/// 暂停朗读（保留当前进度，可继续）。
///
/// 两条发音路径都要暂停：本地语音包（sherpa，D291 补上）与系统 TTS 引擎。
/// 以前只暂停了系统引擎，用本地语音包时点暂停声音照旧，连续朗读还会自己翻页。
void ttsPause() {
  if (SherpaVoice.instance.speaking.value) {
    SherpaVoice.instance.pause();
  }
  if (!_inited) return;
  _cancelOpenWatchdog();
  _ch.invokeMethod<void>('pause').catchError((Object _) {});
}

/// 继续朗读（从暂停处接上）。
void ttsResume() {
  final sherpaSpeaking = SherpaVoice.instance.speaking.value;
  if (sherpaSpeaking) {
    SherpaVoice.instance.resume();
  }
  if (!_inited) return;
  _ch.invokeMethod<void>('resume').catchError((Object _) {});
  if (!sherpaSpeaking) {
    final id = ttsCurrent.value;
    if (id != null) _armOpenWatchdog(id);
  }
}

/// 提前合成下一段音频：安卓是系统 TTS 本地离线合成，没有网络等待，无需预热。
void ttsPrefetch(String text, {double rate = 1.0}) {}

/// 连续朗读的「后台保活」开关：把 Dart 侧的后台续播要求告诉安卓原生（D295）。
///
/// 只在 Dart 侧不喊停（ttsBackgroundKeepAlive）不够：App 退到后台会被系统当
/// 缓存进程冻结、息屏后 CPU 还会休眠；而朗读靠本进程里的回调一段段接力
/// （念完一段回 done 才接下一页，本地语音包每句播完才播下一句），进程一停
/// 就断在当前这句/页。原生侧据此起/收 mediaPlayback 前台服务 + WakeLock。
void ttsSetBackgroundKeepAlive(bool on) {
  if (!ttsAvailable()) return;
  _ch.invokeMethod<void>('keepAlive', {'on': on}).catchError((Object _) {});
}
