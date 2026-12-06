// 笔记原文弹层（自下往上弹出）
//
// 用户实报：在「读书笔记」页点一条笔记，希望**直接从屏幕下方向上弹出一个
// 页面**，就地看到这条笔记对应的原文那一段（当初标记的文字），而不是被
// 直接带到原文阅读器里、再自己找是哪一段。
//
// 为什么单独做一个组件：
//  · 取原文要走「分片 id + 段落下标」的异步链路（`LocalNotes.paragraphText`），
//    弹层里得有自己的加载态，不能塞进列表项里同步算；
//  · 「去原文阅读」仍保留为次级操作 —— 想接着往下读原文时还能跳过去，
//    弹层本身只负责「先看清自己标的是哪句话」。
import 'package:flutter/material.dart';

import '../offline/local_notes.dart';
import '../theme/app_theme.dart';

class NoteQuoteSheet extends StatefulWidget {
  const NoteQuoteSheet({
    super.key,
    required this.work,
    required this.tag,
    required this.note,
    required this.chunkId,
    this.para,
    this.inferred = false,
    this.onJump,
  });

  /// 笔记所属著作（用于标题，也是取原文的出处）。
  final String work;

  /// 标注词（可为空）。
  final String tag;

  /// 用户写下的想法（可为空）。
  final String note;

  /// 分片 id（空表示这条笔记没记下原文出处，只能看自己的想法）。
  final String chunkId;

  /// 段落下标（该分片内的第几段）。
  final int? para;

  /// 分片 id 是「按著作 + 段落下标补回」的（旧版本笔记没存分片 id）。
  /// 位置是推算出来的，界面上要明说，不能当成必然对。
  final bool inferred;

  /// 点「去原文阅读」时回调（由页面决定怎么跳）。
  final VoidCallback? onJump;

  @override
  State<NoteQuoteSheet> createState() => _NoteQuoteSheetState();
}

class _NoteQuoteSheetState extends State<NoteQuoteSheet> {
  bool _loading = true;
  String _quote = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var quote = '';
    if (widget.chunkId.isNotEmpty) {
      try {
        quote = await LocalNotes.paragraphText(widget.chunkId, widget.para);
      } catch (_) {
        // 资产缺失/损坏时只显示「读不到原文」，不让弹层炸掉。
        quote = '';
      }
    }
    if (!mounted) return;
    setState(() {
      _quote = quote;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return Container(
      constraints: BoxConstraints(maxHeight: h * 0.8),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            // 顶部的短横条：明示这是可从上往下拖走的弹层。
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.ink400.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '这条笔记的原文',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.work.isEmpty ? '未标注著作' : widget.work,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.brandDeep,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    color: AppColors.ink500,
                    tooltip: '关闭',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _quoteBlock(),
                    if (widget.tag.isNotEmpty || widget.note.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Text(
                            '我的笔记',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink500,
                            ),
                          ),
                          if (widget.tag.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.goldSoft,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                widget.tag,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.ink700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (widget.note.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        SelectableText(
                          widget.note,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.55,
                            color: AppColors.ink700,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
              child: Row(
                children: [
                  if (widget.onJump != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: widget.onJump,
                        icon: const Icon(Icons.menu_book_outlined, size: 17),
                        label: const Text('去原文阅读'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.brandDeep,
                          side: BorderSide(
                            color: AppColors.brand.withValues(alpha: 0.35),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  if (widget.onJump != null) const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.maybePop(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.brand,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      child: const Text('知道了'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quoteBlock() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 26),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_quote.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.goldSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Text(
          '这条笔记没有记下原文出处，只能看自己的想法。',
          style: TextStyle(fontSize: 13, color: AppColors.ink700, height: 1.5),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      decoration: BoxDecoration(
        color: AppColors.goldSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(color: AppColors.gold.withValues(alpha: 0.7), width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            _quote,
            style: const TextStyle(
              fontSize: 15,
              height: 1.7,
              color: AppColors.ink900,
            ),
          ),
          if (widget.inferred) ...[
            const SizedBox(height: 8),
            Text(
              '这条笔记是旧版本记的，段落位置按当时的段落下标推算，可能与实际位置略有出入。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.ink500.withValues(alpha: 0.95),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
