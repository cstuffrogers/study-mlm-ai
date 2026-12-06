// 写作/论证训练页（spec 002 US6）
//
// 读得懂 ≠ 写得出。给的题目都带「必须讲到的几步」与立场红线，写完后按
// 结构 / 概念运用 / 立场三个维度打分，指出漏了哪一步、哪个术语用歪了。
//
// 断网时全部在本机批改（页面上如实写「本机引擎批改」），没有在线模型也不影响用。
import 'dart:async';

import 'package:flutter/material.dart';

import '../offline/local_writing.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'imitation_screen.dart';
import 'source_browser_screen.dart';

class WritingScreen extends StatefulWidget {
  const WritingScreen({super.key});

  @override
  State<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends State<WritingScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await LocalWriting.ensure();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final prompts = LocalWriting.prompts;
    final stats = _loading ? const <String, dynamic>{} : LocalWriting.stats();
    final byPrompt = (stats['by_prompt'] as Map?) ?? const {};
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
            title: '写作训练',
            subtitle: _loading
                ? '正在载入题目…'
                : '${prompts.length} 道题 · 已提交 ${stats['submissions'] ?? 0} 篇',
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                      children: [
                        _intro(),
                        const SizedBox(height: 12),
                        _imitationEntry(),
                        const SizedBox(height: 14),
                        if (prompts.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                '本机暂无写作题目，请更新离线数据后再试',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.ink500,
                                ),
                              ),
                            ),
                          ),
                        for (final p in prompts)
                          _promptCard(
                            p,
                            (byPrompt['${p['id']}'] as num?)?.toInt() ?? 0,
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _intro() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Text(
        '每题都写明「必须走到的几步」和立场红线。批改只看你有没有真的把这几步走完——'
        '不是看你写得像不像课本，也不奖励堆术语。',
        style: TextStyle(fontSize: 12.5, height: 1.65, color: AppColors.ink700),
      ),
    );
  }

  /// 「学着怎么说」（A3）：写作页有题目让你写整篇，这里只练一句的骨架。
  Widget _imitationEntry() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const ImitationScreen())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.format_quote_rounded,
                        size: 18, color: AppColors.brand),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '学着怎么说',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink900,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded,
                        size: 20, color: AppColors.ink400),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  '每一条先给一句原著原话，再拆出它的骨架，请你用同一个骨架写一句自己的话。'
                  '只练结构，不评思想深度。',
                  style: TextStyle(
                      fontSize: 12, height: 1.6, color: AppColors.ink500),
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _promptCard(Map<String, dynamic> p, int done) {
    final moves = (p['required_moves'] as List? ?? const []).length;
    final minChars = (p['min_chars'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => WritingEditorScreen(prompt: p)),
            );
            if (mounted) setState(() {});
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${p['title']}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink900,
                        ),
                      ),
                    ),
                    if (done > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.goldSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '已写 $done 篇',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.ink700,
                          ),
                        ),
                      ),
                  ],
                ),
                if ('${p['claim'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '「${p['claim']}」',
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.6,
                        fontStyle: FontStyle.italic,
                        color: AppColors.ink700,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${p['requirement']}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: AppColors.ink500,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$moves 个必讲要点 · 不少于 $minChars 字',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.ink400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 单题写作页：草稿自动保存 + 提交批改 + 评分卡 + 历次记录。
class WritingEditorScreen extends StatefulWidget {
  final Map<String, dynamic> prompt;
  const WritingEditorScreen({super.key, required this.prompt});

  @override
  State<WritingEditorScreen> createState() => _WritingEditorScreenState();
}

class _WritingEditorScreenState extends State<WritingEditorScreen> {
  final _ctl = TextEditingController();
  Timer? _saveTimer;
  bool _busy = false;
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _history = const [];
  bool _showHistory = false;

  String get _pid => '${widget.prompt['id']}';

  @override
  void initState() {
    super.initState();
    final d = LocalWriting.draft(_pid);
    _ctl.text = '${d['text'] ?? ''}';
    _history = LocalWriting.submissionsOf(_pid);
    _ctl.addListener(_scheduleSave);
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    // 离开前落一次草稿，避免最后几个字丢失。
    unawaited(LocalWriting.saveDraft(_pid, _ctl.text));
    _ctl.dispose();
    super.dispose();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), () {
      unawaited(LocalWriting.saveDraft(_pid, _ctl.text));
      if (mounted) setState(() {});
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    final res = await LocalWriting.submit(_pid, _ctl.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['error'] != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${res['detail']}')));
      return;
    }
    final sub = (res['submission'] as Map).cast<String, dynamic>();
    setState(() {
      _result = sub;
      _history = LocalWriting.submissionsOf(_pid);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.prompt;
    final chars = _ctl.text.trim().length;
    final minChars = (p['min_chars'] as num?)?.toInt() ?? 0;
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
            title: '${p['title']}',
            subtitle: '已写 $chars 字 · 建议不少于 $minChars 字',
            height: 120,
            actions: [
              if (_history.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.history, color: Colors.white),
                  tooltip: '历次批改',
                  onPressed: () => setState(() => _showHistory = !_showHistory),
                ),
            ],
          ),
          Expanded(
            child: AuroraBackground(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                children: [
                  if ('${p['claim'] ?? ''}'.isNotEmpty) _quote('${p['claim']}'),
                  _moves(p),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _ctl,
                    minLines: 8,
                    maxLines: 18,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(fontSize: 14, height: 1.7),
                    decoration: InputDecoration(
                      hintText: '按「原理 → 事例 → 结论」写，先说清对方的错在哪，再说清你的判断凭什么成立。',
                      hintStyle: const TextStyle(fontSize: 13),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: AppColors.line),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy || chars == 0 ? null : _submit,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.rate_review_outlined),
                      label: const Text('提交批改'),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      '批改在本机完成，草稿自动保存在本机，不会上传。',
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink400),
                    ),
                  ),
                  if (_result != null) ...[
                    const SizedBox(height: 16),
                    _scoreCard(_result!),
                  ],
                  if (_showHistory && _history.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      '历次批改',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final h in _history.reversed) _historyTile(h),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quote(String claim) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.goldSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '「$claim」',
            style: const TextStyle(
              fontSize: 13,
              height: 1.65,
              fontStyle: FontStyle.italic,
              color: AppColors.ink900,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text(
                '出处不明的判断请先核对原文 ',
                style: TextStyle(fontSize: 11, color: AppColors.ink400),
              ),
              InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SourceBrowserScreen(),
                  ),
                ),
                child: const Text(
                  '去原著浏览',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.brand,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _moves(Map<String, dynamic> p) {
    final moves = (p['required_moves'] as List? ?? const []).map((e) => '$e');
    final stance = (p['stance_points'] as List? ?? const []).map((e) => '$e');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '必须走到',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.ink900,
          ),
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < moves.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${i + 1}. ${moves.elementAt(i)}',
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: AppColors.ink700,
              ),
            ),
          ),
        if (stance.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text(
            '立场红线',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.danger,
            ),
          ),
          const SizedBox(height: 4),
          for (final s in stance)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '· $s',
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: AppColors.ink700,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _scoreCard(Map<String, dynamic> r) {
    final scores = (r['scores'] as Map?) ?? const {};
    final total = (r['total'] as num?)?.toDouble() ?? 0.0;
    final stance = (r['stance'] as Map?)?.cast<String, dynamic>() ?? const {};
    final issues = (stance['issues'] as List? ?? const []).map((e) => '$e');
    final suggestions = (r['suggestions'] as List? ?? const []).map(
      (e) => '$e',
    );
    final refs = (r['reference_match'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final matched = (r['matched_terms'] as List? ?? const [])
        .map((e) => '$e')
        .toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${(total * 100).round()}',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: AppColors.brandDeep,
                ),
              ),
              const Text(
                ' 分',
                style: TextStyle(fontSize: 13, color: AppColors.ink500),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  '本机引擎批改',
                  style: TextStyle(fontSize: 11, color: AppColors.ink500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final entry in LocalWriting.dimensionWeights.entries)
            _dimRow(
              LocalWriting.dimensionLabels[entry.key] ?? entry.key,
              ((scores[entry.key] as Map?)?['score'] as num?)?.toDouble() ?? 0,
              entry.value,
            ),
          if (issues.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFDECEC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '立场与用法',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.danger,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final i in issues)
                    Text(
                      '· $i',
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.55,
                        color: AppColors.ink700,
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (matched.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '用到的关键概念：${matched.join('、')}',
              style: const TextStyle(
                fontSize: 12,
                height: 1.55,
                color: AppColors.ink700,
              ),
            ),
          ],
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              '改进建议',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 3),
            for (final s in suggestions)
              Text(
                '· $s',
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: AppColors.ink700,
                ),
              ),
          ],
          if (refs.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              '你写的和这些要点对得上（仅提示，不计分）',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 3),
            for (final m in refs)
              Text(
                '· ${m['point']}',
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.55,
                  color: AppColors.ink500,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _dimRow(String label, double score, double weight) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 66,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: AppColors.ink700),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: score.clamp(0, 1).toDouble(),
                minHeight: 7,
                backgroundColor: AppColors.surface,
                valueColor: AlwaysStoppedAnimation<Color>(
                  score >= 0.7 ? AppColors.success : AppColors.warning,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 78,
            child: Text(
              '${(score * 100).round()} 分 · 占 ${(weight * 100).round()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11, color: AppColors.ink400),
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyTile(Map<String, dynamic> h) {
    final total = (h['total'] as num?)?.toDouble() ?? 0.0;
    final ts = (h['created_at'] as num?)?.toInt() ?? 0;
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    final chars = (h['chars'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '第 ${h['version']} 版 · ${dt.month}/${dt.day} '
                '${dt.hour.toString().padLeft(2, '0')}:'
                '${dt.minute.toString().padLeft(2, '0')} · $chars 字',
                style: const TextStyle(fontSize: 12, color: AppColors.ink700),
              ),
            ),
            Text(
              '${(total * 100).round()} 分',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.brandDeep,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
