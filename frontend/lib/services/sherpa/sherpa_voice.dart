// 「本地语音包」的总门面（给 UI 用，Web 也能编译）。
//
// 职责：
//   · 记住「装了哪些包、选的是哪个包、用哪个音色编号」——存 SharedPreferences，
//     早于 LocalDb 初始化（见 offline/local_store_keys.dart）。
//   · 下载 / 删除 / 取消，并把进度挂成 ValueNotifier 让页面局部刷新（不留常驻 Timer）。
//   · 朗读与试听都走这里，真正的合成在 sherpa_backend（安卓）。
//
// 与系统 TTS 的分工（重要）：本地语音包是**补充**，不是替代。
// 手机里有能出声的中文系统引擎时，默认还走系统引擎（省电、秒开）；
// 只有系统引擎缺失/不出声，或者用户主动选了本地包，才走本地合成。
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/local_store_keys.dart';
import 'sherpa_backend.dart';
import 'sherpa_packs.dart';
import 'sherpa_progress.dart';

/// 本地语音包总门面。
class SherpaVoice {
  SherpaVoice._();

  static final SherpaVoice instance = SherpaVoice._();

  SherpaBackend _backend = SherpaBackend();

  /// 任何「装了/删了/选了/进度变了」都会 ++，UI 用 ValueListenableBuilder 局部重建。
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 是否正在朗读（供喇叭按钮显示播放/停止状态）。
  final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);

  /// 最近一次失败的中文说明（下载/载入都往这儿写，页面直接显示）。
  final ValueNotifier<String> lastError = ValueNotifier<String>('');

  /// 正在从文件导入时的状态文案（空串 = 没在导入）。
  /// 解压 + 搬 120 MB 要十几秒，界面必须给出「在干什么」，不能让按钮看着像没反应。
  final ValueNotifier<String> importing = ValueNotifier<String>('');

  final Map<String, SherpaProgress> _progress = <String, SherpaProgress>{};
  Set<String> _installed = <String>{};
  String _activeId = '';
  int _speakerId = 0;
  bool _inited = false;
  int _taskSeq = 0;
  int _installedBytes = 0;

  /// 用户主动点了「取消」：下载抛出的「已取消」不是失败，不该写进 lastError
  /// （否则页面上会冒一行红字「最近一次失败：已取消」，看着像出错了）。
  bool _cancelRequested = false;

  /// 当前平台是否支持本地语音包（安卓 true，Web/桌面 false）。
  bool get supported => _backend.supported;

  bool get inited => _inited;

  /// 这个包现在是否在磁盘上完整可用。
  bool isInstalled(String packId) => _installed.contains(packId);

  /// 装了任意一个包就 true。
  bool get hasAnyPack => _installed.isNotEmpty;

  /// 已装包占用的总体积（字节）。
  int get installedBytes => _installedBytes;

  /// 用户选中的包 id（空串 = 没选）。
  String get activeId => _activeId;

  /// 当前选中的包（必须是已装的，否则返回 null）。
  SherpaPack? get activePack {
    if (_activeId.isEmpty || !_installed.contains(_activeId)) return null;
    return SherpaPacks.byId(_activeId);
  }

  /// 有本地包可用 → 朗读就可以完全脱离系统引擎。
  bool get canSpeakOffline => supported && activePack != null;

  /// 当前音色编号（模型里的 sid）。
  int get speakerId => _speakerId;

  /// 某个包的下载进度（没在下就是 null）。
  SherpaProgress? progressOf(String packId) => _progress[packId];

  /// 是否有下载在进行。
  bool get downloading => _progress.isNotEmpty;

  bool get engineLoaded => _backend.engineLoaded;

  /// 首次使用前调一次（页面 initState / 启动时）。重复调用无害。
  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    await _loadPrefs();
    await refresh();
  }

  Future<void> _loadPrefs() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _activeId = sp.getString(LocalStoreKeys.ttsSherpaPack) ?? '';
      _speakerId = sp.getInt(LocalStoreKeys.ttsSherpaSpeaker) ?? 0;
    } catch (_) {
      // 读不到就用默认值：语音包设置坏了不该影响朗读本身
    }
  }

  Future<void> _savePrefs() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(LocalStoreKeys.ttsSherpaPack, _activeId);
      await sp.setInt(LocalStoreKeys.ttsSherpaSpeaker, _speakerId);
    } catch (_) {}
  }

  /// 重新扫盘（装完/删完/回前台时调）。
  Future<void> refresh() async {
    if (!supported) {
      _installed = <String>{};
      _installedBytes = 0;
      revision.value++;
      return;
    }
    try {
      _installed = await _backend.scanInstalled(SherpaPacks.all);
      _installedBytes = await _backend.installedBytes();
    } catch (e) {
      debugPrint('扫描本地语音包失败：$e');
    }
    // 选中的包被删了（或换了手机/清了数据）→ 回落到第一个装好的包
    if (_activeId.isNotEmpty && !_installed.contains(_activeId)) {
      _activeId = '';
      await _savePrefs();
    }
    revision.value++;
  }

  /// 选中某个包（必须是已装的）。[speaker] 为空则保留当前音色编号。
  Future<void> select(String packId, {int? speaker}) async {
    final pack = SherpaPacks.byId(packId);
    if (pack == null) return;
    if (!_installed.contains(packId)) {
      lastError.value = '这个语音包还没下载完，先下载再用';
      revision.value++;
      return;
    }
    _activeId = packId;
    final s = speaker ?? _speakerId;
    _speakerId = s.clamp(0, pack.speakers - 1);
    await _savePrefs();
    // 换包/换音色后旧模型要卸载，否则会一直占着上一包的内存
    _backend.unload();
    revision.value++;
  }

  /// 设置音色编号（试听用；同时写盘，下次直接用它）。
  Future<void> setSpeaker(int speaker) async {
    final pack = activePack;
    final max = (pack?.speakers ?? 1) - 1;
    _speakerId = speaker.clamp(0, max < 0 ? 0 : max);
    await _savePrefs();
    revision.value++;
  }

  /// 取消选用（回到系统 TTS）。选了系统语音包时由 tts_native 调。
  Future<void> clearActive() async {
    if (_activeId.isEmpty) return;
    _activeId = '';
    await _savePrefs();
    _backend.unload();
    revision.value++;
  }

  /// 从文件导入一个语音包（网盘/浏览器下好的 zip）。
  ///
  /// 返回装好的型号；用户取消选择文件返回 null（不算失败，不写 lastError）。
  /// 装好后直接成为「当前使用」——用户是特地为它去下网盘的，不该再让他多点一次。
  Future<SherpaPack?> importFromFile() async {
    if (!supported) {
      lastError.value = '当前版本（Web）不支持导入本地语音包';
      revision.value++;
      return null;
    }
    if (downloading) {
      lastError.value = '已有语音包在下载，等它下完再试';
      revision.value++;
      return null;
    }
    if (importing.value.isNotEmpty) return null;
    lastError.value = '';
    importing.value = '正在打开文件…';
    revision.value++;
    try {
      final pack = await _backend.importPack(
        onStatus: (s) {
          importing.value = s;
          revision.value++;
        },
      );
      if (pack == null) return null;
      _installed = <String>{..._installed, pack.id};
      _installedBytes = await _backend.installedBytes();
      _activeId = pack.id;
      _speakerId = 0;
      await _savePrefs();
      _backend.unload();
      return pack;
    } catch (e) {
      lastError.value = e is SherpaImportException ? e.message : '$e';
      return null;
    } finally {
      importing.value = '';
      await refresh();
    }
  }

  /// 下载一个包（同时只允许一个）。进度写入 [progressOf]。
  Future<void> download(SherpaPack pack) async {
    if (!supported) {
      lastError.value = '当前版本（Web）不支持下载本地语音包';
      revision.value++;
      return;
    }
    if (downloading) {
      lastError.value = '已有语音包在下载，等它下完再试';
      revision.value++;
      return;
    }
    lastError.value = '';
    _cancelRequested = false;
    _progress[pack.id] = SherpaProgress(
      packId: pack.id,
      received: 0,
      total: pack.bytes,
    );
    revision.value++;
    try {
      await _backend.download(
        pack,
        onProgress: (p) {
          _progress[pack.id] = p;
          revision.value++;
        },
      );
      // 下载成功：装好的第一个包自动成为「当前使用」（用户少点一步）
      _installed = {..._installed, pack.id};
      _installedBytes = await _backend.installedBytes();
      if (_activeId.isEmpty) {
        _activeId = pack.id;
        _speakerId = 0;
        await _savePrefs();
      }
    } catch (e) {
      if (!_cancelRequested) {
        lastError.value = e is SherpaDownloadException ? e.message : '$e';
      }
    } finally {
      _progress.remove(pack.id);
      await refresh();
    }
  }

  void cancelDownload() {
    _cancelRequested = true;
    _backend.cancelDownload();
    _progress.clear();
    revision.value++;
  }

  /// 删除某个包（顺带把它从「当前使用」里摘掉）。
  Future<void> removePack(String packId) async {
    final pack = SherpaPacks.byId(packId);
    if (pack == null) return;
    if (_progress.containsKey(packId)) cancelDownload();
    if (_activeId == packId) {
      _activeId = '';
      await _savePrefs();
    }
    _backend.unload();
    try {
      await _backend.removePack(pack);
    } catch (e) {
      lastError.value = '删除失败：$e';
    }
    await refresh();
  }

  /// 朗读一段文字（走本地语音包）。返回是否接下了这个任务。
  ///
  /// [taskId] 用来作废旧任务：同一个 id 再调一次 = 上一段不念了。
  bool speak(
    String text, {
    String taskId = 'sherpa',
    double speed = 1.0,
    void Function()? onDone,
    void Function(String message)? onError,
  }) {
    final pack = activePack;
    if (pack == null) {
      onError?.call('还没选用本地语音包');
      return false;
    }
    final body = text.trim();
    if (body.isEmpty) return false;
    final myTask = '$taskId#${++_taskSeq}';
    speaking.value = true;
    _backend
        .speakText(
      pack: pack,
      text: body,
      sid: _speakerId,
      speed: speed,
      taskId: myTask,
      onDone: () {
        if (speaking.value) speaking.value = false;
        onDone?.call();
      },
      onError: (String m) {
        lastError.value = m;
        speaking.value = false;
        onError?.call(m);
      },
    )
        .catchError((Object e) {
      lastError.value = '本地语音包合成失败：$e';
      speaking.value = false;
      onError?.call('$e');
    });
    return true;
  }

  /// 试听一小段（固定文本，用户不用去翻书）。
  ///
  /// 试听不碰「当前使用」的设置：直接把 [sid] 传给引擎念一句。
  Future<void> preview(String packId, int sid, {String text = ''}) async {
    final pack = SherpaPacks.byId(packId);
    if (pack == null || !_installed.contains(packId)) return;
    final body = text.trim().isEmpty
        ? '这是本地语音包试听：唯物辩证法认为，世界是普遍联系和永恒发展的。'
        : text.trim();
    stop();
    speaking.value = true;
    await _backend.speakText(
      pack: pack,
      text: body,
      sid: sid.clamp(0, pack.speakers - 1),
      speed: 1.0,
      taskId: 'preview#${++_taskSeq}',
      onDone: () => speaking.value = false,
      onError: (String m) {
        lastError.value = m;
        speaking.value = false;
      },
    );
  }

  /// 暂停当前朗读（保留进度，继续时从暂停处接上）。
  void pause() {
    if (!speaking.value) return;
    _backend.pauseSpeaking();
  }

  /// 继续暂停中的朗读。
  void resume() {
    if (!speaking.value) return;
    _backend.resumeSpeaking();
  }

  void stop() {
    _backend.stopSpeaking();
    speaking.value = false;
  }

  /// 清掉临时 wav（每次开念前调一次，防止越积越多）。
  Future<void> cleanTempAudio() async {
    if (!supported) return;
    try {
      await _backend.cleanTemp();
    } catch (_) {}
  }

  /// 仅供测试：换一个假后端（让宿主机上的测试也能跑「支持本地语音包」这条分支）。
  @visibleForTesting
  void debugSetBackend(SherpaBackend backend) => _backend = backend;

  /// 仅供测试：重置内存态。
  @visibleForTesting
  void debugReset() {
    _progress.clear();
    _installed = <String>{};
    _activeId = '';
    _speakerId = 0;
    _inited = false;
    _installedBytes = 0;
    _cancelRequested = false;
    lastError.value = '';
    importing.value = '';
    speaking.value = false;
  }
}
