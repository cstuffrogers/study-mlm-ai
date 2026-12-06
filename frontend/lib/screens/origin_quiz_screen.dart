// 「这句在哪本书里」——原文归属小游戏（A2 / D259）。
//
// 玩法：本机随机抽一句真实的原著原话，四选一「出自哪部著作」。
// 答完当场公布出处，一键跳进阅读器读那一段；十题一轮，成绩存在本机。
//
// 这不是检索，也不是考试：
//   · 不建索引、不扫全库找词，题目全部来自本机已有分片；
//   · 不给「正确率」贴标签、不排名、不联网；
//   · 答错只说「这句出自《X》」，不训人。
import 'package:flutter/material.dart';

import '../offline/local_origin_quiz.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class OriginQuizScreen extends StatefulWidget {
  const OriginQuizScreen({super.key});

  @override
  State<OriginQuizScreen> createState() => _OriginQuizScreenState();
}

class _OriginQuizScreenState extends State<OriginQuizScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _items = const [];
  int _index = 0;
  int? _answered;
  int _correct = 0;
  bool _finished = false;
  Map<String, dynamic> _stats = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _finished = false;
      _items = const [];
      _index = 0;
      _answered = null;
      _correct = 0;
      _stats = const {};
    });
    Map<String, dynamic> data;
    try {
      data = await LocalOriginQuiz.round();
    } catch (_) {
      data = const {};
    }
    if (!mounted) return;
    setState(() {
      _items = ((data['items'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      _stats = LocalOriginQuiz.stats();
      _loading = false;
    });
  }

  Map<String, dynamic>? get _current =>
      _index < _items.length ? _items[_index] : null;

  Future<void> _choose(int i) async {
    if (_answered != null) return;
    final it = _current;
    if (it == null) return;
    final answer = (it['answer_index'] as num?)?.toInt() ?? -1;
    final ok = i == answer;
    setState(() {
      _answered = i;
      if (ok) _correct += 1;
    });
    if (_index + 1 >= _items.length) {
      final stats = await LocalOriginQuiz.submit(
        correct: _correct,
        total: _items.length,
      );
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _finished = true;
      });
    }
  }

  Future<void> _next() async {
    if (_index + 1 >= _items.length) return;
    setState(() {
      _index += 1;
      _answered = null;
    });
  }

  void _open(Map<String, dynamic> it) {
    final work = '${it['answer'] ?? ''}';
    if (work.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkReaderScreen(
          work: work,
          title: work,
          focusChunkId: '${it['id'] ?? ''}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('这句在哪本书里'),
        actions: [
          IconButton(
            tooltip: '换一轮',
            icon: const Icon(Icons.casino_outlined),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
                ? _empty()
                : _finished
                    ? _result()
                    : _question(),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );

  Widget _empty() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _card(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('这一轮没抽到能出的题',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink900)),
              const SizedBox(height: 8),
              const Text(
                '本机原文都在，但要挑出「一句完整、又不含标记」的原话，还要在同期著作里'
                '凑够三个可辨的选项，偶尔会凑不齐。换一轮就好。',
                style: TextStyle(
                    fontSize: 12, height: 1.7, color: AppColors.ink500),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('换一轮')),
            ]),
          ),
        ],
      );

  Widget _question() {
    final it = _current!;
    final options = (it['options'] as List?) ?? const [];
    final answer = (it['answer_index'] as num?)?.toInt() ?? -1;
    final answered = _answered;
    final locator = (it['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Row(children: [
          Text('第 ${_index + 1} / ${_items.length} 题',
              style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
          const Spacer(),
          Text('已答对 $_correct',
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.brand)),
        ]),
        const SizedBox(height: 8),
        AnimatedBar(
          value: _items.isEmpty ? 0 : (_index + 1) / _items.length,
          height: 5,
          color: AppColors.brand,
        ),
        const SizedBox(height: 14),
        AnimatedEntrance(
          child: _card(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('这句原话出自哪部著作？',
                  style: TextStyle(fontSize: 12, color: AppColors.ink500)),
              const SizedBox(height: 10),
              Text('「${it['quote'] ?? ''}」',
                  style: const TextStyle(
                      fontSize: 14.5, height: 1.85, color: AppColors.ink900)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < options.length; i++) ...[
          _option(i, '${options[i]}', answered, answer),
          const SizedBox(height: 8),
        ],
        if (answered != null) ...[
          const SizedBox(height: 4),
          _card(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                answered == answer ? '认出来了' : '这句出自《${it['answer'] ?? ''}》',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: answered == answer ? AppColors.success : AppColors.ink900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${locator['work'] ?? ''}'
                '${'${locator['section'] ?? ''}'.isEmpty ? '' : ' · ${locator['section']}'}'
                '${'${locator['para'] ?? ''}'.isEmpty ? '' : ' · ${locator['para']}'}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.ink400),
              ),
              const SizedBox(height: 10),
              Row(children: [
                TextButton.icon(
                  onPressed: () => _open(it),
                  icon: const Icon(Icons.menu_book_rounded, size: 16),
                  label: const Text('读这一段', style: TextStyle(fontSize: 12.5)),
                ),
                const Spacer(),
                if (_index + 1 < _items.length)
                  FilledButton(
                    onPressed: _next,
                    child: const Text('下一题'),
                  ),
              ]),
            ]),
          ),
        ],
      ],
    );
  }

  Widget _option(int i, String label, int? answered, int answer) {
    final picked = answered == i;
    final isAnswer = i == answer;
    Color border = AppColors.line;
    Color bg = AppColors.surface;
    Color ink = AppColors.ink700;
    if (answered != null) {
      if (isAnswer) {
        border = AppColors.success;
        bg = AppColors.success.withValues(alpha: 0.08);
        ink = AppColors.success;
      } else if (picked) {
        border = AppColors.danger;
        bg = AppColors.danger.withValues(alpha: 0.06);
        ink = AppColors.danger;
      }
    }
    return Material(
      color: bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        onTap: answered == null ? () => _choose(i) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(children: [
            Icon(
              answered == null
                  ? Icons.circle_outlined
                  : isAnswer
                      ? Icons.check_circle_rounded
                      : picked
                          ? Icons.cancel_rounded
                          : Icons.circle_outlined,
              size: 18,
              color: answered == null ? AppColors.ink400 : ink,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label,
                  style: TextStyle(fontSize: 13.5, height: 1.4, color: ink)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _result() {
    final best = (_stats['best'] as num?)?.toInt() ?? 0;
    final played = (_stats['played'] as num?)?.toInt() ?? 0;
    final correctAll = (_stats['correct'] as num?)?.toInt() ?? 0;
    final total = _items.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('这一轮对了 $_correct / $total',
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink900)),
            const SizedBox(height: 8),
            Text(
              _correct == total
                  ? '十句都能认出出处，说明你是真的在读原著，不是在背结论。'
                  : _correct * 2 >= total
                      ? '认得大半。认错的几句，点进去读一段，比记书名有用。'
                      : '大部分没认出来不奇怪 —— 原著的话风相近，'
                          '靠一句就认出作者本来就是硬功夫。读几段再回来。',
              style: const TextStyle(
                  fontSize: 12.5, height: 1.7, color: AppColors.ink500),
            ),
            const SizedBox(height: 14),
            Row(children: [
              _statBox('最好成绩', '$best / $total'),
              const SizedBox(width: 10),
              _statBox('累计答题', '$played 题'),
              const SizedBox(width: 10),
              _statBox('累计答对', '$correctAll 题'),
            ]),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.casino_outlined, size: 18),
                label: const Text('再来一轮'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '题目全部取自本机原著原文，每句都能点开读。这里不做排名、不上传成绩。',
            style: TextStyle(fontSize: 11, height: 1.6, color: AppColors.ink400),
          ),
        ),
      ],
    );
  }

  Widget _statBox(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF7F5),
            borderRadius: BorderRadius.circular(AppRadius.chip),
          ),
          child: Column(children: [
            Text(value,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.brand)),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(fontSize: 10.5, color: AppColors.ink500)),
          ]),
        ),
      );
}
