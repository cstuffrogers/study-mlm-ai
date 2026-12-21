// 统一「小喇叭」朗读按钮 —— 点击把文字读出来，再点停止。
//
// - 全局同一时刻只朗读一个条目：通过 services/tts.dart 的 ttsCurrent 跟踪。
// - 只在有朗读能力的平台显示（无朗读能力 → 自动隐藏）。
// - 使用 ValueListenableBuilder 局部刷新：只有该按钮自己切换 图标/颜色，
//   不做常驻动画（遵守性能红线，无 .repeat() / Timer）。
//
// 语音失败口径（D201）：神经语音合成失败**不许**悄悄换成本机机器语音（那是变声），
// 重试用尽就停读；本按钮负责把这件事讲明白 —— 只有「刚才是本按钮在念」时才提示，
// 免得一个页面几个喇叭一起弹。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../screens/tts_settings_screen.dart';
import '../services/tts.dart';
import '../theme/app_theme.dart';
import '../utils/speech_text.dart';

class SpeakButton extends StatefulWidget {
  /// 要朗读的纯文本（调用方负责去掉 Markdown 标记）。
  final String text;

  /// 点击时才异步取到完整文本（如从后端拉完整分片正文）；返回非空则优先用它。
  final Future<String?> Function()? resolveText;

  /// 全局唯一标识（用于判断是否正在播放这条）。
  final String id;

  /// 图标颜色；默认品牌红。
  final Color? color;

  /// 紧凑尺寸（用于卡片角落的小图标）。
  final bool compact;

  /// 背景是否反转（用于深色/红色气泡上反白）。
  final bool onDark;

  const SpeakButton({
    super.key,
    required this.text,
    required this.id,
    this.resolveText,
    this.color,
    this.compact = false,
    this.onDark = false,
  });

  @override
  State<SpeakButton> createState() => _SpeakButtonState();
}

class _SpeakButtonState extends State<SpeakButton> {
  @override
  void initState() {
    super.initState();
    ttsNeuralFailed.addListener(_onTtsFailed);
    ttsSpeakError.addListener(_onSpeakError);
  }

  @override
  void dispose() {
    ttsNeuralFailed.removeListener(_onTtsFailed);
    ttsSpeakError.removeListener(_onSpeakError);
    super.dispose();
  }

  /// 语音合成失败：只有「刚才念的是本条」才提示，避免同页多个喇叭排队弹。
  ///
  /// 判定靠 ttsCurrent：tts_web 先置失败标志、后清 ttsCurrent，所以此刻
  /// ttsCurrent 仍指向刚失败的那一条。
  void _onTtsFailed() {
    if (!ttsNeuralFailed.value) return;
    if (ttsCurrent.value != widget.id) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('语音合成失败，已停止朗读（不会改成本机机器语音）。网络恢复后再点一次，或到「语音包设置」里手选本机语音'),
      ),
    );
  }

  /// 「点了没出声」的具体原因（安卓：没有中文引擎 / 本地语音包载入失败 / 引擎拒读）。
  ///
  /// 与 [_onTtsFailed] 分工：那条讲「神经语音合成失败」，这条讲本机引擎。
  /// 以前这些失败只进 debugPrint，用户看到的就是个哑巴按钮 —— 现在必须讲出来。
  void _onSpeakError() {
    final f = ttsSpeakError.value;
    if (f == null || !mounted) return;
    if (f.id != widget.id) return;
    _snack(f.message, withSettings: true);
  }

  /// 一行提示。只有「引擎/语音包」类问题才给「去设置」入口，别什么都推人去设置页。
  void _snack(String message, {bool withSettings = false}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 8),
      // 「详情」而不是「去设置」：光看一行 snack 用户抄不下来，
      // 而这句话正是定位问题的唯一证据（要能复制、要能截图）。
      action: withSettings
          ? SnackBarAction(
              label: '详情',
              onPressed: () {
                if (!mounted) return;
                _showDetail(message);
              },
            )
          : null,
    ));
  }

  /// 把失败原因摊开：可复制、可截图，还能一步跳到「语音包设置」。
  Future<void> _showDetail(String message) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('朗读没出声'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: SelectableText(message, style: const TextStyle(fontSize: 13, height: 1.6)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: message));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('复制'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              if (!mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const TtsSettingsScreen()),
              );
            },
            child: const Text('去设置'),
          ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('关闭')),
        ],
      ),
    );
  }

  /// 这台手机根本发不出声（系统引擎缺失/没中文语音，也没装本地语音包）时的提示。
  ///
  /// 不给提示的后果就是用户看到的现象：点喇叭后只有图标亮了又灭，一句声都没有。
  void _promptPack() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: const Text('这台手机没有可用的中文语音引擎，点喇叭不会出声。'
          '可以下载一个装在 App 里的「本地语音包」：不依赖系统引擎，装好就能朗读。'),
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
        label: '去下载',
        onPressed: () {
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const TtsSettingsScreen()),
          );
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    // 引擎初始化是异步的（安卓要先探测系统语音包）：就绪后 tick 自增一次，
    // 这里重新求值，喇叭才不会「永远不出现」。
    return ValueListenableBuilder<int>(
      valueListenable: ttsReadyTick,
      builder: (context, _, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    if (!ttsAvailable() || widget.text.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    final size = widget.compact ? 15.0 : 17.0;
    final box = widget.compact ? 24.0 : 30.0;
    final base = widget.color ?? (widget.onDark ? Colors.white : AppColors.brand);
    final onDark = widget.onDark;

    return ValueListenableBuilder<String?>(
      valueListenable: ttsCurrent,
      builder: (context, current, _) {
        final playing = current == widget.id;
        final fg = playing ? AppColors.gold : base;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(box / 2),
            onTap: () async {
              if (playing) {
                ttsStop();
              } else {
                // 出声通道压根没有时先讲清楚，别让用户对个哑巴按钮反复点
                if (ttsNeedsPackHint()) {
                  _promptPack();
                  return;
                }
                var body = widget.text;
                if (widget.resolveText != null) {
                  try {
                    final full = await widget.resolveText!();
                    if (full != null && full.trim().isNotEmpty) body = full;
                  } catch (_) {}
                }
                // 原著正文自带 `[1]` `［4］` 这类注释编号：显示要照录，念出来只是噪声；
                // 导入的书还会带控制字符/BOM/`@@CHAPTER@@`（抽取层清不干净），一并洗掉。
                final speakText = sanitizeForSpeech(stripFootnoteMarkers(body));
                if (speakText.isEmpty) {
                  _snack('这一段没有可朗读的文字');
                  return;
                }
                ttsSpeak(speakText, id: widget.id);
              }
            },
            child: Tooltip(
              message: playing ? '停止朗读' : '朗读',
              child: Container(
                width: box,
                height: box,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: playing
                      ? (onDark
                          ? Colors.white.withValues(alpha: 0.22)
                          : AppColors.gold.withValues(alpha: 0.14))
                      : (onDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : base.withValues(alpha: 0.08)),
                  border: Border.all(
                    color: playing
                        ? (onDark ? Colors.white.withValues(alpha: 0.9) : AppColors.gold)
                        : base.withValues(alpha: onDark ? 0.5 : 0.35),
                    width: 1,
                  ),
                ),
                child: Icon(
                  playing ? Icons.stop_rounded : Icons.volume_up_rounded,
                  size: size,
                  color: fg,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
