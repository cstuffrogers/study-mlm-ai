// 功能中心 →「语音包设置」页：朗读风格预设 + 系统中文语音包选择 + 试听。
//
// 口径（务必如实，不要夸大）：
//  · 「温柔女声 / 广播员男声 / 甜美女声 / 高亢有力的男声」是**音调 + 语速**的组合，
//    不是把男声变女声。真正的音色来自系统里装的语音包，本机没装女声包就选不出女声。
//  · 系统（Android TextToSpeech）不提供可靠的性别字段，页面不编造「女声 / 男声」标签，
//    只列引擎实际装了什么（语言显示名 + 内部名），把选择权交给用户。
//  · 试听与正式朗读走同一条通道（ttsSpeak），所以听到的就是点喇叭后的效果。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/cache_sweep.dart';
import '../services/sherpa/sherpa_packs.dart';
import '../services/sherpa/sherpa_progress.dart';
import '../services/sherpa/sherpa_voice.dart';
import '../services/tts.dart';
import '../services/tts_diag.dart';
import '../services/tts_selfcheck.dart';
import '../services/tts_settings.dart';
import '../services/tts_voice_slots.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import '../widgets/rich_bold.dart';

class TtsSettingsScreen extends StatefulWidget {
  const TtsSettingsScreen({super.key});

  @override
  State<TtsSettingsScreen> createState() => _TtsSettingsScreenState();
}

class _TtsSettingsScreenState extends State<TtsSettingsScreen> {
  static const String _sample =
      '全世界无产者，联合起来。人的正确思想是从哪里来的？是从天上掉下来的吗？不是。';

  final TtsSettings _s = TtsSettings.instance;

  bool _loading = true;
  bool _inLoad = false;
  int _attempts = 0;
  List<TtsVoiceOption> _voices = const <TtsVoiceOption>[];

  /// 「本地语音包」一栏的定位锚点：系统引擎不可用时的提示要能滚到这里。
  final GlobalKey _offlineKey = GlobalKey();

  /// 试听过的音色（`<packId>:<sid>`）。只在本次打开页面期间记着：
  /// 这些模型没给音色起名字，能帮上忙的就只有「这个听过了、那个还没」。
  final Set<String> _tried = <String>{};

  /// 正在试听的音色编号（null = 没在试听）；只用来把那一行的按钮换成「停止」。
  int? _previewSid;

  @override
  void initState() {
    super.initState();
    // 引擎初始化是异步的：不等探测完就读，会把「引擎还没起来」显示成「本机一个语音包都没有」
    // （用户看到的就是这一句）。就绪后 ttsReadyTick 自增一次，这里重新读。
    ttsReadyTick.addListener(_onEngineReady);
    _load();
  }

  /// 引擎就绪（或探测失败重试）后自增一次；最多重试 3 次，避免失败时无限循环。
  void _onEngineReady() {
    if (!mounted || !_loading || _inLoad || _attempts >= 3) return;
    _load();
  }

  Future<void> _load() async {
    if (_inLoad || _attempts >= 3) return;
    _inLoad = true;
    _attempts++;
    try {
      if (!_s.loaded) await _s.load();
      await ttsInit();
      await SherpaVoice.instance.init();
      final list = await ttsListVoices();
      if (!mounted) return;
      setState(() {
        _voices = list;
        _loading = false;
      });
    } finally {
      _inLoad = false;
    }
  }

  Future<void> _pickPreset(TtsPreset p) async {
    await _s.setPreset(p.id);
    if (!mounted) return;
    setState(() {});
    _preview();
  }

  Future<void> _pickVoice(String name) async {
    final ok = await ttsSetVoice(name);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? (name.isEmpty ? '已恢复系统默认语音' : '已切换语音包') : '切换失败：本机语音引擎没接受这个语音'),
      duration: const Duration(seconds: 2),
    ));
    if (ok) _preview();
  }

  void _preview() {
    if (!ttsAvailable()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('本平台没有可用的语音引擎，朗读按钮不显示'),
        duration: Duration(seconds: 2),
      ));
      return;
    }
    // 手机的「文字转语音」是空的时，试听也出不了声：别让它静默失败，直接给两条出路。
    if (ttsNeedsPackHint()) {
      _promptPack();
      return;
    }
    ttsStop();
    ttsSpeak(_sample, id: 'tts_preview');
  }

  void _toast(String msg, {int seconds = 4}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: Duration(seconds: seconds)),
    );
  }

  /// 系统引擎缺失/没中文语音时的提示：给两条出路，并直接滚到「本地语音包」。
  Future<void> _promptPack() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('这台手机没有可用的中文语音'),
        content: const Text(
          '朗读靠手机系统里的「文字转语音」引擎。本机没读到中文引擎（或引擎没起来），'
          '所以点喇叭不会出声。\n\n'
          '两个办法：\n'
          '· 在「设置 → 系统 → 语言和输入 → 文字转语音」里装一个中文引擎（如 Google 语音服务），'
          '回到本页点「重新读取语音包」；\n'
          '· 或者往下滚到「本地语音包」，下载一个装在 App 里的模型：不依赖系统引擎，'
          '装好后一定能念（需联网下载 60~125 MB）。',
          style: TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('知道了')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('去下载语音包')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final target = _offlineKey.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 260),
      alignment: 0.05,
    );
  }

  @override
  void dispose() {
    ttsStop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFBF7F5),
      appBar: AppBar(title: const Text('语音包设置')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            AnimatedEntrance(child: _header()),
            const SizedBox(height: 14),
            AnimatedEntrance(child: _presetCard()),
            const SizedBox(height: 12),
            AnimatedEntrance(
              child: ValueListenableBuilder<int>(
                valueListenable: SherpaVoice.instance.revision,
                builder: (context, _, _) => _voiceCard(),
              ),
            ),
            const SizedBox(height: 12),
            // 手机上「一个中文语音都没有」时的解法：装一个跟着 App 走的离线包。
            AnimatedEntrance(
              child: Container(key: _offlineKey, child: _offlineCard()),
            ),
            const SizedBox(height: 12),
            AnimatedEntrance(child: _noteCard()),
            const SizedBox(height: 12),
            AnimatedEntrance(child: _cacheCard()),
            const SizedBox(height: 12),
            AnimatedEntrance(child: _diagCard()),
          ],
        ),
      ),
    );
  }

  Widget _header() => GradientCard(
        radius: AppRadius.hero,
        gradient: AppColors.heroGradient,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Row(children: [
          const Icon(Icons.record_voice_over_outlined, color: Colors.white, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
              Text('语音包与朗读风格',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              SizedBox(height: 3),
              Text('系统语音包 · 音调语速 · 离线语音包下载',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ]),
      );

  Widget _card(String title, String subtitle, List<Widget> children) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink700)),
            const SizedBox(height: 3),
            Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.ink400)),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );

  Widget _presetCard() {
    return _card('朗读风格', '每一档换了音色 + 音调 + 语速，点一下即时试听', [
      for (final p in TtsPresets.all)
        _row(
          selected: _s.presetId == p.id,
          title: p.label,
          // 音调/语速写进副标题一起折行：原来挂在右侧 trailing 上，
          // 320dp 且字号放大 1.3 倍时这一串比整行还宽，直接把行撑破 48px。
          subtitle: '${p.hint} · 音调 ${p.pitch.toStringAsFixed(2)}'
              ' · 语速 ${p.rate.toStringAsFixed(2)}',
          onTap: () => _pickPreset(p),
        ),
      const SizedBox(height: 8),
      _neuralRow(),
      const SizedBox(height: 4),
      _previewButton(),
    ]);
  }

  /// 当前档位在 Web 端对应的神经语音（后端白名单内的固定音色）。
  /// 安卓端做不到固定音色（只能用系统语音包），如实写「随系统语音包」。
  Widget _neuralRow() {
    final slot = TtsVoiceSlots.byId(_s.presetId);
    final name = _neuralLabel(slot.neuralVoice);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.brandSoft.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Icon(Icons.graphic_eq_rounded, size: 18, color: AppColors.brand),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '本档音色：Web 版用「$name」；安卓版随系统语音包（自动找最接近的那一个）',
            style: const TextStyle(fontSize: 11.5, color: AppColors.ink700, height: 1.45),
          ),
        ),
      ]),
    );
  }

  /// 神经语音 ShortName → 中文名（zh-CN-XiaoxiaoNeural → 晓晓）。
  String _neuralLabel(String short) {
    const names = <String, String>{
      'zh-CN-XiaoxiaoNeural': '晓晓·温暖女声',
      'zh-CN-XiaoyiNeural': '晓伊·活泼女声',
      'zh-CN-YunxiNeural': '云希·阳光男声',
      'zh-CN-YunyangNeural': '云扬·专业男声',
      'zh-CN-YunjianNeural': '云健·激昂男声',
      'zh-CN-YunxiaNeural': '云夏·少年男声',
      'zh-CN-liaoning-XiaobeiNeural': '晓北·东北女声',
      'zh-CN-shaanxi-XiaoniNeural': '晓妮·陕西女声',
    };
    if (names.containsKey(short)) return names[short]!;
    // 不在表里就不用编名字：直接给 ShortName，用户能自己去引擎里核对
    return short;
  }

  Widget _voiceCard() {
    final current = _s.voiceName;
    // 手选任一项 = 从此改用本机语音引擎（音色与神经语音差别明显），必须在卡描述里
    // 讲清楚，否则用户手滑点一下，后面每一篇朗读都成了机器腔还不知道为什么。
    return _card('语音包', '下面这些来自本机语音引擎；选中任一项就改用本机引擎'
        '（音色与神经语音差别明显，且不会再自动换回神经语音）', [
      if (SherpaVoice.instance.canSpeakOffline)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.goldSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '现在朗读用的是本地语音包「${SherpaVoice.instance.activePack?.name ?? ''}」'
            '（不依赖系统引擎）。选中下面任一项会切回系统引擎。',
            style: const TextStyle(fontSize: 11.5, color: AppColors.ink700, height: 1.45),
          ),
        ),
      _row(
        selected: current.isEmpty,
        title: '自动优选（推荐）',
        subtitle: '不指定语音包：Web 版用后端微软神经语音（真人音色），'
            '安卓版用系统默认中文语音',
        onTap: () => _pickVoice(''),
      ),
      if (_loading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        )
      else if (_voices.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            '没读到中文语音包。两种可能：这台手机的「文字转语音」没装中文引擎，'
            '或者引擎还没初始化完成（稍等再点下面「重新读取」）。\n'
            '· 想要系统语音：在「设置 → 系统 → 语言和输入 → 文字转语音」里安装'
            '「Google 语音服务」等引擎的中文语音包，回到本页重新读取。\n'
            '· 不想折腾系统设置：直接用下面的「本地语音包」——模型装在 App 里，'
            '不依赖手机装没装语音引擎。',
            style: TextStyle(fontSize: 12, color: AppColors.ink400, height: 1.5),
          ),
        )
      else
        for (final v in _voices)
          _row(
            selected: current.isNotEmpty && current == v.name,
            title: '${v.genderLabel.isEmpty ? '' : '${v.genderLabel} · '}'
                '${v.label.isEmpty ? v.name : v.label}'
                '${v.chinese ? '' : '（非中文）'}',
            subtitle: '${v.locale}${v.network ? ' · 需联网合成' : ' · 本机离线'} · ${v.name}',
            onTap: () => _pickVoice(v.name),
          ),
      if (!_loading)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('重新读取语音包'),
          ),
        ),
    ]);
  }

  Widget _noteCard() => _card('说明', '两端音色是怎么来的（别期待安卓包能变出女声）', const [
    Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Text(
        '· Web 版：朗读优先走后端微软神经语音，「温柔女声 / 甜美女声 / 广播员男声 / '
        '高亢有力男声」分别对应晓晓 / 晓伊 / 云扬 / 云健，是真·不同音色。'
        '合成失败会先原地重试，重试用尽就停下来并提示你，不会偷偷换成浏览器语音'
        '（换引擎听起来就是「突然变声」）。\n'
        '· 安卓版：系统 TTS 只能用「手机里已安装的语音包」，App 不内置语音包、也不联网合成。'
        '选某一档时会按关键词去已装语音包里找最接近的那个；找不到就只做音调语速近似，'
        '所以本机只有男声包时，选「温柔女声」听起来仍是男声。\n'
        '· 想给安卓加女声：在「设置 → 系统 → 语言和输入 → 文字转语音」里安装'
        '（如 Google 语音服务）中文女声语音，回到本页「重新读取语音包」再挑。\n'
        '· 系统不提供性别字段，所以下面列表不标注「男 / 女」，只显示语音包真实名字；'
        '手动选过语音包后，它会优先于风格档位（手选 > 预设）。',
        style: TextStyle(fontSize: 12, color: AppColors.ink400, height: 1.6),
      ),
    ),
  ]);

  /// 朗读不留垃圾：iOS 式的「音频文件攒着」在这里不存在，但字段要说清楚。
  Widget _cacheCard() => _card('朗读缓存', '合成出来的音频是临时产物，不该长期占存储', [
        const RichBold(
          '· 安卓版：系统语音引擎直接出声，App 不把音频写成文件（没有落盘，也就没有累积）。\n'
          '· Web 版：后端流式合成、响应标记为不缓存，浏览器不会把音频存到磁盘；'
          '停止朗读时内存里的那一小段也会立即释放。\n'
          '· 兜底：部分手机厂商的语音引擎会把合成结果写进 App 缓存目录，'
          '这类残留会在**启动时自动清**（只删音频、只删超过一小时的），也可以现在手动清。',
          style: TextStyle(fontSize: 12, color: AppColors.ink400, height: 1.6),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _cleanAudio,
            icon: const Icon(Icons.cleaning_services_outlined, size: 18),
            label: const Text('立即清理朗读缓存'),
          ),
        ),
      ]);

  /// 「点了喇叭却没声音」的证据链（D286）。
  ///
  /// 只记时间、走了哪条路（本地语音包 / 系统引擎）、引擎有没有接任务、
  /// 有没有真的开口、念完还是报错，**不记书里的正文**，只记字数。
  Widget _diagCard() => ValueListenableBuilder<int>(
        valueListenable: ttsDiagTick,
        builder: (context, _, _) {
          final lines = ttsDiagLines();
          return _card('朗读诊断', '点了喇叭没声音时，把这里的内容复制出来就能定位原因', [
            RichBold(
              lines.isEmpty
                  ? '还没有记录。点一次喇叭（或连续朗读）之后再回来看。\n'
                      '记录的是时间、走哪条路、引擎有没有接任务和有没有真的开口，'
                      '不包含书里的正文，只记字数。'
                  : '最近 ${lines.length} 条（新的在下面）：时间 · 哪条路 · 引擎接没接 · 开没开口 · '
                      '念完还是报错。不包含书里的正文，只记字数。',
              style: const TextStyle(fontSize: 12, color: AppColors.ink400, height: 1.6),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: lines.isEmpty ? null : _showDiag,
                icon: const Icon(Icons.bug_report_outlined, size: 18),
                label: const Text('查看 / 复制朗读诊断'),
              ),
            ),
            const SizedBox(height: 8),
            // 不用翻书、不用点喇叭：在这里直接把「合成 → 播放」跑一遍，
            // 断在哪一步（语音包 / 合成 / 播放）当场写进记录里。
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _selfChecking ? null : _selfCheck,
                icon: Icon(
                  _selfChecking ? Icons.hourglass_top_outlined : Icons.play_circle_outline,
                  size: 18,
                ),
                label: Text(_selfChecking ? '正在跑自检…' : '跑一次朗读自检（听得到吗）'),
              ),
            ),
          ]);
        },
      );

  bool _selfChecking = false;

  /// 自检：走用户当前选的那条路念一句固定的话，把结果摊给用户看。
  Future<void> _selfCheck() async {
    setState(() => _selfChecking = true);
    String report;
    try {
      report = await runTtsSelfCheck();
    } catch (e) {
      report = '自检没跑起来：$e';
    } finally {
      if (mounted) setState(() => _selfChecking = false);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('朗读自检结果'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: SelectableText(report, style: const TextStyle(fontSize: 12, height: 1.6)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('已复制，粘贴出来就能看'),
                duration: Duration(seconds: 2),
              ));
            },
            child: const Text('复制'),
          ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('关闭')),
        ],
      ),
    );
  }

  Future<void> _showDiag() async {
    final lines = ttsDiagLines();
    final body = lines.isEmpty ? '（还没有记录）' : lines.join('\n');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('朗读诊断'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              body,
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ttsDiagClear();
              Navigator.of(ctx).pop();
            },
            child: const Text('清空'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: body));
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('已复制，粘贴出来就能看'),
                duration: Duration(seconds: 2),
              ));
            },
            child: const Text('复制'),
          ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('关闭')),
        ],
      ),
    );
  }

  Future<void> _cleanAudio() async {
    ttsStop(); // 先停声，否则正在播的那一段可能被占用删不掉
    final r = await cleanTempAudio(olderThan: Duration.zero);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(r.isEmpty
          ? '没有残留的朗读音频（本来就不落盘）'
          : '已清理 ${r.files} 个音频文件，腾出 ${r.sizeLabel}'),
      duration: const Duration(seconds: 2),
    ));
  }

  Widget _previewButton() => ValueListenableBuilder<String?>(
        valueListenable: ttsCurrent,
        builder: (context, current, _) {
          final playing = current == 'tts_preview';
          return SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: playing ? ttsStop : _preview,
              icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 18),
              label: Text(playing ? '停止试听' : '试听当前设置'),
            ),
          );
        },
      );

  // ------------------------------------------------------------ 本地语音包

  Widget _offlineCard() {
    final v = SherpaVoice.instance;
    if (!v.supported) {
      return _card('本地语音包（离线合成）', '把语音模型装进 App，不依赖手机系统的文字转语音引擎', const [
        Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '浏览器版不提供：Web 版朗读走后端神经语音 / 浏览器语音，与手机装没装语音包无关。\n'
            '在手机 App 里，这一栏可以下载 4 个离线语音包中的任意一个；装好后即使手机的'
            '「文字转语音」是空的也能朗读。',
            style: TextStyle(fontSize: 12, color: AppColors.ink400, height: 1.6),
          ),
        ),
      ]);
    }
    return ValueListenableBuilder<int>(
      valueListenable: v.revision,
      builder: (context, _, _) => _card(
        '本地语音包（离线合成）',
        '手机里没装中文语音引擎时的替代方案：模型装到本机，装好后完全离线',
        <Widget>[
          for (final p in SherpaPacks.all) _packTile(p),
          _speakerBlock(),
          _importBlock(),
          if (v.lastError.value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Text('最近一次失败：${v.lastError.value}',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.danger, height: 1.5)),
            ),
          if (v.installedBytes > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                  '已装语音包占用 ${SherpaProgress.mb(v.installedBytes)}'
                  '（装在应用私有目录：覆盖安装新版本不会删，'
                  '只有手动删除或卸载 App 才没了）',
                  style: const TextStyle(fontSize: 11, color: AppColors.ink400)),
            ),
          Text('· ${SherpaPacks.licenseNote}',
              style: const TextStyle(fontSize: 11, color: AppColors.ink400, height: 1.5)),
        ],
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text,
            style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w700)),
      );

  /// 一个型号：名称 + 音色数/体积/采样率 + 特点 + 代价 + 操作。
  Widget _packTile(SherpaPack p) {
    final v = SherpaVoice.instance;
    final installed = v.isInstalled(p.id);
    final using = v.activeId == p.id;
    final prog = v.progressOf(p.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: using ? AppColors.brand.withValues(alpha: 0.06) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: using ? AppColors.brand : AppColors.line,
            width: using ? 1.4 : 1,
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(p.name,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: using ? AppColors.brandDeep : AppColors.ink700)),
            ),
            if (using) _chip('使用中', AppColors.brand),
            if (!using && installed) _chip('已下载', AppColors.ink400),
          ]),
          const SizedBox(height: 3),
          Text('${p.speakersLabel} · ${p.sizeLabel} · ${p.rateLabel}',
              style: const TextStyle(fontSize: 11, color: AppColors.ink400)),
          const SizedBox(height: 6),
          Text(p.tagline,
              style: const TextStyle(fontSize: 11.5, color: AppColors.ink700, height: 1.45)),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.info_outline_rounded, size: 13, color: AppColors.gold),
            const SizedBox(width: 5),
            Expanded(
              child: Text('代价：${p.cost}',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.ink500, height: 1.45)),
            ),
          ]),
          const SizedBox(height: 8),
          if (prog != null)
            _packProgress(prog)
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!installed)
                  FilledButton.icon(
                    onPressed: () => _downloadPack(p),
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: Text('下载（${p.sizeLabel}）'),
                  ),
                if (installed && !using)
                  OutlinedButton.icon(
                    onPressed: () => _selectPack(p),
                    icon: const Icon(Icons.check_circle_outline, size: 17),
                    label: const Text('使用'),
                  ),
                if (installed)
                  TextButton.icon(
                    onPressed: () => _removePack(p),
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: const Text('删除'),
                  ),
                if (!installed)
                  Text(
                    '需联网下载；也可在「本机数据」里看到占用',
                    style: const TextStyle(fontSize: 10.5, color: AppColors.ink400),
                  ),
              ],
            ),
        ]),
      ),
    );
  }

  Widget _packProgress(SherpaProgress prog) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: prog.fraction, minHeight: 6),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: Text(
                  '正在下载 ${prog.fileName.isEmpty ? '' : prog.fileName}\n'
                  '${prog.receivedLabel} / ${prog.totalLabel}（${(prog.fraction * 100).toStringAsFixed(1)}%）',
                  style: const TextStyle(fontSize: 11, color: AppColors.ink400, height: 1.4)),
            ),
            TextButton(
              onPressed: () => SherpaVoice.instance.cancelDownload(),
              child: const Text('取消'),
            ),
          ]),
          const Text('下载中可以锁屏，但不要退出 App；中途断了会从已下载的位置继续。',
              style: TextStyle(fontSize: 10.5, color: AppColors.ink400)),
        ],
      );

  /// 音色选择：列表 + 详情，一行一个音色。
  ///
  /// 为什么不用滑条：多说话人模型的音色有 187 / 804 个，滑条上手指一动就跨过几十个编号，
  /// 想「挨着听下一个」根本对不准，也看不出哪些听过。列表能一行一行走，每行都带状态。
  ///
  /// 为什么详情只有编号 / 采样率 / 试听状态：模型文件里**没有**音色名、性别、风格标签，
  /// 这些字段全都没有，编一个「温柔女声」就是骗人（见 sherpa_packs.dart 的口径说明）。
  Widget _speakerBlock() {
    final v = SherpaVoice.instance;
    if (v.installedBytes == 0) return const SizedBox.shrink();
    final pack = v.activePack;
    if (pack == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('已下载的包点「使用」后，这里就会出现音色列表（同一个模型里有多个音色）。',
            style: const TextStyle(fontSize: 11.5, color: AppColors.ink400, height: 1.45)),
      );
    }
    final n = pack.speakers;
    final current = v.speakerId.clamp(0, n - 1);
    final shown = n < 5 ? n : 5;
    final khz = pack.sampleRate / 1000;
    final khzLabel = khz == khz.roundToDouble()
        ? '${khz.round()} kHz'
        : '${khz.toStringAsFixed(1)} kHz';
    final triedHere = _tried.where((k) => k.startsWith('${pack.id}:')).length;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n > 1 ? '音色列表（这个包共 $n 个）' : '音色（这个包只有 1 个）',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.ink700)),
              const SizedBox(height: 3),
              Text(
                n > 1
                    ? '模型没给这些音色起名字、也没标性别，只能按编号认。'
                        '点一行就换成它；右边的「试听」只出声、不改当前选择。'
                    : '只有一个音色，没得挑，直接听就行。',
                style: const TextStyle(fontSize: 11, color: AppColors.ink400, height: 1.45),
              ),
            ]),
          ),
          const Divider(height: 1),
          SizedBox(
            height: shown * 56.0,
            child: ValueListenableBuilder<bool>(
              valueListenable: v.speaking,
              builder: (context, speaking, _) => ListView.builder(
                padding: EdgeInsets.zero,
                itemCount: n,
                itemExtent: 56,
                itemBuilder: (context, i) => _voiceRow(pack, i, current, speaking),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Text(
              '${n > shown ? '上下滑动看全部 $n 个（按编号排）· ' : ''}'
              '$khzLabel · 单声道 · 首次试听要先合成，约 1~3 秒'
              '${triedHere > 0 ? ' · 这次试听了 $triedHere 个' : ''}',
              style: const TextStyle(fontSize: 10.5, color: AppColors.ink400, height: 1.4),
            ),
          ),
        ]),
      ),
    );
  }

  /// 一个音色行：编号 + 状态（使用中 / 试听过了 / 还没试听）+ 试听按钮。
  Widget _voiceRow(SherpaPack pack, int sid, int current, bool speaking) {
    final used = sid == current;
    final tried = _tried.contains('${pack.id}:$sid');
    final busy = speaking && _previewSid == sid;
    // 别写成「使用中」：包卡片上的徽标已经是这个词，两处一样会让人分不清是哪个层级的。
    final label = used ? '当前音色' : (tried ? '试听过了' : '还没试听');
    return Material(
      // 给测试一个稳定锚点：这不是 UI 文案，别在别处引用。
      key: ValueKey('sherpa-voice-$sid'),
      color: used ? AppColors.brandSoft : Colors.transparent,
      child: InkWell(
        // 已经是它了就别再写一次盘（点一下等于什么也没发生）。
        onTap: used ? null : () => _selectVoice(sid),
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 4),
          child: Row(children: [
            SizedBox(
              width: 44,
              child: Text('#$sid',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: used ? FontWeight.w800 : FontWeight.w600,
                      color: used ? AppColors.brandDeep : AppColors.ink700)),
            ),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: used ? FontWeight.w700 : FontWeight.w400,
                      color: used ? AppColors.brandDeep : AppColors.ink400)),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _previewPack(pack, sid),
              child: Text(busy ? '停止' : '试听',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ),
    );
  }

  /// 点一行 = 换成这个音色（写盘在 SherpaVoice 里做，这里只管刷新）。
  Future<void> _selectVoice(int sid) async {
    await SherpaVoice.instance.setSpeaker(sid);
    if (!mounted) return;
    setState(() {});
  }

  /// 「网盘下好再导入」的入口。
  ///
  /// 为什么不在这儿直接连网盘下载：蓝奏云单文件上限 100 MB（118/119 MB 的三个型号放不进去）、
  /// 分享页是动态签名直链、还不认 Range（断点续传会失效）。让浏览器/网盘客户端去下，
  /// 多线程 + 续传都是现成的；App 只负责解压、核对字节数、装进本机。
  Widget _importBlock() {
    final v = SherpaVoice.instance;
    final status = v.importing.value;
    final busy = status.isNotEmpty;
    final blocked = busy || v.downloading;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.folder_open_rounded, size: 16, color: AppColors.brandDeep),
            const SizedBox(width: 6),
            Expanded(
              child: Text('从文件导入（网盘里下好的 zip）',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink700)),
            ),
          ]),
          const SizedBox(height: 6),
          const Text(
            '在手机浏览器或网盘客户端里把 xxmz-voicepack-<型号>.zip 下到本机，再点下面选中它。'
            '导入不联网，装出来的和上面的「下载」完全一样；zip 里多一层目录也不影响识别。',
            style: TextStyle(fontSize: 11.5, color: AppColors.ink500, height: 1.5),
          ),
          const SizedBox(height: 4),
          const Text(
            '包从哪来：在 App 里下过的包、朋友传给你的包、或用电脑浏览器从模型站下好再传到'
            '手机上，都能导入；文件叫什么都行，认的是压缩包里的模型文件。'
            '\n'
            '为什么会有这条：App 内下载受镜像速度和网络影响，导入这条不联网、不受影响，'
            '换手机时直接把这个 zip 带过去也比重新下 100 多 MB 快。',
            style: TextStyle(fontSize: 11, color: AppColors.ink400, height: 1.45),
          ),
          if (busy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 3),
            const SizedBox(height: 6),
            Text(status, style: const TextStyle(fontSize: 11.5, color: AppColors.ink500)),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: blocked ? null : _importPack,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(busy ? '正在导入…' : '导入已下载的语音包'),
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _importPack() async {
    final v = SherpaVoice.instance;
    final pack = await v.importFromFile();
    if (!mounted) return;
    if (pack == null) {
      // 用户取消就当没发生；真失败的原因同时写在卡片的「最近一次失败」里
      if (v.lastError.value.isNotEmpty) _toast(v.lastError.value, seconds: 8);
      return;
    }
    _toast('已导入「${pack.name}」：现在朗读就用它，可在上面拖编号试听音色', seconds: 6);
  }

  Future<void> _selectPack(SherpaPack p) async {
    await SherpaVoice.instance.select(p.id);
    if (!mounted) return;
    final v = SherpaVoice.instance;
    _toast(v.canSpeakOffline
        ? '已改用本地语音包「${p.name}」朗读，不再依赖手机的语音引擎'
        : (v.lastError.value.isEmpty ? '选用失败' : v.lastError.value));
  }

  Future<void> _previewPack(SherpaPack pack, int sid) async {
    final v = SherpaVoice.instance;
    if (v.speaking.value) {
      v.stop();
      if (!mounted) return;
      setState(() => _previewSid = null);
      return;
    }
    final key = '${pack.id}:$sid';
    setState(() {
      _previewSid = sid;
      _tried.add(key);
    });
    // 合成是后台 isolate，一段 1~3 秒；这里 await 的只是「请求已排上」，
    // 真正播完由 onDone 把 speaking 置 false，按钮跟着变回「试听」。
    await v.preview(pack.id, sid);
    if (!mounted) return;
    if (v.lastError.value.isNotEmpty) {
      // 失败撤回「试听过了」：没出声就不能算听过。
      setState(() {
        _tried.remove(key);
        _previewSid = null;
      });
      _toast(v.lastError.value, seconds: 6);
      return;
    }
    if (!v.speaking.value) setState(() => _previewSid = null);
  }

  Future<void> _downloadPack(SherpaPack p) async {
    if (SherpaVoice.instance.downloading) {
      _toast('已有语音包在下载，等它下完再试');
      return;
    }
    final ok = await _confirmDownload(p);
    if (ok != true || !mounted) return;
    await SherpaVoice.instance.download(p);
    if (!mounted) return;
    final v = SherpaVoice.instance;
    if (v.lastError.value.isNotEmpty) {
      _toast(v.lastError.value, seconds: 8);
    } else if (v.isInstalled(p.id)) {
      _toast('「${p.name}」已下载：现在朗读就会用它，可在上面拖编号试听音色', seconds: 6);
    }
  }

  Future<bool> _confirmDownload(SherpaPack p) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('下载「${p.name}」'),
        content: Text(
          '${p.sizeLabel} · ${p.speakersLabel} · ${p.rateLabel}\n\n'
          '· 需要联网下载（建议连 Wi-Fi，约 ${p.sizeMb} MB，会占用手机存储）；下完就完全离线。\n'
          '· 代价：${p.cost}\n\n'
          '${SherpaPacks.licenseNote}',
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('开始下载')),
        ],
      ),
    );
    return r ?? false;
  }

  Future<void> _removePack(SherpaPack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${p.name}」'),
        content: Text('会删掉本机上的模型文件（释放 ${p.sizeLabel}），以后要用得重新下载。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await SherpaVoice.instance.removePack(p.id);
    if (!mounted) return;
    _toast('已删除「${p.name}」');
  }

  Widget _row({
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    // 底色交给 Material 画，Container 只留边框 —— 否则 InkWell 水波纹被盖住，
    // Debug 下直接 assert（D142 已知坑）。
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppColors.brand.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? AppColors.brand : AppColors.line,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 18,
                color: selected ? AppColors.brand : AppColors.ink400,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? AppColors.brandDeep : AppColors.ink700)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: const TextStyle(fontSize: 11, color: AppColors.ink400, height: 1.4)),
                ]),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
