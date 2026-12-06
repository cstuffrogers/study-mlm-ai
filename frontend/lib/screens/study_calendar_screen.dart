// 学习日历（A1）+ 学习周报（B7）
//
// 为什么把两件事放一页：日历回答「我哪几天在学」，周报回答「这一周学到了什么」，
// 都是「最近这段时间」的问题。分成两页会让用户为了看一周数据点两个入口。
//
// 数据全来自既有记录（测验、复习、笔记、计划打卡），不新增「打卡」概念：
//   · 连续天数只认学情页那个数（SC-09），这里不另算；
//   · 未来 7 天负荷只看**有明确下次复习时间**的知识点（没安排的不预测）；
//   · 周报的数字与各页同源（见 `LocalReport` 的文件头）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../offline/local_calendar.dart';
import '../offline/local_report.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';

class StudyCalendarScreen extends StatefulWidget {
  final String routeId;
  const StudyCalendarScreen({super.key, this.routeId = 'route_A'});

  @override
  State<StudyCalendarScreen> createState() => _StudyCalendarScreenState();
}

class _StudyCalendarScreenState extends State<StudyCalendarScreen> {
  bool _loading = true;
  bool _exporting = false;
  Map<String, dynamic> _data = const {};
  Map<String, dynamic>? _picked;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    Map<String, dynamic> data;
    try {
      data = await LocalCalendar.studyCalendar(widget.routeId);
    } catch (_) {
      data = const {};
    }
    if (!mounted) return;
    setState(() {
      _data = data;
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _days =>
      ((_data['days'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  List<Map<String, dynamic>> get _load7 =>
      ((_data['load'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('学习日历'),
        actions: [
          IconButton(
            tooltip: '导出学习周报',
            icon: _exporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_rounded),
            onPressed: _loading || _exporting ? null : _exportReport,
          ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                  children: [
                    _summaryCard(),
                    const SizedBox(height: 12),
                    _heatCard(),
                    const SizedBox(height: 12),
                    _loadCard(),
                    const SizedBox(height: 12),
                    _reportCard(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );

  Widget _title(String text, {String? note, Widget? trailing}) => Row(
        children: [
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
          if (note != null)
            Text(note,
                style: const TextStyle(fontSize: 11.5, color: AppColors.ink400)),
          ?trailing,
        ],
      );

  Widget _summaryCard() {
    final streak = (_data['streak_days'] as num?)?.toInt() ?? 0;
    final active = (_data['active_days'] as num?)?.toInt() ?? 0;
    final weeks = (_data['weeks'] as num?)?.toInt() ?? LocalCalendar.defaultWeeks;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('最近 $weeks 周'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _stat('连续学习', '$streak 天', AppColors.brand),
              _stat('有记录', '$active 天', AppColors.success),
              _stat('今天到期', '${_load7.isEmpty ? 0 : (_load7.first['due'] ?? 0)} 个',
                  AppColors.warning),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            streak == 0
                ? '还没有连续记录。做完一章测验就会出现在日历上。'
                : '连续天数与学情页是同一个数：断一天就重新算。',
            style: const TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink500),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color color) => Container(
        width: 104,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.ink500)),
        ]),
      );

  /// 热力图：每列 7 天，从左到右由旧到新。
  ///
  /// 格子边长由可用宽度算（12 列 + 间隙），不写死像素：窄屏 320 与平板都不会溢出。
  Widget _heatCard() {
    final days = _days;
    final weeks = (_data['weeks'] as num?)?.toInt() ?? 12;
    if (days.isEmpty) {
      return _card(child: const Text('暂无学习记录',
          style: TextStyle(fontSize: 12.5, color: AppColors.ink400)));
    }
    final cols = weeks.clamp(1, 26);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('学习热力', note: '格子越深，那天活动越多'),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (c, cons) {
            const gap = 3.0;
            final maxW = cons.maxWidth.isFinite ? cons.maxWidth : 320.0;
            final cell = ((maxW - gap * (cols - 1)) / cols).clamp(7.0, 18.0);
            final shown = days.length > cols * 7
                ? days.sublist(days.length - cols * 7)
                : days;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var w = 0; w < cols; w++) ...
                [
                  if (w > 0) const SizedBox(width: gap),
                  Column(
                    children: [
                      for (final d in shown.skip(w * 7).take(7))
                        Padding(
                          padding: const EdgeInsets.only(bottom: gap),
                          child: _cell(d, cell),
                        ),
                    ],
                  ),
                ],
              ],
            );
          }),
          const SizedBox(height: 8),
          // 两端日期各占一半：窄屏 + 字号放大时不靠 Spacer 硬撑，直接分栏，
          // 万一日期更长也不会横向溢出。
          Row(children: [
            Expanded(
              child: Text('${_data['start_date'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 10.5, color: AppColors.ink400)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${_data['end_date'] ?? ''}',
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 10.5, color: AppColors.ink400)),
            ),
          ]),
          const SizedBox(height: 8),
          if (_picked != null) _pickedLine(_picked!),
        ],
      ),
    );
  }

  Widget _cell(Map<String, dynamic> d, double size) {
    final level = (d['level'] as num?)?.toInt() ?? 0;
    final date = '${d['date'] ?? ''}';
    final picked = '${_picked?['date'] ?? ''}' == date;
    return GestureDetector(
      onTap: () => setState(() => _picked = d),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: _levelColor(level),
          borderRadius: BorderRadius.circular(3),
          border: picked
              ? Border.all(color: AppColors.ink900, width: 1.4)
              : null,
        ),
      ),
    );
  }

  Color _levelColor(int level) {
    switch (level) {
      case 1:
        return AppColors.brand.withValues(alpha: 0.25);
      case 2:
        return AppColors.brand.withValues(alpha: 0.45);
      case 3:
        return AppColors.brand.withValues(alpha: 0.70);
      case 4:
        return AppColors.brand;
      default:
        return const Color(0xFFF1EAE7);
    }
  }

  Widget _pickedLine(Map<String, dynamic> d) {
    final parts = <String>[
      if (((d['quiz'] as int?) ?? 0) > 0) '交卷 ${d['quiz']} 次',
      if (((d['review'] as int?) ?? 0) > 0) '复习 ${d['review']} 个',
      if (((d['note'] as int?) ?? 0) > 0) '笔记 ${d['note']} 条',
      if (((d['checkin'] as int?) ?? 0) > 0) '打卡 ${d['checkin']} 次',
    ];
    return Text(
      '${d['date']}：${parts.isEmpty ? '没有学习记录' : parts.join(' · ')}',
      style: const TextStyle(fontSize: 12, color: AppColors.ink700, height: 1.5),
    );
  }

  /// 未来 7 天的复习负荷（只数有下次复习时间的知识点）。
  Widget _loadCard() {
    final load = _load7;
    final peak = (_data['load_peak'] as num?)?.toInt() ?? 0;
    final total = (_data['load_total'] as num?)?.toInt() ?? 0;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('接下来 7 天', note: total == 0 ? '暂无安排' : '合计 $total 个'),
          const SizedBox(height: 10),
          if (load.isEmpty)
            const Text('还没有可预测的复习安排',
                style: TextStyle(fontSize: 12.5, color: AppColors.ink400))
          else
            for (final l in load) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(children: [
                  SizedBox(
                    width: 44,
                    child: Text('${l['label'] ?? ''}',
                        style: const TextStyle(
                            fontSize: 11.5, color: AppColors.ink500)),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: peak <= 0 ? 0 : ((l['due'] as num?) ?? 0) / peak,
                        minHeight: 8,
                        backgroundColor: const Color(0xFFF1EAE7),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.warning),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 26,
                    child: Text('${l['due'] ?? 0}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                            fontSize: 11.5, color: AppColors.ink700)),
                  ),
                ]),
              ),
            ],
          const SizedBox(height: 4),
          Text(
            '只统计已安排下次复习时间的知识点：刚学完还没排的不会出现在这里。',
            style: const TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400),
          ),
        ],
      ),
    );
  }

  Widget _reportCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('学习周报'),
          const SizedBox(height: 8),
          const Text(
            '把最近 7 天的活动、掌握情况与接下来的复习负荷汇总成一页 Markdown，'
            '可以直接发给同学或存进笔记。',
            style: TextStyle(fontSize: 12, height: 1.55, color: AppColors.ink500),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _exporting ? null : _exportReport,
              icon: _exporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(_exporting ? '正在生成…' : '导出周报'),
            ),
          ),
        ],
      ),
    );
  }

  /// 生成周报并交给系统分享面板（与读书笔记导出同一套做法）。
  Future<void> _exportReport() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    String body = '';
    try {
      body = await LocalReport.weeklyMarkdown(widget.routeId);
    } catch (_) {
      body = '';
    }
    if (!mounted) return;
    if (body.isEmpty) {
      setState(() => _exporting = false);
      _snack('周报没能生成，稍后再试');
      return;
    }
    final name = LocalReport.fileName();
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsString(body);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'text/markdown')],
        text: '学习周报 ${_data['end_date'] ?? ''}',
      ));
      if (!mounted) return;
      setState(() => _exporting = false);
    } catch (_) {
      // 分享面板不可用（部分桌面/浏览器环境）时退化为纯文本分享：
      // 内容照样能带走，不把用户卡在「点了没反应」。
      try {
        await SharePlus.instance.share(ShareParams(text: body));
      } catch (_) {
        if (mounted) {
          setState(() => _exporting = false);
          _snack('这台设备不能直接分享，可先复制到备忘录');
          return;
        }
      }
      if (!mounted) return;
      setState(() => _exporting = false);
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 2),
      ));
  }
}
