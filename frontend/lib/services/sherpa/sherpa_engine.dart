// 本地语音包（sherpa-onnx VITS）的**合成 + 播放**调度。
//
// 结构：
//   · 合成在独立 isolate 里跑（`Isolate.spawn`）——FFI 合成是同步阻塞调用，
//     放主 isolate 会把 UI 冻住（点击无响应 = 用户以为 App 卡死）。
//   · 播放交给安卓原生（通道 `xxmz/audio`：首选 AudioTrack 喂裸 PCM，
//     MediaPlayer 兜底），播完回 `done`、播不出来回 `failed`，这样才能像系统 TTS
//     一样在「念完」时接下一段（连续朗读靠它）。
//   · 流水线：第 i 块在念的时候，后台已在合成下一块，尽量减少块间空档。
//   · 停顿治理：短句均衡合并成块（D319 起不再让首句单独成块），且每块 wav 裁掉首尾静音。
//
// 性能红线：没有常驻 Timer/动画。唯一的定时器是每句一次的「兜底超时」
// （防止某些机型 MediaPlayer 不回调 done 导致连续朗读永远卡住），
// 每句播完立刻取消。
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'sherpa_text.dart';
import 'wav_pcm16.dart';

/// 临时 wav 的文件名：只用 ASCII 任务号，**绝不**用任务 id 拼。
///
/// 导入书的朗读 id 形如 `reader-page-imp:xxx-0#7`，冒号被直接拼进文件名过；
/// 个别 ROM 的文件层/播放器对名字里的冒号、全角字符、空格处理不一致，
/// 会出现「文件明明在、播放器就是打不开」。名字与内容无关后，这类干扰归零。
String sherpaWavPath(Directory dir, int seq, int index) =>
    '${dir.path}${Platform.pathSeparator}tts_${seq}_$index.wav';

/// 播报通道（MainActivity.kt 里实现 play/stop，播完回 done）。
const MethodChannel kSherpaAudioChannel = MethodChannel('xxmz/audio');

/// 原生 `play` 的回执 → (播起来了没, 原因)。
///
/// 原生从 1.7.24 的 `Boolean` 改成 `{ok, reason, detail}`：`reason` 是给用户看的一句
/// 中文（拼进「放不出声音：…」里），`detail` 是技术细节（进朗读诊断）。
/// 老版本原生只会回 true/false，这里一并兼容。
({bool ok, String reason}) parsePlayResult(Object? res) {
  if (res is bool) return (ok: res, reason: '');
  if (res is Map) {
    final ok = res['ok'] == true;
    final reason = '${res['reason'] ?? ''}'.trim();
    return (ok: ok, reason: ok ? '' : reason);
  }
  if (res == null) return (ok: false, reason: '');
  return (ok: false, reason: '');
}

/// 载入模型需要的全部路径（由 sherpa_platform 层按包目录算好）。
class SherpaLoadSpec {
  const SherpaLoadSpec({
    required this.key,
    required this.model,
    required this.lexicon,
    required this.tokens,
    required this.ruleFsts,
    this.threads = 2,
  });

  /// 用来判断「模型是否已经加载过」（同一个包不重复加载，省 1~3 秒）。
  final String key;
  final String model;
  final String lexicon;
  final String tokens;

  /// 形如 `a.fst,b.fst`（绝对路径，逗号分隔）——数字/日期读法规则。
  final String ruleFsts;
  final int threads;

  Map<String, Object> toMessage() => <String, Object>{
        'model': model,
        'lexicon': lexicon,
        'tokens': tokens,
        'ruleFsts': ruleFsts,
        'threads': threads,
      };
}

/// 一次朗读任务。
class _Task {
  _Task({
    required this.id,
    required this.seq,
    required this.sentences,
    required this.sid,
    required this.speed,
    required this.wavDir,
    required this.onDone,
    required this.onError,
  });

  final String id;

  /// 任务号：只用于区分临时 wav 文件（见 sherpaWavPath）。
  final int seq;
  final List<String> sentences;
  final int sid;
  final double speed;
  final Directory wavDir;
  final void Function() onDone;
  final void Function(String message) onError;

  final Map<int, String> wavs = <int, String>{};
  int requested = 0; // 下一个要发去合成的下标
  int next = 0; // 下一个要播的下标
  bool playing = false;
  bool paused = false;
  /// 暂停瞬间恰好播完当前句：继续时直接接下一句，不要卡住或重念。
  bool advanceOnResume = false;
  bool stopped = false;
  bool finished = false;
  Timer? safety;

  /// 「一句音频都没合成出来」的兜底计时器（见 speak()）。
  Timer? stall;

  /// 连续播放失败次数：两次说明这台手机的播放器打不开这些 wav，如实报错别静默。
  int playFails = 0;

  /// 有多少句是「兜底超时」收的尾（原生一直没回 done）——整页都这样说明没声音。
  int timerEnds = 0;

  /// 有多少句根本没合成出音频（引擎返回空 / 文件是空的）。
  /// 整页都为 0 时不能「静悄悄念完」，那等于没声音也没提示。
  int noAudio = 0;
}

class SherpaEngine {
  SherpaEngine._();

  static final SherpaEngine instance = SherpaEngine._();

  Isolate? _iso;
  SendPort? _cmd;
  ReceivePort? _events;
  String _loadedKey = '';
  Completer<void>? _loading;
  _Task? _task;
  int _taskSeq = 0;
  bool _audioHooked = false;

  /// 正在合成/播放（UI 用来显示「正在准备…」这类状态）。
  final ValueNotifier<bool> busy = ValueNotifier<bool>(false);

  /// 模型是否已载入（首句等待更久，状态文案要区分）。
  final ValueNotifier<bool> loaded = ValueNotifier<bool>(false);

  /// 懒加载的兜底错误消息（给 UI 直接显示）。
  static final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  Future<void> load(SherpaLoadSpec spec) async {
    if (_loadedKey == spec.key && _iso != null) return;
    _killWorker();
    await _ensureWorker(spec);
  }

  Future<void> _ensureWorker(SherpaLoadSpec spec) async {
    if (_iso != null && _loadedKey == spec.key) return;
    _killWorker();
    final completer = Completer<void>();
    _loading = completer;
    final events = ReceivePort();
    _events = events;
    events.listen(_onEvent);
    // 先记下 spec 再 spawn：工作线程的第一步就是把自己的 SendPort 发回来，
    // 那个消息可能在 `await spawn` 的间隙就到了，届时必须能直接发 init。
    _pendingSpec = spec;
    _iso = await Isolate.spawn(
      _workerMain,
      events.sendPort,
      debugName: 'sherpa-tts',
      onExit: events.sendPort,
      onError: events.sendPort,
    );
    // 等工作线程把库与模型都载好再返回：第一句不能撞上「还没 ready」。
    await completer.future.timeout(
      const Duration(seconds: 40),
      onTimeout: () {
        throw StateError('语音包载入超时（模型太大或内存不足）');
      },
    );
  }

  SherpaLoadSpec? _pendingSpec;

  /// 从工作线程发来的第一条消息：它的 SendPort，用它发 init。
  void _onEvent(dynamic msg) {
    if (msg == null) return;
    if (msg is SendPort) {
      _cmd = msg;
      final spec = _pendingSpec;
      if (spec != null) {
        msg.send(<String, Object>{'cmd': 'init', ...spec.toMessage()});
      }
      return;
    }
    if (msg is List) {
      // onError 发的是 [错误文本, 调用栈]；onExit 发 null（已在上面返回）。
      final detail = msg.isEmpty ? '' : '${msg.first}';
      _fail('语音合成线程出错：$detail');
      return;
    }
    if (msg is! Map) return;
    switch ('${msg['t']}') {
      case 'ready':
        _loadedKey = _pendingSpec?.key ?? '';
        loaded.value = true;
        _loading?.complete();
        _loading = null;
        break;
      case 'fail':
        _fail('${msg['msg'] ?? '语音包载入失败'}');
        break;
      case 'wav':
        _onWav(msg);
        break;
      case 'err':
        _onGenError(msg);
        break;
    }
  }

  void _fail(String message) {
    lastError.value = message;
    loaded.value = false;
    _loadedKey = '';
    final c = _loading;
    _loading = null;
    if (c != null && !c.isCompleted) {
      c.completeError(StateError(message));
    }
    final t = _task;
    if (t != null && !t.finished) _finish(t, error: message);
    _killWorker();
  }

  void _onWav(Map msg) {
    final t = _task;
    if (t == null || t.stopped || t.finished) return;
    if ('${msg['id']}' != t.id) return; // 旧任务的迟到结果，丢掉
    final index = (msg['index'] as num?)?.toInt() ?? -1;
    final path = '${msg['path'] ?? ''}';
    if (index < 0 || path.isEmpty) return;
    if (!_wavPlayable(path)) {
      // 文件在、但只有 44 字节头（0 帧）：播放器只会报「打不开」，
      // 用户听到的是一段静音。按「这句没合成出声音」处理，别算成播放失败。
      _onGenError(<String, Object?>{
        'id': t.id,
        'index': index,
        'msg': '这句没合成出声音（合成结果里没有音频数据）',
      });
      return;
    }
    t.wavs[index] = path;
    t.stall?.cancel();
    t.stall = null;
    if (!t.paused && !t.playing && t.next == index) _playNext(t);
  }

  void _onGenError(Map msg) {
    final text = '${msg['msg'] ?? '合成失败'}';
    lastError.value = text;
    final t = _task;
    if (t == null || t.stopped || t.finished) return;
    if ('${msg['id']}' != t.id) return;
    debugPrint('本地语音包合成失败：$text');
    t.noAudio++;
    // 单句失败不该整个任务哑掉：跳过它继续念后面的。
    t.next = ((msg['index'] as num?)?.toInt() ?? t.next) + 1;
    t.playing = false;
    _pump(t);
    // 暂停中跳过失败句，不推进播放；继续时再从 t.next 接上。
    if (t.paused) return;
    if (t.next >= t.sentences.length) {
      _finishIfSilent(t);
    } else {
      _playNext(t);
    }
  }

  /// 一句音频都没合成出来时，别「念完了」——那在用户侧等于没声音也没提示。
  void _finishIfSilent(_Task t) {
    // 整页都是靠兜底超时收的尾：原生一句 done 都没回过 → 声音压根没出来。
    // 这种「静悄悄翻到下一页」用户只会觉得没声音，必须说明。
    if (t.sentences.isNotEmpty && t.timerEnds >= t.sentences.length) {
      _finish(t, error: '本地语音包这一页一句都没播出来（手机的播放器一直没有回音）');
      return;
    }
    if (t.noAudio >= t.sentences.length) {
      _finish(t, error: '本地语音包念不出这一页（文字里没有它能念的字）');
      return;
    }
    _finish(t);
  }

  /// 能播的最低要求：文件在、且 44 字节 WAV 头之后还有数据。
  bool _wavPlayable(String path) {
    try {
      final f = File(path);
      return f.existsSync() && f.lengthSync() > 44;
    } catch (_) {
      return false;
    }
  }

  /// 开念前清掉**别的任务**留下的 wav（只碰 `tts_` 前缀、任务号不是本次的）。
  ///
  /// 以前是「开念前异步删整个临时目录」，会和刚落地的新 wav 撞车：
  /// 新文件被删掉，播放器拿到的路径指向空气 → 用户听到「放不出声音」。
  Future<void> _cleanStaleWav(Directory dir, int keepSeq) async {
    try {
      if (!await dir.exists()) return;
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final name = e.path.split(Platform.pathSeparator).last;
        if (!name.startsWith('tts_')) continue;
        final parts = name.split('_');
        if (parts.length < 2) continue;
        final seq = int.tryParse(parts[1]);
        if (seq == null || seq == keepSeq) continue;
        try {
          await e.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// 开始朗读。同一个 id 再次调用 = 上一个任务作废。
  void speak({
    required String taskId,
    required String text,
    required Directory wavDir,
    int sid = 0,
    double speed = 1.0,
    void Function()? onDone,
    void Function(String message)? onError,
  }) {
    final sentences = groupSentencesForTts(splitSentences(text));
    if (sentences.isEmpty) {
      onDone?.call();
      return;
    }
    _hookAudio();
    final old = _task;
    if (old != null && !old.finished) {
      old.stopped = true;
      old.finished = true;
      old.safety?.cancel();
    }
    final seq = ++_taskSeq;
    final id = '$taskId#$seq';
    final task = _Task(
      id: id,
      seq: seq,
      sentences: sentences,
      sid: sid,
      speed: speed,
      wavDir: wavDir,
      onDone: onDone ?? () {},
      onError: onError ?? (String m) => lastError.value = m,
    );
    _task = task;
    busy.value = true;
    // 顺手清掉上一次任务留下的 wav（按任务号隔离，碰不到本任务刚写的文件）。
    unawaited(_cleanStaleWav(task.wavDir, seq));
    // 兜底：合成线程一句 wav 都没吐出来（内存不足 / 模型文件不完整）时，
    // 界面会一直停在「正在准备」、喇叭一直亮着，用户听到的就是「点了没声音」。
    // 一句话合成通常 1~3 秒，25 秒还没有第一句就当失败讲清楚。
    task.stall = Timer(const Duration(seconds: 25), () {
      if (!identical(_task, task) || task.finished || task.stopped) return;
      if (task.wavs.isNotEmpty) return;
      debugPrint('本地语音包合成超时（25 秒没有一句音频）');
      _finish(
        task,
        error: '本地语音包合成超时：可能是手机内存不够，或语音包文件不完整'
            '（去「语音包设置」里重新装一次）',
      );
    });
    _pump(task);
  }

  void _pump(_Task t) {
    if (t.stopped || t.finished) return;
    final cmd = _cmd;
    if (cmd == null) {
      // 合成线程没起来：以前这里直接 return，任务永远停在这一步（用户看到的就是
      // 喇叭一直亮着、没声音、也没提示）。如实报错让用户去重装语音包。
      _finish(t, error: '语音合成线程没起来，去「语音包设置」里重新装一次本地语音包');
      return;
    }
    // 只预取一块：内存里同时只有 1~2 个 wav，低端机不至于被 44.1k 音频撑爆。
    while (t.requested < t.sentences.length && t.requested <= t.next + 1) {
      final i = t.requested;
      final path = sherpaWavPath(t.wavDir, t.seq, i);
      cmd.send(<String, Object>{
        'cmd': 'gen',
        'id': t.id,
        'index': i,
        'text': t.sentences[i],
        'sid': t.sid,
        'speed': t.speed,
        'path': path,
      });
      t.requested++;
    }
  }

  void _playNext(_Task t) {
    if (t.stopped || t.finished || t.paused) return;
    final path = t.wavs[t.next];
    if (path == null) return; // 还没合成好：等 wav 事件来再播
    t.playing = true;
    final index = t.next;
    kSherpaAudioChannel
        .invokeMethod<Object?>('play', <String, Object>{'path': path, 'id': t.id})
        .then((Object? res) {
      // 播放起不来（个别机型打不开这段音频）：原生会带一句原因回来（D287）。
      final out = parsePlayResult(res);
      if (out.ok) return;
      _playFailed(t, index, out.reason);
    }).catchError((Object e) {
      debugPrint('本地语音包播放失败：$e');
      _playFailed(t, index, '这段音频没能交给手机播放（$e）');
    });
    _armSafety(t, index);
  }

  /// 给当前句挂兜底超时：按字数估算时长，超时还没收到 done 就自己往下走。
  /// 暂停时取消、继续时重挂（暂停期间不能误判读完翻页）。
  void _armSafety(_Task t, int index) {
    t.safety?.cancel();
    if (t.paused) return;
    final est = estimateSpeechMs(t.sentences[index].length, speed: t.speed);
    t.safety = Timer(Duration(milliseconds: est + 8000), () {
      if (identical(_task, t) &&
          !t.finished &&
          !t.paused &&
          index == t.next) {
        debugPrint('本地语音包播放超时，跳过当前句');
        t.timerEnds++;
        _advance(t);
      }
    });
  }

  /// 一句没播起来：跳过它继续；连续两句都播不出来就如实报错——
  /// 那说明这台手机的播放器打不开这些 wav，整页都会哑掉，不能再「默默跳过」。
  /// [reason] 是原生给的原因（D287），会拼进用户看的那句话里。
  void _playFailed(_Task t, int index, [String reason = '']) {
    if (!identical(_task, t) || t.finished || t.stopped) return;
    if (index != t.next) return;
    t.playFails++;
    if (t.playFails >= 2) {
      final tail = reason.isEmpty ? '' : '：$reason';
      _finish(t, error: '本地语音包放不出声音$tail');
      return;
    }
    _advance(t);
  }

  void _advance(_Task t) {
    if (t.stopped || t.finished || t.paused) return;
    t.safety?.cancel();
    t.safety = null;
    t.playing = false;
    t.next++;
    if (t.next >= t.sentences.length) {
      _finishIfSilent(t);
      return;
    }
    _pump(t);
    _playNext(t);
  }

  void _finish(_Task t, {String? error}) {
    if (t.finished && error == null) return;
    t.finished = true;
    t.safety?.cancel();
    t.safety = null;
    t.stall?.cancel();
    t.stall = null;
    busy.value = false;
    if (error != null) {
      t.onError(error);
    } else {
      t.onDone();
    }
  }

  /// 暂停：停住当前句的播放，保留音频缓冲与进度（继续时从暂停处接上）。
  ///
  /// 原生 AudioTrack/MediaPlayer 支持真暂停；个别机型不支持时退化为停掉本条，
  /// 继续时把当前这一句重念一遍，绝不出现「暂停了还在响」。
  Future<bool> pause() async {
    final t = _task;
    if (t == null || t.stopped || t.finished) return false;
    if (t.paused) return true;
    t.paused = true;
    t.safety?.cancel();
    t.safety = null;
    t.stall?.cancel();
    t.stall = null;
    if (!t.playing) return true;
    bool ok = false;
    try {
      ok = await kSherpaAudioChannel.invokeMethod<bool>('pause') == true;
    } catch (_) {}
    // 等回执时用户又点了继续：别再补一发 stop 把声音掐了
    if (!t.paused) return true;
    if (!ok) {
      t.playing = false;
      try {
        await kSherpaAudioChannel.invokeMethod<void>('stop');
      } catch (_) {}
    }
    return true;
  }

  /// 继续：从暂停处接着播放（暂停瞬间刚好播完则直接接下一句）。
  Future<void> resume() async {
    final t = _task;
    if (t == null || t.stopped || t.finished) return;
    if (!t.paused) return;
    t.paused = false;
    if (t.advanceOnResume) {
      t.advanceOnResume = false;
      t.playing = false;
      t.next++;
      if (t.next >= t.sentences.length) {
        _finishIfSilent(t);
        return;
      }
      _pump(t);
      _playNext(t);
      return;
    }
    if (t.playing) {
      bool ok = false;
      try {
        ok = await kSherpaAudioChannel.invokeMethod<bool>('resume') == true;
      } catch (_) {}
      if (t.paused || t.stopped || t.finished) return;
      if (ok) {
        _armSafety(t, t.next);
        return;
      }
      t.playing = false;
    }
    if (t.next >= t.sentences.length) {
      _finishIfSilent(t);
      return;
    }
    _pump(t);
    _playNext(t);
  }

  /// 停止：立刻停下播放，并让进行中的任务作废（模型留在内存里，下次开念不用重载）。
  void stop() {
    final t = _task;
    if (t != null && !t.finished) {
      t.stopped = true;
      t.finished = true;
      t.safety?.cancel();
      t.safety = null;
      t.stall?.cancel();
      t.stall = null;
    }
    _task = null;
    busy.value = false;
    kSherpaAudioChannel.invokeMethod<void>('stop').catchError((Object _) {});
  }

  void _hookAudio() {
    if (_audioHooked) return;
    _audioHooked = true;
    kSherpaAudioChannel.setMethodCallHandler((call) async {
      if (call.method == 'done') {
        final id = '${call.arguments ?? ''}';
        final t = _task;
        if (t == null || t.finished || t.stopped || t.playing == false) return null;
        if (id != t.id) return null; // 旧播放器迟到的回调
        if (t.paused) {
          // 暂停瞬间刚好播完：记下来，继续时直接接下一句
          t.playing = false;
          t.advanceOnResume = true;
          t.safety?.cancel();
          t.safety = null;
          return null;
        }
        t.playFails = 0; // 这一句真播完了：失败计数重来
        _advance(t);
      } else if (call.method == 'failed') {
        // 播放器中途报错（兜底的 MediaPlayer 走这条）：别当「念完了」混过去。
        final t = _task;
        if (t == null || t.finished || t.stopped) return null;
        final args = call.arguments;
        final id = args is Map ? '${args['id'] ?? ''}' : '';
        if (id.isNotEmpty && id != t.id) return null;
        final reason = args is Map ? '${args['reason'] ?? ''}'.trim() : '';
        _playFailed(t, t.next, reason);
      }
      return null;
    });
  }

  /// 卸载模型（换包 / 退出朗读页时用）；下次开念会重新载入。
  void unload() {
    stop();
    _killWorker();
    loaded.value = false;
    _loadedKey = '';
  }

  void _killWorker() {
    final cmd = _cmd;
    if (cmd != null) {
      try {
        cmd.send(const <String, Object>{'cmd': 'quit'});
      } catch (_) {}
    }
    _events?.close();
    _events = null;
    _iso?.kill(priority: Isolate.immediate);
    _iso = null;
    _cmd = null;
    _pendingSpec = null;
    _loading = null;
    loaded.value = false;
  }
}

/// 工作 isolate 入口：载模型 + 一句句合成写 wav。
void _workerMain(SendPort out) {
  final rp = ReceivePort();
  out.send(rp.sendPort);
  sherpa.OfflineTts? tts;

  rp.listen((dynamic raw) {
    if (raw is! Map) return;
    final cmd = '${raw['cmd']}';
    if (cmd == 'quit') {
      try {
        tts?.free();
      } catch (_) {}
      tts = null;
      rp.close();
      return;
    }
    if (cmd == 'init') {
      try {
        sherpa.initBindings();
        final cfg = sherpa.OfflineTtsConfig(
          model: sherpa.OfflineTtsModelConfig(
            vits: sherpa.OfflineTtsVitsModelConfig(
              model: '${raw['model']}',
              lexicon: '${raw['lexicon']}',
              tokens: '${raw['tokens']}',
            ),
            numThreads: (raw['threads'] as num?)?.toInt() ?? 2,
            debug: false,
            provider: 'cpu',
          ),
          ruleFsts: '${raw['ruleFsts'] ?? ''}',
          // 停顿治理 v3：一次批量合成多句（官方参数），句间空白随批量增大而减少；
          // 静音缩放到上游下限 0.01，句内停顿只留引擎必需的最小值。
          maxNumSentences: 8,
          silenceScale: 0.01,
        );
        final engine = sherpa.OfflineTts(cfg);
        if (engine.sampleRate <= 0) {
          try {
            engine.free();
          } catch (_) {}
          out.send(<String, Object?>{
            't': 'fail',
            'msg': '语音包载入失败：模型文件损坏或不完整，请删除后重新下载',
          });
          return;
        }
        tts = engine;
        out.send(<String, Object>{'t': 'ready'});
      } catch (e) {
        out.send(<String, Object?>{
          't': 'fail',
          'msg': '语音包载入失败：$e',
        });
      }
      return;
    }
    if (cmd == 'gen') {
      final engine = tts;
      if (engine == null) {
        out.send(<String, Object?>{
          't': 'err',
          'id': '${raw['id']}',
          'index': raw['index'],
          'msg': '语音包还没载入',
        });
        return;
      }
      try {
        final audio = engine.generate(
          text: '${raw['text']}',
          sid: (raw['sid'] as num?)?.toInt() ?? 0,
          speed: (raw['speed'] as num?)?.toDouble() ?? 1.0,
        );
        if (audio.samples.isEmpty) {
          out.send(<String, Object?>{
            't': 'err',
            'id': '${raw['id']}',
            'index': raw['index'],
            'msg': '这句没合成出声音（可能是纯符号或生僻字）',
          });
          return;
        }
        final samples = trimSilenceEdges(audio.samples, audio.sampleRate);
        final ms = writeWavPcm16(
          File('${raw['path']}'),
          samples,
          audio.sampleRate,
        );
        out.send(<String, Object?>{
          't': 'wav',
          'id': '${raw['id']}',
          'index': raw['index'],
          'path': '${raw['path']}',
          'ms': ms,
        });
      } catch (e) {
        out.send(<String, Object?>{
          't': 'err',
          'id': '${raw['id']}',
          'index': raw['index'],
          'msg': '$e',
        });
      }
    }
  });
}
