// 「学着怎么说」——照着真实原句的骨架，写自己的句子（A3 / D259）。
//
// 页面只做三段：真句 → 骨架 → 你写一句。
// 反馈只说三件事（够不够长 / 句式用没用上 / 说没说到概念），
// **不给总分、不评思想深度**，避免让人以为这是阅卷。
import 'package:flutter/material.dart';

import '../offline/local_imitation.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class ImitationScreen extends StatefulWidget {
  const ImitationScreen({super.key});

  @override
  State<ImitationScreen> createState() => _ImitationScreenState();
}

class _ImitationScreenState extends State<ImitationScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _patterns = const [];
  Map<String, dynamic> _stats = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await LocalImitation.ensure();
    if (!mounted) return;
    setState(() {
      _patterns = LocalImitation.patterns;
      _stats = LocalImitation.stats();
      _loading = false;
    });
  }

  Future<void> _open(Map<String, dynamic> p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ImitationPracticeScreen(patternId: '${p['id']}')),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('学着怎么说')),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _patterns.isEmpty
                ? _empty()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      _intro(),
                      const SizedBox(height: 12),
                      for (final p in _patterns) ...[
                        _patternCard(p),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
      ),
    );
  }

  Widget _empty() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: const [
          Text(
            '本机数据待更新：这一页要用到「真实句式」资产，当前版本里没读到。',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AppColors.ink500),
          ),
        ],
      );

  Widget _intro() {
    final done = (_stats['submissions'] as num?)?.toInt() ?? 0;
    final aligned = (_stats['aligned'] as num?)?.toInt() ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('照着真句子练骨架',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.ink900)),
        const SizedBox(height: 6),
        const Text(
          '每一条都先给你一句原著里的原话，再拆出它的骨架，然后请你用同一个骨架'
          '写一句自己的话。这是结构练习：不评思想深度，也不给你打分。',
          style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink700),
        ),
        if (done > 0) ...[
          const SizedBox(height: 8),
          Text('已写 $done 句，其中 $aligned 句三项都对',
              style: const TextStyle(fontSize: 11.5, color: AppColors.ink500)),
        ],
      ]),
    );
  }

  Widget _patternCard(Map<String, dynamic> p) {
    final skeleton = [for (final m in (p['skeleton'] as List? ?? const [])) '$m'];
    final n = LocalImitation.history('${p['id']}').length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${p['name'] ?? ''}',
                style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
          if (n > 0)
            Text('写过 $n 句',
                style: const TextStyle(fontSize: 11, color: AppColors.ink400)),
        ]),
        const SizedBox(height: 4),
        Text('${p['tip'] ?? ''}',
            style: const TextStyle(
                fontSize: 11.5, height: 1.5, color: AppColors.ink500)),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF7F5),
            borderRadius: BorderRadius.circular(AppRadius.chip),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('「${p['example'] ?? ''}」',
                style: const TextStyle(
                    fontSize: 12.5, height: 1.75, color: AppColors.ink700)),
            const SizedBox(height: 4),
            Text(
              '${p['work'] ?? ''}${'${p['section'] ?? ''}'.isEmpty ? '' : ' · ${p['section']}'}',
              style: const TextStyle(fontSize: 10.5, color: AppColors.ink400),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.brand.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(skeleton.join('……'),
                style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.brand)),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: () => _open(p),
            icon: const Icon(Icons.edit_note_rounded, size: 18),
            label: const Text('试着写一句', style: TextStyle(fontSize: 12.5)),
          ),
        ]),
      ]),
    );
  }
}

/// 单条句式的练习页：看原句 → 写自己的 → 三项反馈。
class ImitationPracticeScreen extends StatefulWidget {
  final String patternId;
  const ImitationPracticeScreen({super.key, required this.patternId});

  @override
  State<ImitationPracticeScreen> createState() => _ImitationPracticeScreenState();
}

class _ImitationPracticeScreenState extends State<ImitationPracticeScreen> {
  final TextEditingController _c = TextEditingController();
  Map<String, dynamic>? _pattern;
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _history = const [];
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await LocalImitation.ensure();
    if (!mounted) return;
    setState(() {
      _pattern = LocalImitation.patternById(widget.patternId);
      _history = LocalImitation.history(widget.patternId);
      _loading = false;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await LocalImitation.submit(widget.patternId, _c.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = r.containsKey('error') ? null : (r['submission'] as Map?)?.cast<String, dynamic>();
      _history = LocalImitation.history(widget.patternId);
    });
    if (r.containsKey('error')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${r['detail'] ?? '提交失败'}')),
      );
    }
  }

  void _openSource() {
    final p = _pattern;
    if (p == null) return;
    final work = '${p['work'] ?? ''}';
    if (work.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkReaderScreen(
          work: work,
          title: work,
          focusChunkId: '${p['chunk_id'] ?? ''}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _pattern;
    return Scaffold(
      appBar: AppBar(title: Text('${p?['name'] ?? '学着怎么说'}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : p == null
              ? const Center(child: Text('未找到这个句式'))
              : AuroraBackground(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      _sourceCard(p),
                      const SizedBox(height: 12),
                      _taskCard(p),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _c,
                        maxLines: 6,
                        minLines: 4,
                        style: const TextStyle(fontSize: 13.5, height: 1.7),
                        decoration: const InputDecoration(
                          hintText: '用同一个骨架，写一句你自己的话……',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _submit,
                          icon: _busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.check_rounded, size: 18),
                          label: Text(_busy ? '提交中…' : '看看这三项'),
                        ),
                      ),
                      if (_result != null) ...[
                        const SizedBox(height: 12),
                        _feedbackCard(_result!),
                      ],
                      if (_history.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _historyCard(),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _sourceCard(Map<String, dynamic> p) {
    final skeleton = [for (final m in (p['skeleton'] as List? ?? const [])) '$m'];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('原著原话',
            style: TextStyle(fontSize: 11, color: AppColors.ink400)),
        const SizedBox(height: 6),
        Text('「${p['example'] ?? ''}」',
            style: const TextStyle(
                fontSize: 13.5, height: 1.8, color: AppColors.ink900)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text(
              '${p['work'] ?? ''}${'${p['section'] ?? ''}'.isEmpty ? '' : ' · ${p['section']}'}',
              style: const TextStyle(fontSize: 10.5, color: AppColors.ink400),
            ),
          ),
          TextButton(
            onPressed: _openSource,
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('读原文', style: TextStyle(fontSize: 11.5)),
          ),
        ]),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.brand.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text('骨架：${skeleton.join('……')}',
              style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.brand)),
        ),
      ]),
    );
  }

  Widget _taskCard(Map<String, dynamic> p) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.brandSoft,
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Text('${p['task'] ?? ''}',
            style: const TextStyle(
                fontSize: 12.5, height: 1.7, color: AppColors.ink700)),
      );

  Widget _feedbackCard(Map<String, dynamic> r) {
    final checks = ((r['checks'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final passed = (r['passed'] as num?)?.toInt() ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
            color: r['aligned'] == true ? AppColors.success : AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('结构对齐 $passed / ${checks.length}',
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.ink900)),
        const SizedBox(height: 8),
        for (final c in checks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(
                c['ok'] == true
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 16,
                color: c['ok'] == true ? AppColors.success : AppColors.ink400,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                        fontSize: 12, height: 1.5, color: AppColors.ink700),
                    children: [
                      TextSpan(
                          text: '${c['label']}：',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: '${c['detail']}'),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 6),
        const Text('这是结构练习，不评你的思想深度；写顺了就换个句式再练。',
            style: TextStyle(fontSize: 11, height: 1.6, color: AppColors.ink400)),
      ]),
    );
  }

  Widget _historyCard() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('这一条写过 ${_history.length} 句',
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600,
                  color: AppColors.ink900)),
          const SizedBox(height: 8),
          for (final h in _history.reversed.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '· ${h['text'] ?? ''}',
                style: const TextStyle(
                    fontSize: 12, height: 1.6, color: AppColors.ink500),
              ),
            ),
        ]),
      );
}
