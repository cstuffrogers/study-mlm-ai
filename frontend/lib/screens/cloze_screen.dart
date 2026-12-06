// 记忆抽认卡（B5）—— 把原文句子挖一个空，考「这个词还记不记得」。
//
// 口径（与 `LocalCloze` 同一套）：
//   · 只挖**概念名或原文别名真出现**的地方，一张卡只挖一处；
//   · 没有真实出处的概念不出卡，页面上如实说明「N 个概念没有可出的卡」；
//   · 顺序按概念名排，不随机洗牌 —— 想重来一遍时顺序一致才好对照。
import 'package:flutter/material.dart';

import '../offline/local_cloze.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class ClozeScreen extends StatefulWidget {
  const ClozeScreen({super.key});

  @override
  State<ClozeScreen> createState() => _ClozeScreenState();
}

class _ClozeScreenState extends State<ClozeScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _cards = const [];
  int _skipped = 0;
  int _index = 0;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    Map<String, dynamic> data;
    try {
      data = await LocalCloze.cards();
    } catch (_) {
      data = const {};
    }
    if (!mounted) return;
    setState(() {
      _cards = ((data['items'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      _skipped = (data['skipped'] as num?)?.toInt() ?? 0;
      _index = 0;
      _shown = false;
      _loading = false;
    });
  }

  Map<String, dynamic>? get _card =>
      _cards.isEmpty ? null : _cards[_index.clamp(0, _cards.length - 1)];

  void _next() {
    if (_cards.isEmpty) return;
    setState(() {
      _index = (_index + 1) % _cards.length;
      _shown = false;
    });
  }

  void _prev() {
    if (_cards.isEmpty) return;
    setState(() {
      _index = (_index - 1 + _cards.length) % _cards.length;
      _shown = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('记忆抽认卡'),
        actions: [
          IconButton(
            tooltip: '重新洗牌',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _cards.isEmpty
                ? _empty()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                    children: [
                      _progress(),
                      const SizedBox(height: 10),
                      _cardView(_card!),
                      const SizedBox(height: 12),
                      _actions(),
                      const SizedBox(height: 10),
                      _footNote(),
                    ],
                  ),
      ),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.style_outlined, size: 40, color: AppColors.ink400),
            const SizedBox(height: 10),
            const Text('还没有可出的抽认卡',
                style: TextStyle(fontSize: 14, color: AppColors.ink700)),
            const SizedBox(height: 6),
            const Text(
              '抽认卡只从「概念在原文里真出现过」的句子里出。\n概念出处还没加载好时可以稍后再看。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ]),
        ),
      );

  Widget _progress() {
    final total = _cards.length;
    // 各占一半：窄屏 + 字号放大时靠 Spacer 硬撑会横向溢出。
    return Row(children: [
      Expanded(
        child: Text('第 ${_index + 1} / $total 张',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text('$_skipped 个概念没有可出的卡',
            maxLines: 1,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: AppColors.ink400)),
      ),
    ]);
  }

  Widget _cardView(Map<String, dynamic> c) {
    final locator = (c['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if ('${c['category'] ?? ''}'.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.brandSoft,
                borderRadius: BorderRadius.circular(AppRadius.chip),
              ),
              child: Text('${c['category']}',
                  style: const TextStyle(fontSize: 11, color: AppColors.brand)),
            ),
          const Spacer(),
          if (c['camp'] == 'criticized')
            const Text('【批判对象·非借鉴】',
                style: TextStyle(fontSize: 10.5, color: AppColors.danger)),
        ]),
        const SizedBox(height: 12),
        Text('${c['front'] ?? ''}',
            style: const TextStyle(
                fontSize: 14.5, height: 1.85, color: AppColors.ink900)),
        const SizedBox(height: 14),
        if (_shown)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('答案：${c['answer'] ?? ''}（${c['concept'] ?? ''}）',
                  style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink900)),
              if (c['aliased'] == true) ...[
                const SizedBox(height: 4),
                Text('原文用词与概念名不同，这里挖的是原文用词。',
                    style: const TextStyle(
                        fontSize: 11.5, height: 1.5, color: AppColors.ink500)),
              ],
            ]),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: () => setState(() => _shown = true),
              icon: const Icon(Icons.visibility_rounded, size: 18),
              label: const Text('想好了，看答案'),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          '${locator['work'] ?? c['work'] ?? ''}'
          '${(locator['section'] ?? '') == '' ? '' : ' · ${locator['section']}'}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.ink400),
        ),
      ]),
    );
  }

  Widget _actions() => Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _prev,
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            label: const Text('上一张'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: _next,
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            label: const Text('下一张'),
          ),
        ),
      ]);

  Widget _footNote() {
    final c = _card;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (c != null && '${c['chunk_id'] ?? ''}'.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _openSource(c),
            icon: const Icon(Icons.menu_book_rounded, size: 18),
            label: const Text('看这句话的原文'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.brand,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
      const Text(
        '卡片按概念名排序，不随机：想对照着回看同一批卡片时顺序一致。',
        style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400),
      ),
    ]);
  }

  Future<void> _openSource(Map<String, dynamic> c) async {
    final locator = (c['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
    final work = '${c['work'] ?? locator['work'] ?? ''}';
    if (work.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkReaderScreen(
          work: work,
          title: work,
          focusChunkId: '${c['chunk_id'] ?? ''}',
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
  }
}
