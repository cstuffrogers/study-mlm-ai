// 学习计划页（spec 002 US3）
//
// 「四周读完某条线」这种事以前只能靠自己记：勋章只证明做过什么，不安排接下来
// 做什么。这一页给的是**可选引导**：挑一个计划 → 每周该读哪几章 → 每天打一次卡。
// 没建计划不影响任何学习功能，首页照旧能随便学。
//
// 连续天数只认学情页的那个数（SC-09），这里不另算一遍。
import 'package:flutter/material.dart';

import '../offline/local_plans.dart';
import 'plan_custom_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'chapter_guide_screen.dart';

class PlanScreen extends StatefulWidget {
  final String routeId;
  const PlanScreen({super.key, this.routeId = 'route_A'});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic> _cur = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await LocalPlans.ensure();
    if (!mounted) return;
    setState(() {
      _cur = LocalPlans.current();
      _loading = false;
    });
  }

  Map<String, dynamic>? get _plan =>
      (_cur['plan'] as Map?)?.cast<String, dynamic>();

  Map<String, dynamic> get _progress =>
      (_cur['progress'] as Map?)?.cast<String, dynamic>() ?? const {};

  List<Map<String, dynamic>> get _weekSections =>
      ((_cur['week_sections'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  /// 定个考试日期再开始：剩下几天就按几天排（P3-12）。
  Future<void> _startWithExam(String templateId) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 28)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 730)),
      helpText: '考试是哪一天',
      cancelText: '取消',
      confirmText: '按这天排',
    );
    if (picked == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    await _start(templateId,
        examDate: '${picked.year}-${two(picked.month)}-${two(picked.day)}');
  }

  Future<void> _start(String templateId, {String examDate = ''}) async {
    if (_busy) return;
    setState(() => _busy = true);
    var res = await LocalPlans.create(templateId,
        routeId: widget.routeId, examDate: examDate);
    if (res['error'] == 'active_exists') {
      final ok = await _confirm('已有一个进行中的计划', '要换成这个计划吗？原来的计划会暂停，进度会保留。');
      if (ok) {
        res = await LocalPlans.create(
          templateId,
          replaceActive: true,
          routeId: widget.routeId,
          examDate: examDate,
        );
      } else {
        res = <String, dynamic>{};
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['error'] != null) {
      _snack('${res['detail']}');
      return;
    }
    await _load();
    if (mounted && res['plan'] != null) _snack('计划已开始，按周推进即可');
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body, style: const TextStyle(height: 1.6)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _checkIn() async {
    final p = _plan;
    if (p == null || _busy) return;
    setState(() => _busy = true);
    final res = await LocalPlans.checkIn('${p['plan_id']}');
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['error'] != null) {
      _snack('${res['detail']}');
      return;
    }
    await _load();
    if (!mounted) return;
    _snack(
      res['already_checked_in'] == true
          ? '今天已经打过卡了'
          : '已打卡 · 连续 ${_progress['streak_days'] ?? 0} 天',
    );
  }

  Future<void> _toggleSection(Map<String, dynamic> s) async {
    final p = _plan;
    if (p == null || s['done'] == true) return;
    final res = await LocalPlans.sectionDone(
      '${p['plan_id']}',
      '${s['section_id']}',
    );
    if (!mounted) return;
    if (res['error'] != null) {
      _snack('${res['detail']}');
      return;
    }
    await _load();
  }

  Future<void> _setStatus(String status) async {
    final p = _plan;
    if (p == null) return;
    final res = await LocalPlans.setStatus('${p['plan_id']}', status);
    if (!mounted) return;
    if (res['error'] != null) {
      _snack('${res['detail']}');
      return;
    }
    await _load();
    _snack(switch (status) {
      'paused' => '已暂停，进度保留',
      'active' => '已恢复',
      'completed' => '计划已结束',
      'abandoned' => '已放弃这个计划',
      _ => '已更新',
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
            title: '学习计划',
            subtitle: _plan == null
                ? '挑一个节奏，按周推进'
                : '第 ${_cur['week'] ?? 1} 周 · '
                      '${_progress['overall_done'] ?? 0}/${_progress['overall_total'] ?? 0} 章',
            actions: [
              if (_plan != null)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  onSelected: (v) {
                    if (v == 'new') {
                      setState(() => _cur = {'plan': null, 'progress': null});
                    } else if (v == 'abandon') {
                      _confirm('放弃这个计划？', '放弃后不能再恢复，已读的章节记录不影响学情。').then((ok) {
                        if (ok) _setStatus('abandoned');
                      });
                    } else {
                      _setStatus(v);
                    }
                  },
                  itemBuilder: (ctx) => [
                    if (_plan!['status'] == 'active')
                      const PopupMenuItem(value: 'paused', child: Text('暂停计划'))
                    else
                      const PopupMenuItem(value: 'active', child: Text('恢复计划')),
                    const PopupMenuItem(value: 'new', child: Text('换一个计划')),
                    const PopupMenuItem(value: 'abandon', child: Text('放弃计划')),
                  ],
                ),
            ],
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _plan == null
                  ? _templates()
                  : _planBody(),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- 无计划：选模板
  Widget _templates() {
    final items = ((LocalPlans.templates()['items'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: AppColors.brandSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Text(
            '计划只是提示，不是门槛：不建计划也能随时学任何一章。建了之后每天打一次卡，'
            '系统按周告诉你这一周该读哪几章。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.65,
              color: AppColors.ink700,
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                '本机暂无计划模板，请更新离线数据后再试',
                style: TextStyle(fontSize: 13, color: AppColors.ink500),
              ),
            ),
          ),
        for (final t in items) _templateCard(t),
        _customCard(),
      ],
    );
  }

  /// 自定义计划（B8）：模板不合考试范围时，自己挑著作勾章节。
  Widget _customCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.tune_rounded, size: 18, color: AppColors.brand),
          const SizedBox(width: 6),
          const Expanded(
            child: Text('自定义计划',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
        ]),
        const SizedBox(height: 6),
        const Text(
          '模板不合你的考试范围？挑著作、勾章节，按每周几章自己排。',
          style: TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.ink500),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: () async {
              final ok = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                    builder: (_) => PlanCustomScreen(routeId: widget.routeId)),
              );
              if (ok == true) await _load();
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('自己排一个'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.brand,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
      ]),
    );
  }

  Widget _templateCard(Map<String, dynamic> t) {
    final count = (t['section_count'] as num?)?.toInt() ?? 0;
    final weeks = (t['weeks'] as List? ?? const []).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${t['title']}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${t['route_name'] ?? ''} · ${t['est_duration'] ?? ''} · '
              '$weeks 周 $count 章',
              style: const TextStyle(fontSize: 12.5, color: AppColors.ink500),
            ),
            const SizedBox(height: 10),
            // 窄屏（320 宽）两个按钮并排放不下，用 Wrap 自动换行，
            // 换行后仍靠右对齐。
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: _busy ? null : () => _startWithExam('${t['id']}'),
                  child: const Text('定考试日期'),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _start('${t['id']}'),
                  child: const Text('开始这个计划'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- 有计划：进度
  Widget _planBody() {
    final p = _plan!;
    final status = '${p['status']}';
    final done = (_progress['overall_done'] as num?)?.toInt() ?? 0;
    final total = (_progress['overall_total'] as num?)?.toInt() ?? 0;
    final ratio = total == 0 ? 0.0 : done / total;
    final checked = _progress['checked_in_today'] == true;
    final finished = status == 'completed';
    final sections = _weekSections;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${p['title']}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                finished
                    ? '已完成 $done/$total 章 · 计划结束'
                    : '$done/$total 章 · 本周 ${_progress['week_done'] ?? 0}'
                          '/${_progress['week_total'] ?? 0} · '
                          '还剩 ${_progress['weeks_left'] ?? 0} 周'
                          '${_examNote(p)}',
                style: const TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _stat('连续天数', '${_progress['streak_days'] ?? 0} 天'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _stat('待复习', '${_progress['review_due_count'] ?? 0} 个'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: (_busy || checked || finished) ? null : _checkIn,
            icon: Icon(checked ? Icons.check_circle : Icons.today_outlined),
            label: Text(checked ? '今天已打卡' : '今日打卡'),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          '本周该读',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.ink900,
          ),
        ),
        const SizedBox(height: 8),
        if (sections.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
              '这一周没有排章节，按自己的节奏复习即可。',
              style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
            ),
          ),
        for (final s in sections) _sectionTile(s),
        if (status == 'paused')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextButton.icon(
              onPressed: () => _setStatus('active'),
              icon: const Icon(Icons.play_arrow),
              label: const Text('恢复这个计划'),
            ),
          ),
      ],
    );
  }

  /// 计划头上那句「考试 03-20（还有 12 天）」，没设考试日期就不显示。
  String _examNote(Map<String, dynamic> p) {
    final raw = '${p['exam_date'] ?? ''}';
    if (raw.isEmpty) return '';
    final exam = DateTime.tryParse(raw);
    if (exam == null) return '';
    final today0 = DateTime.now();
    final days = DateTime(exam.year, exam.month, exam.day)
        .difference(DateTime(today0.year, today0.month, today0.day))
        .inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    final md = '${two(exam.month)}-${two(exam.day)}';
    if (days < 0) return ' · 考试 $md（已过）';
    if (days == 0) return ' · 考试 $md（就是今天）';
    return ' · 考试 $md（还有 $days 天）';
  }

  Widget _stat(String label, String value) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: AppColors.ink500),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.ink900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTile(Map<String, dynamic> s) {
    final done = s['done'] == true;
    final sid = '${s['section_id']}';
    final title = '${s['title']}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChapterGuideScreen(
                routeId: widget.routeId,
                sectionId: sid,
                sectionTitle: title,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                    done ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: done ? AppColors.success : AppColors.ink400,
                  ),
                  tooltip: done ? '已读完' : '标记为已读',
                  onPressed: done ? null : () => _toggleSection(s),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: done ? AppColors.ink400 : AppColors.ink900,
                        ),
                      ),
                      if ('${s['work'] ?? ''}'.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            '${s['work']}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.ink500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.ink400),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
