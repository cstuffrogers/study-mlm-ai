// 每日一句 / 每日一题（A3）
//
// 为什么值得单独一页：每天有一个「打开就有东西看」的入口，比让人自己决定
// 「今天学哪章」门槛低得多。两者都按日期定种子：同一天重开还是同一条，
// 明天自然换一条 —— 不需要联网、不需要服务端排期。
//
// 内容红线：句子只取概念的真实出处（`LocalConcepts.detail().sources`），
// 取不到就不显示这一块；题目只从本机题库里挑非主观、非试用的题。
import 'package:flutter/material.dart';

import '../offline/local_daily.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import '../widgets/chunk_tag.dart';
import 'concept_graph_screen.dart';
import 'work_reader_screen.dart';

class DailyScreen extends StatefulWidget {
  final String routeId;
  const DailyScreen({super.key, this.routeId = 'route_A'});

  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> {
  bool _loading = true;
  Map<String, dynamic> _data = const {};
  Map<String, dynamic>? _reveal;
  String? _picked;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    Map<String, dynamic> data;
    try {
      data = await LocalDaily.today(routeId: widget.routeId);
    } catch (_) {
      data = const {};
    }
    if (!mounted) return;
    setState(() {
      _data = data;
      _reveal = null;
      _picked = null;
      _loading = false;
    });
  }

  Map<String, dynamic>? get _quote =>
      (_data['quote'] as Map?)?.cast<String, dynamic>();

  Map<String, dynamic>? get _item =>
      (_data['item'] as Map?)?.cast<String, dynamic>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('每日一学'),
        actions: [
          IconButton(
            tooltip: '换一组',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                children: [
                  _head(),
                  const SizedBox(height: 12),
                  _quoteCard(),
                  const SizedBox(height: 12),
                  _itemCard(),
                ],
              ),
      ),
    );
  }

  Widget _head() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.brand, AppColors.brandDeep],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(AppRadius.hero),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_data['date'] ?? ''}',
              style: const TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 4),
          const Text('今天的原文与一道题',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
          const SizedBox(height: 4),
          const Text('每天一条，换天自动换内容；同一天重新打开还是这一条。',
              style: TextStyle(fontSize: 11.5, color: Colors.white70, height: 1.5)),
        ]),
      );

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );

  Widget _quoteCard() {
    final q = _quote;
    if (q == null) {
      return _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('今日原文'),
          const SizedBox(height: 8),
          const Text('今天没有可选的原句（概念出处还没加载好），可以先去概念图谱看看。',
              style: TextStyle(fontSize: 12.5, height: 1.6, color: AppColors.ink500)),
        ]),
      );
    }
    final locator = (q['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('今日原文'),
        const SizedBox(height: 8),
        Text('「${q['quote'] ?? ''}」',
            style: const TextStyle(
                fontSize: 14, height: 1.75, color: AppColors.ink900)),
        const SizedBox(height: 8),
        Text(
          '${locator['work'] ?? q['work'] ?? ''}'
          '${(locator['section'] ?? '') == '' ? '' : ' · ${locator['section']}'}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.ink500),
        ),
        const SizedBox(height: 6),
        Text('相关概念：${q['concept'] ?? ''}',
            style: const TextStyle(fontSize: 12, color: AppColors.brand)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          TextButton.icon(
            onPressed: () => _openWork('${q['work'] ?? locator['work'] ?? ''}',
                '${locator['work'] ?? q['work'] ?? ''}', '${q['chunk_id'] ?? ''}'),
            icon: const Icon(Icons.menu_book_rounded, size: 18),
            label: const Text('看原文'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.brand,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    ConceptGraphScreen(initialFocusName: '${q['concept'] ?? ''}'),
              ),
            ),
            icon: const Icon(Icons.hub_outlined, size: 18),
            label: const Text('在图谱里定位'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.ink700,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ]),
      ]),
    );
  }

  Future<void> _openWork(String work, String title, String chunkId) async {
    if (work.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkReaderScreen(
          work: work,
          title: title.isEmpty ? work : title,
          focusChunkId: chunkId.isEmpty ? null : chunkId,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
  }

  Widget _itemCard() {
    final it = _item;
    if (it == null) {
      return _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('今日一题'),
          const SizedBox(height: 8),
          const Text('本机题库里还没有可出的题。',
              style: TextStyle(fontSize: 12.5, color: AppColors.ink500)),
        ]),
      );
    }
    final options = ((it['options'] as List?) ?? const []);
    final revealed = _reveal != null;
    final answer = '${it['answer'] ?? ''}';
    final reveal = _reveal ?? const {};
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _label('今日一题'),
          const Spacer(),
          if ('${it['node_name'] ?? ''}'.isNotEmpty)
            Flexible(
              child: Text('${it['node_name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 11.5, color: AppColors.ink400)),
            ),
        ]),
        const SizedBox(height: 8),
        Text('${it['stem'] ?? ''}',
            style: const TextStyle(
                fontSize: 13.5, height: 1.7, color: AppColors.ink900)),
        const SizedBox(height: 8),
        for (var i = 0; i < options.length; i++)
          _option(i, '${options[i]}', revealed, answer),
        const SizedBox(height: 6),
        if (!revealed)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: () => setState(() {
                _reveal = LocalDaily.reveal('${it['id'] ?? ''}');
              }),
              child: const Text('看答案'),
            ),
          )
        else
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppRadius.chip),
              ),
              child: Text(
                '答案：${'${reveal['answer_text'] ?? ''}'.isEmpty ? answer : reveal['answer_text']}',
                style: const TextStyle(
                    fontSize: 12.5, height: 1.6, color: AppColors.ink900),
              ),
            ),
            if ('${reveal['explanation'] ?? ''}'.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('解析：${reveal['explanation']}',
                  style: const TextStyle(
                      fontSize: 12, height: 1.65, color: AppColors.ink700)),
            ],
            if ('${reveal['source_chunk_id'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 8),
              ChunkTag(
                chunkId: '${reveal['source_chunk_id']}',
                label: '溯源 原文段落',
                fallbackText: '${reveal['explanation'] ?? ''}',
              ),
            ],
          ]),
      ]),
    );
  }

  Widget _option(int i, String text, bool revealed, String answer) {
    final letter = String.fromCharCode(65 + i);
    final isAnswer = answer.toUpperCase().startsWith(letter);
    final picked = _picked == letter;
    final border = revealed && isAnswer
        ? AppColors.success
        : picked
            ? AppColors.brand
            : AppColors.line;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        onTap: revealed ? null : () => setState(() => _picked = letter),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: revealed && isAnswer
                ? AppColors.success.withValues(alpha: 0.07)
                : Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.chip),
            border: Border.all(color: border),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$letter.',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: revealed && isAnswer
                        ? AppColors.success
                        : AppColors.ink500)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(text,
                  style: const TextStyle(
                      fontSize: 12.5, height: 1.6, color: AppColors.ink700)),
            ),
            if (revealed && isAnswer)
              const Icon(Icons.check_circle,
                  size: 16, color: AppColors.success),
          ]),
        ),
      ),
    );
  }

  Widget _label(String text) => Text(text,
      style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: AppColors.brand));
}
