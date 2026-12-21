// 相关原文统一入口 —— 点击直接跳到原文（原书阅读器对应位置）。
//
// 用户只需看到「相关原文」一个按钮；分片编码只在数据层用于取正文与定位，
// 不进入任何可见文案。
//   · 只有一个分片 → 直接打开该书阅读器并翻到该分片所在页；
//   · 多个分片 → 先列一条条「著作 · 位置 + 摘录」，点任一条同样跳到正文位置；
//   · 非原著正文分片（导读/解析等）→ 仍用原卡片展示，避免跳错地方。
// 列表页走完整路由（而不是底部弹层），保证不会被浮在 Overlay 里的 AI 会话窗盖住。
// 列表页的摘录可选中：选中弹本页「释义/追问」浮框，不弹系统「复制/全选」条。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/message.dart';
import '../screens/work_reader_screen.dart';
import '../services/chat_service.dart';
import '../services/tts.dart';
import '../theme/app_theme.dart';
import 'chat_markdown.dart';
import 'chunk_tag.dart';
import 'floating_chat.dart';
import 'selection_ask_box.dart';

/// 去重保序，丢掉空 id。
List<String> _normalize(List<String> chunkIds) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in chunkIds) {
    final id = raw.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    out.add(id);
  }
  return out;
}

/// 按钮文案固定为「相关原文」。任何调用方都不该把分片编码拼进按钮，
/// 这里再兜一层：带 id 的文案一律退回纯文字，杜绝 `相关原文 CH-YZB-063` 这种残留。
String _cleanLabel(String? raw) {
  final t = (raw ?? '').trim();
  if (t.isEmpty) return '相关原文';
  final cleaned = stripChunkCodes(t);
  if (cleaned.isEmpty || cleaned != t) return '相关原文';
  return cleaned;
}

/// 从 AI 回答 / 历史消息收集到的原文 id 列表（去重保序）打开统一入口。
Future<void> showRelatedOriginals(BuildContext context, List<String> chunkIds,
        {String title = '相关原文'}) =>
    showRelatedOriginalsFrom(Navigator.of(context, rootNavigator: true), chunkIds,
        title: title);

/// 同上，但由调用方指定 Navigator。
/// 浮动会话窗用它：先把自己的 Overlay 关掉再打开原文页，避免会话窗压住原文。
Future<void> showRelatedOriginalsFrom(NavigatorState nav, List<String> chunkIds,
    {String title = '相关原文'}) async {
  final valid = _normalize(chunkIds);
  if (valid.isEmpty) return;
  if (valid.length == 1) {
    await openOriginalAt(nav.context, valid.first);
    return;
  }
  await nav.push(MaterialPageRoute<void>(
    builder: (_) => RelatedOriginalsScreen(ids: valid, title: title),
  ));
}

/// 打开某条原文：能定位就进阅读器对应位置，定位不了才退回分片卡片。
Future<void> openOriginalAt(BuildContext context, String chunkId) async {
  final id = chunkId.trim();
  if (id.isEmpty) return;
  Map<String, dynamic> detail;
  try {
    detail = await chunkDetail(id);
  } catch (_) {
    detail = const {};
  }
  if (!context.mounted) return;
  final layer = (detail['layer'] as num?)?.toInt() ?? 0;
  final source = (detail['source'] ?? '').toString().trim();
  // 只有「原著正文分片」（L1）才跳阅读器；导读/解析类分片留在卡片里展示。
  if (source.isEmpty || layer != 1) {
    await showChunkCard(context, id);
    return;
  }
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    builder: (_) => WorkReaderScreen(work: source, title: source, focusChunkId: id),
  ));
}

/// 「相关原文」列表页：一条条列出真实入库分片，点任一条跳到正文位置。
class RelatedOriginalsScreen extends StatefulWidget {
  final List<String> ids;
  final String title;
  const RelatedOriginalsScreen(
      {super.key, required this.ids, this.title = '相关原文'});

  @override
  State<RelatedOriginalsScreen> createState() => _RelatedOriginalsScreenState();
}

class _RelatedOriginalsScreenState extends State<RelatedOriginalsScreen> {
  final Map<String, Map<String, dynamic>> _details = {};
  bool _loading = true;

  // 选中摘录后的释义浮框状态（与导读页一致：只保留最后一次有效选区）。
  String _selected = '';

  // 会话浮窗（选中摘录点「对话/释义/追问/辩难/关联」时打开）
  bool _sheetOpen = false;
  ChatService? _chatSvc;
  VoidCallback? _chatListener;
  OverlayEntry? _chatEntry;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // 注意：dispose 里不能走 _closeChat()，它末尾会 setState（此刻 Element 已 defunct）。
    ttsStop();
    if (_chatListener != null && _chatSvc != null) {
      _chatSvc!.removeListener(_chatListener!);
    }
    _chatEntry?.remove();
    _chatEntry = null;
    _chatListener = null;
    super.dispose();
  }

  Future<void> _load() async {
    for (final id in widget.ids) {
      try {
        _details[id] = await chunkDetail(id);
      } catch (_) {
        _details[id] = const {};
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  void _acceptSelection(String t) {
    final s = t.trim();
    // 与导读页/阅读器一致：忽略空选区，只接受 <800 字的新锚点。
    if (s.isNotEmpty && s.length < 800 && s != _selected) {
      setState(() => _selected = s);
    }
  }

  void _dismissSelection() {
    if (_selected.isEmpty) return;
    setState(() => _selected = '');
  }

  void _copySelection() {
    if (_selected.isEmpty) return;
    Clipboard.setData(ClipboardData(text: _selected));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制选中文本'), duration: Duration(seconds: 1)),
    );
  }

  void _askWith(String text, ChatMode mode) {
    final anchor = text.trim();
    if (anchor.isEmpty) return;
    final svc = context.read<ChatService>();
    if (mode == ChatMode.chat) {
      // 「对话」是自由提问：只挂起选中原文并打开浮窗，等用户自己打完问题再发。
      svc.stageSelection(text: anchor);
      _dismissSelection();
      _openFloatingChat(svc);
      return;
    }
    // 释义 / 追问 / 辩难 / 关联是「就这段怎么展开」的一次性指令：点一下即发。
    svc.switchMode(mode);
    svc.send(content: mode.askPrompt(), selectedText: anchor);
    _dismissSelection();
    _openFloatingChat(svc);
  }

  void _openFloatingChat(ChatService svc) {
    if (_sheetOpen) return;
    final overlay = Overlay.of(context);
    final size = MediaQuery.of(context).size;
    final w = (size.width - 64).clamp(280.0, 372.0);
    final h = (size.height * 0.62).clamp(300.0, 560.0);
    final entry = OverlayEntry(
      builder: (_) => FloatingChat(
        turns: svc.turns,
        status: svc.status,
        criticalReading: svc.criticalReading,
        onToggleCritical: svc.toggleCriticalReading,
        onSend: (t) => svc.send(content: t),
        onClear: svc.clear,
        onClose: _closeChat,
        onOpenOriginal: _openRelatedOriginal,
        stagedSelection: svc.stagedSelection,
        onClearStaged: svc.clearStagedSelection,
        pending: svc.pending,
        error: svc.lastError,
        onRetry: svc.retryLast,
        initialOffset: Offset(size.width - w - 16, 96),
        bounds: size,
        size: Size(w, h),
      ),
    );
    _chatListener = () {
      if (entry.mounted) entry.markNeedsBuild();
    };
    _chatSvc = svc..addListener(_chatListener!);
    overlay.insert(entry);
    _chatEntry = entry;
    setState(() => _sheetOpen = true);
  }

  /// 「相关原文」跳转：浮窗在 Overlay 之上会压住列表页，先撤下再跳，回来恢复。
  Future<void> _openRelatedOriginal(List<String> ids) async {
    final svc = context.read<ChatService>();
    final nav = Navigator.of(context, rootNavigator: true);
    _closeChat();
    await showRelatedOriginalsFrom(nav, ids);
    if (!mounted) return;
    _openFloatingChat(svc);
  }

  void _closeChat() {
    // 关浮窗必须停朗读：浮窗收起后正在念的那条既看不到也点不到。
    ttsStop();
    if (_chatListener != null && _chatSvc != null) {
      _chatSvc!.removeListener(_chatListener!);
    }
    _chatEntry?.remove();
    _chatEntry = null;
    _chatListener = null;
    if (mounted) setState(() => _sheetOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Text(stripChunkCodes(widget.title),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        backgroundColor: AppColors.surface,
        elevation: 0,
      ),
      body: LayoutBuilder(
        builder: (context, cons) {
          final bodySize = Size(cons.maxWidth, cons.maxHeight);
          return Stack(
            children: [
              Positioned.fill(
                child: _loading
                    ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                    // 选区抬到「区域级」（与导读页同一套写法）：整页可拖选，
                    // 选中文本由 SelectionArea 汇总后交给浮框。之前用逐条 SelectableText
                    // 的回调，在安卓上长按选中常常不触发（弹不出浮框），故改成这套。
                    : SelectionArea(
                        contextMenuBuilder: (context, state) => const SizedBox.shrink(),
                        onSelectionChanged: (sel) =>
                            _acceptSelection(sel?.plainText ?? ''),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
                          itemCount: widget.ids.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (c, i) => _RelatedTile(
                            index: i + 1,
                            chunkId: widget.ids[i],
                            detail: _details[widget.ids[i]],
                            onDismissSelection: _dismissSelection,
                          ),
                        ),
                      ),
              ),
              // 选中摘录后的「释义/追问」浮框（选中出现，可拖动，贴顶让开正文）
              if (_selected.isNotEmpty)
                MovableBox(
                  key: ValueKey('rel-sel-${_selected.length}'),
                  bounds: bodySize,
                  size: const Size(360, 118),
                  initialOffset: Offset(
                    ((bodySize.width - 360) / 2).clamp(8.0, double.infinity),
                    10,
                  ),
                  child: SelectionAskPanel(
                    text: _selected,
                    speakId: 'sel-rel-${_selected.length}',
                    onCopy: _copySelection,
                    onDismiss: _dismissSelection,
                    onAsk: (m) => _askWith(_selected, m),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: Text(
            '相关原文片段（关键词检索，非逐条权威溯源）· 点任一条可跳到正文对应位置',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.ink400, height: 1.4),
          ),
        ),
      ),
    );
  }
}

class _RelatedTile extends StatelessWidget {
  final int index;
  final String chunkId;
  final Map<String, dynamic>? detail;
  final VoidCallback? onDismissSelection;
  const _RelatedTile({
    required this.index,
    required this.chunkId,
    this.detail,
    this.onDismissSelection,
  });

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    final d = detail ?? const <String, dynamic>{};
    final hasDetail = d.isNotEmpty;
    final source = (d['source'] ?? '').toString();
    final where = (d['source_location'] ?? '').toString();
    final text = (d['text'] ?? '').toString().replaceAll('\n', ' ').trim();
    final layer = (d['layer'] as num?)?.toInt() ?? 0;
    final isOriginal = source.isNotEmpty && layer == 1;

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          // 跳原文前先收起释义浮框，避免浮框压住跳转后的阅读器。
          onDismissSelection?.call();
          openOriginalAt(context, chunkId);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text('$index',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.brandDeep)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  !hasDetail
                      ? '相关原文'
                      : stripChunkCodes([if (source.isNotEmpty) source, if (where.isNotEmpty) where]
                          .join(' · ')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Text(isOriginal ? '跳到原文' : '查看片段',
                  style: TextStyle(fontSize: 13.5, color: AppColors.brand)),
              Icon(Icons.chevron_right, size: 17, color: AppColors.ink400),
            ]),
            if (!hasDetail)
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('正在读取原文…',
                    style: TextStyle(fontSize: 13, color: AppColors.ink400)),
              ),
            if (text.isNotEmpty) _excerpt(text),
          ]),
        ),
      ),
    );
  }

  /// 摘录：只负责排版。选中/浮框由外层 SelectionArea 统一接管
  /// （逐条 SelectableText 的回调在安卓上不可靠，见 build 里的注释）。
  Widget _excerpt(String text) {
    final shown = text.length > 110 ? '${text.substring(0, 110)}…' : text;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        shown,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 16.5, color: AppColors.ink700, height: 1.65),
      ),
    );
  }
}

/// 统一的小按钮：所有 AI / 历史气泡复用同一个「相关原文」入口。
class RelatedOriginalButton extends StatelessWidget {
  final List<String> chunkIds;
  final bool compact;
  final String? label;

  /// 打开原文前先执行（浮动会话窗用它把自己撤下来，避免压住原文页）。
  final VoidCallback? onBeforeOpen;

  /// 完全接管打开动作（浮动会话窗：先撤浮窗、读原文、回来再恢复浮窗）。
  final Future<void> Function(List<String> ids)? onOpen;

  const RelatedOriginalButton({
    super.key,
    required this.chunkIds,
    this.compact = false,
    this.label,
    this.onBeforeOpen,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    if (chunkIds.isEmpty) return const SizedBox.shrink();
    return OutlinedButton.icon(
      icon: Icon(Icons.link, size: compact ? 13 : 14),
      label: Text(_cleanLabel(label)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
            fontSize: 11,
            fontFamily: 'Deng',
            fontFamilyFallback: ['Deng', 'Roboto', 'WarnSym']),
      ),
      onPressed: () async {
        if (onOpen != null) {
          await onOpen!(chunkIds);
          return;
        }
        final nav = Navigator.of(context, rootNavigator: true);
        onBeforeOpen?.call();
        await showRelatedOriginalsFrom(nav, chunkIds);
      },
    );
  }
}
