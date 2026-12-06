// 概念链路页（P1-5）
//
// 「A 是怎么推到 B 的」是教学里最常问的一句，而图谱只给了散点关系。
// 这里在既有 73 条边上跑无向 BFS 找最短链路，每一步都挂真实原文出处：
//   · 没有出处的边不参与连通（宁可查不到，也不给一条没依据的链）；
//   · 图上不相连的两个概念之间就明说「还没有连上的依据」，不靠推理补桥；
//   · 每一步都能点开对应段落读原文，用户自己核对。
import 'package:flutter/material.dart';

import '../offline/local_concepts.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

const _categoryColors = <String, Color>{
  '唯物论': Color(0xFFC8161D),
  '辩证法': Color(0xFF7A0E13),
  '认识论': Color(0xFFD4A017),
  '历史观': Color(0xFF16A34A),
  '政治经济学': Color(0xFF1D4ED8),
  '科学社会主义': Color(0xFF9333EA),
};

class ConceptPathScreen extends StatefulWidget {
  const ConceptPathScreen({super.key, this.fromName = '', this.toName = ''});

  /// 从概念详情进来时带起的出发概念；目标由用户在页内选。
  final String fromName;
  final String toName;

  @override
  State<ConceptPathScreen> createState() => _ConceptPathScreenState();
}

class _ConceptPathScreenState extends State<ConceptPathScreen> {
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic>? _from;
  Map<String, dynamic>? _to;
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await LocalConcepts.ensure();
    if (!mounted) return;
    setState(() {
      _from = LocalConcepts.byName(widget.fromName);
      _to = LocalConcepts.byName(widget.toName);
      _loading = false;
    });
    if (_from != null && _to != null) await _find();
  }

  Future<void> _find() async {
    final from = '${_from?['name'] ?? ''}';
    final to = '${_to?['name'] ?? ''}';
    if (from.isEmpty || to.isEmpty) return;
    setState(() => _busy = true);
    final result = await LocalConcepts.path(from, to);
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }

  Future<void> _pick({required bool asTarget}) async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ConceptPicker(),
    );
    if (!mounted) return;
    if (picked == null) return;
    setState(() {
      if (asTarget) {
        _to = picked;
      } else {
        _from = picked;
      }
      _result = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          GradientHeader(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              tooltip: '返回',
              onPressed: () => Navigator.maybePop(context),
            ),
            title: '概念链路',
            subtitle: _loading
                ? '正在载入概念…'
                : '查「A 是怎么推到 B 的」· 每一步都有原文出处',
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                      children: [
                        _pickers(),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _from == null || _to == null || _busy
                              ? null
                              : _find,
                          icon: _busy
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.route, size: 18),
                          label: Text(_busy ? '正在找链路…' : '查链路'),
                        ),
                        const SizedBox(height: 16),
                        if (_result != null) _resultView(_result!),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pickers() {
    return Row(
      children: [
        Expanded(
          child: _pickerCard(
            label: '从这里出发',
            value: '${_from?['name'] ?? ''}',
            onTap: _busy ? null : () => _pick(asTarget: false),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.arrow_forward, size: 16, color: AppColors.ink400),
        ),
        Expanded(
          child: _pickerCard(
            label: '要推到',
            value: '${_to?['name'] ?? ''}',
            onTap: _busy ? null : () => _pick(asTarget: true),
          ),
        ),
      ],
    );
  }

  Widget _pickerCard({
    required String label,
    required String value,
    required VoidCallback? onTap,
  }) {
    final empty = value.isEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: AppColors.ink400),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    empty ? '选一个概念' : value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: empty ? AppColors.ink400 : AppColors.ink900,
                    ),
                  ),
                ),
                const Icon(
                  Icons.expand_more,
                  size: 18,
                  color: AppColors.ink400,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultView(Map<String, dynamic> r) {
    final found = r['found'] == true;
    final steps = ((r['steps'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    if (!found) {
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '这两个概念之间还没有连上的依据',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '本机收录的原文里，这两个概念分属两条还没接上的链。'
              '换一对概念试试，或先在图谱上看它们各自的邻居。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: AppColors.ink500,
              ),
            ),
          ],
        ),
      );
    }
    if (steps.isEmpty) {
      return const Text(
        '这是同一个概念，不必查链路。',
        style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '共 ${steps.length} 步 · 每步都能读原文核对',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.ink500,
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < steps.length; i++) _stepCard(i + 1, steps[i]),
      ],
    );
  }

  Widget _stepCard(int no, Map<String, dynamic> s) {
    final head = (s['from'] as Map?)?.cast<String, dynamic>() ?? const {};
    final tail = (s['to'] as Map?)?.cast<String, dynamic>() ?? const {};
    final loc = (s['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
    final category = '${head['category'] ?? ''}';
    final color = _categoryColors[category] ?? AppColors.brand;
    final quote = '${s['quote'] ?? ''}';
    final work = '${loc['work'] ?? ''}';
    final chunkId = '${s['source'] ?? ''}';
    final note = '${s['note'] ?? ''}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Text(
                    '$no',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${head['name'] ?? ''} → ${tail['name'] ?? ''}',
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink900,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${s['label'] ?? ''}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                note,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  color: AppColors.ink700,
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (quote.isEmpty)
              const Text(
                '这一步的原文句子本机暂时截不到，只保留关系本身。',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink400),
              )
            else
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: AppColors.goldSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '原文：$quote',
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.7,
                        color: AppColors.ink900,
                      ),
                    ),
                    if (work.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$work · ${loc['section'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.ink400,
                              ),
                            ),
                          ),
                          if (chunkId.isNotEmpty)
                            InkWell(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => WorkReaderScreen(
                                    work: work,
                                    title: work,
                                    focusChunkId: chunkId,
                                  ),
                                ),
                              ),
                              child: const Text(
                                '读原文',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.brand,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 选概念：页内搜索（名称 / 定义），点一行返回。
class _ConceptPicker extends StatefulWidget {
  const _ConceptPicker();

  @override
  State<_ConceptPicker> createState() => _ConceptPickerState();
}

class _ConceptPickerState extends State<_ConceptPicker> {
  final TextEditingController _ctl = TextEditingController();
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _items = _all();
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _all() {
    final nodes = LocalConcepts.graph(category: '', camp: '');
    return ((nodes['concepts'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
  }

  void _onQuery(String q) {
    if (q.trim().isEmpty) {
      setState(() => _items = _all());
      return;
    }
    final res = LocalConcepts.search(q);
    final ids = {
      for (final it in ((res['items'] as List?) ?? const []))
        '${(it as Map)['id']}',
    };
    setState(() {
      _items = _all().where((c) => ids.contains('${c['id']}')).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.94,
      builder: (context, scroll) => Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: TextField(
                controller: _ctl,
                autofocus: true,
                onChanged: _onQuery,
                decoration: InputDecoration(
                  hintText: '搜概念名或定义',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    borderSide: const BorderSide(color: AppColors.line),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _items.isEmpty
                  ? const Center(
                      child: Text(
                        '没有匹配的概念',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.ink500,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final c = _items[i];
                        final category = '${c['category'] ?? ''}';
                        final color =
                            _categoryColors[category] ?? AppColors.ink500;
                        return ListTile(
                          dense: true,
                          title: Text(
                            '${c['name']}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink900,
                            ),
                          ),
                          subtitle: Text(
                            category,
                            style: TextStyle(fontSize: 11.5, color: color),
                          ),
                          onTap: () => Navigator.pop(context, c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
