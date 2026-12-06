// 测试历史 / 错题本 — 逐题作答记录，可按错题过滤，展开看题面/答案/解析/溯源
import 'package:flutter/material.dart';
import '../offline/local_mastery.dart';
import '../offline/local_quiz.dart';
import '../offline/offline_content.dart';
import '../services/content_service_api.dart';
import '../widgets/chunk_tag.dart';
import 'chapter_test.dart';
import '../widgets/anim.dart';
import '../theme/app_theme.dart';

class TestHistoryScreen extends StatefulWidget {
  final String routeId;
  /// 错题本入口传 true：只收录错题（默认只看错题），仍可手动切换看全部。
  final bool onlyWrongDefault;
  const TestHistoryScreen({
    super.key,
    this.routeId = 'route_A',
    this.onlyWrongDefault = false,
  });

  @override
  State<TestHistoryScreen> createState() => _TestHistoryScreenState();
}

class _TestHistoryScreenState extends State<TestHistoryScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _onlyWrong = false;
  String? _error;
  final Set<String> _deleting = {};

  @override
  void initState() {
    super.initState();
    _onlyWrong = widget.onlyWrongDefault;
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final j = await QuizHistoryApi().history(onlyWrong: _onlyWrong, limit: 200);
      // 用户点进来又立刻返回时 State 已 dispose：await 回来必须先看 mounted，
      // 否则 setState 直接抛「called after dispose」。
      if (!mounted) return;
      setState(() { _data = j; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _data?['total'] ?? 0;
    final wrong = _data?['wrong'] ?? 0;
    return Scaffold(
      backgroundColor: const Color(0xFFFBF7F5),
      appBar: AppBar(
        title: Text(widget.onlyWrongDefault ? '错题本' : '测试历史 / 错题本'),
        actions: [
          IconButton(
            tooltip: _onlyWrong ? '显示全部' : '只看错题',
            icon: Icon(_onlyWrong ? Icons.filter_alt : Icons.filter_alt_outlined),
            color: _onlyWrong ? AppColors.brand : null,
            onPressed: () { setState(() => _onlyWrong = !_onlyWrong); _load(); },
          ),
        ],
      ),
      body: AuroraBackground(child: _buildBody(total, wrong)),
    );
  }

  Widget _buildBody(int total, int wrong) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('加载失败：$_error', style: const TextStyle(color: AppColors.ink500)),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: _load, child: const Text('重试')),
      ]));
    }
    final rows = (_data?['rows'] as List?) ?? const [];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Row(children: [
          _stat('作答记录', '$total', AppColors.brand),
          const SizedBox(width: 10),
          _stat('错题', '$wrong', AppColors.danger),
          const SizedBox(width: 10),
          _stat('正确率', total == 0 ? '—' : '${((total - wrong) / total * 100).toStringAsFixed(0)}%', AppColors.success),
        ]),
      ),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text(_onlyWrong ? '暂无错题，继续保持！' : '暂无作答记录',
                style: const TextStyle(color: AppColors.ink400)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                itemCount: rows.length,
                itemBuilder: (c, i) => _row((rows[i] as Map).cast<String, dynamic>()),
              ),
      ),
    ]);
  }

  Widget _stat(String label, String value, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.ink400)),
          ]),
        ),
      );

  Widget _row(Map<String, dynamic> r) {
    final correct = r['is_correct'] == true;
    final color = correct ? AppColors.success : AppColors.danger;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Material(
        color: Colors.white,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          leading: Container(
            width: 34, height: 34,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(correct ? Icons.check : Icons.close, color: color, size: 18),
          ),
          title: Text(r['stem']?.toString() ?? '',
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink700)),
          // 重练按钮不放折叠区里：错题本的使用场景就是「马上再来一遍」，
          // 要展开才看见按钮等于把回路又断了（D238）。
          subtitle: Row(children: [
            Expanded(
              child: Text(
                  '${r['section_title'] ?? r['section_id']} · ${_typeLabel(r['type']?.toString() ?? '')} · 得分 ${(r['score'] as num?)?.toStringAsFixed(2) ?? '0'}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.ink400)),
            ),
            if (_canRetry(r))
              IconButton(
                tooltip: '重练这题',
                icon: const Icon(Icons.replay, size: 19),
                color: AppColors.brand,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                onPressed: () => _retry(r, const []),
              ),
          ]),
          children: [
            _kv('题目', r['stem']?.toString() ?? '', AppColors.ink900),
            _kv('你的作答', _answerText(r), correct ? AppColors.success : AppColors.danger),
            if (!correct && (r['answer_key'] ?? '').toString().isNotEmpty)
              _kv('正确答案', _answerText({'answer': r['answer_key'], 'options': r['options']}),
                  AppColors.success),
            if ((r['explanation'] ?? '').toString().isNotEmpty)
              _kv('解析', r['explanation'].toString(), AppColors.ink700),
            if ((r['error_category'] ?? '').toString().isNotEmpty)
              _kv('错因', _errLabel(r['error_category'].toString()), AppColors.warning),
            if ((r['error_reason'] ?? '').toString().isNotEmpty)
              _kv('诊断', r['error_reason'].toString(), AppColors.ink500),
            // 已提交的判分申诉（D167）：只在本机记一笔、不改分，条目标出以便事后对照
            if (r['appealed'] == true)
              _kv(
                  '申诉',
                  (r['appeal_reason'] ?? '').toString().trim().isEmpty
                      ? '已提交申诉 · 待复核（不会自动改分）'
                      : '已提交申诉 · 待复核：${r['appeal_reason']}',
                  AppColors.warning),
            if ((r['created_at'] ?? '').toString().isNotEmpty)
              _kv('时间', _timeLabel(r['created_at'].toString()), AppColors.ink400),
            // D238：错题不只是「看答案」，能直接重练同一道，或练同知识点的另外两道。
            // 走的是章节测试同一条判分流水，重练答对会照常把掌握度拉回来。
            if (_canRetry(r)) _retryRow(r),
            // 溯源与删除按钮平行排列：溯源在左、删除在右，同处一行。
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if ((r['source_chunk_id'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ChunkTag(
                      chunkId: r['source_chunk_id'].toString(),
                      label: '溯源 原文段落',
                      fallbackText: r['explanation']?.toString(),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                // 错题删除按钮：点删除先确认「是否已掌握」，再真正删除记录。
                if (!correct)
                  TextButton.icon(
                    onPressed: _deleting.contains(_attemptId(r))
                        ? null
                        : () => _confirmDelete(r),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
          ],
        ),
      ),
    ),
    );
  }

  String _attemptId(Map<String, dynamic> r) => '${r['attempt_id'] ?? ''}';

  /// 能不能重练：需要章节 + 题号（旧记录缺一者灰掉按钮，不弹空卷）。
  bool _canRetry(Map<String, dynamic> r) =>
      '${r['section_id'] ?? ''}'.isNotEmpty &&
      '${r['quiz_id'] ?? ''}'.isNotEmpty;

  /// 同一知识点的另外几道题（重练「同类」用）。同一知识点在题库里常有多道变体，
  /// 拿不到就只剩「重练这题」，不硬凑别的知识点充数。
  List<String> _sameNodeIds(Map<String, dynamic> r, {int limit = 2}) {
    final sectionId = '${r['section_id'] ?? ''}';
    final nodeId = '${r['node_id'] ?? ''}';
    final self = '${r['quiz_id'] ?? ''}';
    if (sectionId.isEmpty || nodeId.isEmpty) return const [];
    final ids = <String>[];
    for (final it in OfflineContent.quizItems(sectionId)) {
      final id = '${it['id'] ?? ''}';
      if (id.isEmpty || id == self) continue;
      if ('${it['node_id'] ?? ''}' != nodeId) continue;
      ids.add(id);
      if (ids.length >= limit) break;
    }
    return ids;
  }

  Widget _retryRow(Map<String, dynamic> r) {
    final same = _sameNodeIds(r);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 6, runSpacing: 4, children: [
        TextButton.icon(
          onPressed: () => _retry(r, const []),
          icon: const Icon(Icons.replay, size: 18),
          label: const Text('重练这题'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.brand,
            minimumSize: Size.zero,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        if (same.isNotEmpty)
          TextButton.icon(
            onPressed: () => _retry(r, same),
            icon: const Icon(Icons.dynamic_feed_outlined, size: 18),
            label: Text('再练 ${same.length} 道同类'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.info,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
      ]),
    );
  }

  /// [extra] 为空 = 只重练这一道；否则带上同知识点的其它题一起考。
  Future<void> _retry(Map<String, dynamic> r, List<String> extra) async {
    final sectionId = '${r['section_id'] ?? ''}';
    final self = '${r['quiz_id'] ?? ''}';
    final title = '${r['section_title'] ?? ''}'.isEmpty
        ? sectionId
        : '${r['section_title']}';
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChapterTestScreen(
          routeId: widget.routeId,
          sectionId: sectionId,
          sectionTitle: title,
          retryItemIds: [self, ...extra],
        ),
      ),
    );
    // 重练会写一条新作答记录：回来要刷新，否则「错题」数字还是旧的。
    if (mounted) await _load();
  }


  /// 删除前先问「是否已掌握」：已掌握→删除记录（掌握度是累积信号，不因删记录回退）；
  /// 未掌握→提示先补学，并保留记录。
  Future<void> _confirmDelete(Map<String, dynamic> r) async {
    final id = _attemptId(r);
    if (id.isEmpty || _deleting.contains(id)) return;
    final mastered = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('是否已掌握这道题？'),
        content: const Text('已掌握：删除这条错题记录，不再出现在错题本（已累积的掌握度不受影响）。\n未掌握：建议先补学，保留这条错题继续复习。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('未掌握，先保留'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('已掌握，删除'),
          ),
        ],
      ),
    );
    if (mastered != true) return;
    if (!mounted) return;
    setState(() => _deleting.add(id));
    try {
      await QuizHistoryApi().deleteAttempt(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已删除该错题记录')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _deleting.remove(id));
    }
  }

  Widget _kv(String k, String v, Color color) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: const TextStyle(fontSize: 11.5, color: AppColors.ink400, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(v, style: TextStyle(fontSize: 13.5, height: 1.6, color: color)),
        ]),
      );

  String _answerText(Map<String, dynamic> r) {
    final a = '${r['answer'] ?? ''}'.trim();
    if (a.isEmpty) return '（未作答 / 主观题）';
    // 客观题：答案存的是选项字母，展示成「B. 选项原文」而不是孤立的字母
    final opts = (r['options'] as List?) ?? const [];
    final head = a.split(RegExp(r'[\s，,。；;]')).first.toUpperCase();
    if (opts.isNotEmpty && head.length == 1) {
      final idx = head.codeUnitAt(0) - 65;
      if (idx >= 0 && idx < opts.length) {
        final text = '${opts[idx]}';
        return '$head. ${text.length > 100 ? '${text.substring(0, 100)}…' : text}';
      }
    }
    return a.length > 120 ? '${a.substring(0, 120)}…' : a;
  }

  String _typeLabel(String t) {
    const m = {
      'concept_discrimination': '概念辨析', 'text_location': '原文定位',
      'logical_deduction': '逻辑推演', 'error_diagnosis': '错误诊断',
      'application': '应用案例',
    };
    return m[t] ?? t;
  }

  String _errLabel(String e) => LocalQuiz.errorLabel(e);

  /// 作答时间：原始 ISO 串（UTC 带 Z）直接展示会与用户本地时间差一个时区，
  /// 统一解析后按本地时区显示到分钟；解析失败退化为原串（去掉毫秒）。
  String _timeLabel(String raw) {
    final t = parseTime(raw);
    if (t == null) return raw.split('.').first;
    final p = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${p.year}-${two(p.month)}-${two(p.day)} ${two(p.hour)}:${two(p.minute)}';
  }
}
