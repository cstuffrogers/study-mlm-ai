// 今日（D237 建页，D255 收敛）—— 一页放「今天该做的几件事」。
//
// 为什么收敛：同一份到期队列以前在五个地方各显一遍（首页条、路线图复习卡、
// 本页、学习日历、学习分析），其中首页条与路线图卡与本页语义完全一样，只是
// 样式不同；用户看到「今日复习 / 每日一学 / 该复习了·抗遗忘」三个说法，自然
// 觉得功能重叠（用户实报）。现在：
//  · 队列的**渲染**只剩这一页：直接把 `ReviewCard` 嵌进来，不再另写一套行样式
//    （以前本页自己画卡片、路线图又画一套，两处各自维护 `_done` 状态）；
//  · 首页与路线图只留**一行汇总**，点进来永远是这一页；
//  · 错题重练（题目级，`LocalRetryQueue`）与计划打卡也放进来，一页看全，
//    但它们各有各的去处（错题本 / 计划页），不与 SRS 队列混池。
//
// 口径（与后端同源，不另造一套）：
//  · 到期顺序完全交给 `dueReviews()`（风险降序 → node_id 升序），本页不再排序；
//  · 自评三档：记得 / 有点模糊 / 想不起来 → correctRatio 1.0 / 0.6 / 0.2，
//    交给 `LocalMastery.applyReview()` 回写稳定性与下次复习时间；
//  · 没有掌握记录的知识点**不进队列**（`applyReview` 也不凭空建档），
//    所以空态是「今天没有到期的复习」，而不是「你还没学」；
//  · 三处计数都用 `fresh: true` 读，自评或重练完立刻重读，回首页也重读 ——
//    以前只有本页跳过 30s 缓存，复习完回首页数字还是旧的。
import 'package:flutter/material.dart';

import '../models/learning_models.dart';
import '../offline/local_retry_queue.dart';
import '../offline/offline_content.dart';
import '../services/daily_reminder.dart';
import '../services/review_service_api.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import '../widgets/review_card.dart';
import 'chapter_test.dart';
import 'origin_quiz_screen.dart';
import 'plan_screen.dart';
import 'test_history_screen.dart';

class ReviewScreen extends StatefulWidget {
  final String routeId;
  const ReviewScreen({super.key, this.routeId = 'route_A'});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _loading = true;
  List<ReviewItem> _items = const [];
  /// 错题队列里今天到期的题数（题目级，不进 SRS 队列）。
  int _retryCount = 0;
  /// 今天还没打卡的计划（null = 无计划 / 已打卡 / 今天不想被提醒）。
  Map<String, dynamic>? _checkin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 三个来源各读各的：任一读失败不清空其它两块，最坏是那一块不刷新。
    List<ReviewItem> items = _items;
    try {
      final due = await ReviewApi().due(routeId: widget.routeId, fresh: true);
      final cons = await ReviewApi()
          .interleaved(routeId: widget.routeId, fresh: true)
          .then((list) => list.where((e) => e.kind == 'interleave').toList())
          .catchError((_) => const <ReviewItem>[]);
      items = [...due, ...cons];
    } catch (_) {
      // 队列读不出来保留旧内容：不能显示成「没有待复习」。
    }
    final retry = LocalRetryQueue.due(routeId: widget.routeId);
    Map<String, dynamic>? checkin;
    try {
      checkin = await DailyReminder.checkinPending(routeId: widget.routeId);
    } catch (_) {
      checkin = null;
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _retryCount = (retry['count'] as num?)?.toInt() ?? 0;
      _checkin = checkin;
      _loading = false;
    });
  }

  Future<Map<String, dynamic>?> _onReview(String nodeId, double ratio) async {
    // 不吞异常：失败时由 ReviewCard 向用户明说「记录失败」并保留条目。
    return ReviewApi()
        .submit(nodeId: nodeId, correctRatio: ratio, routeId: widget.routeId);
  }

  /// 「去做巩固题」：进该知识点所在章节的**试题**（与卡片同一个回调口径）。
  void _practice(ReviewItem it) {
    if (it.sectionId.isEmpty) return;
    final meta = OfflineContent.sectionMeta(it.sectionId);
    final title = '${meta?['title'] ?? ''}'.trim();
    Navigator.push<bool>(context, MaterialPageRoute(
        builder: (_) => ChapterTestScreen(
            routeId: widget.routeId,
            sectionId: it.sectionId,
            sectionTitle: title.isEmpty ? '章节' : title))).then((back) {
      if (back == true && mounted) _load();
    });
  }

  int get _dueCount => _items.where((e) => e.kind != 'interleave').length;
  int get _consCount => _items.length - _dueCount;
  bool get _allClear => _items.isEmpty && _retryCount == 0 && _checkin == null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('今日'),
        actions: [
          IconButton(
            tooltip: '刷新队列',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    _summary(),
                    if (_items.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ReviewCard(
                        items: _items,
                        onReview: _onReview,
                        onPractice: _practice,
                      ),
                    ],
                    if (_retryCount > 0) ...[
                      const SizedBox(height: 12),
                      _retryCard(),
                    ],
                    if (_checkin != null) ...[
                      const SizedBox(height: 12),
                      _checkinCard(),
                    ],
                    if (_allClear) ...[
                      const SizedBox(height: 12),
                      _allDone(),
                    ],
                    // D259：正事做完了也有个「玩」的去处。不占功能中心名额，
                    // 就挂在这一页末尾 —— 它是阅读的休息区，不是任务。
                    const SizedBox(height: 12),
                    _originQuizCard(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _summary() {
    final n = _dueCount;
    final minutes = (n * 0.5).ceil();
    final facts = <String>[
      if (_consCount > 0) '另有 $_consCount 个知识点建议巩固',
      if (_retryCount > 0) '错题 $_retryCount 道',
      if (_checkin != null) '计划待打卡',
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.event_available_rounded,
                  size: 18, color: AppColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  n == 0 ? '今天没有到期的复习' : '待复习 $n 个知识点',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink900,
                  ),
                ),
              ),
              if (n > 0)
                Text('约 $minutes 分钟',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.ink500)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            n == 0
                ? '按记忆曲线排的队已经清空了。去学新内容，或看看学情分析。'
                : '顺序按「忘得最快」排在前面。凭印象自评就行，不用翻原文。',
            style: const TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink700),
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              facts.join(' · '),
              style: const TextStyle(
                  fontSize: 12, height: 1.5, color: AppColors.ink500),
            ),
          ],
        ],
      ),
    );
  }

  /// 「这句在哪本书里」入口：十句原话四选一，答完能点进去读那一段。
  Widget _originQuizCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.casino_outlined,
                  size: 18, color: AppColors.brandDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '这句在哪本书里',
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '十句原著原话，猜它出自哪部著作。答完能点进去读那一段，不排名、不上传。',
            style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.ink500),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const OriginQuizScreen())),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('玩一轮', style: TextStyle(fontSize: 12.5)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _retryCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.replay_circle_filled_outlined,
                  size: 18, color: AppColors.info),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '错题重练 $_retryCount 道',
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '这些是你在错题本里挂到今天的题。重练在错题本里按章开始，'
            '不混进上面的复习队列。',
            style: TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink700),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute(
                    builder: (_) =>
                        TestHistoryScreen(routeId: widget.routeId, onlyWrongDefault: true)));
                if (mounted) _load();
              },
              child: const Text('去错题本重练'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _checkinCard() {
    final title = '${_checkin!['title'] ?? ''}';
    final streak = (_checkin!['streak'] as num?)?.toInt() ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.event_available, size: 18, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title.isEmpty ? '计划待打卡' : '计划待打卡 · $title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            streak > 0 ? '已经连续 $streak 天。' : '今天还没打卡。',
            style: const TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink700),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      await DailyReminder.muteToday();
                      if (mounted) setState(() => _checkin = null);
                    },
                    child: const Text('今天不再提醒'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(
                      builder: (_) => PlanScreen(routeId: widget.routeId)));
                  if (mounted) _load();
                },
                child: const Text('去打卡'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _allDone() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          const Text(
            '今天没有非做不可的事',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.ink900),
          ),
          const SizedBox(height: 6),
          const Text(
            '想再练一遍可以刷新队列；学新内容从路线图进。',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink500),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: _load, child: const Text('刷新队列')),
        ],
      ),
    );
  }
}
